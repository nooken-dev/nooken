extends RefCounted
const U = preload("res://ui/paint.gd")
const W = preload("res://runtime/media/widgets.gd")
const Record = preload("res://runtime/media/record.gd")
const Config = preload("res://config/game_config.gd")
var m
var bar: Control
var head: Control
var toolbar: Control
var title: Label
var info: Label
var view: TextureRect
var disc: Control
var message: Label
var artist: Label
var upcoming: Label
var timeline: HSlider
var volume: HSlider
var duration: Label
var play_button: Button
var mute_button: Button
var queue_button: Button
var speed_button: Button
var loop_button: Button
var track_button: Button
var focus_button: Button
var prev_button: Button
var next_button: Button
var back_seek: Button
var forward_seek: Button
var compact := false
var dark := false
var delayed_click := .0
var preview: Tween


func _init(controller):
    m = controller


func reset():
    if preview:
        preview.kill()
        preview = null
    bar = null
    head = null
    toolbar = null
    view = null
    disc = null
    message = null
    back_seek = null
    forward_seek = null
    delayed_click = .0


func set_frame(texture):
    if is_instance_valid(view):
        view.texture = texture


func dock(width: float) -> void:
    # Keep the entire movie, including rendered captions, visible beside its
    # settings. Only move the video rectangle. Reuse the running decoder.
    if not dark or not is_instance_valid(view):
        return
    if preview:
        preview.kill()
    preview = view.create_tween().set_parallel(true)
    preview.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
    var pad := 24. if width > .0 else .0
    var seconds := Config.number("media.controls", "settings_slide_seconds", .18, 0., 2.)
    preview.tween_property(view, "offset_left", pad, seconds)
    preview.tween_property(view, "offset_right", -width - 2. * pad, seconds)
    preview.tween_property(view, "offset_top", 112. if width > .0 else .0, seconds)
    preview.tween_property(view, "offset_bottom", -155. if width > .0 else .0, seconds)


func new_source():
    set_frame(null)
    if is_instance_valid(bar):
        refresh()


func bar_visible() -> bool:
    return is_instance_valid(bar) and bar.visible


func reveal() -> void:
    if is_instance_valid(head) and is_instance_valid(bar):
        if not bar.visible:
            _show(true)


func _show(visible: bool):
    bar.visible = visible
    head.visible = visible
    toolbar.visible = visible
    m.sync_quality()


func _input(event: InputEvent) -> void:
    m.wake()
    if event is InputEventMouseButton and event.pressed:
        match event.button_index:
            MOUSE_BUTTON_WHEEL_UP: m.volume_step(1.)
            MOUSE_BUTTON_WHEEL_DOWN: m.volume_step(-1.)
            MOUSE_BUTTON_LEFT:
                if m.panels.visible():
                    m.panels.dismiss()
                elif event.double_click:
                    delayed_click = .0
                    m._switch_focus()
                else:
                    delayed_click = Time.get_ticks_msec() * .001 + Config.number("media.controls", "click_delay_seconds", .24, .1, .6)


func tick() -> void:
    if not is_instance_valid(bar):
        return
    var now := Time.get_ticks_msec() * .001
    if dark:
        if delayed_click and delayed_click < now:
            delayed_click = .0
            m.pause()
        var show_bar: bool = not m.cinema_focus or m.waiting() or not m.ready() or m.panels.visible()
        var delay := Config.number("media.controls", "hide_after_seconds", 2.6, .1, 30.)
        show_bar = show_bar or m._scrub >= .0 or now - m.idle_since < delay
        if not show_bar and bar.visible:
            var hover: Control = m.get_viewport().gui_get_hovered_control()
            if hover and (bar.is_ancestor_of(hover) or head.is_ancestor_of(hover) or toolbar.is_ancestor_of(hover)):
                show_bar = true
        if bar.visible != show_bar:
            _show(show_bar)
    if bar.visible:
        timeline.set_value_no_signal(m.position())
    if is_instance_valid(disc):
        disc.sync(m)


