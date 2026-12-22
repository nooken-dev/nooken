extends RefCounted
## Published names for animation clips embedded in playable character GLBs.

const LOOPS := [&"idle", &"walk", &"run", &"carry", &"carry_walk", &"carry_run",
    &"sit", &"work", &"phone", &"inspect_wrist", &"wave", &"joy", &"thinking", &"sleepy"]
const SHOTS := [&"sit_down", &"stand_up", &"pickup", &"stow", &"tap", &"place", &"move",
    &"hang", &"build", &"message", &"greet", &"travel"]
const SEATED_LOOPS := [&"phone_sit", &"wave_sit", &"joy_sit", &"thinking_sit", &"sleepy_sit"]
const REQUIRED := LOOPS + SHOTS
const ALLOWED := REQUIRED + SEATED_LOOPS
