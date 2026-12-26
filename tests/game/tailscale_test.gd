extends SceneTree
## Exercise normal game controls with a disposable Linux CLI. --live-status reads only the real client.
const App := preload("res://runtime/island.gd")
const U := preload("res://ui/paint.gd")
const ID := &"puffin.tailscale"
const CLI := """#!/bin/sh
set -eu
fixture="$PUFFIN_TAILSCALE_FIXTURE"
case "$1" in
  status)
    printf '{"BackendState":"%s","Self":{"ID":"local","HostName":"Harbor","OS":"linux","DNSName":"harbor.example.ts.net.","TailscaleIPs":["fd7a:115c:a1e0::5","100.64.0.5"]},"Peer":{"k1":{"ID":"one","HostName":"Boathouse","DNSName":"boathouse.example.ts.net.","OS":"linux","Online":true,"ExitNodeOption":true,"TaildropTarget":1,"TailscaleIPs":["fd7a:115c:a1e0::6"]},"k2":{"ID":"two","HostName":"Lighthouse","OS":"ios","Online":false,"TaildropTarget":5,"TailscaleIPs":["100.64.0.7"]}}}' "$(cat "$fixture/state")"
    ;;
  get)
    printf '{"accept-dns":%s,"accept-routes":false,"ssh":false,"exit-node":"","hostname":""}' "$(cat "$fixture/dns")"
    ;;
  set)
    printf '%s\\n' "$@" > "$fixture/last-command"
    case "$2" in
      --accept-dns=false) printf false > "$fixture/dns" ;;
      --hostname=denied) printf 'Local operator permission required.\\n' >&2; exit 1 ;;
    esac
    ;;
  down|up)
    printf '%s\\n' "$@" > "$fixture/last-command"
    if [ "$1" = down ]; then printf Stopped; else printf Running; fi > "$fixture/state"
    ;;
  file)
    printf '%s\\n' "$@" > "$fixture/last-command"
    if [ "$2" = cp ] && [ "${5##*/}" = delay ]; then exec /bin/sleep 30; fi
    ;;
  *) exit 2 ;;
esac
"""

var _app: Node
var _plugin
var _folder: String
var _checks := 0
var _failures := 0


func _initialize() -> void:
    _run.call_deferred()


func _run() -> void:
    if DisplayServer.get_name() == "headless": root.size = Vector2i(1920,1080)
    var live := "--live-status" in OS.get_cmdline_user_args()
    _folder = ProjectSettings.globalize_path("user://tailscale-qa-%d" % Time.get_ticks_usec())
    DirAccess.make_dir_recursive_absolute(_folder)
    if not live:
        var executable := _folder.path_join("tailscale")
        _write(executable, CLI)
        if not _check(FileAccess.set_unix_permissions(executable, 0x1c0) == OK, "Make the test CLI executable"):
            quit(1)
            return
        _write(_folder.path_join("state"), "Running")
        _write(_folder.path_join("dns"), "true")
        OS.set_environment("PUFFIN_TAILSCALE_FIXTURE", _folder)
        OS.set_environment("PATH", _folder + ":" + OS.get_environment("PATH"))
    _app = App.new()
    _app.qa_path = _folder.path_join("island")
    root.add_child(_app)
    await _app.started
    # Tailscale is optional on a fresh island. Enable it in this disposable
    # profile before exercising the panel against the CLI fixture.
    _check(_app.plugins.set_enabled(ID,true).is_empty(), "Enable the installed Tailscale plugin")
    _plugin = _app.plugins.plugin(ID)
    if _check(_plugin != null, "Load the installed Tailscale plugin"):
        if live: await _live()
        else: await _fixture()
    await _app.shutdown()
    print("TAILSCALE QA %d checks, %d failures" % [_checks, _failures])
    quit(1 if _failures else 0)


func _live() -> void:
    _app.open("devices")
    await process_frame
    _press("DeviceTailscale")
    _press("OpenTailscale")
    await _until(func(): return _plugin.client.state == "Running", "Read status from the installed client")
    _press("TailscaleSettings")
    await _until(func(): return _plugin.client.preferences.has("accept-dns"), "Read real preferences through the settings page")
    print("Tailscale backend: %s" % _plugin.client.backend.get("label", "unavailable"))


