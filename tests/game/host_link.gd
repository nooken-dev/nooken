extends SceneTree
## Exercise the real WSL pipes without a GPU, app credentials or a player save.
func _initialize():
    call_deferred("exercise")

func inbox_round_trip(db, qa: String) -> bool:
    if not db.native.has_method("open_inbox") or not db.native.open_inbox(): return false
    var runtime := qa.path_join("runtime")
    var sessions := DirAccess.get_directories_at(runtime)
    if sessions.size()!=1 or not sessions[0].begins_with("puffin-mcp-"): return false
    var dir := runtime.path_join(sessions[0])
    var path := dir.path_join("abc1234567890abc1234567890abc123")
    var f := FileAccess.open(path+".req",FileAccess.WRITE)
    if not f: return false
    f.store_string(JSON.stringify({"expiry":Time.get_unix_time_from_system()+3, "name":"puffin_scene","arguments":{}}))
    f.close()
    var request = db.native.take_request()
    if not request is Dictionary or request.get("name")!="puffin_scene": return false
    db.native.send_result({"player":[1,2]})
    var result = JSON.parse_string(FileAccess.get_file_as_string(path+".res"))
    db.native.close_inbox()
    return result is Dictionary and result.get("player",[]).size()==2 and not DirAccess.dir_exists_absolute(dir)

func exercise():
    var qa := OS.get_environment("PUFFIN_WAYLAND_QA").replace("\\","/")
    var directory := qa.path_join("island")
    if not OS.is_debug_build() or not ClassDB.class_exists("PuffinLink") or not qa.is_absolute_path() or DirAccess.dir_exists_absolute(directory):
        printerr("Use scripts/launch/linux.sh --high-refresh --test-link with a new temporary directory.")
        quit(2)
        return
    var db = preload("res://runtime/state.gd").new()
    var problem: String = db.setup(directory)
    if problem:
        printerr("FAIL ",problem)
        quit(1)
        return
    var ready: bool = FileAccess.file_exists(directory.path_join("island.json")) and db.objects.has("pocket_usb")
    var project: String = db.project().path
    var linux_path := project.begins_with("//wsl.localhost/") and project.ends_with("/Studio")
    var locked: String = preload("res://runtime/state.gd").new().setup(directory)
    var text := "Binary path · 🌱\n/home/keep/text C:/do/not/translate.txt"
    var note := {"message":text,"path":directory}
    var saved: bool = db.persist("journal",note) and db.prefs("journal") == note
    var p := Vector2(.16,10.6)
    var ok := true
    var samples := PackedInt64Array()
    for i in 500:
        var t := Time.get_ticks_usec()
        var result: Vector2 = db.native.walk("bay",p,Vector2(.04,0),.315)
        samples.append(Time.get_ticks_usec()-t)
        if result.distance_to(p+Vector2(.04,0)) > .001: ok = false
    samples.sort()
    print("WSL round trip µs median ", samples[249], " p95 ", samples[474], " p99 ", samples[494], " max ", samples[-1])
    print("WSL setup ",ready," Linux paths ",linux_path," lock ",locked.contains("already open")," persist ",saved," motion ",ok)
    var mcp := inbox_round_trip(db,qa)
    print("WSL private agent mailbox ",mcp)
    var rejected: Dictionary = JSON.parse_string(db.native.start("import",JSON.stringify({"path":"//unavailable/drive/doc.txt"})))
    var alias := "//wsl$/"+OS.get_environment("PUFFIN_DISTRO").to_upper()+"/home/test/File.txt"
    var paths: bool = rejected.has("error") and db.native._linux(alias)=="/home/test/File.txt" and db.native._linux("D:\\x\\y")=="/mnt/d/x/y"
    db.settings.vsync = false
    var sync: bool = db.has_method("vsync_enabled") and db.vsync_enabled()
    if sync:
        db.store_vsync(false)
        sync = not db.vsync_enabled() and db.settings.has("host_vsync")
        db.store_vsync(true)
        sync = sync and db.vsync_enabled() and not db.settings.vsync
    print("WSL filesystem boundaries ",paths," separate VSync ",sync)
    db = null
    var reopened = preload("res://runtime/state.gd").new()
    var unlocked: bool = reopened.setup(directory).is_empty() and reopened.prefs("journal") == note
    print("WSL immediate reopen ",unlocked)
    quit(0 if paths and sync and unlocked and mcp and ready and linux_path and saved and ok and locked.contains("already open") else 1)
