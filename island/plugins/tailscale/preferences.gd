extends ScrollContainer
## Client preferences are populated by the CLI and applied one setting at a time.
const Style := preload("res://plugins/tailscale/panel_style.gd")
const U := Style.U
const Client := preload("res://plugins/tailscale/client.gd")
var client: Client
var body: VBoxContainer
var _controls: Array[BaseButton] = []
var _shown: Array = []


func setup(source: Client) -> void:
    name = "TailscalePreferences"
    client = source
    horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    follow_focus = true
    body = U.col(self, U.XS)
    U.stretch(body)


func sync() -> void:
    var values := client.preferences
    var exits: Array[Dictionary] = client.peers.filter(func(p): return p.exit_option and not p.ips.is_empty())
    var snapshot := [values, exits, client.preferences_problem, client.active_exit, client.state]
    if snapshot != _shown:
        _shown = snapshot
        U.clear(body)
        _controls.clear()
        if values.is_empty():
            var detail := client.preferences_problem if client.preferences_problem else client.problem
            U.wrap(U.txt(body, detail if detail else "Reading Tailscale preferences…", U.SMALL, Style.MUTED, U.REGULAR))
        else:
            for key: String in Client.SWITCHES:
                if values.has(key): _preference_switch(key)
            if values.has("exit-node"): _exit_nodes(str(values["exit-node"]), exits)
            if values.has("hostname"): _hostname(values.hostname)
    for control: BaseButton in _controls: control.disabled = not client.busy.is_empty()


func _row(label: String) -> HBoxContainer:
    if body.get_child_count(): Style.line(body)
    var row := U.row(body, U.MD)
    U.wrap(U.txt(row, label, U.SMALL, U.INK, U.REGULAR))
    return row


func _preference_switch(key: String) -> void:
    var row := _row(Client.SWITCHES[key])
    var button := U.toggle(row, Client.SWITCHES[key], client.preferences[key],
        func(): client.set_preference(key, not client.preferences[key]))
    button.name = "TailscalePref_" + key
    _controls.append(button)


func _exit_nodes(current: String, devices: Array[Dictionary]) -> void:
    var row := _row("Exit node")
    var picker := U.dropdown(row, "Exit node")
    picker.name = "TailscaleExitNode"
    picker.add_item("None")
    picker.set_item_metadata(0, "")
    var selection := 0
    for device: Dictionary in devices:
        picker.add_item(device.name if device.online else device.name + " · Offline")
        var index := picker.item_count - 1
        picker.set_item_metadata(index, device.ips[0])
        if current in device.ips or current == device.dns or client.active_exit == device.id: selection = index
    if selection == 0 and (current or client.active_exit):
        picker.add_item("Current exit node")
        selection = picker.item_count - 1
        picker.set_item_disabled(selection, true)
    picker.select(selection)
    picker.item_selected.connect(func(index):
        var value: Variant = picker.get_item_metadata(index)
        picker.select(selection)
        if value is String: client.set_preference("exit-node", value))
    _controls.append(picker)


func _hostname(current: String) -> void:
    var row := _row("Device name")
    var field := Style.field(row, "System name", current)
    field.accessibility_name = "Device name"
    field.max_length = 63
    field.size_flags_horizontal = Control.SIZE_FILL
    U.min_width(field, U.WIDE)
    var save := Style.action(row, "Apply", func(): client.set_preference("hostname", field.text))
    field.text_submitted.connect(func(value): client.set_preference("hostname", value))
    _controls.append(save)
