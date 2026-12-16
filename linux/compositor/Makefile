# Ubuntu 24.04 ships wlroots 0.17. The public Puffin ABI is independent
# of wlroots, whose compositor-facing headers differ between releases.
OUT ?= build
PKGS := wlroots wayland-server xkbcommon pixman-1 libdrm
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

all: $(OUT)/libpuffin_wayland.so

$(OUT)/libpuffin_wayland.so: compositor.c puffin_wayland.h private_x11.c private_x11.h $(OUT)/xdg-shell-protocol.h
	$(CC) $(CFLAGS) $(CPPFLAGS) -shared -Wl,-z,defs -o $@ compositor.c private_x11.c $(LDLIBS)

$(OUT)/xdg-shell-protocol.h:
	mkdir -p $(OUT)
	wayland-scanner server-header $(shell pkg-config --variable=pkgdatadir wayland-protocols)/stable/xdg-shell/xdg-shell.xml $@

.PHONY: all
