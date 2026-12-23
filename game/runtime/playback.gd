extends Node
## One decoder drives the TV in the scene, the focused player and an optional
## native window. Views can come and go without taking ownership of playback.

const U = preload("res://ui/paint.gd")
const Props = preload("res://world/props.gd")
const Deck = preload("res://runtime/media/deck.gd")
const Controls = preload("res://runtime/media/controls.gd")
const Panels = preload("res://runtime/media/panels.gd")
const Picture = preload("res://runtime/media/picture.gd")
const Config = preload("res://config/game_config.gd")
const RATES = [.5, .75, 1., 1.25, 1.5, 1.75, 2.]

var app
var db
var ui
var stage
var deck
var controls
var panels
var pip_window
var pip_visible := false
var player: Dictionary = {"state":"idle"}
var metadata := {}
var frame: ImageTexture
var frame_count := 0
var device := ""
var source := ""
var is_movie := false
var cinema_focus := true
var idle_since := 0.
var gain := 54.
var _session_gain := 1.
var last_volume := 54.
var rate := 1.
var rates := RATES.duplicate()
var repeat := false
var large_text := false
var resume := true
var _poll := .0
var _since_read := .0
var _remembered := .0
var _prefs_due := .0
var _track_save := .0
var _revision := 0
var _scrub := -1.
var _pending_pause := -1
var _pending_seek := -1.
var _waiting_until := .0
var _advanced := false
var _quality := ""
var _raised := false
var _last_track := 0
var _save_position := false

var photo_zoom := 1.
var photo_at := Vector2.ZERO
var photo_holder: TextureRect
var photo_clip: Control
var photo_moving := false
var _status_interval := .066
var _save_interval := 8.
var _resume_guard := 1.25


func setup(controller):
    app = controller
    db = app.db
    ui = app.ui
    stage = app.stage
    deck = Deck.new(db)
    panels = Panels.new(self)
    controls = Controls.new(self)
    _apply_config()
    Config.watch(self, ["media.playback", "media.controls", "media.picture", "media.photo", "profile"], _apply_config)
    for section in ["positions", "media_tracks"]:
        if not db.journal.get(section) is Dictionary:
            db.journal[section] = {}
    app.pages.merge({"cinema":cinema, "media":now_playing, "photo":photo})
    db.changed.connect(_watch)
    app.screen_change.connect(_change)
    app.applied_settings.connect(_mix)
    app.tick.connect(_update)


func _apply_config() -> void:
    var choices := []
    for value: Variant in Config.array("media.playback", "rates", RATES):
        if (value is int or value is float) and float(value) >= .25 and float(value) <= 3. and float(value) not in choices:
            choices.append(float(value))
        if choices.size() == 16: break
    rates = RATES.duplicate() if choices.is_empty() else choices
    _status_interval = Config.number("media.playback", "status_interval_seconds", .066, .025, .25)
    _save_interval = Config.number("media.playback", "save_interval_seconds", 8., 1., 60.)
    _resume_guard = Config.number("media.playback", "resume_edge_seconds", 1.25, 0., 15.)
    _apply_preferences()
    sync_quality()
    if is_instance_valid(photo_holder):
        _set_photo_zoom(photo_zoom)
    if panels.visible(): panels.refresh()


func _rate_for_source() -> float:
    var stored: float = Config.preferred(db.settings, "media.playback", "tape_rate" if is_movie else "disc_rate", 1.)
    if stored in rates: return stored
    return 1. if 1. in rates else rates.front()


