# Player gestures

Call `stage.player.gesture(name, world_point)` once after the action succeeds. Pass the prop's center in world space. The optional point defaults to `Vector3.INF`. Calling the method never moves the player, schedules a job or changes a saved item.

| Name | When to send it | Visible motion |
|---|---|---|
| `place` | A drop or insertion succeeds | Both hands extend and open out of the release. |
| `move` | An existing prop changes position | The player sweeps both hands toward its new location. |
| `hang` | A picture or other wall fitting is mounted | A two-handed lift and a small leveling adjustment follow the player's gaze. |
| `build` | A wall or structure is added | Two quick alternating shoulder and wrist presses mark the placement. For a stroke, send the nearest section once. |
| `message` | A delivery arrives | A quick head lift, hand to the strap and smile. Omit the point. Multiple events during an active gesture are ignored. |
| `greet` | The player speaks to a resident | Aim at the resident's position plus 0.95 m in Y. A smile replaces the wave when reaching for a phone or holding something. |

Spatial requests farther than 3.4 m horizontally are ignored. Walking away, changing the foreground action, taking a seat and starting a portrait pose never wait for a gesture. At a wall, contact data from the rig limits torso movement and reach. The player only indicates a distant or high target. The arms do not stretch to meet it.

## Regression check

Use an imported Godot 4.8 project with the game's existing models. From the repository root with Godot on PATH, run the following command in PowerShell.

```powershell
godot --headless --audio-driver Dummy --path island --script "$PWD/tools/people/gestures/check.gd"
```

The test exercises the player rig and a synthetic partition in memory. It checks the distinct hand paths, interruption speed, priority of existing tasks, stationary contact, brim and hand clearance, and footfall timing at 30, 60 and 144 Hz. It creates no player profile and starts no services.
