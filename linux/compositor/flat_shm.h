#pragma once

#include <stdint.h>

struct flat_shm;
struct wlr_buffer;
struct pixman_box32;

/* Godot owns the only top-level surface. Use it exclusively between
 * suspending ordinary rendering and resuming it on the main thread.
 * No window, role, input region, viewport or display connection is added. */
int flat_shm_submit(struct flat_shm **state, void *display, void *surface,
                    int width, int height, uint64_t serial,
                    struct wlr_buffer *frame, const struct pixman_box32 *damage);
void flat_shm_poll(struct flat_shm **state);
void flat_shm_retire(struct flat_shm **state);
void flat_shm_finish(struct flat_shm **state);
