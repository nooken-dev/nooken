extends RefCounted

const U := preload("res://ui/paint.gd")
const Config := U.Config
const AudioSources := preload("res://desktop/sound_sources.gd")
const TABS := {"controls":["Controls","settings"], "island":["Island","location"], "updates":["Updates","bell"]}
const TOOLS := [
    ["Pockets","bag","bag"], ["Camera","camera","camera"],
    ["Outfits","shirt","style"], ["Album","photos","album"],
    ["Build","build","build"], ["Travel","location","islands"],
    ["Devices","laptop","devices"],
    ["Find items","find","search"], ["Guide","help","help"]
]
const RADIOS := {"wifi":"Wi-Fi","bluetooth":"Bluetooth"}

var ui
var app
var _frame: Panel
var _scroll: ScrollContainer
var _time: Label
var _tabs: HBoxContainer
var _updates_tab: Button
var _page: VBoxContainer
var _media: VBoxContainer
var _radio_labels := {}
var _request_id := 0
var _next_poll := 0
var _sounds := {}
var _sound_rows := {}
var _local_sound: Button
var _local_pause: Button
var _tab := "controls"
var _notices: Array[Dictionary] = []
var _unread := 0
var _list: VBoxContainer
var _all_read: Button
var _tasks: Button
var _task_text := ""
var _task_count := 0
var _volume := preload("res://options/controls.gd").new()
var _native_volume := false


func draw(hud):
    ui = hud
    app = ui.app
    ui.dim(Config.number("ui.phone","backdrop_opacity",.25,0.,1.))
    _frame = U.panel(ui.overlay, U.config_color("ui.phone","frame_color",&"phone.frame"), U.R_FRAME)
    _frame.name = "IslandPhone"
    _frame.mouse_filter = Control.MOUSE_FILTER_STOP
    _frame.clip_contents = true
    var face := U.panel(_frame, U.PAPER, U.R_FRAME)
    U.fill(face, U.SNUG)
    var layout := U.col(face)
    U.fill(layout, U.MD)
    var head := U.row(layout, U.GAP)
    var header := U.col(head, 0)
    U.stretch(header)
    _time = U.trim(U.txt(header, "", U.CAPTION, U.SOFT))
    var corner_name: String = app.db.project().get("name", "Work corners")
    var corner := U.button(header, corner_name, app.open.bind("projects"), U.CLEAR, U.DARK,
        "work", U.COMPACT, 0, U.R_SMALL, U.LEAD)
    corner.name = "PhoneCorners"
    corner.tooltip_text = "Switch work corner"
    corner.clip_text = true
    corner.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    corner.alignment = HORIZONTAL_ALIGNMENT_LEFT
    U.badge_button(head, "close", "Close phone · Tab or Esc", app.close_all, U.COMPACT).name = "PhoneClose"
    _scroll = U.scroll(layout)
    _scroll.name = "PhoneScroll"
    _page = U.col(_scroll, U.MD)
    U.stretch(_page)
    _tabs = U.row(U.sheet(layout, U.FOG, U.R_CONTROL, U.XS, U.XS), U.XS)
    ui.overlay.resized.connect(_fit)
    Config.watch(_frame,["ui.phone"],_refresh_layout)
    _refresh_layout()
    update_clock()
    _select(app.args.get("phone_tab",Config.text("ui.phone","opening_tab","controls",TABS.keys())))
    ui.set_window_panel(_frame)


func _fit():
    if not is_instance_valid(_frame): return
    var space: Vector2 = ui.overlay.size
    var margin := clampf(minf(space.x, space.y) * .035, 8., 30.)
    var width := Config.integer("ui.phone","max_width_px",426,330,730)
    var height := Config.integer("ui.phone","max_height_px",614,350,940)
    var extent := Vector2(minf(width,space.x-margin*2.),minf(height,space.y-margin*2.))
    _frame.size = extent
    _frame.position = Vector2(margin, (space.y - extent.y) * .5).round()

func _refresh_layout() -> void:
    ui.set_backdrop_opacity(Config.number("ui.phone","backdrop_opacity",.25,0.,1.))
    _fit()
    _trim_notices()


func update_clock():
    if is_instance_valid(_time): _time.text = ui.stamp.text + "   ·   " + ui.date.text


func leave():
    _release_controls()
    if ui and ui.overlay.resized.is_connected(_fit): ui.overlay.resized.disconnect(_fit)
    _frame = null
    _time = null
    _tabs = null
    _updates_tab = null
    _list = null
    _tasks = null


func _release_controls():
    if _native_volume: _volume.leave()
    _native_volume = false
    _request_id += 1
    _radio_labels.clear()
    _sounds = {}
    _sound_rows.clear()
    _media = null
    _local_sound = null
    _local_pause = null


func _select(tab: String):
    _release_controls()
    _tab = tab if TABS.has(tab) else "controls"
    app.args.phone_tab = _tab
    _list = null
    _tasks = null
    U.clear(_page)
    _scroll.scroll_vertical = 0
    if _tab == "updates": _unread = 0
    _draw_tabs()
    match _tab:
        "controls": _controls()
        "island": _island()
        "updates": _updates()


