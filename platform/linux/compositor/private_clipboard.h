#ifndef PRIVATE_CLIPBOARD_H
#define PRIVATE_CLIPBOARD_H

#include <stdbool.h>
#include <wayland-server-core.h>

struct wlr_seat;
struct wlr_seat_request_set_selection_event;

// One embedded peer per display. Only explicitly joined peers share offers.
struct clipboard_peer {
    struct private_clipboard *session;
    struct wlr_seat *seat;
    struct wl_list link;
};

int clipboard_join(struct clipboard_peer *peer, struct wlr_seat *seat,
                   struct private_clipboard *session);
void clipboard_leave(struct clipboard_peer *peer);
void clipboard_shortcut(struct clipboard_peer *peer);
int clipboard_offer(struct clipboard_peer *peer, bool png, const void *data, size_t size);
void clipboard_request(struct clipboard_peer *peer, struct wlr_seat *seat,
                       struct wlr_seat_request_set_selection_event *event,
                       bool focused);
void clipboard_dispatch(struct clipboard_peer *peer);

#endif
