OUT ?= build
TESTS := ../../../tests/linux/compositor
CARGO ?= cargo
CARGO_TARGET_DIR ?= $(CURDIR)/target
ARTIFACTS := $(abspath $(CARGO_TARGET_DIR))
XWAYLAND ?= 1
GPU ?= $(shell pkg-config --exists egl glesv2 gbm && echo 1 || echo 0)
SHARE ?= $(shell pkg-config --atleast-version=0.3.34 libpipewire-0.3 && echo 1 || echo 0)
FEATURES := $(strip $(if $(filter 1,$(XWAYLAND)),xwayland) $(if $(filter 1,$(GPU)),gpu))
BUILD := $(CARGO) build --locked --release --target-dir "$(ARTIFACTS)"
SELECTION := --no-default-features --features "$(FEATURES)"
XDG_SHELL := $(shell pkg-config --variable=pkgdatadir wayland-protocols)/stable/xdg-shell/xdg-shell.xml

.PHONY: all prepare force check check-clipboard check-resize check-scroll check-windows
all: $(OUT)/libnooken_wayland.so
ifeq ($(SHARE),1)
all: $(OUT)/nooken-share
endif

prepare:
	bash prepare-smithay.sh

# Let Cargo handle feature selection and incremental builds. Never truncate a
# mapped library or a running helper in an existing installation.
define publish
	@mkdir -p "$(@D)"
	@if ! cmp -s "$(ARTIFACTS)/release/$(@F)" "$@"; then \
		file=$$(mktemp "$@.XXXXXXXX") || exit 1; \
		trap 'rm -f -- "$$file"' EXIT; \
		install -m 755 "$(ARTIFACTS)/release/$(@F)" "$$file" && mv -f "$$file" "$@"; \
	fi
endef

$(OUT)/libnooken_wayland.so: prepare
	$(BUILD) $(SELECTION)
	# Borrowed engine handles must go through the same shared Wayland client.
	nm -D --undefined-only "$(ARTIFACTS)/release/$(@F)" | grep -Eq ' U wl_proxy_create_wrapper(@|$$)'
	$(publish)

# Keep PipeWire and its build dependencies out of the compositor library.
$(OUT)/nooken-share: force
	$(BUILD) --manifest-path share/Cargo.toml
	$(publish)

# A standalone client exercises the public protocol across a process boundary.
$(OUT)/xdg-shell-client.h: $(XDG_SHELL)
	mkdir -p "$(@D)"
	wayland-scanner client-header "$<" "$@"

$(OUT)/xdg-shell-client.c: $(XDG_SHELL)
	mkdir -p "$(@D)"
	wayland-scanner private-code "$<" "$@"

$(OUT)/test_resize_client: $(TESTS)/test_resize_client.c $(OUT)/xdg-shell-client.h $(OUT)/xdg-shell-client.c
	$(CC) $(CFLAGS) $(CPPFLAGS) -std=c11 -Wall -Wextra -Werror=implicit-function-declaration -I"$(OUT)" \
		-o "$@" "$<" "$(OUT)/xdg-shell-client.c" $$(pkg-config --cflags --libs wayland-client)

check: check-windows check-scroll check-clipboard
	$(CARGO) test --locked --target-dir "$(ARTIFACTS)" $(SELECTION)
ifeq ($(SHARE),1)
	$(CARGO) test --locked --target-dir "$(ARTIFACTS)" --manifest-path share/Cargo.toml
endif

check-clipboard: $(OUT)/libnooken_wayland.so
	$(CARGO) test --locked --target-dir "$(ARTIFACTS)" $(SELECTION) --lib clipboard::
	/usr/bin/python3 -B $(TESTS)/test_clipboard.py "$<" $(CLIPBOARD_TEST_ARGS)

check-resize: $(OUT)/libnooken_wayland.so $(OUT)/test_resize_client
	/usr/bin/python3 -B $(TESTS)/test_wayland.py --resize-client "$<" "$(OUT)/test_resize_client"

check-windows: check-resize
	/usr/bin/python3 -B $(TESTS)/test_windows.py "$(OUT)/libnooken_wayland.so" $(WINDOW_TEST_ARGS)

check-scroll: $(OUT)/libnooken_wayland.so
	/usr/bin/python3 -B $(TESTS)/test_scroll.py "$<"
