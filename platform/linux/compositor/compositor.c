// One private Wayland display per app, with a scene per top-level.
// No screen recording, external window lookup or global seat.
#define _POSIX_C_SOURCE 200809L
#include "private_views.h"
#include <wlr/util/edges.h>

uint32_t pb_wlroots_version(void) {
    return (wlr_version_get_major() << 16) | (wlr_version_get_minor() << 8) |
        wlr_version_get_micro();
}

static uint64_t monotonic_ns(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (uint64_t)now.tv_sec * 1000000000 + now.tv_nsec;
}

static uint32_t milliseconds(void) {
    return (uint32_t)(monotonic_ns() / 1000000);
}

#define COVERED_INTERVAL_NS 100000000ULL
#define FRAME_JITTER_NS 500000ULL
#define KEY_REPLY_NS 4000000ULL
#define KEY_COOLDOWN_NS 24000000ULL

static bool valid_size(int width, int height) {
    return width > 0 && height > 0 && width <= 8192 && height <= 8192 &&
           width * height <= 8192 * 4320;
}

static void listen_to(struct wl_signal *signal, struct wl_listener *listener,
                      wl_notify_func_t callback) {
    listener->notify = callback;
    wl_signal_add(signal, listener);
}

// wlroots expresses the virtual output's rate in mHz. The development
// presenter passes its actual monitor refresh, without changing the host.
static int client_refresh(void) {
    const char *value = getenv("PUFFIN_APP_HZ");
    if (!value || !*value) return 60000;
    char *end = NULL;
    long hz = strtol(value, &end, 10);
    return *end || hz < 30 || hz > 240 ? 60000 : (int)hz * 1000;
}

static bool set_mode(struct server *s, int width, int height) {
    if (!valid_size(width, height)) return false;
    struct wlr_output_state state;
    wlr_output_state_init(&state);
    wlr_output_state_set_enabled(&state, true);
    wlr_output_state_set_custom_mode(&state, width, height, client_refresh());
    // On little endian, ARGB means BGRA bytes. Most Linux clients submit
    // ARGB/XRGB. Avoid Pixman's expensive channel conversion on every pixel.
    wlr_output_state_set_render_format(&state, s->render_format);
    bool ok = wlr_output_commit_state(s->output, &state);
    wlr_output_state_finish(&state);
    return ok;
}

void view_release_frame(struct server *s) {
    if (!s->front) return;
    if (s->pixels) wlr_buffer_end_data_ptr_access(s->front);
    wlr_buffer_unlock(s->front);
    s->front = NULL;
    s->pixels = NULL;
}

static void presented(struct wl_listener *listener, void *data) {
    struct server *s = wl_container_of(listener, s, presented);
    const struct wlr_output_event_commit *commit = data;
    // A modeset can submit a temporary blank buffer before the next scene
    // paint. Keep the last complete frame until the new geometry is ready.
    if (!s->painting || !(commit->state->committed & WLR_OUTPUT_STATE_BUFFER) ||
        !commit->state->buffer) return;
    struct wlr_buffer *buffer = commit->state->buffer;
    // Damage is relative to the immediately preceding scene commit, not to
    // this particular swapchain image. The host falls back to full damage
    // whenever presentation skipped a serial, switched modes or resized.
    pixman_box32_t damage = {0, 0, buffer->width, buffer->height};
    if (commit->state->committed & WLR_OUTPUT_STATE_DAMAGE) {
        const pixman_box32_t *box = pixman_region32_extents(&commit->state->damage);
        if (box->x1 >= 0 && box->y1 >= 0 && box->x2 <= buffer->width &&
            box->y2 <= buffer->height && box->x1 < box->x2 && box->y1 < box->y2)
            damage = *box;
    }
    // A GPU image is not CPU-addressable. Read its damage back to SHM.
    // The next poll publishes it, once the GPU has finished, unless a key
    // press is waiting for its echo.
    if (s->root->gpu) {
        if (!gpu_frames_begin(s, buffer, &damage) ||
            (s->sync_reads && !gpu_frames_complete(s, true))) {
            fprintf(stderr, "puffin: GPU frame readback failed\n");
            s->failed = true;
        }
        return;
    }
    view_release_frame(s);
    s->front = wlr_buffer_lock(buffer);
    s->serial++;
    s->damage = damage;
}

static void frame(struct wl_listener *listener, void *data) {
    (void)data;
    struct server *s = wl_container_of(listener, s, frame);
    if (s->destroying || !s->main || s->failed) return;
    // Keep wl_display dispatch running at full speed. Only defer expensive
    // scene painting and animation callbacks, never input, titles, close or
    // the initial frame. Headless frame timers are one-shot. Remember a
    // skipped frame so dispatch() can explicitly service it when due.
    uint64_t now_ns = monotonic_ns();
    if (s->covered && s->front && now_ns - s->last_frame_ns < COVERED_INTERVAL_NS) {
        s->deferred = true;
        return;
    }
    s->deferred = false;
    s->last_frame_ns = now_ns;
    // Keep the virtual monitor's phase. At 68 game ticks/s a 60 Hz timer
    // expires on tick 2. Starting a new interval from that late tick would
    // keep missing every odd tick and cap a busy client at 34 updates/s.
    // Rebase after a pause or an early modeset. Never accumulate a backlog.
    uint64_t interval = 1000000000000ULL / (s->output->refresh > 0 ?
        s->output->refresh : 60000);
    if (s->covered || now_ns >= s->next_frame_ns + interval ||
        now_ns + FRAME_JITTER_NS < s->next_frame_ns)
        s->next_frame_ns = now_ns;
    s->next_frame_ns += interval;
    // wlroots skips undamaged scenes. Frame callbacks pace animations and
    // allow the client to reuse its submitted buffers.
    s->painting = true;
    bool committed = wlr_scene_output_commit(s->scene_output, NULL);
    s->painting = false;
    if (!committed) {
        s->failed = true;
        return;
    }
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    wlr_scene_output_send_frame_done(s->scene_output, &now);
}