func refresh() -> void:
    if not is_instance_valid(bar) or not m.device:
        return
    var status: Dictionary = m.player
    var waiting: bool = m.waiting()
    var done: bool = status.get("ended", false)
    var failed: bool = status.has("error")
    var ink := W.LIGHT if dark else U.INK
    var active := W.ACTIVE if dark else U.PINE
    var phase := "Finished" if done else ("Paused" if waiting else "Playing")
    if failed:
        phase = "Playback failed"
    elif not m.ready():
        phase = "Loading…"
    elif status.get("seeking", false):
        phase = "Seeking…"
    var name: String = m.db.title(m.source)
    title.text = name
    title.tooltip_text = name
    var where: String = m.db.title(m.device)
    var next_name: String = m.db.title(m.deck.queue[0]) if m.deck.queue else ""
    if dark:
        info.text = phase + "   ·   " + where
        if done and next_name:
            info.text += L10n.text("   ·   Up next   ") + next_name
        if m.ready() and not status.get("video", true):
            message.text = L10n.text("Audio only")
        else:
            message.text = status.get("error", "") if failed else ("" if m.frame else "Loading…")
        W.paint_icon(focus_button, "full" if m.cinema_focus else "collapse", W.LIGHT)
        focus_button.tooltip_text = (L10n.text("Keep controls visible") if m.cinema_focus else L10n.text("Auto-hide controls")) + "    F"
    else:
        info.text = phase + "   ·   " + where
        var tags := PackedStringArray()
        for field in ["artist", "album"]:
            if m.metadata.get(field, ""):
                tags.append(m.metadata[field])
        if tags.is_empty():
            tags.append(m.db.location(m.device))
        artist.text = status.get("error", "") if failed else "   ·   ".join(tags)
        upcoming.text = L10n.text("Next   ·   ") + next_name if next_name else L10n.text("Add a record to play next")
    W.update(timeline, m)
    duration.text = W.clocks(m)
    var icon := "reload" if done or failed else ("play" if waiting else "pause")
    W.paint_icon(play_button, icon, U.INK)
    play_button.tooltip_text = (L10n.text("Try again") if failed else ("Play" if waiting else "Pause")) + L10n.text("    Space")
    W.paint_icon(mute_button, "mute" if m.gain == 0. else "volume", ink)
    mute_button.tooltip_text = (L10n.text("Unmute") if m.gain == 0. else L10n.text("Mute")) + "    M"
    mute_button.disabled = m.preference_managed("volume")
    volume.editable = not mute_button.disabled
    if not volume.has_focus():
        volume.set_value_no_signal(m.gain)
    volume.tooltip_text = L10n.text("Volume   %d%%") % roundi(m.gain)
    speed_button.text = str(m.rate) + L10n.text("×")
    queue_button.text = L10n.text("Up next") + ("   %d" % m.deck.queue.size() if m.deck.queue else "")
    prev_button.tooltip_text = (L10n.text("Previous   ·   ") + m.db.title(m.deck.previous[0]) if m.deck.previous else L10n.text("Restart")) + "    B"
    next_button.tooltip_text = (L10n.text("Next   ·   ") + next_name if next_name else L10n.text("Choose what plays next")) + "    N"
    if is_instance_valid(back_seek):
        var step: float = m.skip_seconds()
        var amount := String.num(step, 2)
        var ten := is_equal_approx(step, 10.)
        W.paint_icon(back_seek, "previous10" if ten else "rewind", ink)
        W.paint_icon(forward_seek, "next10" if ten else "fast_forward", ink)
        back_seek.tooltip_text = L10n.text("Back %s seconds   J") % amount
        forward_seek.tooltip_text = L10n.text("Forward %s seconds   L") % amount
    W.paint_icon(loop_button, "repeat", active if m.repeat else ink)
    loop_button.tooltip_text = (L10n.text("Stop repeating") if m.repeat else L10n.text("Repeat this recording")) + "    R"
    loop_button.disabled = m.preference_managed("repeat")
    loop_button.text = (L10n.text("Repeat on") if m.repeat else L10n.text("Repeat")) if not compact else ""
    var selected := int(status.get("subtitle", 0)) > 0
    W.paint_icon(track_button, "captions" if dark else "tracks", active if selected else ink)


