# Wildlife

Stage owns one instance of ecology.gd. Call setup(stage) after weather.setup and relight(night) after each daylight change. The script listens to regenerated for new layouts and room changes. It reads the optional boolean settings.wildlife and the active quality, day and weather. Birds and butterflies rest at night. Butterflies stay hidden in rain and snow, and the sandpipers stay sheltered in rain. Full-screen work views, building and indoor areas hide the wildlife layer.

The hand-shaped Blender source makes a single indexed mesh for each animal. The sandpiper shader animates its crest, gaze, eyelids, beak, feet and folded primaries. Its shoreline patrol uses the same triangular surface as the player. A visitor can land beside a seat after about five seconds, or beside a motionless player after a longer pause. A spatial index rejects approaches obstructed by rotated walls, structures, tree crowns and nearby walkers. A change to the layout checks the route again. The visitor uses the existing bird cue and Ambience level.

Flower beds attract butterflies only where the flight envelope is clear. The fish are translucent world-space silhouettes following the same swell as the opaque water. Their grouped paths avoid the reef, pier and moorings. All fish use one instanced surface, with fewer instances at lower quality.

## Regenerate and exercise

From the project root in PowerShell, use an isolated Blender process and a copied Godot project with its Rust bridge.

```powershell
& 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe' --background --factory-startup --disable-autoexec --python-exit-code 1 --python scripts/ecology/bake.py --
$godot = "$env:LOCALAPPDATA/GameOSTools/Godot_v4.8-stable_win64_console.exe"
$test = 'target/ecology/island'
New-Item -ItemType Directory -Path $test -Force | Out-Null
robocopy island $test /E /R:2 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -gt 7) { throw "Copy failed" }
& $godot --path $test --headless --import
& $godot --path $test --position 4300,200 --audio-driver Dummy --resolution 1248x748 --script res://qa/ecology_test.gd -- gallery
```

The test creates its own profile and captures under target/ecology. It exercises real Rust-validated furniture placement and undo, a visitor arrival and exit, rotated-wall and roof obstruction, flower movement, roosting, weather, rooms and quality changes. The CPU time in its log measures only the wildlife update loop.
