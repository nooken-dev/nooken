# Nooken Wayland host

Each launch owns a headless [Smithay](https://github.com/Smithay/smithay) display. Its windows share one Wayland
seat and private `WAYLAND_DISPLAY` or an optional per-launch Xwayland server.
Godot keeps its own connection to WSLg or the local Linux desktop. The game
composites surfaces submitted by its clients without capturing the desktop.

[Nooken's Rust window manager](../../window-manager/README.md) selects
placements, focus and animations. This crate owns Wayland protocol state,
the X11 window manager, input, window buffers and presentation. The
[public header](nooken_wayland.h) describes the ABI used by the Linux
bridge. The library reports `Smithay` and ABI version 1 through
`pb_compositor_backend` and `pb_compositor_abi_version`.

## Build

Use Rust 1.94 or newer. On Ubuntu 24.04 x86-64, install the development packages and build locally.

```sh
sudo apt install build-essential pkg-config patch curl ca-certificates util-linux libffi-dev libexpat1-dev \
  libwayland-dev libwayland-bin wayland-protocols libdrm-dev libpixman-1-dev libxkbcommon-dev xkb-data \
  libegl-dev libgles-dev libgbm-dev libpipewire-0.3-dev libspa-0.2-dev libclang-dev
make -C platform/linux/compositor
```

The EGL, GLES and GBM headers enable [GPU buffers](#gpu-buffers). Without
them the build still succeeds and every display offers shared memory only.

The default output is `platform/linux/compositor/build/libnooken_wayland.so`. Use
`OUT=/absolute/directory` with make to choose another output directory.
[prepare-smithay.sh](prepare-smithay.sh) checks the SHA-256 of the pinned
[Smithay source](https://github.com/Smithay/smithay/tree/907cdaa774f9d7d62a2767a4de98bd4c6780df12).
Make calls the script before Cargo. Run `make -C platform/linux/compositor prepare`
before invoking Cargo directly in a fresh checkout. The first build needs
network access for the source archives and locked Cargo dependencies.
The source cache lives under `$XDG_CACHE_HOME/nooken/smithay` and is keyed
by revision and the three local patches. They let the host manage Xwayland's
socket and child, observe seat selection changes, track the background color
of direct copies and drain completed shared memory releases at display shutdown.
The same script pins [x11rb 0.14.0](https://crates.io/crates/x11rb/0.14.0)
and [sets `MSG_NOSIGNAL`](x11rb-nosignal.patch) on its socket writes. If
Xwayland exits first, the window manager receives a broken pipe error and
Godot survives. The host's signal handlers remain untouched.

The server runs in the Rust library. Direct presentation borrows Godot's
display and surface through the host's shared `libwayland-client.so.0`.
The optional [PipeWire helper](share/) uses libclang to generate bindings.
Use `SHARE=0` for builds without screen sharing, or `GPU=0` for shared
memory only. Feature selection is independent of Xwayland support.

Run `python3 tests/linux/compositor/test_wayland.py` with GTK 3 and wayland-utils
installed to check the loaded version and exercise two independent seats.

## Optional X11 applications

The default build includes Smithay’s X11 window manager. Install
the Xwayland executable on the target system to use it.

```sh
sudo apt install xwayland
make -C platform/linux/compositor
```

The launcher can request a private X11 endpoint for an installed application.
`pb_xdisplay()` reserves a Linux abstract Unix socket and returns its display
name. `pb_xauthority()` returns a path to a mode-0600 authority file in the
launch's private runtime directory. Set both `DISPLAY` and `XAUTHORITY` on
that child only. If either is unavailable, unset both and use Wayland.
An absent `/usr/bin/Xwayland` leaves Wayland operational. A separate
Wayland-only build can be produced with
`make -C platform/linux/compositor XWAYLAND=0 OUT="$(mktemp -d)"`.

A client connecting to the X11 socket triggers a rootless Xwayland process.
An app that chooses native Wayland creates no helper process. The abstract
socket works with libxcb even on WSLg's read-only `/tmp/.X11-unix` mount.
Each endpoint requires a separate random MIT cookie and has TCP disabled.
No host socket, user Xauthority file or display setting changes. As with
Wayland, a process with the same user's filesystem access is trusted.

Smithay associates X11 windows with Wayland surfaces. The existing scene
tree composites the app and its popups, and the same seat sends input.
On a Pixman display Xwayland uses shared memory. Apps requiring accelerated GLX, a filesystem
X socket or a separate network namespace may need additional support.
The game respects fixed window sizes. Multiple independent application
instances still require the application to support separate processes.

`pb_destroy()` disconnects and reaps this monitor's Xwayland child and
removes its authority file, even when cancelled during startup. Set
`NOOKEN_XWAYLAND_DEBUG=1` to see Xwayland diagnostics.

## GPU buffers

When the build includes EGL, GLES and GBM, [gpu.rs](src/gpu.rs) probes
the render node, DMA-BUF formats and an offscreen image before advertising
`linux-dmabuf`. Automatic selection tries an
Intel (`i915`, `xe`) node first, then AMD, then NVIDIA, so a hybrid
laptop's discrete GPU can stay asleep. Virtual and WSL nodes are skipped.
Set `NOOKEN_RENDER_NODE=/dev/dri/renderD129` to pick a node, or
`NOOKEN_RENDER_NODE=none` for Pixman. Any other failure also falls back
to Pixman, so WSLg and virtual machines keep the original path.

[Frame composition](src/frame.rs) keeps shared-memory clients on the CPU
even when a render node is available. A single unscaled surface covering the
output needs one pass over the damaged pixels, including when decorations
extend beyond the output edges. Pixman handles partial coverage, source
viewports, overlays, transforms and scaling. Smithay tracks the buffer age
of each writable slot.

A DMA-BUF anywhere in the window, including a popup, selects
[GPU composition](src/frame/accelerated.rs). The GPU keeps a persistent
renderbuffer and copies the changed region into a pixel buffer object.
The first image completes before publication. Subsequent frames use a
fence when available. The host keeps the previous image until the new
readback completes. A slot that missed an update receives the accumulated
damage or a full frame if its history expired. Both paths publish the
same packed image and serial. `pb_gpu()` reports device support.

The native texture bridge can also use `pb_frame_parts()` to read a base
image and one mapped rectangle. The rectangle replaces the same pixels in
the base and can include older damage for that slot. The bridge converts
the two sources directly into the normal RGBA packet. A subsequent change
covering the rectangle lets the compositor discard that mapping because
the next reuse of the slot will refresh those pixels. Otherwise it packs
only the old pixels outside the next change. The ordinary `pb_frame()` and
direct presentation always resolve a pending rectangle before lending
the image. At most one completed mapping is retained per GPU view.

The Linux bridge sets
`NOOKEN_APP_GPU=1` and leaves `LIBGL_ALWAYS_SOFTWARE` unset for children of
a GPU display. The T3 launcher then drops `--disable-gpu`.

EGL and the drivers keep some descriptors open for the life of the process
after the first GPU display. Leak checks count from a warmed-up display.
The host uses implicit synchronization for client DMA-BUFs.

```sh
/usr/bin/python3 tests/linux/compositor/test_gpu_buffers.py --require-gpu
NOOKEN_RENDER_NODE=none /usr/bin/python3 tests/linux/compositor/test_wayland.py
```

## Keyboard and texture updates

The seat flushes key events immediately. For a focused, visible editor the
next poll can wait briefly for the buffer containing the new letter. The
4 ms deadline starts when a printable key, Backspace or Delete is delivered.
If dispatch has yet to receive a changed buffer, the host polls the
Wayland descriptor once for the remainder of the budget and dispatches
ready client events. The wait has a 24 ms cooldown. Rendering a buffer and callbacks can still take time.
Shortcuts, releases and covered clients do not request this wait.

`pb_damage(server, serial, bounds)` returns the bounding rectangle of
the current composite, in output pixels. Right and bottom are exclusive.
It is relative to the **previous scene commit**. Never reuse it across
a skipped commit, a different output size, an unbound texture or a return
from direct display. Missing bounds or an older library require a full copy.

The Linux [bridge](../bridge/src/desktop.rs) checks that both the Wayland
serial and the game's texture sequence are contiguous. For changes of at
most a quarter of the surface it copies only the affected rows to RGBA.
[WindowTexture](../../../game/desktop/window_texture.gd) uploads that region
and copies it into the persistent GPU texture. A full frame updates the
storage directly. The game explicitly queues canvas redraws in Focus.
Unsupported renderers and failed copies fall back to ImageTexture. Use
`NOOKEN_WINDOW_DAMAGE=0` for comparison. The host uploads the composed image to a Godot texture. No desktop readback is needed.

## Visible and covered displays

Each private output advertises `NOOKEN_APP_HZ` in the range 30–240 Hz.
The game uses the current display's refresh at startup unless this variable
is already set. The library falls back to 60 Hz for an absent or invalid
value. A client decides how often to produce new content. A faster output
does not force static pages, video or a busy browser to repaint faster.

Each [view clock](src/clock.rs) advances from its previous deadline
with 0.5 ms of jitter tolerance. Paint time counts toward the current
period. Missed ticks after a long pause are discarded. Only dirty
surfaces are scheduled, including commits that request a frame callback
without changing any pixels. An app can acknowledge a resize on its old
buffer and wait for a callback to submit the replacement. The next tick
releases that callback while retaining the last complete image and serial.
`make check-resize` exercises this handshake on visible and covered windows.

For each tick, pass a JSON array of fully covered screen IDs to the Linux
bridge's `pump` command, using slot argument zero. Skip `desktop_frame(id)`
only for IDs in the reply's `covered` array. Keep those textures cached.
Binding and resuming require a first frame before a window becomes eligible.
Use an empty array when every screen is visible. With an empty argument the
bridge accepts legacy bitmasks in the slot argument and returns a bitmask.

Covered, suspended and detached clients still process Wayland events,
agent activity, title changes, resize requests and close dialogs. The
optional `pb_poll_covered()` entry point limits scene commits and frame
callbacks for mapped hidden clients to 10 Hz. The next visible poll wakes
a deferred frame. The bridge skips pixel access and Godot texture uploads
while hidden, even with older libraries providing only `pb_poll()`.
F9 excludes intentional gaps in delivery from the dropped-frame count.

## Clipboard and keypad

Each game's Rust desktop creates one clipboard and attaches its own displays before launching clients. Standalone displays stay isolated until explicitly joined. Native Wayland selection offers carry the original MIME types. Transfers use file descriptors and stay out of the game scene, MCP and saves. A bounded, nonblocking text copy can survive the owner's exit. A new selection discards the previous copy. A password manager sensitivity hint disables the fallback and export.

On WSL, the Rust bridge transfers text and images on copy, cut and paste shortcuts. An explicit Windows paste offers its payload to the focused seat. The game reads Windows screenshot formats directly when pasting onto the island or opening a preview from Pockets.

Use `make -C platform/linux/compositor check-clipboard CLIPBOARD_TEST_ARGS="--x11 --browser chrome --browser firefox"` for GTK, browser and Xwayland coverage. Use `bash scripts/launch/linux.sh --test-interapp` for a round trip through the game. It also checks the appearance portal and numeric keypad. The input bridge uses the physical switch for keypad key-up and the logical symbol to align the guest XKB Num Lock modifier before key-down.

## App cursors

Each private seat accepts a named `wp_cursor_shape_v1` request or a
`wl_pointer.set_cursor` surface from the current pointer client with the
matching enter serial. A null surface hides the pointer. `pb_hover` sends
motion to a visible client without granting keyboard or button focus.
`pb_pointer_leave` ends the hover when the pointer moves to another app or
the game takes over.

`pb_cursor` reports a revision independent of the app frame. The client
can change the hotspot or animate a busy indicator over a static page.
Only a changed image crosses into Godot, as straight-alpha RGBA8 with a
hotspot in logical pixels. Images above 128 × 128 logical pixels and
unreadable buffers fall back to the arrow. The game uses the closest system
shape for names with no exact Godot equivalent. This pathway is local to
the Linux Wayland player.

## Direct presentation in fullscreen WSLg

The Linux player uses `pb_create_bgra` when the compositor exports it.
`pb_create` keeps the original RGBA ABI for other callers. The game's
[eligibility checks](../../../game/desktop/direct_display.gd) require an
unobstructed 1:1 fullscreen view and a single-threaded render loop.
A 3D monitor, launcher, notification, game UI or F9 uses normal textures.

`pb_present` borrows Godot's own Wayland display and main surface on the
main thread. Godot stops drawing to that surface during exclusive delivery.
The [presenter](src/presenter.rs) lends only the private, size-sealed
image to the host. Client descriptors stay inside the private display.

When the app image is unchanged, the presenter still flushes queued cursor
requests on the shared connection. This needs no extra surface commit,
frame upload or roundtrip.

The host uses XRGB over black. A buffer remains locked until the outer
compositor sends `wl_buffer.release`. A private queue handles those replies.
At most two images are on loan. Under pressure the host presents the most
recent image once space becomes available. If the stall persists the
caller resumes ordinary Godot drawing. Resizing and any gap between
commit serials require full damage. The first regular draw after a direct
session picks up the most recent texture.

```sh
bash tests/linux/compositor/test_flat_shm.sh
bash tests/linux/compositor/test_flat_shm.sh --sanitize
```

## Check two independent displays

The optional test needs Python 3 with GTK 3 introspection bindings. It
creates a temporary private runtime directory, starts two native GTK clients
and checks the rendered buffers, resize and responses to input on both seats.
A GTK iconify request must set a single pending minimize event on the correct
display. Rust consumes that event and keeps the surface mapped. A suspended
slot continues dispatching Wayland events, skips texture copies and releases
its seat. Resuming invalidates old frame requests and republishes the buffer.
It never sends input to the user's desktop.

```sh
sudo apt install python3-gi gir1.2-gtk-3.0
/usr/bin/python3 tests/linux/compositor/test_wayland.py
```

Pass the library path as the first argument when using a custom output
directory. With optional X11 support enabled, also run the following test.

```sh
/usr/bin/python3 -B tests/linux/compositor/test_xwayland.py
```

It runs GTK on two independent X11 monitors, checks focus, typing, pointer,
scroll, minimize, resize and close, verifies that the other monitor's cookie
is rejected, and checks process, socket and descriptor cleanup. A separate
Wayland launch verifies lazy startup. The test also cancels Xwayland while
its first connection is pending.

To measure the headless compositor separately, run
`/usr/bin/python3 tests/linux/compositor/benchmark.py --counts 1 3 5 10`.
The benchmark drives independent GTK windows with animation callbacks.
CPU time includes the compositor and Python polling loop, excluding the
GTK child processes. Timings are per poll that delivered at least one
new buffer across all of the displays. They exclude Godot and the GPU.

The coverage checks use an isolated GTK process. The Python test drives
a fixed 160 Hz host loop and samples commit counts on either side of each
interval. The Rust test verifies input, title updates, skipped transfers,
resize, restore, suspend, detach, rebind and close.

```sh
export NOOKEN_COMPOSITOR_LIBRARY="$PWD/platform/linux/compositor/build/libnooken_wayland.so"
/usr/bin/python3 -B tests/linux/compositor/test_coverage.py "$NOOKEN_COMPOSITOR_LIBRARY"
cargo test --locked --manifest-path platform/linux/bridge/Cargo.toml --lib \
  desktop::tests::covered_client_keeps_events_without_pixel_transfers -- --ignored
```

The previous wlroots host was measured on 16 December 2026. A 960 × 540 GTK animation on Ubuntu 24.04 under WSL2
produced 159.5, 9.5 and 160.0 frames/s over consecutive two-second visible,
covered and restored intervals. Compositor process CPU was 15.2%, 1.5% and
13.9% of one core. Before the timer adjustment the same fixed-rate loop
measured 80 frames/s visible. These are compositor measurements only.
They exclude the GTK process, Godot uploads and physical display timing.

### Historical wlroots measurements

On 15 December 2026, Ubuntu 24.04 under WSL2 delivered these results with
960 × 540 GTK 3 animations. Each sample ran four seconds after at least
20 warmup frames per client, with a one-millisecond sleep between polls.

| Displays | Frames/s per client | Changed poll p50 | Changed poll p95 | Host CPU, one core |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 56.73 | 0.728 ms | 1.393 ms | 9.9% |
| 3 | 57.99–58.24 | 0.759 ms | 1.311 ms | 24.1% |
| 5 | 58.23–58.48 | 1.118 ms | 2.548 ms | 38.2% |
| 10 | 55.98 | 3.469 ms | 5.522 ms | 70.5% |

## Firefox

Run the installer as the Linux user who plays the game.

```sh
platform/linux/install-browser.sh
```

This installs the current Mozilla Firefox en-US Linux x86-64 release under
`~/.local/opt/nooken-firefox/`. The installer checks the signed SHA-512 manifest
against [Mozilla's release key](https://support.mozilla.org/en-US/kb/install-firefox-linux)
and verifies the archive before extraction. It needs curl, Python 3, GnuPG,
gpgv, tar and xz. On Ubuntu 24.04 the runtime needs GTK 3, libdbus-glib-1-2,
libasound2t64, libx11-xcb1 and libgbm1. There is no Snap installation or change
to the desktop default browser. To reproduce the tested build, supply
`162.0.1` as the first argument. Rerun without a version to install a newer
stable release.

The launcher at `~/.local/bin/nooken-firefox` requires an island socket.
The first Personal Firefox profile lives under
`${XDG_DATA_HOME:-$HOME/.local/share}/nooken/firefox/default`. Its first
launch can show Firefox's welcome and terms screen. Existing browser profiles
are separate. The [launch service](../bridge/src/session.rs) sets
`NOOKEN_FIREFOX_PROFILE` for each computer and extra instance. The profile
root for physical computers is
`${XDG_DATA_HOME:-$HOME/.local/share}/nooken/sessions/<id-hash>/<kind>-<instance>`.
Portable and Personal use the original shared Firefox profile. Shared Chrome uses
`${XDG_DATA_HOME:-$HOME/.local/share}/nooken/shared/chrome` and can reuse an existing
profile directory in place. Hosted HTTP links open in the running browser for their
desktop, using its private display and profile.

The optional integration check runs offline with a throwaway profile and
Mozilla's automated-test preferences for first-run UI. It samples a known
pixel from a local HTML page, requests a native resize, clicks an input, types
text, scrolls, navigates to a second local page and checks the browser's title
changes before asking Firefox to close. Supply the library path as an argument
when using a custom output directory.

```sh
/usr/bin/python3 tests/linux/compositor/test_browser.py
/usr/bin/python3 tests/linux/compositor/test_browser.py --chrome
```

## Multiple-window checks

Run `make -C platform/linux/compositor check-windows WINDOW_TEST_ARGS=--x11` for
GTK windows, transient dialogs, menus and teardown on Wayland and Xwayland.
Omit the argument for a Wayland-only build. The game-level test
`bash scripts/launch/linux.sh --test-surfaces` uses disposable Chrome and Mousepad
sessions, a local page and a desktop file picker portal fixture.

## Buffer and input ownership

* `pb_poll` dispatches protocol traffic with a zero timeout. Starting a
  new X11 session also performs the local XWM handshake. A private output
  schedules frames. Clients producing no damage can stay idle. The game
  and [WSL development renderer](../../../scripts/launch/windows/HighRefresh.cmd) supply the
  display rate as described [above](#visible-and-covered-displays).
* GTK clients supply Wayland shared-memory buffers. The selected
  [composition path](#gpu-buffers) writes the scene into a BGRA8 or RGBA8
  shared-memory image. The host holds the submitted
  buffer until its successor is ready. `pb_frame` borrows the pixels, with a
  serial so the engine can skip unchanged frames. For normal textures Rust
  copies new pixels to a reusable Godot RGBA byte array, which the engine uploads. This path uses
  CPU compositing and a GPU upload. Its performance depends on window area,
  damage frequency and the GPU driver in the host session.
* With `pb_windows_enable`, each mapped xdg toplevel or managed X11 window
  gets a scene, frame clock, geometry, damage and frame serial of its
  own. `pb_window_take` transfers a pending view to the game. Releasing that
  view leaves sibling windows and the shared process alive. Rust keeps the
  display alive until its last owner exits. The first window can close first.
  Legacy single-view clients retain the original API.
* A transient gets a parent token for placement and focus. Modal hints use
  xdg-dialog-v1, X11 modal state or
  a fixed-size parented dialog. Xdg popups, subsurfaces and X11 override-
  redirect menus stay with their owner. Apps can enforce a minimum size.
  A menu outside its output can still clip. Content that the app draws
  inside an existing surface stays part of that surface.
* Wayland drag-and-drop between sibling windows stays on their shared seat.
  The compositor tracks the pointer grab and a bounded preview image.
  A Chrome tab can detach on release or land on a sibling tab strip.
  The host does not read the tab payload or export it to other displays.
* The game chooses the active seat. Surface hit testing uses the scene tree.
  Mouse buttons use Linux `BTN_*` codes, keys use evdev codes, and XKB tracks
  modifiers. Participating displays share one selection. Native IME
  remains outside this backend. DMA-BUF clients need a GPU display.
* `pb_close` asks the active top-level window to close and allows save
  dialogs to appear. A view reports `PB_CLOSE_CONFIRMED` only when the
  requested native client has disconnected and no roles remain. A remap
  clears the request. This lets the host release an exited viewer without
  waiting for its private session helper to quit. Unmaps and tray apps keep
  their recovery period. For legacy X11 clients without `WM_DELETE_WINDOW`,
  Smithay destroys the X11 window. Save work in those apps before closing
  their monitor. Destroying a display disconnects all clients on it.
  A separate socket limits which windows are composited together. Apps run
  with the current user's file and process privileges.
