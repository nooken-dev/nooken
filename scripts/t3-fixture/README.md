# Disposable Electron desk

Run `node tests/desktop/test-t3-fixture.mjs` from the project root on Windows x64. Add `--compact` for the smaller window and `--titlebar` for the custom Electron toolbar. The options work together. All runs exercise only a synthetic app offscreen. They leave display focus alone and make no calls to a T3 installation or external site.

The driver looks for the cached official `electron-v45.3.2-win32-x64.zip` under `%LOCALAPPDATA%\electron\Cache`. Set `PUFFIN_QA_ELECTRON_ZIP` to an existing copy if needed. The runner checks the archive's SHA-256, extracts it inside a new `target/t3-fixture/<uuid>` directory and uses a fresh profile and in-memory browser session. It never downloads or installs a runtime. Normal completion and exceptions both remove the disposable directory. If the driver is forcibly terminated, the fixture exits on lease expiry and its run directory can remain in `target`.

## Integration

Import `withFixture` from `tests/desktop/test-t3-fixture.mjs`. Pass the synthetic process identity through the test child’s environment. Keep the fixture alive until after that child exits so window restoration can be verified.

```js
await withFixture(
  async ({ env, initial, command, state }) => {
    const childEnvironment = { ...process.env, ...env }
    const originalHandle = initial.hwnd
    await command('type', { text: 'Local draft' })
    // Run and await the integration child using childEnvironment.
    const after = await command('ping')
    assert.equal(after.hwnd, originalHandle)
    assert.equal((await state()).text, 'Local draft')
  },
  { compact: true, titlebar: true }
)
```

The four identity keys are `PUFFIN_QA_T3_PID`, `PUFFIN_QA_T3_EXE`, `PUFFIN_QA_T3_TOKEN` and `PUFFIN_QA_T3_DIR`. `PUFFIN_QA_TITLEBAR` is `1` for the custom toolbar and `0` for native framing. The primary title is `Puffin QA <token>`. The second window appends ` Two`. Environment values and test text belong only to the local test run.

## Custom toolbar

Use `titlebar: true` to give the primary window a 52 CSS pixel toolbar with Electron's hidden title bar and a 40-pixel native controls overlay. The left **Desk key** button counts clicks independently from the document. The middle of the toolbar is a native drag region. The secondary and modal windows keep their normal frames.

A `ping` returns `titlebar`, `titleHeight`, `titlePoint`, `dragPoint` and `titleClicks`. The two points are the centers of the button and the drag area, measured from the top-left of the full renderer in CSS pixels like `clickPoint` and `draftPoint`. Multiply by `pixelRatio` for client pixels. If the host clips the top, account for that offset **after** scaling. With native framing, the toolbar height is zero and both points are null.

The `titleClick` command exercises the renderer directly. To test host input, use the points from a fresh `ping` and check `titleClicks` after the host interaction. `bounds` comes from Electron in display-independent units. The native test host can verify the external Win32 parent and physical rectangles using the confirmed fixture HWND.

## File commands

Write one UTF-8 JSON object at a time to `request.json` under `PUFFIN_QA_T3_DIR`. Wait for a matching `id` in `state.json` before issuing the next command, including from the Node driver. Use positive integer IDs below one million for the integration child. Supply the current token in each request. Partial writes and requests for another run are ignored.

```json
{ "token": "<PUFFIN_QA_T3_TOKEN>", "id": 1, "op": "type", "text": "Pier notes" }
```

| Operation                                  | Parameters and effect                                                                                                                                            |
| ------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ping`                                     | Refresh window and renderer state.                                                                                                                               |
| `move`                                     | Request integer `x`, `y`, `width` or `height` in Electron display-independent pixels. `moveAttempts` increments even when the host immediately refits its child. |
| `type`                                     | Inserts `text` at the current caret in the test textarea.                                                                                                        |
| `shortcut`                                 | Dispatches Ctrl+B inside the fixture WebContents.                                                                                                                |
| `click`                                    | Dispatches a renderer mouse click over the local counter button.                                                                                                 |
| `titleClick`                               | Click the custom toolbar button directly. Disabled with native framing.                                                                                          |
| `secondary`                                | Boolean `open` creates or closes an independent top-level window in the same process.                                                                            |
| `modal`                                    | Boolean `open` shows an owned window and disables the primary until dismissal.                                                                                   |
| `minimize`, `maximize`, `restore`, `focus` | Change only the fixture window. The standalone check leaves these explicit operations to the integration suite because they can bring a window on screen.        |
| `close`                                    | Close the primary window. The driver can still read the final state before teardown.                                                                             |

Each snapshot reports `id`, `ok`, `error`, `ready`, `pid`, numeric `hwnd`, `title`, `bounds`, renderer `client` dimensions and `scale`. It also includes `visible`, `focused`, `enabled`, `minimized`, `maximized`, `closed`, `secondary`, `secondaryHwnd`, `secondaryTitle`, `modal`, `modalHwnd`, `text`, `clicks` and `shortcuts`. A destroyed window has handle zero. Await the desired state after a native transition. Test input stays inside the fixture renderer, with no system keyboard, pointer or clipboard automation.