func _draw_tabs():
    if not is_instance_valid(_tabs): return
    U.clear(_tabs)
    for tab: String in TABS:
        var active := tab == _tab
        var title: String = TABS[tab][0]
        var button := U.button(_tabs, title, _select.bind(tab), U.PINE if active else U.CLEAR,
            U.WHITE if active else U.INK, TABS[tab][1], U.TOOL, U.XS, U.R_SMALL, U.CAPTION)
        button.name = "Phone" + tab.capitalize()
        button.clip_text = true
        button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        button.tooltip_text = title
        U.stretch(button)
        if tab == "updates": _updates_tab = button
    _update_badge()


func _update_badge():
    if not is_instance_valid(_updates_tab): return
    _updates_tab.text = "Updates %d" % _unread if _unread else "Updates"
    _updates_tab.tooltip_text = "%d unread updates" % _unread if _unread else "Recent updates"


func _controls():
    var options = app.modules.options
    var cards := U.row(_page, U.SM)
    for radio: String in RADIOS:
        var button := U.button(cards, "", app.open.bind("connections", {"radio":radio}),
            U.WHITE, U.PINE, "", U.ROW_SM, 0, U.R_CONTROL)
        U.stretch(button)
        button.name = "PhoneConnections" if radio == "wifi" else "PhoneBluetooth"
        button.accessibility_name = RADIOS[radio]
        button.tooltip_text = "Open %s settings" % RADIOS[radio]
        var row := U.row(button, U.SM)
        U.fill(row, U.GAP)
        U.glyph(row, radio, U.ICON_MD, U.PINE)
        var labels := U.col(row, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
        U.stretch(labels)
        U.trim(U.txt(labels, RADIOS[radio], U.SMALL, U.DARK, U.HEAVY))
        var desc := "Windows settings" if options.connections.managed_by_windows() else "Open settings"
        if options.connections.request.is_valid(): desc = "Checking…"
        _radio_labels[radio] = U.trim(U.txt(labels, desc, U.MICRO, U.SOFT))
    var audio := U.col(U.sheet(_page, U.WHITE, U.R_CARD, U.MD, U.GAP), U.XS)
    if options.system.transport.is_valid():
        _native_volume = true
        _volume.setup(app, options.system)
        _volume.draw(audio, "quick")
    else:
        options._level(audio, "effects", "Game sound effects")
    var sound := U.row(audio, U.SM)
    _shortcut(sound, "Footsteps & typing", "volume", app.open.bind("sound_detail"), U.COMPACT)
    if options.system.supported():
        _shortcut(sound, "System sound", "settings", app.open.bind("system_panel", {"tab":"sound"}), U.COMPACT)
    var media_header := U.row(_page, U.SNUG)
    U.stretch(U.txt(media_header, "Now playing", U.SMALL, U.DARK, U.HEAVY))
    U.button(media_header, "Players", app.open.bind("media"), U.CLEAR, U.PINE, "right", U.DENSE)
    _media = U.col(_page, U.SNUG)
    _media.hide()
    if not app.feeds.nested:
        var sound_row := U.row(_media, U.SNUG)
        _local_sound = U.button(sound_row, "", app.open.bind("media"), U.WHITE, U.PINE, "note", U.ACTION)
        _local_sound.clip_text = true
        _local_sound.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        U.stretch(_local_sound)
        _local_pause = U.round_btn(sound_row, "pause", "Pause island player", app.modules.media.pause, U.TOOL, U.PINE, U.WHITE)
    app.modules.tuner.phone_strip(_page)
    var bottom := U.row(_page, U.SM)
    _shortcut(bottom, "Game settings", "settings", app.open.bind("settings"), U.ACTION).name = "PhoneSettings"
    if options.system.supported():
        _shortcut(bottom, "System tray", "grid", app.open.bind("system_panel"), U.ACTION)
    _next_poll = 0
    _read_radios()
    _refresh_media()


func _shortcut(parent: Control, title: String, icon: String, action: Callable, height: StringName) -> Button:
    var button := U.button(parent, title, action, U.FOG, U.PINE, icon, height, U.SNUG, U.R_SMALL, U.CAPTION)
    button.clip_text = true
    button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    button.tooltip_text = title
    U.stretch(button)
    return button


func _read_radios():
    var request: Callable = app.modules.options.connections.request
    if not request.is_valid(): return
    for radio: String in RADIOS:
        request.call(radio, {"action":"status"}, _radio_result.bind(radio, _request_id))


func _radio_result(data: Dictionary, radio: String, ticket: int):
    if ticket != _request_id: return
    var label: Label = _radio_labels[radio]
    if not data.get("available", false):
        label.text = "Unavailable"
    elif not data.get("powered", false):
        label.text = "Off"
    else:
        var connected: Array = data.get("networks" if radio == "wifi" else "devices", []).filter(
            func(device): return device.get("connected", false))
        label.text = "On" if connected.is_empty() else str(connected[0].get("name", "Connected"))
    label.get_parent().get_parent().get_parent().tooltip_text = RADIOS[radio] + " · " + label.text


func tick(dt: float):
    if not is_instance_valid(_frame) or _tab != "controls": return
    if _native_volume: _volume.tick(dt)
    var now := Time.get_ticks_msec()
    if now < _next_poll: return
    _next_poll = now + 250
    _refresh_media()


func _refresh_media():
    if app.feeds.nested:
        var audio = app.monitors.workspace.dock.audio
        var sources: Dictionary = audio.sources.duplicate()
        sources.erase(AudioSources.RADIO)
        if sources == _sounds: return
        _media.visible = not sources.is_empty()
        for token: String in _sound_rows.keys():
            var source: Dictionary = sources.get(token, {})
            var old: Dictionary = _sounds[token]
            if source and source.get("id") == old.get("id") and source.can_pause == old.can_pause \
                and source.get("can_mute", false) == old.get("can_mute", false): continue
            var row: Control = _sound_rows[token]
            _media.remove_child(row)
            row.queue_free()
            _sound_rows.erase(token)
        for token: String in sources:
            if not _sound_rows.has(token):
                _sound_rows[token] = audio.draw_phone_source(_media, token, sources[token])
            elif sources[token] != _sounds[token]:
                audio.update_phone_source(_sound_rows[token], sources[token])
        _sounds = sources
    else:
        var player = app.modules.media
        _media.visible = player.device != "" and player.ready()
        if _media.visible:
            _local_sound.text = app.db.title(player.source)
            _local_sound.tooltip_text = _local_sound.text
            var paused: bool = player.waiting()
            U.glyph_icon(_local_pause,"play" if paused else "pause",U.WHITE,paused)
            _local_pause.tooltip_text = ("Resume " if paused else "Pause ") + _local_sound.text


func _heading(parent: Control, title: String):
    U.txt(parent, title, U.SMALL, U.DARK, U.HEAVY)


func _island():
    _heading(_page, "Island tools")
    var tools: Array = TOOLS + app.plugins.call_hook(&"phone_tools")
    for i in range(0, tools.size(), 2):
        var row := U.row(_page, U.SM)
        for tool in tools.slice(i, i + 2):
            var button := U.button(row, tool[0], app.open.bind(tool[2]), U.WHITE, U.DARK,
                tool[1], U.HERO, U.GAP, U.R_CARD, U.SMALL)
            button.name = "PhoneTool" + tool[2].capitalize()
            button.clip_text = true
            button.alignment = HORIZONTAL_ALIGNMENT_LEFT
            button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
            button.tooltip_text = tool[0]
            U.stretch(button)
    _shortcut(_page, "Add-ons", "group", app.open.bind("plugin_content"), U.ACTION).name = "PhoneAddons"


func notice(message: String, icon: String):
    var time := Time.get_ticks_msec()
    var deduplication := Config.integer("ui.phone","duplicate_notice_ms",4000,0,60000)
    if not _notices.is_empty() and _notices[0].message == message and time - _notices[0].time < deduplication: return
    _notices.push_front({"message":message, "icon":icon, "time":time})
    var limit := _notice_limit()
    if _notices.size() > limit: _notices.resize(limit)
    if is_instance_valid(_list):
        _render_notices()
    else:
        _unread = mini(_unread + 1, limit)
        _update_badge()

func _notice_limit() -> int:
    return Config.integer("ui.phone","notice_limit",24,1,80)

func _trim_notices() -> void:
    var limit := _notice_limit()
    _unread = mini(_unread,limit)
    if _notices.size() > limit:
        _notices.resize(limit)
        if is_instance_valid(_list): _render_notices()
    _update_badge()


func update_tasks(summary: String, count: int):
    _task_text = summary
    _task_count = count
    if not is_instance_valid(_tasks): return
    _tasks.visible = count > 0
    _tasks.text = summary
    _tasks.tooltip_text = summary + "\nOpen chat tasks"


func _updates():
    var header := U.row(_page, U.SM)
    U.stretch(U.txt(header, "Recent updates", U.BODY, U.DARK, U.HEAVY))
    _all_read = U.button(header, "Clear", _clear_notices, U.FOG, U.PINE, "", U.DENSE)
    _all_read.name = "PhoneClear"
    _tasks = U.button(_page, "", app.open.bind("codex_tasks"), U.MINT, U.PINE, "agent", U.ACTION)
    _tasks.name = "PhoneTasks"
    _tasks.clip_text = true
    _tasks.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    update_tasks(_task_text, _task_count)
    _list = U.col(_page, U.SNUG)
    _render_notices()


func _clear_notices():
    _notices.clear()
    _render_notices()


func _render_notices():
    U.clear(_list)
    _all_read.visible = not _notices.is_empty()
    if _notices.is_empty():
        U.wrap(U.txt(U.sheet(_list, U.WHITE, U.R_CONTROL, U.MD, U.LG), "No recent updates", U.SMALL, U.SOFT))
        return
    for entry in _notices:
        var row := U.row(U.sheet(_list, U.WHITE, U.R_CONTROL, U.MD, U.GAP), U.GAP)
        U.glyph(row, entry.icon, U.ICON_MD, U.PINE)
        U.wrap(U.txt(row, entry.message, U.SMALL))
