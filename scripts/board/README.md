# Research boards

Each work corner owns a board. The freestanding board in Shell Cottage follows Seaside Studio. A board without an assigned corner follows the active project.

## Using a board

- Double-click blank cork to start a sticky note at that spot, or press **N**. Press **Ctrl + S** to pin or update it. Choose one of six paper colors.
- **Pin file** searches the island, including USB drives and wall frames. You can also pin from an item's actions or use the board while holding a file. The item stays where it was.
- **Web link** accepts HTTP and HTTPS addresses. A browser clip brings its title, URL, capture time and selected passage. A separate note keeps your own observations distinct.
- Drag a card to move it. Arrow keys nudge it, and **Shift** makes smaller adjustments. Double-click a card to open its item, web page or note.
- Select a card, choose **Thread**, then select another card on the same sheet. Repeat the pair to disconnect them. **Tidy** arranges the current sheet in rows.
- **Ctrl + F** finds material across sheets, including text in quotations. **Page Up** and **Page Down** change sheets. Each sheet holds 20 cards. A work corner supports up to ten sheets.
- **Unpin** removes a reference from this board. **Ctrl + Z** and **Ctrl + Y** undo or redo board changes in this session. Confirmed changes save immediately. An unfinished dialog stays available in memory while you visit another app or return to the island.
- **Export Markdown** creates a new file in Pockets. The export includes notes, file names and island locations, web sources, quoted passages and card connections.

## Implementation

The board stores item identifiers and annotations under the corner's `board` field in project preferences. A shared Godot canvas paints the editor and the still image on the 3D board. A corner renders the texture once per change. Every visible board in that corner reuses the same texture. One MultiMesh carries its rounded pushpins.

Edit the [board and pushpin](../../assets/studio/README.md) and export from the repository root with Blender 5.2. Keep the mipmaps on the cork texture. The earlier `bake.py` would replace the board with an older mesh.

```powershell
& 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe' --background --factory-startup --disable-autoexec --python-exit-code 1 --python scripts/art/export_props.py -- board pushpin
```

Import the updated assets with the project’s Godot setup. The catalog dimensions are 2.10 m wide, 0.72 m deep and 1.95 m high. The front points along local +Z. The live surface measures 1.888 × 1.180 m, centered at (0, 1.19, 0.0965).

Run `godot --path game --resolution 1000x654 --script res://qa/board_test.gd` on an imported Windows build. The test creates a disposable profile and a local mesh fixture. It intercepts the browser handoff before opening pages. It exercises the real photo, table, item, storage and model routes. Screenshots go to `target/board`.

