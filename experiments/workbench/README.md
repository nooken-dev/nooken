# Puffin Bay workbench

This directory builds the editor embedded in each work corner. The Rust host owns the folder binding, permissions, filesystem, terminal process, game navigation and Codex integration. The editor keeps open buffers in memory, so the host can hide and restore the same WebView when the player walks away.

## Build

From this directory with Node 22.18 or later and npm, run

```sh
npm ci
npm run check
```

`npm run check` type-checks the TypeScript, tests the document, split, reader and terminal state, builds the assets and exercises the five compiled Monaco workers and the Markdown parser in isolated JavaScript contexts. `npm run build` rebuilds just the distributable. The production app needs no Node process or HTTP listener. Build before compiling a host that embeds these assets.

Serve the flat `dist/` directory at `http://workbench.localhost/` through the Wry custom protocol. Return `index.html` for `/`. The host should only serve the exact bundled resources, deny other navigation and disable WebView browser accelerators that would steal editor shortcuts or reload the page.

| Asset | Content type |
| --- | --- |
| `index.html` | `text/html; charset=utf-8` |
| `app.js`, `editor.worker.js`, `ts.worker.js`, `json.worker.js`, `html.worker.js`, `css.worker.js`, `markdown.worker.js` | `text/javascript; charset=utf-8` |
| `app.css` | `text/css; charset=utf-8` |
| `codicon.ttf` | `font/ttf` |
| `THIRD_PARTY.txt` and `*.LEGAL.txt` | `text/plain; charset=utf-8` |

Keep the notices with the distributed application. No source maps or external fonts are required. The following policy is included in the HTML. Monaco and xterm generate styles for their internal layouts. No inline scripts or dynamic evaluation are required.

```text
default-src 'none'; script-src 'self'; worker-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self' data:; frame-src 'none'; object-src 'none'; connect-src 'none'; base-uri 'none'; form-action 'none'
```

## Controls

