# Puffin Bay sound workshop

The original footsteps, wind, shore, night, musical UI cues and *Tidepool* were synthesized from instruments, noise and envelopes in this directory. The stereo track `tidepool.ogg` runs for 80 seconds. Its 32-bar score, plucked strings, bass, brushes and melodic parts live in `tidepool.py`.

## Rendering

Use Python 3.13 with the dependencies in `requirements.txt`. From the repository root, run

```powershell
uv venv --python 3.13 target/audio/env
uv pip install --python target/audio/env/Scripts/python.exe -r scripts/audio/requirements.txt
& target/audio/env/Scripts/python.exe -B scripts/audio/render.py
```

The generator renders to `target/audio/render`, decodes the Vorbis files, checks true peaks, integrated loudness and loop transitions, then copies the verified files to `game/audio`. Pass `--verify-only` to inspect an existing render without replacing the game files.

## Local recording sessions

The other twelve pieces were generated locally in Unsloth Studio with Stable Audio 3 Medium Q8_0, instrumental mode, eight inference steps and fixed seeds. The wave wash and glass chimes use Stable Audio 3 Small SFX Q8_0. The short physical sounds and 3D printer use MOSS SoundEffect v2 Q8_0. Several cues layer two or three takes. The 13 illustrations are drawn by the [sleeve renderer](../record_art/README.md). No model, service, studio credentials or internet connection is required at runtime.

[takes.json](takes.json) identifies the selected recordings with their prompts, durations, seeds, options and final measurements. The original generated WAVs stay in local Studio history. Export those takes with the keys under `inputs` as filenames, each with a `.wav` extension, and put the corresponding generation request beside each as `<key>-params.json`. [press.py](press.py) has the cue edits, pitch shifts, fades, loudness matching and post-encode checks. It uses the same Python environment as the synthesizer. The sampler also needs FFmpeg on PATH.

```powershell
& target/audio/env/Scripts/python.exe -B scripts/audio/press.py
& target/audio/env/Scripts/python.exe -B scripts/audio/press.py --press target/godot/audio
& target/audio/env/Scripts/python.exe -B scripts/audio/sampler.py
```

The first command verifies the checked-in masters. The second regenerates the Ogg files and measurements when the original recordings are available. The third makes a short listening copy. Model updates and different inference backends can affect newly generated takes.

## Footsteps, switches and greetings

[touch.json](touch.json) lists the separate local MOSS takes for the second session. [touch.py](touch.py) cuts and layers them into 58 short sounds. Each of nine walking surfaces and four keyboards has four variations. The two residents have three greetings each. The game avoids consecutive repeats and changes pitch slightly between taps. To verify the masters or regenerate from the original takes, run

```powershell
& target/audio/env/Scripts/python.exe -B scripts/audio/touch.py
& target/audio/env/Scripts/python.exe -B scripts/audio/touch.py --press target/godot/audio
```

The active footstep bank lives under `game/audio/touch`. The synthesized steps in the first renderer are retained as part of its original score.

## Runtime

Attach `res://audio/sound.gd` to a Node and call `setup()`. The mix uses linear gains from 0 through 1. `set_mix(effects, ambience)` controls island sound. The Phone plugin owns the Cove Radio player. New profiles use 42% radio gain. Work apps pause it unless allowed for the current corner. Browser audio and the local media player have independent priority signals. Use `set_coast(value)` and `set_night(value)` to crossfade between wind, surf and insects. Footfalls follow the painted surface, including dry dirt, boardwalks, rugs, shallow water, snow and wet paving. [deck.gd](../../plugins/phone/godot/deck.gd) parses the original Ogg files off the render thread and fades between two players. Keep the songs as raw files in the export preset. The player and physical record use the same data. `Tidepool.bin` holds the welcome record.

## Room and island sound

The listener follows the player. Nearby water, active printer motors and chimes use three short-lived stereo buses. The camera's right axis determines which ear hears a source more clearly. Several sources of one kind share a weighted direction and a bounded gain. Changes interpolate to avoid abrupt left and right jumps. The broad sea bed, weather, music and interface sounds keep their original stereo image. **Settings → Directional sound** disables this additional panning.

## Verification

Run the mix check in an imported Godot 4.8 project with the Dummy output driver. The test captures the engine's stereo mix in memory.

```powershell
godot --headless --audio-driver Dummy --path game --script ../scripts/audio/check.gd
```

