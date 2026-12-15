# Puffin Bay on Wayland

The experiment turns the island into a spatial Linux workspace. The game owns the display surfaces for the apps it launches. They remain in the world while you walk around, switch tools or work up close. This is a nested compositor running inside a Wayland session. It does not change the login session, replace your desktop shell or capture other windows.

![The Linux island with three live applications on movable screens](../evidence/desktop/wayland.png)

## Play

On a high-refresh Windows display, try [the optional host renderer](HighRefresh.md) with `bash linux/run.sh --high-refresh`. It runs the island scene in Windows Godot and keeps the compositor, applications, jobs and save ownership in WSL. The regular launch below runs the entire game on Linux.

For the WSLg player on the configured development PC, open PowerShell and run

```powershell
wsl.exe -d PuffinBay --cd /home/puffin/code/GameOS --exec /bin/bash linux/run.sh --mcp
```

On a configured Linux desktop, run `bash linux/run.sh` inside the repository. Add `--mcp` for [live agent controls](../linux/mcp/README.md). The WSL distribution is only a development host. The regular WSLg and Linux desktop launches use the Linux Godot executable, Wayland display driver, Rust extension and Linux applications.

## Working with windows

Use a computer on the island and select **Firefox** or **T3 Code**. To work in two apps, choose **+ New** on the dock, select **Mousepad**, then choose **Tiled**. Click either app to type directly into it. The **F1 → App windows** guide has the controls.

The island starts with virtual screens hidden. While walking, press **V** or click the headset in the upper right to wear it. You can also choose **Phone → Outfits → VR headset → Wear it**. This is a wearable for your character. No VR hardware is required.

The headset reveals live, unminimized apps in the current area. Taking it off hides their 3D surfaces and disables their click targets. You can still use the dock and flat windows, and the apps keep running. Putting it back on restores the screens at their current positions. The physical computer, TV and other island objects remain in place.

| To | Use |
| --- | --- |
| Resume work on a computer | Select the app on the computer, or choose **Resume windows**. Click the computer name in the dock to switch between running workspaces. |
| Use the personal workspace | Open an app from the phone. From the island, **Ctrl + L** opens Firefox and **Ctrl + T** opens T3 Code. These keep the original personal profiles. |
| Open another window | Choose **+ New**, or press **F8** and select a tile under **New window**. Firefox and T3 get a separate profile for each additional window. Use tabs inside Firefox to share one profile. |
| Minimize and restore | Click **−** or the active app in the dock. A yellow line marks a minimized app. The dock moves to the top of the island when you return to walking. Click the app to restore it. |
| Switch focus | Click an app or its dock button. **Ctrl + F8** cycles through this computer's apps. Add **Shift** to reverse. |
| Tile windows | Choose **Tiled**. Drag a title onto another tile to swap them. Drag the main divider where shown to resize both sides, or double-click it to reset. |
| Float and snap | Choose **Floating**. Drag a title to move, an outer edge to resize, a side to snap to a half or a corner to snap to a quarter. The top edge maximizes. **Esc** cancels a drag. |
| Maximize and restore | Double-click the title or use the expand button. Choosing another window restores the group. |
| Leave an app | **Esc** returns to the island without changing your headset. Click a dock icon to reopen a flat window. |
| Work in 3D | Choose **VR** in the title bar to put on the headset. With it on, choose **3D** to see the screen on the island. Drag the screen to move and scroll during the drag for depth. Drag edges to scale, right-drag to turn or add **Shift** to roll. **Shift + E** types directly on the screen under the pointer. **F8 → Arrange screens** reframes the group, including empty slots. With the headset off, choose **F8 → Wear VR headset** to equip it and arrange screens. |
| Close an application | Click **×** to request a normal quit. The app can ask about unsaved work. **Remove screen** in the picker detaches the display and leaves its app in that computer's **F8** list. |

**Save work before quitting Puffin Bay.** Quitting disconnects the hosted clients. Screen placements, live bindings and open windows belong to this play session. Island objects, headset choice, work corners, saved files, profile data, layout mode and split ratio survive a restart. Each app controls whether it reopens documents and tabs.

### What a computer owns

A computer's saved object ID determines its window group. Moving or renaming a computer, changing its screen number or sharing a work corner with another desk keeps its apps separate. The default mode is **Floating**. Two computers with the same name are numbered, and the switcher shows their locations.

Firefox, T3 Code, Mousepad and Calculator use separate app data for each computer and numbered instance. A new Firefox or T3 profile may need onboarding and sign-in. The phone's first Firefox and T3 profiles remain at their original locations. T3 does not import Windows conversations. Terminal, Codex and OpenCode run separate processes in the source checkout with the same Linux user account, filesystem access and CLI configuration. These workspaces are organizational boundaries. They provide no OS account isolation.

