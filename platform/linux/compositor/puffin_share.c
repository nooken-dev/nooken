// Publish one user-approved RGBA surface to the portal's private PipeWire
// server. stdin contains tightly packed frames and stdout is the node ID.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#include <pipewire/pipewire.h>
#include <spa/param/video/format-utils.h>
#include <spa/utils/string.h>

struct share {
    struct pw_main_loop *loop;
    struct pw_stream *stream;
    struct pw_registry *registry;
    struct spa_source *deadline;
    struct spa_hook listener;
    struct pw_proxy *link;
    uint32_t input_port;
    uint32_t stride, bytes;
    uint8_t *incoming, *latest;
    size_t offset;
    uint64_t sequence;
    bool streaming, ready;
    int status;
};

static void stop_share(void *data, int sig) {
    (void)sig;
    struct share *s = data;
    pw_main_loop_quit(s->loop);
}

static void fail(struct share *s, const char *message) {
    fprintf(stderr, "puffin-share: %s\n", message);
    s->status = 1;
    pw_main_loop_quit(s->loop);
}

static void timed_out(void *data, uint64_t expirations) {
    (void)expirations;
    fail(data, "Timed out waiting for a video consumer");
}

// This server has one producer and a single browser, no desktop session
// manager. Link its incoming video port directly when the browser connects.
static void port_added(void *data, uint32_t id, uint32_t permissions,
                       const char *type, uint32_t version, const struct spa_dict *props) {
    (void)permissions;
    (void)version;
    struct share *s = data;
    if (!props || s->link || strcmp(type, PW_TYPE_INTERFACE_Port)) return;
    const char *direction = spa_dict_lookup(props, PW_KEY_PORT_DIRECTION);
    const char *node = spa_dict_lookup(props, PW_KEY_NODE_ID);
    if (!node || !direction || strcmp(direction, "in")) return;
    char source[16], port[16];
    snprintf(source, sizeof(source), "%u", pw_stream_get_node_id(s->stream));
    snprintf(port, sizeof(port), "%u", id);
    struct spa_dict link = SPA_DICT_INIT_ARRAY(((struct spa_dict_item[]){
        {PW_KEY_LINK_OUTPUT_NODE, source},
        {PW_KEY_LINK_INPUT_NODE, node},
        {PW_KEY_LINK_INPUT_PORT, port},
    }));
    s->input_port = id;
    s->link = pw_core_create_object(pw_stream_get_core(s->stream), "link-factory",
                                    PW_TYPE_INTERFACE_Link, PW_VERSION_LINK, &link, 0);
    if (!s->link) fail(s, "Cannot link the video stream");
}

static void port_removed(void *data, uint32_t id) {
    struct share *s = data;
    // One grant is good for exactly one consumer. Do not relink it if the
    // browser releases its stream but still has a portal connection open.
    if (s->link && id == s->input_port) pw_main_loop_quit(s->loop);
}

static const struct pw_registry_events registry_events = {
    .version = PW_VERSION_REGISTRY_EVENTS,
    .global = port_added,
    .global_remove = port_removed,
};

static void state_changed(void *data, enum pw_stream_state old,
                          enum pw_stream_state state, const char *error) {
    (void)old;
    struct share *s = data;
    s->streaming = state == PW_STREAM_STATE_STREAMING;
    if (state == PW_STREAM_STATE_ERROR) {
        fail(s, error ? error : "PipeWire stream failed");
    } else if (state == PW_STREAM_STATE_UNCONNECTED) {
        pw_main_loop_quit(s->loop);
    } else if (state == PW_STREAM_STATE_PAUSED && !s->registry) {
        s->registry = pw_core_get_registry(pw_stream_get_core(s->stream), PW_VERSION_REGISTRY, 0);
        if (!s->registry) return fail(s, "Cannot monitor video clients");
        pw_registry_add_listener(s->registry, &s->listener, &registry_events, s);
        printf("%u\n", pw_stream_get_node_id(s->stream));
        fflush(stdout);
    } else if (s->streaming) {
        if (s->deadline) {
            pw_loop_destroy_source(pw_main_loop_get_loop(s->loop), s->deadline);
            s->deadline = NULL;
        }
        if (s->ready) pw_stream_trigger_process(s->stream);
    }
}

