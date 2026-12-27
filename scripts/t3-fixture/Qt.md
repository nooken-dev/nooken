# Disposable Qt desk

Run `node tests/desktop/test-qt-fixture.mjs` on Windows x64, then repeat with `--compact`. This exercises a stock Qt Widgets main window with an empty local text area and click counter. The standalone test starts offscreen without activation. Its input events target its own widgets directly. It never starts or searches for a messaging client, reads a real profile, uses the system clipboard or sends desktop input.

## Dependencies and isolation

The driver needs Node.js, `uv.exe` on PATH and an existing uv-managed x64 CPython 3.13. It asks uv for that interpreter offline. It copies the actual GUI executable and runtime libraries into `target/qt-fixture/<uuid>/runtime` so the child PID and window owner match. Python runs isolated with user site packages and bytecode writes disabled.

Each run stages the two pinned official PySide6 Essentials and Shiboken6 wheels into a private package directory. The driver tries the private `target/qt-fixture/uv-cache` offline first. A cold cache can take several minutes to fill from PyPI. The wheel hashes are checked against [qt-requirements.txt](qt-requirements.txt). Set `NOOKEN_QA_QT_OFFLINE=1` to prohibit downloads altogether. The window itself has no networking functionality.

Normal exits and exceptions remove the per-run directory and keep the dependency cache. If the driver is forcibly terminated, the Qt fixture exits on lease expiry. Its disposable files may remain in `target`.

## Integration

```js
import { withQtFixture } from './tests/desktop/test-qt-fixture.mjs'

await withQtFixture(
  async ({ env, initial, command, state }) => {
    const childEnvironment = { ...process.env, ...env }
    // Run and await the integration child using childEnvironment.
    const after = await command('ping')
    if (after.hwnd !== initial.hwnd) throw Error('Window handle changed')
    return (await state()).text
  },
  { compact: true }
)
```

`NOOKEN_QA_APP=wechat` selects the debug compatibility route. Match the exact process and window with `NOOKEN_QA_T3_PID`, `NOOKEN_QA_T3_EXE` and title `Nooked QA <NOOKEN_QA_T3_TOKEN>`. The executable lives at `target/qt-fixture/<uuid>/runtime/pythonw.exe`. The snapshot also includes the actual `qt` version, `className`, `topLevel` and `resizable`.

## Commands

Use one command at a time across both drivers. The integration child follows the [Electron file protocol](README.md#file-commands). Write UTF-8 `request.json` inside `NOOKEN_QA_T3_DIR`. Include the token and a fresh positive integer `id` below one million. Wait for `state.json` with that ID and check `ok` and `error`.

```json
{ "token": "<NOOKEN_QA_T3_TOKEN>", "id": 1, "op": "type", "text": "Pier notes" }
```

- `ping` refreshes state.
- `type` commits up to 4096 characters to the text area at its caret using a Qt input method event.
- `shortcut` sends Ctrl+B to the text area and increments `shortcuts`.
- `click` sends a mouse press and release to the counter button and increments `clicks`.
- `close` closes the window. The driver can still query its final state until the callback returns.

`bounds` is the physical outer window rectangle with `scale=1`. `client`, `clickPoint` and `draftPoint` use Qt logical pixels, relative to the client origin. Multiply by `pixelRatio` to obtain physical client coordinates. `focused` reports the active native window state. `draftFocused` and `focusedElement` report the Qt widget selected inside the window even when the app is inactive. `text` is the current synthetic draft.
