// Native top-level windows are independent render targets on a single seat.
// Popups, menus and subsurfaces stay in the scene that owns their coordinates.
#define _POSIX_C_SOURCE 200809L
#include "private_views.h"
#include <fcntl.h>

void pb_windows_enable(void *display) {
    struct server *root = display;
    if (root && !root->main) root->split = true;
}

static void destroy_view(struct server *view) {
    if (view->root->hover == view) view->root->hover = NULL;
    if (view->root->active == view) view->root->active = NULL;
    view->destroying = true;
    flat_shm_finish(&view->flat);
    view_release_frame(view);
    view_stop_output(view);
    free(view);
}

// Outside Wayland callbacks only. An unmapped window can still own listeners
// and a client can replace its surface before the app notices the gap.
void view_collect(struct server *root, bool all) {
    struct server *view, *next;
    wl_list_for_each_safe(view, next, &root->views, view_link) {
        if (all || (!view->claimed && wl_list_empty(&view->windows))) {
            wl_list_remove(&view->view_link);
            destroy_view(view);
        }
    }
}

static struct server *new_view(struct server *root, struct window *win) {
    struct server *v = calloc(1, sizeof(*v));
    if (!v) return NULL;
    v->root = root;
    v->id = ++root->next_id;
    v->display = root->display;
    v->renderer = root->renderer;
    v->backend = root->backend;
    v->allocator = root->allocator;
    v->render_format = root->render_format;
    v->seat = root->seat;
    v->cursor = root->cursor;
    v->terminal_grid = root->terminal_grid;
    v->covered = true;
    wl_list_init(&v->windows);
    struct wlr_box box = { .width = win->surface->current.width,
                            .height = win->surface->current.height };
    if (win->toplevel) box = win->toplevel->base->geometry;
    v->width = box.width > 0 ? box.width : root->width;
    v->height = box.height > 0 ? box.height : root->height;
    if (!view_start_output(v)) {
        destroy_view(v);
        return NULL;
    }
    wl_list_insert(root->views.prev, &v->view_link);
    return v;
}

static struct server *parent_view(struct server *root, struct window *win) {
    if (win->toplevel && win->toplevel->parent) {
        struct wlr_scene_tree *parent = win->toplevel->parent->base->data;
        if (parent) return parent->node.data;
    }
#if PB_HAVE_X11
    if (win->xsurface && win->xsurface->parent) {
        struct wlr_xwayland_surface *parent = win->xsurface->parent;
        if (root->main && root->main->xsurface == parent) return root;
        struct server *v;
        wl_list_for_each(v, &root->views, view_link) {
            if (v->main && v->main->xsurface == parent) return v;
        }
    }
#else
    (void)root;
#endif
    return NULL;
}

struct server *view_assign(struct window *win, bool popup) {
    struct server *view = win->server, *root = view->root;
    if (!root->split) return view;
    struct server *parent = parent_view(root, win);
    if (popup) {
        view = parent ? parent : (root->active ? root->active : root);
    } else if ((view->main && view->main != win) || (view == root && !root->claimed)) {
        // Decide at map time. Chromium may create several xdg_toplevels
        // before the first of them has committed a buffer.
        view = new_view(root, win);
        if (!view) return NULL;
    }
    if (view != win->server) {
        // Invalidate visibility on both outputs before transferring the tree.
        wlr_scene_node_set_enabled(&win->tree->node, false);
        wlr_scene_node_reparent(&win->tree->node, &view->scene->tree);
        wl_list_remove(&win->link);
        wl_list_insert(&view->windows, &win->link);
        win->server = view;
        wlr_scene_node_set_enabled(&win->tree->node, true);
    }
    win->tree->node.data = view;
    if (!popup) view->parent = parent && parent != view ? parent->id : 0;
    // Report the original logical monitor, including to clients that wait
    // for wl_surface.enter before scheduling more frames.
    if (view != root) wlr_surface_send_enter(win->surface, root->output);
    return view;
}

void *pb_window_take(void *handle, struct pb_window_info *info) {
    struct server *s = handle, *view;
    if (!s || !s->root->split || !info) return NULL;
    wl_list_for_each(view, &s->root->views, view_link) {
        if (view->claimed || view->failed || !view->main) continue;
        view->claimed = true;
        *info = (struct pb_window_info){
            .id = view->id, .parent = view->parent,
            .width = view->output->width, .height = view->output->height,
        };
        return view;
    }
    return NULL;
}

