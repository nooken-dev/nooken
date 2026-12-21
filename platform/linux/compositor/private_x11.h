#ifndef PUFFIN_PRIVATE_X11_H
#define PUFFIN_PRIVATE_X11_H

#include <wlr/config.h>
#if WLR_HAS_XWAYLAND && defined(PB_X11)
#define PB_HAVE_X11 1
#include <wlr/xwayland.h>

struct private_x11;
struct private_x11 *x11_create(struct wl_display *display, struct wlr_compositor *compositor,
    struct wlr_seat *seat, const char *directory, struct wl_listener *new_surface);
const char *x11_display(struct private_x11 *x);
const char *x11_authority(struct private_x11 *x);
void x11_recheck_events(struct private_x11 *x);
void x11_sync_focus(struct private_x11 *x);
void x11_destroy(struct private_x11 *x);
#else
#define PB_HAVE_X11 0
#endif

#endif
