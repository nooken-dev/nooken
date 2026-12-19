// Main-thread Wayland clipboard shared only by the displays of one game.
// Each seat owns a distinct source. While the original is alive a paste passes
// its fd directly to that source, including binary, HTML and file-list offers.
#define _GNU_SOURCE
#include "private_clipboard.h"
#include "puffin_wayland.h"

#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <unistd.h>
#include <wlr/types/wlr_data_device.h>
#include <wlr/types/wlr_seat.h>

#define CACHE_LIMIT (1024 * 1024)
#define IO_BUDGET (64 * 1024)
#define TRANSFER_TIMEOUT_MS 10000
#define MAX_PASTES 8

struct paste {
    int fd;
    const char *data;
    size_t size;
    size_t offset;
    uint64_t deadline;
};

struct private_clipboard {
    struct wl_list peers;
    uint64_t generation;
    uint64_t copied;
    struct clipboard_peer *owner;
    struct wlr_data_source *source;
    bool external;
    struct wl_listener source_destroy;
    struct clipboard_peer *copy_peer;
    uint32_t copy_serial;
    uint64_t copy_deadline;
    // Keep just the most recent plain text in RAM, never a history. A closed
    // owner can no longer serve richer formats. No polling work when idle.
    struct wl_array text;
    int read_fd;
    uint64_t deadline;
    bool complete, overflow, dirty;
    struct paste pastes[MAX_PASTES];
    unsigned int pending;
};

struct relay {
    struct wlr_data_source base; // first so wlroots frees the entire relay
    struct private_clipboard *session;
};

struct host_source {
    struct wlr_data_source base;
    struct private_clipboard *session;
    size_t size;
    char data[];
};

static const char *const text_types[] = {
    "text/plain;charset=utf-8", "text/plain", "UTF8_STRING",
};

static bool plain_text(const char *mime) {
    return !strcasecmp(mime, "text/plain;charset=utf-8") ||
        !strcasecmp(mime, "text/plain; charset=utf-8") ||
        !strcasecmp(mime, "text/plain") || !strcmp(mime, "UTF8_STRING");
}

static const char *text_type(struct wlr_data_source *source) {
    char **mime;
    const char *fallback = NULL;
    wl_array_for_each(mime, &source->mime_types) {
        if (!plain_text(*mime)) continue;
        if (strcasecmp(*mime, "text/plain") != 0) return *mime;
        fallback = *mime;
    }
    return fallback;
}

static bool offers(struct wlr_data_source *source, const char *mime) {
    char **type;
    wl_array_for_each(type, &source->mime_types) {
        if (!strcmp(*type, mime)) return true;
    }
    return false;
}

