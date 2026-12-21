# Can a work corner replace a workspace?

Linux and the high-refresh development build, evaluated 16 December 2026

**Yes for switching projects, finding work and keeping multiple apps open.** A corner is a workspace around a project folder. Each computer inside it is a separate desktop for that project. Several desks can share files and Pip conversations while keeping different Firefox sessions and window layouts. A new corner can use its own Portable desktop immediately.

**Use separate folders for separate projects.** The Linux login still determines access to files and accounts. Corners help prevent accidental mix-ups. They do not sandbox an independent agent or give a project its own Linux user.

[Try the two-project walkthrough](Corners.md#try-two-projects-on-linux) or [see the Linux controls](Linux.md#working-with-windows).

![Work corners with two projects, a selected desk, recent work, and a saved Research app set](evidence/desktop/work-corners.png)

## Where settings live

| Level | Follows you | How to change it |
| --- | --- | --- |
| Corner | Folder, name, color, board, notes, Pip chats and agent settings, drafts, desk keys, app set, preferred computer and last work surface | **M → Settings**. The folder is chosen at creation. Create another corner for a different folder. |
| Computer within a corner | Its own app profiles and live windows, Dwindle, Tiled or Floating mode, split ratio, recent apps and window placements | Choose a computer on the card. Use the dock or drag a window. |
| Numbered app on that computer | A name you choose, its own saved position and whatever that application persists in its profile | **Ctrl + Alt + K → Windows → pencil**. Use **New** to open another instance. |
| Personal desktop | Existing Personal profiles, separate from the desks | **F8 → Personal apps**. **Back to corner** restores the project desktop. |
| Linux account | Credentials for CLI tools, filesystem access, installed tools and machine resources | Outside the corner. Overlapping folder locations refer to the same underlying files. |

**Settings** lets you check a different corner's configuration, change its app set, edit nine desk keys or choose its next Pip model and effort without switching the active project. Choosing a computer, opening a project app or visiting the desk changes the active context. The phone and island launch keys follow that selection. Using a physical keypad targets the computer it belongs to.

![Settings showing what is shared between desks, which profiles are local and what uses the Linux account](evidence/desktop/corner-settings.png)

**One saved set per corner.** Browse opens Firefox. Research pairs it with Mousepad, Develop pairs T3 Code with Terminal, and Review pairs Firefox with T3 Code. A custom set holds up to ten app types. Choose Dwindle, Tiled or Floating. Saving a set starts nothing. **Open set** reuses running clients on that computer, starts missing ones and applies the saved layout. Extra windows stay open. A capacity check runs before changing the desktop. Individual application startup can still fail independently.

## Can I find what I left open?

Use **Ctrl + Alt + K** from the island, an app or Pip. There are also Find controls in the phone, work corners and dock.

| I need to find… | Shortest tested route |
| --- | --- |
| My browser on another desk | Search Windows for the corner name and `firefox`. Type `desk 2 firefox 1` to distinguish a computer number from an app number. Give important profiles names such as *Harbor dashboard*. |
| A minimized or covered app | Click its dock icon on that computer or search for `minimized`. |
| An app I detached | Search `detached` and choose **Reattach**. The client keeps running without a physical display slot. |
| Something I closed | Choose a **Recent** result under **Windows** and press **Reopen**. Saving the document or browser session remains the app’s responsibility. |
| A running agent or unread answer | **Chats** shows Pip conversations, including Working, New reply and Draft, plus T3 Code, Codex CLI and OpenCode windows. The Pip activity button opens the task list. |
| A particular conversation in T3 or an inactive browser tab | Find the app, then use its own history or tab search. The game indexes live window captions, saved names and Pip chat titles. It does not index third-party message bodies, private tab lists or shell output. |
| The computer itself | Choose a location pin or press **Ctrl + Enter** on a linked result. **Enter** alone goes to the work. **Esc** cancels and returns focus. |
| Project files | Choose **M → Files** or find the project folder under Files. The drawer lists items when opened. Searching the island does not crawl the disk. **Open in Mousepad** edits a supported text original. Copying to Pockets or USB makes a separate item. |

![Quick find separating ten running windows and three recently used profiles, with a named second browser](evidence/desktop/find-windows.png)

## What the isolation tests established

- **Pip jobs** run in separate app-server processes. The selected project supplies the working directory, conversation, model and effort. One Pip turn can run per corner. The queue rejects the same live conversation twice. It resolves folder paths and blocks a conflicting turn if either turn requests edits and the paths are equal or one contains the other. Read-only work can overlap. Opening a different chat keeps the original task running.
- **Pip replies** return to the originating chat even after you switch projects. Reading a different reply leaves other badges intact. Normal drafts and unread state survive a restart. Drafts over 128 KiB stay in memory until shortened. Attachments need to be selected again after quitting. Edit permission resets between messages.
- **Native tools** start with the expected directory for Terminal, Codex CLI and OpenCode. If that project folder is missing, the launch fails. T3 Code has separate configuration and state directories for each profile and manages its own selected repository, conversations and agents. Check the project inside T3 before sending a prompt. Independent apps do not participate in Pip’s edit checks.
- **App profiles** are keyed by computer, corner and numbered instance. Tests used distinct Firefox storage values, independently typed text and separate T3 processes. The T3 check compared process IDs, opened settings and observed repaints. We did not log into private accounts to inspect conversations or cookies. A browser’s tabs share that profile. Mousepad and Calculator use separate application settings.
- **Moving or reassigning a computer** preserves its old profiles. Reassigning leaves them in the original corner under Saved desk. The same computer receives separate profiles for the new project. Putting away a corner leaves its tasks and apps running. Opening one of its results brings it back.

## Problems reproduced and fixed

The first run against the old behaviour failed **7 of 15** checks. The corner shortcut opened Personal, two projects reused a profile, search could not be opened inside a client, numbered shortcuts resumed the wrong app, visiting a computer left the previous owner selected, Ctrl + Space launched the wrong browser, and search missed live Firefox windows.

The expanded review found other problems. Some terminals inherited the game checkout, Linux lacked the project drawer, background chat navigation was blocked and the last answer could hide another reply. Detaching a display lost both the flat snap and VR location. Small tiles clipped the number that distinguished two identical app names. All have regression checks.

## How we evaluated usability

These were task-based game tests and a visual inspection of rendered screens. No outside participants were recruited. They establish whether the workflows can be completed, how many actions common routes require and whether state goes to the intended place. They cannot establish that a new player will discover every control unaided.

- **Switching** takes one chord with assigned corners. **Ctrl + 1–6** switches from the island. **Ctrl + Shift + 1–6** opens the last work surface even from an app. **Ctrl + Space** resumes the current corner on the island. A dock click can focus a covered window or restore a minimized one. F8 is local to one computer and Ctrl + F8 cycles its apps.
- **Readability** was checked on small, normal and wide layouts. Ten live clients fit at 1000 × 654 and 1600 × 960 without intersecting frames or unreachable dock targets. At that density, use the grid as an overview and maximize the app you are reading. Two or three tiles are more practical for sustained reading. Three clients were also exercised at 2464 × 1000.
- **Finding a project** was stress-tested with 252 corners, including 240 similarly named projects with long notes. Opening Quick find with the query `design 239` found only the intended corner. Synchronous preparation took 19.45 ms at 1000 × 654 and 19.55 ms at 1600 × 960. These two observations exclude rendering, display latency and any time a person spends typing. Filtering the main list also kept the previously selected project in view.
- **Recovery** was checked with an actual process restart. Profiles, names, chosen desk, set, layout mode, split, intentional placements and snaps can be reused. A fresh game never silently relaunches the test clients. Live processes, tile ordering, minimized state, unsaved documents and running turns are not restored by the game. Save work before quitting.
- **Headset** screens appear only on the selected computer, in their own area, while equipped. Removing the headset clears input targets. The flat workspace remains available. Use **F8 → Arrange screens → Gather here** to bring placed screens to the current room.

## Remaining limits

These runs used up to ten clients. There is one focused keyboard seat. New instances use numbered profiles, so a returning number can carry its old sign-ins and label. A fresh instance number is useful for another account. Use a tab inside Firefox when you want to keep the same account. Launching a link from the world while Firefox is already running can use another profile.

This is a nested Linux compositor. It manages clients launched by Puffin Bay. Applications with several independent top-level windows or special popups still need broader compositor support. The project drawer checks relative paths and rejects link traversal. Once a file path is handed to a separate native editor, another process could change it before the editor opens it. Keep project folders trusted.

For daily use the highest-value next checks would be a new user's unassisted return to a named browser, support for more independent top-level windows from the same process, graceful restart with opt-in session recovery and a clear per-project policy for independent agent credentials. A security boundary would require OS-level separation.

## Verification and reproduction

The [corner integration test](../tests/game/linux_corners.gd) drives Godot’s own viewport, the Rust bridge and private Wayland displays. It uses disposable game saves, browser and T3 profiles, a loopback web page, and files it creates itself. The test quits Godot and starts a new process on that save for the recovery pass. It does not type into the player's desktop apps.

Firefox, Mousepad, Xfce Terminal, Calculator and T3 Code are real clients. For Pip the [offline fixture](../platform/linux/corner_probe.py) substitutes a deterministic stdio peer for the Codex app-server. It receives real model-list, thread and turn requests from the bridge. Short-lived CLI probes record the working directory, environment and argument count without submitting paid jobs. This tests routing, concurrency, permissions requested and reply handling. It does not verify provider availability, current authentication or enforcement by a live AI backend.

| Check | Observed result |
| --- | --- |
| Work corners, high-refresh presenter | 176 checks and 16 after restart, zero failures |
| Work corners, Linux Godot on WSLg | 176 checks and 16 after restart, zero failures |
| [Profile isolation](../tests/game/computer_profiles.gd) | 20 checks with separate browser data and two live T3 processes |
| [Window management](../tests/game/managed_windows.gd) | 96 checks per display path, including keyboard input with five and ten clients, minimizing and restoring apps |
| [Real workspace](../tests/game/linux_workspace.gd) | 16 checks per display path, including Firefox interaction and finding and resuming the same T3 process |
| [Wayland clients](../tests/game/linux_desktop.gd) | 31 checks with the high-refresh presenter and 34 in Linux Godot, covering typing, world placement, resize and animation |
| [Corner and settings UI](../tests/game/corners_test.gd) | 62 checks at each of 1000 × 654 and 1600 × 960, including 252 corners, the full custom app set and preserved key names |
| [Window geometry](../tests/game/desktop_geometry_test.gd) | 83 headless checks |
| [Pip navigation](../tests/game/chat_switch_test.gd) | 31 headless checks including stale buttons, draft handling and late model responses |
| [Project drawer](../tests/game/drawer_test.gd) | 126 checks including files, protected paths, collisions and receipts |
| Chat and island regression checks | 17 chat checks, 45 task checks at each of two sizes, 178 reply checks and 44 island checks passed |
| Rust Linux bridge | 95 passed, 4 opt-in tests skipped. Formatting and Clippy passed with warnings denied. |
| Legacy compatibility | Locked Windows GNU target check including tests passed. Workbench type checking, 113 tests, build and 12 bundle checks passed. The legacy Windows client was not exercised live. |

Run from a configured Linux checkout following [Linux setup](Linux.md#build-on-linux). These checks use temporary profiles and do not require an AI prompt.

```sh
cargo test --locked --manifest-path platform/linux/bridge/Cargo.toml --lib
bash scripts/launch/linux.sh --test-corners
bash scripts/launch/linux.sh --test-profiles
bash scripts/launch/linux.sh --test-windows
bash scripts/launch/linux.sh --test-workspace
bash scripts/launch/linux.sh --test-wayland
```

For the Windows development presenter with a WSL2 Linux backend, put `--high-refresh` before the test switch. Run the visual suites one at a time so two game windows cannot compete for keyboard focus. The [window tests](../tests/game/managed_windows.gd) and [workspace tests](../tests/game/linux_workspace.gd) write per-run metrics and screenshots under the printed test directory. The game does not need to open a player's profile for these tests.

## Multitasking performance

The [recorded samples](evidence/desktop/corner-measurements.json) are from this development PC with an RTX 5090, Godot 4.8 Forward+, High, 1600 × 960 and VSync. Both paths ran the real Linux apps in Ubuntu 24.04 under WSL2. **Host** used Windows Godot with D3D12 at 160 Hz. **WSLg** used Linux Godot with Vulkan over D3D12 on a 60 Hz output. Each row covers a single five-second sample after startup.

| Workload | Host game FPS | Host frame p95 | Host app updates/s | WSLg game FPS | WSLg frame p95 | WSLg app updates/s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 · Static Calculator | 160.05 | 6.57 ms | 0 | 62.00 | 16.37 ms | 0 |
| 3 · Animated Fishbowl, Calculator and Mousepad in the world | 160.06 | 6.70 ms | 148.5 | 62.27 | 16.49 ms | 42.3 |
| 3 · Scrolling Firefox with T3 Code and Terminal | 160.08 | 6.59 ms | 105.9 | 61.70 | 16.64 ms | 31.8 |
| 5 · Tiled, one scrolling Firefox | 160.06 | 6.65 ms | 151.3 | 61.98 | 16.51 ms | 52.2 |
| 10 · Tiled, one scrolling Firefox | 160.05 | 6.63 ms | 157.1 | 62.15 | 16.35 ms | 57.8 |

**What you might feel.** A large scrolling browser updated about 106 times per second on the host and 32 times per second under WSLg, even though the game itself ran faster. The five and ten-client grids had two Firefox windows and three or eight calculators. Only one browser scrolled. Its surface shrank from 1220 × 790 to 519 × 389 and then 500 × 242. Smaller buffers help explain the higher app update rates. These runs give no evidence about ten simultaneous videos, heavy builds or multiple live inference jobs.

Game FPS counts engine frames. Frame p95 is the time at or below which 95% of frame intervals fell. App updates count changed buffers applied by the game, so a static app can correctly deliver zero. The bridge drop counter stayed at zero. An update can still be in flight at a sample boundary. The measurements do not establish physical display cadence or input latency. GPU and VRAM counters cover the whole adapter. CPU covers the Linux game process or backend only, excluding separate apps and the Windows presenter. The two paths also request different client refresh rates. A native Linux driver on a physical high-refresh display still needs its own test.