func _apply_preferences() -> void:
    var old_gain := gain
    var old_rate := rate
    var old_repeat := repeat
    var old_text := large_text
    gain = clampf(Config.preferred(db.settings, "media.playback", "volume", 54.), 0., 100.)
    last_volume = clampf(db.settings.get("last_volume", gain if gain else 54.), 1., 100.)
    repeat = Config.preferred(db.settings, "media.playback", "repeat", false)
    resume = Config.preferred(db.settings, "media.playback", "media_resume", true)
    large_text = Config.preferred(db.settings, "media.playback", "media_large_text", false)
    rate = _rate_for_source()
    if not device: return
    if old_gain != gain: native("volume", str(gain * _session_gain))
    if old_rate != rate: native("speed", str(rate))
    if old_repeat != repeat: native("loop", "yes" if repeat else "no")
    if old_text != large_text: native("large", "yes" if large_text else "no")


func set_session_gain(value: float) -> void:
    _session_gain = value
    if device: native("volume", str(gain * _session_gain))


func preference_managed(key: String) -> bool:
    return Config.prefers_file("media.playback", key)


func rate_managed() -> bool:
    return preference_managed("tape_rate" if is_movie else "disc_rate")


func native(command: String, value := "") -> Dictionary:
    var result = JSON.parse_string(db.native.media(command, value))
    return result if result is Dictionary else {}


func _mix() -> void:
    var duck: bool = not source.is_empty() and player.get("state") != "error" and not player.get("ended", false)
    # A deliberate pause holds the soundscape quiet until playback ends
    # or is stopped. The radio never starts by surprise between words.
    app.sound.set_playback("file", duck)


func _change(_old: String, next: String):
    panels.dismiss()
    controls.reset()
    photo_holder = null
    photo_moving = false
    _scrub = -1.
    if next == "cinema":
        _close_pip()
    sync_quality()


func _watch(ids, _keys):
    if deck.replacing:
        return
    if panels.visible():
        panels.refresh.call_deferred()
    if not device:
        return
    if not db.objects.has(device) or not db.objects.has(source) or db.objects[source].holder != device or db.objects[device].holder:
        stop()
        if app.mode in ["cinema", "media"]:
            _close_empty.call_deferred()
        return
    if ids and deck.prune():
        controls.refresh()


func _close_empty() -> void:
    if not device and app.mode in ["cinema", "media"]:
        app.close_all()


func play(id: String, focus: bool):
    if not db.objects.has(id):
        return
    var media: Array = db.inside(id)
    if not media:
        app.open("storage", {"id":id})
        return
    var item: Dictionary = media[0]
    if item.kind == "photo" and db.objects[id].kind in db.PHOTO_FRAMES:
        app.open("photo", {"id":item.id, "frame":id})
        return
    if source != item.id or device != id or player.get("state") == "error":
        if device:
            stop()
        deck.restore(id)
        device = id
        _start(item)
    elif waiting():
        pause()
    if focus:
        app.open("cinema" if is_movie else "media")
    elif not player.has("error"):
        app.toast(L10n.text("Playing ") + db.title(source), "play")


func _start(item: Dictionary) -> void:
    source = item.id
    is_movie = item.kind == "tape"
    var pref: Dictionary = db.journal.media_tracks.get(source, {})
    rate = _rate_for_source()
    _last_track = int(pref.get("subtitle", 0))
    _quality = _target_quality()
    _raised = app.mode == "cinema"
    _pending_pause = -1
    _pending_seek = -1.
    _scrub = -1.
    _advanced = false
    _poll = .0
    _since_read = .0
    _track_save = .0
    _remembered = .0
    _save_position = false
    _revision = 0
    metadata = {}
    frame_count = 0
    frame = null
    if is_movie:
        stage.set_screen(device, null)
    var request := {
        "asset":item.asset, "silent":not app.qa_path.is_empty(), "quality":_quality,
        "volume":gain * _session_gain, "speed":rate, "repeat":repeat, "raise_text":_raised,
        "resume":db.journal.positions.get(source, .0) if resume else .0,
        "audio":int(pref.get("audio", 0)), "subtitle":_last_track,
        "sidecar":pref.get("sidecar", ""), "delay":pref.get("delay", .0),
        "large_text":large_text,
    }
    player = native("open", JSON.stringify(request))
    if player.has("error"):
        player.state = "error"
        app.toast(player.error, "help")
    _mix()
    controls.new_source()
    if pip_visible:
        pip_window.new_source()
    wake()