func _fixture() -> void:
    var client = _plugin.client
    _check(_plugin._timer.is_stopped() and client.backend.is_empty(), "An unworn pendant does not poll the CLI")
    _app.open("devices")
    await process_frame
    _press("DeviceTailscale")
    _press("OpenTailscale")
    await _until(func(): return client.peers.size() == 2, "Read devices through the normal Tailscale panel")
    if client.peers.size() != 2: return
    _check(_node("TailscaleToggle").text == "On", "The panel connection switch shows the confirmed state")
    _check(client.local.ips[0] == "100.64.0.5" and client.local.dns == "harbor.example.ts.net", "Local IPv4 is first and the MagicDNS name is copyable")
    var devices := _node("TailscaleDevices") as VBoxContainer
    _check(devices.get_child_count() == 3 and devices.get_child(0).find_child("PeerStatus", true, false).text == "This device",
        "Show the current machine as a device rather than a separate card")
    _check(devices.get_child(1).find_child("PeerStatus", true, false).text.begins_with("Online")
        and devices.get_child(2).find_child("PeerStatus", true, false).text.begins_with("Offline"),
        "Keep online and offline devices readable and independently selectable")
    var search := _node("TailscaleSearch") as LineEdit
    search.text = "100.64.0.7"
    search.text_changed.emit(search.text)
    _check(devices.get_child_count() == 1 and _node("TailscaleSendFiles").disabled, "Search by address and disable unavailable Taildrop targets")
    search.clear()
    search.text_changed.emit("")
    var local_row: Button = devices.get_child(0)
    var peer_row: Button = devices.get_child(1)
    local_row.pressed.emit()
    _check(local_row.button_pressed and _node("TailscaleCopyLocalIP").is_visible_in_tree()
        and not _node("TailscaleSendFiles").is_visible_in_tree(), "Inspect local network addresses using the same layout")
    local_row.grab_focus()
    await _key(KEY_DOWN)
    _check(root.gui_get_focus_owner() == peer_row, "Arrow navigation moves focus through device rows")
    await _key(KEY_ENTER)
    _check(peer_row.button_pressed and not local_row.button_pressed, "Enter selects the focused device")
    var value: Label = _node("TailscaleCopyIPv6").get_parent().get_node("AddressValue")
    _check(value.get_theme_font("font") is SystemFont, "Use a system monospace font for technical addresses")
    _press("TailscaleCopyIPv6")
    _check(_node("TailscaleFeedback").text == "Copied IPv6 address", "Show inline copy confirmation")
    if DisplayServer.get_name() != "headless":
        await _until(func(): return DisplayServer.clipboard_get() == "fd7a:115c:a1e0::6", "Copy the selected address verbatim")
    _press("TailscaleConnectMenu")
    await process_frame
    _check(_node("TailscaleSSH").is_visible_in_tree() and _node("TailscaleSSHViaTailnet").is_visible_in_tree()
        and root.gui_get_focus_owner() == _node("TailscaleSSHUsername"), "Open a single connection menu and focus the username")
    await _visuals("connect")
    await _key(KEY_ESCAPE)
    _check(_app.mode == "tailscale" and not _node("TailscaleSSHMenu").visible, "Escape dismisses only the connection menu")
    if not _node("TailscalePanel"): return
    peer_row.grab_focus()
    _press("TailscaleRefresh")
    _check(_node("TailscaleFeedback").text == "Refreshing devices…", "Indicate a manual refresh while the CLI is running")
    await _until(func(): return _node("TailscaleFeedback").text == "Devices refreshed", "Show refresh completion")
    _check_row_theme(peer_row)
    peer_row.release_focus()
    await _visuals("devices")
    _check(_node("TailscalePanel").size.y < 570., "The device panel fits a compact window")
    _press("TailscaleToggle")
    await _until(func(): return client.state == "Stopped", "Disconnect from the panel switch")
    _check(_node("TailscaleToggle").text == "Off", "Update the panel switch after disconnecting")
    _press("TailscaleToggle")
    await _until(func(): return client.state == "Running" and client.peers.size() == 2, "Reconnect from the panel switch")
    _check(_node("TailscaleToggle").text == "On", "Update the panel switch after reconnecting")
    _check(_node("TailscalePendantState").text == "Not equipped", "Show the pendant state beside its preview")
    _press("WearTailscalePendant")
    _check(_node("TailscalePendantState").text == "Equipped", "Update the accessory state after equipping")
    _app.close_all()
    var pendant: Node3D = _app.stage.player.get_accessory(ID)
    _check(pendant and pendant.get_parent().name == &"Body" and _node("TailscaleWidget").visible, "Wear the pendant on the torso and show its widget")
    _check(_app.db.prefs("settings").get("tailscale_pendant") == true, "Persist the wear choice")
    await _widget_stack()
    await _visuals("widget")
    if DisplayServer.get_name() != "headless":
        _press("TailscaleWidgetCopy")
        await _until(func(): return DisplayServer.clipboard_get() == "100.64.0.5", "Copy the local Tailscale IP from the widget")
    _press("TailscaleWidgetToggle")
    await _until(func(): return client.state == "Stopped", "Disconnect from the widget")
    _check(_last() == ["down"], "Disconnect uses the CLI without extra flags")
    _press("TailscaleWidgetToggle")
    await _until(func(): return client.state == "Running" and client.peers.size() == 2, "Connect from the widget")
    _press("TailscaleWidget")
    _press("TailscaleSettings")
    await _until(func(): return client.preferences.get("accept-dns") == true, "Read real preference values from the test CLI")
    await _visuals("settings")
    _press("TailscalePref_accept-dns")
    await _until(func(): return client.preferences.get("accept-dns") == false, "Refresh an applied setting from the CLI")
    _check(_last() == ["set", "--accept-dns=false"], "Only send the preference the player changed")
    client.set_preference("exit-node", "fd7a:115c:a1e0::6")
    await _until(func(): return not client.busy, "Apply an exit node from the peer list")
    _check(_last() == ["set", "--exit-node=fd7a:115c:a1e0::6"], "Pass the IPv6 exit node as one argument")
    client.set_preference("hostname", "denied")
    await _until(func(): return not client.busy, "Return from a rejected settings change")
    _check(_node("TailscaleFeedback").text == "Local operator permission required.", "Show the CLI’s permission error")

    var path := _folder.path_join("notes & maps '$HOME'.txt")
    _write(path, "fixture")
    client.send_files("one", [path])
    await _until(func(): return not client.busy, "Complete the selected file transfer")
    _check(_last() == ["file", "cp", "--update-interval=0", "--", path, "[fd7a:115c:a1e0::6]:"],
        "Pass paths verbatim and bracket the IPv6 Taildrop target")
    _press("TailscaleTransfers")
    _check(_node("TailscaleReceiveFiles").is_visible_in_tree(), "Receive files from the transfer page")
    client.receive_files(_folder)
    await _until(func(): return not client.busy, "Check the Taildrop inbox")
    _check(_last() == ["file", "get", "--conflict=rename", "--verbose", "--", _folder], "Receiving preserves same-named files")
    path = _folder.path_join("delay")
    _write(path, "fixture")
    client.send_files("one", [path])
    _check(client.transferring and _node("TailscaleTransferActivity").text.begins_with("Sending to"), "Show transfer progress while the game is interactive")
    _press("TailscaleCancelTransfer")
    _check(not client.transferring and not client.busy, "Cancel the child process and restore controls")
    await _visuals("transfers")

    _app.open("tailscale")
    _press("WearTailscalePendant")
    _app.close_all()
    _check(not _plugin.worn and not _app.stage.player.get_accessory(ID) and _plugin._timer.is_stopped(),
        "Taking off the pendant removes the mesh and stops background polling")
    _check(_app.plugins.set_enabled(ID, false).is_empty() and not _app.pages.has("tailscale"), "Disable the bundled integration in Plugins")


