# Codex and connected tools

## Send a task

Pip, the otter, shares Codex with your project computers. On this Windows build, tasks run through the installed `codex.exe app-server --stdio`. The launcher checks the user’s Codex CLI and OpenAI program directories and absolute PATH entries. Install and sign in to the CLI separately if the app cannot find it.

1. Press **M**. Check that the active corner points to the intended folder.
2. Open **Codex** on the phone, talk to Pip or press **Ctrl + J** on the island. In the browser or editor, use **Ctrl + Shift + J** to keep your work visible beside the chat.
3. Compose a task. You can add a selected passage, text excerpt, code selection or an island photo preview. Inspect the attachment before sharing. Use the conversation controls to start or return to a thread.
4. Check the model, reasoning effort and edit switch. **Read only** is the default. Choosing **Can edit project** permits changes for this turn. The app requests the corresponding Codex sandbox and disables escalation prompts. An operation requiring additional approval can fail.
5. Click **Send** or use **Ctrl + Enter** in the composer. This starts a real task using your CLI account. The active task, status and reply stay with its project. You can walk away, return through the phone and review changes. Cancel stops further work when possible. It does not undo changes already made.

A browser reference and an editor selection have separate attachment buttons in a wide [split view](Browser.md#tabs-and-research). Each stays attached until you remove it, send the draft or quit. Review the chips before you send, especially after changing tabs. The game restores the unsent text across restarts. Reselect the attachments and approve write access again if needed.

### Several corners at once

Start a task in one corner, then switch to another project to send a second prompt. Each corner can have one active turn. Two read-only tasks can use overlapping folders. If either turn allows edits, the game checks for the same folder and nested folders and asks you to finish the overlapping work first. Separate turns cannot resume the same Codex conversation at the same time.

During a task, Pip works on the island. Select the status badge, the task button in **Phone → Updates** or **Tasks** inside Codex. You can see the latest turn in each corner, open a reply or stop an individual task. An unseen reply stays marked until you open its conversation during the session. A linked computer shows a flying mail bird while a task runs, an open letter when the reply arrives and a resting bird after a stop or error. Your own monitor still or live mirror takes priority. Only the task state appears in the illustration.

Click the working otter or press **E** nearby for the live conversation. Choose **Activity** for recent steps. When the CLI asks for input, Pip comes looking for you. **Answer** sends your choice to the waiting turn. **Later** pauses the reminder. See [Working agents](WorkingAgents.md) for supported questions, project switching and Linux agents.

A full shutdown interrupts work. Codex may read project content while answering, including in read-only mode. Account usage and normal service limits apply. Keep secrets out of your requests and review code changes in your desktop editor.

Use the computer’s **Open on Windows** controls to launch a detected T3 Code installation, Zed or VS Code, or show the project folder. T3 Code opens as its own application. To see that exact window on an island monitor, launch [scripts/launch/windows/Desktop.cmd](../scripts/launch/windows/Desktop.cmd), press **F8** and choose its entry in [Desktop screens](WindowsDesktop.md). Puffin Bay’s Codex panel keeps its own conversations.

## Connect a printer

Enable **Snapmaker U1** in **Settings → Integrations → Plugins**, then open **Phone → Island → Devices → Pair printer**. Use the printer’s private IPv4 address, optionally followed by a port. The Moonraker adapter uses HTTP on port 7125 by default. Use a trusted local network. It reads status, progress, temperatures, toolhead position and available print details. It can display an available model thumbnail. A stylized printer in the world reflects supported status fields.

Once paired, the U1 appears in the bottom-left HUD widget stack. A ring shows print progress. It switches to a bar when space is tight. Four dots below the status show the reported colors of spools 1 through 4, from left to right. An outline marks the active color even when the spool is behind the printer. The selected spool turns while printing and stops when paused or when **Reduce motion** is on. If the slicer supplies a preview, it appears on the illustrated print bed.

Hover for the filename, layer count, spool numbers, materials and colors. Colors taken from the print file are labeled as slicer data. Select the body of the widget to open the printer in Devices.

Select the 3D printer in the world to open its own panel. On an unlinked printer, choose a saved printer and select **Link printer**, or use **Pair printer** to enter a new address. **Manage links** opens the list of island printers where you can move or remove the link.

Select **Camera** in the printer panel, or use the camera icon on the widget. The viewer checks for new images five times a second by default and displays each fresh frame the printer supplies. If the image stops updating, the viewer clears it and offers **Retry**. Closing the viewer stops monitoring. Puffin Bay keeps camera images in memory.

The pairing form can suggest addresses already configured in OrcaSlicer or Snapmaker Orca. Choose **Use saved printer from slicer** to fill in an address, review the device, then select **Pair** to request status. The game does not scan the network. A manual refresh checks only the selected printer. Previously paired devices, including printers imported in older builds, retain their saved refresh settings. The printer integration is read-only. It cannot start, pause or cancel a print. An inaccessible or authenticated endpoint may have no readings. Previously saved dashboards still open from Devices in the current corner’s browser.

To operate supported real lights or fans, see the [Home Assistant guide](SmartHome.md). These controls require an explicit pairing and can affect hardware. Check the entity before using them.

## Put files to work

In Builder, place a **Post sorter** and choose destinations for the file kinds you use. A receiving case or drive is a real prop. Moving it preserves the connection. Choose the sorter as a project’s inbox for downloads. Try a **Print shop** set for a ready-made photo workflow. The photo printer creates a processed image copy with the chosen crop and finish. It is separate from the networked 3D printer.

A network storage prop can write a ZIP to the local or mapped folder you select. The project drawer and drive exports can also move copies between Windows and the island. Review destinations and keep separate [backups](Backups.md) of live project directories.

