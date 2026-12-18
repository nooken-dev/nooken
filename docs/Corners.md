# Work corners

Press **M** on the island or choose **Corners** on the phone. Think of a corner as a project workspace. It points to one folder and remembers which computer to use, your Pip chats, board, note and shortcuts. Looking at a card is safe. Use **Switch to this corner**, open an app or visit a desk to change where you work.

## Try two projects on Linux

1. Press **M** and choose **New corner**. Use **Browse** to link your project folder, or leave it blank to start with a fresh one. You can work immediately with the **Portable** profile.
2. Choose **Set up apps → Research → Save set**. Click **Open set**. Firefox and Mousepad start together. Saving a set alone never runs an app or submits a prompt.
3. Press **Esc**, choose a different corner and save **Develop** there. **Open set** brings up T3 Code and Terminal on that corner’s selected computer. Check the project selected inside T3 before sending a prompt.
4. With an app focused, use **Ctrl + Alt + K**, search for the first corner’s name and `browser`, and click the pencil beside the browser. Name it *Release checklist*, search for that name and press **Enter** to return.
5. On the island, press **Ctrl + Space** to resume the current project. Use **Ctrl + Shift + 1–6** to jump to another assigned corner, including from inside an app.

### Check a corner’s settings

Choose **M → Settings** on any card. You can check the folder, change the app set, edit nine desk keys and choose Pip’s model and reasoning effort while another corner stays active. Model changes apply to the next message. Inspecting the settings does not start any apps or agent work. Choosing another computer from that page switches to it.

In **Edit work corner**, use **Browse** next to **Project folder** to choose a directory. **Save changes** links that directory to the same corner and keeps its notes and history. Files stay where they are. Sessions already open keep using their current folder.

### What belongs where

| Scope | What it remembers |
| --- | --- |
| Corner | Folder, note, color, research board, Pip conversations, drafts, model and effort, desk keys, selected computer, app set, last work surface and optional radio preferences |
| Computer in a corner | App profiles and running windows, recent app slots, custom window names, manual placements, layout and main split ratio |
| Numbered workspace | Current group of windows and split tree on this computer. These last for the session. |
| Numbered app | Chrome or Firefox site data and bookmarks, T3 Code’s own app state, or the corresponding app’s local settings. Browser tabs inside the same window share that profile. |
| Personal apps | Your original separate app profiles. Use **F8 → Personal apps** or choose **Personal** in the dock. Pip, project files and the board still belong to the active corner. |
| Linux account | File permissions, CLI logins, installed tools and the machine’s resources. Two corners linked to overlapping folders can change the same files. |

A computer can move or change its name without losing its profiles. Assigning it to another corner leaves the original profiles under **Saved desk**. Reassign it back or select the saved profile on the original card to get back to that work. The computer selector shows location and a number when names collide.

### Choose what opens together

| Preset | Apps | Initial layout |
| --- | --- | --- |
| Browse | Firefox | Floating |
| Research | Firefox and Mousepad | Dwindle |
| Develop | T3 Code and Terminal | Dwindle |
| Review | Firefox and T3 Code | Dwindle |

Each corner has one editable set. Mix up to ten app types from **All apps** and choose **Dwindle**, **Tiled** or **Floating**. **Open set** applies the chosen mode to that desk, brings existing members of the set to the selected workspace and starts missing ones. It keeps unrelated windows running. You can also assign **App set** to one of the corner’s nine desk keys. Changes to the set apply next time you open it.

Choose **Ctrl + Alt + A → All apps** to change the default browser on one computer. Explicit presets above continue to use the named apps. Add Chrome or another installed application to a custom set. If a launcher disappears, **Open set** skips it and keeps the saved slot until you remove it from the set.

**Ctrl + L** (this computer’s browser), **Ctrl + T** (T3 Code) and **Ctrl + K** (Mousepad) use your selected computer on the island. A physical keypad opens its own computer. **F8** lists that computer’s live windows and offers new ones. Choose **+** in the dock to start another independently managed app. Use **Ctrl + T** inside Chrome or Firefox to add a tab in the current profile.

## Numbered workspaces

Use **Super + 1–0** on a computer for up to ten views of the same project. Add **Shift** to move an app and follow it. Profiles, directories and permissions stay with that computer. Use **Ctrl + Shift + 1–6** when you want to change projects. [Desktop shortcuts](DesktopKeys.md) explains the WSLg alternatives and how to find an app on another workspace.

