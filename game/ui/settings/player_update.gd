extends RefCounted
## The Linux player owns downloads, builds and installation across restarts.

const RESTART := 75
const Release := preload("res://runtime/release_version.gd")

signal changed

var revision := OS.get_environment("PUFFIN_BUILD_REVISION")
var target := ""
var state := "error" if OS.get_environment("PUFFIN_UPDATE_RECOVERED") == "1" else ""
var problem := "The update could not start. Puffin Bay reopened the previous version." if state == "error" else ""
var _script := OS.get_environment("PUFFIN_UPDATE_SCRIPT")
var _child := {}
var _output := ""
var _finished := false


func supported() -> bool:
    return OS.get_name() == "Linux" and revision.length() == 40 and FileAccess.file_exists(_script)


func version(commit := "") -> String:
    if not commit.is_empty(): return commit.left(7) + "/dev"
    var build := revision.left(7) if not revision.is_empty() else "local"
    return "%s · %s/dev" % [Release.current(), build]


func working() -> bool:
    return not _child.is_empty()


func check() -> void:
    if working() or not supported(): return
    target = ""
    _start("check", [revision], "checking")


func prepare(method: String) -> void:
    if working() or target.is_empty() or state == "ready": return
    _start(method, [revision,target], "downloading")


func _start(action: String, args: PackedStringArray, phase: String) -> void:
    problem = ""
    _output = ""
    _finished = false
    _child = OS.execute_with_pipe("/usr/bin/python3", PackedStringArray(["-I",_script,action]) + args, false)
    state = phase if working() else "error"
    if not working(): problem = L10n.text("Couldn’t start the Puffin Bay updater.")
    changed.emit()


func poll() -> void:
    if not working(): return
    _child.stderr.get_buffer(4096)
    _output += _child.stdio.get_buffer(4096).get_string_from_utf8()
    var running := OS.is_process_running(_child.pid)
    var line := _output.find("\n")
    var updated := false
    while line >= 0:
        var result: Variant = JSON.parse_string(_output.left(line))
        _output = _output.substr(line + 1)
        line = _output.find("\n")
        if result is Dictionary and result.get("state") is String:
            state = result.state
            target = result.get("revision",target)
            problem = result.get("message","")
            _finished = state in ["current","available","ready","error"]
            updated = true
    if not running:
        OS.get_process_exit_code(_child.pid)
        _child.clear()
        if not _finished:
            state = "error"
            problem = L10n.text("The updater stopped before completing. Check the player log.")
        updated = true
    if updated: changed.emit()
