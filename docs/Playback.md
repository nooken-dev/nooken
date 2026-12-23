# Movies and music in Puffin Bay

Bring a local video or audio file into the island. Hold the tape or record and use a **TV** or **stereo**. You can also open **Now playing** and choose **Browse** on a placed player. The island includes a short film and a record for trying both.

**Up next** opens the collection while your movie or record keeps playing. Search by title or location, switch to **Pockets**, or browse items in the world, cases and USB drives. A yellow play button loads that recording immediately. **Queue** reserves it in its current location. You can move an item to the front, remove it or clear the queue.

## Share an app window on a Conference TV

In the Linux or WSL player, open the app you want to show. Click a **Conference TV**, choose **Share screen**, and select the app's window. Close the panel to see the live picture in the room. Click the TV again to stop sharing or choose a different window. Closing or minimizing the app, switching away from its workspace, or leaving the room ends the share. The game keeps the share in memory for the current session.

### Steps and keyboard sounds

Choose **Settings → Audio → Footsteps & typing**. **Sound effects** controls the overall level for both sounds. Footsteps and typing each have their own trim. Try the grass, boards and snow buttons. Walking sounds follow the ground underfoot, including rugs, bridges and the shelter of roofs.

![Steps and keys with Maple selected in Seaside Studio](evidence/native/typing_switches.png)

Choose a switch to hear four taps and use it at the current desk. You can also reach this from a physical keyboard’s **Key sounds** button. **Off** is the default. Felt sounds padded, Maple has a deeper knock, Porcelain gives a bright click, and Ink has a typewriter sound.

The code editor sends an anonymous tap while you type in an editable view. Sounds play locally. The sound feature does not receive key identities, typed characters or code. It stays quiet in websites, dialogs, terminals and chat. An audible website or local movie pauses the taps. Desk shortcuts used on the island can use the same switch.

### Bring a song into the world

- **Take record** puts a real Ogg Vorbis file in Pockets. Hold it and use a stereo, place it on a shelf or store it on a USB drive. The welcome record already contains *Tidepool*.
- **Print cover** makes a 512 × 512 PNG. Try the photo stand near the TV or make a gallery with wall frames. You can also use a print as a browser start-page background.
- **Find record** and **Find cover** open the existing item wherever you put it. If you archived it, the button opens its archive card.

The soundtrack ships with the game and plays offline. Listen to the [77-second sampler](evidence/native/Cove-Radio.mp3) or inspect the [audio workshop](../scripts/audio/README.md).

## Frame a moving picture

Choose **Builder → Media → Wall cinema** and aim at a solid wall. It fits a single wall panel, including the back face of a freestanding panel. Leave the screen uncovered by tall furniture. An empty frame shows a different landscape for each finish.

Hold a photograph or tape and click the frame. A photo displays on the wall. A tape opens the video player and sends the same frames to the wall and the floating window. Return to the island to watch the screen in the room. Swapping in a photo returns the tape to Pockets and closes its floating player. Only recordings enter the playback queue.

## Take a still from a movie

