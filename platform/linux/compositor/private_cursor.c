// A nested client can name a shape or provide a separate wl_surface. Its
// cursor must not be painted into the app texture. Godot owns the pointer.
#define _POSIX_C_SOURCE 200809L
#include "private_cursor.h"
#include <drm_fourcc.h>

#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <wayland-server-core.h>
#include <wlr/render/pixman.h>
#include <wlr/render/wlr_texture.h>
#include <wlr/types/wlr_buffer.h>
#include <wlr/types/wlr_compositor.h>
#include <wlr/types/wlr_cursor_shape_v1.h>
#include <wlr/types/wlr_data_device.h>
#include <wlr/types/wlr_seat.h>
#include <wlr/util/box.h>
#include <wlr/util/transform.h>

#define ARROW WP_CURSOR_SHAPE_DEVICE_V1_SHAPE_DEFAULT
#define EDGE 128

struct private_cursor {
    struct wlr_seat *seat;
    struct wl_listener focus, unmap, set_shape, set_cursor, commit, destroy;
    struct wlr_surface *surface;
    uint32_t enter_serial;
    int64_t hx, hy;
    bool dirty;
    struct pb_cursor_info info;
    unsigned long long revision;
    uint32_t pixels[EDGE * EDGE];
    uint32_t *drag_pixels;
    int drag_x, drag_y;
};

static void listen_to(struct wl_signal *signal, struct wl_listener *listener,
                      wl_notify_func_t notify) {
    listener->notify = notify;
    wl_signal_add(signal, listener);
}

static void disconnect(struct wl_listener *listener) {
    wl_list_remove(&listener->link);
    wl_list_init(&listener->link);
}

static void reset_surface(struct private_cursor *c) {
    if (!c->surface) return;
    disconnect(&c->commit);
    disconnect(&c->destroy);
    c->surface = NULL;
    c->dirty = false;
}

static void shape(struct private_cursor *c, int value) {
    if (c->info.shape == value) return;
    c->info = (struct pb_cursor_info){.shape = value};
    c->revision++;
}

static void cursor_destroy(struct wl_listener *listener, void *data) {
    (void)data;
    struct private_cursor *c = wl_container_of(listener, c, destroy);
    reset_surface(c);
    shape(c, ARROW);
}

static void cursor_commit(struct wl_listener *listener, void *data) {
    struct private_cursor *c = wl_container_of(listener, c, commit);
    struct wlr_surface *surface = data;
    c->hx -= surface->current.dx;
    c->hy -= surface->current.dy;
    c->dirty = true;
}

static void target_unmapped(struct wl_listener *listener, void *data) {
    (void)data;
    struct private_cursor *c = wl_container_of(listener, c, unmap);
    wlr_seat_pointer_clear_focus(c->seat);
}

static void pointer_focus(struct wl_listener *listener, void *data) {
    struct private_cursor *c = wl_container_of(listener, c, focus);
    struct wlr_seat_pointer_focus_change_event *event = data;
    // wlr_seat_pointer_enter sends wl_pointer.enter before focus_change.
    c->enter_serial = wl_display_get_serial(c->seat->display);
    disconnect(&c->unmap);
    if (event->new_surface)
        listen_to(&event->new_surface->events.unmap, &c->unmap, target_unmapped);
    reset_surface(c);
    shape(c, ARROW);
}

static bool current(struct private_cursor *c, struct wlr_seat_client *client, uint32_t serial) {
    return client && client == c->seat->pointer_state.focused_client &&
        serial == c->enter_serial && wlr_seat_client_validate_event_serial(client, serial);
}

static void set_cursor(struct wl_listener *listener, void *data) {
    struct private_cursor *c = wl_container_of(listener, c, set_cursor);
    struct wlr_seat_pointer_request_set_cursor_event *event = data;
    if (!current(c, event->seat_client, event->serial)) return;
    reset_surface(c);
    if (!event->surface) {
        shape(c, -1);
        return;
    }
    c->surface = event->surface;
    c->hx = event->hotspot_x;
    c->hy = event->hotspot_y;
    c->dirty = true;
    listen_to(&c->surface->events.commit, &c->commit, cursor_commit);
    listen_to(&c->surface->events.destroy, &c->destroy, cursor_destroy);
}

static void set_shape(struct wl_listener *listener, void *data) {
    struct private_cursor *c = wl_container_of(listener, c, set_shape);
    struct wlr_cursor_shape_manager_v1_request_set_shape_event *event = data;
    if (event->device_type != WLR_CURSOR_SHAPE_MANAGER_V1_DEVICE_TYPE_POINTER ||
        !current(c, event->seat_client, event->serial)) return;
    reset_surface(c);
    shape(c, event->shape);
}

