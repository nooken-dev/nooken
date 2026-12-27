#define _GNU_SOURCE
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include "xdg-shell-client.h"

enum { INSET = 8 };

struct fixture {
    struct wl_compositor *compositor;
    struct wl_shm *shm;
    struct xdg_wm_base *shell;
    struct wl_surface *surface;
    struct wl_buffer *buffer;
    int width, height;
    int painted_width, painted_height;
    bool repaint;
};

static void paint(struct fixture *client) {
    int width = client->width + 2 * INSET, height = client->height + 2 * INSET;
    int stride = width * 4, bytes = stride * height;
    int fd = memfd_create("nooked-resize-test", MFD_CLOEXEC);
    if (fd < 0 || ftruncate(fd, bytes) < 0) abort();
    uint32_t *pixels = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (pixels == MAP_FAILED) abort();
    for (int y = INSET; y < height - INSET; ++y) {
        for (int x = INSET; x < width - INSET; ++x)
            pixels[y * width + x] = 0xff327894;
    }
    pixels[(height - INSET - 1) * width + width - INSET - 1] = 0xffa24b19;
    munmap(pixels, bytes);
    struct wl_shm_pool *pool = wl_shm_create_pool(client->shm, fd, bytes);
    struct wl_buffer *buffer = wl_shm_pool_create_buffer(pool, 0, width, height, stride,
                                                        WL_SHM_FORMAT_ARGB8888);
    wl_shm_pool_destroy(pool);
    close(fd);
    wl_surface_attach(client->surface, buffer, 0, 0);
    wl_surface_damage(client->surface, 0, 0, width, height);
    wl_surface_commit(client->surface);
    if (client->buffer) wl_buffer_destroy(client->buffer);
    client->buffer = buffer;
    client->painted_width = client->width;
    client->painted_height = client->height;
}

static void configure_size(void *data, struct xdg_toplevel *toplevel,
                           int32_t width, int32_t height, struct wl_array *states) {
    (void)toplevel;
    (void)states;
    struct fixture *client = data;
    client->width = width;
    client->height = height;
}

static void frame_done(void *data, struct wl_callback *callback, uint32_t time) {
    (void)time;
    struct fixture *client = data;
    wl_callback_destroy(callback);
    client->repaint = true;
}

static const struct wl_callback_listener frame_listener = {.done = frame_done};

static void configure_surface(void *data, struct xdg_surface *surface, uint32_t serial) {
    struct fixture *client = data;
    xdg_surface_ack_configure(surface, serial);
    if (client->width == client->painted_width && client->height == client->painted_height) {
        wl_surface_commit(client->surface);
        return;
    }
    xdg_surface_set_window_geometry(surface, INSET, INSET, client->width, client->height);
    if (!client->buffer) {
        paint(client);
        return;
    }
    // Chromium can commit new geometry on the old buffer and wait for the
    // next frame callback before allocating the replacement.
    struct wl_callback *frame = wl_surface_frame(client->surface);
    if (!frame || wl_callback_add_listener(frame, &frame_listener, client) < 0) abort();
    wl_surface_commit(client->surface);
}

static void global(void *data, struct wl_registry *registry, uint32_t name,
                   const char *interface, uint32_t version) {
    (void)version;
    struct fixture *client = data;
    if (strcmp(interface, wl_compositor_interface.name) == 0)
        client->compositor = wl_registry_bind(registry, name, &wl_compositor_interface, 1);
    else if (strcmp(interface, wl_shm_interface.name) == 0)
        client->shm = wl_registry_bind(registry, name, &wl_shm_interface, 1);
    else if (strcmp(interface, xdg_wm_base_interface.name) == 0)
        client->shell = wl_registry_bind(registry, name, &xdg_wm_base_interface, 1);
}

int main(void) {
    struct fixture client = {0};
    struct wl_display *display = wl_display_connect(NULL);
    if (!display) return 1;
    struct wl_registry *registry = wl_display_get_registry(display);
    struct wl_registry_listener registry_listener = {.global = global};
    wl_registry_add_listener(registry, &registry_listener, &client);
    if (wl_display_roundtrip(display) < 0 || !client.compositor || !client.shm || !client.shell)
        return 1;
    client.surface = wl_compositor_create_surface(client.compositor);
    struct xdg_surface *surface = xdg_wm_base_get_xdg_surface(client.shell, client.surface);
    struct xdg_toplevel *toplevel = xdg_surface_get_toplevel(surface);
    struct xdg_surface_listener surface_listener = {.configure = configure_surface};
    struct xdg_toplevel_listener toplevel_listener = {.configure = configure_size};
    xdg_surface_add_listener(surface, &surface_listener, &client);
    xdg_toplevel_add_listener(toplevel, &toplevel_listener, &client);
    wl_surface_commit(client.surface);
    while (wl_display_dispatch(display) >= 0) {
        if (!client.repaint) continue;
        // Let the compositor process that commit before attaching new pixels.
        if (wl_display_roundtrip(display) < 0) return 1;
        // Hold the old buffer for a couple of output frames so an incorrect
        // geometry-only modeset cannot be hidden by the new buffer.
        nanosleep(&(struct timespec){.tv_nsec = 40000000}, NULL);
        client.repaint = false;
        paint(&client);
    }
    wl_display_disconnect(display);
    return 0;
}
