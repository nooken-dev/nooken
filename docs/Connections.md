# Codex and connected tools

## Connect an agent

Open your configured harness from the **Launcher** or a computer. Use the app to sign in, select a model, send prompts and resume conversations. On Linux, you can connect the [Nooken MCP server](../platform/linux/mcp/README.md) from your harness to use island tools. See the [working agents guide](WorkingAgents.md) for app shortcuts and activity indicators.

Earlier versions stored Pip conversations in `projects.json` and replies in `tasks.json` inside the island profile. Updating keeps these files and existing conversation records.

## Connect a printer

Enable **Snapmaker U1** in **Settings → Integrations → Plugins**, then return to **Integrations** and choose **Devices → Pair printer**. Use the printer’s private IPv4 address, optionally followed by a port. The Moonraker adapter uses HTTP on port 7125 by default. Use a trusted local network. It reads status, progress, temperatures, toolhead position and available print details. It can display an available model thumbnail. A stylized printer in the world reflects supported status fields.

Selecting **Pair** saves the exact address and port that Snapmaker U1 connects to. For example, entering `192.168.1.50` uses port 7125, while entering `192.168.1.50:7126` uses port 7126. In **Devices**, open the printer and choose **Edit printer** to change the address or remove the connection.

Once paired, the U1 appears in the bottom-left HUD widget stack. A ring shows print progress. It switches to a bar when space is tight. Four dots below the status show the reported colors of spools 1 through 4, from left to right. An outline marks the active color even when the spool is behind the printer. The selected spool turns while printing and stops when paused or when **Reduce motion** is on. If the slicer supplies a preview, it appears on the illustrated print bed.

Hover for the filename, layer count, spool numbers, materials and colors. Colors taken from the print file are labeled as slicer data. Select the body of the widget to open the printer in Devices.

Select the 3D printer in the world to open its own panel. On an unlinked printer, choose a saved printer and select **Link printer**, or use **Pair printer** to enter a new address. **Manage links** opens the list of island printers where you can move or remove the link.

Select **Camera** in the printer panel, or use the camera icon on the widget. The viewer checks for new images five times a second by default and displays each fresh frame the printer supplies. If the image stops updating, the viewer clears it and offers **Retry**. Closing the viewer stops monitoring. Nooken keeps camera images in memory.

The pairing form can suggest addresses already configured in OrcaSlicer or Snapmaker Orca. Choose **Use saved printer from slicer** to fill in an address, review the device, then select **Pair** to request status. The game does not scan the network. A manual refresh checks only the selected printer. Previously paired devices, including printers imported in older builds, retain their saved refresh settings. The printer integration is read-only. It cannot start, pause or cancel a print. An inaccessible or authenticated endpoint may have no readings. Previously saved dashboards still open from Devices in the current corner’s browser.

## Put files to work

In Builder, place a **Post sorter** and choose destinations for the file kinds you use. A receiving case or drive is a real prop. Moving it preserves the connection. Choose the sorter as a project’s inbox for downloads. Try a **Print shop** set for a ready-made photo workflow. The photo printer creates a processed image copy with the chosen crop and finish. It is separate from the networked 3D printer.

A network storage prop can write a ZIP to the local or mapped folder you select. The project drawer and drive exports can also move copies between Windows and the island. Review destinations and keep separate [backups](Backups.md) of live project directories.

