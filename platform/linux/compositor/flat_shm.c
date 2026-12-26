// WSLg presents Vulkan through wl_shm, including a GPU readback. For a
// borderless, unscaled and unobstructed app in Focus we already have the
// exact pixels. Hand those to the same Wayland surface on the main thread.
// This translation unit uses wayland-client. compositor.c is a Wayland server.
#define _GNU_SOURCE
#include "flat_shm.h"
#include <errno.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <drm_fourcc.h>
#include <wlr/render/swapchain.h>
#include <wlr/types/wlr_buffer.h>
#include <unistd.h>
#include <wayland-client.h>
#include <stdio.h>
#include "presentation-time.h"

#define SLOTS WLR_SWAPCHAIN_CAP

struct entry {
    struct wl_buffer *buffer;
    struct wlr_buffer *loan;
    dev_t dev;
    ino_t ino;
};

struct flat_shm {
    struct wl_display *display;
    struct wl_surface *surface;
    struct wl_event_queue *queue;
    struct wl_shm *shm;
    // Optional, bounded diagnostics only for the dedicated QA workload.
    struct wp_presentation *timing;
    struct wp_presentation_feedback *listeners[16];
    struct entry slots[SLOTS];
    int width, height;
    bool retiring, failed, flush_pending;
    unsigned stalled, flush_retries;
    uint64_t damage_pixels, frames;
    uint64_t serial;
};

static void clock_id(void *data, struct wp_presentation *timing, uint32_t clock) {
    (void)data;
    (void)timing;
    fprintf(stderr, "APP_CLOCK %u\n", clock);
}

static const struct wp_presentation_listener clock_events = {clock_id};

static void sync_output(void *data, struct wp_presentation_feedback *feedback,
                        struct wl_output *output) {
    (void)data;
    (void)feedback;
    (void)output;
}

static void complete(void *data, struct wp_presentation_feedback *feedback,
                     uint32_t hi, uint32_t lo, uint32_t ns, uint32_t refresh,
                     uint32_t seq_hi, uint32_t seq_lo, uint32_t flags) {
    (void)refresh;
    (void)seq_hi;
    (void)seq_lo;
    unsigned long long stamp = (((uint64_t)hi << 32) | lo) * 1000000000ULL + ns;
    fprintf(stderr, "APP_PRESENT %llu %u\n", stamp, flags);
    wp_presentation_feedback_destroy(feedback);
    *(struct wp_presentation_feedback **)data = NULL;
}

static void discarded(void *data, struct wp_presentation_feedback *feedback) {
    complete(data, feedback, 0, 0, 0, 0, 0, 0, 0);
}

static const struct wp_presentation_feedback_listener feedback_events = {
    sync_output, complete, discarded
};

static void measure(struct flat_shm *p) {
    if (!p->timing || !getenv("NOOKEN_PACING_SAMPLE")) return;
    for (size_t i = 0; i < sizeof(p->listeners) / sizeof(*p->listeners); i++) {
        struct wp_presentation_feedback **entry = &p->listeners[i];
        if (*entry) continue;
        *entry = wp_presentation_feedback(p->timing, p->surface);
        if (*entry) wp_presentation_feedback_add_listener(*entry, &feedback_events, entry);
        break;
    }
}

static void global(void *data, struct wl_registry *registry, uint32_t id,
                   const char *name, uint32_t version) {
    struct flat_shm *p = data;
    if (!p->shm && version >= 1 && strcmp(name, "wl_shm") == 0)
        p->shm = wl_registry_bind(registry, id, &wl_shm_interface, 1);
    if (!p->timing && getenv("NOOKEN_PACING_FEEDBACK") && version >= 1 &&
        strcmp(name, "wp_presentation") == 0) {
        p->timing = wl_registry_bind(registry, id, &wp_presentation_interface, 1);
        if (p->timing) wp_presentation_add_listener(p->timing, &clock_events, p);
    }
}

static void removed(void *data, struct wl_registry *registry, uint32_t id) {
    (void)data;
    (void)registry;
    (void)id;
}

static const struct wl_registry_listener registry_events = {global, removed};

static void released(void *data, struct wl_buffer *buffer) {
    struct entry *slot = data;
    if (slot->buffer == buffer && slot->loan) {
        wlr_buffer_unlock(slot->loan);
        slot->loan = NULL;
    }
}

static const struct wl_buffer_listener buffer_events = {released};

