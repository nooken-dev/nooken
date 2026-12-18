# Ubuntu 24.04 ships wlroots 0.17. The public Puffin ABI is independent
# of wlroots, whose compositor-facing headers differ between releases.
OUT ?= build
PKGS := wlroots wayland-server wayland-client xkbcommon pixman-1 libdrm
# An X11 compatibility build also needs libXau to write per-display cookies.
# The Wayland-only build exposes the same ABI and returns NULL for X11.
XWAYLAND ?= $(shell pkg-config --exists xau && echo 1 || echo 0)
ifeq ($(XWAYLAND),1)
PKGS += xau
CPPFLAGS += -DPB_X11
endif
CFLAGS ?= -O2 -g
CFLAGS += -std=c11 -Wall -Wextra -Wpedantic -Werror=implicit-function-declaration -fPIC
CPPFLAGS += -DWLR_USE_UNSTABLE -I$(OUT) $(shell pkg-config --cflags $(PKGS))
LDLIBS += $(shell pkg-config --libs $(PKGS)) -lm

CURSOR_SHAPE := $(shell pkg-config --variable=pkgdatadir wayland-protocols)/staging/cursor-shape/cursor-shape-v1.xml
PRESENTATION := $(shell pkg-config --variable=pkgdatadir wayland-protocols)/stable/presentation-time/presentation-time.xml

DIALOG := $(wildcard $(shell pkg-config --variable=pkgdatadir wayland-protocols)/staging/xdg-dialog/xdg-dialog-v1.xml)
ifneq ($(DIALOG),)
CPPFLAGS += -DPB_XDG_DIALOG=1
DIALOG_SRC := $(OUT)/xdg-dialog-v1.c $(OUT)/xdg-shell.c
DIALOG_DEPS := $(DIALOG_SRC) $(OUT)/xdg-dialog-v1-protocol.h
endif

all: $(OUT)/libpuffin_wayland.so

# Sharing is optional. The compositor itself has no PipeWire dependency.
ifneq ($(shell pkg-config --exists libpipewire-0.3 && echo yes),)
all: $(OUT)/puffin-share
endif

$(OUT)/puffin-share: puffin_share.c
	mkdir -p $(OUT)
	$(CC) $(filter-out -std=c11 -Wpedantic,$(CFLAGS)) -std=gnu11 -o $@ $< $(shell pkg-config --cflags --libs libpipewire-0.3)

$(OUT)/libpuffin_wayland.so: compositor.c private_views.c private_views.h private_dialog.c $(DIALOG_DEPS) puffin_wayland.h flat_shm.c flat_shm.h private_x11.c private_x11.h private_cursor.c private_cursor.h private_clipboard.c private_clipboard.h $(OUT)/cursor-shape-v1-protocol.h $(OUT)/xdg-shell-protocol.h $(OUT)/presentation-time.h $(OUT)/presentation-time.c
	$(CC) $(CFLAGS) $(CPPFLAGS) -shared -Wl,-z,defs -o $@ compositor.c private_views.c private_dialog.c $(DIALOG_SRC) flat_shm.c private_x11.c private_cursor.c private_clipboard.c $(OUT)/presentation-time.c $(LDLIBS)

$(OUT)/xdg-dialog-v1-protocol.h: $(DIALOG)
	mkdir -p $(OUT)
	wayland-scanner server-header $< $@

$(OUT)/xdg-dialog-v1.c: $(DIALOG)
	mkdir -p $(OUT)
	wayland-scanner private-code $< $@

$(OUT)/xdg-shell.c: $(shell pkg-config --variable=pkgdatadir wayland-protocols)/stable/xdg-shell/xdg-shell.xml
	mkdir -p $(OUT)
	wayland-scanner private-code $< $@

$(OUT)/xdg-shell-protocol.h:
	mkdir -p $(OUT)
	wayland-scanner server-header $(shell pkg-config --variable=pkgdatadir wayland-protocols)/stable/xdg-shell/xdg-shell.xml $@

$(OUT)/cursor-shape-v1-protocol.h: $(CURSOR_SHAPE)
	mkdir -p $(OUT)
	wayland-scanner server-header $< $@

$(OUT)/presentation-time.h: $(PRESENTATION)
	mkdir -p $(OUT)
	wayland-scanner client-header $< $@

$(OUT)/presentation-time.c: $(PRESENTATION)
	mkdir -p $(OUT)
	wayland-scanner private-code $< $@

$(OUT)/test_clipboard_core: test_clipboard_core.c private_clipboard.c private_clipboard.h puffin_wayland.h
	mkdir -p $(OUT)
	$(CC) $(CFLAGS) $(CPPFLAGS) -o $@ test_clipboard_core.c private_clipboard.c $(LDLIBS)

check-clipboard: $(OUT)/test_clipboard_core $(OUT)/libpuffin_wayland.so
	$(OUT)/test_clipboard_core
	/usr/bin/python3 test_clipboard.py $(OUT)/libpuffin_wayland.so $(CLIPBOARD_TEST_ARGS)

check-windows: $(OUT)/libpuffin_wayland.so
	/usr/bin/python3 -B test_windows.py $(OUT)/libpuffin_wayland.so $(WINDOW_TEST_ARGS)

.PHONY: all check-clipboard check-windows
