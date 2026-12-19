extends Node
## One decoder drives the TV in the scene, the focused player and an optional
## native window. Views can come and go without taking ownership of playback.

const U = preload("res://ui/paint.gd")
const Props = preload("res://world/props.gd")
const Deck = preload("res://core/media/deck.gd")
const Controls = preload("res://core/media/controls.gd")
const Panels = preload("res://core/media/panels.gd")
const Picture = preload("res://core/media/picture.gd")
const RATES = [.5, .75, 1., 1.25, 1.5, 1.75, 2.]
const SKIP = 10.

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
var last_volume := 54.
var rate := 1.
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


func setup(controller):
    app = controller
    db = app.db
    ui = app.ui
    stage = app.stage
    deck = Deck.new(db)
    panels = Panels.new(self)
    controls = Controls.new(self)
    gain = clampf(db.settings.get("volume", 54.), 0., 100.)
    last_volume = clampf(db.settings.get("last_volume", gain if gain else 54.), 1., 100.)
    repeat = db.settings.get("repeat", false)
    resume = db.settings.get("media_resume", true)
    large_text = db.settings.get("media_large_text", false)
    for section in ["positions", "media_tracks"]:
        if not db.journal.get(section) is Dictionary:
            db.journal[section] = {}
    app.pages.merge({"cinema":cinema, "media":now_playing, "photo":photo})
    db.changed.connect(_watch)
    app.screen_change.connect(_change)
    app.applied_settings.connect(_mix)
    app.tick.connect(_update)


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
        app.toast("Playing " + db.title(source), "play")


func _start(item: Dictionary) -> void:
    source = item.id
    is_movie = item.kind == "tape"
    var pref: Dictionary = db.journal.media_tracks.get(source, {})
    var stored: float = db.settings.get("tape_rate" if is_movie else "disc_rate", 1.)
    rate = stored if stored in RATES else 1.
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
        "volume":gain, "speed":rate, "repeat":repeat, "raise_text":_raised,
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
        if mark < 1.25 or player.duration - mark < 1.25 or (player.get("ended", false) and _pending_seek < .0):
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
        app.toast("Choose an available recording.", "help")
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
        app.toast("Playing " + db.title(source), "play")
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
    app.toast(db.title(old) + " · Pockets", "bag")


func _target_quality() -> String:
    if app.mode == "cinema":
        return "high"
    if pip_visible:
        return "normal" if pip_window.size.x >= 800 else "low"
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
        _poll = .066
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
    if (player.paused and not old.get("paused", false)) or _remembered > 8. or (_track_save and limit >= _track_save):
        _save()
        if _remembered > 8.:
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
        actual += minf(.12, _since_read) * rate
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


func _volume(value: float):
    gain = clampf(roundf(value), .0, 100.)
    if gain > .0:
        last_volume = gain
    native("volume", str(gain))
    db.settings.volume = gain
    db.settings.last_volume = last_volume
    _prefs_due = .35
    _poll = .0
    wake()


func _mute():
    _volume(.0 if gain > .0 else last_volume)


func _speed(step := 1):
    set_speed(RATES[posmod(RATES.find(rate) + step, RATES.size())])


func set_speed(value: float) -> void:
    if value not in RATES:
        return
    rate = value
    db.settings["tape_rate" if is_movie else "disc_rate"] = rate
    native("speed", str(rate))
    _prefs_due = .3
    update_controls()


func _loop():
    repeat = not repeat
    db.settings.repeat = repeat
    native("loop", "yes" if repeat else "no")
    _prefs_due = .3
    update_controls()


func toggle_resume() -> void:
    resume = not resume
    db.settings.media_resume = resume
    _prefs_due = .3
    update_controls()


func toggle_text() -> void:
    large_text = not large_text
    db.settings.media_large_text = large_text
    native("large", "yes" if large_text else "no")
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
    cinema_focus = true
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
    if app.mode != "cinema" or not is_movie or panels.visible():
        return
    if not ready() or not frame or _pending_seek >= .0 or _scrub >= .0 or player.get("seeking", false):
        app.toast("Wait for a frame to appear before taking a still.", "camera")
        return
    # Freeze exactly the pixels driving the TV and cinema. Pausing and
    # seeking the decoder are asynchronous, so sample before requesting pause.
    var picture := frame.get_image()
    if app.modules.web_photo.from_local(picture, true) and not waiting():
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
    if app.mode == "cinema" and event.ctrl_pressed and event.shift_pressed and not event.alt_pressed and event.keycode == KEY_X:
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
        KEY_LEFT, KEY_J: _step(-SKIP)
        KEY_RIGHT, KEY_L: _step(SKIP)
        KEY_UP: _volume(gain + 5.)
        KEY_DOWN: _volume(gain - 5.)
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
        app.toast("This photograph is unavailable.","help")
        app.back.call_deferred()
        return
    ui.dim(.76)
    var panel=U.pad(ui.overlay,60,28)
    U.fill(panel)
    var layout=U.col(panel,17)
    var header=U.row(layout,13)
    U.round_btn(header,"back","Back",app.back,48,U.GHOST,U.WHITE)
    U.trim(U.txt(header,db.title(id),27,U.WHITE,920))
    U.round_btn(header,"minus","Zoom out",_zoom.bind(.8),48,U.GHOST,U.WHITE)
    U.round_btn(header,"plus","Zoom in",_zoom.bind(1.25),48,U.GHOST,U.WHITE)
    U.round_btn(header,"close","Return to island",app.close_all,48,U.GHOST,U.WHITE)
    photo_clip=Control.new()
    photo_clip.clip_contents=true
    U.stretch(photo_clip,true)
    layout.add_child(photo_clip)
    photo_holder=U.texture(photo_clip,image,0)
    photo_zoom=1.
    photo_at=Vector2.ZERO
    photo_clip.resized.connect(_position_photo)
    photo_clip.gui_input.connect(_photo_event)
    var toolbar=U.row(layout,11,BoxContainer.ALIGNMENT_CENTER)
    app.modules.postcards.photo_actions(toolbar,o)
    U.button(toolbar,"Display in a frame",app.open.bind("send_to",{"id":id}),U.MINT,U.PINE,"eye",51)
    U.button(toolbar,"Options",app.open.bind("item",{"id":params.get("frame",id)}),U.PAPER,U.INK,"more",51)
    U.button(toolbar,"Export",app.modules.pockets._export.bind(id),U.PAPER,U.INK,"upload",51)
    _position_photo.call_deferred()

func _zoom(factor:float):
    photo_zoom=clampf(photo_zoom*factor,1.,6.)
    _position_photo()

func _position_photo():
    if not is_instance_valid(photo_holder):return
    var size:=photo_clip.size
    photo_holder.size=size*photo_zoom
    var room=(photo_holder.size-size)*.5
    photo_at=photo_at.clamp(-room,room)
    photo_holder.position=-room+photo_at

func _photo_event(e:InputEvent):
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_WHEEL_UP:_zoom(1.22)
        elif e.button_index==MOUSE_BUTTON_WHEEL_DOWN:_zoom(.82)
        if e.button_index==MOUSE_BUTTON_LEFT:
            if e.double_click:_zoom(.1)
            photo_moving=e.pressed
    if e is InputEventMouseMotion and photo_moving:
        photo_at+=e.relative
        _position_photo()