In the focused movie player, click the camera or press **Ctrl + Shift + X**. The tape pauses and you can [crop the picture](Browser.md#take-a-page-photo). Choose **Save to Pockets** to keep the print in a frame or a case, or choose **Pin to board** to add the same print to your research. **Esc** cancels the preview. Press **Space** to play again.

![Cropping a film still from the welcome tape](evidence/native/movie_still.png)

This uses the frame currently playing on the TV, including any visible captions and letterboxing. The player controls stay out of the picture. It keeps the displayed resolution, up to 1920 × 1080. The original movie stays in the TV.

## How the physical player works

- Each device remembers its own queue and recent recordings. One device can play at a time. Focusing the video, watching it on the TV and using the floating player share one playback position.
- Loading a new recording moves the old one to pockets in the same island transaction. The incoming item leaves its previous spot. Grouped files and media in another TV or stereo are excluded.
- A queued item stays where it is until its turn. Moving that item to a different slot, surface or position cancels the reservation. **Eject** moves the current recording to pockets and stops the player. Taking a player into pockets stops playback as well.
- **Repeat** loops the current recording. Turn it off to continue through the queue. **Previous** returns to the last recording and keeps the interrupted one at the front of the queue.
- **Float** opens an always-on-top video window. Closing that window leaves the movie on the TV. **Listen while working** returns to the world while the stereo plays. **Phone → Controls → Now playing** brings the active player back.

## Playback controls

Use the volume slider or scroll over the picture. The mute toggle restores the last audible volume. The speed button opens settings with seven rates from 0.5× to 2×. Movies and records remember their speeds separately. **Remember my place** saves progress with each island recording. Finished media and positions within 1.25 seconds of either end start fresh. When disabled, stored timestamps are ignored and progress updates stop.

Hover the timeline for a time and chapter preview. Drag to choose a point and release to seek. In the focused player, controls hide during uninterrupted viewing. Move the pointer to bring them back or double-click the picture to pin them. The settings sheet leaves the entire picture and the transport controls visible.

| Key | Action |
| --- | --- |
| Space or K | Pause, play or replay |
| J / L or ← / → | Go back or forward ten seconds |
| Home / End | Jump to the beginning or the last second |
| 0–9 | Jump to 0%, 10% and so on up to 90% |
| ↑ / ↓ | Adjust volume by five points |
| M | Mute or restore volume |
| [ / ] or comma / period | Cycle playback speeds |
| R | Toggle repeat |
| B / N | Previous or next. Without a previous item, B rewinds. Without a next item, N opens the collection |
| Q | Open the collection or dismiss an open sheet |
| C | Toggle the last chosen captions or open caption options |
| P | Move a movie between the main player and floating window |
| Ctrl + Shift + X | Pause and crop the displayed frame in the main player |
| F | Pin or unpin the controls, or return a floating movie to the main player |
| Esc | Dismiss a sheet, close the floating view or leave the player |

These shortcuts work while the player has focus. Typing in a collection search uses the search field. In the small window, opening a collection or caption sheet brings the full player forward.

## Audio, captions and chapters

Use **CC** on a movie or the audio button on a record. Available choices depend on the recording. Choose an embedded audio or subtitle track, or jump to a named chapter. For separate captions, bring a UTF-8 `.srt` or `.vtt` file of up to 4 MiB into the island. Select it under **Captions → From your collection**. The caption file stays in place. The player never searches neighbouring folders for subtitles.

Adjust timing in quarter-second steps up to ten seconds earlier or later, or choose **Reset**. The recording remembers the active soundtrack, captions and timing. **Larger captions** applies across movies. Image-based subtitles and embedded styling can limit text resizing or repositioning. The player uses the [mpv playback engine](https://mpv.io/manual/stable/) installed by GameOS setup. Unsupported or damaged recordings can still be ejected.

## Implementation and checks

The Rust bridge accepts island asset IDs. `platform/bridge/src/media.rs` runs the decoder worker and rejects stale status or frames after a recording changes. `media/mpv.rs` handles the native API. `media/tests.rs` exercises local fixtures, including two caption files with the same name.

`game/runtime/playback.gd` coordinates views and stores settings. Its private `media` directory holds queue transactions in `deck.gd`, the main transport in `controls.gd`, the collection and track sheets in `panels.gd`, shared controls in `widgets.gd`, the animated turntable in `record.gd` and the native floating window in `picture.gd`.

With the bridge built, the pinned media runtime installed and FFmpeg on PATH, run the following checks from the repository root. Use the configured Godot console executable for `godot`. The Godot checks require a graphics device. They use isolated island profiles, Godot's Dummy sound driver and mpv's null audio output.

```powershell
cargo test --manifest-path platform/bridge/Cargo.toml media::tests -- --include-ignored --test-threads=1
godot --path game --audio-driver Dummy --resolution 1000x654 --script res://qa/playback_test.gd
godot --path game --audio-driver Dummy --resolution 1600x960 --script res://qa/playback_test.gd
godot --path game --audio-driver Dummy --script res://qa/media_test.gd
```

The playback suite generates a silent movie with FFmpeg and writes captures under `target/playback/captures`.