func _check_row_theme(row: Button) -> void:
    for mode in ["dark", "light"]:
        _app.db.settings.app_theme = mode
        U.apply_theme(mode)
        var hovered: StyleBoxFlat = row.get_theme_stylebox("hover")
        var selected: StyleBoxFlat = row.get_theme_stylebox("pressed")
        var both: StyleBoxFlat = row.get_theme_stylebox("hover_pressed")
        _check(hovered.bg_color != selected.bg_color and selected.bg_color != both.bg_color,
            "Hover and selection are distinct in %s" % mode)
        var text := U.foreground(U.INK).srgb_to_linear().get_luminance() + .05
        for fill in [hovered, selected, both]:
            var surface: float = fill.bg_color.srgb_to_linear().get_luminance() + .05
            _check(maxf(text, surface) / minf(text, surface) >= 4.5, "Device name is readable in %s" % mode)


func _widget_stack() -> void:
    var watch = _app.plugins.plugin("puffin.watch")
    watch.equip(true)
    await create_timer(.55).timeout
    var clock: Button = _node("WatchWidget")
    var widget := _node("TailscaleWidget") as Button
    _check(widget.get_parent() == clock.get_parent() and is_equal_approx(widget.size.x, clock.size.x)
        and is_equal_approx(clock.size.x, _app.ui.widgets.actual_width) and _app.ui.clock.size.x == clock.size.x,
        "Watch, network and clock all fill the column")
    _check(widget.get_theme_stylebox("normal").corner_radius_top_left == U.px(U.R_FRAME)
        and clock.get_theme_stylebox("normal").corner_radius_top_left == U.px(U.R_DIALOG),
        "The network and Watch widgets retain their own corner presets")
    _check(widget.position.y < clock.position.y and clock.position.y < _app.ui.clock.position.y,
        "Default order keeps the watch between Tailscale and the island clock")
    _check(not _node("WidgetGrip"), "No drag icon is needed")
    var from: Vector2 = clock.get_global_transform_with_canvas() * (clock.size * .5)
    var to: Vector2 = widget.get_global_transform_with_canvas() * Vector2(120, 18)
    await _drag(from, to)
    await create_timer(.25).timeout
    _check(clock.position.y < widget.position.y, "Dragging the watch above Tailscale reorders the stack")
    _check(_app.db.prefs("settings").get("hud_widget_order") == ["watch", "printer", "tailscale", "clock"],
        "Saved widget order keeps the printer’s position")
    watch.equip(false)
    await process_frame
    _check(_app.ui.clock.visible and widget.get_global_rect().end.y < _app.ui.clock.get_global_rect().position.y,
        "A lone Tailscale widget clears the stock clock")
    watch.equip(true)
    await process_frame
    _check(clock.position.y < widget.position.y, "Taking the watch off keeps its saved position when worn again")


