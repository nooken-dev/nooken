OUT ?= build
TESTS := ../../../tests/linux/compositor
PKGS := wlroots-0.20 wayland-server wayland-client xkbcommon pixman-1 libdrm
ifeq ($(shell pkg-config --atleast-version=0.20.3 wlroots-0.20 && echo yes),)
# Ubuntu 24.04 and older rolling packages need our pinned, private build.
# Run the original goals once under its pkg-config and wayland-scanner.
.PHONY: bootstrap
$(if $(MAKECMDGOALS),$(MAKECMDGOALS),all): bootstrap ;
bootstrap:
	+bash with-wlroots.sh $(MAKE) --no-print-directory $(MAKECMDGOALS)
else
# An X11 compatibility build also needs libXau to write per-display cookies.
# The Wayland-only build exposes the same ABI and returns NULL for X11.
XWAYLAND ?= $(shell pkg-config --exists xau && test "$$(pkg-config --variable=have_xwayland wlroots-0.20)" = true && echo 1 || echo 0)
ifeq ($(XWAYLAND),1)
PKGS += xau xcb
CPPFLAGS += -DPB_X11
endif
# GPU buffers need wlroots' GLES2 renderer and GBM allocator. Without them
# every display offers wl_shm only, as before.
GPU ?= $(shell test "$$(pkg-config --variable=have_gles2_renderer wlroots-0.20)" = true && test "$$(pkg-config --variable=have_gbm_allocator wlroots-0.20)" = true && pkg-config --exists egl glesv2 gbm && echo 1 || echo 0)
ifeq ($(GPU),1)
PKGS += egl glesv2 gbm
CPPFLAGS += -DPB_GPU
endif
CFLAGS ?= -O2 -g
CFLAGS += -std=c11 -Wall -Wextra -Wpedantic -Werror=implicit-function-declaration -fPIC
CPPFLAGS += -DWLR_USE_UNSTABLE -I$(OUT) $(shell pkg-config --cflags $(PKGS))
# Flat SHM borrows the engine's wl_display and wl_surface. Always use its
# shared Wayland client, even when linking our own static Wayland server.
# Resolve server interfaces first and keep them local to the plugin.
LDLIBS += $(filter-out -lwayland-client,$(shell pkg-config --libs $(PKGS))) -lm -l:libwayland-client.so.0
WLR_LDFLAGS := -Wl,--gc-sections -Wl,--exclude-libs,ALL

PRESENTATION := $(shell pkg-config --variable=pkgdatadir wayland-protocols)/stable/presentation-time/presentation-time.xml
XDG_SHELL := $(shell pkg-config --variable=pkgdatadir wayland-protocols)/stable/xdg-shell/xdg-shell.xml

all: $(OUT)/libpuffin_wayland.so

# Sharing is optional. The compositor itself has no PipeWire dependency.
ifneq ($(shell pkg-config --exists libpipewire-0.3 && echo yes),)
all: $(OUT)/puffin-share
endif

$(OUT)/puffin-share: puffin_share.c
	mkdir -p $(OUT)
	$(CC) $(filter-out -std=c11 -Wpedantic,$(CFLAGS)) -std=gnu11 -o $@ $< $(shell pkg-config --cflags --libs libpipewire-0.3)

$(OUT)/libpuffin_wayland.so: Makefile with-wlroots.sh compositor.c private_views.c private_views.h puffin_wayland.h flat_shm.c flat_shm.h gpu_frames.c private_x11.c private_x11.h private_cursor.c private_cursor.h private_clipboard.c private_clipboard.h $(OUT)/presentation-time.h $(OUT)/presentation-time.c
	$(CC) $(CFLAGS) $(CPPFLAGS) -shared -Wl,-z,defs $(WLR_LDFLAGS) -o $@ compositor.c private_views.c flat_shm.c gpu_frames.c private_x11.c private_cursor.c private_clipboard.c $(OUT)/presentation-time.c $(LDLIBS)
	nm -D --undefined-only $@ | grep -q ' U wl_proxy_create_wrapper'

$(OUT)/presentation-time.h: $(PRESENTATION)
	mkdir -p $(OUT)
	wayland-scanner client-header $< $@

$(OUT)/presentation-time.c: $(PRESENTATION)
	mkdir -p $(OUT)
	wayland-scanner private-code $< $@

$(OUT)/xdg-shell-client.h: $(XDG_SHELL)
	mkdir -p $(OUT)
	wayland-scanner client-header $< $@

$(OUT)/xdg-shell-client.c: $(XDG_SHELL)
	mkdir -p $(OUT)
	wayland-scanner private-code $< $@

$(OUT)/test_resize_client: $(TESTS)/test_resize_client.c $(OUT)/xdg-shell-client.h $(OUT)/xdg-shell-client.c
	$(CC) $(CFLAGS) $(CPPFLAGS) -o $@ $< $(OUT)/xdg-shell-client.c -l:libwayland-client.so.0

$(OUT)/test_clipboard_core: $(TESTS)/test_clipboard_core.c private_clipboard.c private_clipboard.h puffin_wayland.h
	mkdir -p $(OUT)
	$(CC) $(CFLAGS) $(CPPFLAGS) -I. $(WLR_LDFLAGS) -o $@ $< private_clipboard.c $(LDLIBS)

check-clipboard: $(OUT)/test_clipboard_core $(OUT)/libpuffin_wayland.so
	$(OUT)/test_clipboard_core
	/usr/bin/python3 -B $(TESTS)/test_clipboard.py $(OUT)/libpuffin_wayland.so $(CLIPBOARD_TEST_ARGS)

check-resize: $(OUT)/libpuffin_wayland.so $(OUT)/test_resize_client
	/usr/bin/python3 -B $(TESTS)/test_wayland.py --resize-client $(OUT)/libpuffin_wayland.so $(OUT)/test_resize_client

check-windows: check-resize
	/usr/bin/python3 -B $(TESTS)/test_windows.py $(OUT)/libpuffin_wayland.so $(WINDOW_TEST_ARGS)

check-scroll: $(OUT)/libpuffin_wayland.so
	/usr/bin/python3 -B $(TESTS)/test_scroll.py $(OUT)/libpuffin_wayland.so

.PHONY: all check-clipboard check-resize check-scroll check-windows
endif
