// Run with ./test_flat_shm.sh. Both ends of Wayland live in this process.
// The fake host deliberately withholds wl_buffer.release until the test asks.
#define _GNU_SOURCE
#include "flat_shm.h"
#include <assert.h>
#include <drm_fourcc.h>
#include <errno.h>
#include <pixman.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <unistd.h>
#include <wayland-client.h>
#include <wayland-server.h>
#include <wlr/interfaces/wlr_buffer.h>

enum { WIDTH = 37, HEIGHT = 19 };
static const pixman_box32_t full = {0, 0, WIDTH, HEIGHT};
static const pixman_box32_t partial = {2, 3, 16, 9};

// Model a wlroots swapchain with real buffer locks and shareable memory.
struct frame {
    struct wlr_buffer base;
    int fd;
    uint32_t pixel;
};

static void destroy_frame(struct wlr_buffer *base) {
    struct frame *frame = (struct frame *)base;
    wlr_buffer_finish(base);
    assert(close(frame->fd) == 0);
    frame->fd = -1;
}

static bool get_shm(struct wlr_buffer *base, struct wlr_shm_attributes *a) {
    struct frame *frame = (struct frame *)base;
    *a = (struct wlr_shm_attributes){
        .fd = frame->fd, .format = DRM_FORMAT_ARGB8888,
        .width = base->width, .height = base->height, .stride = base->width * 4,
    };
    return true;
}

static const struct wlr_buffer_impl frame_ops = {.destroy = destroy_frame, .get_shm = get_shm};

static void make_frame(struct frame *frame, uint32_t pixel) {
    wlr_buffer_init(&frame->base, &frame_ops, WIDTH, HEIGHT);
    frame->pixel = pixel;
    frame->fd = memfd_create("flat-shm-test", MFD_CLOEXEC);
    assert(frame->fd >= 0);
    uint32_t pixels[WIDTH * HEIGHT];
    for (int i = 0; i < WIDTH * HEIGHT; i++) pixels[i] = pixel + i;
    assert(write(frame->fd, pixels, sizeof(pixels)) == sizeof(pixels));
}

// Only the server thread writes these records. Publish each completed record
// once so the client can check what actually arrived, including the SHM bytes.
struct commit {
    uint32_t buffer_id, pixel;
    pixman_box32_t damage;
};
static struct commit commits[16];
static atomic_uint count, registries, release_on_sync;
static struct wl_resource *attached;
static pixman_box32_t damage;

static void destroy_surface(struct wl_client *client, struct wl_resource *resource) {
    wl_resource_destroy(resource);
}

static void attach(struct wl_client *client, struct wl_resource *surface,
                   struct wl_resource *buffer, int32_t x, int32_t y) {
    assert(buffer && !attached && x == 0 && y == 0);
    attached = buffer;
}

static void damage_buffer(struct wl_client *client, struct wl_resource *surface,
                          int32_t x, int32_t y, int32_t w, int32_t h) {
    assert(!damage.x2 && w > 0 && h > 0);
    damage = (pixman_box32_t){x, y, x + w, y + h};
}

static void commit(struct wl_client *client, struct wl_resource *surface) {
    unsigned index = atomic_load(&count);
    assert(index < sizeof(commits) / sizeof(*commits));
    assert(attached && damage.x2);
    struct wl_shm_buffer *buffer = wl_shm_buffer_get(attached);
    assert(buffer && wl_shm_buffer_get_width(buffer) == WIDTH);
    assert(wl_shm_buffer_get_height(buffer) == HEIGHT);
    assert(wl_shm_buffer_get_stride(buffer) == WIDTH * 4);
    assert(wl_shm_buffer_get_format(buffer) == WL_SHM_FORMAT_XRGB8888);
    wl_shm_buffer_begin_access(buffer);
    const uint32_t *pixels = wl_shm_buffer_get_data(buffer);
    for (int i = 1; i < WIDTH * HEIGHT; i++) assert(pixels[i] == pixels[0] + i);
    commits[index] = (struct commit){wl_resource_get_id(attached), pixels[0], damage};
    wl_shm_buffer_end_access(buffer);
    attached = NULL;
    damage = (pixman_box32_t){0};
    atomic_store(&count, index + 1);
}

static const struct wl_surface_interface surface_ops = {
    .destroy = destroy_surface, .attach = attach, .damage_buffer = damage_buffer, .commit = commit,
};

static void create_surface(struct wl_client *client, struct wl_resource *resource, uint32_t id) {
    struct wl_resource *surface = wl_resource_create(client, &wl_surface_interface, 4, id);
    assert(surface);
    wl_resource_set_implementation(surface, &surface_ops, NULL, NULL);
}

