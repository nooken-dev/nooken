# Wildlife

Stage owns one instance of ecology.gd. Call setup(stage) after weather.setup and relight(night) after each daylight change. The script listens to regenerated for new layouts and room changes. It reads the optional boolean settings.wildlife and the active quality, day and weather. Birds and butterflies rest at night. Butterflies stay hidden in rain and snow, and the sandpipers stay sheltered in rain. Full-screen work views, building and indoor areas hide the wildlife layer.

The hand-shaped Blender source makes a single indexed mesh for each animal. The sandpiper shader animates its crest, gaze, eyelids, beak, feet and folded primaries. Its shoreline patrol uses the same triangular surface as the player. A visitor can land beside a seat after about five seconds, or beside a motionless player after a longer pause. A spatial index rejects approaches obstructed by rotated walls, structures, tree crowns and nearby walkers. A change to the layout checks the route again. The visitor uses the existing bird cue and Ambience level.

Flower beds attract butterflies only where the flight envelope is clear. The fish are translucent world-space silhouettes following the same swell as the opaque water. Their grouped paths avoid the reef, pier and moorings. All fish use one instanced surface, with fewer instances at lower quality.

The meadow insects use one instanced mesh per species and share a contact shadow batch. Hoverflies circle separate blooms. Ants follow short curved trails in pairs or trios, with one forager carrying a folded leaf. Crickets and ladybirds each get their own patch. Habitat checks the full reach of each route against scenery and painted tiles when the island changes. A patch keeps its colour variations and timing as the player walks between sites.

Crickets take higher, faster leaps away from an approaching player. Each checks the route for other patches, props and water before jumping, then remembers safe landings until the way home is clear. Set `world.wildlife.cricket_flee_radius` in metres to change the reaction distance. The default is 1.55 and zero keeps only the small idle hops.

Edit the six species in the [character workshop](../../assets/characters/README.md). The legacy scripts [bake.py](bake.py) and [insects.py](insects.py) recreate earlier geometry and would overwrite the current mesh edits. The shader reads paint and joint numbers from the two UV coordinates. Instance RGB tints the shell. Alpha controls the cricket's kick or the ant's leaf. Append only the species names you want to export after the final `--` below.

## Regenerate and exercise

From the project root in PowerShell, use an isolated Blender process and a copied Godot project with its Rust bridge.

```powershell
& 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe' --background --factory-startup --disable-autoexec --python-exit-code 1 --python assets/characters/export.py -- ant cricket ladybird hoverfly fritillary sanderling
$godot = "$env:LOCALAPPDATA/GameOSTools/Godot_v4.8-stable_win64_console.exe"
$test = 'target/ecology/game'
New-Item -ItemType Directory -Path $test -Force | Out-Null
robocopy game $test /E /XD .godot qa /XF game.local.toml /R:2 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -gt 7) { throw "Copy failed" }
robocopy tests/game "$test/qa" /E /R:2 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -gt 7) { throw "Copy failed" }
& $godot --path $test --headless --import
& $godot --path $test --position 4300,200 --audio-driver Dummy --resolution 1248x748 --script res://qa/ecology_test.gd -- gallery
```

The test creates its own profile and captures under target/ecology. It exercises real Rust-validated furniture placement and undo, a visitor arrival and exit, rotated-wall and roof obstruction, flower movement, roosting, weather, rooms and quality changes. Windowed runs also read back 20 seconds of insect motion to check spacing and jumps. The gallery includes walking views and a close-up of each species. The CPU time in its log measures only the wildlife update loop.
