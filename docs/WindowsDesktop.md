# Windows apps on the island

Landside has an experimental Windows desktop mode in the existing Godot game. The island, player and desktop monitors share the same 3D scene. The source application is a real running Windows process. The pixels on the quad come from its selected window. Edits, navigation and saves take effect in that process.

Windows capture depends on Windows focus and window placement. For applications hosted in a private Wayland session, use the [Linux player](Linux.md).

## Try it

1. Start [scripts/launch/windows/Desktop.cmd](../scripts/launch/windows/Desktop.cmd) on Windows x64. With a built checkout this runs `dist\Landside.exe --rendering-driver d3d12 -- --desktop-lab`. The regular [scripts/launch/windows/Play.cmd](../scripts/launch/windows/Play.cmd) still starts the usual island. F8 also works there, with the slower Vulkan compatibility path.
2. Press **F8** to open the picker. Press **V** while walking to wear or remove the VR headset. Only the headset reveals virtual screens. Your flat windows work either way.
3. Pick a screen number, then select a running window by caption or executable. Arrow keys and Enter work in the search field. The **Calculator** tile launches Windows Calculator and connects the newly verified window. To use an existing Calculator, choose it in the list. Other launch tiles open an app on the PC. Select the desired **New** window after it opens.
4. Choose **VR** in a flat window to wear the headset and see that app on the island. Drag a screen in the world to move it. Scroll while holding the center to move nearer or farther away. Drag an edge or corner to scale. Right-drag left or right to turn through 360°. Hold **Shift** and right-drag up or down to tilt up to 20° either way. Screens stay level. Esc during a drag cancels that edit. Right-click opens the picker. **Shift + E** on a connected screen lets you use the app from the walking camera.
5. Click a screen to open just that app as a centered flat window. The next click goes to the app. Drag the title bar to reposition it or drag just outside an edge or corner to resize. The outline shows the requested resolution. Release to ask Windows for new pixels. Double-click the title or use the diagonal arrows to maximize and restore. A fixed-size, minimized, maximized or always-on-top source can limit resizing. After task switching, click the app to give it keyboard focus again.
6. Press **Esc** or click outside to return to the island. With the headset on, **3D** brings the app in front of you, facing your current view. The **×** disconnects the capture and leaves the app running. The grid button opens the picker, where the outward arrow hands control back to Windows. **F9** toggles measurements.
7. Choose **F8 → Arrange screens**. **Gather here** centers the selected app and keeps each screen’s size. Click **+** to the left, right or above a screen, then click the matching frame to choose an app. You can use up to ten screens. The wheel changes size and Shift + wheel changes depth. Choose **Done** to save.

The launcher opens no source automatically. Assignments and poses last for this game session. Screens, titles, handles and typed text are kept out of the island save. A recording or screenshot of the game can include any connected app. Windows may draw a capture indicator on the original desktop. Use ordinary, restored windows on the same Windows desktop as the game. Protected video, admin windows and separate dialogs can be unavailable.

## How capture works

| Existing component | Integration |
| --- | --- |
| Godot 4.8 Forward+ scene and island input | [island.gd](../game/runtime/island.gd) hosts one [feed service](../game/desktop/feeds.gd) and one [monitor controller](../game/desktop/monitors.gd). The camera, picker, panel mesh and statistics are separate scripts. Normal play creates no capture device. |
| Rust GDExtension | The [desktop module](../platform/bridge/src/desktop/mod.rs) exposes explicit commands, frame polling and targeted input on IslandBridge. The fixed desk and editor have separate controls. This mode uses no WebView or companion window to draw inside a monitor. |
| Windows capture | The existing fixed desk and experimental renderer share [window_capture.rs](../platform/bridge/src/window_capture.rs). One D3D11 device serves active sources. Each binding owns its window identity, capture item, frame pool, session, size, texture state and counters. |
| In-world workstations | The computer offers **PC apps**. [scripts/launch/windows/Desktop.cmd](../scripts/launch/windows/Desktop.cmd) reserves three slots on startup. Unused slots stay hidden until you request a new frame. To return to the regular launch, exit and use Play.cmd. No Explorer replacement, driver, virtual display or DWM modification is involved. |

