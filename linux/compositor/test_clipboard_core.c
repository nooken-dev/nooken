// Deterministic lifecycle checks for clipboard sources which stall or vanish.
// Real toolkit, browser and Xwayland traffic lives in test_clipboard.py.
#define _GNU_SOURCE
#include "private_clipboard.h"
#include "puffin_wayland.h"
#include <assert.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <wlr/types/wlr_data_device.h>
#include <wlr/types/wlr_seat.h>

struct writer {
    struct wlr_data_source base;
    int fd;
    bool destroyed;
};

static void send_data(struct wlr_data_source *base, const char *type, int32_t fd) {
    struct writer *w = wl_container_of(base, w, base);
    assert(!strcmp(type, "text/plain"));
    assert(w->fd == -1);
    w->fd = fd;
}

static void destroy_writer(struct wlr_data_source *base) {
    struct writer *w = wl_container_of(base, w, base);
    assert(!w->destroyed);
    w->destroyed = true;
    if (w->fd >= 0) close(w->fd);
}

static void copy(struct clipboard_peer *p, struct writer *w, bool focused) {
    static const struct wlr_data_source_impl impl = {
        .send = send_data, .destroy = destroy_writer,
    };
    wlr_data_source_init(&w->base, &impl);
    char **type = wl_array_add(&w->base.mime_types, sizeof(*type));
    assert(type && (*type = strdup("text/plain")));
    w->fd = -1;
    struct wlr_seat_request_set_selection_event event = {
        .source = &w->base, .serial = wl_display_next_serial(p->seat->display)
    };
    clipboard_request(p, p->seat, &event, focused);
}

static struct wl_display *join(struct clipboard_peer *p, void *session) {
    struct wl_display *display = wl_display_create();
    assert(display);
    struct wlr_seat *seat = wlr_seat_create(display, "test");
    assert(seat && clipboard_join(p, seat, session));
    return display;
}

static void paste(struct clipboard_peer *p, int fds[2]) {
    assert(pipe2(fds, O_CLOEXEC) == 0);
    assert(p->seat->selection_source);
    wlr_data_source_send(p->seat->selection_source, "text/plain;charset=utf-8", fds[1]);
}

int main(void) {
    alarm(5); // No compositor operation may wait on a reader or writer.
    signal(SIGPIPE, SIG_DFL);
    void *session = pb_clipboard_create();
    assert(pb_clipboard_generation(session) == 0);
    struct clipboard_peer a = {0}, b = {0};
    struct wl_display *d1 = join(&a, session), *d2 = join(&b, session);
    struct writer stalled = {0}, delayed = {0}, good = {0};
    copy(&a, &stalled, true);
    uint64_t first = pb_clipboard_generation(session);
    assert(first);
    assert(stalled.fd >= 0);
    clipboard_dispatch(&b); // an owner that never writes must not block
    copy(&b, &good, true);
    uint64_t live = pb_clipboard_generation(session);
    assert(live && live != first);
    assert(stalled.destroyed && good.fd >= 0);
    copy(&a, &delayed, false); // a background client can't reclaim it
    assert(pb_clipboard_generation(session) == live);
    assert(delayed.destroyed && b.seat->selection_source == &good.base);

    // Deliberately exceed pipe capacity. Drain the cache on the covered
    // display and confirm that the live relay forwards the original fd.
    char block[4096] = {1};
    for (int i = 0; i < 40; ++i) {
        assert(write(good.fd, block, sizeof(block)) == sizeof(block));
        clipboard_dispatch(&a);
    }
    close(good.fd);
    good.fd = -1;
    clipboard_dispatch(&b);
    int fds[2];
    const char *wanted[] = {"image/png", "text/plain;charset=utf-8"};
    assert(pipe2(fds, O_CLOEXEC) == 0);
    assert(pb_clipboard_read(session, wanted, 2, fds[1]) == 2);
    assert(good.fd >= 0 && good.fd != fds[1]);
    close(fds[1]);
    assert(write(good.fd, "yes", 3) == 3);
    close(good.fd);
    good.fd = -1;
    char reply[3];
    assert(read(fds[0], reply, 3) == 3 && !memcmp(reply, "yes", 3));
    close(fds[0]);
    paste(&a, fds);
    assert(good.fd == fds[1]);
    close(fds[0]);
    wlr_data_source_destroy(&good.base);
    clipboard_dispatch(&a);
    assert(good.destroyed);
    assert(pb_clipboard_generation(session) == live);
    assert(pipe2(fds, O_CLOEXEC) == 0);
    assert(pb_clipboard_read(session, wanted, 2, fds[1]) == 2);
    close(fds[1]);
    clipboard_dispatch(&a);
    assert(read(fds[0], reply, 3) == 3 && !memcmp(reply, block, 3));
    close(fds[0]);
    clipboard_dispatch(&a);

    // A cached paste consumer may disappear before, or in the middle of,
    // a transfer. SIGPIPE must never escape to the game.
    paste(&a, fds);
    close(fds[0]);
    clipboard_dispatch(&a);
    assert(fcntl(fds[1], F_GETFD) < 0);
    paste(&b, fds);
    for (int i = 0; i < 20; ++i) clipboard_dispatch(&b);
    assert(fcntl(fds[1], F_GETFD) >= 0);
    close(fds[0]);
    clipboard_dispatch(&a);
    assert(fcntl(fds[1], F_GETFD) < 0);

    // The cache is capped. An oversized copy is still a live offer, but
    // must never be advertised as a truncated snapshot after close.
    struct writer large = {0};
    copy(&a, &large, true);
    for (int i = 0; i < 300; ++i) {
        assert(write(large.fd, block, sizeof(block)) == sizeof(block));
        clipboard_dispatch(&a);
    }
    assert(b.seat->selection_source);
    wlr_data_source_destroy(&large.base);
    clipboard_dispatch(&b);
    assert(!b.seat->selection_source);

    // Explicit host paste offers bytes only to the destination seat and
    // never masquerades as a copy coming from one of its applications.
    const unsigned char png[] = {0x89, 'P', 'N', 'G', 0, 0xff};
    assert(clipboard_offer(&a, true, png, sizeof(png)));
    assert(!b.seat->selection_source && !pb_clipboard_generation(session));
    assert(pipe2(fds, O_CLOEXEC) == 0);
    wlr_data_source_send(a.seat->selection_source, "image/png", fds[1]);
    unsigned char received[sizeof(png)];
    assert(read(fds[0], received, sizeof(received)) == sizeof(png));
    assert(!memcmp(received, png, sizeof(png)));
    close(fds[0]);
    assert(clipboard_offer(&a, false, NULL, 0));
    assert(!a.seat->selection_source);

    struct writer pending = {0};
    copy(&a, &pending, true);
    pb_clipboard_destroy(session);
    assert(pending.destroyed && !a.session && !b.session);
    clipboard_leave(&a);
    clipboard_leave(&b);
    wl_display_destroy(d1);
    wl_display_destroy(d2);
    puts("PASS nonblocking clipboard, stale source, fd relay, SIGPIPE, size cap, teardown");
}
