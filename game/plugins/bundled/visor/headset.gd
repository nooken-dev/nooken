extends Node
## The headset owns the wearable and the controls that reveal 3D app views.
const U := preload("res://ui/paint.gd")
const Config := U.Config
const Visor := preload("res://plugins/bundled/visor/visor.gd")
const ID := "puffin.visor"
const ACCESSORY := &"puffin.visor"

var _app
var _active := false
var _preview_actor
var _preview_button: Button


func activate(controller, manager) -> void:
    _app = controller
    _active = true
    manager.add_hook(ID, &"desktop_start_hint", _start_hint)
    manager.add_hook(ID, &"devices_header", _devices_header)
    manager.add_hook(ID, &"before_desktop_shortcut", _shortcut)
    manager.add_hook(ID, &"hud_actions", _hud_actions)
    manager.add_hook(ID, &"hud_action", _hud_action)
    manager.add_hook(ID, &"hud_shortcut_built", _hud_shortcut_built)
    manager.add_hook(ID, &"hud_keys_changed", _refresh_shortcut)
    manager.add_hook(ID, &"wardrobe_controls", _wardrobe_controls)
    manager.add_hook(ID, &"wardrobe_preview", _wardrobe_preview)
    manager.add_hook(ID, &"wardrobe_apply", _wardrobe_apply)
    manager.add_hook(ID, &"outfit_values", _outfit_values)
    manager.add_hook(ID, &"outfit_validate", _outfit_validate)
    manager.add_hook(ID, &"outfit_apply", _wardrobe_apply)
    manager.add_hook(ID, &"guide_keys", _guide_keys)
    _app.monitors.set_spatial_equipment(equip)
    var saved: Variant = Config.preferred(_app.db.settings, "preferences.controls", "visor", false)
    equip(saved is bool and saved, false, false)
    _refresh_surfaces()


func deactivate() -> void:
    _active = false
    _app.stage.player.detach_accessory(ACCESSORY)
    if is_instance_valid(_preview_actor): _preview_actor.detach_accessory(ACCESSORY)
    _app.monitors.set_spatial_equipment(Callable())
    _refresh_surfaces()


func _devices_header(directory) -> void:
    var state := L10n.text("Equipped") if _app.monitors.wearing_visor() else L10n.text("Ready for Work Focus")
    directory.plugin_device(ID, L10n.text("VR Headset"), state, "visor").name = "DeviceHeadset"


func draw_plugin_settings(page, parent: Control) -> void:
    var worn: bool = _app.monitors.wearing_visor()
    var card: VBoxContainer = page.section(parent, L10n.text("Headset"))
    var wear := func():
        equip(not _app.monitors.wearing_visor())
        return _app.monitors.wearing_visor()
    page.preference(card, L10n.text("Wear headset"), L10n.text("See and arrange live app screens on the island."), worn,
        wear, Config.prefers_file("preferences.controls", "visor")).name = "WearHeadset"


func equip(equipped: bool, save_now := true, record_choice := true) -> bool:
    if not _active or not _fit(_app.stage.player, equipped): return false
    var changed: bool = _app.monitors.wearing_visor() != equipped
    _app.monitors.set_spatial_view(equipped)
    _refresh_shortcut()
    if record_choice and changed:
        _app.db.settings.visor = equipped
        if save_now: _app.db.remember()
    return true


func _fit(actor, equipped: bool) -> bool:
    if not equipped:
        actor.detach_accessory(ACCESSORY)
        return true
    if actor.kind != "player": return false
    if actor.get_accessory(ACCESSORY): return true
    var visor := Visor.new()
    if not actor.attach_accessory(ACCESSORY, &"Head", visor, true):
        visor.free()
        return false
    visor.show()
    return true


func _refresh_surfaces() -> void:
    if not _app.initialized or _app.busy: return
    _app.ui.shortcuts.refresh_plugins()
    if _app.mode in ["style", "help"]: _app.redraw()


func _start_hint() -> Array:
    return [L10n.text("F8 opens apps. Press V to put on or take off the VR headset."), "visor"]


func _shortcut(event: InputEventKey) -> bool:
    var desk = _app.monitors
    if not _active or event.keycode != KEY_V or event.get_modifiers_mask() or _app.carry.source \
            or desk.mode not in [desk.Mode.WALK, desk.Mode.EDIT]:
        return false
    _toggle()
    return true