func _transport(parent):
    var ink := W.LIGHT if dark else U.INK
    var chip := U.GHOST if dark else U.FOG
    var stack := U.col(parent, U.SNUG)
    var line := U.row(stack, U.LG)
    timeline = W.timeline(line, m, dark)
    duration = U.txt(line, "0:00   /   0:00", U.SMALL, ink)
    var row := U.row(stack, U.SNUG)
    prev_button = W.button(row, "previous", "Previous   B", m.previous, U.TOOL, U.CLEAR, ink)
    prev_button.name = "PlaybackPrevious"
    if not compact:
        back_seek = W.button(row, "previous10", "Back ten seconds   J", m.skip.bind(-1.), U.TOOL, U.CLEAR, ink)
    play_button = W.button(row, "play", "Play or pause   Space", m.pause, U.HERO, U.SUN)
    play_button.name = "PlaybackToggle"
    if not compact:
        forward_seek = W.button(row, "next10", "Forward ten seconds   L", m.skip.bind(1.), U.TOOL, U.CLEAR, ink)
    next_button = W.button(row, "next", "Next   N", m.next, U.TOOL, U.CLEAR, ink)
    next_button.name = "PlaybackNext"
    U.gap(row, U.SM)
    mute_button = W.button(row, "volume", "Mute   M", m._mute, U.TOOL, U.CLEAR, ink)
    mute_button.name = "PlaybackMute"
    volume = W.volume(row, m, dark, 88 if compact else 110)
    U.gap(row)
    speed_button = U.button(row, L10n.text("1×"), m.panels.show.bind("speed"), chip, ink, "", U.TOOL)
    speed_button.tooltip_text = L10n.text("Playback speed and resume settings    [   ]")
    speed_button.name = "PlaybackSpeed"
    if compact:
        loop_button = W.button(row, "repeat", "Repeat this recording", m._loop, U.TOOL, chip, ink)
    else:
        loop_button = U.button(row, L10n.text("Repeat"), m._loop, chip, ink, "", U.TOOL)
        W.paint_icon(loop_button, "repeat", ink)
    loop_button.name = "PlaybackRepeat"
    track_button = W.button(row, "captions" if dark else "tracks", "Audio, captions and chapters" if dark else "Audio tracks and chapters",
        m.panels.show.bind("captions" if dark else "audio"), U.TOOL, chip, ink)
    track_button.name = "PlaybackTracks"
    queue_button = U.button(row, L10n.text("Up next"), m.browse.bind(m.device), U.MINT, U.PINE, "", U.TOOL)
    W.paint_icon(queue_button, "queue", U.PINE)
    queue_button.tooltip_text = L10n.text("Queue and collection    Q")
    queue_button.name = "PlaybackQueue"


func cinema():
    reset()
    dark = true
    compact = m.ui.screen.size.x < 1000
    var bg := ColorRect.new()
    U.bind_color(bg, ^"color", &"media.video_backdrop")
    m.ui.overlay.add_child(bg)
    U.fill(bg)
    bg.gui_input.connect(_input)
    view = U.texture(bg, m.frame, 0)
    view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    U.fill(view)
    message = U.txt(bg, "", U.LEAD, U.WHITE, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)
    U.fill(message)
    head = U.sheet(bg, W.NIGHT, U.R_GROUP, U.MD, U.SM)
    U.anchor(head, Control.PRESET_TOP_LEFT, Vector2(440 if compact else 555, 68), Vector2(24, 23))
    var nav := U.row(head)
    U.round_btn(nav, "back", L10n.text("Back to the island    Esc"), m.app.close_all, U.ACTION, U.GHOST, U.WHITE)
    var text := U.col(nav, U.TIGHT)
    U.stretch(text)
    title = U.trim(U.txt(text, "", U.LEAD, U.WHITE, U.HEAVY))
    info = U.trim(U.txt(text, "", U.CAPTION, W.FAINT, U.REGULAR))
    toolbar = U.sheet(bg, W.NIGHT, U.R_GROUP, U.GAP, U.GAP)
    U.anchor(toolbar, Control.PRESET_TOP_RIGHT, Vector2(292, 64), Vector2(-24, 23))
    var links := U.row(toolbar, U.SM, BoxContainer.ALIGNMENT_CENTER)
    if m.app.pages.has("web_photo"):
        var camera := W.button(links, "camera", "Pause and crop a still    Ctrl + Shift + X", m.take_still, U.TOOL, U.GHOST, W.LIGHT)
        camera.name = "CaptureStill"
    var pop := U.button(links, L10n.text("Float"), m._floating, U.MINT, U.PINE, "pip", U.TOOL)
    pop.tooltip_text = L10n.text("Picture in picture    P")
    pop.name = "PlaybackPopout"
    focus_button = W.button(links, "full", "Auto-hide controls   F", m._switch_focus, U.TOOL, U.GHOST, W.LIGHT)
    var eject := W.button(links, "eject", "Eject to pockets", m._eject, U.TOOL, U.GHOST, W.LIGHT)
    eject.name = "PlaybackEject"
    bar = U.sheet(bg, W.NIGHT, U.R_DIALOG, U.XXL, U.MD)
    var width := minf(m.ui.screen.size.x - 48., 1088.)
    U.anchor(bar, Control.PRESET_CENTER_BOTTOM, Vector2(width, 111), Vector2(0, -24))
    _transport(bar)
    refresh()