| Shortcut | Action |
| --- | --- |
| Ctrl P / Ctrl O | Find a file by name. Add `:line:column` to jump directly to a location. |
| Ctrl Shift P or F1 | Search commands |
| Ctrl E | Search open tabs by name or path. Enter selects a tab. Ctrl W closes the highlighted tab after any required prompts. |
| Ctrl Enter in the file or tab picker | Open the selection beside the current editor |
| Ctrl + backslash | Split the current editor. Repeat to keep only the focused view. |
| Ctrl Shift J | Toggle the current corner’s Codex conversation beside the editor. Use **Include selection** to attach a file name and selected code to the draft. Only Send starts a turn. |
| F6 | Focus the other editor or switch between source and preview |
| Ctrl Shift V | Show a Markdown preview beside the editor or close it |
| Alt Shift M | Expand the Markdown reader or restore the split. Esc also restores the split. |
| Ctrl F in the reader | Find a passage in the rendered document |
| Ctrl N | Start a new relative path |
| Ctrl S / Ctrl Shift S / Ctrl Alt S | Save, save a copy, save all |
| Ctrl W / Ctrl Tab / Ctrl Shift Tab | Close, next tab, previous tab |
| Ctrl 1–8 / Ctrl 9 | Select a numbered tab or the last open tab |
| Ctrl Shift 1–6 | Switch work corners, including from a split view or focused terminal |
| Ctrl Shift T | Reopen the last closed saved file at its previous cursor position |
| Ctrl Shift W | Close saved tabs. Drafts, conflicts and saves in progress stay open. |
| Ctrl F / Ctrl H / Ctrl G | Find, replace, go to a line or line and column |
| Ctrl Shift F | Search saved text in the work corner. In a focused terminal this searches scrollback. |
| Alt C / Alt W / Alt R | Switch case sensitivity, whole words or regular expressions in project search |
| F4 / Shift F4 | Next or previous project match |
| Ctrl Alt F | Find text across loaded tabs, including unsaved drafts |
| Ctrl Shift G | Inspect local Git changes |
| F7 / Shift F7 | Next or previous difference in a comparison |
| Alt Left / Alt Right | Back or forward through recent jumps |
| Ctrl Shift O / F12 / F2 | Search symbols, go to definition, rename a symbol in supported languages |
| Alt Shift F / Ctrl / | Format the document or toggle line comments |
| Ctrl Z / Ctrl Y | Undo, redo |
| Ctrl and the backtick key | Open or hide the local terminal |
| Ctrl comma | Appearance and wrapping |
| Ctrl plus / Ctrl minus / Ctrl 0 | Increase, decrease or reset font size. Ctrl and the mouse wheel also adjust text size. |
| Alt Z | Toggle wrapping |
| Ctrl Alt K | [Quick find](../../docs/Corners.md#quick-find) across work corners, tabs, tools and island objects |
| Ctrl Alt P | Make a source pin at the cursor in a saved project file |
| Ctrl Alt L | Review the selected web address or the URL at the editor cursor |
| Ctrl click | Review a printed terminal address or a web reference in the Markdown reader |
| Ctrl Shift L | Open the browser for the current work corner |
| Ctrl Shift Q | Return to the island while retaining the editor and any running shell |

## Keyboard sounds

Switch sounds are off by default. With a sound enabled for your corner, typing in the active code editor plays a short click. This follows editing across split panes. Find fields, dialogs, the terminal and websites stay silent. Pasting, reloading a file or restoring drafts does not trigger clicks.

The sound feature sends only a fixed pulse. It records no keys, characters, shortcuts, counts or timestamps. The editor’s normal save and draft settings are independent.

## Working side by side

Use the split button at the right of the tab strip to show the same file at two positions. Both views edit one model and share undo. Select a tab to change the focused pane. **Alt-click** a tab to open it beside the focused one. The small file menus above the editors let you choose a tab for a specific pane. A thin accent line identifies the focused editor. Drag the divider, adjust it with the arrow keys or double-click it to balance the two sides. The swap button exchanges the views. Closing a pane keeps its document in the tab strip.

The split works inside an editor paired with the browser. If there is less than 660 pixels of available editor width, the two views stack vertically. The search drawer, terminal and Git comparison do not create extra document copies.

## Reading Markdown

Choose **Preview** on a Markdown tab. The reader updates as you type, including unsaved changes. It supports headings, lists, task states, tables, quotes and fenced code. Select a different tab to keep the original document visible while coding. The reader’s source button returns to that document. Double-click a rendered block to jump to its source line. Use the outline button to choose a section. The linked-scroll toggle works in both directions when the same file is in view. On a narrow screen, use the expand button for reading room.

The preview uses the pinned Marked lexer in a dedicated static worker. A fixed set of text and typography nodes is rendered with DOM APIs. HTML is shown as text, references are plain spans and images display their descriptions. Ctrl-click on a web reference starts an address review. The preview cannot navigate, load local or remote images, execute code or use author-provided styles. Parsing is limited to 524,288 UTF-16 code units, a 24,000-part budget, 40 levels of nesting and a 2.1-second worker deadline. If a limit is reached, the original text is still editable and can be saved.

## Files and saves

A blank corner opens with a scratch buffer. Ctrl S asks for a path. A named new file uses exclusive create on its first save. Enter a path such as `src/harbor/tide.ts` to create any missing subfolders on save. Save a copy switches the working tab to the new path. An ordinary save preserves the Monaco undo stack.

Place the cursor in a saved project file. Click **Source pin**, press **Ctrl Alt P** or choose **Make source pin** in Commands. Confirm the path, line and column to keep a shortcut in pockets. Opening the pin returns to that position in the live project file. Unsaved edits stay in your tab. If the file has become shorter, the editor moves to the nearest valid position.

Use **Copy to pockets** on a saved project tab to bring a separate copy into the island. If the file has unsaved edits, the editor asks whether to save them first. A new edit during that save cancels the copy. The **Island copy** badge identifies a managed document whose original source is unaffected by edits.

The editor passes selected text to Ask Codex. The ordinary session record contains file references and layout settings. The terminal starts only on explicit user action. Hiding it keeps the shell running. The stop button requests termination. Monaco’s automatic links, embedded terminal hyperlinks and remote JSON schemas are disabled.

### Keep drafts and quit

When the game asks about unsaved code, **Keep drafts and quit** saves the text, cursor position, file reference and original disk hash in a local copy for each edited corner. It leaves the source files alone. Open the same corner’s editor next time to recover those tabs. Save or close all the dirty tabs to clear that corner’s local copy. Prior undo history, terminal sessions, unsubmitted site forms and drafts from other apps are outside this feature.

### Recover unsaved edits

Press **Ctrl + ,** in a corner and turn on **Recover unsaved edits**. The setting starts off and applies to this corner and project folder on this PC. **Last local copy** shows the most recent successful automatic copy during this session. The editor checks for changes about once a second and takes a copy after about three seconds without typing, or around every twenty seconds during continuous typing. It can run while another corner is open. Busy editors, inactive windows and disk errors can delay a copy.

Reopen the same corner to resume from the last completed copy. More recent changes can be lost. Project files change only when you save. Turning recovery off stops future automatic copies. Existing copies stay until you save or discard all edited tabs in that corner. **Keep drafts and quit** is available with either setting and takes a fresh copy.

Up to 64 drafts fit per corner, with 8 MiB of UTF-8 text per file and 16 MiB total. If a tab is still saving or a disk comparison is pending, wait for it to finish and try again. If another writer changed a file while the game was closed, review it as described below. Save a copy when an original can’t be read.

The Rust host uses [Windows Data Protection](https://learn.microsoft.com/en-us/windows/win32/api/dpapi/nf-dpapi-cryptprotectdata) for the files in `Workbench/Drafts` inside the Puffin Bay save. Each set is associated with the Windows account, corner and project path. A process running as your account may still be able to read these drafts. The island backup tool omits them.

### Combine edits from two places

If another editor or Codex changes a file while you have a draft, click **Compare** in the notice above the editor. **Disk** is read-only. Edit **Your result** directly, or use the arrows beside individual changes to take lines from disk. F7 and Shift F7 move between changes. Esc returns to the tab, keeping the draft and undo history.

Choose **Save result** or press Ctrl S during comparison. Check the destination and confirm only when the result contains everything you want to keep. The host checks the exact disk version you reviewed. If the file changed again, your draft stays open for another comparison. The editor never automatically retries a rejected write with a different hash. **Save copy** creates a separate file. **Reload disk** discards the draft after confirmation.

This workflow applies to edits of an open file. Comparisons in the Git drawer remain read-only.

## Project search and Git

Project search reads saved UTF-8 text under the selected folder. Press Enter to open the highlighted match. The arrows select other results. Short previews use one-based Monaco positions so emoji, tabs, accents and CRLF files land at the correct range. If the buffer changed after a search, refresh the results or search loaded tabs. Those searches include unsaved drafts and open island documents.

Use the filter button to add one file pattern in each of **Include** and **Exclude**. For example, search `src/**` and exclude `*.test.{ts,js}`. Patterns are case-insensitive. Search respects project `.gitignore` and `.ignore` rules and skips linked folders, binary data, unsupported file types, dependency folders and common build outputs. It searches one line at a time using literal text or Rust regular expressions. Queries accept up to 768 UTF-8 bytes. Files over 8 MiB are skipped. The drawer indicates partial results at 320 matches, 50,000 candidates, 256 MiB or 15 seconds. Refining the query cancels an earlier search.

To inspect Git changes, choose the root of a local working copy as your corner. The changes drawer lists up to 800 entries grouped by conflicts, staged, working tree and untracked files. Click an entry to compare the relevant snapshots. Staged changes compare HEAD with the index. Working changes compare the index with saved files. Conflict previews compare both sides of the merge. A read-only preview accepts UTF-8 text up to 2 MiB per side. **Open** returns to the editable working file when available. The preview leaves drafts alone. Refresh to check for external changes. This integration runs locally and provides no staging, publishing, shell or network operations.

## Terminal

Use the magnifier or Ctrl Shift F to find previous output. Enter moves forward and Shift Enter moves back. Expand the shell for longer tasks, then restore the previous layout.

Pasting tabs or line breaks opens a local preview. **Skip final line breaks** starts checked when the copied text ends in a newline. That lets you inspect a copied one-line command in the shell before pressing Enter. Breaks between lines can still run commands immediately, and tabs can trigger completion. Check the preview before you paste. Esc cancels. Hiding the terminal, switching away or ending the shell also clears a pending paste. The terminal blocks pasted control sequences and text direction marks.

## Open a web address in this corner

Place the cursor inside an HTTP or HTTPS address, or select one complete address in the active editor. Click **Review link** on the tab strip, press **Ctrl Alt L**, or choose **Review web link** in Commands. Use an exact selection for a URL that ends in punctuation.

If your project already prints a local address such as `http://localhost:5173`, **Ctrl-click** the address in the terminal. This also works for soft-wrapped and colored output. Terminal escape sequences cannot supply a hidden destination. You can Ctrl-click a web reference in a Markdown preview to check the actual destination behind its label.

Check the host and full normalized address. **Open beside** is focused by default. Press Enter to keep the editor next to the new page, choose **Open in browser** for a full browser view, or press Esc to cancel. The workbench sends the address to its own corner only after approval. Reviewing a link never runs a command, starts a server, previews a page or makes a network request.

Use one absolute URL at a time. Relative paths, other schemes, credentials, control characters, backslashes, unescaped spaces and addresses exceeding 4,096 canonical bytes are declined.

## Host bridge

The editor registers `window.receive` before sending `ready`. Requests are JSON strings sent through `window.ipc.postMessage`. The Windows host returns structured JSON through WebView2’s native message event. `window.receive` also accepts a decoded object for local harnesses. Requests use incrementing numeric IDs. A reply must contain the same ID, including acknowledgements for input, resize and session updates.

```json
{"id":7,"cmd":"read","relative":"notes/today.md"}
{"id":7,"ok":true,"data":{"name":"today.md","text":"Hello","hash":"opaque","bytes":5}}
{"id":8,"ok":false,"error":"The file changed on disk."}
```

File references in the session are either `{relative}` or `{asset,name}`. Each may also carry `cursor: {line,column}` for its last one-based position. Read and write requests send only `relative` or `asset` as the locator. Host validation is authoritative. In particular, the host must confine paths to the active corner and treat hashes and exclusive creates as write preconditions.

| Command | Parameters | Reply data |
| --- | --- | --- |
| `ready` | None | `{name,project,files,current,theme,fontSize,wrap,layout?}` |
| `index` | None | `{names,limited}` with relative path strings |
| `search` | `{query,matchCase,wholeWord,regex,include,exclude}` | `{matches,scanned,skipped,limited}`. Each match includes `relative`, `hash`, `line`, `column`, `endColumn` and three `parts` for its preview. |
| `search-cancel` | None | `{}` |
| `git-status` | None | `{branch,entries,limited}`. Each entry includes `relative`, `group`, `label` and `previous`. |
| `git-diff` | `{relative,group}` from a current status entry | `{original,modified,labels,openable}` |
| `read` | File locator | `{name,text,hash,bytes}` |
| `write` | Locator, `text` and `hash`. For new paths use `hash: ""` and `create: true` | `{name,hash,bytes}` |
| `drafts` | `{query,items,error?}` in reply to an explicit host request | `{}` |
| `protection` | `{enabled}` from the active editor | `{}` |
| `checkpoint` | `{items}` from an opted-in, dirty editor | `{}` after the protected write |
| `session` | `{files,current,theme,fontSize,wrap,dirty,layout?,query?}` | `{}` |
| `codex` | Optional locator and optional `selection` | `{}` |
| `collect` | `{relative}` for an existing project file | `{}` acknowledges the request. Godot reports completion. |
| `source_pin` | `{relative,cursor:{line,column}}` after confirming a shortcut to a live project file | `{}` |
| `browser` | None | `{}` |
| `web_link` | `{url,paired}` after explicit approval | `{}`. The host validates the canonical HTTP(S) URL again and opens it in the requesting corner. `paired: true` keeps the editor beside the page. |
| `go_corner` | `{index}` from 0 to 5 | `{}`. The host supplies the active corner key and asks Godot to switch. |
| `terminal`, `resize` | `{cols,rows}` | `{}` |
| `input` | `{text}` | `{}` |
| `terminate`, `exit` | None | `{}` |

For keyboard sound, the native host pushes `{cmd:"typing",enabled:true|false}` to its own editor surface. While enabled, the editor can send the literal string `typing-pulse` through the existing port. This is a one-way signal outside the JSON request protocol. The host coalesces it into a single pending bit until the next visible Workbench status update, then clears it. Disabling sounds or hiding the corner drops pending sound.

The host can push `{cmd:"open",file}`, `{cmd:"output",text}`, `{cmd:"ended"}`, `{cmd:"focus"}` and `{cmd:"saved-query",query}`. Focus checks all visible files for external changes, reading each visible model only once. A save query forces a fresh session response with the matching numeric `query`, even if the previous state is identical.

A project `open` push can supply `file:{relative,cursor:{line,column}}` to follow a source pin. The editor uses one-based line and column coordinates, including when the corner is still opening. A later tab switch supersedes pending navigation.

The optional `layout` object restores an editor split or a pinned Markdown preview. `left` and `right` are zero-based indices into the saved `files` array. They can refer to the same file. `focus` is 0 for the first editor and 1 for the second. `ratio` is the first pane's percentage from 20 to 80. Cursor lines and columns are one-based and scroll offsets are in pixels. In Markdown mode `bTop` represents reader scroll. The host validates all indices and only accepts these typed fields.

```json
{"mode":"split","left":1,"right":0,"focus":1,"ratio":53,"follow":true,"aLine":2,"aColumn":1,"aTop":1270,"bLine":4,"bColumn":7,"bTop":0}
```

The separate `drafts-query` message requests dirty buffers only after an explicit exit choice. Its numeric `query` must match the response. A successful `ready` includes the corner’s `recovery` preference and may include a `drafts` array. Each entry has `file` (null for an untitled buffer), `text`, `cursor`, `active`, `fresh` and `hash`. The first forced session marks restored work as dirty.

The layout is absent for a single editor or a pane containing an unnamed or uncreated file. The session restores saved documents, cursor positions, wrapping, theme and font size. It omits unsaved new files. The current index is zero-based. The dirty flag includes unnamed and uncreated drafts. The session does not serialize editor contents. Preserve the WebView and warn on app close when dirty. The host should wait for the forced session response before disposing the corner.

## Native integration

The Godot bridge retains one editor for each corner key and project path. The Rust module embeds `dist` at compile time, serves only known files, and installs its IPC endpoint in a dedicated private WebView2 profile. It denies navigation out of the editor, secondary windows, downloads, browser extensions and off-origin requests. A file read or write may address a path inside the bound project or an island asset explicitly opened by the game. The host rechecks the path and file revision before writing. The web interface has no general native command endpoint.

The Rust module confines Git to joined worker threads. This lets libgit2 release thread-local state before Godot unloads the extension on Windows. Keep Git initialization, status and diff operations off the Godot main thread, including in QA fixtures.

The terminal button explicitly starts a local Windows PowerShell process with profiles disabled, in the corner’s folder. It has the Windows account’s normal permissions. Hiding the terminal or returning to the island keeps the session running. Stopping the terminal or quitting the game closes its process group, including tools started by the shell.

Godot polls `status` even when the editor is hidden. The response includes `visible`, `dirty` for any open editor, `terminal` for the current corner, `any_terminal`, `pending` for outstanding save queries and `events`. Before quitting, send `saved-query`, wait for `pending` to clear and warn about unsaved edits and running terminals. Use `shutdown` only when ready to close all sessions.

After building the frontend, run the native tests from the repository root on Windows.

```sh
cargo test --manifest-path platform/bridge/Cargo.toml --no-default-features --locked --lib -- workbench:: terminal::
```

These tests use temporary project files and simulated terminal pipes. They do not start a shell, open a webview or submit a Codex request. The additional native `qa` and `capture` commands for integration tests exist only in debug builds.