static uint64_t now_ms(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (uint64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

static bool nonblocking(int fd) {
    int flags = fcntl(fd, F_GETFL);
    return flags >= 0 && fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0;
}

static void discard_pastes(struct private_clipboard *c) {
    while (c->pending) close(c->pastes[--c->pending].fd);
}

static void discard_text(struct private_clipboard *c) {
    if (c->read_fd >= 0) close(c->read_fd);
    c->read_fd = -1;
    discard_pastes(c);
    if (c->text.data) explicit_bzero(c->text.data, c->text.size);
    wl_array_release(&c->text);
    wl_array_init(&c->text);
    c->complete = c->overflow = false;
}

static void start_cache(struct private_clipboard *c) {
    const char *type = text_type(c->source);
    if (!type || offers(c->source, "x-kde-passwordManagerHint")) return;
    int pipefd[2];
    if (pipe2(pipefd, O_CLOEXEC) < 0) return;
    if (!nonblocking(pipefd[0])) {
        close(pipefd[0]);
        close(pipefd[1]);
        return;
    }
    c->read_fd = pipefd[0];
    c->deadline = now_ms() + TRANSFER_TIMEOUT_MS;
    wlr_data_source_send(c->source, type, pipefd[1]); // takes ownership
}

static void read_cache(struct private_clipboard *c) {
    if (c->read_fd < 0) return;
    if (now_ms() >= c->deadline) {
        discard_text(c);
        return;
    }
    char chunk[8192];
    for (size_t budget = IO_BUDGET; budget > 0;) {
        ssize_t n = read(c->read_fd, chunk,
            budget < sizeof(chunk) ? budget : sizeof(chunk));
        if (n < 0 && (errno == EAGAIN || errno == EINTR)) return;
        if (n == 0 && !c->overflow && c->text.size) {
            close(c->read_fd);
            c->read_fd = -1;
            c->complete = true;
            return;
        }
        if (n <= 0) {
            discard_text(c);
            return;
        }
        budget -= n;
        // Let an oversized writer finish without breaking its pipe. Keep
        // draining within the same time and work budgets, storing no more.
        if (c->overflow || c->text.size + n > CACHE_LIMIT) {
            c->overflow = true;
            continue;
        }
        void *dst = wl_array_add(&c->text, n);
        if (!dst) {
            discard_text(c);
            return;
        }
        memcpy(dst, chunk, n);
    }
}

// A paste target can close its pipe while data is in flight. Never change
// Godot's process-wide SIGPIPE disposition or consume a pre-existing signal.
static ssize_t write_pipe(int fd, const void *data, size_t size) {
    sigset_t mask, prev, pending;
    sigemptyset(&mask);
    sigaddset(&mask, SIGPIPE);
    if (pthread_sigmask(SIG_BLOCK, &mask, &prev)) {
        errno = EPIPE;
        return -1;
    }
    sigpending(&pending);
    ssize_t n = write(fd, data, size);
    int error = errno;
    if (n < 0 && error == EPIPE && !sigismember(&pending, SIGPIPE)) {
        struct timespec zero = {0};
        while (sigtimedwait(&mask, NULL, &zero) < 0 && errno == EINTR) {}
    }
    pthread_sigmask(SIG_SETMASK, &prev, NULL);
    errno = error;
    return n;
}

static void write_pastes(struct private_clipboard *c) {
    for (unsigned i = 0; i < c->pending;) {
        struct paste *p = &c->pastes[i];
        if (now_ms() < p->deadline) {
            size_t todo = p->size - p->offset;
            ssize_t n = write_pipe(p->fd, p->data + p->offset,
                todo < IO_BUDGET ? todo : IO_BUDGET);
            if (n > 0) p->offset += n;
            if ((n > 0 && p->offset < p->size) ||
                    (n < 0 && (errno == EAGAIN || errno == EINTR))) {
                ++i;
                continue;
            }
        }
        close(p->fd);
        *p = c->pastes[--c->pending];
    }
}

static void queue_paste(struct private_clipboard *c, int fd, const char *data, size_t size) {
    if (c->pending >= MAX_PASTES || !nonblocking(fd)) {
        close(fd);
        return;
    }
    c->pastes[c->pending++] = (struct paste){
        .fd = fd, .data = data, .size = size, .deadline = now_ms() + TRANSFER_TIMEOUT_MS
    };
    write_pastes(c);
}

static void send_selection(struct private_clipboard *c, const char *mime, int fd) {
    if (c->source) {
        // Normalize only missing aliases. Preserve original MIME and bytes
        // whenever the source already speaks the receiver's requested type.
        if (!offers(c->source, mime)) mime = plain_text(mime) ? text_type(c->source) : NULL;
        if (mime) {
            struct wl_display *display = c->owner->seat->display;
            wlr_data_source_send(c->source, mime, fd);
            wl_display_flush_clients(display);
            return;
        }
    } else if (c->complete && plain_text(mime)) {
        queue_paste(c, fd, c->text.data, c->text.size);
        return;
    }
    close(fd);
}

static void relay_send(struct wlr_data_source *source, const char *mime, int32_t fd) {
    struct relay *relay = wl_container_of(source, relay, base);
    if (offers(source, mime)) send_selection(relay->session, mime, fd);
    else close(fd);
}

uint64_t pb_clipboard_generation(void *clipboard) {
    struct private_clipboard *c = clipboard;
    return c && !c->external && (c->source || c->complete) ? c->generation : 0;
}

uint64_t pb_clipboard_copied(void *clipboard) {
    struct private_clipboard *c = clipboard;
    return c && c->copied == pb_clipboard_generation(c) ? c->copied : 0;
}

int pb_clipboard_read(void *clipboard, const char *const *types, int count, int fd) {
    struct private_clipboard *c = clipboard;
    if (!pb_clipboard_generation(c) || !types || fd < 0 ||
        (c->source && offers(c->source, "x-kde-passwordManagerHint"))) return 0;
    for (int i = 0; i < count; ++i) {
        const char *type = types[i];
        if (c->source) {
            if (!offers(c->source, type) && !(plain_text(type) && text_type(c->source))) continue;
        } else if (!plain_text(type)) continue;
        int copy = fcntl(fd, F_DUPFD_CLOEXEC, 0);
        if (copy < 0) return 0;
        send_selection(c, type, copy);
        return i + 1;
    }
    return 0;
}

static bool add_mime(struct wlr_data_source *dst, const char *mime) {
    char **p = wl_array_add(&dst->mime_types, sizeof(*p));
    return p && (*p = strdup(mime));
}

static struct wlr_data_source *new_relay(struct private_clipboard *c) {
    if (c->external || (!c->source && !c->complete)) return NULL;
    struct relay *r = calloc(1, sizeof(*r));
    if (!r) return NULL;
    static const struct wlr_data_source_impl impl = { .send = relay_send };
    wlr_data_source_init(&r->base, &impl);
    r->session = c;
    if (c->source) {
        char **type;
        wl_array_for_each(type, &c->source->mime_types) {
            if (!add_mime(&r->base, *type)) goto fail;
        }
    }
    if (!c->source || text_type(c->source)) {
        for (size_t i = 0; i < sizeof(text_types) / sizeof(*text_types); ++i) {
            const char *type = text_types[i];
            if (!offers(&r->base, type) && !add_mime(&r->base, type)) goto fail;
        }
    }
    return &r->base;
fail:
    wlr_data_source_destroy(&r->base);
    return NULL;
}

static void set_peer(struct clipboard_peer *peer, struct wlr_data_source *source) {
    struct wlr_seat *seat = peer->seat;
    if (!source && !seat->selection_source) return;
    wlr_seat_set_selection(seat, source, wl_display_next_serial(seat->display));
}

static void publish(struct private_clipboard *c) {
    struct clipboard_peer *peer;
    wl_list_for_each(peer, &c->peers, link) {
        if (peer != c->owner) set_peer(peer, new_relay(c));
    }
    c->dirty = false;
}

static void forget_owner(struct private_clipboard *c) {
    if (!c->owner) return;
    wl_list_remove(&c->source_destroy.link);
    c->owner = NULL;
    c->source = NULL;
    c->external = false;
}

static void owner_gone(struct wl_listener *listener, void *data) {
    (void)data;
    struct private_clipboard *c = wl_container_of(listener, c, source_destroy);
    if (c->external) discard_pastes(c);
    forget_owner(c);
    // Wait until wlroots finishes invalidating this source's offers before
    // updating the other seats. Incomplete snapshots are never advertised.
    c->dirty = true;
}

void clipboard_dispatch(struct clipboard_peer *peer) {
    struct private_clipboard *c = peer->session;
    if (!c) return;
    if (c->read_fd >= 0) {
        read_cache(c);
        if (!c->source && c->complete) c->dirty = true;
    }
    if (c->dirty) publish(c);
    if (c->pending) write_pastes(c);
}

// A quick Ctrl+C then Alt+Tab can blur a client before it processes
// the key. Allow just that in-flight copy, never an arbitrary late request.
void clipboard_shortcut(struct clipboard_peer *peer) {
    struct private_clipboard *c = peer->session;
    if (!c || !peer->seat->keyboard_state.focused_client) return;
    c->copy_peer = peer;
    c->copy_serial = wl_display_get_serial(peer->seat->display);
    c->copy_deadline = now_ms() + 350;
}

static void select_source(struct clipboard_peer *peer, struct wlr_data_source *source,
                          uint32_t serial, bool external, bool copied) {
    struct private_clipboard *c = peer->session;
    c->copy_peer = NULL;
    forget_owner(c);
    discard_text(c);
    wlr_seat_set_selection(peer->seat, source, serial);
    if (source) {
        ++c->generation;
        c->source = source;
        c->owner = peer;
        c->external = external;
        wl_signal_add(&source->events.destroy, &c->source_destroy);
        if (!external) start_cache(c);
        if (copied) c->copied = c->generation;
    }
    publish(c);
}

void clipboard_request(struct clipboard_peer *peer, struct wlr_seat *seat,
                       struct wlr_seat_request_set_selection_event *event,
                       bool focused) {
    struct private_clipboard *c = peer->session;
    if (!c) {
        wlr_seat_set_selection(seat, event->source, event->serial);
        return;
    }
    // wlroots has already checked the request serial. Ignore background
    // clients reclaiming clipboard ownership or clearing a newer selection.
    bool finishing = c->copy_peer == peer && event->source &&
        event->serial - c->copy_serial <= UINT32_MAX / 2 &&
        now_ms() <= c->copy_deadline;
    bool clearing = !event->source && peer == c->owner;
    if (!focused && !finishing && !clearing) {
        if (event->source != seat->selection_source) wlr_data_source_destroy(event->source);
        return;
    }
    if (event->source && event->source == c->source) {
        c->copy_peer = NULL;
        return;
    }
    select_source(peer, event->source, event->serial, false, finishing);
}

static void host_send(struct wlr_data_source *source, const char *mime, int32_t fd) {
    struct host_source *host = wl_container_of(source, host, base);
    if (!offers(source, mime)) {
        close(fd);
        return;
    }
    // GTK and Xwayland often supply an 8 KiB pipe. A larger pipe lets
    // high-resolution PNGs use the full budget without blocking a frame.
    if (host->size > IO_BUDGET) fcntl(fd, F_SETPIPE_SZ, IO_BUDGET);
    queue_paste(host->session, fd, host->data, host->size);
}

static void host_destroy(struct wlr_data_source *source) {
    struct host_source *host = wl_container_of(source, host, base);
    free(host);
}

int clipboard_offer(struct clipboard_peer *peer, bool png, const void *data, size_t size) {
    struct private_clipboard *c = peer->session;
    if (!c) return 0;
    if (!size) {
        if (c->external && c->owner == peer)
            select_source(peer, NULL, wl_display_next_serial(peer->seat->display), false, false);
        return 1;
    }
    if (!data || size > (png ? 64 * CACHE_LIMIT : CACHE_LIMIT))
        return 0;
    struct host_source *host = malloc(sizeof(*host) + size);
    if (!host) return 0;
    static const struct wlr_data_source_impl impl = { .send = host_send, .destroy = host_destroy };
    wlr_data_source_init(&host->base, &impl);
    host->session = peer->session;
    host->size = size;
    memcpy(host->data, data, size);
    bool advertised = png ? add_mime(&host->base, "image/png") :
        add_mime(&host->base, text_types[0]) && add_mime(&host->base, text_types[1]) &&
        add_mime(&host->base, text_types[2]);
    if (!advertised) {
        wlr_data_source_destroy(&host->base);
        return 0;
    }
    select_source(peer, &host->base, wl_display_next_serial(peer->seat->display), true, false);
    return 1;
}

void *pb_clipboard_create(void) {
    struct private_clipboard *c = calloc(1, sizeof(*c));
    if (!c) return NULL;
    wl_list_init(&c->peers);
    wl_array_init(&c->text);
    c->read_fd = -1;
    c->source_destroy.notify = owner_gone;
    return c;
}

int clipboard_join(struct clipboard_peer *peer, struct wlr_seat *seat,
                   struct private_clipboard *c) {
    if (!seat || !c || peer->session || seat->selection_source) return 0;
    peer->seat = seat;
    peer->session = c;
    wl_list_insert(&c->peers, &peer->link);
    set_peer(peer, new_relay(c));
    return 1;
}

void clipboard_leave(struct clipboard_peer *peer) {
    struct private_clipboard *c = peer->session;
    if (!c) return;
    wl_list_remove(&peer->link);
    if (peer == c->copy_peer) c->copy_peer = NULL;
    if (peer == c->owner) owner_gone(&c->source_destroy, NULL);
    set_peer(peer, NULL);
    clipboard_dispatch(peer);
    peer->session = NULL;
    peer->seat = NULL;
}

void pb_clipboard_destroy(void *clipboard) {
    struct private_clipboard *c = clipboard;
    if (!c) return;
    forget_owner(c);
    discard_text(c);
    c->dirty = false;
    struct clipboard_peer *peer, *next;
    wl_list_for_each_safe(peer, next, &c->peers, link) clipboard_leave(peer);
    free(c);
}
