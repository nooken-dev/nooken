// A rootless, on-demand Xwayland endpoint for one nested Wayland display.
// The wlroots launcher needs to write /tmp/.X11-unix, which is
// a read-only WSLg mount. Bind only the Linux abstract X11 socket used by
// libxcb. wlroots still handles the XWM, selections and surface association.
#define _GNU_SOURCE
#include "private_x11.h"
#include "puffin_wayland.h"

#if PB_HAVE_X11
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/pidfd.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>
#include <wlr/xwayland/shell.h>
#include <X11/Xauth.h>

#define XWAYLAND_PATH "/usr/bin/Xwayland"

struct private_x11 {
    struct wlr_xwayland_server server;
    struct wlr_xwayland *wm;
    struct wl_listener client_destroy;
    struct wl_listener *new_surface;
    struct wl_event_source *watch;
    int listener, notify, child_fd;
    char authority[sizeof(((struct sockaddr_un *)0)->sun_path) + 16];
};

static void close_fd(int *fd) {
    if (*fd >= 0) close(*fd);
    *fd = -1;
}

static bool reserve_display(struct private_x11 *x, const char *directory) {
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    for (int i = 0; i < 32; i++) {
        unsigned int random;
        if (getrandom(&random, sizeof(random), 0) != sizeof(random)) return false;
        int number = 1000 + random % 9000;
        int n = snprintf(addr.sun_path + 1, sizeof(addr.sun_path) - 1,
                         "/tmp/.X11-unix/X%d", number);
        if (access(addr.sun_path + 1, F_OK) == 0) continue;
        x->listener = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
        if (x->listener < 0) return false;
        if (bind(x->listener, (struct sockaddr *)&addr,
                 offsetof(struct sockaddr_un, sun_path) + 1 + n) == 0) {
            x->server.display = number;
            break;
        }
        close_fd(&x->listener);
    }
    if (x->listener < 0 || listen(x->listener, 32) < 0) return false;
    char *name = x->server.display_name;
    snprintf(name, sizeof(x->server.display_name), ":%d", x->server.display);

    // Abstract sockets have no file permissions. Never expose an unauthenticated
    // X server, reuse the host's authority, or pass secrets on the command line.
    char secret[16];
    if (getrandom(secret, sizeof(secret), 0) != sizeof(secret)) return false;
    Xauth auth = {.family = FamilyWild, .number = name + 1, .number_length = strlen(name + 1),
                  .name = "MIT-MAGIC-COOKIE-1", .name_length = sizeof("MIT-MAGIC-COOKIE-1") - 1,
                  .data = secret, .data_length = sizeof(secret)};
    snprintf(x->authority, sizeof(x->authority), "%s/Xauthority", directory);
    int fd = open(x->authority, O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL, 0600);
    if (fd < 0) {
        x->authority[0] = 0;
        return false;
    }
    FILE *file = fdopen(fd, "w");
    if (!file) {
        close(fd);
        return false;
    }
    bool ok = XauWriteAuth(file, &auth);
    return fclose(file) == 0 && ok;
}

// Creation announces the global to existing registries before shell_v1 is
// assigned, so filter by protocol name even during that first announcement.
static bool visible(const struct wl_client *client, const struct wl_global *global, void *data) {
    struct private_x11 *x = data;
    return client == x->server.client ||
           strcmp(wl_global_get_interface(global)->name, "xwayland_shell_v1") != 0;
}

static void client_destroy(struct wl_listener *listener, void *data) {
    (void)data;
    struct private_x11 *x = wl_container_of(listener, x, client_destroy);
    wl_list_remove(&listener->link);
    x->server.client = NULL;
    x->server.ready = false;
}

static void stop_watching(struct private_x11 *x) {
    if (x->watch) wl_event_source_remove(x->watch);
    x->watch = NULL;
}