func _save() -> void:
    if not source or player.get("state") != "ready":
        return
    var changed := false
    var committed: bool = _pending_seek >= .0 or (not player.get("seeking", false) and _scrub < .0)
    if _save_position and resume and player.get("duration", .0) > .0 and committed:
        var mark := _pending_seek if _pending_seek >= .0 else position()
        if mark < _resume_guard or player.duration - mark < _resume_guard or (player.get("ended", false) and _pending_seek < .0):
            mark = .0
        if absf(float(db.journal.positions.get(source, .0)) - mark) > .15:
            changed = true
            if mark:
                db.journal.positions[source] = snappedf(mark, .01)
            else:
                db.journal.positions.erase(source)
    if _revision:
        var pref := {
            "audio":int(player.get("audio", 0)), "subtitle":int(player.get("subtitle", 0)),
            "sidecar":player.get("sidecar", ""), "delay":player.get("delay", .0)
        }
        if db.journal.media_tracks.get(source, {}) != pref:
            db.journal.media_tracks[source] = pref
            changed = true
    if changed:
        db.persist("journal", db.journal)


func _commit_prefs() -> void:
    _prefs_due = .0
    db.persist("settings", db.settings)


func stop():
    _save()
    if _prefs_due:
        _commit_prefs()
    _close_pip()
    native("stop")
    if device and is_movie:
        stage.set_screen(device, null)
    source = ""
    device = ""
    frame = null
    metadata = {}
    player = {"state":"idle"}
    panels.dismiss()
    controls.reset()
    _mix()


func browse(id: String, collection := false) -> void:
    if not device:
        deck.restore(id)
    panels.show("library", collection)


func select(id: String, going_back := false, automatic := false) -> bool:
    if not deck.available(id):
        app.toast(L10n.text("Choose an available recording."), "help")
        return false
    var checked := native("check", db.objects[id].asset)
    if checked.has("error"):
        app.toast(checked.error, "help")
        return false
    if not device:
        var dest: String = deck.device
        var error: String = db.transfer(id, dest, true)
        if error:
            app.toast(error, "help")
            return false
        db.remember()
        panels.dismiss()
        play(dest, true)
        return true
    _save()
    var problem: String = deck.replace(source, id, going_back)
    if problem:
        app.toast(problem, "help")
        return false
    # Keep searches and queue edits open across automatic track changes.
    var retain: bool = automatic and panels.visible() and panels.panel == "library"
    if not retain:
        panels.dismiss()
    _start(db.objects[id])
    if retain:
        panels.refresh()
    if app.mode not in ["cinema", "media"] and not pip_visible:
        app.toast(L10n.text("Playing ") + db.title(source), "play")
    return true


func next(automatic := false) -> void:
    if not device:
        return
    deck.prune()
    if deck.queue:
        select(deck.queue[0], false, automatic)
    elif not automatic:
        browse(device)


func previous() -> void:
    if not device:
        return
    deck.prune()
    if deck.previous:
        select(deck.previous[0], true)
    else:
        seek(.0)


func _eject():
    if not source:
        return
    var old := source
    deck.replacing = true
    var err: String = db.transfer(old, "bag")
    deck.replacing = false
    if err:
        app.toast(err, "help")
        return
    stop()
    app.sound.cue("eject")
    app.close_all()
    app.toast(db.title(old) + L10n.text(" · Pockets"), "bag")


func _target_quality() -> String:
    if app.mode == "cinema":
        return "high"
    if pip_visible:
        var threshold := Config.integer("media.picture", "normal_quality_width_px", 800, 318, 1920)
        return "normal" if pip_window.size.x >= threshold else "low"
    return "normal" if stage.nodes.has(device) and not app.get_viewport().disable_3d else "low"


