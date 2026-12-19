extends Node
## Integrate the pendant into the island HUD, Devices, Find, and Outfits.
const U := preload("res://ui/paint.gd")
const Config := U.Config
const Pendant := preload("res://plugins/tailscale/pendant.gd")
const Glance := preload("res://plugins/tailscale/glance.gd")
const DevicePanel := preload("res://plugins/tailscale/panel.gd")
const Client := preload("res://plugins/tailscale/client.gd")
const ID := "puffin.tailscale"
const PAGE := "tailscale"
const APP_BADGE := "tailscale_app"
const PREFERENCES := "preferences.appearance"
const EQUIPMENT := "tailscale_pendant"

signal equipped

var app
var client := Client.new()
var worn := false
var _active := false
var _timer := Timer.new()
var _widget: Button
var _glance: Glance
var _summary: Label
var _toggle: Button
var _copy: Button
var _shortcut: Button
var _preview_actor
var _preview_button: Button


func activate(controller, manager) -> void:
    app = controller
    _active = true
    client.command_service = app.service
    add_child(client)
    add_child(_timer)
    _timer.ignore_time_scale = true
    _timer.timeout.connect(client.refresh)
    client.changed.connect(_update_widget)
    client.action_done.connect(func(message: String, failed: bool):
        if app.mode != PAGE: app.toast(message, "help" if failed else APP_BADGE))
    app.screen_change.connect(_screen_changed)
    manager.register_page(ID, PAGE, _page)
    manager.add_hook(ID, &"hud_clock", _show_widget)
    manager.add_hook(ID, &"hud_actions", func(): return {PAGE: ["Tailscale", APP_BADGE, "", "device"]} if _active else {})
    manager.add_hook(ID, &"devices_header", _devices_header)
    manager.add_hook(ID, &"find_tools", func(): return ["Tailscale", APP_BADGE, PAGE, "tailnet VPN addresses IP MagicDNS Taildrop SSH network pendant"])
    manager.add_hook(ID, &"wardrobe_controls", _wardrobe_controls)
    manager.add_hook(ID, &"wardrobe_preview", _wardrobe_preview)
    manager.add_hook(ID, &"wardrobe_apply", _wardrobe_apply)
    var ui = app.ui
    var quick: Control = ui.play_motion.slot(ui.play_bottom)
    manager.own(ID, quick)
    _shortcut = U.button(quick, "", app.open.bind(PAGE), U.PAPER, U.INK, "", U.ACTION, 0)
    _shortcut.name = "OpenTailscale"
    _shortcut.tooltip_text = "Open Tailscale"
    _shortcut.accessibility_name = _shortcut.tooltip_text
    ui._style_shortcut(_shortcut, U.PAPER, U.R_CONTROL)
    var icon := U.texture(_shortcut, ui.badge(APP_BADGE), U.ICON_XL)
    U.anchor(icon, Control.PRESET_CENTER)
    U.watch_palette(_shortcut, _place_shortcut)
    ui.widgets.item_rect_changed.connect(_place_shortcut, CONNECT_DEFERRED)
    ui.widgets.visibility_changed.connect(_place_shortcut, CONNECT_DEFERRED)
    _place_shortcut()
    _widget = ui.widgets.create_card(PAGE, "Tailscale", app.open.bind(PAGE))
    manager.own(ID, _widget)
    _widget.name = "TailscaleWidget"
    _glance = Glance.new()
    _widget.add_child(_glance)
    U.fill(_glance)
    _glance.anchor_right = 0
    U.bind_appearance(_glance, ^"offset_right", U.px.bind(U.WIDGET_LEADING))
    var body := U.col(_widget, U.XXS, BoxContainer.ALIGNMENT_CENTER)
    U.fill(body)
    U.inset_x(body, U.WIDGET_LEADING, U.XXL)
    U.txt(body, "Tailscale", U.LEAD, &"hud_widgets.ink", U.HEAVY)
    _summary = U.trim(U.txt(body, "", U.CAPTION, &"hud_widgets.muted"))
    _summary.name = "TailscaleWidgetStatus"
    var row := U.row(body, U.SNUG)
    _toggle = U.button(row, "Connect", client.toggle, &"hud_widgets.chip", &"hud_widgets.ink", "", U.MINI, U.SM, U.R_CHIP, U.MICRO)
    _toggle.name = "TailscaleWidgetToggle"
    _copy = U.button(row, "Copy IP", _copy_local, &"hud_widgets.chip", &"hud_widgets.ink", "", U.MINI, U.SM, U.R_CHIP, U.MICRO)
    _copy.name = "TailscaleWidgetCopy"
    for button: Button in [_toggle, _copy]:
        button.focus_mode = Control.FOCUS_ALL
        U.stretch(button)
        ui.widgets._accept_drops(button)
    Config.watch(self, ["ui.tailscale"], _configure_poll)
    Config.watch(self, [PREFERENCES, "profile"], _read_equipment)
    _configure_poll()
    _read_equipment()
    _update_widget()
    if app.initialized: _refresh_surfaces()


func deactivate() -> void:
    _active = false
    app.screen_change.disconnect(_screen_changed)
    _timer.stop()
    client.stop()
    _widget.hide()
    _shortcut.get_parent().hide()
    app.stage.player.detach_accessory(ID)
    if is_instance_valid(_preview_actor): _preview_actor.detach_accessory(ID)
    if is_instance_valid(_preview_button): _preview_button.hide()
    app.ui.widgets.reflow()
    if app.initialized: _refresh_surfaces()