func _drag(from: Vector2, to: Vector2) -> void:
    var motion := InputEventMouseMotion.new()
    motion.position = from
    motion.global_position = from
    root.push_input(motion, true)
    var click := InputEventMouseButton.new()
    click.button_index = MOUSE_BUTTON_LEFT
    click.pressed = true
    click.position = from
    click.global_position = from
    root.push_input(click, true)
    await process_frame
    var previous := from
    for step in range(1, 10):
        var point := from.lerp(to, float(step) / 9.)
        motion = InputEventMouseMotion.new()
        motion.button_mask = MOUSE_BUTTON_MASK_LEFT
        motion.position = point
        motion.global_position = point
        motion.relative = point - previous
        root.push_input(motion, true)
        previous = point
        await process_frame
    click = InputEventMouseButton.new()
    click.button_index = MOUSE_BUTTON_LEFT
    click.position = to
    click.global_position = to
    root.push_input(click, true)


func _visuals(view: String) -> void:
    if DisplayServer.get_name() == "headless": return
    var output := OS.get_environment("PUFFIN_TAILSCALE_QA_SHOTS")
    if not output: return
    DirAccess.make_dir_recursive_absolute(output)
    for mode in ["dark", "light"]:
        _app.db.settings.app_theme = mode
        U.apply_theme(mode)
        await create_timer(.4).timeout
        if view == "devices":
            var row: Control = _node("TailscaleDevices").get_child(2)
            var motion := InputEventMouseMotion.new()
            motion.position = row.get_global_transform_with_canvas() * (row.size * .5)
            motion.global_position = motion.position
            root.push_input(motion, true)
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(output.path_join(view + "-" + mode + ".png"))


func _key(code: Key) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.physical_keycode = code
    event.pressed = true
    root.push_input(event, true)
    var release: InputEventKey = event.duplicate()
    release.pressed = false
    root.push_input(release, true)
    await process_frame


func _until(ready: Callable, label: String) -> void:
    var deadline := Time.get_ticks_msec() + 12000
    while not ready.call() and Time.get_ticks_msec() < deadline:
        await process_frame
    _check(ready.call(), label)


func _node(key: String) -> Node:
    return _app.ui.find_child(key, true, false)


func _press(key: String) -> void:
    var button := _node(key) as Button
    if not _check(button != null and not button.disabled, "Use %s" % key): return
    if button.toggle_mode: button.set_pressed_no_signal(not button.button_pressed)
    button.pressed.emit()


func _last() -> Array:
    return Array(FileAccess.get_file_as_string(_folder.path_join("last-command")).split("\n", false))


func _check(ok: bool, label: String) -> bool:
    _checks += 1
    if not ok:
        _failures += 1
        printerr("FAIL ", label)
    return ok


func _write(path: String, content: String) -> void:
    var file := FileAccess.open(path, FileAccess.WRITE)
    file.store_string(content)
