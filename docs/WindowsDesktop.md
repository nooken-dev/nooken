# Windows apps on the island

Puffin Bay has an experimental Windows desktop mode in the existing Godot game. The island, player, work corners and desktop monitors share the same 3D scene. The source application is a real running Windows process. The pixels on the quad come from its selected window. Edits, navigation and saves take effect in that process.

The current [Linux experiment](Linux.md) launches applications into a private Wayland display inside the game. The Windows capture path still depends on Windows focus and window placement. Recent changes to native Calculator launch, cropping and foreground handling are experimental. A live Windows retest did not confirm reliable handoff. The results below describe the earlier capture benchmark.

## Try it

1. Start [scripts/launch/windows/Desktop.cmd](../scripts/launch/windows/Desktop.cmd) on Windows x64. With a built checkout this runs `dist\GameOS.exe --rendering-driver d3d12 -- --desktop-lab`. The regular [scripts/launch/windows/Play.cmd](../scripts/launch/windows/Play.cmd) still starts the usual island. F8 also works there, with the slower Vulkan compatibility path.
2. Press **F8** to open the picker. Press **V** while walking to wear or remove the VR headset. Only the headset reveals virtual screens. Your flat windows work either way.
3. Pick a screen number, then select a running window by caption or executable. Arrow keys and Enter work in the search field. The **Calculator** tile launches Windows Calculator and connects the newly verified window. To use an existing Calculator, choose it in the list. Other launch tiles open an app on the PC. Select the desired **New** window after it opens.
4. Choose **VR** in a flat window to wear the headset and see that app on the island. Drag a screen in the world to move it. Scroll while holding the center to move nearer or farther away. Drag an edge or corner to scale. Right-drag left or right to turn through 360°. Hold **Shift** and right-drag up or down to tilt up to 20° either way. Screens stay level. Esc during a drag cancels that edit. Right-click opens the picker. **Shift + E** on a connected screen lets you use the app from the walking camera.
5. Click a screen to open just that app as a centered flat window. The next click goes to the app. Drag the title bar to reposition it or drag just outside an edge or corner to resize. The outline shows the requested resolution. Release to ask Windows for new pixels. Double-click the title or use the diagonal arrows to maximize and restore. A fixed-size, minimized, maximized or always-on-top source can limit resizing. After task switching, click the app to give it keyboard focus again.
6. Press **Esc** or click outside to return to the island. With the headset on, **3D** brings the app in front of you, facing your current view. The **×** disconnects the capture and leaves the app running. The grid button opens the picker, where the outward arrow hands control back to Windows. **F9** toggles measurements.
7. Choose **F8 → Arrange screens**. **Gather here** centers the selected app and keeps each screen’s size. Click **+** to the left, right or above a screen, then click the matching frame to choose an app. You can use up to ten screens. The wheel changes size and Shift + wheel changes depth. Choose **Done** to save.

The launcher opens no source automatically. Assignments and poses last for this game session. Screens, titles, handles and typed text are kept out of the island save. A recording or screenshot of the game can include any connected app. Windows may draw a capture indicator on the original desktop. Use ordinary, restored windows on the same Windows desktop as the game. Protected video, admin windows and separate dialogs can be unavailable.

## What changed

| Existing component | Integration |
| --- | --- |
| Godot 4.8 Forward+ scene and island input | [island.gd](../game/runtime/island.gd) hosts one [feed service](../game/desktop/feeds.gd) and one [monitor controller](../game/desktop/monitors.gd). The camera, picker, panel mesh and statistics are separate scripts. Normal play creates no capture device. |
| Rust GDExtension | The [desktop module](../platform/bridge/src/desktop/mod.rs) exposes explicit commands, frame polling and targeted input on IslandBridge. The earlier fixed desk, browser and editor remain separate. This mode uses no WebView or companion window to draw inside a monitor. |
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

## Validation on 15 December 2026

The host ran Windows 11 Pro build 26300, a Ryzen 9 9950X3D with 32 logical processors, an NVIDIA GeForce RTX 5090 and one active 3840 × 1600 display at 160 Hz. The capture tests used the real island, a native Godot 4.8 debug player, the development Rust library and isolated game saves. The game harness sends pointer and key events through Godot's viewport. It projects known client points onto the actual 3D display and verifies the inverse ray to within 1.1 pixels. The harness uses an explicit list of disposable HWND and PID pairs and permits those pairs to be exercised without taking physical keyboard focus. That exception is absent from release builds. No global keyboard or pointer injection was needed.

![A real Calculator showing 21, a Chrome video, and a VS Code document on three island screens](evidence/desktop/three-apps.png)

