extends "res://qa/ui_test.gd"
## Drive real controls against deferred responses. Never operate host radios.
const WIFI := {"available":true, "powered":true, "networks":[
    {"id":"one", "name":"Harbor House", "saved":true, "connected":true, "secure":true, "security":"WPA", "signal":94},
    {"id":"two", "name":"North Pier", "secure":true, "security":"WPA", "signal":82},
    {"id":"three", "name":"Puffin Café", "signal":68},
    {"id":"four", "name":"Island Library", "saved":true, "in_range":false, "secure":true, "security":"WPA"}
]}
const AUDIO := {"available":true, "powered":true, "devices":[
    {"id":"00:00:00:00:00:01", "name":"Kitt’s headphones", "paired":true, "connected":true},
    {"id":"00:00:00:00:00:02", "name":"Travel keyboard", "paired":true},
    {"id":"00:00:00:00:00:03", "name":"Pocket speaker", "nearby":true}
]}
var page
var waiting := {}
var sent := {}
var prompts := Callable()
var answers := []


func transport(kind: String, args: Dictionary, reply: Callable, progress := Callable()) -> void:
    # Answers to a pairing prompt run beside the pending pair job.
    if args.get("action") == "answer":
        answers.append(args)
        reply.call({"ok":true})
        return
    check(not waiting.has(kind), "A single pending request for " + kind)
    check(progress.is_valid() == (args.get("action") == "pair"), "Only pairing listens for prompts")
    waiting[kind] = reply
    prompts = progress
    sent = args


## The agent shows a prompt while the pair job is still running.
func prompt(request: Dictionary) -> void:
    if prompts.is_valid(): prompts.call({"prompt":request})
    else: check(false, "Pairing has no prompt listener")
    await RenderingServer.frame_post_draw


func finish(kind: String, result: Dictionary) -> void:
    var reply: Callable = waiting.get(kind, Callable())
    waiting.erase(kind)
    sent = {}
    if reply.is_valid(): reply.call(result)
    else: check(false, "Missing pending " + kind + " request")
    await RenderingServer.frame_post_draw


func control(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func press(id: String) -> void:
    await RenderingServer.frame_post_draw
    var node := control(id)
    if node: await click(node)
    else: check(false, "Missing " + id)


func exercise() -> void:
    await boot()
    page = game.modules.options.connections
    check(not page.request.is_valid(), "QA islands cannot change hardware")
    page.request = transport
    await keyboard(KEY_ESCAPE)
    await press("SettingsConnectivity")
    await press("OpenConnections")
    check(game.mode == "connections" and sent == {"action":"status"}, "Open from Settings")
    await finish("wifi", WIFI)
    await capture("wifi")
    var bounds := Rect2(Vector2.ZERO, game.ui.screen.size)
    check(bounds.encloses(control("OptionsPage").get_global_rect()), "Connections fits the canvas")
    check(control("OptionsPage").find_children("Connect", "Button", true, false).size() == 2,
        "Out-of-range networks cannot be joined")
    await press("Connect")
    await capture("wifi-password")
    var field := control("NetworkPassword") as LineEdit
    if not field:
        check(false, "Wi-Fi password field")
        await done()
        return
    check(field.secret and control("ConfirmConnection").disabled, "Start with a masked, empty password")
    for ch in "fixture input":
        for down in [true,false]:
            var event := InputEventKey.new()
            event.pressed = down
            event.keycode = ch.to_upper().unicode_at(0)
            event.unicode = ch.unicode_at(0)
            root.push_input(event, true)
    await process_frame
    check(field.text == "fixture input" and not control("ConfirmConnection").disabled, "Typing enables Connect")
    await press("RevealPassword")
    check(not field.secret, "Reveal only when requested")
    await press("ConfirmConnection")
    check(sent == {"action":"connect", "id":"two", "password":"fixture input"}, "Submit only the selected network")
    check(not control("NetworkPassword") and not "fixture input" in str([game.trail,game.args,db.settings]),
        "Credentials stay out of navigation and saved settings")
    await finish("wifi", {"error":"Check the Wi-Fi password."})
    check(control("ConnectionError") != null, "Show errors and keep networks available for retry")
    await press("Disconnect")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "connections" and waiting.is_empty(), "Escape cancels disconnection")
    await press("Forget")
    await press("ConfirmConnection")
    check(sent == {"action":"forget", "id":"one"}, "Forget only after confirmation")
    await finish("wifi", WIFI)
    await press("RadioPower")
    check(waiting.is_empty(), "Ask before disabling the radio")
    await press("ConfirmConnection")
    check(sent == {"action":"power", "enabled":false}, "Disable Wi-Fi")
    await finish("wifi", {"available":true, "powered":false})
    await press("RadioPower")
    check(sent == {"action":"power", "enabled":true}, "Enable Wi-Fi")
    await finish("wifi", WIFI)
    await press("ScanRadio")
    check(sent.action == "scan" and control("ScanRadio").disabled, "Disable overlapping scans")
    await press("BluetoothTab")
    await finish("bluetooth", AUDIO)
    await finish("wifi", WIFI)
    check(control("RadioTitle").text == "Bluetooth is on", "Late Wi-Fi scans do not replace Bluetooth")
    await capture("bluetooth")
    for id in ["Pair", "Connect", "Disconnect", "Forget"]:
        await press(id)
        await press("ConfirmConnection")
        var index := 2 if id == "Pair" else (1 if id == "Connect" else 0)
        check(sent == {"action":id.to_lower(), "id":AUDIO.devices[index].id}, id + " the selected accessory")
        await finish("bluetooth", AUDIO)
    await pairing()
    await press("ScanRadio")
    await press("CloseOptions")
    await finish("bluetooth", AUDIO)
    check(game.mode.is_empty(), "Late results do not reopen a closed page")
    await click(game.ui.phone_btn)
    await finish("wifi", WIFI)
    await finish("bluetooth", AUDIO)
    await capture("connections-phone")
    await press("PhoneBluetooth")
    check(game.mode == "connections" and game.args.radio == "bluetooth", "Open Bluetooth directly from the phone")
    await finish("bluetooth", {"available":false, "powered":false, "message":"No Bluetooth adapter found."})
    check(not control("RadioPower") and control("ScanRadio") != null, "Offer retry when hardware is missing")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "phone", "Back returns to the handset")
    await finish("wifi", WIFI)
    await finish("bluetooth", AUDIO)
    await press("PhoneConnections")
    check(game.mode == "connections" and game.args.radio == "wifi", "Open Wi-Fi directly from the phone")
    await finish("wifi", WIFI)
    await press("Connect")
    await RenderingServer.frame_post_draw
    var cancelled := control("NetworkPassword") as LineEdit
    if cancelled:
        cancelled.text = "unsent input"
        await keyboard(KEY_ESCAPE)
        check(game.mode == "connections" and not control("NetworkPassword") and waiting.is_empty(),
            "Escape discards unsent credentials without a job")
    else:
        check(false, "Open another secure network prompt")
    await press("ScanRadio")
    game.close_all()
    game.open("connections")
    await finish("wifi", WIFI)
    check(control("RadioTitle").text == "Wi-Fi is on", "Reopening during a scan reuses its pending job")
    game.close_all()
    page.request = Callable()
    page._windows = true
    game.open("connections")
    check(control("HostSettings") != null and not control("RadioPower"), "Windows delegates Wi-Fi to the host")
    await press("BluetoothTab")
    check("Bluetooth" in control("HostSettings").text and waiting.is_empty(), "WSLg delegates Bluetooth to the host")
    game.close_all()
    await done()


