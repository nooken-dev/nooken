#ifndef NOOKEN_WAYLAND_H
#define NOOKEN_WAYLAND_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* The backend string has static storage. ABI version 1 is the Smithay host. */
const char *pb_compositor_backend(void);
uint32_t pb_compositor_abi_version(void);

/* Main thread only. An app owns its socket, first scene, output and seat.
 * Set WAYLAND_DISPLAY to pb_socket() only for children launched on this monitor.
 * The absolute socket name is borrowed until pb_destroy(). */
void *pb_create(int width, int height);
/* Same contract, except pb_frame() returns packed BGRA8 for this display.
 * Consumers must opt in. Existing RGBA callers remain unchanged. */
void *pb_create_bgra(int width, int height);
const char *pb_socket(void *server);
/* 1 when clients can submit GPU (linux-dmabuf) buffers. The scene is then
 * composited on a render node and read back, so pb_frame() is unchanged.
 * 0 means wl_shm only: no usable render node or NOOKEN_RENDER_NODE=none. */
int pb_gpu(void *server);

/* Opt into individual windows before launching a client. The original
 * display doubles as window 1. Additional windows share the same seat
 * and process, but accept separate poll, input, frame and close calls.
 * Take each new view exactly once and release it after use. Only destroy
 * the original display, after the last view is finished. A borrowed frame
 * remains valid until the next poll of ANY view on that display. */
struct pb_window_info { uint64_t id, parent; int width, height; };
void pb_windows_enable(void *display);
void *pb_window_take(void *view, struct pb_window_info *info);
void pb_window_release(void *view);
enum pb_window_flag {
    PB_GONE = 1, PB_FIXED = 2, PB_MODAL = 4, PB_BOUNDED = 8,
    PB_XDG_TOPLEVEL = 16, PB_XWAYLAND = 32,
    PB_CLOSE_CONFIRMED = 64, /* PB_GONE after the requested native client disconnected. */
};
int pb_window_flags(void *view);
/* Optional, session-local Wayland clipboard. Join displays before launching
 * clients. pb_destroy leaves automatically. Destroying a session detaches any
 * remaining displays and discards its in-memory selection. No host access. */
void *pb_clipboard_create(void);
int pb_clipboard_join(void *server, void *clipboard); /* 1 success, 0 failure */
void pb_clipboard_destroy(void *clipboard);
/* An explicit island paste may request one offered format in preference
 * order. Returns its 1-based index or 0 on failure. The fd is borrowed. */
uint64_t pb_clipboard_generation(void *clipboard);
int pb_clipboard_read(void *clipboard, const char *const *types, int count, int fd);
/* The current generation is exportable only after an app's copy shortcut. */
uint64_t pb_clipboard_copied(void *clipboard);
/* Give the focused view a single host format for an explicit paste. The
 * selection owns a copy, is confined to that seat and cannot be re-exported.
 * With size 0, clear an earlier host offer on this seat. */
int pb_clipboard_offer(void *view, int png, const void *data, size_t size);
/* Optional Linux X11 compatibility. pb_xdisplay reserves the endpoint but
 * starts Xwayland only on the first connection. Pass both borrowed strings
 * to the child as DISPLAY and XAUTHORITY, or neither when unavailable. */
const char *pb_xdisplay(void *server);
const char *pb_xauthority(void *server);
/* Let the host size this display's non-transient X11 windows above their
 * advertised maximum. Select the compatibility policy before launch. */
void pb_x11_ignore_max_size(void *server);
int pb_poll(void *server); /* 0: starting, 1: mapped, -1: closed or failed */
/* Same event dispatch and lifecycle as pb_poll(). Limit already mapped,
 * fully covered displays to 10 animation callbacks per second. Calling
 * pb_poll() again resumes normal pacing without a mode or focus change. */
int pb_poll_covered(void *server);

/* Packed RGBA8 (BGRA8 for pb_create_bgra) at the client's actual size. No new frame if serial is
 * unchanged. The returned pointer is valid until the next poll or pb_destroy().
 * NULL means that no committed frame is available. */
const unsigned char *pb_frame(void *server, int *width, int *height,
                              unsigned long long *serial);