func _refresh_surfaces() -> void:
    app.ui.shortcuts.refresh_plugins()
    if app.mode in ["devices", "style"] and not app.busy: app.redraw()


func _configure_poll() -> void:
    _timer.wait_time = Config.number("ui.tailscale", "poll_seconds", 8., 2., 60.)
    if not _timer.is_stopped(): _timer.start()


func _screen_changed(_was: String, page: String) -> void:
    _sync_poll(page == PAGE)


func _sync_poll(opening := false) -> void:
    if not _active or not (worn or app.mode == PAGE):
        _timer.stop()
        return
    if opening or _timer.is_stopped():
        _timer.start()
        client.refresh()


func _show_widget(show_controls: bool) -> bool:
    app.ui._reveal(_shortcut, _active and show_controls and not worn)
    app.ui._reveal(_widget, _active and show_controls and worn)
    return false


func _place_shortcut() -> void:
    if not _active: return
    var widgets: Control = app.ui.widgets
    var bottom := -145.
    if widgets.visible:
        bottom = minf(bottom, widgets.offset_top - widgets.get_theme_constant("separation"))
    U.anchor(_shortcut.get_parent(), Control.PRESET_BOTTOM_LEFT, Vector2.ONE * U.px(U.LARGE), Vector2(U.px(U.SECTION),bottom))


func _update_widget() -> void:
    _summary.text = client.status_label()
    var connected := client.state == "Running"
    U.font_color(_summary, &"hud_widgets.online" if connected else &"hud_widgets.muted")
    var total := client.peers.size()
    var online := 0
    for peer in client.peers:
        if peer.online: online += 1
    _glance.readings(connected, online, total)
    _widget.tooltip_text = "Tailscale · %s" % _summary.text
    if connected: _widget.tooltip_text += "\n%d of %d devices online" % [online, total]
    _widget.accessibility_name = _widget.tooltip_text
    _toggle.text = "Disconnect" if connected else ("Sign in" if client.state == "NeedsLogin" else "Connect")
    _toggle.disabled = not client.can_toggle()
    _copy.disabled = client.local.get("ips", []).is_empty()
    var device: Pendant = app.stage.player.get_accessory(ID)
    if device: device.connected(connected)


func _page(_args: Dictionary) -> void:
    app.ui.dim()
    var panel := DevicePanel.new()
    app.ui.overlay.add_child(panel)
    panel.setup(self)
    app.ui.set_window_panel(panel)


func _devices_header(header: Control) -> void:
    if not _active: return
    var button := U.button(header, "Tailscale", app.open.bind(PAGE), U.FOG, U.INK, app.ui.badge(APP_BADGE))
    header.move_child(button, header.get_child_count() - 2)


func _copy_local() -> void:
    var addresses: PackedStringArray = client.local.get("ips", PackedStringArray())
    if addresses: copy(addresses[0], "Tailscale IP")


func copy(value: String, label: String, toast := true) -> void:
    if not value: return
    DisplayServer.clipboard_set(value)
    if toast: app.toast("%s copied." % label, APP_BADGE)


func _read_equipment() -> void:
    var value: Variant = Config.preferred(app.db.settings, PREFERENCES, EQUIPMENT, false)
    _equip(value is bool and value)


func managed() -> bool:
    return Config.prefers_file(PREFERENCES, EQUIPMENT)


func equip(on: bool, save_now := true) -> void:
    if not _active or managed(): return
    app.db.settings[EQUIPMENT] = on
    _equip(on)
    if save_now and not app.db.persist("settings", app.db.settings):
        app.toast("Pendant changed for this session. Couldn’t save the outfit.", "help")


func _equip(on: bool) -> void:
    worn = on
    _dress(app.stage.player, worn)
    app.ui.refresh_clock()
    _sync_poll()
    equipped.emit()


func _dress(actor, on: bool) -> void:
    if not on:
        actor.detach_accessory(ID)
        return
    var device: Pendant = actor.get_accessory(ID)
    if not device:
        device = Pendant.new()
        if not actor.attach_accessory(ID, &"Body", device):
            device.free()
            return
    device.connected(client.state == "Running")


func _wardrobe_controls(wardrobe, row: Control, draft: Dictionary) -> void:
    if not _active: return
    if not draft.has(EQUIPMENT): draft[EQUIPMENT] = worn
    var toggle := func():
        draft[EQUIPMENT] = _preview_button.button_pressed
        wardrobe.refresh_preview()
    _preview_button = U.button(row, "Pendant", toggle, U.FOG, U.INK, app.ui.badge(PAGE))
    _preview_button.name = "PreviewTailscalePendant"
    wardrobe.style_accessory(_preview_button)
    _preview_button.disabled = managed()


func _wardrobe_preview(actor, draft: Dictionary) -> void:
    if not _active: return
    _preview_actor = actor
    var fitting: bool = draft.get(EQUIPMENT, worn)
    _dress(actor, fitting)
    _preview_button.set_pressed_no_signal(fitting)
    _preview_button.tooltip_text = "Take off the pendant" if fitting else "Wear the Tailscale pendant"


func _wardrobe_apply(draft: Dictionary) -> void:
    if draft.has(EQUIPMENT): equip(draft[EQUIPMENT], false)
