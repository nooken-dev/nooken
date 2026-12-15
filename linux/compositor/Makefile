# Ubuntu 24.04 ships wlroots 0.17. The public Puffin ABI is independent
# of wlroots, whose compositor-facing headers differ between releases.
OUT ?= build
PKGS := wlroots wayland-server xkbcommon pixman-1 libdrm
CFLAGS ?= -O2 -g
CFLAGS += -std=c11 -Wall -Wextra -Wpedantic -Werror=implicit-function-declaration -fPIC
CPPFLAGS += -DWLR_USE_UNSTABLE -I$(OUT) $(shell pkg-config --cflags $(PKGS))
LDLIBS += $(shell pkg-config --libs $(PKGS)) -lm

all: $(OUT)/libpuffin_wayland.so

$(OUT)/libpuffin_wayland.so: compositor.c puffin_wayland.h $(OUT)/xdg-shell-protocol.h
	$(CC) $(CFLAGS) $(CPPFLAGS) -shared -Wl,-z,defs -o $@ $< $(LDLIBS)

$(OUT)/xdg-shell-protocol.h:
	mkdir -p $(OUT)
	wayland-scanner server-header $(shell pkg-config --variable=pkgdatadir wayland-protocols)/stable/xdg-shell/xdg-shell.xml $@

.PHONY: all