static const struct wl_compositor_interface compositor_ops = {.create_surface = create_surface};

static void bind_compositor(struct wl_client *client, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *resource = wl_resource_create(client, &wl_compositor_interface, version, id);
    assert(resource);
    wl_resource_set_implementation(resource, &compositor_ops, NULL, NULL);
}

// Send release before replying to sync. The main (engine) queue's roundtrip
// then reads the event but only flat_shm's private queue may dispatch it.
static void request(void *data, enum wl_protocol_logger_type type,
                    const struct wl_protocol_logger_message *msg) {
    if (type != WL_PROTOCOL_LOGGER_REQUEST) return;
    if (strcmp(msg->message->name, "get_registry") == 0) atomic_fetch_add(&registries, 1);
    if (strcmp(msg->message->name, "sync") != 0) return;
    unsigned number = atomic_exchange(&release_on_sync, 0);
    if (!number) return;
    assert(number <= atomic_load(&count));
    struct wl_client *client = wl_resource_get_client(msg->resource);
    struct wl_resource *buffer = wl_client_get_object(client, commits[number - 1].buffer_id);
    assert(buffer && wl_shm_buffer_get(buffer));
    wl_buffer_send_release(buffer);
}

static struct wl_display *host;
static void disconnected(struct wl_listener *listener, void *data) {
    wl_display_terminate(host);
}

static void *serve(void *data) {
    wl_display_run(host);
    return NULL;
}

// Client side. Simulate blocked flushes without filling a machine-dependent
// socket buffer or interfering with libwayland's own internal calls.
static unsigned blocked_flushes, flushes;
int __real_wl_display_flush(struct wl_display *display);
int __wrap_wl_display_flush(struct wl_display *display) {
    flushes++;
    if (blocked_flushes) {
        blocked_flushes--;
        errno = EAGAIN;
        return -1;
    }
    return __real_wl_display_flush(display);
}

static struct wl_compositor *compositor;
static struct wl_display *display;
static struct wl_surface *surface;
static struct flat_shm *state;

static void global(void *data, struct wl_registry *registry, uint32_t id,
                   const char *name, uint32_t version) {
    if (!strcmp(name, "wl_compositor"))
        compositor = wl_registry_bind(registry, id, &wl_compositor_interface, 4);
}
static const struct wl_registry_listener registry_events = {.global = global};

static int submit(unsigned serial, struct frame *frame) {
    return flat_shm_submit(&state, display, surface, WIDTH, HEIGHT, serial, &frame->base, &partial);
}

static void check(unsigned number, struct frame *frame, pixman_box32_t expected) {
    assert(wl_display_roundtrip(display) >= 0);
    assert(atomic_load(&count) == number);
    const struct commit *seen = &commits[number - 1];
    assert(seen->pixel == frame->pixel && frame->base.n_locks == 1);
    assert(seen->damage.x1 == expected.x1 && seen->damage.y1 == expected.y1);
    assert(seen->damage.x2 == expected.x2 && seen->damage.y2 == expected.y2);
}

static void queue_release(unsigned number, struct frame *frame) {
    atomic_store(&release_on_sync, number);
    assert(wl_display_roundtrip(display) >= 0);
    assert(!atomic_load(&release_on_sync) && frame->base.n_locks == 1);
}

static void engine_event(void *data, struct wl_callback *callback, uint32_t serial) {
    *(bool *)data = true;
    wl_callback_destroy(callback);
}

static const struct wl_callback_listener engine_events = {.done = engine_event};