| Application | Action through the game | Independent confirmation |
| --- | --- | --- |
| Notepad 11.2609.11.0 | Picked the window, returned to walking, clicked the screen, typed, used Backspace and edited, saved with Ctrl+S, dragged to select, scrolled and exited | File on disk equaled the edited prefix plus the original content. The native editor reported the range [1, 15) and a 19-line scroll. Only the temporary document tab was closed. |
| Calculator 11.2607.0.0 | Clicked the digits and operators for 42 + 8, then disconnected by closing the test window | Native result read 50. Capture transitioned to closed. A second three-app test gave 21 for 7 × 3. |
| Chrome 159.0.8154.59 | Navigated a link between two local pages, clicked Play on a real MP4, used the mouse wheel and resized the window | The page title changed, the browser reported 32 decoded video frames over about 1.06 s and a 400 px scroll. The local server delivered test HTML and a movie only. No capture frames used the network. No signed-in or public sites were exercised. |
| VS Code 1.151.0 | Edited a text file, used the actual custom File → Save menu, then Ctrl+P and Enter on a second path | Disk bytes matched the edit and the active title changed to the second filename. This was Microsoft's signed x64 ZIP distribution in a user-local tools folder with an isolated profile and extensions disabled for the test. |
| File Explorer | Double-clicked a temporary folder and a test file in the real Explorer client | The folder title changed and Windows opened the marked file in Notepad, which was bound to another screen. |
| Three different applications | Switched input among Chrome, Calculator and VS Code, resized only Chrome and stopped only Calculator | Video advanced by 111 frames during the calculator and editor operations. Only Chrome changed from 1008 × 724 to 1200 × 802. Calculator retained 21 after disconnect. The other two remained live and the resized page scrolled. |

For repeatable unattended testing under other desktop windows, the three-app test disables background occlusion throttling **only in its disposable Chrome profile**. The normal player and the separate isolation experiment below do not set those switches. The [mixed six-second sample](evidence/desktop/real-apps.json) averaged 160.02 game FPS and about 30, 0 and 2 display updates per second respectively for playing video, a static calculator and an editor with a blinking caret. A static app can legitimately deliver no new images. No real T3 Code or WeChat account was used for this test.

### Release verification

The exported Windows application passed 48 clean-profile startup checks on each of D3D12 and Vulkan. The checks included creating all three monitors, the isolated picker, arranging panels and releasing focus. An additional [foreground test](../scripts/desktop/release-check.mjs) used copies of the shipped executable, PCK and DLL with a temporary override for the test scene. It used normal window enumeration and the production input gate. Only a fresh, PID-checked animation process with a unique test title was eligible for binding.

An initial background attempt delivered no input even though Godot reported focus. Windows' own foreground state was authoritative. With the test copy explicitly activated by UI Automation, the release renderer delivered 35 GPU frames before the test press. The fixture acknowledged both the click and a letter through two distinct caption changes, and Esc restored walking. A separate isolated non-interactive Win32 desktop trial failed to create the capture with error `0x80070057`. That approach is unsuitable for this configuration. No desktop switch or driver was used.

### Isolation

For this experiment the Chrome source was completely covered by the Godot window on the same physical display. The test checked containment and the immediately preceding HWND in Z order. Counts are separate 2.3 s intervals after a 1.2 s settling period, using Chrome's normal background behavior.

| Native Chrome state | WGC frames received | Monitor updates | Browser video frames |
| --- | ---: | ---: | ---: |
| Restored behind the game | 70 | 70 | 72 |
| Completely outside the display | 0 | 0 | 0 |
| Moved back onto the display | 70 | 70 | 64 |
| Minimized | 0 | 0 | 0 |
| Restored behind the game again | 68 | 68 | 74 |

Chrome paused in some runs when a different opaque application covered it. Moving a source entirely off-screen is unreliable, even though VS Code accepted edits off-screen here. A stationary desktop snapshot cannot distinguish an idle app from a throttled one. The UI reports minimization and warns about stalled off-screen clients. Holding a source behind the game is conditional. [Visibility handling](../platform/bridge/src/desktop/isolation.rs) gives the game a rounded region during Chromium capture and can place the selected Chromium HWND immediately behind it once on bind or focus, provided the source fits entirely inside the game. It never resizes or reparents the source and does not fight Alt+Tab. If necessary, maximize the game and restore the source to a smaller window first. The source remains a real desktop window and can still be moved or closed from Windows.

A second active physical display was unavailable. It would allow restored windows to stay visible but requires testing mixed DPI, refresh rate, cross-adapter transfers and disconnects. A virtual display driver could supply a dedicated desktop area at the cost of driver installation, signing, compatibility and display topology management. Neither a virtual driver nor any system modification was attempted.

### Timed workload

Each run used a 1600 × 960 VSync-enabled game, all panels framed together, F9 on, 2.5 seconds of warmup and 12 seconds of recording. [DesktopMotion.cs](../scripts/desktop/DesktopMotion.cs) drew distinct animated 1280 × 720 WinForms clients at a measured 60 paints/s in one process. Each HWND had separate capture resources. These are controlled real window captures with inexpensive source content. They do not predict the total cost of running ten independent heavy applications. [Full measurements](evidence/desktop/animation.json) include distributions, hardware, sample counts and each monitor's counters.