### Window lifetime and input

[Window discovery](../platform/bridge/src/desktop/windows_app.rs) enumerates eligible top-level HWNDs, skips the shell, game, tools, cloaked windows and helper processes, and reads PID, caption, executable name and client dimensions. Each entry has a random token. A raw HWND supplied by content cannot select a window. A process handle plus owner PID, thread and class checks reject stale selections. The open picker refreshes approximately every 1.8 seconds, or 0.6 seconds after launch. Active metadata refreshes roughly every 235 ms. Very short-lived windows can escape these polls. Launch targets are fixed installed programs. A successful launch never grants capture of an arbitrary returning process.

The [screen mesh](../game/desktop/monitor_surface.gd) fits the actual app aspect ratio. An inverse transform takes the mouse ray into each panel's local space. Intersections are sorted by distance and checked against island prop bounds. [Direct manipulation](../game/desktop/spatial_gesture.gd) distinguishes a tap from a drag, anchors the opposite edge during scaling, and keeps the grabbed point under the cursor when changing depth.

The [flat view](../game/desktop/flat_window.gd) samples the same GPU texture directly on the 2D canvas. The game hides the selected 3D mesh while this view is open. Integer physical pixel placement cancels canvas stretch. The image displays at 1∶1 when it fits and only shrinks for oversized sources. The title bar, grips and resize outline belong to the game. Calculator's client includes its Windows caption, so both views exclude the top 32 logical pixels and a small outer fringe. Other apps keep their full client, including any custom tabs. Both views use the same source rectangle for rendering and pointer input. A held app drag remains bound to its original screen through release.

[Native placement](../platform/bridge/src/desktop/placement.rs) places an ordinary Calculator beneath the active game's client, follows the game window and requests a single native resize when a grip is released. Other apps opt into placement on resize. Windows can enforce its own minimum size. The next captured frame determines the real size. Disconnecting, handing off to Windows or quitting restores the saved source placement when available. A capture still has a native source on the desktop. Alt+Tab and minimizing the game can expose it. Only the newly recognized Calculator is eligible for automatic launch binding. Ambiguous launches or a Windows focus refusal leave manual selection available.

The [input router](../platform/bridge/src/desktop/input.rs) requires an active binding and a foreground game in normal use. It maps through client, screen and child coordinates. It uses bounded hit tests, targeted mouse, wheel, key and UTF-16 character messages, a short-lived modifier helper for chords, and a Rich Edit drag path. Calculator's XAML buttons use narrowly scoped UI Automation invocation at a validated button. Only one screen accepts keyboard input at a time. Blur, source loss and disconnect release held input. The game never forwards the global Windows keys, Alt+Tab or Alt+F4. F8, F9 and Esc belong to the island.

There is no system-wide keyboard hook, process injection or global mouse movement. [Windows message integrity restrictions](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-postmessagew) apply. Some targets use raw input, physical focus or a separate modal HWND. IME composition, cross-application drag-and-drop, elevated applications, browser permission prompts and every menu accelerator are outside the verified scope. Use the desktop handoff for those. Native nonclient hit tests reject title-bar moves. Apps drawing their own chrome can still accept their own controls, including close. Windows retains ownership of the originals.

### GPU path