struct private_cursor *private_cursor_create(struct wlr_seat *seat) {
    // The bridge understands the 34 shapes in version 1.
    struct wlr_cursor_shape_manager_v1 *manager =
        wlr_cursor_shape_manager_v1_create(seat->display, 1);
    if (!manager) return NULL;
    struct private_cursor *c = calloc(1, sizeof(*c));
    if (!c) return NULL;
    c->seat = seat;
    shape(c, ARROW);
    wl_list_init(&c->unmap.link);
    listen_to(&seat->pointer_state.events.focus_change, &c->focus, pointer_focus);
    listen_to(&seat->events.request_set_cursor, &c->set_cursor, set_cursor);
    listen_to(&manager->events.request_set_shape, &c->set_shape, set_shape);
    return c;
}

void private_cursor_destroy(struct private_cursor *c) {
    if (!c) return;
    reset_surface(c);
    disconnect(&c->unmap);
    disconnect(&c->focus);
    disconnect(&c->set_cursor);
    disconnect(&c->set_shape);
    free(c->drag_pixels);
    free(c);
}

void private_cursor_dispatch(struct private_cursor *c) {
    struct wlr_drag *drag = c->seat->drag;
    if (!drag && c->drag_pixels) {
        free(c->drag_pixels);
        c->drag_pixels = NULL;
    }
    if (drag && drag->icon && !wl_list_empty(&drag->icon->surface->current.frame_callback_list)) {
        struct timespec time;
        clock_gettime(CLOCK_MONOTONIC, &time);
        wlr_surface_send_frame_done(drag->icon->surface, &time);
    }
    // A progress cursor can animate even on a completely static app.
    if (!c->surface || wl_list_empty(&c->surface->current.frame_callback_list)) return;
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    wlr_surface_send_frame_done(c->surface, &now);
}

// Map the three basis points from logical surface coordinates back to the
// buffer. Pixman can then sample cropped, transformed and HiDPI cursors.
static bool sample(struct wlr_surface *s, pixman_image_t *src, uint32_t *pixels) {
    int w = s->current.width, h = s->current.height;
    struct wlr_fbox box;
    wlr_surface_get_buffer_source_box(s, &box);
    if (!(box.x >= 0 && box.y >= 0 && box.width > 0 && box.height > 0 &&
          box.x + box.width <= pixman_image_get_width(src) &&
          box.y + box.height <= pixman_image_get_height(src))) return false;
    struct wlr_fbox a = {0}, b = {.x = 1}, d = {.y = 1};
    enum wl_output_transform inv = wlr_output_transform_invert(s->current.transform);
    wlr_fbox_transform(&a, &a, inv, 1, 1);
    wlr_fbox_transform(&b, &b, inv, 1, 1);
    wlr_fbox_transform(&d, &d, inv, 1, 1);
    struct pixman_f_transform map = {{
        {(b.x-a.x)*box.width/w, (d.x-a.x)*box.width/h, box.x+a.x*box.width},
        {(b.y-a.y)*box.height/w, (d.y-a.y)*box.height/h, box.y+a.y*box.height},
        {0, 0, 1}
    }};
    struct pixman_transform fixed;
    if (!pixman_transform_from_pixman_f_transform(&fixed, &map) ||
        !pixman_image_set_transform(src, &fixed) ||
        !pixman_image_set_filter(src, PIXMAN_FILTER_BILINEAR, NULL, 0)) return false;
    pixman_image_t *dest = pixman_image_create_bits_no_clear(PIXMAN_a8b8g8r8, w, h, pixels, w*4);
    if (!dest) return false;
    // Pixman returns void, including on internal allocation failure.
    memset(pixels, 0, (size_t)w * h * 4);
    pixman_image_composite32(PIXMAN_OP_SRC, src, NULL, dest, 0, 0, 0, 0, 0, 0, w, h);
    pixman_image_unref(dest);
    return true;
}

// A GPU renderer keeps client images in textures. Read the cursor back.
static bool copy_texture(struct wlr_surface *s, struct wlr_texture *texture, uint32_t *pixels) {
    int w = (int)texture->width, h = (int)texture->height;
    if (w <= 0 || h <= 0 || w > 4096 || h > 4096) return false;
    uint32_t *data = malloc((size_t)w * h * 4);
    if (!data) return false;
    bool ok = false;
    if (wlr_texture_read_pixels(texture, &(struct wlr_texture_read_pixels_options){
            .data = data, .format = DRM_FORMAT_ARGB8888, .stride = (uint32_t)w * 4,
            .src_box = {0, 0, w, h}})) {
        pixman_image_t *src = pixman_image_create_bits_no_clear(PIXMAN_a8r8g8b8, w, h, data, w * 4);
        if (src) {
            ok = sample(s, src, pixels);
            pixman_image_unref(src);
        }
    }
    free(data);
    return ok;
}