static void update_focus(struct server *s) {
    if (s->root->destroying || s->destroying) return;
    bool active = s->top && s->focused;
    struct window *win;
    wl_list_for_each(win, &s->windows, link) {
        if (!win->surface->mapped) continue;
        bool activate = active && win == s->top;
#if PB_HAVE_X11
        if (win->xsurface) {
            // Xwayland resolves mouse clicks against its own stacking order.
            // Siblings occupy independent game scenes but may share X (0,0).
            bool raise_window = activate && !win->xsurface->override_redirect;
            if (raise_window)
                wlr_xwayland_surface_restack(win->xsurface, NULL, XCB_STACK_MODE_ABOVE);
            wlr_xwayland_surface_activate(win->xsurface, activate);
            if (raise_window && s->seat->keyboard_state.focused_surface != win->surface)
                x11_sync_focus(s->root->x11);
            continue;
        }
#endif
        if (win->toplevel->scheduled.activated != activate)
            wlr_xdg_toplevel_set_activated(win->toplevel, activate);
    }
    if (active) {
        struct wlr_keyboard *kb = &s->root->keyboard;
        wlr_seat_keyboard_notify_enter(s->seat, s->top->surface,
            kb->keycodes, kb->num_keycodes, &kb->modifiers);
    } else if (s->root->active == s) {
        wlr_seat_keyboard_notify_clear_focus(s->seat);
        wlr_seat_pointer_notify_clear_focus(s->seat);
    }
}

static void layout(struct window *win) {
    struct server *s = win->server;
    struct wlr_box box = {0};
    int offset_x = 0, offset_y = 0;
    if (win->toplevel) {
        struct wlr_xdg_surface *xdg = win->toplevel->base;
        box = xdg->geometry;
        const struct wlr_box *requested = &xdg->current.geometry;
        if (win == s->main && requested->width == s->width && requested->height == s->height &&
                (box.width != requested->width || box.height != requested->height)) {
            // Chromium can commit the new window geometry with its old buffer.
            // wlroots keeps that clamped geometry even after the new buffer arrives.
            struct wlr_box extents;
            wlr_surface_get_extents(win->surface, &extents);
            if (wlr_box_contains_box(&extents, requested)) {
                // The scene tree still uses the clamped geometry's origin.
                offset_x = box.x - requested->x;
                offset_y = box.y - requested->y;
                box = *requested;
            } else if (s->front && !(win->surface->current.committed & (
                    WLR_SURFACE_STATE_BUFFER | WLR_SURFACE_STATE_VIEWPORT |
                    WLR_SURFACE_STATE_SCALE | WLR_SURFACE_STATE_TRANSFORM))) {
                // An acknowledged geometry on the old buffer cannot fill
                // the requested viewport. Retain the last complete output
                // until its buffer or sampling changes.
                return;
            }
        }
    } else {
        box.width = win->surface->current.width;
        box.height = win->surface->current.height;
    }
    if (!valid_size(box.width, box.height)) {
        s->failed = true;
        return;
    }
    if (win == s->main) {
        // Terminals round configure requests down to whole cells. Preserve
        // the requested canvas for a sub-cell gap, without scaling text.
        // Larger differences are real geometry changes (fixed/min sizes).
        int width = box.width, height = box.height;
        if (s->terminal_grid && s->width >= width && s->height >= height &&
            s->width - width < 32 && s->height - height < 48) {
            width = s->width;
            height = s->height;
        }
        if (width != s->output->width || height != s->output->height) {
            if (!set_mode(s, width, height)) {
                s->failed = true;
                return;
            }
            // The first frame in the new mode can run on this dispatch.
            s->next_frame_ns = 0;
        }
        wlr_scene_node_set_position(&win->tree->node, (width - box.width) / 2 + offset_x,
                                    (height - box.height) / 2 + offset_y);
    }
#if PB_HAVE_X11
    else if (win->xsurface) {
        // X11 popups have absolute coordinates in this private screen.
        wlr_scene_node_set_position(&win->tree->node, win->xsurface->x, win->xsurface->y);
    }
#endif
    else {
        int x = (s->output->width - box.width) / 2;
        int y = (s->output->height - box.height) / 2;
        wlr_scene_node_set_position(&win->tree->node, x > 0 ? x : 0, y > 0 ? y : 0);
    }
}

static void configure_decoration(struct window *win) {
    if (win->decoration && win->toplevel->base->initialized)
        wlr_xdg_toplevel_decoration_v1_set_mode(win->decoration,
            WLR_XDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
}

static void window_commit(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, commit);
    // Since wlroots 0.18, role creation precedes the client's first
    // bufferless commit. Only that commit permits the initial configure.
    if (win->toplevel && win->toplevel->base->initial_commit) {
        struct server *s = win->server;
        if (!s->main && !win->toplevel->parent)
            wlr_xdg_toplevel_set_size(win->toplevel, s->width, s->height);
        // Every client edge meets the host frame, even when it floats on the island.
        // Tell clients to omit their own corner rounding and shadows from the first frame.
        wlr_xdg_toplevel_set_tiled(win->toplevel, WLR_EDGE_TOP | WLR_EDGE_RIGHT |
                                                 WLR_EDGE_BOTTOM | WLR_EDGE_LEFT);
        wlr_xdg_toplevel_set_activated(win->toplevel, s->focused);
        if (win->toplevel->requested.fullscreen)
            wlr_xdg_toplevel_set_fullscreen(win->toplevel, true);
        configure_decoration(win);
    }
    if (win->surface->mapped) layout(win);
}

#if PB_HAVE_X11
static int x11_dimension(int size, int min, int max) {
    if (min > 0 && size < min) return min;
    // Qt can leave the sign-in window's maximum in place when it raises
    // the minimum for the main window. Ignore the conflicting upper bound.
    if (max > 0 && max >= min && size > max) return max;
    return size;
}

static void x11_constrain_size(const struct window *win, int *width, int *height) {
    const xcb_size_hints_t *hints = win->xsurface->size_hints;
    if (!hints) return;
    bool has_min = hints->flags & XCB_ICCCM_SIZE_HINT_P_MIN_SIZE;
    bool has_max = (hints->flags & XCB_ICCCM_SIZE_HINT_P_MAX_SIZE) &&
        !view_ignores_x11_max_size(win->server);
    *width = x11_dimension(*width, has_min ? hints->min_width : 0, has_max ? hints->max_width : 0);
    *height = x11_dimension(*height, has_min ? hints->min_height : 0, has_max ? hints->max_height : 0);
}

