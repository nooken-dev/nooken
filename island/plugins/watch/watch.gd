extends Node
## The island, wardrobe and dock share one watch and one metrics sampler.
const U = preload("res://ui/paint.gd")
const Config = U.Config
const Device = preload("res://plugins/watch/wristwatch.gd")
const Face = preload("res://plugins/watch/watch_face.gd")
const Glance = preload("res://plugins/watch/watch_glance.gd")
const CLOCK_COLOR := &"watch.clock_background"
const ID := "puffin.watch"
const ACCESSORY := &"puffin.watch"
const WRIST_POSE := "inspect_wrist"
signal updated

var app
var _plugins
var readings := preload("res://plugins/watch/watch_readings.gd").new()
var worn := false
var band := 0
var supported := false
var _timer := Timer.new()
var _clock: Button
var _icon: Button
var _icon_art: TextureRect
var _dock_control: Button
var _preview_actor
var _preview_button: Button
var _active := false


func activate(controller, manager) -> void:
    app = controller
    _plugins = manager
    _active = true
    manager.register_page(ID,"watch",_page)
    supported = _plugins.metrics_supported()
    app.screen_change.connect(_screen_changed)
    _timer.ignore_time_scale = true
    _timer.timeout.connect(_poll)
    add_child(_timer)
    var ui = app.ui
    var slot: Control = ui.play_motion.slot(ui.play_bottom)
    manager.own(ID,slot)
    _icon = U.button(slot,"",app.open.bind("watch"),U.PAPER,U.INK,"",0,0,21)
    _icon.name = "OpenWatch"
    ui._style_shortcut(_icon,U.PAPER,21)
    _icon_art = U.texture(_icon,null,0.)
    U.bind_appearance(_icon_art,^"texture",ui.badge.bind("watch"))
    var cap := U.key(_icon,"H",U.DARK,U.WHITE)
    cap.name = "Hotkey"
    U.anchor(cap,Control.PRESET_BOTTOM_RIGHT,Vector2(24,23),Vector2(6,6))
    _clock = U.button(ui.play_bottom,"",app.open.bind("watch"),CLOCK_COLOR,U.WHITE,"",104,0,31)
    _clock.name = "WatchClock"
    U.anchor(_clock,Control.PRESET_BOTTOM_LEFT,Vector2(317,104),Vector2(32,-31))
    Glance.new().attach(self,_clock,Glance.CLOCK)
    manager.own(ID,_clock)
    manager.add_hook(ID,&"island_shortcut",_shortcut)
    manager.add_hook(ID,&"hud_clock",_show_clock)
    manager.add_hook(ID,&"hud_keys_changed",refresh_key)
    manager.add_hook(ID,&"hud_actions",_hud_actions)
    manager.add_hook(ID,&"dock_state",_dock_state)
    manager.add_hook(ID,&"dock_item",_dock_item)
    manager.add_hook(ID,&"wardrobe_controls",_wardrobe_controls)
    manager.add_hook(ID,&"wardrobe_preview",_wardrobe_preview)
    manager.add_hook(ID,&"wardrobe_apply",_wardrobe_apply)
    manager.add_hook(ID,&"devices_header",_devices_header)
    manager.add_hook(ID,&"find_tools",_find_tool)
    manager.add_hook(ID,&"guide_keys",_guide_keys)
    manager.add_hook(ID,&"outfit_values",_outfit_values)
    manager.add_hook(ID,&"outfit_choices",_outfit_choices)
    manager.add_hook(ID,&"outfit_validate",_outfit_validate)
    manager.add_hook(ID,&"outfit_apply",_outfit_apply)
    Config.watch(self,["ui.watch"],_apply_config)
    Config.watch(self,["preferences.appearance","profile"],_read_equipment)
    _apply_config()
    refresh_key()
    _read_equipment()
    if app.initialized: _refresh_surfaces()


func deactivate() -> void:
    _active = false
    if app.screen_change.is_connected(_screen_changed): app.screen_change.disconnect(_screen_changed)
    stop()
    _icon.get_parent().hide()
    _clock.hide()
    if is_instance_valid(_dock_control):
        _dock_control.hide()
        _dock_control.queue_free()
    app.stage.player.detach_accessory(ACCESSORY)
    if is_instance_valid(_preview_actor): _preview_actor.detach_accessory(ACCESSORY)
    if is_instance_valid(_preview_button) and _preview_button.get_parent():
        _preview_button.get_parent().remove_child(_preview_button)
        _preview_button.queue_free()
    if app.stage.player_action == WRIST_POSE: app.stage.player_action = ""
    app.ui.refresh_clock()
    if app.initialized and not app.busy: _refresh_surfaces()