## Quick find

Use **Ctrl + Alt + K** from the island, a native app or Pip. The dock also has a search button. Choose **Windows** for running, minimized, detached and recently closed apps. Choose **Chats** for Pip threads and agent windows. **Web** filters to browsers and links pinned to the research board. The app results include installed Linux launchers. Search terms work together. Try `seaside firefox 2`, `desk 2 firefox 1`, `terminal minimized`, or `unread` in Chats.

- **↑ ↓** move the highlight. **Tab** and **Shift + Tab** cycle filters. Click a row or press **Enter** to switch to the match.
- The **pencil** labels a numbered app slot. The name stays with that slot after a restart. Clear it to use the app title alone.
- **Ctrl + Enter** visits the physical location when you see a pin. **Esc** cancels and restores the previous app. **Shift + Esc** sends Escape to the app.
- The window count in **M** opens results for one corner. **All corners** widens the search.
- **Restore** brings back a minimized window. **Reattach** gives a detached app a screen. **Reopen** launches a previously used profile. The app decides which documents or tabs to recover.

Quick find indexes live window titles, saved app names, Pip conversation titles and other names already known to Puffin Bay. It does not scan drives or search message bodies. Use Firefox’s own tab search or T3 Code’s conversation list for items inside those apps.

## Follow agent work

Press **Ctrl + J** on the island for Pip. You can have one Pip task running in each corner while browsing or drafting other conversations. The dock and **Pip tasks** show work and replies across projects. Opening one conversation clears only its badge. Unread replies survive restarting. Attachments need to be selected again after a restart. Pip starts read-only and asks for a new choice before a later turn can edit.

While a task runs, click its otter or press **E** beside it to return to that exact conversation. Choose **Activity** to see recent steps. A worker who needs your input will come to you. Choose **Later** to pause the reminder for a minute or press **Ctrl + Alt + K** and search for **waiting**. A worker from another corner keeps that corner’s name on its badge. See [Working agents](WorkingAgents.md) for the difference between Pip and the agents in native windows.

Terminal, Codex CLI and OpenCode start in the project folder. Pip uses that same folder and checks for overlapping edits with other Pip jobs. Independent CLI processes and T3 Code manage their own work. Switching corners does not stop them. This is an organizational boundary with shared Linux permissions.