static void x11_configure(struct window *win, int x, int y, int w, int h) {
    struct wlr_xwayland_surface *surface = win->xsurface;
    if (win == win->server->main && !surface->override_redirect) {
        x = y = 0;
        x11_constrain_size(win, &w, &h);
    }
    if (valid_size(w, h)) wlr_xwayland_surface_configure(surface, x, y, w, h);
}
#endif

static bool is_popup(struct window *win) {
#if PB_HAVE_X11
    return win->xsurface && win->xsurface->override_redirect;
#else
    (void)win;
    return false;
#endif
}

static void window_map(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, map);
    struct server *s = view_assign(win, is_popup(win));
    if (!s) {
        wl_client_post_no_memory(wl_resource_get_client(win->surface->resource));
        return;
    }
    if (s->main && is_popup(win)) {
        wlr_scene_node_raise_to_top(&win->tree->node);
        return;
    }
    if (!s->main || is_popup(s->main)) {
        s->main = win;
        ++s->generation;
#if PB_HAVE_X11
        if (win->xsurface && !is_popup(win)) x11_configure(win, 0, 0, s->width, s->height);
#endif
    }
    s->top = win;
    wlr_scene_node_raise_to_top(&win->tree->node);
    update_focus(s);
}

static void window_unmap(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, unmap);
    struct server *s = win->server;
    if (s->root->destroying || s->destroying) return;
    if (s != s->root) wlr_surface_send_leave(win->surface, s->root->output);
    if (s->main == win) {
        s->move_requested = false;
        s->main = NULL;
        ++s->generation;
    }
    if (s->top == win) s->top = NULL;
    struct window *other;
    wl_list_for_each(other, &s->windows, link) {
        if (other == win || !other->surface->mapped || is_popup(other)) continue;
        if (!s->top) s->top = other;
        if (!s->main) s->main = other;
    }
    if (!s->main) view_release_frame(s);
    else layout(s->main);
    update_focus(s);
}

static void forget_decoration(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, decoration_destroy);
    wl_list_remove(&win->decoration_destroy.link);
    wl_list_remove(&win->decoration_request.link);
    win->decoration = NULL;
}

static void window_destroy(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, destroy);
    if (win->decoration) forget_decoration(&win->decoration_destroy, NULL);
    wl_list_remove(&win->map.link);
    wl_list_remove(&win->unmap.link);
    wl_list_remove(&win->commit.link);
    wl_list_remove(&win->destroy.link);
    wl_list_remove(&win->minimize.link);
    wl_list_remove(&win->move.link);
    wl_list_remove(&win->maximize.link);
    wl_list_remove(&win->fullscreen.link);
    wl_list_remove(&win->link);
    free(win);
}

static void minimize(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, minimize);
#if PB_HAVE_X11
    if (win->xsurface) {
        if (!((struct wlr_xwayland_minimize_event *)data)->minimize) return;
        // The game owns the shelf. Keep X11 mapped, like native Wayland.
        wlr_xwayland_surface_set_minimized(win->xsurface, false);
    }
#endif
    // A monitor owns the main toplevel and its transient dialogs. Leave
    // them mapped so a restore never has to relaunch the application.
    if (win == win->server->main || win == win->server->top)
        win->server->minimize_requested = true;
}

static void request_move(struct wl_listener *listener, void *data) {
    struct window *win = wl_container_of(listener, win, move);
    struct wlr_xdg_toplevel_move_event *event = data;
    struct server *s = win->server;
    struct wlr_seat_pointer_state *pointer = &s->seat->pointer_state;
    struct wlr_surface *origin = pointer->focused_surface;
    if (s->main != win || !s->focused || s->seat->drag || pointer->grab != pointer->default_grab ||
        pointer->button_count != 1 || pointer->grab_button != BTN_LEFT ||
        event->seat != pointer->focused_client || !origin ||
        wlr_surface_get_root_surface(origin) != win->surface ||
        !wlr_seat_validate_pointer_grab_serial(s->seat, origin, event->serial)) return;
    s->move_requested = true;
}

static void maximize(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, maximize);
    // The game owns display placement and size. Always acknowledge client
    // requests, even when they cannot change that policy.
    if (win->toplevel->base->initialized)
        wlr_xdg_surface_schedule_configure(win->toplevel->base);
}

static void fullscreen(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, fullscreen);
    if (win->toplevel->base->initialized)
        wlr_xdg_toplevel_set_fullscreen(win->toplevel, win->toplevel->requested.fullscreen);
}

struct popup {
    struct wlr_xdg_popup *role;
    struct wl_listener commit, destroy;
};

static void popup_commit(struct wl_listener *listener, void *data) {
    (void)data;
    struct popup *popup = wl_container_of(listener, popup, commit);
    if (!popup->role->base->initial_commit) return;
    struct wlr_scene_tree *tree = popup->role->base->data;
    struct server *s = tree->node.data;
    struct wlr_box bounds = { .width = s->output->width, .height = s->output->height };
    wlr_xdg_popup_unconstrain_from_box(popup->role, &bounds);
}

static void popup_destroy(struct wl_listener *listener, void *data) {
    (void)data;
    struct popup *popup = wl_container_of(listener, popup, destroy);
    wl_list_remove(&popup->commit.link);
    wl_list_remove(&popup->destroy.link);
    free(popup);
}

static void new_popup(struct wl_listener *listener, void *data) {
    struct server *s = wl_container_of(listener, s, new_popup);
    struct wlr_xdg_popup *role = data;
    if (!role->parent) return;
    struct wlr_xdg_surface *owner = wlr_xdg_surface_try_from_wlr_surface(role->parent);
    if (!owner || !owner->data) return;
    struct wlr_scene_tree *parent = owner->data;
    struct popup *popup = calloc(1, sizeof(*popup));
    struct wlr_scene_tree *tree = popup ? wlr_scene_xdg_surface_create(parent, role->base) : NULL;
    if (!tree) {
        free(popup);
        wl_resource_post_no_memory(role->resource);
        return;
    }
    tree->node.data = parent->node.data ? parent->node.data : s;
    role->base->data = tree;
    popup->role = role;
    listen_to(&role->base->surface->events.commit, &popup->commit, popup_commit);
    listen_to(&role->events.destroy, &popup->destroy, popup_destroy);
}