func _refresh_surfaces() -> void:
    app.ui.shortcuts.refresh_plugins()
    if app.feeds.nested:
        var dock = app.monitors.workspace.dock
        if not _active and is_instance_valid(dock.menu) and dock.menu.name == "WatchMenu": dock.dismiss()
        app.monitors.workspace.refresh_dock()
    if app.mode in ["devices","style","help"]: app.redraw()


func _read_equipment() -> void:
    if not _active: return
    var strap: Variant = Config.preferred(app.db.settings,"preferences.appearance","watch_band",0)
    var wear: Variant = Config.preferred(app.db.settings,"preferences.appearance","watch",false)
    equip(wear is bool and wear,int(strap) if strap is float or strap is int else 0,false,false)


func _apply_config() -> void:
    if not _active: return
    _timer.wait_time = Config.number("ui.watch","poll_seconds",.2,.1,1.25)
    var side := Config.integer("ui.watch","shortcut_size_px",53,38,70)
    var icon_size := minf(side - 8.,Config.integer("ui.watch","shortcut_icon_size_px",43,20,62))
    _icon.custom_minimum_size = Vector2.ONE * side
    U.anchor(_icon.get_parent(),Control.PRESET_BOTTOM_LEFT,Vector2.ONE * side,Vector2(229,-79))
    _icon_art.custom_minimum_size = Vector2.ONE * icon_size
    U.anchor(_icon_art,Control.PRESET_CENTER,_icon_art.custom_minimum_size)
    var clock_color = U.config_color("ui.watch","clock_background",CLOCK_COLOR)
    app.ui._style_shortcut(_clock,clock_color,31,&"watch.clock_hover_background")
    if app.mode == "watch":
        app.ui.set_backdrop_opacity(Config.number("ui.watch","backdrop_opacity",.22,0.,1.))
    updated.emit()


func refresh_key() -> void:
    if not _active: return
    var key: String = app.ui.key_hint("watch","H")
    _icon.tooltip_text = "Puffin Watch    " + key + "\nWear to see CPU, memory and free disk space"
    _icon.accessibility_name = _icon.tooltip_text
    var cap: Control = _icon.get_node("Hotkey")
    cap.visible = key.length() in [1,2,3]
    cap.get_child(0).text = key
    updated.emit()


func equip(on: bool, strap: int = -1, save_now := true, record_choice := true) -> void:
    if not _active: return
    if record_choice:
        if Config.prefers_file("preferences.appearance","watch"): on = worn
        else: app.db.settings.watch = on
        if Config.prefers_file("preferences.appearance","watch_band"): strap = -1
        else: app.db.settings.watch_band = clampi(strap,0,Device.STRAPS.size()-1) if strap >= 0 else band
    var changed := worn != on
    if strap >= 0: band = clampi(strap,0,Device.STRAPS.size()-1)
    worn = on
    _dress_actor(app.stage.player,worn)
    app.ui.refresh_clock()
    _sync()
    if app.mode == "watch": app.stage.player_action = WRIST_POSE if worn else ""
    updated.emit()
    if changed and app.feeds.nested: app.monitors.workspace.refresh_dock()
    if save_now and not app.db.persist("settings",app.db.settings):
        app.toast("Watch changed for this session. Couldn’t save the outfit.","help")

func _show_clock(on: bool) -> bool:
    if not _active: return false
    app.ui._reveal(_icon, on and not worn)
    app.ui._reveal(_clock, on and worn)
    return worn


func _shortcut(event: InputEventKey) -> bool:
    if not _active or event.keycode != KEY_H or event.get_modifiers_mask() or app.carry.source: return false
    if app.mode == "watch": app.back()
    elif not app.mode: app.open("watch")
    else: return false
    return true


func _hud_actions() -> Dictionary:
    return {"watch":["Watch","watch","H","device"]} if _active else {}


func _dress_actor(actor, equip_watch: bool) -> void:
    if not equip_watch:
        actor.detach_accessory(ACCESSORY)
        return
    var device: Device = actor.get_accessory(ACCESSORY)
    if not device:
        device = Device.new()
        if not actor.attach_accessory(ACCESSORY,&"ForearmL",device):
            device.free()
            return
    device.show()
    device.strap(band)
    device.levels(readings.levels)


func _screen_changed(_was: String, _page_name: String) -> void:
    _sync()


func _sync() -> void:
    if _active and supported and (worn or app.mode == "watch"):
        if _timer.is_stopped():
            _timer.start()
            _poll()
    else:
        stop()


