extends PanelContainer

const U := preload("res://ui/paint.gd")
const Client := preload("res://plugins/tailscale/client.gd")
const CARD := &"tailscale.card"
const ONLINE := &"tailscale.online"
const IDLE := &"tailscale.idle"
const PROBLEM := &"tailscale.problem"

var _plugin
var _client: Client
var _source: Label
var _local_name: Label
var _local_address: Label
var _state: Label
var _toggle: Button
var _wear: Button
var _local_ip: Button
var _local_ip6: Button
var _local_dns: Button
var _devices_tab: Button
var _settings_tab: Button
var _devices: HBoxContainer
var _settings: ScrollContainer
var _settings_body: VBoxContainer
var _setting_controls: Array[BaseButton] = []
var _shown_settings: Array = []
var _list_scroll: ScrollContainer
var _device_list: VBoxContainer
var _peer_rows: Dictionary[String, Button] = {}
var _search: LineEdit
var _selection := ""
var _shown_devices: Array[Dictionary] = []
var _list_hint: Label
var _empty: Label
var _detail: VBoxContainer
var _device_name: Label
var _device_state: Label
var _device_dns: Label
var _dns_row: HBoxContainer
var _addresses: VBoxContainer
var _shown_addresses := PackedStringArray()
var _send: Button
var _receive: Button
var _login: LineEdit
var _ssh: Button
var _ssh_tailscale: Button
var _activity: Label
var _feedback: Label
var _cancel_transfer: Button


func setup(plugin) -> void:
    name = "TailscalePanel"
    _plugin = plugin
    _client = plugin.client
    add_theme_stylebox_override("panel", U.plate(&"tailscale.surface", 26, 22, 18))
    var body := U.col(self, 12)
    var header := U.row(body, 12)
    U.texture(header, plugin.app.ui.badge("tailscale_app"), 49)
    var title := U.col(header, 1)
    U.stretch(title)
    U.txt(title, "Tailscale", 32, U.INK, 950)
    _source = U.trim(U.txt(title, "", 14, IDLE, 730))
    _wear = U.button(header, "Wear pendant", func(): _plugin.equip(not _plugin.worn), U.FOG, U.INK, "", 37, 12, 12, 14)
    _wear.name = "WearTailscalePendant"
    U.round_btn(header, "close", "Close Tailscale", plugin.app.back, 37, U.FOG, U.INK)

    var summary := U.row(U.sheet(body, CARD, 18, 16, 12), 8)
    var local_details := U.col(summary, 1)
    U.stretch(local_details)
    _local_name = U.trim(U.txt(local_details, "This device", 20, U.INK, 920))
    _state = U.trim(U.txt(local_details, "", 14, ONLINE, 840))
    _local_address = U.trim(U.txt(local_details, "", 14, IDLE, 740))
    _local_ip = _button(summary, "Copy IP", func():
        _plugin.copy(_client.local.ips[0], "Tailscale IP"))
    _local_ip.name = "TailscaleCopyLocalIP"
    _local_ip6 = _button(summary, "Copy IPv6", func(): _plugin.copy(_ipv6(), "Tailscale IPv6"))
    _local_dns = _button(summary, "Copy name", func(): _plugin.copy(_client.local.dns, "MagicDNS name"))
    _toggle = U.button(summary, "Connect", _client.toggle, U.PINE, U.WHITE, "", 38, 13, 12, 14)
    _toggle.name = "TailscaleToggle"

    var toolbar := U.row(body, 8)
    _devices_tab = _button(toolbar, "Devices", _show_settings.bind(false))
    _devices_tab.toggle_mode = true
    _settings_tab = _button(toolbar, "Settings", _show_settings.bind(true))
    _settings_tab.name = "TailscaleSettings"
    _settings_tab.toggle_mode = true
    for tab: Button in [_devices_tab, _settings_tab]: _selection_styles(tab, 11)
    U.gap(toolbar)
    _receive = _button(toolbar, "Receive files", _receive_files)
    _receive.tooltip_text = "Save files waiting in your Taildrop inbox"
    _receive.name = "TailscaleReceiveFiles"
    _button(toolbar, "Refresh", func(): _client.refresh(_settings.visible)).name = "TailscaleRefresh"

    _build_devices(body)
    _settings = U.scroll(body)
    _settings.name = "TailscalePreferences"
    _settings_body = U.col(_settings, 6)
    U.stretch(_settings_body)
    var footer := U.row(body, 8)
    _activity = U.wrap(U.txt(footer, "", 14, IDLE, 780))
    _cancel_transfer = _button(footer, "Cancel transfer", _client.cancel_transfer)
    _feedback = U.wrap(U.txt(body, "", 14, IDLE, 740))
    _feedback.hide()
    _client.changed.connect(_sync)
    _client.action_done.connect(_result)
    _plugin.equipped.connect(_sync)
    _show_settings(false)
    get_viewport().size_changed.connect(_fit)
    _fit()