/* Optional synchronous texture read. Start with the returned base image.
 * Where region->pixels is non-NULL, replace bounds [x1,y1,x2,y2) with
 * tightly packed rows in the same byte order. This rectangle can be larger
 * than pb_damage(). Read both before the next poll of any sibling, pb_frame,
 * pb_present, release or destruction. Pass NULL for a packed pb_frame read. */
struct pb_frame_region { const unsigned char *pixels; int bounds[4]; };
const unsigned char *pb_frame_parts(void *server, int *width, int *height,
                                    unsigned long long *serial, struct pb_frame_region *region);
/* Output-space [x1,y1,x2,y2) relative to the immediately preceding
 * compositor serial. Only meaningful with the matching pb_frame buffer. */
int pb_damage(void *server, unsigned long long serial, int bounds[4]);
/* Main thread only, borrowed handles from the engine. No call from RPC.
 * Keep display alive until the private view is destroyed. The borrowed
 * surface need only live through the call. Pass NULL before replacing it.
 * 1 submitted, 0 no damage, -1 use the regular renderer. NULL stops. */
int pb_present(void *server, void *display, void *surface, int width, int height);
const char *pb_title(void *server); /* borrowed until next poll */
const char *pb_app_id(void *server); /* Wayland app ID or X11 class, borrowed until next poll */
/* A display can be reused by a new toplevel in one poll. Zero means unmapped. */
unsigned long long pb_window_generation(void *server);
int pb_take_minimize(void *server); /* consume the app's request once */
/* Consume a client move request tied to the view's current left-button grab. */
int pb_take_move(void *server);
void pb_terminal_grid(void *server);
void pb_resize(void *server, int width, int height);
void pb_focus(void *server, int active);
void pb_motion(void *server, double x, double y);
/* Pointer-only hit testing. An unfocused app may receive passive hover events
 * but only the active seat accepts buttons, scroll or keys. */
void pb_hover(void *server, double x, double y);
void pb_pointer_leave(void *server);

struct pb_cursor_info {
    int shape; /* wp_cursor_shape_device_v1 shapes 1..34, 0 image, -1 hidden */
    int width, height, hotspot_x, hotspot_y;
    const unsigned char *rgba;
};
/* Cursor revisions are per display and independent of pb_frame(). Start with
 * known=0. Returns 0 on error. On change, out contains the new shape or a
 * borrowed, tightly packed straight-alpha RGBA8 image (at most 128x128).
 * Copy it before the next dispatch or destruction of this display. */
unsigned long long pb_cursor(void *server, unsigned long long known,
                             struct pb_cursor_info *out);
/* A client-supplied drag icon is distinct from the cursor. 0 means no
 * drag, 1 a drag without an icon, otherwise a revision. Up to 1024x1024
 * logical pixels. App-to-app drops stay on this same seat. */
unsigned long long pb_drag_image(void *server, unsigned long long known,
                                 struct pb_cursor_info *out);
/* 0 unrelated, 1 motion sent, 2 destination accepts the drop. */
int pb_drag_hover(void *server, void *target, double x, double y);
/* The offered MIME strings are borrowed until the next dispatch. Select one
 * of them for a copy. A negative fd only advertises the target, otherwise
 * the source writes the data to a duplicate of fd. On release the caller
 * still sends the matching left button release, then finishes after reading. */
const char *const *pb_drag_types(void *server, size_t *count);
int pb_drag_copy(void *server, const char *mime, int fd);
void pb_drag_copy_finish(void *server);
void pb_button(void *server, int linux_btn_code, int down);
void pb_scroll(void *server, double dx, double dy); /* pixels, positive down/right */
/* Scroll from a known source. A wheel sends 15 units per notch; a touchpad
 * sends finger travel. A touchpad call with dx and dy both zero tells the
 * client the fingers lifted, so it can glide (kinetic scrolling). */
#define PB_SCROLL_WHEEL 0
#define PB_SCROLL_FINGER 1
void pb_scroll_from(void *server, double dx, double dy, int source);
/* Match the host's keypad mode before delivering the physical key. */
void pb_set_num_lock(void *server, int enabled);
void pb_key(void *server, int evdev_code, int down);
void pb_close(void *server); /* keep polling for save dialogs. Legacy X11 without WM_DELETE_WINDOW disconnects. */
void pb_destroy(void *server);

#ifdef __cplusplus
}
#endif
#endif
