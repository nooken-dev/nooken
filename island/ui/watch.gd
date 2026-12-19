extends Node
## The game, wardrobe and shelf share one watch. The native reader sleeps
## when the watch is off and its preview is closed. Only clothing is saved.
const U = preload("res://ui/paint.gd")
const Device = preload("res://people/wristwatch.gd")
const Face = preload("res://ui/watch_face.gd")
const Glance = preload("res://ui/watch_glance.gd")
signal updated

var app
var readings := preload("res://devices/watch_readings.gd").new()
var worn := false
var band := 0
var supported := false
var _timer := Timer.new()
var _clock: Button
var _icon: Button


func setup(controller) -> void:
    app = controller
    app.pages.watch = _page
    supported = app.db.native.has_method("system_vitals")
    app.screen_change.connect(_screen_changed)
    _timer.wait_time = .2
    _timer.ignore_time_scale = true
    _timer.timeout.connect(_poll)
    add_child(_timer)
    var ui = app.ui
    var slot: Control = ui.play_motion.slot(ui.play_bottom)
    _icon = U.button(slot,"",app.open.bind("watch"),U.PAPER,U.INK,"",53,0,21)
    _icon.name = "OpenWatch"
    _icon.tooltip_text = "Puffin Watch    H\nWear to see CPU, memory and free disk space"
    _icon.accessibility_name = _icon.tooltip_text
    ui._style_shortcut(_icon,U.PAPER,21)
    U.anchor(slot,Control.PRESET_BOTTOM_LEFT,Vector2(53,53),Vector2(229,-79))
    U.anchor(U.texture(_icon,ui.badge("watch"),43),Control.PRESET_CENTER,Vector2(43,43))
    var cap := U.key(_icon,"H",U.DARK,U.WHITE)
    cap.name = "Hotkey"
    U.anchor(cap,Control.PRESET_BOTTOM_RIGHT,Vector2(24,23),Vector2(6,6))
    _clock = U.button(ui.play_bottom,"",app.open.bind("watch"),Color("10363bf5"),U.WHITE,"",104,0,31)
    _clock.name = "WatchClock"
    ui._style_shortcut(_clock,Color("10363bf5"),31)
    U.anchor(_clock,Control.PRESET_BOTTOM_LEFT,Vector2(317,104),Vector2(32,-31))
    Glance.new().attach(self,_clock,Glance.CLOCK)
    var strap: Variant = app.db.settings.get("watch_band",0)
    var wear: Variant = app.db.settings.get("watch",false)
    equip(wear is bool and wear,int(strap) if strap is float or strap is int else 0,false)


func refresh_key() -> void:
    var key: String = app.ui.key_hint("watch","H")
    _icon.tooltip_text = "Puffin Watch    " + key + "\nWear to see CPU, memory and free disk space"
    _icon.accessibility_name = _icon.tooltip_text
    var cap: Control = _icon.get_node("Hotkey")
    cap.visible = key.length() in [1,2,3]
    cap.get_child(0).text = key


func equip(on: bool, strap: int = -1, save_now := true) -> void:
    var changed := worn != on
    if strap >= 0: band = clampi(strap,0,Device.STRAPS.size()-1)
    worn = on
    app.stage.player.set_watch(worn,band)
    app.db.settings.watch = worn
    app.db.settings.watch_band = band
    refresh_hud(not app.ui.teaching() or app.ui.tutorial.step >= app.ui.Tutorial.Step.PHONE)
    _sync()
    if worn: app.stage.player.watch_levels(readings.levels)
    if app.mode == "watch": app.stage.player_action = "watch" if worn else ""
    updated.emit()
    if changed and app.feeds.nested: app.monitors.workspace.refresh_dock()
    if save_now and not app.db.persist("settings",app.db.settings):
        app.toast("Watch changed for this session. Couldn’t save the outfit.","help")

func refresh_hud(on: bool) -> void:
    app.ui._reveal(app.ui.clock, on and not worn)
    app.ui._reveal(_icon, on and not worn)
    app.ui._reveal(_clock, on and worn)


func _screen_changed(_was: String, _page_name: String) -> void:
    _sync()


func _sync() -> void:
    if supported and (worn or app.mode == "watch"):
        if _timer.is_stopped():
            _timer.start()
            _poll()
    else:
        stop()


func stop() -> void:
    if _timer.is_stopped(): return
    _timer.stop()
    app.db.native.stop_system_vitals()
    readings.reset()


func _poll() -> void:
    var packet: Variant = JSON.parse_string(app.db.native.system_vitals())
    if not readings.read(packet if packet is Dictionary else {},Time.get_ticks_msec()): return
    if worn: app.stage.player.watch_levels(readings.levels)
    updated.emit()


func _page(_args: Dictionary) -> void:
    app.stage.player_action = "watch" if worn else ""
    app.ui.dim(.22)
    var face := Face.new()
    app.ui.overlay.add_child(face)
    face.setup(self,app.back)
    U.anchor(face,Control.PRESET_CENTER_LEFT,Face.EXTENT,Vector2(86,0))
    U.pop(face,Vector2(-35,30),.23)


func dock_button(row: Control, dock, compact: bool) -> void:
    var button := U.button(row,"",_open_dock.bind(dock),U.GHOST,U.WHITE,"",dock.ITEM,0,12)
    button.name = "DockWatch"
    button.custom_minimum_size.x = dock.ITEM if compact else 213.
    Glance.new().attach(self,button,Glance.COMPACT if compact else Glance.DESK)


func _open_dock(dock) -> void:
    if not dock._menu("WatchMenu"): return
    dock.menu.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
    var face := Face.new()
    dock.menu.add_child(face)
    face.setup(self,dock.dismiss)
    dock._position_menu(dock.bar.find_child("DockWatch",true,false))