func sync_quality() -> void:
    if not device or not is_movie:
        return
    var level := _target_quality()
    if level != _quality:
        _quality = level
        native("quality", level)
    var over_video: bool = app.mode == "cinema" and controls.bar_visible()
    if over_video != _raised:
        _raised = over_video
        native("raise", "yes" if over_video else "no")


func _image() -> void:
    var bytes: PackedByteArray = db.native.frame()
    if bytes.is_empty():
        return
    var w := 1280
    if bytes.size() == 1920 * 1080 * 4:
        w = 1920
    elif bytes.size() == 640 * 360 * 4:
        w = 640
    elif bytes.size() != 1280 * 720 * 4:
        return
    var img := Image.create_from_data(w, w * 9 / 16, false, Image.FORMAT_RGBA8, bytes)
    if not frame or frame.get_width() != w:
        frame = ImageTexture.create_from_image(img)
        stage.set_screen(device, frame)
        controls.set_frame(frame)
        if pip_visible:
            pip_window.set_frame(frame)
    else:
        frame.update(img)
    frame_count += 1


func _update(dt: float) -> void:
    if _prefs_due > .0:
        _prefs_due -= dt
        if _prefs_due <= .0:
            _commit_prefs()
    if app.work_focus.active and not pip_visible:return
    if not device:
        return
    if is_movie and player.get("state") != "error":
        _image()
    _since_read += dt
    _remembered += dt
    _poll -= dt
    if _poll <= .0:
        _poll = _status_interval
        _read_status()
        if not device:
            return
        controls.refresh()
        if pip_visible:
            pip_window.refresh()
    controls.tick()
    if pip_visible:
        pip_window.tick()


func _read_status() -> void:
    var old := player
    if old.get("state") == "error":
        return
    player = native("status")
    _since_read = .0
    if player.has("warning"):
        app.toast(player.warning, "help")
    if player.get("state") == "error":
        _mix()
        app.toast(player.error, "help")
        return
    if player.get("state") != "ready":
        return
    var limit := Time.get_ticks_msec() * .001
    var changed := false
    if limit > _waiting_until or _pending_pause == int(player.paused):
        _pending_pause = -1
    if _pending_seek >= .0 and (limit > _waiting_until or absf(player.position - _pending_seek) < .24):
        _pending_seek = -1.
    if int(player.revision) != _revision:
        metadata = native("tracks")
        _revision = int(player.revision)
        changed = true
    if not player.seeking and _remembered > .36:
        _save_position = true
    if int(player.subtitle) > 0:
        _last_track = int(player.subtitle)
    if old.get("audio") != player.audio or old.get("subtitle") != player.subtitle or old.get("delay") != player.delay:
        changed = true
    if changed:
        _track_save = limit + .38
        if panels.visible():
            panels.refresh()
    if old.get("ended", false) != player.ended:
        _mix()
    if not player.ended:
        _advanced = false
    elif not _advanced and not repeat and not player.seeking and _pending_seek < .0 and _scrub < .0:
        _advanced = true
        _save_position = true
        _save()
        if deck.queue:
            next(true)
            return
    if (player.paused and not old.get("paused", false)) or _remembered > _save_interval or (_track_save and limit >= _track_save):
        _save()
        if _remembered > _save_interval:
            _remembered = .0
        _track_save = .0


func ready() -> bool:
    return player.get("state") == "ready"


func waiting() -> bool:
    if _pending_pause != -1:
        return _pending_pause == 1
    return player.get("paused", false) or player.get("ended", false) or player.has("error")


func length() -> float:
    return maxf(.0, player.get("duration", .0))