static void new_xdg(struct wl_listener *listener, void *data) {
    struct server *s = wl_container_of(listener, s, new_xdg);
    struct wlr_xdg_toplevel *toplevel = data;
    struct wlr_xdg_surface *xdg = toplevel->base;
    struct wlr_scene_tree *parent = &s->scene->tree;
    struct window *win = calloc(1, sizeof(*win));
    if (!win || !(win->tree = wlr_scene_xdg_surface_create(parent, xdg))) {
        free(win);
        s->failed = true;
        return;
    }
    xdg->data = win->tree;
    win->server = s;
    win->toplevel = toplevel;
    win->surface = xdg->surface;
    wl_list_insert(&s->windows, &win->link);
    listen_to(&xdg->surface->events.map, &win->map, window_map);
    listen_to(&xdg->surface->events.unmap, &win->unmap, window_unmap);
    listen_to(&xdg->surface->events.commit, &win->commit, window_commit);
    listen_to(&toplevel->events.destroy, &win->destroy, window_destroy);
    listen_to(&toplevel->events.request_minimize, &win->minimize, minimize);
    listen_to(&toplevel->events.request_move, &win->move, request_move);
    listen_to(&toplevel->events.request_maximize, &win->maximize, maximize);
    listen_to(&toplevel->events.request_fullscreen, &win->fullscreen, fullscreen);
}

#if PB_HAVE_X11
static void x11_geometry(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, geometry);
    if (win->surface && win->surface->mapped) layout(win);
}

static void x11_request(struct wl_listener *listener, void *data) {
    struct window *win = wl_container_of(listener, win, configure);
    struct wlr_xwayland_surface_configure_event *ev = data;
    x11_configure(win, ev->x, ev->y, ev->width, ev->height);
}

static void x11_size_hints(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, size_hints);
    struct server *s = win->server;
    struct wlr_xwayland_surface *surface = win->xsurface;
    if (s->main != win || !win->surface || !win->surface->mapped || surface->override_redirect) return;
    int width = surface->width, height = surface->height;
    x11_constrain_size(win, &width, &height);
    // Apply new limits to an existing window while retaining the game size
    // that was requested before the app supplied its earlier constraints.
    if (width != surface->width || height != surface->height)
        x11_configure(win, 0, 0, s->width, s->height);
}

static void x11_associate(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, associate);
    struct server *s = win->server;
    x11_recheck_events(s->root->x11);
    struct wlr_surface *surface = win->xsurface->surface;
    win->tree = wlr_scene_subsurface_tree_create(&s->scene->tree, surface);
    if (!win->tree) {
        s->failed = true;
        return;
    }
    win->surface = surface;
    wl_list_insert(&s->windows, &win->link);
    listen_to(&surface->events.map, &win->map, window_map);
    listen_to(&surface->events.unmap, &win->unmap, window_unmap);
    listen_to(&surface->events.commit, &win->commit, window_commit);
}

static void x11_dissociate(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, dissociate);
    if (!win->surface) return;
    // An X11 window can acquire a different wl_surface after a remap.
    // wlroots unmaps first and owns the scene tree until surface release.
    wl_list_remove(&win->map.link);
    wl_list_remove(&win->unmap.link);
    wl_list_remove(&win->commit.link);
    wl_list_remove(&win->link);
    win->surface = NULL;
    win->tree = NULL;
    win->server = win->server->root;
}

static void x11_window_destroy(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, destroy);
    wl_list_remove(&win->associate.link);
    wl_list_remove(&win->dissociate.link);
    wl_list_remove(&win->configure.link);
    wl_list_remove(&win->geometry.link);
    wl_list_remove(&win->size_hints.link);
    wl_list_remove(&win->minimize.link);
    wl_list_remove(&win->destroy.link);
    free(win);
}

static void new_x11(struct wl_listener *listener, void *data) {
    struct server *s = wl_container_of(listener, s, new_x11);
    struct wlr_xwayland_surface *surface = data;
    struct window *win = calloc(1, sizeof(*win));
    if (!win) {
        s->failed = true;
        return;
    }
    win->server = s;
    win->xsurface = surface;
    listen_to(&surface->events.associate, &win->associate, x11_associate);
    listen_to(&surface->events.dissociate, &win->dissociate, x11_dissociate);
    listen_to(&surface->events.request_configure, &win->configure, x11_request);
    listen_to(&surface->events.set_geometry, &win->geometry, x11_geometry);
    listen_to(&surface->events.set_size_hints, &win->size_hints, x11_size_hints);
    listen_to(&surface->events.request_minimize, &win->minimize, minimize);
    listen_to(&surface->events.destroy, &win->destroy, x11_window_destroy);
}
#endif

static void decoration_request(struct wl_listener *listener, void *data) {
    (void)data;
    struct window *win = wl_container_of(listener, win, decoration_request);
    configure_decoration(win);
}

static void decorate(struct wl_listener *listener, void *data) {
    (void)listener;
    struct wlr_xdg_toplevel_decoration_v1 *decoration = data;
    struct wl_listener *destroy = wl_signal_get(&decoration->toplevel->events.destroy, window_destroy);
    if (!destroy) return;
    struct window *win = wl_container_of(destroy, win, destroy);
    win->decoration = decoration;
    listen_to(&decoration->events.destroy, &win->decoration_destroy, forget_decoration);
    listen_to(&decoration->events.request_mode, &win->decoration_request, decoration_request);
    configure_decoration(win);
}

static void selection(struct wl_listener *listener, void *data) {
    struct server *s = wl_container_of(listener, s, selection);
    struct wlr_seat_request_set_selection_event *ev = data;
    clipboard_request(&s->clipboard, s->seat, ev, s->active != NULL);
}

int pb_clipboard_join(void *server, void *clipboard) {
    struct server *s = server;
    return s && clipboard_join(&s->clipboard, s->seat, clipboard);
}

int pb_clipboard_offer(void *server, int png, const void *data, size_t size) {
    struct server *s = server;
    return s && s->focused && clipboard_offer(&s->root->clipboard, png, data, size);
}

