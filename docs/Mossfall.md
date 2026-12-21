# Mossfall, the earlier web version

For the native game, see [Puffin Bay](../README.md). Run commands on this page from the project root.

Mossfall is a third-person Three.js workspace. A book holds the actual contents of a document. A picture frame displays an imported image. The brass globe opens a web page. Each object has a position and orientation. A chest can carry the contents of a project to another part of the valley.

## Play

Open [Mossfall on this computer](http://127.0.0.1:4173/) in a desktop browser with WebGL 2 enabled. The local server only listens on the loopback interface. Start it with `npm --prefix experiments/web start`. A new checkout needs `npm --prefix experiments/web ci` first.

For the first minute, press **F**, drag the green journal into **Letters**, and click the chest. Click the book to read it. Take it out with **Carry**, switch worktables with an arrow key and click to place it beside the globe. Reload to find it there again.

The generated [standalone game](../experiments/web/GameOS.html) includes the renderer, shaders, models and skyline. It can also open directly in Chrome. Use the same browser profile and the same URL each time to keep using the same save. The file URL, localhost and 127.0.0.1 can have separate storage.

## Controls

| Input | Action |
| --- | --- |
| WASD, Shift | Walk and run relative to the camera |
| Right drag, wheel | Look around and zoom |
| Click, E | Use the pointed object or the closest object |
| F, left or right arrow | Focus on a table and switch sides |
| Drag, or G and click | Move a prop or pick it up and carry it while walking |
| R, Q, Z | Rotate, raise or lower a carried object |
| Shift-click, Ctrl+G | Select several objects, then group or ungroup them |
| Ctrl+F | Locate a name or address. The camera goes to the object and opens its container. Arrows cycle through matches |
| Drop files, or I | Import local copies. With the picker, click to place them |
| N, Ctrl+S | Create a note and save changes in the reader. Place a new note to keep it |
| C, Create | Place a chest, a basket or a barrel |
| Delete | Remove an empty container under the pointer |
| B | Open the web lantern. Enter an address or search. Pin a page to give it a home in the valley |
| T, H, P | Change the lighting, hide the controls or toggle lighter graphics |
| Home, Esc, ? | Return to the starting point, cancel an action or view help |

## Where things live

A save belongs to one browser profile at one origin. The game writes to IndexedDB under `gameos-mossfall`. A flat object store holds UUIDs, file blobs, coordinates, yaw, group membership and container slots. Each free prop has a world-space position in metres. A stored prop has a position relative to its holder. Moving the holder changes the world location of all its contents. Containers can store twelve items. Containers cannot nest. Names can repeat.

Placing an item commits the changed records and a revision number in one transaction. Conflicting edits from a stale tab are rejected. Reload that tab to see newer changes. Imported files are copies. Moving or editing a prop leaves the original on disk untouched. Use **Download copy** to take a file back out. Browser data can be cleared or evicted, so keep independent copies of important work. The local server only serves the game page. It does not receive your imported files.

Text files up to 2 MB are editable. The reader can also display images and browser-supported audio, video and PDF. Other files can be stored and downloaded. The web lantern uses a sandboxed frame for sites that allow embedding. Use **New tab** for sites that block frames, sign-ins or full browser features. Searches open a new tab. The pinned address is the one in the address field.

## Development

- `npm --prefix experiments/web run build` bundles the page with esbuild. Refresh the browser to load the rebuilt game.
- `node experiments/web/serve.mjs` starts the loopback server without rebuilding. Set the PORT environment variable to change its port.
- `npm --prefix experiments/web test` runs the spatial model tests with Node.
- `npm --prefix experiments/web run smoke` plays the standalone build in a fresh Chrome profile with Playwright. Set GAME_URL to the running loopback address to test the server. Set LIVE_WEB to 1 to require a response from example.org. Images go under `target/web`.
- [Blender generator and artwork](art.md) describes how to rebuild the four GLBs.
- The earlier [Rust and Bevy prototype](../experiments/native/Cargo.toml) is archived under `experiments/native`. It has separate assets and storage. The browser game has no Rust or Blender runtime dependency.

## Next steps

The first release covers the valley, movable storage, note editing and web access. A later version could let the mill watch a case for imported photos and place resized copies in a second case. An assistant could carry out a research request and leave its sources in a marked basket. A building could then represent a working project with its own tools and history. The current mill wheel is scenery. Native applications, device access, automation and autonomous characters are future work.