| Clients | Game FPS | Game frame p95 | Updates/s per screen | Received / shown | Observed drops | Capture work / game frame | Submission / image | Estimated delay mean / p95 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 160.01 | 6.45 ms | 59.97 | 720 / 720 | 0 | 0.093 ms | 0.201 ms | 1.40 / 1.48 ms |
| 3 | 160.00 | 6.55 ms | 59.97 | 2,160 / 2,160 | 0 | 0.192 ms | 0.146 ms | 2.03 / 2.06 ms |
| 5 | 160.00 | 6.79 ms | 59.97 | 3,603 / 3,600 | 3 | 0.368 ms | 0.171 ms | 2.77 / 6.68 ms |
| 10 | 159.85 | 6.78 ms | 59.83 | 7,197 / 7,183 | 14 | 0.716 ms | 0.168 ms | 1.58 / 6.67 ms |

| Clients | Process CPU | Busiest process GPU engine | Local process VRAM | Logical image data |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 0.09% | 11.48% | 743 MiB | 211 MiB/s |
| 3 | 1.70% | 14.38% | 796 MiB | 633 MiB/s |
| 5 | 1.72% | 14.50% | 902 MiB | 1,054 MiB/s |
| 10 | 1.74% | 20.91% | 1,039 MiB | 2,103 MiB/s |

- The capture interval change matters on this display. With Windows' default cadence, the one-screen trial received 53.3 frames/s from a source drawing at 60. The final explicit interval request yielded 59.97. Actual rates depend on source changes, Windows scheduling, display and GPU load.
- F9 captures frame intervals, time spent processing all feeds per game frame and CPU time to obtain, convert or queue a presented image. A GPU queue wait can still cost time after that submission. Logical bytes are width × height × 4 per shown image, excluding extra GPU traffic. Observed drops count discarded, invalid or superseded delivered frames. Unseen upstream losses cannot be counted.
- The delay is an estimate from [WGC SystemRelativeTime](https://learn.microsoft.com/en-us/windows/uwp/audio-video-camera/screen-capture) on the QPC clock to Godot's frame_post_draw callback. Timestamps can target an upcoming refresh. Signed offsets are retained until that callback and still-negative samples are excluded. This explains values below one refresh interval. The ten-window run had 7,173 usable stamps for 7,183 shown images. The metric excludes source input delay, hardware scanout and panel response. Physical end-to-end latency requires separate instrumentation.
- [Process counters](../platform/bridge/src/desktop/telemetry.rs) use CPU time divided by available logical processors, the busiest per-process GPU engine via PDH and [local DXGI usage](https://learn.microsoft.com/en-us/windows/win32/api/dxgi1_4/nf-dxgi1_4-idxgiadapter3-queryvideomemoryinfo). Values are sampled approximately every 850 ms. Short samples, especially the one-window CPU figure, are sensitive to scheduling and accounting granularity. Source processes and DWM are excluded. Unavailable counters show a dash.
- The [Vulkan fallback check](evidence/desktop/compatibility.json) used a smaller 960 × 540 client for 5 seconds. It drew 156.47 game FPS and 59.15 updates/s, with four observed drops and 11.40 ms average per-image CPU processing. The resolutions and durations differ, so this is a compatibility result only.
- The standalone D3D test checked 4,104 render samples per GPU on the RTX 5090 and the AMD integrated adapter. It exercised direct sampling and copy-only inputs up to 3840 × 2160 plus a 600/600 ten-texture sequence on each. The probe reads validation pixels only in its own test project.


## Reproduce the checks

Run from the repository root in Windows PowerShell, with the existing Windows build prerequisites listed in the [README](../README.md). The desktop tests also need the .NET Framework compiler and UI Automation assemblies that ship with this Windows environment.

```powershell
.\scripts/launch/windows/Setup.cmd --dev
cargo test --manifest-path platform/bridge/Cargo.toml --locked --lib
node tests/run-windows.mjs desktop_geometry ui app_nav keypad --compact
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

### Next validation decisions

1. Test the apps used for day-to-day work, especially T3 Code, WeChat, IME, menus and keyboard shortcuts. Set the expected behavior for native popups and modal dialogs before extending the capture model.
2. Test multiple physical displays, mixed scaling, sleep, GPU resets, HDR and longer sessions with real workloads. Compare end-to-end latency using a high-speed camera or presentation tracing.
3. If the model works well, persist monitor shapes and transforms per room. Require a fresh choice of live source on each session. Add render budgets for distant or hidden panels without pausing important work.
4. Consider a dedicated display only if restored covered windows prove insufficient. Keep it optional and separately evaluated. A complete Windows shell also needs secure-desktop handoff, reliable recovery, accessibility and an escape route to the ordinary desktop.