There are ten concurrent Linux client slots across the island, including minimized and detached clients. Close an app to free one. Use **+ New** for another independently managed window. A client's own secondary windows and dialogs share its Wayland display. The app's minimum size can require scaling or margins in a small tile. Use maximize for more room.

## Build on Linux

Use an x86-64 Linux Wayland session with wlroots **0.17.x**, Rust 1.94 or newer, and the Godot 4.8 Linux standard binary on PATH or at `~/.local/bin/godot`. The compositor uses the unstable wlroots C API. Check the series before building on a rolling distribution. The packages below are for Ubuntu 24.04.

```sh
sudo apt install build-essential pkg-config libwlroots-dev libwayland-dev libwayland-bin \
  wayland-protocols libdrm-dev libpixman-1-dev libxkbcommon-dev libmpv2 libpulse0 \
  libasound2t64 libdecor-0-plugin-1-cairo libwayland-egl1 libegl1 libgl1-mesa-dri \
  libgl1 mesa-vulkan-drivers vulkan-tools wayland-utils galculator gtk-3-examples \
  mousepad xfce4-terminal dbus-x11 fonts-dejavu-core fonts-liberation rsync \
  python3-gi gir1.2-gtk-3.0 curl ca-certificates gnupg xz-utils libnss3 libnspr4 \
  libsecret-1-0 libnotify4 libx11-xcb1 libdbus-glib-1-2 libgbm1 xdg-utils ripgrep
bash linux/install-agents.sh
bash linux/install-t3.sh
bash linux/install-browser.sh
bash linux/run.sh --prepare
bash linux/run.sh --mcp
```