static bool copy_image(struct wlr_surface *s, uint32_t *pixels) {
    struct wlr_texture *texture = wlr_surface_get_texture(s);
    if (!texture) return false;
    if (!wlr_texture_is_pixman(texture)) return copy_texture(s, texture, pixels);
    struct wlr_buffer *buf = s->buffer->source;
    if (!buf || buf->width <= 0 || buf->height <= 0 ||
        buf->width > 4096 || buf->height > 4096) return false;
    // Never cache a pointer into client SHM. A pool can be resized between
    // frames. Keep the read inside wlroots' protected access interval.
    void *data;
    uint32_t format;
    size_t stride;
    if (!wlr_buffer_begin_data_ptr_access(buf, WLR_BUFFER_DATA_PTR_ACCESS_READ,
                                         &data, &format, &stride)) return false;
    bool ok = false;
    pixman_format_code_t fmt = pixman_image_get_format(wlr_pixman_texture_get_image(texture));
    if (data && stride <= (size_t)INT_MAX / buf->height && stride % 4 == 0 &&
        stride >= (size_t)buf->width * PIXMAN_FORMAT_BPP(fmt) / 8) {
        pixman_image_t *src = pixman_image_create_bits_no_clear(fmt, buf->width, buf->height,
                                                               data, (int)stride);
        if (src) {
            ok = sample(s, src, pixels);
            pixman_image_unref(src);
        }
    }
    wlr_buffer_end_data_ptr_access(buf);
    return ok;
}

static int hotspot(int64_t value, int limit) {
    return value < 0 ? 0 : value >= limit ? limit - 1 : (int)value;
}

static void straight_alpha(uint32_t *pixels, int w, int h) {
    // wl_shm colors are premultiplied. The game expects straight RGBA8.
    unsigned char *p = (unsigned char *)pixels;
    size_t size = (size_t)w * h * 4;
    for (size_t i = 0; i < size; i += 4) {
        unsigned a = p[i+3];
        if (a == 255) continue;
        for (int j = 0; j < 3; j++) {
            unsigned v = p[i+j];
            p[i+j] = a == 0 ? 0 : v >= a ? 255 : (v * 255 + a/2) / a;
        }
    }
}

unsigned long long private_drag_image(struct private_cursor *c,
        unsigned long long known, struct pb_cursor_info *out) {
    struct wlr_drag *drag = c->seat->drag;
    if (!drag) return 0;
    if (!drag->icon) return 1;
    struct wlr_surface *surface = drag->icon->surface;
    if (!surface->buffer) return 1;
    int w = surface->current.width, h = surface->current.height;
    if (w < 1 || h < 1 || w > 1024 || h > 1024) return 1;
    unsigned long long revision = (unsigned long long)surface->current.seq + 2;
    if (known == revision && c->drag_pixels) return revision;
    // The client may provide a real tab snapshot. Keep no references to
    // client memory. Only copy the separate icon when it has a new commit.
    uint32_t *pixels = realloc(c->drag_pixels, (size_t)w * h * 4);
    if (!pixels) return 1;
    c->drag_pixels = pixels;
    if (!copy_image(surface, pixels)) return 1;
    straight_alpha(pixels, w, h);
    int64_t x = known <= 1 ? 0 : c->drag_x;
    int64_t y = known <= 1 ? 0 : c->drag_y;
    c->drag_x = hotspot(x - surface->current.dx, w);
    c->drag_y = hotspot(y - surface->current.dy, h);
    *out = (struct pb_cursor_info){
        .width = w, .height = h, .hotspot_x = c->drag_x, .hotspot_y = c->drag_y,
        .rgba = (const unsigned char *)pixels,
    };
    return revision;
}

static void refresh(struct private_cursor *c) {
    c->dirty = false;
    struct wlr_surface *s = c->surface;
    if (!s->buffer) {
        shape(c, -1);
        return;
    }
    int w = s->current.width, h = s->current.height;
    uint32_t pixels[EDGE * EDGE];
    if (w < 1 || h < 1 || w > EDGE || h > EDGE || !copy_image(s, pixels)) {
        shape(c, ARROW);
        return;
    }
    size_t size = (size_t)w * h * 4;
    straight_alpha(pixels, w, h);
    int x = hotspot(c->hx, w), y = hotspot(c->hy, h);
    if (c->info.shape == 0 && c->info.width == w && c->info.height == h &&
        c->info.hotspot_x == x && c->info.hotspot_y == y &&
        memcmp(pixels, c->pixels, size) == 0) return;
    memcpy(c->pixels, pixels, size);
    c->info = (struct pb_cursor_info){0, w, h, x, y, (const unsigned char *)c->pixels};
    c->revision++;
}

unsigned long long private_cursor_read(struct private_cursor *c,
        unsigned long long known, struct pb_cursor_info *out) {
    if (c->dirty) refresh(c);
    if (known != c->revision) *out = c->info;
    return c->revision;
}