func _build_devices(body: Control) -> void:
    _devices = U.row(body, 12)
    U.stretch(_devices, true)
    var list_card := U.sheet(_devices, CARD, 18, 11, 11)
    U.stretch(list_card, true)
    list_card.size_flags_stretch_ratio = .86
    var list_box := U.col(list_card, 8)
    _search = U.input(list_box, "Find a device", "", 39)
    _search.max_length = 260
    _search.text_changed.connect(func(_text): _filter_devices())
    _list_scroll = U.scroll(list_box)
    _device_list = U.col(_list_scroll, 4)
    _device_list.name = "TailscaleDevices"
    _device_list.accessibility_name = "Tailnet devices"
    U.stretch(_device_list)
    _list_hint = U.trim(U.txt(list_box, "", 13, IDLE, 750))

    var detail_card := U.sheet(_devices, CARD, 18, 16, 13)
    U.stretch(detail_card, true)
    var content := U.col(U.scroll(detail_card), 7)
    U.stretch(content)
    _empty = U.wrap(U.txt(content, "", 15, IDLE, 740))
    _detail = U.col(content, 8)
    _device_name = U.trim(U.txt(_detail, "", 24, U.INK, 920))
    _device_state = U.trim(U.txt(_detail, "", 14, IDLE, 820))
    U.gap(_detail, 0., 2.)
    var address_card := U.col(U.sheet(_detail, &"tailscale.surface", 13, 10, 7), 4)
    _dns_row = U.row(address_card, 8)
    _device_dns = U.trim(U.txt(_dns_row, "", 14, U.INK, 770))
    var copy := _button(_dns_row, "Copy name", _copy_peer_name)
    copy.name = "TailscaleCopyDNS"
    copy.tooltip_text = "Copy MagicDNS name"
    _addresses = U.col(address_card, 4)
    var actions := U.row(_detail, 7)
    _send = _button(actions, "Send files…", _send_files)
    _send.name = "TailscaleSendFiles"
    _send.tooltip_text = "Choose files to send with Taildrop"
    U.gap(_detail, 0., 2.)
    _login = U.input(_detail, "SSH username (optional)", "", 37)
    _login.max_length = 64
    var ssh_buttons := U.row(_detail, 7)
    _ssh = _button(ssh_buttons, "SSH", func(): _client.ssh(_selection, _login.text, false))
    _ssh.name = "TailscaleSSH"
    _ssh.tooltip_text = "Connect in a terminal using the system SSH client"
    _ssh_tailscale = _button(ssh_buttons, "Tailscale SSH", func(): _client.ssh(_selection, _login.text, true))
    _ssh_tailscale.tooltip_text = "Connect to a Tailscale SSH server through the local Tailscale client"


func _fit() -> void:
    var extent := (get_viewport_rect().size - Vector2(56, 46)).min(Vector2(826, 690))
    U.anchor(self, Control.PRESET_CENTER, extent)


func _button(parent: Node, words: String, action: Callable) -> Button:
    var button := U.button(parent, words, action, U.FOG, U.INK, "", 35, 10, 11, 14)
    button.focus_mode = Control.FOCUS_ALL
    return button


func _selection_styles(button: Button, radius: int) -> void:
    button.add_theme_stylebox_override("hover", U.plate(&"tailscale.row_hover", radius, 10))
    button.add_theme_stylebox_override("pressed", U.plate(&"tailscale.row_selected", radius, 10, 0, 0, &"tailscale.row_outline", 1))
    button.add_theme_stylebox_override("hover_pressed", U.plate(&"tailscale.row_selected_hover", radius, 10, 0, 0, &"tailscale.row_outline", 1))
    var ring := U.focus_ring(radius, &"tailscale.row_outline")
    ring.set_expand_margin_all(0.)
    button.add_theme_stylebox_override("focus", ring)


func _show_settings(on: bool) -> void:
    _devices.visible = not on
    _settings.visible = on
    _devices_tab.set_pressed_no_signal(not on)
    _settings_tab.set_pressed_no_signal(on)
    if on: _client.refresh(true)
    _sync()