static void format_changed(void *data, uint32_t id, const struct spa_pod *param) {
    struct share *s = data;
    if (id != SPA_PARAM_Format || !param) return;
    uint8_t memory[512];
    struct spa_pod_builder b = SPA_POD_BUILDER_INIT(memory, sizeof(memory));
    const struct spa_pod *params[] = {
        spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_ParamBuffers, SPA_PARAM_Buffers,
            SPA_PARAM_BUFFERS_buffers, SPA_POD_CHOICE_RANGE_Int(3, 2, 4),
            SPA_PARAM_BUFFERS_blocks, SPA_POD_Int(1),
            SPA_PARAM_BUFFERS_size, SPA_POD_Int(s->bytes),
            SPA_PARAM_BUFFERS_stride, SPA_POD_Int(s->stride),
            SPA_PARAM_BUFFERS_dataType, SPA_POD_CHOICE_FLAGS_Int(1 << SPA_DATA_MemFd)),
        spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_ParamMeta, SPA_PARAM_Meta,
            SPA_PARAM_META_type, SPA_POD_Id(SPA_META_Header),
            SPA_PARAM_META_size, SPA_POD_Int(sizeof(struct spa_meta_header))),
    };
    if (pw_stream_update_params(s->stream, params, SPA_N_ELEMENTS(params)) < 0)
        fail(s, "Cannot negotiate video buffers");
}