static bool setup_seat(struct server *s) {
    s->seat = wlr_seat_create(s->display, "puffin");
    if (!s->seat) return false;
    static const struct wlr_keyboard_impl impl = { .name = "Puffin keyboard" };
    wlr_keyboard_init(&s->keyboard, &impl, impl.name);
    s->have_keyboard = true;
    struct xkb_context *ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    if (!ctx) return false;
    struct xkb_keymap *keymap = xkb_keymap_new_from_names(ctx, NULL,
        XKB_KEYMAP_COMPILE_NO_FLAGS);
    xkb_context_unref(ctx);
    if (!keymap) return false;
    bool ok = wlr_keyboard_set_keymap(&s->keyboard, keymap);
    xkb_keymap_unref(keymap);
    if (!ok) return false;
    wlr_keyboard_set_repeat_info(&s->keyboard, 30, 440);
    wlr_seat_set_keyboard(s->seat, &s->keyboard);
    wlr_seat_set_capabilities(s->seat, WL_SEAT_CAPABILITY_POINTER |
        WL_SEAT_CAPABILITY_KEYBOARD);
    listen_to(&s->seat->events.request_start_drag, &s->drag_request, view_start_drag);
    listen_to(&s->seat->events.request_set_selection, &s->selection, selection);
    s->cursor = private_cursor_create(s->seat);
    return s->cursor != NULL;
}

static bool setup_socket(struct server *s) {
    const char *runtime = getenv("XDG_RUNTIME_DIR");
    if (!runtime || *runtime != '/') return false;
    char dir[sizeof(s->directory)];
    int len = snprintf(dir, sizeof(dir), "%s/puffin-XXXXXX", runtime);
    if (len <= 0 || len + sizeof("/wayland") > sizeof(s->socket_path) ||
        !mkdtemp(dir)) return false;
    memcpy(s->directory, dir, len + 1);
    memcpy(s->socket_path, dir, len);
    memcpy(s->socket_path + len, "/wayland", sizeof("/wayland"));
    return wl_display_add_socket(s->display, s->socket_path) == 0;
}

bool view_start_output(struct server *s) {
    s->scene = wlr_scene_create();
    if (!s->scene) return false;
    // All views share one X11 stack. Leave ordering to update_focus so a
    // background scene resize cannot raise its window over the active view.
    s->scene->restack_xwayland_surfaces = false;
    s->output = wlr_headless_add_output(s->backend, s->width, s->height);
    if (!s->output || !wlr_output_init_render(s->output, s->allocator, s->renderer) ||
        !set_mode(s, s->width, s->height)) return false;
    // Never hand out raw client buffers. Their format, stride, lifetime and
    // damage are under application control. Even single-plane clients are
    // composited into the same private target as popups and subsurfaces.
    wlr_output_lock_attach_render(s->output, true);
    // One wl_output per display. Private render targets must not show up
    // as extra physical monitors in applications.
    if (s == s->root) wlr_output_create_global(s->output, s->display);
    s->scene_output = wlr_scene_output_create(s->scene, s->output);
    if (!s->scene_output) return false;
    listen_to(&s->output->events.frame, &s->frame, frame);
    listen_to(&s->output->events.commit, &s->presented, presented);
    return true;
}

void view_stop_output(struct server *s) {
    if (s->frame.link.prev) wl_list_remove(&s->frame.link);
    if (s->presented.link.prev) wl_list_remove(&s->presented.link);
    if (s->scene) wlr_scene_node_destroy(&s->scene->tree.node);
    if (s->output) wlr_output_destroy(s->output);
    gpu_frames_finish(s);
}

static void *create_display(int width, int height, uint32_t render_format) {
    if (!valid_size(width, height)) return NULL;
    struct server *s = calloc(1, sizeof(*s));
    if (!s) return NULL;
    s->root = s;
    s->id = s->next_id = 1;
    s->claimed = true;
    wl_list_init(&s->views);
    wl_list_init(&s->windows);
    s->width = width;
    s->height = height;
    s->render_format = render_format;
    s->display = wl_display_create();
    if (!s->display) goto fail;
    struct wlr_backend *backend = wlr_headless_backend_create(wl_display_get_event_loop(s->display));
    if (!backend) goto fail;
    s->backend = backend;
    // A render node adds linux-dmabuf and wl_drm for GPU clients. Without
    // one, or with PUFFIN_RENDER_NODE=none, clients get wl_shm only.
    if (!gpu_frames_start(s)) {
        s->renderer = wlr_pixman_renderer_create();
        if (s->renderer) s->allocator = wlr_allocator_autocreate(backend, s->renderer);
    }
    if (!s->renderer || !wlr_renderer_init_wl_display(s->renderer, s->display)) goto fail;
    s->compositor = wlr_compositor_create(s->display, 5, s->renderer);
    if (!s->allocator || !s->compositor ||
        !wlr_subcompositor_create(s->display) || !wlr_data_device_manager_create(s->display) ||
        !wlr_viewporter_create(s->display) || !setup_seat(s)) goto fail;

    struct wlr_xdg_shell *shell = wlr_xdg_shell_create(s->display, 3);
    struct wlr_xdg_decoration_manager_v1 *decor =
        wlr_xdg_decoration_manager_v1_create(s->display);
    // GTK 3 negotiates frame ownership through the KDE protocol. Keep one
    // frame when the application supports server-side decorations.
    struct wlr_server_decoration_manager *legacy =
        wlr_server_decoration_manager_create(s->display);
    if (!shell || !decor || !legacy || !wlr_xdg_wm_dialog_v1_create(s->display, 1)) goto fail;
    wlr_server_decoration_manager_set_default_mode(legacy,
        WLR_SERVER_DECORATION_MANAGER_MODE_SERVER);
    listen_to(&shell->events.new_toplevel, &s->new_xdg, new_xdg);
    listen_to(&shell->events.new_popup, &s->new_popup, new_popup);
    listen_to(&decor->events.new_toplevel_decoration, &s->decorate, decorate);

    if (!view_start_output(s)) goto fail;
    if (!wlr_backend_start(backend) || !setup_socket(s)) goto fail;
    return s;
fail:
    pb_destroy(s);
    return NULL;
}

void *pb_create(int width, int height) {
    return create_display(width, height, DRM_FORMAT_ABGR8888);
}

void *pb_create_bgra(int width, int height) {
    return create_display(width, height, DRM_FORMAT_ARGB8888);
}