static void run_tests(void) {
    struct frame a = {0}, b = {0}, c = {0};
    make_frame(&a, 0xff110000);
    make_frame(&b, 0xff220000);
    make_frame(&c, 0xff330000);

    // Binding must not dispatch engine events on the default queue.
    bool dispatched = false;
    struct wl_callback *callback = wl_display_sync(display);
    assert(callback && wl_callback_add_listener(callback, &engine_events, &dispatched) == 0);
    // Repeated frames must flush engine cursor requests without submitting
    // a new application buffer or dispatching the engine queue.
    assert(submit(1, &a) == 1);
    assert(!dispatched);
    unsigned first = flushes;
    assert(submit(1, &a) == 0);
    assert(flushes > first && !dispatched);
    check(1, &a, full);
    assert(dispatched);
    unsigned initial_registries = atomic_load(&registries);
    assert(initial_registries == 2); // Test client and presentation client.

    // A transient EAGAIN must be retried even if this image stays static.
    // Don't roundtrip until after the retry, as that would flush for us.
    unsigned before = flushes;
    blocked_flushes = 1;
    assert(submit(2, &b) == 1);
    assert(!blocked_flushes);
    flat_shm_poll(&state);
    assert(submit(2, &b) == 0);
    assert(flushes >= before + 2);
    check(2, &b, partial);

    // Two outstanding loans. Skip one image, then take the newest image
    // with full damage once the first release arrives during local painting.
    assert(submit(3, &c) == 0);
    assert(!c.base.n_locks);
    check(2, &b, partial);
    queue_release(1, &a);
    assert(submit(4, &c) == 1);
    assert(!a.base.n_locks && b.base.n_locks == 1);
    check(3, &c, full);
    queue_release(2, &b);
    flat_shm_poll(&state);
    assert(!b.base.n_locks && c.base.n_locks == 1);
    assert(submit(5, &a) == 1);
    check(4, &a, partial);
    assert(commits[0].buffer_id == commits[3].buffer_id);

    // A persistent stall falls back. Retirement must not recycle host-owned
    // storage. Release the two outstanding loans in reverse order.
    for (int i = 0; i < 5; i++) assert(submit(6, &b) == 0);
    assert(submit(6, &b) == -1);
    flat_shm_retire(&state);
    assert(!b.base.n_locks && c.base.n_locks == 1);
    check(4, &a, partial);
    queue_release(4, &a);
    flat_shm_poll(&state);
    assert(!a.base.n_locks && c.base.n_locks == 1);
    assert(submit(5, &b) == -1); // Still retiring the last loan.
    queue_release(3, &c);
    flat_shm_poll(&state);
    assert(!c.base.n_locks);

    // The engine may have drawn over the surface. Repaint even if the
    // source is unchanged or consecutive. Don't accumulate host registries.
    assert(submit(5, &a) == 1);
    check(5, &a, full);
    queue_release(5, &a);
    flat_shm_retire(&state);
    assert(!a.base.n_locks);
    // A persistently blocked socket must bound the number of attempts and
    // never attach another buffer behind the pending commit.
    blocked_flushes = 6;
    assert(submit(6, &c) == 1);
    assert(submit(7, &b) == 0);
    for (int i = 0; i < 5; i++) flat_shm_poll(&state);
    assert(!blocked_flushes && submit(7, &b) == -1 && !b.base.n_locks);
    flat_shm_retire(&state);
    check(6, &c, full);
    queue_release(6, &c);
    flat_shm_poll(&state);
    assert(submit(6, &c) == 1);
    check(7, &c, full);
    assert(atomic_load(&registries) == initial_registries);
    assert(submit(7, &b) == 1);
    check(8, &b, partial);

    // Destroy the producer with one release still queued and one still
    // held by the host. Shutdown must release both loans exactly once.
    queue_release(7, &c);
    wlr_buffer_drop(&a.base);
    wlr_buffer_drop(&b.base);
    wlr_buffer_drop(&c.base);
    assert(a.fd == -1 && b.fd >= 0 && c.fd >= 0);
    flat_shm_finish(&state);
    assert(!state && b.fd == -1 && c.fd == -1);
    flat_shm_finish(&state);
    flat_shm_poll(&state);
    flat_shm_retire(&state);
    assert(wl_display_roundtrip(display) >= 0);
}

int main(void) {
    int sockets[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, sockets) == 0);
    host = wl_display_create();
    assert(host && wl_display_init_shm(host) == 0);
    assert(wl_global_create(host, &wl_compositor_interface, 4, NULL, bind_compositor));
    struct wl_protocol_logger *logger = wl_display_add_protocol_logger(host, request, NULL);
    struct wl_client *client = wl_client_create(host, sockets[0]);
    assert(logger && client);
    struct wl_listener disconnect = {.notify = disconnected};
    wl_client_add_destroy_listener(client, &disconnect);
    pthread_t worker;
    assert(pthread_create(&worker, NULL, serve, NULL) == 0);

    display = wl_display_connect_to_fd(sockets[1]);
    assert(display);
    struct wl_registry *registry = wl_display_get_registry(display);
    assert(registry && wl_registry_add_listener(registry, &registry_events, NULL) == 0);
    assert(wl_display_roundtrip(display) >= 0 && compositor);
    surface = wl_compositor_create_surface(compositor);
    assert(surface);
    run_tests();

    wl_surface_destroy(surface);
    wl_compositor_destroy(compositor);
    wl_registry_destroy(registry);
    assert(wl_display_roundtrip(display) >= 0);
    wl_display_disconnect(display);
    assert(pthread_join(worker, NULL) == 0);
    wl_protocol_logger_destroy(logger);
    wl_display_destroy(host);
    puts("flat_shm tests passed");
    return 0;
}
