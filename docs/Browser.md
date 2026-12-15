# Browse from a desk

Press **Ctrl + L** on the island. The address bar accepts a web address, a search, or a local development server such as `localhost:5173`. Choose a search engine in **Browser menu → Preferences**. Suggestions come from this game’s favorites and history.

![Browser and Workbench side by side in one corner](../evidence/native/research.png)

## Make a start page for this project

Open a new tab and click **Customize**. Select the pier, lighthouse or plain background. **Choose island photo** finds pictures by name or filename. The start page remembers the picture when you put it in a frame, case or USB drive. The image stays in the game and never loads as part of a website.

To keep a site handy for one project, use **Browser menu → Add to start page** or **Add shortcut** on a new tab. Use an address such as `localhost:5173` for local development. Right-click any shortcut to change its name, address or icon. **Customize** can reorder shortcuts and hide the shared favorites on this start page. **Restore default shortcuts** resets only this corner’s shortcuts after confirmation.

## Web shortcuts

| Shortcut | Action |
| --- | --- |
| Ctrl + L | Focus the address bar |
| Ctrl + T / W / Shift + T | New tab, close tab, reopen a recently closed page |
| Ctrl + Tab / Ctrl + Shift + Tab | Next or previous tab |
| Ctrl + 1–8 / 9 | Select a tab or the last tab |
| Ctrl + Alt + K | [Quick find](Corners.md#quick-find) across projects, tabs, favorites and island objects |
| Ctrl + Shift + A | Find a tab by title or URL. Choose **All corners** to include other projects. |
| Alt + Left / Right | Navigate back or forward |
| Ctrl + F · F3 · Shift + F3 | Find, next match, previous match |
| Ctrl + D / Ctrl + Shift + O | Save a favorite or open Favorites |
| Ctrl + Shift + B | Show or hide the favorites bar |
| Ctrl + H / Ctrl + J | Visit history or downloads |
| Ctrl + Shift + U | Select island files for a website |
| Ctrl + Shift + X | Take a photo of the visible page |
| Ctrl + Shift + S | Read two tabs side by side |
| Ctrl + Shift + J | Open the corner’s Codex panel |
| Ctrl + Shift + P | Float or return a page, including a playing video |
| Ctrl + M | Mute or unmute the current tab |
| Ctrl + plus / minus / 0 | Zoom in, out or back to the default |
| Ctrl + P / F12 | Print or open WebView2 developer tools |
| F11 | Switch the web view into or out of theater mode |
| Ctrl + Shift + 1–6 | Resume another assigned corner |
| Ctrl + Shift + Q | Return to the island |

While a website has focus, **Esc** belongs to the site. This lets you dismiss its dialogs without leaving your desk.

## Tabs and research

Drag a tab to rearrange it. A middle click closes it. Right-click to pin, mute, compare, duplicate or **Move to corner**. With shared sign-ins, a move keeps the same live page, even its unsent text. When the corners use different profiles, you can review the address and open it in the destination account. The original stays open. Check the address for private information before you continue. New downloads then use that project’s inbox. A running transfer stays with its original project. Use **Ctrl + Shift + A** and **All corners** to search across projects, including saved pages that have yet to load.

Returning to the island keeps the browser in memory. A restart restores HTTP and HTTPS addresses, titles, selection, pins and mute state. Background tabs load when you select them. A web app’s unsent form data and in-memory navigation history may be lost when you quit. Save work before closing tabs or the game.

Use the split button for the current project’s [Workbench](../workbench/README.md). The divider adjusts the space given to each side. Use the **palm tree** next to Island to see the live world when there is room. A nearby project desk can seat you or mirror the current view. Closing it, changing tabs or leaving the view stops the mirror. The browser menu can also send a still to computers in the same corner.

On a wide screen, open Workbench with the split button and then press **Ctrl + Shift + J**. Drag either divider to adjust the browser, editor and Codex. **Add page** and **Add code** each collect a separate reference in your draft. You can combine selected text from a page with code, review each attachment and edit excerpts before sending. Collecting a source again replaces only that source’s excerpt. In a narrow window the editor waits behind the browser while Codex is open. Widen the window or close Codex to bring it back.

Select a passage on a site, then choose **Pin to research board**, **Save excerpt to pockets** or **Ask Codex about selection**. The last option prepares a draft. Check any quote or URL before sending it. **Save page as PDF** creates a document, while **Save as web compass** places a link in your pockets. You can move a compass to any room or USB drive.

## Take a page photo

Press **Ctrl + Shift + X** on a loaded page, or choose **Browser menu → Take a page photo**. In a comparison, use the shortcut on the page you want. The camera captures the visible part of that page. It leaves out the browser controls, other pages and side editor. Some protected content may appear blank.

![Choose the part of the pier page to turn into a picture](../evidence/native/web_photo_selection.png)

Drag a rectangle. Pull its corners to resize, use the arrows for a one-pixel adjustment or hold Shift for ten. Switch to **Free** to adjust one edge. Scroll to magnify, middle-drag to pan and double-click to reset. **3:2**, **Square** and **16:9** keep the exact pixel proportions when the area is large enough.

- **Save to Pockets** or **Ctrl + S** creates a local PNG. Give it a name, then put the photograph in a frame, a drive or a multi-level display.
- **Pin to board** also attaches the same item to the current research board. It stays connected if you move the print.
- **Esc** discards the preview and takes you back to your live tab. While dragging, the first Esc cancels the drag. If you close the game by accident, **Stay here** in the quit dialog returns to the same crop, zoom and name.

The photo contains just the selected pixels. Check them for personal information before saving. The full preview stays in memory until you leave this screen. The game keeps no separate source URL in the photograph or board card. Normal browser history and session settings still apply. For a reference that includes its website, use **Pin to research board** on the page instead.

## Favorites and site data

Favorites are shared by your work corners. Use **Favorites → Import** to merge a bookmarks HTML export from another browser. Existing addresses are skipped. You can rename entries, set a collection, move a favorite to the top, search and export a bookmarks HTML file.

### Website sign-ins

Open **M → New corner** or edit a corner and choose **Website sign-ins**. The default **Shared** keeps your sign-ins as you switch desks. Choose **Separate** for a different account on the same website. A gold lock next to the corner name marks a separate profile. Each profile has its own persistent cookies, site storage, permissions, zoom settings, visit history, recently closed tabs and downloads list. Websites set their own expiration rules.

To change this later, first close the corner’s tabs, return floating pages and finish transfers and PDF exports. You can reach the setting from **Browser menu → Preferences → Edit work corner**. Changing the setting leaves the old profile on disk. Switching back lets you use it again. To remove its website data, clear it while it’s active.

These profiles belong to one Windows user. Favorites, active transfer controls, tab search, island files and saved references are still available around the island. WebView2 keeps its data under the island save in `Browser` for Shared and `WebCorners` for separate sign-ins. Puffin Bay has no browser account sync, extension manager or password import.

### Permissions and cleanup

Choose the **site icon** left of the address. It shows the current origin, the number of matching cookies and site permissions. Block or reset microphone, camera, location, notifications, clipboard reads and multiple downloads. Saving **Allow** requires HTTPS and confirmation. Default uses the runtime’s normal behavior. Device and Windows privacy settings still apply. Reload after a change.

Removing matching cookies can sign you out of related subdomains across the active profile. The panel shows a count, with no cookie values. Other website storage stays. **Preferences → Clear cookies and history** resets site data, history, download records and text sizes for that profile. Favorites, open tabs and managed island files remain. Pausing history stops new visit and closed-tab entries. It leaves older history available. Use **Clear history** to remove those entries. URLs can still be present in restored tabs, bookmarks, downloads or your pinned references.

## File transfers

**Ctrl + J** shows progress, pause, resume and cancel while a transfer is active. Completion imports a copy onto the island. Click an entry to find its copy after moving it to a USB drive, sorter or the Island archive. The underlying download and the managed island copy can occupy disk space separately.

**Ctrl + Shift + U** opens File tray. Search by file or location and select up to 32 items. Drag the green handle onto an upload area. **Copy files** places a file selection on the Windows clipboard for sites that support paste. With **Copy path**, paste the path into **File name** in a Windows file picker. Only upload files you intend the site to receive. Clipboard data is available to other apps on your PC.

## Picture in picture

Start a web video and press **Ctrl + Shift + P**. The original live tab moves into an always-on-top window. When the video is accessible, its player fills the detached view. Some sites, cross-origin players or protected streams can only show the whole page or require a supported external browser. Closing the floating window returns the page to its original corner. You can resize and move it. The next web video uses the remembered placement. Local movies have a separate saved size and position. For local movies, see [Playback](Playback.md).

WebView2 support varies by site. Some identity providers, protected media, external protocol handlers and browser-specific extensions require your usual browser. The browser menu includes **Open in default browser**. That opens the URL in its own profile.