static void report_damage(struct flat_shm *p) {
    if (!p->timing || !p->frames) return;
    fprintf(stderr, "APP_DAMAGE %llu %llu\n",
        (unsigned long long)p->damage_pixels,
        (unsigned long long)p->frames * p->width * p->height);
    p->frames = p->damage_pixels = 0;
}

void flat_shm_finish(struct flat_shm **state) {
    struct flat_shm *p = *state;
    if (!p) return;
    *state = NULL;
    // Active loans can only be abandoned after the local display has
    // stopped. The host has an independent fd and these pages cannot be
    // reused for future paints once the local swapchain is destroyed.
    for (int i = 0; i < SLOTS; i++) {
        if (p->slots[i].buffer) wl_buffer_destroy(p->slots[i].buffer);
        if (p->slots[i].loan) wlr_buffer_unlock(p->slots[i].loan);
    }
    if (p->timing) {
        report_damage(p);
        for (size_t i = 0; i < sizeof(p->listeners) / sizeof(*p->listeners); i++)
            if (p->listeners[i]) wp_presentation_feedback_destroy(p->listeners[i]);
        wp_presentation_destroy(p->timing);
    }
    if (p->shm) wl_shm_destroy(p->shm);
    if (p->queue) wl_event_queue_destroy(p->queue);
    free(p);
}

static int pending(const struct flat_shm *p) {
    int n = 0;
    for (int i = 0; i < SLOTS; i++) n += p->slots[i].loan != NULL;
    return n;
}

static void flush_output(struct flat_shm *p) {
    if (wl_display_flush(p->display) >= 0) {
        p->flush_pending = false;
        p->flush_retries = 0;
    } else if (errno == EAGAIN) {
        p->flush_pending = true;
        ++p->flush_retries;
    } else {
        p->failed = true;
    }
}

// Reuse the registry binding and event queue between activations. Binding a
// new wl_shm for every toast or palette leaks server-side v1 resources until
// disconnect. Buffer proxies may be released only after the host is done.
static void reset_surface(struct flat_shm *p) {
    for (int i = 0; i < SLOTS; i++) {
        struct entry *slot = &p->slots[i];
        if (slot->buffer) wl_buffer_destroy(slot->buffer);
        *slot = (struct entry){0};
    }
    p->retiring = false;
    p->surface = NULL;
    p->serial = 0;
    p->stalled = 0;
}

void flat_shm_poll(struct flat_shm **state) {
    struct flat_shm *p = *state;
    if (!p || p->failed) return;
    // Process releases before asking wlroots to acquire its next target.
    if (p->flush_pending) flush_output(p);
    if (wl_display_dispatch_queue_pending(p->display, p->queue) < 0) p->failed = true;
    if (p->retiring && !pending(p) && !p->flush_pending) reset_surface(p);
}

void flat_shm_retire(struct flat_shm **state) {
    if (!*state) return;
    struct flat_shm *p = *state;
    report_damage(p);
    p->retiring = true;
    flat_shm_poll(state);
}

static struct flat_shm *start(struct wl_display *display, struct wl_surface *surface,
                              int width, int height) {
    struct flat_shm *p = calloc(1, sizeof(*p));
    if (!p) return NULL;
    p->display = display;
    p->surface = surface;
    p->width = width;
    p->height = height;
    p->queue = wl_display_create_queue(display);
    if (!p->queue) goto fail;

    // Godot has its own Wayland reader thread. Assign the event queue on a
    // wrapper *before* sending the request. Never dispatch engine events.
    struct wl_display *proxy = wl_proxy_create_wrapper(display);
    if (!proxy) goto fail;
    wl_proxy_set_queue((struct wl_proxy *)proxy, p->queue);
    struct wl_registry *registry = wl_display_get_registry(proxy);
    wl_proxy_wrapper_destroy(proxy);
    if (!registry) goto fail;
    wl_registry_add_listener(registry, &registry_events, p);
    int result = wl_display_roundtrip_queue(display, p->queue);
    wl_registry_destroy(registry);
    if (result < 0 || !p->shm) goto fail;

    return p;
fail:
    flat_shm_finish(&p);
    return NULL;
}

