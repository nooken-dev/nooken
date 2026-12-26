# Wall cinema

The display fits one wall panel in Landside. It faces local +Z. The bounds start at `(-0.870, 0, -0.048)` and end at `(0.870, 1.100, 0.048)` in metres. The centered depth follows `wall_frame`. With the origin 0.131 m from the middle of a wall, the brackets clear the wall face by 3 mm. The screen measures 1.568 × 0.882 m.

```gdscript
const Cinema := preload("res://features/cinema/kit.gd")
var unit := Cinema.make(style)
Props.screen(unit, video_texture, true)
Props.screen(unit, null)
```

The second call restores the print. A single frame mesh, a single finish per style, and a shared print quad per style keep extra displays inexpensive. Playback changes only the material override of the unit's direct `Screen` child. No player, timer or script runs on each display.

| Style | Finish | Original print |
| --- | --- | --- |
| 0 | Honey oak and teal | Cove |
| 1 | Coral lacquer and copper | Regatta |
| 2 | Navy and champagne | Beacon |
| 3 | Bleached ash and rose | Blossom |
| 4 | Blue oak and nickel | Stillwater |
| 5 | Amber and moss | Harvest |

## Rebuild and review

Run the following in PowerShell at the repository root on a Windows development machine with the current debug bridge installed. The copy keeps Blender output, Godot import caches, the bridge DLL and the silent movie fixture isolated. The shipped game needs only the assets in `game/features/cinema`.

```powershell
$repo = (Get-Location).Path
$test = Join-Path $repo 'target/cinema/island'
$bin = "$env:LOCALAPPDATA/GameOSTools/Godot_v4.8-stable_win64_console.exe"
$blender = 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe'
$paint = Join-Path $repo 'scripts/cinema/paint.gd'
$check = Join-Path $repo 'scripts/cinema/check.gd'
robocopy game $test /E /R:2 /W:1 /XD "$repo/game/.godot/editor"
if ($LASTEXITCODE -gt 7) { throw 'Project copy failed' }
& $blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python scripts/art/export_props.py -- --check frame
& $bin --path $test --headless --script $paint
& $bin --path $test --headless --import
& $bin --path $test --headless --script $check
& $bin --path $test --position 4300,200 --resolution 1600x960 --audio-driver Dummy --script $check -- gallery movie
```

Edit [frame.blend](../../assets/studio/frame.blend) and use the [studio exporter](../../assets/studio/README.md) before making the test copy. The Blender check compares a fresh export to the shipped frame. `carve.py` records the earlier construction. `paint.gd` draws the six prints as deterministic vector landscapes at three times the output resolution and filters them to 640 × 360. Retain the PNG import settings for lossless mipmaps when copying rebuilt assets back.

The headless pass checks detached construction, clearances on both wall faces, 510 aperture sight lines, stock video binding, photo aspect ratio, instance isolation, transparency and return to idle. The native pass also checks rendered differences and artwork memory. `gallery` saves shots in `target/cinema`. The optional `movie` check imports the bundled H.264 island tour into `target/cinema/proof`, decodes it through the local Rust bridge with audio disabled, changes from 360p to 1080p and restores the artwork after ejection. It requires the game's libmpv runtime and uses no accounts or network services.