func _sync() -> void:
    if not is_inside_tree(): return
    var live := _client.state == "Running"
    var machine: Dictionary = _client.local
    var addresses: PackedStringArray = machine.get("ips", PackedStringArray())
    _source.text = " · ".join([_client.backend.get("label", ""), _client.tailnet].filter(func(s): return not s.is_empty()))
    _source.visible = not _source.text.is_empty()
    _state.text = _client.status_label()
    U.font_color(_state, ONLINE if live else IDLE)
    _local_name.text = machine.get("name", "This device")
    _local_address.text = "   ·   ".join(addresses)
    _local_address.visible = not addresses.is_empty()
    _local_ip.disabled = addresses.is_empty()
    _local_ip6.visible = addresses.size() > 1 and not _ipv6().is_empty()
    _local_dns.disabled = not machine.get("dns", "")
    _toggle.text = "Disconnect" if live else ("Sign in" if _client.state == "NeedsLogin" else "Connect")
    _toggle.disabled = not _client.can_toggle()
    _wear.text = "Take off pendant" if _plugin.worn else "Wear pendant"
    _wear.disabled = _plugin.managed()
    _receive.disabled = not live or not _client.busy.is_empty()
    _activity.text = _client.busy if _client.busy else _client.problem
    _activity.visible = not _activity.text.is_empty()
    _cancel_transfer.visible = _client.transferring
    if _client.busy: _feedback.hide()
    if _devices.visible and _client.peers != _shown_devices: _filter_devices()
    if _devices.visible: _sync_detail()
    if _settings.visible: _sync_settings()


func _ipv6() -> String:
    for address: String in _client.local.get("ips", []):
        if ":" in address: return address
    return ""


func _filter_devices() -> void:
    _shown_devices = _client.peers.duplicate()
    var query := _search.text.strip_edges().to_lower()
    var focused := get_viewport().gui_get_focus_owner()
    var focus_id: String = focused.get_meta("tailnet_peer", "") if focused else ""
    var scroll := _list_scroll.scroll_vertical if query.is_empty() else 0
    U.clear(_device_list)
    _peer_rows.clear()
    var online := 0
    for device: Dictionary in _shown_devices:
        var searchable := " ".join([device.name, device.dns, device.os, " ".join(device.ips)]).to_lower()
        if not query.is_empty() and query not in searchable: continue
        if device.online: online += 1
        _peer_rows[device.id] = _device_row(device)
    _list_hint.text = "%d online · %d devices" % [online, _peer_rows.size()]
    var picked := _selection if _peer_rows.has(_selection) else (str(_peer_rows.keys()[0]) if _peer_rows else "")
    _selected(picked)
    _list_scroll.set_deferred("scroll_vertical", scroll)
    if _peer_rows.has(focus_id): _peer_rows[focus_id].grab_focus.call_deferred()


func _device_row(device: Dictionary) -> Button:
    var button := U.button(_device_list, "", _selected.bind(device.id), U.CLEAR, U.INK, "", 60, 0, 12)
    button.focus_mode = Control.FOCUS_ALL
    button.toggle_mode = true
    button.set_meta("tailnet_peer", device.id)
    _selection_styles(button, 12)
    var line := U.row(button, 8)
    U.fill(line)
    line.offset_left = 12
    line.offset_right = -10
    var identity := U.col(line, 1)
    U.stretch(identity)
    identity.size_flags_vertical = U.MID
    U.trim(U.txt(identity, device.name, 16, U.INK, 880))
    var address: String = device.ips[0] if device.ips else device.dns
    if address: U.trim(U.txt(identity, address, 14, IDLE, 750))
    var status := "Online" if device.online else "Offline"
    var chip := U.sheet(line, &"tailscale.online_badge" if device.online else &"tailscale.offline_badge", 9, 7, 4)
    chip.size_flags_vertical = U.MID
    chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.txt(chip, status, 13, ONLINE if device.online else IDLE, 900).name = "PeerStatus"
    button.accessibility_name = "%s · %s %s" % [device.name, status, address]
    return button


func _selected(id: String) -> void:
    if _peer_rows.has(_selection): _peer_rows[_selection].set_pressed_no_signal(false)
    if _selection != id: _login.clear()
    _selection = id
    if _peer_rows.has(id): _peer_rows[id].set_pressed_no_signal(true)
    _sync_detail()


func _sync_detail() -> void:
    var device := _client.peer(_selection)
    _detail.visible = not device.is_empty()
    _empty.visible = not _detail.visible
    if not device:
        _empty.text = "Connect to Tailscale to see your devices." if _client.state != "Running" else (
            "No devices match your search." if _search.text.strip_edges() else "No other devices are visible in this tailnet.")
        return
    _device_name.text = device.name
    _device_state.text = "Online" if device.online else "Offline"
    if device.os: _device_state.text += "   ·   " + device.os.capitalize()
    if _client.active_exit and device.id == _client.active_exit: _device_state.text += "   ·   Exit node in use"
    U.font_color(_device_state, ONLINE if device.online else IDLE)
    _device_dns.text = device.dns
    _dns_row.visible = not device.dns.is_empty()
    if _shown_addresses != device.ips:
        _shown_addresses = device.ips
        U.clear(_addresses)
        for address: String in _shown_addresses:
            var row := U.row(_addresses, 8)
            U.trim(U.txt(row, address, 15, U.INK, 800))
            _button(row, "Copy IP", _plugin.copy.bind(address, "Tailscale IP")).name = "TailscaleCopyPeerIP"
    _send.disabled = not device.can_send or not _client.busy.is_empty()
    _send.tooltip_text = "Choose files to send with Taildrop" if device.can_send else "Taildrop is unavailable for this device"
    _login.editable = not device.ips.is_empty()
    _ssh.disabled = device.ips.is_empty()
    _ssh_tailscale.visible = _client.backend.get("platform") != "macOS"
    _ssh_tailscale.disabled = _ssh.disabled