// A server-allocated pool can deliver SPA_DATA_MemPtr even with MemFd
// negotiated. WebRTC needs a real, independently mappable FD per buffer.
static void allocate_buffer(void *data, struct pw_buffer *out) {
    struct share *s = data;
    struct spa_buffer *buffer = out->buffer;
    if (buffer->n_datas != 1 || !(buffer->datas[0].type & (1u << SPA_DATA_MemFd)))
        return fail(s, "Video consumer does not support shared memory");
    int fd = memfd_create("puffin-share", MFD_CLOEXEC | MFD_ALLOW_SEALING);
    if (fd < 0 || ftruncate(fd, s->bytes) < 0 ||
        fcntl(fd, F_ADD_SEALS, F_SEAL_GROW | F_SEAL_SHRINK | F_SEAL_SEAL) < 0) {
        if (fd >= 0) close(fd);
        return fail(s, "Cannot allocate a video buffer");
    }
    void *pixels = mmap(NULL, s->bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (pixels == MAP_FAILED) {
        close(fd);
        return fail(s, "Cannot map a video buffer");
    }
    struct spa_data *plane = &buffer->datas[0];
    plane->type = SPA_DATA_MemFd;
    plane->flags = SPA_DATA_FLAG_READWRITE;
    plane->fd = fd;
    plane->mapoffset = 0;
    plane->maxsize = s->bytes;
    plane->data = pixels;
    out->user_data = pixels;
}

static void release_buffer(void *data, struct pw_buffer *out) {
    struct share *s = data;
    if (!out->user_data) return;
    munmap(out->user_data, s->bytes);
    close(out->buffer->datas[0].fd);
    out->user_data = NULL;
}

static void process(void *data) {
    struct share *s = data;
    if (!s->ready) return;
    struct pw_buffer *out = pw_stream_dequeue_buffer(s->stream);
    if (!out) return;
    struct spa_buffer *buffer = out->buffer;
    if (!buffer->n_datas || !buffer->datas[0].data || buffer->datas[0].maxsize < s->bytes)
        return fail(s, "Invalid video buffer");
    struct spa_data *plane = &buffer->datas[0];
    memcpy(plane->data, s->latest, s->bytes);
    *plane->chunk = (struct spa_chunk){.size = s->bytes, .stride = s->stride};
    struct spa_meta_header *header = spa_buffer_find_meta_data(buffer, SPA_META_Header, sizeof(*header));
    if (header) {
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        *header = (struct spa_meta_header){.seq = s->sequence++, .pts = SPA_TIMESPEC_TO_NSEC(&now)};
    }
    if (pw_stream_queue_buffer(s->stream, out) < 0) fail(s, "Cannot submit video frame");
}

static const struct pw_stream_events events = {
    .version = PW_VERSION_STREAM_EVENTS,
    .state_changed = state_changed,
    .param_changed = format_changed,
    .add_buffer = allocate_buffer,
    .remove_buffer = release_buffer,
    .process = process,
};

// Both callbacks run on the main loop. Never wait on a partial image or
// queue old frames when a viewer is slow to connect.
static void read_frame(void *data, int fd, uint32_t mask) {
    (void)mask;
    struct share *s = data;
    ssize_t n = read(fd, s->incoming + s->offset, s->bytes - s->offset);
    if (n < 0 && (errno == EAGAIN || errno == EINTR)) return;
    if (n <= 0) return stop_share(s, 0);
    s->offset += n;
    if (s->offset < s->bytes) return;
    uint8_t *previous = s->latest;
    s->latest = s->incoming;
    s->incoming = previous;
    s->offset = 0;
    s->ready = true;
    if (s->streaming) pw_stream_trigger_process(s->stream);
}

int main(int argc, char **argv) {
    // The portal runs us in a disposable home with its own PipeWire socket.
    // Never fall back to the user's desktop server when started by accident.
    const char *runtime = getenv("PIPEWIRE_RUNTIME_DIR"), *remote = getenv("PIPEWIRE_REMOTE");
    const char *home = getenv("HOME"), *xdg = getenv("XDG_RUNTIME_DIR");
    if (!runtime || *runtime != '/' || !remote || strcmp(remote, "pipewire-0") ||
        !home || strcmp(home, runtime) || !xdg || strcmp(xdg, runtime)) return 2;
    uint32_t width, height;
    if (argc != 3 || !spa_atou32(argv[1], &width, 10) || !spa_atou32(argv[2], &height, 10) ||
        width < 1 || width > 8192 || height < 1 || height > 8192 || width * height > 16777216)
        return 2;
    pw_init(NULL, NULL);
    struct share s = {.stride = width * 4, .bytes = width * height * 4};
    s.incoming = malloc(s.bytes);
    s.latest = malloc(s.bytes);
    s.loop = pw_main_loop_new(NULL);
    if (!s.loop || !s.incoming || !s.latest) return 1;
    struct pw_loop *loop = pw_main_loop_get_loop(s.loop);
    // Giving the browser a remote FD does not guarantee it ever connects.
    s.deadline = pw_loop_add_timer(loop, timed_out, &s);
    struct timespec timeout = {.tv_sec = 30};
    if (!s.deadline || pw_loop_update_timer(loop, s.deadline, &timeout, NULL, false) < 0 ||
        fcntl(STDIN_FILENO, F_SETFL, O_NONBLOCK) < 0 ||
        !pw_loop_add_io(loop, STDIN_FILENO, SPA_IO_IN | SPA_IO_HUP | SPA_IO_ERR, false, read_frame, &s) ||
        !pw_loop_add_signal(loop, SIGTERM, stop_share, &s)) return 1;
    s.stream = pw_stream_new_simple(loop, "Puffin Bay", pw_properties_new(
        PW_KEY_MEDIA_TYPE, "Video", PW_KEY_MEDIA_CATEGORY, "Capture",
        PW_KEY_MEDIA_CLASS, "Video/Source", PW_KEY_MEDIA_ROLE, "Screen",
        PW_KEY_NODE_NAME, "puffin.share", NULL), &events, &s);
    if (!s.stream) return 1;
    uint8_t memory[512];
    struct spa_pod_builder b = SPA_POD_BUILDER_INIT(memory, sizeof(memory));
    const struct spa_pod *format = spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_Format,
        SPA_PARAM_EnumFormat, SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video),
        SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
        SPA_FORMAT_VIDEO_format, SPA_POD_Id(SPA_VIDEO_FORMAT_RGBA),
        SPA_FORMAT_VIDEO_size, SPA_POD_Rectangle(&SPA_RECTANGLE(width, height)),
        SPA_FORMAT_VIDEO_framerate, SPA_POD_Fraction(&SPA_FRACTION(0, 1)),
        SPA_FORMAT_VIDEO_maxFramerate, SPA_POD_CHOICE_RANGE_Fraction(
            &SPA_FRACTION(24, 1), &SPA_FRACTION(1, 1), &SPA_FRACTION(24, 1)));
    if (pw_stream_connect(s.stream, PW_DIRECTION_OUTPUT, PW_ID_ANY,
        PW_STREAM_FLAG_DRIVER | PW_STREAM_FLAG_ALLOC_BUFFERS, &format, 1) < 0) return 1;
    pw_main_loop_run(s.loop);
    if (s.link) pw_proxy_destroy(s.link);
    if (s.registry) pw_proxy_destroy((struct pw_proxy *)s.registry);
    pw_stream_destroy(s.stream);
    pw_main_loop_destroy(s.loop);
    pw_deinit();
    free(s.incoming);
    free(s.latest);
    return s.status;
}
