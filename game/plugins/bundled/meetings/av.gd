extends Node
## A meeting TV borrows a Wayland texture or the island's one local decoder.
## Neither the window binding nor a tape's position belongs in the save.
signal changed(tv_id: String)

const Apps = preload("res://desktop/linux_apps.gd")
const Feeds = preload("res://desktop/feeds.gd")
const VIDEO_SIZE := Vector2i(1280, 720)

var _game
var _windows := {}
var _tv := ""
var _tape := ""
var _asset := ""
var _holder := ""
var _frame: Texture2D
var _paused := false
var _focus := false
var _poll := 0.


func setup(game) -> void:
    _game = game
    set_process(false)


func _placed(id: String, require_visible := false) -> bool:
    var item: Dictionary = _game.db.objects.get(id, {})
    var prop = _game.stage.nodes.get(id)
    if item.get("kind") != "meeting_tv" or item.get("holder") or not is_instance_valid(prop):
        return false
    # Camera cutaways can temporarily hide an otherwise valid screen.
    return prop.is_visible_in_tree() if require_visible else prop.is_inside_tree()


func _live(slot: int) -> Dictionary:
    var feeds = _game.feeds
    if not feeds.nested or not feeds.running or not _game.monitors.assigned(slot):
        return {}
    var info: Dictionary = feeds.info(slot)
    if info.get("state") != "live" or info.get("minimized", false) or not info.get("token"):
        return {}
    return info


func windows() -> Array:
    var result := []
    for slot: int in _game.feeds.clients:
        var info := _live(slot)
        if not info or not _game.feeds.texture(slot):
            continue
        # Match puffin_workspace. Window titles and native handles stay local.
        var label := Apps.display_name(info.kind)
        result.append({"id":str(info.token).sha256_text().left(24),
            "name":"%s · Screen %d" % [label, slot + 1], "screen":slot + 1})
    return result


func bind_window(tv_id: String, window: String) -> String:
    if not _placed(tv_id, true):
        return L10n.text("Choose a meeting TV in this room.")
    for row in windows():
        if row.id != window:
            continue
        var slot: int = row.screen - 1
        if _tv == tv_id:
            _release_video()
        _windows[tv_id] = {"slot":slot, "token":_game.feeds.info(slot).token,
            "frame":_live_frame(slot)}
        set_process(true)
        changed.emit(tv_id)
        return ""
    return L10n.text("Choose an open app on the current workspace.")


func _live_frame(slot: int) -> Texture2D:
    # Never include the private window in a saved island photograph.
    if _game.mode == "camera" or _game.work_focus.active:
        return null
    return _game.feeds.texture(slot)


func play_video(tv_id: String, item: Dictionary) -> String:
    if not _placed(tv_id, true):
        return L10n.text("Choose a meeting TV in this room.")
    var saved: Dictionary = _game.db.objects.get(item.get("id", ""), {})
    if saved.get("kind") != "tape" or not saved.get("asset") or saved.asset != item.get("asset"):
        return L10n.text("Choose a saved video.")
    var media = _game.modules.media
    if media.device or (_tv and _tv != tv_id):
        return L10n.text("Stop playback on the other TV or stereo first.")
    # Opening validates the asset in the island store before switching files.
    var request := {"asset":saved.asset, "quality":"normal", "volume":media.gain,
        "silent":not _game.qa_path.is_empty(), "paused":_game.work_focus.active}
    var reply: Dictionary = media.native("open", JSON.stringify(request))
    if reply.get("state") not in ["loading", "ready"]:
        return reply.get("error", L10n.text("This video could not be opened."))
    _windows.erase(tv_id)
    _tv = tv_id
    _tape = saved.id
    _asset = saved.asset
    _holder = saved.holder
    _frame = null
    _paused = false
    _focus = _game.work_focus.active
    _poll = 0.
    _game.sound.set_playback("file", true)
    set_process(true)
    changed.emit(tv_id)
    return ""


func source(tv_id: String) -> String:
    if _windows.has(tv_id):
        return "window"
    return "video" if _tv and _tv == tv_id else ""


func video(tv_id: String) -> String:
    return _tape if tv_id == _tv else ""


func paused(tv_id: String) -> bool:
    return _tv and _tv == tv_id and (_paused or _focus)


func playing(tv_id: String) -> bool:
    return _windows.has(tv_id) or (_tv and _tv == tv_id and not paused(tv_id))


func texture(tv_id: String) -> Texture2D:
    if _windows.has(tv_id):
        var binding: Dictionary = _windows[tv_id]
        if _live(binding.slot).get("token") == binding.token:
            return _live_frame(binding.slot)
        return null
    return _frame if tv_id == _tv else null


func toggle_pause(tv_id: String) -> void:
    if not _tv or _tv != tv_id or _game.modules.media.device:
        return
    _paused = not _paused
    _game.modules.media.native("pause", "yes" if _paused or _focus else "no")
    changed.emit(tv_id)


func _release_video() -> void:
    # A tape inserted into the cinema or a record on the stereo takes over
    # the same decoder. Leave its frames, transport and sound mix alone.
    var media = _game.modules.media
    if is_instance_valid(media) and not media.device:
        media.native("stop")
        _game.sound.set_playback("file", false)
    _tv = ""
    _tape = ""
    _asset = ""
    _holder = ""
    _frame = null


func stop(tv_id: String) -> void:
    if _tv and _tv == tv_id:
        _release_video()
    elif not _windows.erase(tv_id):
        return
    set_process(not _windows.is_empty() or not _tv.is_empty())
    changed.emit(tv_id)


func _process(delta: float) -> void:
    for id: String in _windows.keys():
        var binding: Dictionary = _windows[id]
        if not _placed(id) or _live(binding.slot).get("token") != binding.token:
            stop(id)
            continue
        var frame := _live_frame(binding.slot)
        if frame != binding.frame:
            binding.frame = frame
            changed.emit(id)
    if _tv:
        _update_video(delta)


func _update_video(delta: float) -> void:
    var media = _game.modules.media
    var item: Dictionary = _game.db.objects.get(_tape, {})
    if media.device or not _placed(_tv) or item.get("asset") != _asset or item.get("holder") != _holder:
        stop(_tv)
        return
    if _focus != _game.work_focus.active:
        _focus = _game.work_focus.active
        if not _paused:
            media.native("pause", "yes" if _focus else "no")
    if _focus:
        return
    _poll -= delta
    if _poll <= 0.:
        _poll = .1
        if not _game.sound.file_audio:
            _game.sound.set_playback("file", true)
        var status: Dictionary = media.native("status")
        if status.has("error") or not status.get("video", true):
            stop(_tv)
            _game.toast(L10n.text("This recording could not be played as a video."), "help")
            return
        if status.get("ended", false) or status.get("state") == "idle":
            stop(_tv)
            return
    # The decoder publishes only new frames. Reuse the same GPU texture.
    var bytes: PackedByteArray = _game.db.native.frame()
    if bytes.size() != VIDEO_SIZE.x * VIDEO_SIZE.y * 4:
        return
    var next := Feeds.frame_texture([VIDEO_SIZE, bytes], _frame)
    if next != _frame:
        _frame = next
        changed.emit(_tv)


func shutdown() -> void:
    set_process(false)
    _windows.clear()
    if _tv and is_instance_valid(_game):
        _release_video()


func _exit_tree() -> void:
    shutdown()