func position() -> float:
    if _scrub >= .0:
        return _scrub
    if _pending_seek >= .0:
        return _pending_seek
    var actual: float = player.get("position", .0)
    if player.get("ended", false):
        return length()
    if not waiting() and not player.get("seeking", false):
        actual += minf(maxf(.12, _status_interval), _since_read) * rate
    return clampf(actual, .0, length())


func pause():
    if not device:
        return
    if player.has("error"):
        if db.objects.has(source):
            _start(db.objects[source])
        return
    var play_now := waiting()
    if player.get("ended", false):
        seek(.0)
    _pending_pause = 0 if play_now else 1
    _waiting_until = Time.get_ticks_msec() * .001 + .8
    native("pause", "no" if play_now else "yes")
    _poll = .0
    wake()


func seek(seconds: float):
    if not device or not player.get("seekable", false) or length() <= .0:
        return
    _scrub = -1.
    _pending_seek = clampf(seconds, .0, length())
    _waiting_until = Time.get_ticks_msec() * .001 + 1.
    _save_position = true
    native("seek", str(_pending_seek))
    _poll = .0
    wake()


func scrub(to: float) -> void:
    _scrub = clampf(to, .0, length())
    wake()


func _step(seconds: float) -> void:
    seek(position() + seconds)


func skip_seconds() -> float:
    return Config.number("media.controls", "seek_step_seconds", 10., .25, 120.)


func skip(direction: float) -> void:
    _step(direction * skip_seconds())


func volume_step(direction: float) -> void:
    var step := Config.number("media.controls", "volume_step_percent", 5., 1., 25.)
    _volume(gain + direction * step)


func _volume(value: float):
    if preference_managed("volume"): return
    var wanted := clampf(roundf(value), .0, 100.)
    db.settings.volume = wanted
    db.settings.last_volume = wanted if wanted > .0 else last_volume
    _apply_preferences()
    _prefs_due = .35
    _poll = .0
    wake()


func _mute():
    _volume(.0 if gain > .0 else last_volume)


func _speed(step := 1):
    set_speed(rates[posmod(rates.find(rate) + step, rates.size())])


func set_speed(value: float) -> void:
    if rate_managed() or value not in rates:
        return
    db.settings["tape_rate" if is_movie else "disc_rate"] = value
    _apply_preferences()
    _prefs_due = .3
    update_controls()


func _loop():
    if preference_managed("repeat"): return
    db.settings.repeat = not repeat
    _apply_preferences()
    _prefs_due = .3
    update_controls()


func toggle_resume() -> void:
    if preference_managed("media_resume"): return
    db.settings.media_resume = not resume
    _apply_preferences()
    _prefs_due = .3
    update_controls()


func toggle_text() -> void:
    if preference_managed("media_large_text"): return
    db.settings.media_large_text = not large_text
    _apply_preferences()
    _prefs_due = .3
    update_controls()


func update_controls() -> void:
    _poll = .0
    wake()
    if panels.visible():
        panels.refresh()


func tracks(kind: String) -> Array:
    return metadata.get("tracks", []).filter(func(row): return row.kind == kind)


func choose(kind: String, key: String) -> void:
    if not ready():
        return
    var result := native(kind, key)
    if result.has("error"):
        app.toast(result.error, "help")
    _poll = .0
    wake()


func captions(in_picture := false) -> void:
    if not is_movie:
        return
    var lines := tracks("sub")
    if not lines:
        if in_picture:
            _expand_pip()
        panels.show("captions")
    elif int(player.get("subtitle", 0)) > 0:
        choose("subtitle", "0")
    else:
        choose("subtitle", str(_last_track if _last_track else int(lines[0].id)))


func _floating():
    if not device or not is_movie:
        return
    if is_instance_valid(pip_window):
        _close_pip()
        return
    if app.modules.has("browser") and app.modules.browser.has_popout():
        app.modules.browser.restore_popup()
    pip_window = Picture.new()
    pip_window.setup(self)
    pip_visible = true
    app.close_all()
    sync_quality()


