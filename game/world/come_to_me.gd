extends RefCounted
## "Come and find me": which agent moments bring a worker to the player.
## Stored in the profile as settings.come_to_me = {question, finishes, fails, starts};
## defaults and file overrides live in [preferences.agents.come_to_me] in game.toml.
const Config := preload("res://config/game_config.gd")
const SECTION := "preferences.agents.come_to_me"
const KEY := "come_to_me"
const DEFAULTS := {"question": true, "finishes": false, "fails": true, "starts": false}
const LABELS := {
    "question": ["Has a question", "Walks over and waits until you answer."],
    "finishes": ["Finishes", "Brings the result to review, then heads off once you have read it."],
    "fails": ["Fails", "Comes to show what went wrong. It stays until you dismiss it or work resumes."],
    "starts": ["Starts", "Stops by briefly when it picks up a task."],
}


static func read(settings: Dictionary) -> Dictionary:
    var saved: Variant = settings.get(KEY, {})
    var stored: Dictionary = saved if saved is Dictionary else {}
    var result := {}
    for key: String in DEFAULTS:
        result[key] = bool(Config.preferred(stored, SECTION, key, DEFAULTS[key]))
    return result


static func managed(key: String) -> bool:
    return Config.prefers_file(SECTION, key)


static func store(settings: Dictionary, key: String, on: bool) -> bool:
    var saved: Variant = settings.get(KEY, {})
    var stored: Dictionary = saved.duplicate() if saved is Dictionary else {}
    stored[key] = on
    settings[KEY] = stored
    return read(settings)[key]
