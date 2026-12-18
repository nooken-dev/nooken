# Meridian

Meridian is a separate, playable direction for Puffin Bay. A surveyor moves between a studio in a meadow, a field archive and a lookout across the lake. Each place doubles as a workspace. Switch instantly from the top bar or walk there and use the desk.

![The surveyor above the pass, looking towards the solar observatory](evidence/pass.png)

The **Linux game** hosts live Linux applications on a nested Wayland compositor. The **[Unreal 5.9 study](unreal/README.md)** opens a free camera in a static export of the landscape on Windows. The two programs run independently.

## Try it

With the original checkout on Linux, follow the [Linux build prerequisites](../../docs/Linux.md#build-on-linux). This experiment uses Godot 4.8, the repository's Rust GDExtension and wlroots 0.20.3, plus rsync, flock and a Vulkan-capable desktop. Keep the checkout on the Linux filesystem. On WSLg, use the [Puffin graphics setup](../../docs/Linux.md#wslg-graphics) for hardware acceleration.

```sh
cd experiments/meridian
./run.sh
```

The launcher prepares an isolated runtime. The first run compiles the bridge and imports the art. Set `GODOT` to an absolute engine path to override the default. To build and import without opening a window, use `./run.sh --prepare`.

On the development PC double-click **Play Meridian.cmd** in `D:\Code\Meridian`. Its WSL location is specific to the PuffinBay distribution. From PowerShell, the equivalent command is

```powershell
wsl.exe -d PuffinBay -u puffin --cd /home/puffin/code/GameOS/experiments/meridian --exec /bin/bash run.sh
```

For diagnostics, `Play Meridian.cmd --fps` also records Godot frame counts in `%TEMP%\Meridian-*.out`. The Linux equivalent is `./run.sh --print-fps`. The FPS counter in Settings works independently.

### A first minute

1. Walk toward the teal flag with **WASD**. Hold **Shift** to run, **Space** to jump, right-drag to look, and use the wheel to zoom. **Home** resets your position.
2. Click the desk display or press **E** nearby. Search for Chrome or another installed app. **F8** opens the same launcher anywhere. Type and scroll in the actual client.
3. Open an editor. Both windows tile. Drag the divider or switch to floating with the layout button. When floating, drag the title bar, adjust the edges and snap to a side or corner.
4. Drag the browser's top tab onto **Archive**. Open **Overview** and search by title, application or desk. Minimized windows keep their tabs. New apps use the selected workspace's launch profile. Moving an existing window keeps its original process, profile and data.
5. Click the cube in a title bar. Drag the brass strip of the 3D display to move it. Scroll there to change depth, hold **Shift** to resize or **Ctrl** to rotate. Click inside to work. Double-click the strip or click the tab to return to the flat, pixel-aligned view.
6. Choose **Focus** to suspend the scenery and mute game sounds. The windows keep running. Filling the screen with tiled apps also suspends 3D automatically. Use the mountain button to see the landscape again.

![A working Linux Chrome window rotated over the trail](evidence/window.png)

### Keyboard reference

| Action | Shortcut |
| --- | --- |
| Find apps | F8 or Ctrl + Alt + Space. Ctrl + Space also works outside apps |
| Find windows across all desks | Ctrl + Alt + O or Tab in the landscape |
| Select Studio, Archive or Lookout | Ctrl + Alt + 1, 2 or 3 |
| Move a window to a desk | Add Shift to the desk shortcut |
| Travel to the selected desk | Ctrl + Alt + J or double-click a desk name |
| Focus a neighbor | Ctrl + Alt + arrow |
| Swap tiles or move a floating window | Ctrl + Alt + Shift + arrow |
| Change layout or rotate the split | Ctrl + Alt + T or R |
| Maximize or minimize | Ctrl + Alt + F or M |
| Place in 3D or recall | Ctrl + Alt + D |
| Toggle scenery or Focus | Ctrl + Alt + G or P |
| Fullscreen | Ctrl + Alt + Enter or F11 in the landscape |
| Show controls | Ctrl + Alt + / or F1 in the landscape |

Use the sliders at the right end of the bar to choose **Landscape light → Blue hour**. It changes the sky, water, lamps and sun direction. **App theme** separately switches between Dark, Light and System. Live Chrome follows the change immediately. Some toolkits only read the theme when a window opens, and an app's own settings can take precedence. The Meridian bar stays dark.

![Blue hour, seen from the same place](evidence/blue-hour.png)

The same menu controls graphics, UI size, sound, frame limit, FPS counter, hints and fullscreen. The default follows the display rate. Unfocused play is capped at 24 FPS. Flat application textures stay at their requested client size when you change the landscape quality.

## Boundaries

This is an art and window-management experiment. The builder, spatial file store, agent characters, wearable, hardware integrations and MCP from the main game remain in Puffin Bay. Meridian supports nine simultaneous regular windows, reserves a compositor slot for dialogs and has a separate file chooser surface. The native close path lets an editor ask to save before the session ends. Save your work before exiting. Open processes and 3D window placements are session-only.

The launcher separates Meridian's preferences and app profiles. It does not sandbox installed programs. Apps can access files and services as the signed-in Linux user. Different applications can also impose their own single-instance behavior. Existing host windows are never captured. The compositor can transfer changed client regions but still uses shared memory and texture uploads. When reading dense text, recall the flat window to avoid perspective filtering.

## Isolated storage

| Location | Contents |
| --- | --- |
| `experiments/meridian/` | All tracked sources, art, tests and the Unreal project |
| `~/.cache/meridian-preview/` | Rebuildable Godot runtime, shader cache and native builds |
| `~/.local/share/meridian-preview/` | Persistent settings, application profiles and working directory |
| `~/.cache/meridian-lab/` | Default disposable QA runtime and test profiles |
| `D:\Code\Meridian\` | Local Windows launchers, screenshots and built UE study |

The original game loads its own project and settings independently of Meridian. To set the experiment aside, close it and remove its local Windows folder. The tracked experiment stays in Git. The Linux source folder can also be removed independently of Puffin Bay. Keep the data directory if it contains work you want to retain.

## Implementation and checks

The [measurement report](evidence/README.md) covers the original build, this version, the Unreal renderer, caveats and repeatable commands. `./tools/check.sh` runs art, collision, navigation and client tests. It needs the development tools above, Weston with a headless backend, Google Chrome and Mousepad. Test input goes to a private display. The browser fixture is a local field journal.

The surveyor, workbenches, observatory, foliage and sounds have generators under `tools/`. Terrain, water, bridges, wildflowers and flocks are built by the game. The two alpine panoramas are original GPT Image paintings of the same skyline. Foreground geometry and live applications are rendered in real time.
