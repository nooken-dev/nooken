# Puffin Bay Wayland host

Each monitor owns one headless wlroots display. Apps connect through its
private `WAYLAND_DISPLAY` or an optional per-monitor Xwayland server.
Godot keeps its own connection to WSLg or the local Linux desktop. The game
composites surfaces submitted by its clients without capturing the desktop.

## Build

On Ubuntu 24.04 x86-64, install the development packages and build locally.

```sh
sudo apt install build-essential pkg-config libwlroots-dev libwayland-dev libwayland-bin wayland-protocols libdrm-dev libpixman-1-dev libxkbcommon-dev
make -C linux/compositor
```

The default output is `linux/compositor/build/libpuffin_wayland.so`. Use
`OUT=/absolute/directory` with make to choose another output directory.
This code uses the unstable wlroots 0.17.x compositor API. A different
wlroots series needs an adapter or a build against 0.17.x.

## Optional X11 applications

On Ubuntu 24.04, install the system Xwayland binary and the development
headers for Xauthority. The nested compositor requires wlroots 0.17 with
Xwayland enabled. This Linux build uses glibc's spawn and pidfd functions.

```sh
sudo apt install xwayland libxau-dev
make -B -C linux/compositor
```

The launcher can request a private X11 endpoint for an installed application.
`pb_xdisplay()` reserves a Linux abstract Unix socket and returns its display
name. `pb_xauthority()` returns a path to a mode-0600 authority file in the
monitor's private runtime directory. Set both `DISPLAY` and `XAUTHORITY` on
that child only. If either is unavailable, unset both and use Wayland.
An absent `/usr/bin/Xwayland` leaves Wayland operational. A separate
Wayland-only build can be produced with
`make -C linux/compositor XWAYLAND=0 OUT="$(mktemp -d)"`.

A client connecting to the X11 socket triggers a rootless Xwayland process.
An app that chooses native Wayland creates no helper process. The abstract
socket works with libxcb even on WSLg's read-only `/tmp/.X11-unix` mount.
Each endpoint requires a separate random MIT cookie and has TCP disabled.
No host socket, user Xauthority file or display setting changes. As with
Wayland, a process with the same user's filesystem access is trusted.

wlroots associates X11 windows with Wayland surfaces. The existing scene
tree composites the app and its popups, and the same seat sends input.
Xwayland uses shared memory. Apps requiring accelerated GLX, a filesystem
X socket or a separate network namespace may need additional support.
The game respects fixed window sizes. Multiple independent application
instances still require the application to support separate processes.

`pb_destroy()` disconnects and reaps this monitor's Xwayland child and
removes its authority file, even when cancelled during startup. Set
`PUFFIN_XWAYLAND_DEBUG=1` to see Xwayland diagnostics. With wlroots 0.17.1,
rapid GTK window destruction can produce XCB BadWindow (code 3) messages
while the window manager handles pending property updates.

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
/usr/bin/python3 linux/compositor/test_wayland.py
```

Pass the library path as the first argument when using a custom output
directory. With optional X11 support enabled, also run the following test.

```sh
/usr/bin/python3 -B linux/compositor/test_xwayland.py
```

It runs GTK on two independent X11 monitors, checks focus, typing, pointer,
scroll, minimize, resize and close, verifies that the other monitor's cookie
is rejected, and checks process, socket and descriptor cleanup. A separate
Wayland launch verifies lazy startup. The test also cancels Xwayland while
its first connection is pending.

To measure the headless compositor separately, run
`/usr/bin/python3 linux/compositor/benchmark.py --counts 1 3 5 10`.
The benchmark drives independent GTK windows with animation callbacks.
CPU time includes the compositor and Python polling loop, excluding the
GTK child processes. Timings are per poll that delivered at least one
new buffer across all of the displays. They exclude Godot and the GPU.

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
linux/install-browser.sh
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
root is `${XDG_DATA_HOME:-$HOME/.local/share}/puffin-bay/sessions/<id-hash>/<kind>-<instance>`.
The ID hash keeps raw object identifiers out of paths. Firefox tabs in a
single window share that profile. T3 uses its own config and server data
under the same per-instance scheme.

The optional integration check runs offline with a throwaway profile and
Mozilla's automated-test preferences for first-run UI. It samples a known
pixel from a local HTML page, requests a native resize, clicks an input, types
text, scrolls, navigates to a second local page and checks the browser's title
changes before asking Firefox to close. Supply the library path as an argument
when using a custom output directory.

```sh
/usr/bin/python3 linux/compositor/test_browser.py
```

## Buffer and input ownership

* `pb_poll` dispatches protocol traffic with a zero timeout. Starting a
  new X11 session also performs the local XWM handshake. A private output
  schedules frames. Clients producing no damage can stay idle. The default
  rate is 60 Hz. Set `PUFFIN_APP_HZ` to an integer from 30 to 240 to override
  it. The [WSL development renderer](../../docs/HighRefresh.md) supplies the
  host display rate. Client and transport limits can reduce actual updates.
* GTK clients supply Wayland shared-memory buffers. Pixman composites the
  scene into an RGBA8 shared-memory swapchain. The host holds the submitted
  buffer until its successor is ready. `pb_frame` borrows the pixels, with a
  serial so the engine can skip unchanged frames. Rust copies new pixels to
  a Godot byte array and the engine uploads them to a texture. This path uses
  CPU compositing and a GPU upload. Its performance depends on window area,
  damage frequency and the GPU driver in the host session.
* The root application's committed window geometry determines the texture
  size. Client decoration shadows sit outside this region. Subsurfaces,
  transient windows and xdg popups share the same scene. Large dialogs can
  be clipped by the parent output. The app may enforce its own minimum size.
* The game chooses the active seat. Surface hit testing uses the scene tree.
  Mouse buttons use Linux `BTN_*` codes, keys use evdev codes, and XKB tracks
  modifiers. Each display has a local clipboard. Host clipboard integration,
  native IME and hardware DMA-BUF clients remain outside this backend.
* `pb_close` asks the active top-level window to close and allows save
  dialogs to appear. For legacy X11 clients without `WM_DELETE_WINDOW`,
  wlroots disconnects the client. Save work in those apps before closing
  their monitor. Destroying a display disconnects all clients on it.
  A separate socket limits which windows are composited together. Apps run
  with the current user's file and process privileges.