func _copy_peer_name() -> void:
    _plugin.copy(_client.peer(_selection).get("dns", ""), "MagicDNS name")


func _send_files() -> void:
    var device := _client.peer(_selection)
    if device.get("can_send", false):
        _plugin.app.file_dialog(FileDialog.FILE_MODE_OPEN_FILES, "Send files to " + device.name, _files_selected.bind(_selection))


func _files_selected(paths: PackedStringArray, id: String) -> void:
    _client.send_files(id, paths)


func _receive_files() -> void:
    _plugin.app.file_dialog(FileDialog.FILE_MODE_OPEN_DIR, "Save Taildrop files in…", _client.receive_files)


func _sync_settings() -> void:
    var values := _client.preferences
    var exits: Array[Dictionary] = _client.peers.filter(func(p): return p.exit_option and not p.ips.is_empty())
    var snapshot := [values, exits, _client.preferences_problem, _client.active_exit, _client.state]
    if snapshot != _shown_settings:
        _shown_settings = snapshot
        U.clear(_settings_body)
        _setting_controls.clear()
        if values.is_empty():
            var detail := _client.preferences_problem if _client.preferences_problem else _client.problem
            U.wrap(U.txt(_settings_body, detail if detail else "Waiting for Tailscale preferences…", 15, IDLE, 750))
        else:
            for key: String in Client.SWITCHES:
                if values.has(key): _preference_switch(key, values[key])
            if values.has("exit-node"): _exit_nodes(str(values["exit-node"]), exits)
            if values.has("hostname"): _hostname(values.hostname)
    for control: BaseButton in _setting_controls: control.disabled = not _client.busy.is_empty()


func _preference_row(label: String) -> HBoxContainer:
    var row := U.row(U.sheet(_settings_body, CARD, 12, 12, 6), 10)
    U.wrap(U.txt(row, label, 16, U.INK, 850))
    return row


func _preference_switch(key: String, on: bool) -> void:
    var row := _preference_row(Client.SWITCHES[key])
    var button := _button(row, "On" if on else "Off", _client.set_preference.bind(key, not on))
    button.name = "TailscalePref_" + key
    button.custom_minimum_size.x = 67
    button.accessibility_name = "%s · %s" % [Client.SWITCHES[key], button.text]
    if on: U.style_button(button, U.SEA, U.INK, 11, 10)
    _setting_controls.append(button)


func _exit_nodes(current: String, devices: Array[Dictionary]) -> void:
    var row := _preference_row("Exit node")
    var picker := OptionButton.new()
    picker.name = "TailscaleExitNode"
    picker.fit_to_longest_item = false
    picker.custom_minimum_size = Vector2(212, 35)
    U.style_button(picker, U.FOG, U.INK, 11, 10)
    picker.add_theme_stylebox_override("focus", U.focus_ring(11))
    row.add_child(picker)
    picker.add_item("None")
    picker.set_item_metadata(0, "")
    var selection := 0
    for device: Dictionary in devices:
        picker.add_item(device.name if device.online else device.name + " · Offline")
        var index := picker.item_count - 1
        picker.set_item_metadata(index, device.ips[0])
        if current in device.ips or current == device.dns or _client.active_exit == device.id: selection = index
    if selection == 0 and (current or _client.active_exit):
        picker.add_item("Current exit node")
        selection = picker.item_count - 1
        picker.set_item_disabled(selection, true)
    picker.select(selection)
    picker.item_selected.connect(func(index):
        var value: Variant = picker.get_item_metadata(index)
        picker.select(selection)
        if value is String: _client.set_preference("exit-node", value))
    _setting_controls.append(picker)


func _hostname(current: String) -> void:
    var row := _preference_row("Device name")
    var field := U.input(row, "System name", current, 36)
    field.max_length = 63
    var save := _button(row, "Apply", func(): _client.set_preference("hostname", field.text))
    field.text_submitted.connect(func(value): _client.set_preference("hostname", value))
    _setting_controls.append(save)


func _result(message: String, failed: bool) -> void:
    if not is_inside_tree(): return
    _feedback.text = message
    U.font_color(_feedback, PROBLEM if failed else ONLINE)
    _feedback.show()