static int server_ready(int fd, uint32_t mask, void *data) {
    struct private_x11 *x = data;
    // Xwayland reports its display number and newline in separate writes.
    char buf[64];
    ssize_t n = (mask & WL_EVENT_READABLE) ? read(fd, buf, sizeof(buf)) : 0;
    if ((n > 0 && buf[n - 1] != '\n') || (n < 0 && errno == EINTR)) return 0;
    stop_watching(x);
    close_fd(&x->notify);
    if (n > 0 && x->server.client) {
        x->server.ready = true;
        struct wlr_xwayland_server_ready_event event = {
            .server = &x->server, .wm_fd = x->server.wm_fd[0]
        };
        // wlroots takes ownership of wm_fd[0] and resets it to -1.
        wl_signal_emit_mutable(&x->server.events.ready, &event);
    }
    return 0;
}

// Do not mutate the game process's environment, open descriptors or signal
// handlers. Only the four explicitly exported descriptors reach Xwayland.
static bool spawn_xwayland(struct private_x11 *x, int wl, int wm, int ready) {
    posix_spawn_file_actions_t actions;
    if (posix_spawn_file_actions_init(&actions)) return false;
    int fds[] = {x->listener, wl, wm, ready};
    int copies[] = {-1, -1, -1, -1};
    bool ok = false;
    for (int i = 0; i < 4; i++) {
        copies[i] = fcntl(fds[i], F_DUPFD_CLOEXEC, 7);
        if (copies[i] < 0 || posix_spawn_file_actions_adddup2(&actions, copies[i], i + 3))
            goto done;
    }
    if (posix_spawn_file_actions_addclosefrom_np(&actions, 7)) goto done;
    // xkbcomp emits many non-fatal unsupported XF86 key warnings on WSLg.
    if (!getenv("NOOKEN_XWAYLAND_DEBUG") &&
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0))
        goto done;
    char *args[] = {XWAYLAND_PATH, x->server.display_name, "-rootless", "-shm", "-noreset",
        "-nolisten", "tcp", "-listenfd", "3", "-wm", "5", "-displayfd", "6",
        "-auth", x->authority, NULL};
    char *env[] = {"WAYLAND_SOCKET=4", "PATH=/usr/bin:/bin",
                   "LANG=C.UTF-8", NULL};
    pid_t child;
    if (posix_spawn(&child, XWAYLAND_PATH, &actions, NULL, args, env) == 0) {
        x->server.pid = child;
        x->child_fd = pidfd_open(child, 0);
        ok = true;
    }
done:
    posix_spawn_file_actions_destroy(&actions);
    for (int i = 0; i < 4; i++) close_fd(&copies[i]);
    return ok;
}

static int connected(int fd, uint32_t mask, void *data) {
    (void)fd;
    (void)mask;
    struct private_x11 *x = data;
    struct wlr_xwayland_server *server = &x->server;
    struct wl_event_loop *loop = wl_display_get_event_loop(server->wl_display);
    stop_watching(x);
    int wl[2] = {-1, -1}, wm[2] = {-1, -1}, ready[2] = {-1, -1};
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, wl) < 0 ||
        socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, wm) < 0 ||
        pipe2(ready, O_CLOEXEC) < 0) goto done;
    server->client = wl_client_create(server->wl_display, wl[0]);
    if (!server->client) goto done;
    wl[0] = -1;
    x->client_destroy.notify = client_destroy;
    wl_client_add_destroy_listener(server->client, &x->client_destroy);
    wl_signal_emit_mutable(&server->events.start, NULL);
    x->watch = wl_event_loop_add_fd(loop, ready[0], WL_EVENT_READABLE, server_ready, x);
    if (!x->watch || !spawn_xwayland(x, wl[1], wm[1], ready[1])) {
        stop_watching(x);
        wl_client_destroy(server->client);
        goto done;
    }
    x->notify = ready[0];
    ready[0] = -1;
    server->wm_fd[0] = wm[0];
    wm[0] = -1;
done:
    close_fd(&x->listener);
    for (int i = 0; i < 2; i++) {
        close_fd(&wl[i]);
        close_fd(&wm[i]);
        close_fd(&ready[i]);
    }
    return 0;
}