func record():
    reset()
    dark = false
    compact = true
    var shell: VBoxContainer = m.ui.window("Now playing", 836, 566)
    var cover := U.sheet(shell, U.DARK, U.R_GROUP, U.LG, U.SM)
    U.stretch(cover, true)
    var row := U.row(cover, U.XL)
    disc = Record.new()
    row.add_child(disc)
    var lines := U.col(row, U.XS, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(lines, true)
    info = U.trim(U.txt(lines, "", U.SMALL, U.MINT))
    title = U.trim(U.txt(lines, "", U.TITLE, U.WHITE, U.HEAVY))
    artist = U.trim(U.txt(lines, "", U.SMALL, W.FAINT, U.REGULAR))
    U.gap(lines, 0, U.LG)
    var next_row := U.row(lines, U.GAP)
    W.paint_icon(U.texture(next_row, null, U.ICON_MD), "queue", U.SUN)
    upcoming = U.trim(U.txt(next_row, "", U.SMALL, U.SUN))
    bar = U.sheet(shell, U.CLEAR, 0, U.XXS, 0)
    _transport(bar)
    var actions := U.row(shell, U.GAP)
    var eject := U.button(actions, L10n.text("Eject"), m._eject, U.FOG, U.INK, "eject")
    eject.name = "PlaybackEject"
    U.button(actions, L10n.text("Switch record"), m.browse.bind(m.device, true), U.FOG, U.INK, "note").name = "SwitchRecord"
    U.gap(actions)
    U.button(actions, L10n.text("Listen while working"), m.app.close_all, U.PINE, U.WHITE, "play")
    refresh()


func devices():
    reset()
    var shell: VBoxContainer = m.ui.window("Media", 756, 680, "Choose a TV or stereo to load a tape or record.")
    var list := U.col(U.scroll(shell, 268), U.SM)
    U.stretch(list)
    for o in m.db.objects.values():
        if o.kind not in m.db.PLAYERS or m.db.stored(o.id):
            continue
        var media: Array = m.db.inside(o.id)
        var row := U.row(U.sheet(list, U.WHITE, U.R_CARD, U.MD, U.SM), U.GAP)
        U.texture(row, U.Art.icon(o.kind, int(o.style)), U.EMBLEM)
        var copy := U.col(row, U.TIGHT)
        U.stretch(copy)
        U.trim(U.txt(copy, m.db.title(o.id), U.BODY, U.INK, U.HEAVY))
        U.trim(U.txt(copy, m.db.location(o.id), U.CAPTION, U.SOFT, U.REGULAR))
        if media:
            U.trim(U.txt(copy, m.db.title(media[0].id), U.SMALL, U.PINE))
            var picture: bool = media[0].kind == "photo"
            W.button(row, "eye" if picture else "play", "View" if picture else "Play", m.play.bind(o.id, true), U.ACTION, U.MINT, U.PINE)
        U.button(row, L10n.text("Browse"), m.browse.bind(o.id), U.PINE, U.WHITE, "find")
        U.round_btn(row, "eject", L10n.text("Open storage"), m.app.open.bind("storage", {"id":o.id}), U.ACTION, U.FOG)
    if not list.get_child_count():
        U.button(list, L10n.text("Build a TV"), m.app.open.bind("build", {"kind":"tv"}))
    U.button(shell, L10n.text("Bring files"), m.app.import_files, U.MINT, U.PINE, "download")
