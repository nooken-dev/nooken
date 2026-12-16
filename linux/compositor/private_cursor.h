#pragma once

#include "puffin_wayland.h"

struct private_cursor;
struct wlr_seat;

struct private_cursor *private_cursor_create(struct wlr_seat *seat);
void private_cursor_destroy(struct private_cursor *cursor);
void private_cursor_dispatch(struct private_cursor *cursor);
unsigned long long private_drag_image(struct private_cursor *cursor,
    unsigned long long known, struct pb_cursor_info *out);
unsigned long long private_cursor_read(struct private_cursor *cursor,
    unsigned long long known, struct pb_cursor_info *out);