Save documents before quitting. Puffin Bay remembers your chosen app profiles, manual window sizes and positions, snaps and headset placements. Use **F8 → Arrange screens → Gather here** to bring this computer’s screens to your current room while wearing the headset. Press **Esc** to undo layout edits, or **Done** to keep them. A restart ends live processes. The game only starts a client again when you ask. You can have ten simultaneous clients, including minimized or detached ones. See [Linux window controls](Linux.md#working-with-windows) and the [evaluation](CornerEvaluation.md).

## Original Windows browser and Workbench

The original Windows integration has a separate browser and editor. Each corner can use shared [website sign-ins](Browser.md#website-sign-ins) or a separate profile. Its Quick find includes browser tabs, favorites, remembered Workbench files, research cards and island objects. In Workbench use **Ctrl + P** for the full project picker.

## Find a corner

Type part of a name, folder or note. Combine words to narrow the list. For example, `lighthouse amber` can match a corner named Lighthouse Keeper with “amber” in its note. The two counts show matches in **Working** and **Put away**. Switch lists without losing your search.

Select a result to see its note, files and desks. Use **↑** and **↓** in the search field to choose a match, then press **Enter** to switch. When assigning a computer, confirm with **Assign to this computer**.

## Build a place to work

Select the corner and choose **Build workstation** for a desk or **Build home** for a furnished building. From inside another house, Build home takes you outside on the same island. The desk and board in the new home belong to the selected project. You can have several desks for one project.

Use the arrows on the plan to choose a room and the swatches to preview six finishes. The floor plan shows the furniture you’ll get.

- **Study** includes an archive cabinet, reading area and a tabletop frame.
- **Workshop** includes a 3D printer and a sorter that sends photographs to a press and code, models and papers to storage. Configure a physical printer in [Devices](Connections.md).
- **Media room** includes a TV, stereo, [open display rack](IslandGuide.md#make-an-open-display), [wall cinema](Playback.md#frame-a-moving-picture) and space for tapes and records.

**Next plot** looks for another clearing without disturbing anything. **Build here** uses the center of the view. You can also move the pointer over the island to place the house by hand. **R** turns it and **Shift + R** makes a smaller turn. If space is tight, **T** on the island opens the island picker, where you can create a new landscape.

Use **Ctrl + Z** and **Ctrl + Y** in Builder to undo or redo a new home as one step. Every piece can be moved, customized or replaced afterward. File storage and occupied containers keep their usual protections.

## Set your shortcuts

Choose a working corner and click one of the six number keys beside **Ctrl +**. The dark green number is its current assignment. Hover over a number to see which corner uses it.

- **Ctrl + 1–6** switches corners from the island.
- **Ctrl + Shift + 1–6** opens that corner’s last work surface.
- **Ctrl + Space** resumes the current corner from the island.

Choosing another assigned number swaps the two shortcuts. If the selected corner has no shortcut, it takes that number and the previous owner stays on the list. Click your highlighted number again to free it. Other keys stay in place. A new corner can take the first available number.

## Make a physical shortcut in Windows Workbench

From a saved source file in Workbench, press **Ctrl + Alt + P** to put a [source pin](IslandGuide.md#leave-a-source-pin) in Pockets. Carry it into another room or set it next to the keyboard. Using it opens the linked corner and takes you to the saved line and column. A pin opens the live project file.

## Keep unfinished work in Windows Workbench

Switching corners or walking away leaves the editor running. To close the game with unfinished code, choose **Keep drafts and quit**. This covers open Workbench tabs in every corner, including untitled notes and files you have named but haven’t saved yet. Other quit warnings still apply. **Stay here** takes you back to work.

After relaunch, look for **Kept drafts** in Work corners. Open Workbench to resume editing. If the file changed on disk while you were away, use **Compare** to review it. With a missing original, choose **Save copy** to keep your text elsewhere. **Discard and quit** abandons unsaved code from open editors. Corners you haven’t reopened keep their saved drafts.

Windows protects these local copies under the current account. Save your files to keep a permanent copy before backing up, moving computers or relocating a linked folder. For recovery between saves, press **Ctrl + ,** in Workbench and enable **Recover unsaved edits**. This is optional per corner. It also works while you visit other projects. A crash can lose edits made since the last completed copy. See the [recovery limits](../workbench/README.md#recover-unsaved-edits).

## Make a project postcard

After finishing a design or publishing a page, capture the part you want to remember. The island camera, a [web page photo](Browser.md#take-a-page-photo), a [film still](Playback.md#take-a-still-from-a-movie) or a personal photograph can all become prints.

1. Press **M**, select the corner and click **Postcards**. Select **Choose a picture** or **New postcard**, then choose an image from the island. You can also open a photo and use **Make postcard** for the active corner.
2. Drag the image to frame it. Add a short caption, pick a stamp and choose whether to print the corner name. **Center** resets the crop. Check the picture for private information.
3. Choose **Print to Pockets** or press **Ctrl + S**. The new 1500 × 1000 PNG is a separate photograph. **Esc** leaves the design without printing.
4. Put it on a display rack, store it in a USB drive or mount it in a picture frame. Open the print and select **Resume corner** to pick up that project’s latest work. Looking at the print alone never switches projects or sends a request.

![A project postcard on the print bench with an illustrated lighthouse stamp](../evidence/native/postcard_press.png)

Use **←** and **→** in the collection to browse by date. **Find on island** takes you to the physical print. Putting one away in the [archive](IslandGuide.md#put-away-older-files) hides it from the collection until you bring it back.

The link lives on the island item. An exported PNG shares the visible artwork, caption and date. It includes the corner name only if you chose to print it. Copying or reimporting the image leaves it as a regular photograph. **Resume corner** follows the latest workspace, so a postcard cannot restore a previous version of your files.

## Finish a project

Choose **Put away** to remove a corner from Working and free its shortcut. This keeps the original folder, desk links, app profiles, notes and conversations. The game leaves any running task alone. Putting away the current corner switches to the first remaining working corner. Keep one working corner available.

Open **Put away** and select **Bring back** to return a corner without switching to it. Its former number returns if still available. Using its computer or opening the corner directly also brings it back.
