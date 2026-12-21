# Native browser desk fixture

Run `node tests/desktop/test-browser-fixture.mjs` from the project root. The standalone checks use Chrome and Edge in sequence. Add `--chrome` or `--edge` for a single installed browser, and `--compact` for a smaller viewport. These Windows tests require a Program Files installation and permission to run the local PowerShell window helper.

## Test boundary

Each invocation starts a new browser process with a unique, empty user data directory under `target/browser-fixture`. The driver checks that its private browser pipe reports the PID it just launched and that the fresh profile exists. It disables first-run prompts, account sync, extensions and background networking, blocks network resolution, and loads one self-contained local file into a background window. The synthetic page runs offline. Debugging uses inherited pipes without an HTTP listener or debugging port.

The window helper inspects only threads belonging to the new process. It checks PID, process image, window owner, class and the random title marker before placing the fixture outside the display area without activating it. It reads the same window’s physical bounds thereafter. The standalone test uses browser renderer events and never sends OS keyboard or pointer input.

The driver holds its browser until the callback finishes. Check for restored bounds and surviving text after the integration process exits, inside the callback. Normal completion and thrown exceptions both close the owned browser and remove this run’s temporary directory. Forced termination of the driver can leave a disposable directory in `target`.

## Integration

```js
import { withBrowserFixture } from './tests/desktop/test-browser-fixture.mjs'

await withBrowserFixture(
  async ({ env, initial, command }) => {
    const childEnvironment = { ...process.env, ...env }
    // Await the integration process using childEnvironment.
    const after = await command('ping')
    assert.equal(after.hwnd, initial.hwnd)
    assert.deepEqual(after.bounds, initial.bounds)
  },
  { browser: 'edge', compact: true }
)
```

`env` includes `PUFFIN_QA_T3_PID`, `PUFFIN_QA_T3_EXE`, `PUFFIN_QA_T3_TOKEN`, `PUFFIN_QA_T3_DIR` and `PUFFIN_QA_APP` (`edge` or `chrome`). The document title is `Puffin QA <token>`. The native title usually adds the browser name and may include a temporary profile label. Use the exact process identity and token together.

As in the [Electron fixture](README.md), write one request at a time to `request.json` under the channel directory. Supply the current token, a unique positive integer `id` below one million and an `op`. Wait for a matching `id` in `state.json`, then check `ok` and `error`. The Node caller can use `command(op, params)` or `state()` for the last acknowledged snapshot.

| Operation  | Effect                                                                         |
| ---------- | ------------------------------------------------------------------------------ |
| `ping`     | Read fresh window and document state. Use this after native resizing or input. |
| `type`     | Insert plain `text` at the draft caret.                                        |
| `shortcut` | Dispatch Ctrl+B to the draft in the private renderer.                          |
| `click`    | Press the counter button at its measured center in the renderer.               |
| `close`    | Close this disposable browser and acknowledge its exit.                        |

## Window and document state

- `pid`, `hwnd`, `nativeTitle`, `visible`, `enabled`, `minimized`, `maximized` and `closed` describe the native window. `bounds` contains physical screen coordinates, so `scale` is 1. `focused` reports the window's active caption.
- `client.width` and `client.height` are page viewport dimensions in CSS pixels. `draftPoint` and `clickPoint` are integer `{x,y}` centers relative to that viewport. Multiply by `pixelRatio` to obtain physical offsets inside the page renderer. The browser's tab strip, toolbar and frame are outside these coordinates.
- `text`, `clicks`, `shortcuts`, `title` and `offline` come from the page itself. `focusedElement` is `draft`, `counter` or empty. `draftFocused` checks the document's active element, and `domFocused` reports `document.hasFocus()`. The renderer can focus a field while the native window stays inactive.