## Codes appear only while a pair job runs, and every answer names its request.
func pairing() -> void:
    var speaker: Dictionary = AUDIO.devices[2]
    var nameless := AUDIO.duplicate(true)
    nameless.devices.append({"id":"45:01:51:9B:18:AD", "name":"Unnamed device", "named":false, "nearby":true})
    nameless.devices.append({"id":"46:01:51:9B:18:AD", "name":"Tide speaker", "named":true, "nearby":true})
    await press("ScanRadio")
    await finish("bluetooth", nameless)
    var rows := control("OptionsPage").find_children("Pair", "Button", true, false)
    check(rows.size() == 3 and rows[2].accessibility_name == "Pair Unnamed device",
        "Unnamed devices follow named ones and never show an address as the name")
    await press("Pair")
    var hint := control("OptionsPage").find_children("*", "Label", true, false).filter(
        func(label: Label) -> bool: return "pairing mode" in label.text)
    check(hint.size() == 1, "Ask for pairing mode before pairing")
    await press("ConfirmConnection")
    check(control("PairingCode") == null, "No code before BlueZ asks")
    await prompt({"request":4, "kind":"confirm", "code":"012345", "id":speaker.id})
    await capture("bluetooth-pairing-code")
    check(control("PairingCode").text == "012345" and control("PairingTitle").text == "Pair with " + speaker.name,
        "Show the code BlueZ wants confirmed")
    await press("ConfirmPairing")
    check(answers == [{"action":"answer", "request":4, "accept":true}] and control("PairingCode") == null,
        "Confirm answers only the request on screen")
    await prompt({"request":5, "kind":"passkey", "id":speaker.id})
    var entry := control("PairingEntry") as LineEdit
    check(entry and not entry.secret and control("ConfirmPairing").disabled, "Ask for a typed passkey")
    if entry:
        entry.text = "12ab34"
        entry.text_changed.emit(entry.text)
        await process_frame
        check(entry.text == "1234" and not control("ConfirmPairing").disabled, "Passkeys take digits only")
    await press("ConfirmPairing")
    check(answers[-1] == {"action":"answer", "request":5, "accept":true, "code":"1234"}, "Send the typed passkey")
    await prompt({"request":6, "kind":"pin", "id":speaker.id})
    await capture("bluetooth-pairing-pin")
    await keyboard(KEY_ESCAPE)
    check(answers[-1] == {"action":"answer", "request":6, "accept":false} and game.mode == "connections",
        "Escape declines the prompt and stays on the page")
    await prompt({"request":7, "kind":"display", "code":"654321", "id":speaker.id})
    check(control("PairingCode").text == "654321" and not control("ConfirmPairing") and control("DeclinePairing"),
        "Show a code to type on the accessory with only Cancel")
    await prompt({"request":-1, "kind":"unexpected", "id":speaker.id})
    check(control("PairingCode") == null and control("RadioTitle") != null, "Ignore unknown requests")
    await finish("bluetooth", {"error":"Pairing cancelled. The device was not paired."})
    check(control("ConnectionError") != null and "system" not in control("ConnectionError").text,
        "Report the outcome without sending players elsewhere")
    await press("Pair")
    await press("ConfirmConnection")
    await prompt({"request":8, "kind":"confirm", "code":"000111", "id":speaker.id})
    var count := answers.size()
    game.close_all()
    check(answers.size() == count + 1 and answers[-1].accept == false, "Closing the page declines an open prompt")
    await finish("bluetooth", AUDIO)
    game.open("connections")
    await finish("bluetooth", AUDIO)
    check(control("PairingCode") == null and control("RadioTitle").text == "Bluetooth is on",
        "A finished pairing leaves no prompt behind")