Install your normal hardware Vulkan driver on native Linux. The three optional app installers use verified downloads under the current user's home. [T3 Nightly](https://github.com/pingdotgg/t3code/releases/tag/v0.1.17-nightly.20261215.6275) runs with Electron's sandbox enabled. [OpenCode](https://github.com/anomalyco/opencode/releases/tag/v2.5.1) and Codex require a login on a fresh machine. Use `opencode auth login` and `codex login`. The [OpenCode configuration](https://opencode.ai/v2/docs/config/) can select a default model. Credentials, test responses and user configuration stay outside this repository.

Keep the checkout on the Linux filesystem. The launcher builds from `linux/bridge/Cargo.toml`, using the shared Rust sources. It synchronizes island resources into `~/.cache/puffin/island`, builds the extension and compositor under `~/.cache/puffin` and imports assets with Linux Godot. Set `PUFFIN_IMPORT=1` to force reimport. The normal game profile is under `~/.local/share/GameOS/Puffin Bay`. The XDG environment can relocate those paths. Do not edit the generated project.

## WSLg graphics

Use [WSL2 with WSLg](https://learn.microsoft.com/en-us/windows/wsl/tutorials/gui-apps) and a current Windows display driver. Confirm `wayland-info` finds the parent display and `/dev/dxg` is present. For hardware Vulkan on this machine, build the private Mesa Dozen runtime once.

```sh
sudo apt install patch python3-venv python3-packaging python3-yaml python3-mako \
  python3-ply ninja-build flex bison libelf-dev libzstd-dev libexpat1-dev \
  libudev-dev libdisplay-info-dev zlib1g-dev
bash linux/build-dzn.sh
bash linux/run.sh
```

[Dozen](../linux/build-dzn.sh) is experimental and reports non-conformance. It translates Vulkan to Direct3D 12 on this WSLg host. The launcher selects the private Vulkan driver for the game only. It leaves system drivers untouched. `PUFFIN_GPU=0` selected the RTX 5090 here. Check the Godot startup log and use the GPU index shown by the build script if needed. `PUFFIN_RENDERER=system` uses the system Vulkan loader. `PUFFIN_RENDERER=gl` selects the OpenGL fallback. Without the private runtime, WSLg falls back to OpenGL automatically. Native Linux uses system Vulkan by default.

The [small texture fix](../linux/dzn-wsl-nvidia.patch) uses Mesa's existing aligned transfer fallback on NVIDIA. Without it, small uploads including the white texture used by Godot's UI could become transparent. An isolated test of 4×4 and 64×64 white textures reproduced the problem. The corrected images matched and the AMD control was unchanged. Dozen also rendered a 2×2 grid or a dark cast with layered SSAO. A [single-pass contact shader](../island/shaders/contact.gdshader) samples resolved depth and normals on this path. High retains 4× MSAA, soft shadows, ACES, glow and distance blur. Native Vulkan retains Godot's regular SSAO.

## Measurements

[Recorded results](../evidence/desktop/wayland.json) from 15 December 2026 used 1600 × 960 at High with Godot 4.8 and an RTX 5090. WSLg advertised a 60 Hz Wayland output. Each application sample covers about five seconds. FPS counts game frames. A static app can correctly provide zero new buffers. **F9** shows rendering and update rates. CPU is the game process's fraction of total Linux CPU time. NVIDIA utilization and VRAM cover the entire matching adapter, including other processes. Missing counters are shown as unavailable.

| Scene | Presentation | FPS | Frame p95 | Mean GPU busy |
| --- | --- | ---: | ---: | ---: |
| Initial OpenGL, Calculator | VSync | 29.0 | 36.67 ms | — |
| Initial OpenGL, three apps | VSync | 32.8 | 36.42 ms | — |
| Forward+, Calculator | VSync | 60.1 | 17.15 ms | 13.6% |
| Calculator, Mousepad, animated Fishbowl | VSync | 59.4 | 18.91 ms | 14.9% |
| Same three apps | Mailbox | 82.3 | 14.16 ms | 14.1% |
| T3 Code, Firefox, terminal | VSync | 60.9 | 16.88 ms | 10.6% |
| Same workspace | Mailbox | 85.9 | 15.34 ms | 14.9% |
| Same workspace, VSync restored | VSync | 61.0 | 16.66 ms | 11.1% |

Other workspace runs measured 60.8 and 39.1 FPS. The slow sample had a p95 of 40.13 ms. The cause of that variation is unresolved. The isolated walking run measured 87.9 FPS, p95 13.11 ms. Eight scene regions covering 194,310 pixels had mean absolute RGB errors of 3.43, 3.31 and 3.17 levels out of 255 against the [Windows reference](../evidence/desktop/three-apps.png). Apps were excluded and moving scenery can affect that comparison.

Disable VSync in Settings to use mailbox presentation on Dozen. The game can produce frames faster than WSLg displays them. The earlier [Windows run](WindowsDesktop.md) used Direct3D 12, different apps and a 160 Hz output with VSync. The results cannot isolate driver cost. [Godot Forward+](https://docs.godotengine.org/en/stable/tutorials/rendering/renderers.html) uses a graphics API. CUDA visibility does not determine presentation speed. The next comparison should run these same tests on a native Linux NVIDIA Vulkan driver with the display set to 160 Hz.

## Verification

```sh
cargo test --locked --manifest-path linux/bridge/Cargo.toml --lib
bash linux/run.sh --verify-island --measure
bash linux/run.sh --test-wayland
bash linux/run.sh --test-workspace
bash linux/run.sh --test-profiles
bash linux/run.sh --test-windows
GODOT="$HOME/.local/bin/godot" python3 linux/mcp/test_server.py
```

The island diagnostic uses a clean profile. The Wayland test checks native pointer and keyboard input, app redraws, resize, 3D ray hits, static reattachment, UI pixels, color and timing. The current color check samples 205,245 pixels across ten regions shared with the older Windows scene. It excludes the new dock, headset and live app contents. The workspace check uses disposable browser and T3 profiles, a local HTML fixture and a terminal. It exercises T3 redraw, navigation, focus switching and rendering. Linux tests exclude the Windows-only WebView2 and Workbench integrations.

The profile check opens three isolated Firefox profiles on one local fixture and verifies persistence after a clean restart, then launches two T3 processes. The window check drives the game UI on two computers assigned to the same project, exercises real app input, resizing, swapping, snapping and the dock, and checks a second Firefox instance. It toggles the headset, verifies hidden screens cannot receive clicks, and checks that the original sessions and 3D positions survive. Both use private test directories. The same suites run with `--high-refresh` before the test switch.

The optional live check `bash linux/run.sh --test-workspace --agents` sends two short arithmetic prompts from an empty working directory through the terminal, using the signed-in Codex account and the Xiaomi Token Plan CN MiMo v2.6 Pro model in OpenCode. This can consume provider quota. Both returned the expected answers in this run. The test does not submit a T3 conversation. Diagnostic logs and replies are local to the private test directory printed at startup.

## Boundaries and next steps

Each hosted app connects to its own [wlroots display](../linux/compositor/README.md). Pixman composites CPU shared memory. Rust copies new frames into Godot and the engine uploads them to the GPU. Flat and spatial views share a texture. Dialogs can be clipped, clipboard contents stay per display, and Xwayland, IME, arbitrary installed applications and transparent OS-wide notification routing remain future work. Apps have the normal Linux user's file permissions. The socket isolates display traffic only.

For a standalone desktop, prioritize a shared seat with separate top-level surfaces and popups, explicit focus and clipboard policy, a notification service, and persistent workspace layouts. Measure DMA-BUF import with synchronization on native Linux before attempting a direct DRM/KMS login session. Use the [local MCP tools](../linux/mcp/README.md) for bounded world edits and status notices. New meshes and mechanics go through normal source changes, testing and version control.