1. The [window interop API](https://learn.microsoft.com/en-us/windows/win32/api/windows.graphics.capture.interop/nf-windows-graphics-capture-interop-igraphicscaptureiteminterop-createforwindow) creates a GraphicsCaptureItem for the chosen HWND. A [free-threaded two-frame pool](https://learn.microsoft.com/en-us/uwp/api/windows.graphics.capture.direct3d11captureframepool.createfreethreaded) supplies BGRA8 D3D11 textures. The cursor and secondary windows are excluded. On supported Windows versions the session requests a [minimum update interval](https://learn.microsoft.com/en-us/uwp/api/windows.graphics.capture.graphicscapturesession.minupdateinterval) of 1 ms. This allows an active source to update between display refreshes without forcing static applications to redraw.
2. Each game tick drains up to two available frames, preferring the newest. The client crop uses window and DWM bounds. A size change discards the mismatch and recreates the pool and session on the original item. The next valid image rebuilds size-dependent resources. A minimized or hidden source stops accepting input. Restoring requests a fresh frame.
3. [D3D12 interop](../platform/bridge/src/desktop/gpu.rs) matches the D3D11 adapter to Godot's D3D12 LUID. The [compute pass](../platform/bridge/src/desktop/gpu/color.rs) crops, converts BGRA to opaque RGBA and writes one of two shared textures. A capture surface without shader resource binding needs an extra D3D11 GPU copy first.
4. A D3D11 fence signal and flush precede a D3D12 queue wait. Godot copies into its own RenderingDevice texture to retain layout tracking and both linear and sRGB views. Texture2DRD is sampled by the 3D material. The graphics queue signals consumption after a draw submission. Busy slots defer work instead of waiting on the CPU. A newer frame may supersede a pending frame.
5. The normal D3D12 route has GPU work and synchronization costs. It has no periodic screenshots, application-side CPU readback, encode/decode step or stream. The measurement scripts can explicitly save a rendered test image outside timed samples. The browser itself decodes the movie in the video test.

The GPU route requires the default render thread mode and D3D12 enhanced barriers. The integration relies on the [Godot 4.8 D3D12 implementation](https://github.com/godotengine/godot/blob/4.8-stable/drivers/d3d12/rendering_device_driver_d3d12.cpp) for simultaneous access. The stock [Vulkan driver](https://github.com/godotengine/godot/blob/4.8-stable/drivers/vulkan/rendering_device_driver_vulkan.cpp) in this setup did not enable the required Win32 external memory import path. Vulkan, incompatible hardware and failed imports use a visible **CPU** fallback. It stages only the selected client, uses a nonblocking D3D11 map, swizzles BGRA bytes and uploads an ImageTexture. Check F9 for the actual path on each screen.

## Reproduce the checks

Run from the repository root in Windows PowerShell, with the existing Windows build prerequisites listed in the [README](../README.md). The desktop tests also need the .NET Framework compiler and UI Automation assemblies that ship with this Windows environment.

```powershell
.\scripts/launch/windows/Setup.cmd --dev
cargo test --manifest-path platform/bridge/Cargo.toml --locked --lib
node tests/run-windows.mjs desktop_geometry ui app_nav --compact
node scripts/desktop/note-check.mjs
node scripts/desktop/calc-check.mjs
node scripts/desktop/browser-check.mjs --covered
node scripts/desktop/code-check.mjs
node scripts/desktop/explorer-check.mjs
node scripts/desktop/three-check.mjs
node scripts/desktop/bench.mjs --seconds=12
node scripts/desktop/bench.mjs --driver=vulkan --counts=1 --size=960x540 --seconds=5
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File scripts/desktop/gpu-probe/run.ps1
.\scripts/launch/windows/Setup.cmd
node scripts/desktop/release-check.mjs
```

Use a disposable Windows account for the interactive tests. Set English UI and default zoom for the menu coordinates. The Notepad and Calculator tests refuse an existing process. Modern Notepad can restore old tabs at startup. The Notepad check never requests a screen image. The Explorer test expects .txt files to open in Notepad. The browser fixture needs Chrome in its default Program Files location. The editor fixture expects a Microsoft x64 [ZIP build of VS Code](https://code.visualstudio.com/docs/setup/portable) at `%LOCALAPPDATA%\GameOSTools\VSCode\Code.exe`. These optional programs are not redistributed. The scripts use their own files, session-specific allowlists and test profiles under the ignored `target/desktop` directory. Some tests save pictures of the QA scene. The interactive QA runners are external to the game export. The release check briefly activates only its test copy and must be run with the regular game closed.
