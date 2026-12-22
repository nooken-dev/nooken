extends RefCounted
## Bridges setup and the plugin host while the island is still opening.

const FILE := "setup-plugins.json"
const Platform := preload("res://desktop/platform.gd")


static func path(profile: String) -> String:
    return Platform.host_path(profile).path_join(FILE)


static func read(profile: String) -> Dictionary:
    var file := path(profile)
    if not FileAccess.file_exists(file): return {}
    var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
    return data if data is Dictionary else {}


static func save(profile: String, choices: Dictionary) -> bool:
    var file := path(profile)
    var staged := "%s.%d" % [file, OS.get_process_id()]
    if DirAccess.make_dir_recursive_absolute(file.get_base_dir()) != OK: return false
    var stream := FileAccess.open(staged, FileAccess.WRITE)
    if not stream: return false
    stream.store_string(JSON.stringify(choices))
    var written := stream.get_error() == OK
    stream.close()
    if written and DirAccess.rename_absolute(staged, file) == OK: return true
    DirAccess.remove_absolute(staged)
    return false