int pb_window_flags(void *handle) {
    struct server *s = handle;
    if (!s || !s->root->split) return 0;
    struct window *win = s->main;
    if (!win) return wl_list_empty(&s->windows) ? PB_GONE : 0;
    bool fixed = false, modal = false, bounded = false;
    int protocol = 0;
    if (win->toplevel) {
        protocol = PB_XDG_TOPLEVEL;
        const struct wlr_xdg_toplevel_state *state = &win->toplevel->current;
        fixed = state->min_width && state->min_height && state->min_width == state->max_width &&
                state->min_height == state->max_height;
        bounded = state->min_width && state->min_height && state->max_width > state->min_width &&
                  state->max_height > state->min_height;
        // GTK3 transients without an explicit modal hint rely on a client
        // grab. Keep the common fixed confirmation dialog in front on focus.
        struct wlr_xdg_dialog_v1 *dialog =
            wlr_xdg_dialog_v1_try_from_wlr_xdg_toplevel(win->toplevel);
        modal = s->parent && (dialog ? dialog->modal : fixed);
    }
#if PB_HAVE_X11
    if (win->xsurface) {
        protocol = PB_XWAYLAND;
        const xcb_size_hints_t *hints = win->xsurface->size_hints;
        fixed = !view_ignores_x11_max_size(s) && hints &&
            (hints->flags & XCB_ICCCM_SIZE_HINT_P_MIN_SIZE) &&
            (hints->flags & XCB_ICCCM_SIZE_HINT_P_MAX_SIZE) &&
            hints->min_width > 0 && hints->min_height > 0 &&
            hints->min_width == hints->max_width && hints->min_height == hints->max_height;
        modal = win->xsurface->modal;
    }
#endif
    return protocol | (fixed ? PB_FIXED : 0) | (modal ? PB_MODAL : 0) | (bounded ? PB_BOUNDED : 0);
}

void pb_window_release(void *handle) {
    struct server *s = handle;
    if (!s || !s->claimed) return;
    pb_focus(s, 0);
    if (s->root->hover == s) pb_pointer_leave(s);
    s->claimed = false;
    s->covered = true;
    s->minimize_requested = false;
    flat_shm_retire(&s->flat);
    view_collect(s->root, false);
}

unsigned long long pb_drag_image(void *handle, unsigned long long known,
                                struct pb_cursor_info *out) {
    struct server *s = handle;
    if (!s || !s->focused || !out) return 0;
    return private_drag_image(s->cursor, known, out);
}

int pb_drag_hover(void *handle, void *target, double x, double y) {
    struct server *s = handle, *other = target;
    if (!s || !other || s->root != other->root || !s->focused || !s->seat->drag ||
        !other->main || !other->claimed) return 0;
    pb_hover(other, x, y);
    const struct wlr_drag *drag = s->seat->drag;
    return drag && drag->focus_client && drag->source &&
        drag->source->current_dnd_action && drag->source->accepted ? 2 : 1;
}

static struct wlr_drag *copyable_drag(struct server *s) {
    if (!s || !s->focused || !s->seat->drag) return NULL;
    struct wlr_seat *seat = s->seat;
    struct wlr_drag *drag = seat->drag;
    struct wlr_data_source *source = drag->source;
    if (!source || drag->dropped || seat->pointer_state.grab != &drag->pointer_grab ||
            seat->pointer_state.grab_button != BTN_LEFT ||
            (source->actions >= 0 && !(source->actions & WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY))) return NULL;
    return drag;
}

const char *const *pb_drag_types(void *handle, size_t *count) {
    struct wlr_drag *drag = copyable_drag(handle);
    *count = drag ? drag->source->mime_types.size / sizeof(char *) : 0;
    return drag ? drag->source->mime_types.data : NULL;
}

int pb_drag_copy(void *handle, const char *mime, int fd) {
    struct server *s = handle;
    struct wlr_drag *drag = copyable_drag(s);
    if (!drag || !mime) return 0;
    struct wlr_seat *seat = s->seat;
    struct wlr_data_source *source = drag->source;
    const int copy = WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY;
    // The island is a compositor destination. Leave any previous application
    // first so a single gesture cannot also drop onto a client surface.
    if (drag->focus || !source->accepted || source->current_dnd_action != copy) {
        wlr_seat_pointer_notify_clear_focus(seat);
        wlr_data_source_accept(source, wl_display_next_serial(s->display), mime);
        wlr_data_source_dnd_action(source, copy);
        wl_display_flush_clients(s->display);
    }
    if (fd < 0) return 1;
    int writer = fcntl(fd, F_DUPFD_CLOEXEC, 0);
    if (writer < 0) return 0;
    drag->dropped = true;
    s->root->island_drop_pending = true;
    wlr_data_source_dnd_drop(source);
    wlr_data_source_send(source, mime, writer);
    // With no focus_client, a normal release during the grab would cancel
    // the source before its asynchronous writer has a chance to reply.
    wlr_seat_pointer_end_grab(seat);
    wl_display_flush_clients(s->display);
    return 1;
}

void pb_drag_copy_finish(void *handle) {
    struct server *s = handle;
    if (!s || !s->root->island_drop_pending) return;
    s->root->island_drop_pending = false;
    // The seat clears this pointer when a client exits mid-transfer.
    if (s->seat->drag_source) wlr_data_source_dnd_finish(s->seat->drag_source);
    wl_display_flush_clients(s->display);
}

void view_start_drag(struct wl_listener *listener, void *data) {
    struct server *root = wl_container_of(listener, root, drag_request);
    struct wlr_seat_request_start_drag_event *ev = data;
    struct wlr_seat *seat = root->seat;
    if (root->active && wlr_seat_validate_pointer_grab_serial(seat, ev->origin, ev->serial)) {
        // Let wlroots deliver DnD, including a cancelled drop outside the
        // source. Chrome turns that release into a separate xdg_toplevel.
        root->island_drop_pending = false;
        wlr_seat_start_pointer_drag(seat, ev->drag, ev->serial);
    } else if (ev->drag->source) {
        wlr_data_source_destroy(ev->drag->source);
    }
}
