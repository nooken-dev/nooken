# Puffin Bay Wayland host

Each launch owns a headless wlroots display. Its windows share one Wayland
seat and private `WAYLAND_DISPLAY` or an optional per-launch Xwayland server.
Godot keeps its own connection to WSLg or the local Linux desktop. The game
composites surfaces submitted by its clients without capturing the desktop.

## Build

On Ubuntu 24.04 x86-64, install the development packages and build locally.

```sh
sudo apt install build-essential pkg-config git meson ninja-build bison libffi-dev libexpat1-dev \
  libwayland-dev libwayland-bin wayland-protocols libdrm-dev libpixman-1-dev libxkbcommon-dev xkb-data \
  libegl-dev libgles-dev libgbm-dev
make -C platform/linux/compositor
```

The EGL, GLES and GBM headers enable [GPU buffers](#gpu-buffers). Without
them the build still succeeds and every display offers shared memory only.

The default output is `platform/linux/compositor/build/libpuffin_wayland.so`. Use
`OUT=/absolute/directory` with make to choose another output directory.
The compositor targets the unstable **wlroots 0.20** API. Make uses the
system `wlroots-0.20` package from 0.20.3 onward. On older distributions
[with-wlroots.sh](with-wlroots.sh) fetches pinned upstream releases, verifies
their commit IDs and builds wlroots 0.20.3 with the headless backend and
Pixman. The first build needs network access. Subsequent builds reuse the
SDK under `$XDG_CACHE_HOME/puffin` (normally `~/.cache/puffin`).

The private build links the Wayland server into the plugin and hides
its symbols. Flat SHM borrows Godot's display and surface, so both use
the host's shared `libwayland-client.so.0`. No global library paths change.
Run `python3 tests/linux/compositor/test_wayland.py` with GTK 3 and wayland-utils
installed to check the loaded version and exercise two independent seats.

## Optional X11 applications

On Ubuntu 24.04, install the system Xwayland binary and the development
headers for Xauthority and XCB. The private build detects these packages
and enables Xwayland. This Linux build uses glibc's spawn and pidfd functions.

```sh
sudo apt install xwayland libxau-dev libxcb-composite0-dev libxcb-ewmh-dev libxcb-icccm4-dev \
  libxcb-render0-dev libxcb-res0-dev libxcb-xfixes0-dev
make -B -C platform/linux/compositor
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

wlroots associates X11 windows with Wayland surfaces. The existing scene
tree composites the app and its popups, and the same seat sends input.
On a Pixman display Xwayland uses shared memory. Apps requiring accelerated GLX, a filesystem
X socket or a separate network namespace may need additional support.
The game respects fixed window sizes. Multiple independent application
instances still require the application to support separate processes.

`pb_destroy()` disconnects and reaps this monitor's Xwayland child and
removes its authority file, even when cancelled during startup. Set
`PUFFIN_XWAYLAND_DEBUG=1` to see Xwayland diagnostics. With wlroots 0.20.3,
rapid GTK window destruction can produce XCB BadWindow (code 3) messages
while the window manager handles pending property updates.

## GPU buffers

Vulkan and EGL clients need `linux-dmabuf` to present a Wayland surface.
Telegram's Qt RHI, Electron and games otherwise run without ever mapping
a window. When the build has wlroots' GLES2 renderer and GBM allocator,
each display opens a render node, composites its scene there and offers
`linux-dmabuf` v4 and `wl_drm`. [gpu_frames.c](gpu_frames.c) selects an
Intel (`i915`, `xe`) node first, then AMD, then NVIDIA, so a hybrid
laptop's discrete GPU can stay asleep. Virtual and WSL nodes are skipped.
Set `PUFFIN_RENDER_NODE=/dev/dri/renderD129` to pick a node, or
`PUFFIN_RENDER_NODE=none` for Pixman. Any other failure also falls back
to Pixman, so WSLg and virtual machines keep the original path.

The GPU copies only the damaged rows into a pixel buffer object and signals
a fence. The next `pb_poll` or `pb_frame` copies them into a packed memfd
image without waiting. `pb_frame`, `pb_damage`, `pb_present` and cursor
images keep their CPU contract. A printable key waits for its own readback,
so the typing deadline below still applies. A driver without OpenGL ES 3
reads back synchronously. `pb_gpu()` reports the mode. The Linux bridge sets
`PUFFIN_APP_GPU=1` and leaves `LIBGL_ALWAYS_SOFTWARE` unset for children of
a GPU display. The T3 launcher then drops `--disable-gpu`.

EGL and the drivers keep some descriptors open for the life of the process
after the first GPU display. Leak checks count from a warmed-up display.
`wp_linux_drm_syncobj_v1` (explicit sync) is not offered, because wlroots'
GLES2 renderer has no timeline support. Clients use implicit sync.

```sh
/usr/bin/python3 tests/linux/compositor/test_gpu_buffers.py --require-gpu
PUFFIN_RENDER_NODE=none /usr/bin/python3 tests/linux/compositor/test_wayland.py
```

## Keyboard and texture updates

The seat flushes key events immediately. For a focused, visible editor the
next poll can wait briefly for the buffer containing the new letter. The
4 ms deadline starts when a printable key, Backspace or Delete is delivered.
Polling the Wayland event loop uses only whole milliseconds left in that
budget. It stops on a new output serial or after eight dispatches. The wait
has a 24 ms cooldown. Rendering a buffer and callbacks can still take time.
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
`PUFFIN_WINDOW_DAMAGE=0` for comparison. These are CPU-composited
Wayland buffers with GPU texture uploads. No desktop readback is needed.

## Visible and covered displays

Each private output advertises `PUFFIN_APP_HZ` in the range 30–240 Hz.
The game uses the current display's refresh at startup unless this variable
is already set. The library falls back to 60 Hz for an absent or invalid
value. A client decides how often to produce new content. A faster output
does not force static pages, video or a busy browser to repaint faster.

The headless output arms its next timer after the scene
commit. A 6 ms timer following a 0.6 ms paint misses a 160 Hz game's
6.25 ms tick. The private output can finish a pending frame on that next
tick, with a 0.5 ms tolerance for jitter. Each output advances its deadline
by one refresh period, preserving the timing difference when a poll is
late. This keeps a 60 Hz client near 60 updates/s at 68 game ticks/s. A
pause discards stale deadlines. Idle outputs stay idle.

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
The host accepts only the private Pixman output. Scene composition stays
locked on, including for a single opaque child. A client can never lend
its own descriptor directly to the host.

When the app image is unchanged, the presenter still flushes queued cursor
requests on the shared connection. This needs no extra surface commit,
frame upload or roundtrip.

The host uses XRGB over black. A buffer remains locked until the outer
compositor sends `wl_buffer.release`. A private queue handles those replies.
At most two images are on loan. Under pressure the host presents the most
recent image once space becomes available. If the stall persists the
caller resumes ordinary Godot drawing. Resizing and any gap between
commit serials require full damage. The first regular draw after a direct
session picks up the most recent texture. See the [measurements and
rollback options](../../../docs/LinuxPerformance.md#fullscreen-apps-at-3840--1600).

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
export PUFFIN_COMPOSITOR_LIBRARY="$PWD/platform/linux/compositor/build/libpuffin_wayland.so"
/usr/bin/python3 -B tests/linux/compositor/test_coverage.py "$PUFFIN_COMPOSITOR_LIBRARY"
cargo test --locked --manifest-path platform/linux/bridge/Cargo.toml --lib \
  desktop::tests::covered_client_keeps_events_without_pixel_transfers -- --ignored
```

On 16 December 2026, a 960 × 540 GTK animation on Ubuntu 24.04 under WSL2
produced 159.5, 9.5 and 160.0 frames/s over consecutive two-second visible,
covered and restored intervals. Compositor process CPU was 15.2%, 1.5% and
13.9% of one core. Before the timer adjustment the same fixed-rate loop
measured 80 frames/s visible. These are compositor measurements only.
They exclude the GTK process, Godot uploads and physical display timing.

### Local measurements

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
`~/.local/opt/puffin-firefox/`. The installer checks the signed SHA-512 manifest
against [Mozilla's release key](https://support.mozilla.org/en-US/kb/install-firefox-linux)
and verifies the archive before extraction. It needs curl, Python 3, GnuPG,
gpgv, tar and xz. On Ubuntu 24.04 the runtime needs GTK 3, libdbus-glib-1-2,
libasound2t64, libx11-xcb1 and libgbm1. There is no Snap installation or change
to the desktop default browser. To reproduce the tested build, supply
`162.0.1` as the first argument. Rerun without a version to install a newer
stable release.

The launcher at `~/.local/bin/puffin-firefox` requires an island socket.
The first Personal Firefox profile lives under
`${XDG_DATA_HOME:-$HOME/.local/share}/puffin-bay/firefox/default`. Its first
launch can show Firefox's welcome and terms screen. Existing browser profiles
are separate. The [launch service](../bridge/src/session.rs) sets
`PUFFIN_FIREFOX_PROFILE` for each computer and extra instance. The profile
root for physical computers is
`${XDG_DATA_HOME:-$HOME/.local/share}/puffin-bay/sessions/<id-hash>/<kind>-<instance>`.
Portable and Personal use the original shared Firefox profile. Shared Chrome uses
`${XDG_DATA_HOME:-$HOME/.local/share}/puffin-bay/shared/chrome` and can reuse an existing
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
  and [WSL development renderer](../../../docs/HighRefresh.md) supply the
  display rate as described [above](#visible-and-covered-displays).
* GTK clients supply Wayland shared-memory buffers. Pixman, or the GPU on a
  [GPU display](#gpu-buffers), composites the scene into a BGRA8 or RGBA8
  shared-memory image. The host holds the submitted
  buffer until its successor is ready. `pb_frame` borrows the pixels, with a
  serial so the engine can skip unchanged frames. For normal textures Rust
  copies new pixels to a reusable Godot RGBA byte array, which the engine uploads. This path uses
  CPU compositing and a GPU upload. Its performance depends on window area,
  damage frequency and the GPU driver in the host session.
* With `pb_windows_enable`, each mapped xdg toplevel or managed X11 window
  gets a scene, headless output, geometry, damage and frame serial of its
  own. `pb_window_take` transfers a pending view to the game. Releasing that
  view leaves sibling windows and the shared process alive. Rust keeps the
  display alive until its last owner exits. The first window can close first.
  Legacy single-view clients retain the original API.
* A transient gets a parent token for placement and focus. Modal hints use
  xdg-dialog-v1 when its XML is installed at build time, X11 modal state or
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
  dialogs to appear. For legacy X11 clients without `WM_DELETE_WINDOW`,
  wlroots disconnects the client. Save work in those apps before closing
  their monitor. Destroying a display disconnects all clients on it.
  A separate socket limits which windows are composited together. Apps run
  with the current user's file and process privileges.
