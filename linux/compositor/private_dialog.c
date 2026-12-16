// wlroots 0.17 predates xdg-dialog-v1. Keep this optional protocol local
// to private displays and attach the hint to the actual toplevel resource.
#define _POSIX_C_SOURCE 200809L
#include "private_views.h"

#if PB_XDG_DIALOG
#include "xdg-dialog-v1-protocol.h"

struct hint {
    struct wl_resource *resource;
    struct wl_listener parent_destroy;
    bool modal;
};

static void release(struct wl_resource *resource) {
    struct hint *hint = wl_resource_get_user_data(resource);
    if (!hint) return;
    wl_list_remove(&hint->parent_destroy.link);
    wl_resource_set_user_data(resource, NULL);
    free(hint);
}

static void inert(struct wl_listener *listener, void *data) {
    (void)data;
    struct hint *hint = wl_container_of(listener, hint, parent_destroy);
    release(hint->resource);
}

static void destroy(struct wl_client *client, struct wl_resource *resource) {
    (void)client;
    wl_resource_destroy(resource);
}

static void set_modal(struct wl_client *client, struct wl_resource *resource) {
    (void)client;
    struct hint *hint = wl_resource_get_user_data(resource);
    if (hint) hint->modal = true;
}

static void unset_modal(struct wl_client *client, struct wl_resource *resource) {
    (void)client;
    struct hint *hint = wl_resource_get_user_data(resource);
    if (hint) hint->modal = false;
}

static const struct xdg_dialog_v1_interface dialog_impl = {
    .destroy = destroy, .set_modal = set_modal, .unset_modal = unset_modal,
};

static void get_dialog(struct wl_client *client, struct wl_resource *manager,
                       uint32_t id, struct wl_resource *toplevel) {
    if (wl_resource_get_destroy_listener(toplevel, inert)) {
        wl_resource_post_error(manager, XDG_WM_DIALOG_V1_ERROR_ALREADY_USED,
                               "This toplevel already has a dialog object");
        return;
    }
    struct hint *hint = calloc(1, sizeof(*hint));
    if (!hint || !(hint->resource = wl_resource_create(client, &xdg_dialog_v1_interface, 1, id))) {
        free(hint);
        wl_client_post_no_memory(client);
        return;
    }
    hint->parent_destroy.notify = inert;
    wl_resource_add_destroy_listener(toplevel, &hint->parent_destroy);
    wl_resource_set_implementation(hint->resource, &dialog_impl, hint, release);
}

static const struct xdg_wm_dialog_v1_interface manager_impl = {
    .destroy = destroy, .get_xdg_dialog = get_dialog,
};

static void bind_manager(struct wl_client *client, void *data, uint32_t version, uint32_t id) {
    (void)data;
    struct wl_resource *res = wl_resource_create(client, &xdg_wm_dialog_v1_interface, version, id);
    if (res) wl_resource_set_implementation(res, &manager_impl, NULL, NULL);
    else wl_client_post_no_memory(client);
}

bool view_dialog_protocol(struct wl_display *display) {
    return wl_global_create(display, &xdg_wm_dialog_v1_interface, 1, NULL, bind_manager) != NULL;
}

bool view_is_modal(struct wlr_xdg_toplevel *toplevel, bool fallback) {
    struct wl_listener *listener = wl_resource_get_destroy_listener(toplevel->resource, inert);
    if (!listener) return fallback;
    struct hint *hint = wl_container_of(listener, hint, parent_destroy);
    return hint->modal;
}
#else
bool view_dialog_protocol(struct wl_display *display) {
    (void)display;
    return true;
}
bool view_is_modal(struct wlr_xdg_toplevel *toplevel, bool fallback) {
    (void)toplevel;
    return fallback;
}
#endif