func _close_pip():
    pip_visible = false
    if is_instance_valid(pip_window):
        app.windows.remember(app.windows.FILM, pip_window)
        pip_window.hide()
        pip_window.queue_free()
        pip_window = null
        _scrub = -1.
        sync_quality()


func _expand_pip():
    _close_pip()
    app.get_window().grab_focus()
    app.open("cinema")


func wake() -> void:
    idle_since = Time.get_ticks_msec() * .001
    controls.reveal()


func _switch_focus():
    cinema_focus = not cinema_focus
    wake()
    controls.refresh()


func cinema(_args: Dictionary):
    if not device or not is_movie:
        app.close_all.call_deferred()
        return
    cinema_focus = Config.flag("media.controls", "auto_hide", true)
    controls.cinema()
    wake()
    sync_quality()


func now_playing(_args: Dictionary):
    if not device:
        controls.devices()
    elif is_movie:
        app.open.call_deferred("cinema", {}, false)
    else:
        controls.record()


func take_still() -> void:
    if app.mode != "cinema" or not app.pages.has("web_photo") or not is_movie or panels.visible():
        return
    if not ready() or not frame or _pending_seek >= .0 or _scrub >= .0 or player.get("seeking", false):
        app.toast(L10n.text("Wait for a frame to appear before taking a still."), "camera")
        return
    # Freeze exactly the pixels driving the TV and cinema. Pausing and
    # seeking the decoder are asynchronous, so sample before requesting pause.
    var picture := frame.get_image()
    if true in app.plugins.call_hook(&"preview_photo", [picture, true]) and not waiting():
        pause()


func shortcut(event: InputEventKey) -> bool:
    if panels.visible():
        if event.keycode == KEY_ESCAPE:
            panels.dismiss()
            wake()
            return true
        var owner := get_viewport().gui_get_focus_owner()
        if owner is LineEdit or owner is TextEdit:
            return false
    if not device or app.mode == "photo":
        return false
    if app.mode == "cinema" and app.pages.has("web_photo") and event.ctrl_pressed and event.shift_pressed and not event.alt_pressed and event.keycode == KEY_X:
        take_still()
        return true
    return key(event, false)


func key(event: InputEventKey, floating: bool) -> bool:
    if event.ctrl_pressed or event.meta_pressed or event.alt_pressed:
        return false
    if event.echo and event.keycode not in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_J, KEY_L]:
        return false
    wake()
    var k := event.keycode
    match k:
        KEY_P:
            if not is_movie: return false
            if floating: _expand_pip()
            else: _floating()
        KEY_K, KEY_SPACE: pause()
        KEY_LEFT, KEY_J: skip(-1.)
        KEY_RIGHT, KEY_L: skip(1.)
        KEY_UP: volume_step(1.)
        KEY_DOWN: volume_step(-1.)
        KEY_M: _mute()
        KEY_F:
            if not is_movie: return false
            if floating: _expand_pip()
            else: _switch_focus()
        KEY_C: captions(floating)
        KEY_R: _loop()
        KEY_HOME: seek(.0)
        KEY_END: seek(maxf(.0, length() - 1.))
        KEY_COMMA, KEY_BRACKETLEFT: _speed(-1)
        KEY_PERIOD, KEY_BRACKETRIGHT: _speed()
        KEY_N, KEY_MEDIANEXT:
            if not deck.queue and floating: _expand_pip()
            next()
        KEY_B, KEY_MEDIAPREVIOUS: previous()
        KEY_Q:
            if floating: _expand_pip()
            if panels.visible(): panels.dismiss()
            else: browse(device)
        _:
            if k >= KEY_0 and k <= KEY_9:
                seek(length() * float(k - KEY_0) / 10.)
            else:
                return false
    return true


func shutdown():
    _save()
    if _prefs_due:
        _commit_prefs()
    _close_pip()
    native("shutdown")