int pb_gpu(void *server) {
    const struct server *s = server;
    return s && s->root->gpu;
}

const char *pb_socket(void *server) {
    struct server *s = server;
    return s ? s->socket_path : NULL;
}

const char *pb_xdisplay(void *server) {
#if PB_HAVE_X11
    struct server *s = server;
    if (!s || s->failed || s->destroying) return NULL;
    if (!s->x11) {
        s->new_x11.notify = new_x11;
        s->x11 = x11_create(s->display, s->compositor, s->seat, s->directory, &s->new_x11);
    }
    return x11_display(s->x11);
#else
    (void)server;
    return NULL;
#endif
}

const char *pb_xauthority(void *server) {
#if PB_HAVE_X11
    struct server *s = server;
    return s ? x11_authority(s->x11) : NULL;
#else
    (void)server;
    return NULL;
#endif
}

// A key can arrive immediately before the game's only poll for this frame.
// Give an interactive editor a chance to return its new buffer before the
// next GPU submission. The budget starts at key delivery, not at this poll.
// Never spin, wait on covered views, or wait once per queued character.
static void collect_key_reply(struct server *s, struct wl_event_loop *loop) {
    uint64_t until = s->typing_until_ns;
    s->typing_until_ns = 0;
    if (!until || s->covered || !s->focused) return;
    // This dispatch may already have committed the reply. Publish it now.
    s->sync_reads = true;
    if (!gpu_frames_complete(s, true)) s->failed = true;
    for (int i = 0; i < 8 && s->main && !s->failed && s->typing_serial == s->serial; ++i) {
        uint64_t now = monotonic_ns();
        if (now + 1000000ULL > until) break;
        if (!i) {
            if (now - s->last_wait_ns < KEY_COOLDOWN_NS) break;
            s->last_wait_ns = now;
        }
        wl_display_flush_clients(s->display);
        // Round down to whole milliseconds. Already submitted, delayed and
        // unresponsive clients fall through to the regular frame scheduler.
        int timeout = (int)((until - now) / 1000000ULL);
        if (wl_event_loop_dispatch(loop, timeout) < 0) {
            if (errno != EINTR) s->failed = true;
            break;
        }
    }
    s->sync_reads = false;
}

static int dispatch(struct server *s, bool covered) {
    if (!s || s->failed) return -1;
    s->covered = covered;
    if (!gpu_frames_complete(s, false)) s->failed = true;
    flat_shm_poll(&s->flat);
    uint64_t previous = s->last_frame_ns;
    struct wl_event_loop *loop = wl_display_get_event_loop(s->display);
    if (wl_event_loop_dispatch(loop, 0) < 0 && errno != EINTR) s->failed = true;
    collect_key_reply(s, loop);
    if (!s->failed && s->main && s->front && previous == s->last_frame_ns &&
        (s->deferred || (!covered && s->output->frame_pending))) {
        // wlroots arms the headless output's next timer *after* the
        // pixman commit. At 160 Hz a 0.6 ms paint + 6 ms timer misses the
        // next 6.25 ms game tick. Complete this virtual output's pending
        // frame at its nominal interval instead, allowing 0.5 ms of jitter.
        // Never drive idle outputs or send two frames in the same dispatch.
        uint64_t now = monotonic_ns();
        if (covered ? now - previous >= COVERED_INTERVAL_NS : s->deferred ||
                now + FRAME_JITTER_NS >= s->next_frame_ns)
            wlr_output_send_frame(s->output);
    }
    view_collect(s->root, false);
    clipboard_dispatch(&s->root->clipboard);
    if (!covered) private_cursor_dispatch(s->cursor);
    wl_display_flush_clients(s->display);
    // A tray app can unmap without destroying its toplevel. Once the host
    // has seen a frame, signal the absence of a mapped window even when the
    // surface still exists. Keep dispatching so a short-lived gap can remap.
    if (s->failed || (s->mapped_once && !s->main)) return -1;
    if (!s->main || !s->front) return 0;
    s->mapped_once = true;
    return 1;
}

int pb_poll(void *server) {
    return dispatch(server, false);
}

int pb_poll_covered(void *server) {
    return dispatch(server, true);
}

int pb_damage(void *server, unsigned long long serial, int bounds[4]) {
    const struct server *s = server;
    if (!s || s->failed || !s->front || !bounds || serial != s->serial) return 0;
    bounds[0] = s->damage.x1;
    bounds[1] = s->damage.y1;
    bounds[2] = s->damage.x2;
    bounds[3] = s->damage.y2;
    return 1;
}

const unsigned char *pb_frame(void *server, int *width, int *height,
                              unsigned long long *serial) {
    struct server *s = server;
    if (s && !s->failed && !gpu_frames_complete(s, false)) s->failed = true;
    if (!s || s->failed || !s->front || !width || !height || !serial) return NULL;
    if (!s->pixels) {
        void *pixels;
        uint32_t format;
        size_t stride;
        if (!wlr_buffer_begin_data_ptr_access(s->front, WLR_BUFFER_DATA_PTR_ACCESS_READ,
                                              &pixels, &format, &stride)) {
            s->failed = true;
            return NULL;
        }
        if (format != s->render_format || stride != (size_t)s->front->width * 4) {
            wlr_buffer_end_data_ptr_access(s->front);
            s->failed = true;
            return NULL;
        }
        s->pixels = pixels;
    }
    *width = s->front->width;
    *height = s->front->height;
    *serial = s->serial;
    return s->pixels;
}

int pb_present(void *server, void *display, void *surface, int width, int height) {
    struct server *s = server;
    if (!s) return -1;
    int result = -1;
    if (surface && display && s->render_format == DRM_FORMAT_ARGB8888 &&
        s->focused && s->main && !s->covered && s->front && !s->failed &&
        s->front->width == width && s->front->height == height)
        result = flat_shm_submit(&s->flat, display, surface, width, height, s->serial, s->front, &s->damage);
    if (result < 0) flat_shm_retire(&s->flat);
    return result;
}

unsigned long long pb_window_generation(void *server) {
    struct server *s = server;
    return s && s->main && s->main->surface->mapped ? s->generation : 0;
}