func _toggle() -> void:
    var wearing: bool = not _app.monitors.wearing_visor()
    if not equip(wearing): return
    _app.sound.cue("switch")
    if _app.ui.teaching(): return
    if wearing:
        var visible_here: bool = _app.monitors.screens.values().any(func(screen): return screen.visible)
        var hint: String = _app.ui.key_hint("screens", "F8")
        _app.toast(L10n.text("Headset on    ·    Drag a screen to move it") if visible_here else L10n.text("Headset on    ·    Apps and screen layout    ") + hint, "visor")
    else:
        _app.toast(L10n.text("Headset off"), "check")


func _hud_actions() -> Dictionary:
    return {"visor": [L10n.text("VR Headset"), "visor", "V", "device"]} if _active else {}


func _hud_action(id: String) -> bool:
    if not _active or id != "visor": return false
    _toggle()
    return true


func _hud_shortcut_built(id: String, button: Button) -> void:
    if id != "visor" or not _active: return
    button.name = "ToggleVisor"
    _paint_shortcut(button)


func _refresh_shortcut() -> void:
    var button: Button = _app.ui.shortcuts.button_for("visor")
    if is_instance_valid(button) and _active: _paint_shortcut(button)


func _paint_shortcut(button: Button) -> void:
    var wearing: bool = _app.monitors.wearing_visor()
    var label := L10n.text("Take off the VR headset") if wearing else L10n.text("Wear the VR headset to see 3D apps")
    var key: String = _app.ui.key_hint("visor", "V")
    button.accessibility_name = label + ("    " + key if key else "")
    button.tooltip_text = button.accessibility_name + _app.ui.shortcuts.EDIT_HINT
    _app.ui._style_shortcut(button, U.MINT if wearing else U.PAPER, U.R_CARD,
        &"hud.shortcut_active_hover" if wearing else &"hud.shortcut_hover")


func _wardrobe_controls(wardrobe, row: Control, draft: Dictionary) -> void:
    if not _active: return
    if not draft.has("visor"): draft.visor = _app.monitors.wearing_visor()
    _preview_button = U.button(row, L10n.text("VR headset"), _try_on.bind(wardrobe, draft), U.FOG, U.INK, _app.ui.badge("visor"))
    _preview_button.name = "PreviewVisor"
    wardrobe.style_accessory(_preview_button)


func _try_on(wardrobe, draft: Dictionary) -> void:
    draft.visor = _preview_button.button_pressed
    wardrobe.refresh_preview()


func _wardrobe_preview(actor, draft: Dictionary) -> void:
    if not _active or not is_instance_valid(_preview_button): return
    _preview_actor = actor
    var wearing: bool = draft.get("visor", false)
    _fit(actor, wearing)
    _preview_button.set_pressed_no_signal(wearing)
    _preview_button.tooltip_text = L10n.text("Take off the headset") if wearing else L10n.text("Wear to see virtual screens on the island")


func _wardrobe_apply(draft: Dictionary) -> void:
    if _active and draft.has("visor"): equip(draft.visor, false)


func _outfit_values(result: Dictionary) -> void:
    if _active: result.visor = _app.monitors.wearing_visor()


func _outfit_validate(key: String, value: Variant) -> Dictionary:
    if not _active or key != "visor" or not value is bool: return {}
    var desk = _app.monitors
    if not value and desk.wearing_visor() and (desk.spatial.busy() or desk.mode in [desk.Mode.EDIT, desk.Mode.PICK]
            or (desk.mode == desk.Mode.USE and not desk.close_up)):
        return {"error": L10n.text("Leave the spatial screen before removing the headset.")}
    return {"value": value}


func _guide_keys(chapter: String) -> Array:
    if not _active or chapter != "PC apps": return []
    var wear: String = _app.ui.key_hint("visor", "V")
    if _app.feeds.nested:
        var screens: String = _app.ui.key_hint("screens", "F8")
        return [[wear + "   /   " + screens, L10n.text("Wear your headset, then arrange 3D screens.")]]
    return [[wear, L10n.text("Wear or remove the VR headset on the island.")],
        [L10n.text("Drag"), L10n.text("Move a 3D screen. Scroll as you drag for depth.")],
        [L10n.text("Edges"), L10n.text("Drag an edge or corner to resize a screen.")],
        [L10n.text("Right drag"), L10n.text("Turn a screen. Hold Shift and drag vertically to tilt up to 20°.")]]