func photo(params:Dictionary):
    var id:String=params.id
    if not db.objects.has(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var image=Props.image(db.image_path(o,false))
    if not image:
        app.toast(L10n.text("This photograph is unavailable."),"help")
        app.back.call_deferred()
        return
    ui.dim(Config.number("media.photo", "backdrop_opacity", .76, 0., 1.))
    var panel=U.pad(ui.overlay,U.GUTTER,U.XXL)
    U.fill(panel)
    var layout=U.col(panel,U.LG)
    var header=U.row(layout)
    U.round_btn(header,"back",L10n.text("Back"),app.back,U.LARGE,U.GHOST,U.WHITE)
    U.trim(U.txt(header,db.title(id),U.TITLE,U.WHITE,U.HEAVY))
    U.round_btn(header,"minus",L10n.text("Zoom out"),_zoom_step.bind(false,false),U.LARGE,U.GHOST,U.WHITE)
    U.round_btn(header,"plus",L10n.text("Zoom in"),_zoom_step.bind(true,false),U.LARGE,U.GHOST,U.WHITE)
    U.round_btn(header,"close",L10n.text("Return to island"),app.close_all,U.LARGE,U.GHOST,U.WHITE)
    photo_clip=Control.new()
    photo_clip.clip_contents=true
    U.stretch(photo_clip,true)
    layout.add_child(photo_clip)
    photo_holder=U.texture(photo_clip,image,0)
    photo_at=Vector2.ZERO
    _set_photo_zoom(1.)
    photo_clip.resized.connect(_position_photo)
    photo_clip.gui_input.connect(_photo_event)
    var toolbar=U.row(layout,U.GAP,BoxContainer.ALIGNMENT_CENTER)
    U.button(toolbar,L10n.text("Display in a frame"),app.open.bind("send_to",{"id":id}),U.MINT,U.PINE,"eye",U.LARGE)
    U.button(toolbar,L10n.text("Options"),app.open.bind("item",{"id":params.get("frame",id)}),U.PAPER,U.INK,"more",U.LARGE)
    U.button(toolbar,L10n.text("Export"),app.modules.pockets._export.bind(id),U.PAPER,U.INK,"upload",U.LARGE)
    _position_photo.call_deferred()

func _set_photo_zoom(value: float) -> void:
    var minimum := Config.number("media.photo", "min_zoom", 1., .25, 12.)
    var maximum := Config.number("media.photo", "max_zoom", 6., .25, 12.)
    photo_zoom = clampf(value, minimum, maximum) if minimum <= maximum else clampf(value, 1., 6.)
    _position_photo()

func _zoom_step(zoom_in: bool, via_wheel: bool) -> void:
    var factor := Config.number("media.photo", "wheel_zoom_factor", 1.22, 1.01, 3.) if via_wheel else Config.number("media.photo", "button_zoom_factor", 1.25, 1.01, 3.)
    if not zoom_in: factor = snappedf(1. / factor, .01) if via_wheel else 1. / factor
    _zoom(factor)

func _zoom(factor:float):
    _set_photo_zoom(photo_zoom*factor)

func _position_photo():
    if not is_instance_valid(photo_holder):return
    var size:=photo_clip.size
    photo_holder.size=size*photo_zoom
    var center: Vector2=(size-photo_holder.size)*.5
    var room=(-center).max(Vector2.ZERO)
    photo_at=photo_at.clamp(-room,room)
    photo_holder.position=center+photo_at

func _photo_event(e:InputEvent):
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_WHEEL_UP:_zoom_step(true,true)
        elif e.button_index==MOUSE_BUTTON_WHEEL_DOWN:_zoom_step(false,true)
        if e.button_index==MOUSE_BUTTON_LEFT:
            if e.double_click:
                _set_photo_zoom(1.)
            photo_moving=e.pressed
    if e is InputEventMouseMotion and photo_moving:
        photo_at+=e.relative
        _position_photo()
