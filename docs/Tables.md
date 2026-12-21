# Tables in Puffin Bay

Pick **Garden plan.csv** from the bookcase and choose **Edit table**. Select the **Count** column, then press the down-arrow **Sort** button to put the largest plantings first. Leave **Header** on to keep the column names in place. Drag across the counts to see their sum at the bottom.

To bring your own data, drop a CSV or TSV file onto the island or use **Import files**. Choose **Edit table** on the new ledger in Pockets. The game makes a separate copy. Saving changes only the island copy, even after you move it to a shelf or USB drive.

## Editing

- Click a cell to see its full value above the grid. Type to replace it, or double-click to edit. Press **Enter** to apply the edit and move down. **Escape** cancels the current edit.
- Drag to select a rectangle. Click a letter for a column, a number for a row or the upper-left corner for the whole table. Drag a divider between column letters to resize. Double-click a divider to fit sample values.
- **Row** and **Column** append empty space. You can also type in a blank cell beyond the data or paste a block from another spreadsheet. Paste starts at the upper-left cell of the selection.
- **Header** pins the first row and excludes it from sorting. Both sort buttons move whole records using the selected column. Numbers sort by value, text uses natural order, ties keep their previous order, and empty cells come last.
- **Tables** lists every island table and where it lives. You can work on several drafts, return to the island, then press **Ctrl + Space** to resume your latest workspace.

## Keyboard shortcuts

| Action | Keys |
| --- | --- |
| Move or extend a selection | Arrow keys or Shift + arrows |
| Move a page | Page Up or Page Down |
| First or last cell in this row | Home or End |
| First or last data corner | Ctrl + Home or Ctrl + End |
| Jump to an address such as C4 | Ctrl + G, then type the address and press Enter |
| Edit the selected value | F2 |
| Insert a line break while editing | Ctrl + Enter or Shift + Enter |
| Next or previous column | Tab or Shift + Tab |
| Find | Ctrl + F |
| Next or previous match | F3 or Shift + F3 |
| Select all cells | Ctrl + A |
| Copy, cut or paste cells | Ctrl + C, Ctrl + X or Ctrl + V |
| Clear selected values | Delete or Backspace |
| Undo or redo | Ctrl + Z or Ctrl + Y |
| Save or save a copy | Ctrl + S or Ctrl + Shift + S |

When the caret is in a text field, copy and paste work on its text. Press **Enter** after editing to return to the grid before pasting a range.

## Saving and recovery

A draft follows its file for the current game session. **Save before quitting** to keep edits between sessions. Moving away from the table leaves the draft in memory. The game warns before quitting with unsaved work.

**Save** checks the current file contents against the version you opened. If another app has changed the island copy, your draft stays available and the game blocks the overwrite. Choose **Save a copy** to make a separate ledger in Pockets, or **Reload** to read the changed file. Reload asks before discarding a draft.

## Supported data

Tables reads UTF-8 CSV and TSV files, with or without a byte order mark. It detects comma, semicolon and tab separators in CSV files. A TSV always uses tabs. The footer shows the detected format. Unchanged fields retain their original quoting where possible. Embedded line breaks, doubled quotes, leading zeros, uneven rows and line endings are preserved.

Values are literal text. A value such as `=2+2` stays exactly as entered. Other spreadsheet applications may interpret formula-like text when you paste or open the same data in them.

The limits are 8 MiB per file, 256 KiB per cell, 50,000 rows, 512 columns and 250,000 cells measured as rows times the widest row. For an unsupported CSV, choose **Open as text** to inspect the source. Use an external spreadsheet application for XLSX and ODS workbooks.

## Validation

Run `cargo test --manifest-path platform/bridge/Cargo.toml table::` for the parser, format and save tests. In an imported project with its native bridge installed, run `godot --path game --resolution 1000x654 --script res://qa/table_test.gd` for the graphical interaction suite. Append `-- --stress-table` to exercise 250,000 cells. The suite uses a scratch profile and an in-memory clipboard.
