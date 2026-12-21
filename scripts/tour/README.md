# A morning in Puffin Bay

[Watch the recording](../../docs/evidence/native/A-morning-in-Puffin-Bay.mp4)

This continuous 57-second tour begins on the path by the TV. It follows a walk, a photograph swap, the new Field Notes house and its shelves, then the radio. The computer, work folder, picture and video are part of a disposable island. The cursor is drawn into the render using the same positions as the input events.

Run `scripts/launch/windows/Setup.cmd --dev` first. FFmpeg must be on PATH.

```powershell
node scripts/tour/record.mjs --stills
node scripts/tour/record.mjs
```

The first command tests the interactions and writes small review stills under `target/godot/tour`. The second uses Godot Movie Maker to capture the viewport and stereo mix at a fixed 60 frames per second. It never captures the Windows desktop or microphone. Movie Maker cannot show native WebView2 child windows. For real browsing and editor captures see the [browser guide](../../docs/Browser.md).

The script trims setup and shutdown, applies short fades at either end, adjusts loudness for video and encodes H.264 and AAC. A failing interaction stops publication of a new recording. To repeat just the encode from the same verified AVI and log, run `node scripts/tour/record.mjs --encode-only`. The recording speed is independent of real-time rendering performance.

