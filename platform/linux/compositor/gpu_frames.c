// GPU buffers for private displays. Vulkan and EGL clients need
// linux-dmabuf before they can present to a Wayland surface. A GLES2
// renderer on a local render node provides it and composites the scene.
// Damaged rows are then read back into packed shared memory, so pb_frame,
// pb_damage, pb_present and the cursor keep their CPU contract unchanged.
// Displays without a usable render node keep the original Pixman path.
#define _GNU_SOURCE
#include "private_views.h"
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wlr/interfaces/wlr_buffer.h>
#if PB_HAVE_GPU
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include <wlr/render/egl.h>
#include <wlr/render/gles2.h>
#endif

struct copy {
    struct wlr_buffer base;
    struct wlr_shm_attributes shm;
    void *data;
};

static void copy_destroy(struct wlr_buffer *buffer) {
    struct copy *c = wl_container_of(buffer, c, base);
    munmap(c->data, (size_t)c->shm.stride * c->shm.height);
    close(c->shm.fd);
    free(c);
}

static bool copy_get_shm(struct wlr_buffer *buffer, struct wlr_shm_attributes *shm) {
    struct copy *c = wl_container_of(buffer, c, base);
    *shm = c->shm;
    return true;
}

static bool copy_begin(struct wlr_buffer *buffer, uint32_t flags, void **data,
                       uint32_t *format, size_t *stride) {
    (void)flags;
    struct copy *c = wl_container_of(buffer, c, base);
    *data = c->data;
    *format = c->shm.format;
    *stride = (size_t)c->shm.stride;
    return true;
}

static void copy_end(struct wlr_buffer *buffer) {
    (void)buffer;
}

static const struct wlr_buffer_impl copy_impl = {
    .destroy = copy_destroy,
    .get_shm = copy_get_shm,
    .begin_data_ptr_access = copy_begin,
    .end_data_ptr_access = copy_end,
};

// A memfd lets the WSLg presenter lend the same pages to the outer
// compositor, exactly like a buffer from wlroots' own SHM allocator.
static struct wlr_buffer *copy_create(int width, int height, uint32_t format) {
    struct copy *c = calloc(1, sizeof(*c));
    if (!c) return NULL;
    size_t size = (size_t)width * 4 * height;
    c->shm.fd = memfd_create("puffin-frame", MFD_CLOEXEC);
    if (c->shm.fd < 0) goto fail;
    if (ftruncate(c->shm.fd, (off_t)size) != 0) goto fail_fd;
    c->data = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, c->shm.fd, 0);
    if (c->data == MAP_FAILED) goto fail_fd;
    c->shm.format = format;
    c->shm.width = width;
    c->shm.height = height;
    c->shm.stride = width * 4;
    c->shm.offset = 0;
    wlr_buffer_init(&c->base, &copy_impl, width, height);
    return &c->base;
fail_fd:
    close(c->shm.fd);
fail:
    free(c);
    return NULL;
}

static void drop_copy(struct server *s, int i) {
    wlr_buffer_drop(s->copies[i]);
    pixman_region32_fini(&s->stale[i]);
    s->copies[i] = NULL;
}

#if PB_HAVE_GPU
struct current {
    EGLDisplay display;
    EGLSurface draw, read;
    EGLContext context;
};

// Leave the caller's EGL context current afterwards, as wlroots does.
static bool enter(struct wlr_renderer *renderer, struct current *saved) {
    struct wlr_egl *egl = wlr_gles2_renderer_get_egl(renderer);
    saved->display = eglGetCurrentDisplay();
    saved->draw = eglGetCurrentSurface(EGL_DRAW);
    saved->read = eglGetCurrentSurface(EGL_READ);
    saved->context = eglGetCurrentContext();
    return eglMakeCurrent(wlr_egl_get_display(egl), EGL_NO_SURFACE, EGL_NO_SURFACE,
                          wlr_egl_get_context(egl));
}