struct private_x11 *x11_create(struct wl_display *display, struct wlr_compositor *compositor,
        struct wlr_seat *seat, const char *directory, struct wl_listener *new_surface) {
    if (access(XWAYLAND_PATH, X_OK) < 0) return NULL;
    struct private_x11 *x = calloc(1, sizeof(*x));
    if (!x) return NULL;
    x->listener = x->notify = x->child_fd = x->server.wm_fd[0] = -1;
    x->server.wl_display = display;
    wl_signal_init(&x->server.events.start);
    wl_signal_init(&x->server.events.ready);
    wl_signal_init(&x->server.events.destroy);
    if (!reserve_display(x, directory)) goto fail;
    x->wm = wlr_xwayland_create_with_server(display, compositor, &x->server);
    if (!x->wm) goto fail;
    wl_display_set_global_filter(display, visible, x);
    x->wm->shell_v1 = wlr_xwayland_shell_v1_create(display, 1);
    if (!x->wm->shell_v1) goto fail;
    x->new_surface = new_surface;
    wl_signal_add(&x->wm->events.new_surface, new_surface);
    wlr_xwayland_set_seat(x->wm, seat);
    x->watch = wl_event_loop_add_fd(wl_display_get_event_loop(display),
        x->listener, WL_EVENT_READABLE, connected, x);
    if (!x->watch) goto fail;
    return x;
fail:
    x11_destroy(x);
    return NULL;
}

const char *x11_display(struct private_x11 *x) {
    return x ? x->server.display_name : NULL;
}

const char *x11_authority(struct private_x11 *x) {
    return x ? x->authority : NULL;
}

void x11_recheck_events(struct private_x11 *x) {
    xcb_connection_t *conn = wlr_xwayland_get_xwm_connection(x->wm);
    if (!conn) return;
    // Synchronous XCB reads (including wlroots' property reads on association)
    // can queue events in libxcb while draining the socket. wlroots 0.20 only
    // dispatches those events on readability. An asynchronous reply wakes it.
    xcb_discard_reply(conn, xcb_get_input_focus(conn).sequence);
    xcb_flush(conn);
}

void x11_sync_focus(struct private_x11 *x) {
    xcb_connection_t *conn = wlr_xwayland_get_xwm_connection(x->wm);
    if (!conn) return;
    // Focus and input travel over separate sockets. Let Xwayland process
    // the focus request before the first Wayland key can reach the old window.
    free(xcb_get_input_focus_reply(conn, xcb_get_input_focus(conn), NULL));
    x11_recheck_events(x);
}

void x11_destroy(struct private_x11 *x) {
    if (!x) return;
    stop_watching(x);
    close_fd(&x->listener);
    close_fd(&x->notify);
    close_fd(&x->server.wm_fd[0]);
    if (x->server.client) wl_client_destroy(x->server.client);
    if (x->server.pid > 0) {
        // All Wayland clients have disconnected. Bound the wait if teardown
        // happens during startup. A pidfd targets only our own Xwayland child,
        // even with a concurrent process reaper.
        pid_t pid = x->server.pid;
        struct pollfd child = {.fd = x->child_fd, .events = POLLIN};
        if (child.fd >= 0) {
            if (poll(&child, 1, 20) <= 0) pidfd_send_signal(child.fd, SIGKILL, NULL, 0);
            close(child.fd);
        } else if (waitpid(pid, NULL, WNOHANG) == 0) {
            // Compatibility fallback for pre-pidfd kernels.
            kill(pid, SIGKILL);
        }
        while (waitpid(pid, NULL, 0) < 0 && errno == EINTR) {}
    }
    if (x->wm) {
        if (x->new_surface) wl_list_remove(&x->new_surface->link);
        // wlroots 0.20 destroys the shell and XWM synchronously.
        wlr_xwayland_destroy(x->wm);
        wl_display_set_global_filter(x->server.wl_display, NULL, NULL);
    }
    if (x->authority[0]) unlink(x->authority);
    free(x);
}
#endif