// Cache the proxy for each of wlroots' output buffers. Access to SHM is
// restricted to our compositor's own packed, fully painted swapchain. No
// Wayland client passes an fd or image layout to the outer compositor.
static struct entry *find_buffer(struct flat_shm *p, struct wlr_buffer *frame) {
    struct wlr_shm_attributes a;
    struct stat st;
    int length = p->width * p->height * 4;
    if (!wlr_buffer_get_shm(frame, &a) || a.format != DRM_FORMAT_ARGB8888 ||
        a.width != p->width || a.height != p->height || a.offset != 0 ||
        a.stride != p->width * 4 || fstat(a.fd, &st) < 0 || st.st_size < length)
        return NULL;
    struct entry *slot = NULL;
    for (int i = 0; i < SLOTS; i++) {
        struct entry *e = &p->slots[i];
        if (e->buffer && e->dev == st.st_dev && e->ino == st.st_ino)
            return e->loan ? NULL : e;
        if (!e->loan && (!slot || !e->buffer)) slot = e;
    }
    if (!slot) return NULL;
    struct wl_shm_pool *pool = wl_shm_create_pool(p->shm, a.fd, length);
    if (!pool) return NULL;
    // XRGB is equivalent to the normal premultiplied texture over black.
    if (slot->buffer) wl_buffer_destroy(slot->buffer);
    slot->buffer = wl_shm_pool_create_buffer(pool, 0, a.width, a.height,
                                            a.stride, WL_SHM_FORMAT_XRGB8888);
    wl_shm_pool_destroy(pool);
    if (!slot->buffer) return NULL;
    if (wl_buffer_add_listener(slot->buffer, &buffer_events, slot) < 0) {
        wl_buffer_destroy(slot->buffer);
        slot->buffer = NULL;
        return NULL;
    }
    slot->dev = st.st_dev;
    slot->ino = st.st_ino;
    return slot;
}

int flat_shm_submit(struct flat_shm **state, void *display, void *surface,
                    int width, int height, uint64_t serial,
                    struct wlr_buffer *frame, const struct pixman_box32 *damage) {
    if (!display || !surface || !frame || width <= 0 || height <= 0 ||
        width > 8192 || height > 8192 || width * height > 4096 * 2304)
        return -1;
    struct flat_shm *p = *state;
    if (!p) {
        p = *state = start(display, surface, width, height);
        if (!p) return -1;
    }
    if (display != p->display || p->failed || p->retiring) return -1;
    if (!p->surface) {
        p->surface = surface;
        p->width = width;
        p->height = height;
    }
    if (surface != p->surface || width != p->width || height != p->height ||
        p->flush_retries > 5) return -1;
    if (p->flush_pending) return 0;
    if (p->serial == serial) {
        // With the GPU swapchain paused there is no frame-end flush. A
        // stationary app can still change its cursor on the host display.
        // Drain queued requests only, without another commit or roundtrip.
        flush_output(p);
        return p->failed ? -1 : 0;
    }
    // Leave room for our front buffer and the next local paint even if
    // Weston is slow to release the prior surface. Never wait for a buffer.
    // A host release can arrive during the local Pixman paint.
    if (pending(p) >= SLOTS - 2 &&
        wl_display_dispatch_queue_pending(p->display, p->queue) < 0) return -1;
    if (pending(p) >= SLOTS - 2) {
        // The host may retire frames in batches at its next refresh. Keep
        // servicing the client and replace the pending image with the most
        // recent one. A longer stall returns to normal Godot presentation.
        return ++p->stalled <= 5 ? 0 : -1;
    }
    p->stalled = 0;
    struct entry *slot = find_buffer(p, frame);
    if (!slot) return -1;
    slot->loan = wlr_buffer_lock(frame);
    wl_surface_attach(p->surface, slot->buffer, 0, 0);
    if (wl_surface_get_version(p->surface) >= WL_SURFACE_DAMAGE_BUFFER_SINCE_VERSION) {
        pixman_box32_t area = {0, 0, width, height};
        if (p->serial && p->serial + 1 == serial) area = *damage;
        wl_surface_damage_buffer(p->surface, area.x1, area.y1, area.x2-area.x1, area.y2-area.y1);
        p->damage_pixels += (uint64_t)(area.x2-area.x1) * (area.y2-area.y1);
    } else {
        wl_surface_damage(p->surface, 0, 0, width, height);
        p->damage_pixels += (uint64_t)width * height;
    }
    ++p->frames;
    measure(p);
    wl_surface_commit(p->surface);
    flush_output(p);
    if (p->failed) return -1;
    p->serial = serial;
    return 1;
}