static void leave(struct wlr_renderer *renderer, const struct current *saved) {
    if (saved->context != EGL_NO_CONTEXT) {
        eglMakeCurrent(saved->display, saved->draw, saved->read, saved->context);
    } else {
        struct wlr_egl *egl = wlr_gles2_renderer_get_egl(renderer);
        eglMakeCurrent(wlr_egl_get_display(egl), EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    }
}

// The GPU detiles the damaged rows into a pixel buffer object and signals a
// fence. glReadPixels into client memory would detile on the CPU and wait
// for the GPU first: 2.1 ms for 960x540 on a Raptor Lake laptop at 1.8 GHz.
static bool start_pbo(struct server *s, struct wlr_buffer *src, const pixman_box32_t *box) {
    GLenum format = s->render_format == DRM_FORMAT_ARGB8888 ? GL_BGRA_EXT : GL_RGBA;
    size_t size = (size_t)src->width * 4 * (box->y2 - box->y1);
    struct current saved;
    if (!enter(s->renderer, &saved)) return false;
    GLuint fbo = wlr_gles2_renderer_get_buffer_fbo(s->renderer, src);
    if (fbo) {
        if (!s->pbo) glGenBuffers(1, &s->pbo);
        glBindBuffer(GL_PIXEL_PACK_BUFFER, s->pbo);
        if (s->pbo_size < size) {
            glBufferData(GL_PIXEL_PACK_BUFFER, (GLsizeiptr)size, NULL, GL_STREAM_READ);
            s->pbo_size = size;
        }
        glBindFramebuffer(GL_FRAMEBUFFER, fbo);
        glPixelStorei(GL_PACK_ALIGNMENT, 4);
        glPixelStorei(GL_PACK_ROW_LENGTH, src->width);
        glReadPixels(box->x1, box->y1, box->x2 - box->x1, box->y2 - box->y1, format,
                     GL_UNSIGNED_BYTE, (void *)(uintptr_t)(box->x1 * 4));
        glPixelStorei(GL_PACK_ROW_LENGTH, 0);
        glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        if (glGetError() == GL_NO_ERROR) {
            s->fence = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
            glFlush();
        }
    }
    leave(s->renderer, &saved);
    return s->fence != NULL;
}

// Copy the finished rows into the pending SHM image. Without wait, a
// fence that is still busy leaves the previous frame in place.
static int finish_pbo(struct server *s, bool wait) {
    struct current saved;
    if (!enter(s->renderer, &saved)) return -1;
    GLenum state = glClientWaitSync(s->fence, wait ? GL_SYNC_FLUSH_COMMANDS_BIT : 0,
                                    wait ? 100000000ULL : 0);
    int result = state == GL_TIMEOUT_EXPIRED ? (wait ? -1 : 0) : state == GL_WAIT_FAILED ? -1 : 1;
    if (result == 1) {
        const pixman_box32_t *box = &s->pending_box;
        struct copy *dst = wl_container_of(s->pending, dst, base);
        size_t row = (size_t)dst->shm.width * 4, width = (size_t)(box->x2 - box->x1) * 4;
        int rows = box->y2 - box->y1;
        glBindBuffer(GL_PIXEL_PACK_BUFFER, s->pbo);
        const unsigned char *map = glMapBufferRange(GL_PIXEL_PACK_BUFFER, 0,
                                                    (GLsizeiptr)(row * rows), GL_MAP_READ_BIT);
        if (map) {
            unsigned char *out = (unsigned char *)dst->data + (size_t)box->y1 * dst->shm.stride +
                box->x1 * 4;
            for (int y = 0; y < rows; y++)
                memcpy(out + (size_t)y * dst->shm.stride, map + y * row + box->x1 * 4, width);
        }
        if (!map || !glUnmapBuffer(GL_PIXEL_PACK_BUFFER)) result = -1;
        glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    }
    if (result) {
        glDeleteSync(s->fence);
        s->fence = NULL;
    }
    leave(s->renderer, &saved);
    return result;
}
#endif

// Without pixel buffer objects (an OpenGL ES 2 driver), read synchronously.
static bool read_now(struct server *s, struct wlr_buffer *src, const pixman_box32_t *box,
                     struct copy *dst) {
    struct wlr_texture *texture = wlr_texture_from_buffer(s->renderer, src);
    if (!texture) return false;
    bool ok = wlr_texture_read_pixels(texture, &(struct wlr_texture_read_pixels_options){
        .data = dst->data,
        .format = s->render_format,
        .stride = (uint32_t)dst->shm.stride,
        .dst_x = (uint32_t)box->x1,
        .dst_y = (uint32_t)box->y1,
        .src_box = {box->x1, box->y1, box->x2 - box->x1, box->y2 - box->y1},
    });
    wlr_texture_destroy(texture);
    return ok;
}

// Publish the pending image as the next frame, like a Pixman commit.
static void publish(struct server *s) {
    view_release_frame(s);
    s->front = s->pending;
    s->pending = NULL;
    s->serial++;
    s->damage = s->pending_damage;
}

bool gpu_frames_complete(struct server *s, bool wait) {
    if (!s->pending) return true;
#if PB_HAVE_GPU
    if (s->fence) {
        int result = finish_pbo(s, wait);
        if (result < 0) return false;
        if (!result) return true;
    }
#endif
    (void)wait;
    publish(s);
    return true;
}

void gpu_frames_finish(struct server *s) {
    if (s->pending) {
        wlr_buffer_unlock(s->pending);
        s->pending = NULL;
    }
    for (int i = 0; i < PB_COPIES; i++)
        if (s->copies[i]) drop_copy(s, i);
#if PB_HAVE_GPU
    struct current saved;
    if ((s->pbo || s->fence) && enter(s->renderer, &saved)) {
        if (s->fence) glDeleteSync(s->fence);
        if (s->pbo) glDeleteBuffers(1, &s->pbo);
        leave(s->renderer, &saved);
    }
    s->fence = NULL;
    s->pbo = 0;
    s->pbo_size = 0;
#endif
}

bool gpu_frames_begin(struct server *s, struct wlr_buffer *src, const pixman_box32_t *damage) {
    // One readback at a time. A faster client waits for the previous one.
    if (s->pending && !gpu_frames_complete(s, true)) return false;
    int width = src->width, height = src->height;
    int pick = -1;
    for (int i = 0; i < PB_COPIES; i++) {
        struct wlr_buffer *c = s->copies[i];
        if (!c) continue;
        if (c->width != width || c->height != height) {
            // A host can still hold an image of the old size on loan.
            if (!c->n_locks) drop_copy(s, i);
            continue;
        }
        // Each copy misses this frame's damage until it is refreshed.
        pixman_region32_union_rect(&s->stale[i], &s->stale[i], damage->x1, damage->y1,
                                   damage->x2 - damage->x1, damage->y2 - damage->y1);
        if (pick < 0 && !c->n_locks) pick = i;
    }
    for (int i = 0; pick < 0 && i < PB_COPIES; i++) {
        if (s->copies[i]) continue;
        s->copies[i] = copy_create(width, height, s->render_format);
        if (!s->copies[i]) return false;
        pixman_region32_init_rect(&s->stale[i], 0, 0, width, height);
        pick = i;
    }
    if (pick < 0) return false;

    struct copy *dst = wl_container_of(s->copies[pick], dst, base);
    pixman_box32_t box = *pixman_region32_extents(&s->stale[pick]);
    s->pending = wlr_buffer_lock(&dst->base);
    s->pending_box = box;
    s->pending_damage = *damage;
    pixman_region32_clear(&s->stale[pick]);
    if (box.x1 >= box.x2 || box.y1 >= box.y2) return true;
#if PB_HAVE_GPU
    if (s->root->pbo_reads && start_pbo(s, src, &box)) return true;
#endif
    if (read_now(s, src, &box, dst)) return true;
    wlr_buffer_unlock(s->pending);
    s->pending = NULL;
    return false;
}

#if PB_HAVE_GPU
// Prefer an integrated GPU so a hybrid laptop's discrete card can sleep.
// Virtual, software and WSL nodes (virtio_gpu, vmwgfx, vgem, ...) are
// skipped: those displays keep Pixman, which is known to work there.
static int node_rank(const char *name) {
    static const char *const drivers[] = {"i915", "xe", "amdgpu", "radeon", "nouveau", "nvidia"};
    static const int ranks[] = {0, 0, 1, 1, 2, 2};
    char path[96], link[PATH_MAX];
    snprintf(path, sizeof(path), "/sys/class/drm/%s/device/driver", name);
    ssize_t n = readlink(path, link, sizeof(link) - 1);
    if (n <= 0) return -1;
    link[n] = '\0';
    const char *driver = strrchr(link, '/');
    driver = driver ? driver + 1 : link;
    for (size_t i = 0; i < sizeof(drivers) / sizeof(*drivers); i++)
        if (strcmp(driver, drivers[i]) == 0) return ranks[i];
    return -1;
}

static int open_node(void) {
    const char *forced = getenv("PUFFIN_RENDER_NODE");
    if (forced && *forced) {
        if (strncmp(forced, "/dev/dri/renderD", 16) != 0) return -1;
        return open(forced, O_RDWR | O_CLOEXEC);
    }
    char best[32] = "";
    int best_rank = INT_MAX;
    for (int minor = 128; minor < 192; minor++) {
        char name[16];
        snprintf(name, sizeof(name), "renderD%d", minor);
        int rank = node_rank(name);
        if (rank >= 0 && rank < best_rank) {
            best_rank = rank;
            snprintf(best, sizeof(best), "/dev/dri/%s", name);
        }
    }
    return *best ? open(best, O_RDWR | O_CLOEXEC) : -1;
}
#endif

bool gpu_frames_start(struct server *s) {
#if PB_HAVE_GPU
    int fd = open_node();
    if (fd < 0) return false;
    // EGL keeps its own descriptor for the device.
    struct wlr_renderer *renderer = wlr_gles2_renderer_create_with_drm_fd(fd);
    close(fd);
    if (!renderer) return false;
    struct wlr_allocator *allocator = wlr_allocator_autocreate(s->backend, renderer);
    if (!allocator) {
        wlr_renderer_destroy(renderer);
        return false;
    }
    s->renderer = renderer;
    s->allocator = allocator;
    s->gpu = true;
    // Pixel buffer objects need OpenGL ES 3. Mesa and NVIDIA provide it
    // for wlroots' ES 2 context. Otherwise use wlroots' own read path.
    struct current saved;
    if (enter(renderer, &saved)) {
        const char *version = (const char *)glGetString(GL_VERSION);
        s->pbo_reads = version && strncmp(version, "OpenGL ES ", 10) == 0 && version[10] >= '3';
        if (s->pbo_reads && s->render_format == DRM_FORMAT_ARGB8888)
            s->pbo_reads = wlr_gles2_renderer_check_ext(renderer, "GL_EXT_read_format_bgra");
        leave(renderer, &saved);
    }
    return true;
#else
    (void)s;
    return false;
#endif
}