const char *pb_title(void *server) {
    struct server *s = server;
    if (!s || !s->top) return "";
#if PB_HAVE_X11
    if (s->top->xsurface)
        return s->top->xsurface->title ? s->top->xsurface->title : "";
#endif
    const char *title = s->top->toplevel->title;
    return title ? title : "";
}

const char *pb_app_id(void *server) {
    struct server *s = server;
    if (!s || !s->main) return "";
#if PB_HAVE_X11
    if (s->main->xsurface)
        return s->main->xsurface->class ? s->main->xsurface->class : "";
#endif
    const char *id = s->main->toplevel->app_id;
    return id ? id : "";
}

int pb_take_minimize(void *server) {
    struct server *s = server;
    if (!s || !s->minimize_requested) return 0;
    s->minimize_requested = false;
    return 1;
}

int pb_take_move(void *server) {
    struct server *s = server;
    if (!s || !s->move_requested) return 0;
    s->move_requested = false;
    return 1;
}

void pb_terminal_grid(void *server) {
    struct server *s = server;
    if (s) s->terminal_grid = true;
}

void pb_x11_ignore_max_size(void *server) {
#if PB_HAVE_X11
    struct server *s = server;
    if (s) s->root->ignore_x11_max_size = true;
#else
    (void)server;
#endif
}

void pb_resize(void *server, int width, int height) {
    struct server *s = server;
    if (!s || !valid_size(width, height)) return;
    s->width = width;
    s->height = height;
    if (!s->main) return;
#if PB_HAVE_X11
    if (s->main->xsurface) {
        x11_configure(s->main, 0, 0, width, height);
        return;
    }
#endif
    wlr_xdg_toplevel_set_size(s->main->toplevel, width, height);
}

unsigned long long pb_cursor(void *server, unsigned long long known,
                             struct pb_cursor_info *out) {
    struct server *s = server;
    if (!s || s->failed || !out) return 0;
    return private_cursor_read(s->cursor, known, out);
}

void pb_pointer_leave(void *server) {
    struct server *s = server;
    if (!s || s->root->hover != s) return;
    s->root->hover = NULL;
    if (!s->seat->pointer_state.focused_surface || s->seat->pointer_state.button_count) return;
    wlr_seat_pointer_notify_clear_focus(s->seat);
    wlr_seat_pointer_notify_frame(s->seat);
    wl_display_flush_clients(s->display);
}

void pb_motion(void *server, double x, double y) {
    struct server *s = server;
    if (s && s->focused) pb_hover(s, x, y);
}

void pb_hover(void *server, double x, double y) {
    struct server *s = server;
    if (!s || !s->main || !isfinite(x) || !isfinite(y)) return;
    // An implicit pointer grab follows the surface that received the press.
    // Motion may be outside its bounds while selecting text or lifting a tab.
    struct wlr_seat_pointer_state *ps = &s->seat->pointer_state;
    double dx = x - s->pointer_x, dy = y - s->pointer_y;
    s->pointer_x = x;
    s->pointer_y = y;
    s->root->hover = s;
    if (s->focused && ps->button_count && !s->seat->drag &&
        ps->focused_surface && ps->grab == ps->default_grab) {
        wlr_seat_pointer_notify_motion(s->seat, milliseconds(), ps->sx + dx, ps->sy + dy);
        wlr_seat_pointer_notify_frame(s->seat);
        wl_display_flush_clients(s->display);
        return;
    }
    double sx, sy;
    struct wlr_scene_node *node = wlr_scene_node_at(&s->scene->tree.node, x, y, &sx, &sy);
    struct wlr_scene_surface *surface = NULL;
    if (node && node->type == WLR_SCENE_NODE_BUFFER)
        surface = wlr_scene_surface_try_from_buffer(wlr_scene_buffer_from_node(node));
    if (surface) {
        wlr_seat_pointer_notify_enter(s->seat, surface->surface, sx, sy);
        wlr_seat_pointer_notify_motion(s->seat, milliseconds(), sx, sy);
    } else {
        wlr_seat_pointer_notify_clear_focus(s->seat);
    }
    wlr_seat_pointer_notify_frame(s->seat);
    wl_display_flush_clients(s->display);
}

void pb_button(void *server, int code, int down) {
    struct server *s = server;
    if (!s || !s->focused || code < BTN_MOUSE || code >= BTN_JOYSTICK) return;
    if (!down && code == BTN_LEFT) s->move_requested = false;
    wlr_seat_pointer_notify_button(s->seat, milliseconds(), (uint32_t)code,
        down ? WL_POINTER_BUTTON_STATE_PRESSED : WL_POINTER_BUTTON_STATE_RELEASED);
    wlr_seat_pointer_notify_frame(s->seat);
    wl_display_flush_clients(s->display);
}

static void scroll_axis(struct server *s, enum wl_pointer_axis orientation,
                        double value, int source) {
    if (!isfinite(value) || value == 0 || fabs(value) > 10000.) return;
    // A wheel notch is 15 units and 120 high-resolution steps. Touchpad
    // travel has no notches, so clients scroll it pixel for pixel.
    int32_t steps = source == PB_SCROLL_FINGER ? 0
        : (int32_t)round(value * WLR_POINTER_AXIS_DISCRETE_STEP / 15.);
    wlr_seat_pointer_notify_axis(s->seat, milliseconds(), orientation, value, steps,
        source == PB_SCROLL_FINGER ? WL_POINTER_AXIS_SOURCE_FINGER : WL_POINTER_AXIS_SOURCE_WHEEL,
        WL_POINTER_AXIS_RELATIVE_DIRECTION_IDENTICAL);
}

void pb_scroll_from(void *server, double dx, double dy, int source) {
    struct server *s = server;
    if (!s || !s->focused) return;
    if (source == PB_SCROLL_FINGER && dx == 0 && dy == 0) {
        // A zero finger value is sent as axis_stop: the fingers lifted.
        uint32_t now = milliseconds();
        wlr_seat_pointer_notify_axis(s->seat, now, WL_POINTER_AXIS_VERTICAL_SCROLL, 0, 0,
            WL_POINTER_AXIS_SOURCE_FINGER, WL_POINTER_AXIS_RELATIVE_DIRECTION_IDENTICAL);
        wlr_seat_pointer_notify_axis(s->seat, now, WL_POINTER_AXIS_HORIZONTAL_SCROLL, 0, 0,
            WL_POINTER_AXIS_SOURCE_FINGER, WL_POINTER_AXIS_RELATIVE_DIRECTION_IDENTICAL);
    } else {
        scroll_axis(s, WL_POINTER_AXIS_HORIZONTAL_SCROLL, dx, source);
        scroll_axis(s, WL_POINTER_AXIS_VERTICAL_SCROLL, dy, source);
    }
    wlr_seat_pointer_notify_frame(s->seat);
    wl_display_flush_clients(s->display);
}

