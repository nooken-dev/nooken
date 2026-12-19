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
var _device_list: ItemList
var _search: LineEdit
var _selection := ""
var _shown_devices: Array[Dictionary] = []
var _list_hint: Label
var _empty: Label
var _detail: VBoxContainer
var _device_name: Label
var _device_state: Label
var _device_dns: Label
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
    U.texture(header, plugin.app.ui.badge("tailscale"), 55)
    var title := U.col(header, 1)
    U.stretch(title)
    U.txt(title, "Tailscale", 32, U.INK, 950)
    _source = U.trim(U.txt(title, "", 14, IDLE, 730))
    _wear = U.button(header, "Wear pendant", func(): _plugin.equip(not _plugin.worn), U.FOG, U.INK, "", 37, 12, 12, 14)
    _wear.name = "WearTailscalePendant"
    U.round_btn(header, "close", "Close Tailscale", plugin.app.back, 37, U.FOG, U.INK)

    var summary := U.row(U.sheet(body, CARD, 16, 14, 10), 8)
    var local_details := U.col(summary, 1)
    U.stretch(local_details)
    _state = U.trim(U.txt(local_details, "", 14, ONLINE, 920))
    _local_name = U.trim(U.txt(local_details, "This device", 20, U.INK, 920))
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
    var list_card := U.sheet(_devices, CARD, 16, 10, 10)
    U.stretch(list_card, true)
    list_card.size_flags_stretch_ratio = .86
    var list_box := U.col(list_card, 6)
    _search = U.input(list_box, "Find a device", "", 39)
    _search.max_length = 260
    _search.text_changed.connect(func(_text): _filter_devices())
    _device_list = ItemList.new()
    _device_list.name = "TailscaleDevices"
    _device_list.accessibility_name = "Tailnet devices"
    _device_list.auto_height = false
    _device_list.add_theme_font_override("font", U.font(800))
    U.bind_appearance(_device_list, ^"theme_override_font_sizes/font_size", U._font_size.bind(15))
    U.font_color(_device_list, U.INK)
    U.font_color(_device_list, U.INK, &"font_selected_color")
    _device_list.add_theme_stylebox_override("panel", U.plate(U.CLEAR, 10, 5, 6))
    _device_list.add_theme_stylebox_override("focus", U.focus_ring(10))
    _device_list.add_theme_stylebox_override("hovered", U.plate(U.FOG, 8, 6, 6))
    var selected := U.plate(U.SEA, 8, 6, 6)
    for role: String in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
        _device_list.add_theme_stylebox_override(role, selected)
    _device_list.add_theme_constant_override("v_separation", 14)
    _device_list.item_selected.connect(_selected)
    list_box.add_child(_device_list)
    U.stretch(_device_list, true)
    _list_hint = U.trim(U.txt(list_box, "", 13, IDLE, 750))

    var detail_card := U.sheet(_devices, CARD, 16, 14, 10)
    U.stretch(detail_card, true)
    var content := U.col(U.scroll(detail_card), 7)
    U.stretch(content)
    _empty = U.wrap(U.txt(content, "", 15, IDLE, 740))
    _detail = U.col(content, 8)
    _device_name = U.trim(U.txt(_detail, "", 24, U.INK, 920))
    _device_state = U.trim(U.txt(_detail, "", 14, IDLE, 800))
    _device_dns = U.trim(U.txt(_detail, "", 15, U.INK, 760))
    _button(_detail, "Copy MagicDNS name", _copy_peer_name).name = "TailscaleCopyDNS"
    _addresses = U.col(_detail, 5)
    _send = _button(_detail, "Send files…", _send_files)
    _send.name = "TailscaleSendFiles"
    _send.tooltip_text = "Choose files to send with Taildrop"
    _login = U.input(_detail, "SSH username (optional)", "", 36)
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


func _show_settings(on: bool) -> void:
    _devices.visible = not on
    _settings.visible = on
    _devices_tab.set_pressed_no_signal(not on)
    _settings_tab.set_pressed_no_signal(on)
    if on: _client.refresh(true)
    _sync()


func _sync() -> void:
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
    _device_list.clear()
    var picked := -1
    var online := 0
    for device: Dictionary in _shown_devices:
        var searchable := " ".join([device.name, device.dns, device.os, " ".join(device.ips)]).to_lower()
        if not query.is_empty() and query not in searchable: continue
        if device.online: online += 1
        var index := _device_list.add_item("%s   ·   %s" % [device.name, "Online" if device.online else "Offline"])
        _device_list.set_item_metadata(index, device.id)
        var tooltip := "\n".join([device.dns, "   ·   ".join(device.ips)]).strip_edges()
        _device_list.set_item_tooltip(index, tooltip)
        if device.id == _selection: picked = index
    _list_hint.text = "%d online · %d devices" % [online, _device_list.item_count]
    if _device_list.item_count:
        picked = maxi(0, picked)
        _device_list.select(picked)
        _selected(picked)
    else:
        _selection = ""
        _sync_detail()


func _selected(index: int) -> void:
    var id: String = _device_list.get_item_metadata(index)
    if _selection != id: _login.clear()
    _selection = id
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
    _device_dns.visible = not device.dns.is_empty()
    _detail.find_child("TailscaleCopyDNS", false, false).visible = _device_dns.visible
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
    _feedback.text = message
    U.font_color(_feedback, PROBLEM if failed else ONLINE)
    _feedback.show()