func stop() -> void:
    if _timer.is_stopped(): return
    _timer.stop()
    _plugins.release_system_metrics(ID)
    readings.reset()


func _poll() -> void:
    if not readings.read(_plugins.system_metrics(ID),Time.get_ticks_msec()): return
    if worn:
        var device: Device = app.stage.player.get_accessory(ACCESSORY)
        if device: device.levels(readings.levels)
    updated.emit()


func _page(_args: Dictionary) -> void:
    app.stage.player_action = WRIST_POSE if worn else ""
    app.ui.dim(Config.number("ui.watch","backdrop_opacity",.22,0.,1.))
    var face := Face.new()
    app.ui.overlay.add_child(face)
    face.setup(self,app.back)
    U.anchor(face,Control.PRESET_CENTER_LEFT,Face.EXTENT,Vector2(86,0))
    app.ui.set_window_panel(face)


func _dock_state() -> bool:
    return _active and worn


func _dock_item(key: String, row: Control, dock, compact: bool) -> void:
    if key != "watch" or not _dock_state(): return
    var button := U.button(row,"",_open_dock.bind(dock),U.GHOST,U.WHITE,"",dock.item_size,0,12)
    button.name = "DockWatch"
    button.custom_minimum_size.x = dock.item_size if compact else 213.
    _dock_control = button
    Glance.new().attach(self,button,Glance.COMPACT if compact else Glance.DESK)


func _open_dock(dock) -> void:
    if not dock._menu("WatchMenu"): return
    dock.menu.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
    var face := Face.new()
    dock.menu.add_child(face)
    face.setup(self,dock.dismiss)
    dock._position_menu(dock.bar.find_child("DockWatch",true,false))


func _wardrobe_controls(wardrobe, row: Control, draft: Dictionary) -> void:
    if not _active: return
    if not draft.has("watch"): draft.watch = worn
    _preview_button = U.button(row,"Watch",_toggle_preview.bind(wardrobe,draft),U.FOG,U.INK,app.ui.badge("watch"))
    _preview_button.name = "PreviewWatch"
    wardrobe.style_accessory(_preview_button)


func _toggle_preview(wardrobe, draft: Dictionary) -> void:
    draft.watch = _preview_button.button_pressed
    wardrobe.preview_pose(WRIST_POSE,1.8 if draft.watch else 0.)
    wardrobe.refresh_preview()


func _wardrobe_preview(actor, draft: Dictionary) -> void:
    if not _active: return
    _preview_actor = actor
    var trying_watch: bool = draft.get("watch",worn)
    _dress_actor(actor,trying_watch)
    _preview_button.set_pressed_no_signal(trying_watch)
    _preview_button.tooltip_text = "Take off the watch" if trying_watch else "Wear to see CPU, memory and disk space"


func _wardrobe_apply(draft: Dictionary) -> void:
    if _active and draft.has("watch"): equip(draft.watch,-1,false)


func _devices_header(header: Control) -> void:
    if not _active: return
    var button := U.button(header,"Puffin Watch",app.open.bind("watch"),U.FOG,U.INK,app.ui.badge("watch"),43)
    button.name = "DeviceWatch"
    button.tooltip_text = "CPU, memory and disk space    " + app.ui.key_hint("watch","H")
    header.move_child(button,header.get_child_count()-2)


func _find_tool() -> Array:
    if not _active: return []
    return ["Puffin Watch","watch","watch","wear smartwatch CPU RAM memory storage disk space health system monitor"]


func _guide_keys(chapter: String) -> Array:
    if not _active or chapter != "Explore": return []
    return [app.ui.key_hint("watch","H"),"Check Puffin Watch for CPU, memory and disk space."]


func _outfit_values(outfit: Dictionary) -> void:
    if not _active: return
    outfit.watch = worn
    outfit.watch_band = Device.STRAPS[band]


func _outfit_choices(choices: Dictionary) -> void:
    if _active: choices.watch_band = Device.STRAPS


func _outfit_validate(key: String, value: Variant) -> Variant:
    if not _active: return null
    if key == "watch":
        return {"value":value} if value is bool else {"error":"Watch must be a boolean."}
    if key == "watch_band":
        if value is String and value.length() <= 48:
            for i in Device.STRAPS.size():
                if value.strip_edges().nocasecmp_to(Device.STRAPS[i]) == 0: return {"value":i}
        return {"error":"Unknown watch band. Read puffin_settings for the available names."}
    return null


func _outfit_apply(changes: Dictionary) -> void:
    if _active and (changes.has("watch") or changes.has("watch_band")):
        equip(changes.get("watch",worn),changes.get("watch_band",-1),false)