void pb_scroll(void *server, double dx, double dy) {
    pb_scroll_from(server, dx, dy, PB_SCROLL_WHEEL);
}

void pb_set_num_lock(void *server, int enabled) {
    struct server *s = server;
    if (!s || !s->focused) return;
    struct wlr_keyboard *kb = &s->root->keyboard;
    xkb_mod_index_t index = xkb_keymap_mod_get_index(kb->keymap, XKB_MOD_NAME_NUM);
    if (index >= 32) return;
    uint32_t mask = UINT32_C(1) << index;
    struct wlr_keyboard_modifiers mods = kb->modifiers;
    if (!!(mods.locked & mask) == !!enabled) return;
    // Send the modifier before the key, without injecting a Num Lock shortcut.
    mods.locked = enabled ? mods.locked | mask : mods.locked & ~mask;
    wlr_keyboard_notify_modifiers(kb, mods.depressed, mods.latched, mods.locked, mods.group);
    wlr_seat_keyboard_notify_modifiers(s->seat, &kb->modifiers);
}

void pb_key(void *server, int code, int down) {
    struct server *s = server;
    if (!s || !s->focused || code <= 0 || code > KEY_MAX) return;
    struct wlr_keyboard *kb = &s->root->keyboard;
    bool held = false;
    for (size_t i = 0; i < kb->num_keycodes; i++) {
        if (kb->keycodes[i] == (uint32_t)code) held = true;
    }
    // Wayland clients generate their own repeats from repeat_info.
    if (held == !!down || (down && kb->num_keycodes >= WLR_KEYBOARD_KEYS_CAP)) return;
    struct wlr_keyboard_key_event event = {
        .time_msec = milliseconds(), .keycode = (uint32_t)code, .update_state = true,
        .state = down ? WL_KEYBOARD_KEY_STATE_PRESSED : WL_KEYBOARD_KEY_STATE_RELEASED
    };
    struct wlr_keyboard_modifiers previous = kb->modifiers;
    wlr_keyboard_notify_key(kb, &event);
    wlr_seat_keyboard_notify_key(s->seat, event.time_msec, event.keycode, event.state);
    if (down && (code == KEY_C || code == KEY_X || code == KEY_INSERT) &&
            (wlr_keyboard_get_modifiers(kb) & WLR_MODIFIER_CTRL))
        clipboard_shortcut(&s->root->clipboard);
    if (memcmp(&previous, &kb->modifiers, sizeof(previous)) != 0)
        wlr_seat_keyboard_notify_modifiers(s->seat, &kb->modifiers);
    if (down && s->front && !s->typing_until_ns &&
        !(wlr_keyboard_get_modifiers(kb) & (WLR_MODIFIER_CTRL | WLR_MODIFIER_ALT | WLR_MODIFIER_LOGO)) &&
        (code == KEY_BACKSPACE || code == KEY_DELETE ||
         xkb_state_key_get_utf32(kb->xkb_state, (xkb_keycode_t)code + 8) >= 32)) {
        s->typing_until_ns = monotonic_ns() + KEY_REPLY_NS;
        s->typing_serial = s->serial;
    }
    // Send the complete key + modifiers now so the client can paint while
    // the island is being drawn, even if this frame's poll already ran.
    wl_display_flush_clients(s->display);
}

void pb_focus(void *server, int active) {
    struct server *s = server;
    if (!s || s->focused == !!active) return;
    if (!active) {
        s->typing_until_ns = 0;
        struct wlr_keyboard *kb = &s->root->keyboard;
        while (kb->num_keycodes) pb_key(s, kb->keycodes[kb->num_keycodes - 1], 0);
        struct wlr_seat_pointer_state *ps = &s->seat->pointer_state;
        while (ps->button_count) pb_button(s, ps->buttons[ps->button_count - 1].button, 0);
    }
    if (active) {
        if (s->root->active) pb_focus(s->root->active, 0);
        s->root->active = s;
    }
    s->focused = !!active;
    update_focus(s);
    if (!active) s->root->active = NULL;
    wl_display_flush_clients(s->display);
}

void pb_close(void *server) {
    struct server *s = server;
    if (s && s->top) {
        if (s->top->toplevel) wlr_xdg_toplevel_send_close(s->top->toplevel);
#if PB_HAVE_X11
        else wlr_xwayland_surface_close(s->top->xsurface);
#endif
        wl_display_flush_clients(s->display);
    }
}

void pb_destroy(void *server) {
    struct server *s = server;
    if (!s) return;
    s->destroying = true;
    s->main = s->top = NULL;
    view_release_frame(s);
    clipboard_leave(&s->clipboard);
    private_cursor_destroy(s->cursor);
    if (s->display) wl_display_destroy_clients(s->display);
#if PB_HAVE_X11
    x11_destroy(s->x11);
#endif
    view_collect(s, true);
    view_stop_output(s);
    if (s->new_xdg.link.prev) wl_list_remove(&s->new_xdg.link);
    if (s->new_popup.link.prev) wl_list_remove(&s->new_popup.link);
    if (s->decorate.link.prev) wl_list_remove(&s->decorate.link);
    if (s->drag_request.link.prev) wl_list_remove(&s->drag_request.link);
    if (s->selection.link.prev) wl_list_remove(&s->selection.link);
    if (s->have_keyboard) wlr_keyboard_finish(&s->keyboard);
    // Display destruction owns the event loop, headless backend and protocol globals.
    if (s->display) wl_display_destroy(s->display);
    flat_shm_finish(&s->flat);
    if (s->allocator) wlr_allocator_destroy(s->allocator);
    if (s->renderer) wlr_renderer_destroy(s->renderer);
    if (s->directory[0]) rmdir(s->directory);
    free(s);
}
