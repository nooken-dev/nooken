#ifndef PUFFIN_PRIVATE_VIEWS_H
#define PUFFIN_PRIVATE_VIEWS_H
#include "puffin_wayland.h"
#include "flat_shm.h"
#include "private_cursor.h"
#include "private_clipboard.h"
#include "private_x11.h"

#include <drm_fourcc.h>
#include <errno.h>
#include <linux/input-event-codes.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#include <wayland-server-core.h>
#include <wlr/backend/headless.h>
#include <wlr/interfaces/wlr_keyboard.h>
#include <wlr/interfaces/wlr_output.h>
#include <wlr/render/allocator.h>
#include <wlr/render/pixman.h>
#include <wlr/types/wlr_buffer.h>
#include <wlr/types/wlr_compositor.h>
#include <wlr/types/wlr_data_device.h>
#include <wlr/types/wlr_pointer.h>
#include <wlr/types/wlr_scene.h>
#include <wlr/types/wlr_seat.h>
#include <wlr/types/wlr_subcompositor.h>
#include <wlr/types/wlr_viewporter.h>
#include <wlr/types/wlr_xdg_decoration_v1.h>
#include <wlr/types/wlr_xdg_dialog_v1.h>
#include <wlr/types/wlr_server_decoration.h>
#include <wlr/types/wlr_xdg_shell.h>
#include <wlr/util/box.h>
#include <wlr/version.h>
#include <xkbcommon/xkbcommon.h>

#if WLR_VERSION_MAJOR != 0 || WLR_VERSION_MINOR != 20
#error "This backend requires wlroots 0.20.x development headers"
#endif

struct window {
    struct server *server;
    struct wlr_xdg_toplevel *toplevel;
    struct wlr_xdg_toplevel_decoration_v1 *decoration;
    struct wl_listener decoration_destroy, decoration_request;
    struct wlr_surface *surface;
#if PB_HAVE_X11
    struct wlr_xwayland_surface *xsurface;
    struct wl_listener associate, dissociate, configure, geometry, size_hints;
#endif
    struct wlr_scene_tree *tree;
    struct wl_listener map, unmap, commit, destroy;
    struct wl_listener maximize, fullscreen, minimize;
    struct wl_list link;
};

// The original handle owns the display, renderer, input seat and protocol
// globals. Each mapped top-level gets its own scene, output and frame cache.
// Secondary handles point back to the owner for shared state.
struct server {
    struct server *root, *active, *hover;
    struct wlr_backend *backend;
    struct wl_list views, view_link;
    struct wl_listener drag_request;
    bool island_drop_pending;
    uint64_t id, parent, next_id, generation;
    bool split, claimed;
    double pointer_x, pointer_y;
    struct wl_display *display;
    struct wlr_compositor *compositor;
#if PB_HAVE_X11
    struct private_x11 *x11;
    struct wl_listener new_x11;
    bool ignore_x11_max_size;
#endif
    struct wlr_renderer *renderer;
    struct wlr_allocator *allocator;
    struct wlr_output *output;
    struct wlr_scene *scene;
    struct wlr_scene_output *scene_output;
    struct wlr_seat *seat;
    struct private_cursor *cursor;
    struct clipboard_peer clipboard;
    struct wlr_keyboard keyboard;
    bool have_keyboard, focused, mapped_once, painting, failed, destroying;
    bool minimize_requested, covered, deferred, terminal_grid;
    uint32_t render_format;
    struct flat_shm *flat;
    pixman_box32_t damage;
    uint64_t last_frame_ns, next_frame_ns;
    uint64_t typing_until_ns, typing_serial, last_wait_ns;
    struct wl_listener new_xdg, new_popup, decorate, selection, frame, presented;
    struct wl_list windows;
    struct window *main, *top;
    int width, height;
    struct wlr_buffer *front;
    const unsigned char *pixels;
    unsigned long long serial;
    char directory[sizeof(((struct sockaddr_un *)0)->sun_path)];
    char socket_path[sizeof(((struct sockaddr_un *)0)->sun_path)];
};


#if PB_HAVE_X11
static inline bool view_ignores_x11_max_size(const struct server *view) {
    return view->root->ignore_x11_max_size && !view->parent;
}
#endif

bool view_start_output(struct server *view);
void view_stop_output(struct server *view);
void view_release_frame(struct server *view);
struct server *view_assign(struct window *win, bool popup);
void view_collect(struct server *root, bool all);
void view_start_drag(struct wl_listener *listener, void *data);

#endif
