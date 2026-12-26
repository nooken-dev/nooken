extends RefCounted
## The system owns saved networks and pairings. Only keep the current page's
## snapshot here. In particular, do not put credentials in the navigation trail.
const U := preload("res://ui/paint.gd")
const TITLES := {"wifi": "Wi-Fi", "bluetooth": "Bluetooth"}
const ACTIONS := {
    "status": "Checking this device…", "scan": "Scanning nearby…",
    "power": "Updating power…", "pair": "Pairing…", "connect": "Connecting…",
    "disconnect": "Disconnecting…", "forget": "Forgetting…"
}
const BRICK := &"settings.warning_text"
var app
var request: Callable
var _radio := "wifi"
var _body: VBoxContainer
var _task := {}
var _snapshot := {}
var _problem := ""
var _prompt := ""
var _target := {}
var _password: LineEdit
var _windows := false
# BlueZ's request while a pairing job runs: confirm a code, type a PIN or
# passkey, or show a code to type on the accessory. Never saved or navigated.
var _pairing := {}
var _pairing_name := ""
var _code: LineEdit


func setup(controller) -> void:
    app = controller
    # Test islands provide a fake transport. They must never touch host radios.
    if not app.service.qa:
        _windows = OS.get_name()=="Windows" or OS.get_environment("NOOKEN_WSLG")=="1"
        if OS.get_name()=="Linux" and not _windows:
            request = app.service.request


func managed_by_windows() -> bool:
    return _windows


## The HUD's Wi-Fi sign-in watcher, when the island has one.
func _signin():
    var hud = app.get("ui")
    return hud.wifi_signin if hud and "wifi_signin" in hud else null


func _signin_changed(_needed: bool) -> void:
    if is_instance_valid(_body) and _radio == "wifi" and not _prompt: _render()


func draw(args: Dictionary) -> void:
    var signin = _signin()
    if signin and not signin.changed.is_connected(_signin_changed):
        signin.changed.connect(_signin_changed)
    var box: VBoxContainer = app.modules.options._page(L10n.text("Connections"),
        L10n.text("Wi-Fi and Bluetooth on this computer"), "settings", 820, 664)
    _body = U.col(box, U.MD)
    U.stretch(_body, true)
    _select(args.radio if TITLES.has(args.get("radio")) else _radio)


func leave() -> void:
    # A device must not wait on a page the player closed.
    if _pairing: _answer(false)
    _clear_prompt()
    _body = null
    _snapshot = {}
    _problem = ""


func _select(kind: String) -> void:
    _clear_prompt()
    _radio = kind
    _snapshot = {}
    _problem = ""
    if request.is_valid() and not _task.has(kind):
        _send("status")
    else:
        _render()


func _send(action: String, params := {}) -> void:
    if _task.has(_radio) or not request.is_valid(): return
    _task[_radio] = action
    _problem = ""
    params.action = action
    var reply := _received.bind(_radio)
    if action == "pair":
        _pairing_name = _name(_target)
        reply = _paired.bind(_radio)
    _clear_prompt()
    _render()
    if action == "pair": request.call(_radio, params, reply, _pairing_request)
    else: request.call(_radio, params, reply)


## The agent asks for a code while the pair job is still running.
func _pairing_request(data: Dictionary) -> void:
    var prompt: Variant = data.get("prompt")
    _pairing = prompt if prompt is Dictionary and prompt.get("kind") in ["confirm", "pin", "passkey", "display"] else {}
    if is_instance_valid(_body) and _radio == "bluetooth": _render()


func _paired(result: Dictionary, kind: String) -> void:
    _pairing = {}
    _received(result, kind)


## Answer only the request on screen. The job reports the pairing result.
func _answer(accept: bool) -> void:
    if _pairing.is_empty() or not request.is_valid(): return
    var params := {"action":"answer", "request":_pairing.request, "accept":accept}
    if accept and _pairing.kind in ["pin", "passkey"]:
        if not is_instance_valid(_code) or _code.text.is_empty(): return
        params.code = _code.text
    _pairing = {}
    if is_instance_valid(_code): _code.clear()
    _code = null
    request.call("bluetooth", params, _answered)
    if is_instance_valid(_body): _render()


func _answered(result: Dictionary) -> void:
    if not result.has("error") or not is_instance_valid(_body): return
    _problem = result.error
    _render()


func _received(result: Dictionary, kind: String) -> void:
    _task.erase(kind)
    # A join can land on a sign-in page. Check now rather than at the next poll.
    if kind == "wifi" and not result.has("error") and _signin(): _signin().check()
    if not is_instance_valid(_body) or _radio != kind: return
    if result.has("error"):
        _problem = result.error
    else:
        _snapshot = result
    _render()


func _render() -> void:
    U.clear(_body)
    var tabs := U.row(_body, U.SM)
    for kind: String in TITLES:
        var selected := kind == _radio
        var tab := U.button(tabs, L10n.text(TITLES[kind]), _select.bind(kind),
            U.PINE if selected else U.WHITE, U.WHITE if selected else U.DARK, kind, U.LARGE)
        tab.name = "WiFiTab" if kind == "wifi" else "BluetoothTab"
        U.stretch(tab)
    var panel := U.sheet(_body, U.WHITE, U.R_GROUP, U.XL, U.LG)
    U.stretch(panel, true)
    var card := U.col(panel, U.MD)
    if _windows:
        _empty(card, L10n.text("Managed by Windows"), L10n.text("This session uses your Windows connections."))
        if OS.get_name() == "Windows" and not app.feeds.nested:
            U.button(card, L10n.text("Open Windows %s settings") % L10n.text(TITLES[_radio]), _host_settings,
                U.MINT, U.PINE, "launch").name = "HostSettings"
    elif not request.is_valid():
        _empty(card, L10n.text("Wireless controls unavailable"), L10n.text("Use the network settings on your computer."))
    elif _pairing and _radio == "bluetooth":
        _pairing_dialog(card)
    elif _prompt:
        _confirmation(card)
    else:
        _overview(card)
    if _problem:
        var warning := U.row(U.sheet(_body, &"settings.warning_background", U.R_CONTROL, U.MD, U.SM), U.GAP)
        U.glyph(warning, "help", U.ICON_MD, BRICK)
        var label := U.wrap(U.txt(warning, _problem, U.SMALL, BRICK))
        label.name = "ConnectionError"
        label.max_lines_visible = 3
        label.tooltip_text = _problem


func _host_settings() -> void:
    var uri := "ms-settings:network-wifi" if _radio == "wifi" else "ms-settings:bluetooth"
    if OS.shell_open(uri) == OK: return
    _problem = L10n.text("Open %s in Windows Settings.") % L10n.text(TITLES[_radio])
    _render()


func _empty(card: Control, title: String, hint: String) -> void:
    U.gap(card)
    var row := U.row(card, 0, BoxContainer.ALIGNMENT_CENTER)
    U.glyph(U.sheet(row, U.MINT, U.R_FRAME, U.XL, U.XL), _radio, U.ICON_FEATURE, U.PINE)
    U.txt(card, title, U.HEADING, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    U.wrap(U.txt(card, hint, U.SMALL, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
    U.gap(card)


func _overview(card: Control) -> void:
    var wifi := _radio == "wifi"
    var busy: bool = _task.has(_radio)
    var powered: bool = _snapshot.get("powered", false)
    var available: bool = _snapshot.get("available", false)
    if not available:
        if busy:
            _empty(card, L10n.text("Checking %s…") % L10n.text(TITLES[_radio]), L10n.text("Looking for an adapter on this computer."))
        else:
            _empty(card, L10n.text("%s unavailable") % L10n.text(TITLES[_radio]),
                _snapshot.get("message", L10n.text("Check that the adapter and wireless service are running.")))
            U.button(card, L10n.text("Refresh"), _send.bind("status"), U.MINT, U.PINE, "reload").name = "ScanRadio"
        return
    if not powered:
        _empty(card, L10n.text("%s is off") % L10n.text(TITLES[_radio]),
            L10n.text("Turn on Wi-Fi to join a network.") if wifi else L10n.text("Turn on Bluetooth to connect accessories."))
        var enable := U.button(card, L10n.text("Turning on…") if busy else L10n.text("Turn on %s") % L10n.text(TITLES[_radio]),
            _send.bind("power", {"enabled":true}), U.PINE, U.WHITE, "power")
        enable.name = "RadioPower"
        enable.disabled = busy
        return
    var status := U.row(card)
    U.glyph(U.sheet(status, U.MINT, U.R_CARD, U.MD, U.MD), _radio, U.ICON_LG, U.PINE)
    var text := U.col(status, U.TIGHT)
    U.stretch(text)
    U.txt(text, L10n.text("%s is on") % L10n.text(TITLES[_radio]), U.LEAD, U.DARK, U.HEAVY).name = "RadioTitle"
    var hint: String = _snapshot.get("message", "")
    if busy: hint = L10n.text(ACTIONS[_task[_radio]])
    if hint.is_empty():
        hint = L10n.text("Networks in range and saved connections") if wifi else L10n.text("Paired and nearby devices")
    var line := U.trim(U.txt(text, hint, U.SMALL, U.SOFT, U.REGULAR))
    line.tooltip_text = hint
    var toggle := U.button(status, L10n.text("Turn off"), _choose.bind("power", {}), U.FOG, U.DARK, "power", U.TOOL)
    toggle.name = "RadioPower"
    toggle.disabled = busy
    var scan := U.button(status, L10n.text("Scan"), _send.bind("scan"), U.MINT, U.PINE, "reload", U.TOOL)
    scan.name = "ScanRadio"
    scan.disabled = busy
    var entries: Array = _snapshot.get("networks" if wifi else "devices", [])
    if entries.is_empty():
        _empty(card, L10n.text("No networks found") if wifi else L10n.text("No devices found"),
            L10n.text("Try scanning again closer to your router.") if wifi else L10n.text("Put your accessory in pairing mode, then scan."))
        return
    var list := U.col(U.scroll(card), U.SM)
    U.stretch(list)
    var groups := ["Connected", "Available networks", "Saved · out of range"] if wifi else ["Connected", "Paired", "Nearby"]
    # Devices that sent their own name come before unnamed ones in each group.
    var named := entries.filter(func(item: Dictionary) -> bool: return item.get("named", true))
    entries = named + entries.filter(func(item: Dictionary) -> bool: return not item.get("named", true))
    for group in 3:
        var first := true
        for item: Dictionary in entries:
            var section := 0
            if not item.get("connected", false):
                var known: bool = item.get("in_range", true) if wifi else item.get("paired", false)
                section = 1 if known else 2
            if section != group: continue
            if first:
                U.txt(list, groups[group], U.SMALL, U.PINE, U.HEAVY)
                first = false
            _row(list, item, busy)


func _row(parent: Control, item: Dictionary, busy: bool) -> void:
    var wifi := _radio == "wifi"
    var online: bool = item.get("connected", false)
    var known: bool = item.get("saved" if wifi else "paired", false)
    var row := U.row(U.sheet(parent, U.MINT if online else &"settings.inactive_card", U.R_CONTROL, U.MD, U.SM), U.GAP)
    U.glyph(row, "check" if online else _radio, U.ICON, U.PINE)
    var text := U.col(row, U.TIGHT)
    U.stretch(text)
    var label := U.trim(U.txt(text, _name(item), U.BODY, U.DARK, U.HEAVY))
    label.tooltip_text = _name(item)
    var details := PackedStringArray()
    var signin = _signin()
    var sign_in: bool = wifi and online and signin and signin.needed
    if sign_in: details.append("Sign-in needed")
    if wifi:
        if known: details.append("Saved")
        if item.get("secure",false): details.append(item.get("security", "Secured"))
        else: details.append(L10n.text("Enhanced open") if item.get("security") == "OWE" else L10n.text("Open"))
        if item.get("in_range",true) and item.has("signal"):
            details.append("%d%% signal" % int(item.signal))
    else:
        details.append(item.id)
    U.trim(U.txt(text, "  ·  ".join(details), U.CAPTION, BRICK if sign_in else U.SOFT, U.REGULAR)).name = "NetworkDetails"
    if sign_in:
        var open := U.button(row, L10n.text("Sign in"), signin.sign_in, U.PINE, U.WHITE, "launch", U.TOOL)
        open.name = "NetworkSignIn"
        open.accessibility_name = L10n.text("Open the sign-in page for %s in your browser") % _name(item)
    if online or not wifi or item.get("in_range",true):
        var action := "disconnect" if online else ("connect" if wifi or known else "pair")
        var button := U.button(row, action.capitalize(), _choose.bind(action, item),
            U.WHITE if online else U.PINE, U.DARK if online else U.WHITE, "", U.TOOL)
        button.name = action.capitalize()
        button.accessibility_name = "%s %s" % [button.text, _name(item)]
        button.disabled = busy
    if known:
        var forget := U.round_btn(row, "trash", L10n.text("Forget ") + _name(item), _choose.bind("forget", item), U.TOOL, U.CLEAR, BRICK)
        forget.name = "Forget"
        forget.disabled = busy


func _name(item: Dictionary) -> String:
    var title: String = item.get("name","")
    return title.replace("\n"," ").replace("\r"," ") if title else item.get("id","")


func _choose(action: String, item: Dictionary) -> void:
    _problem = ""
    _target = item
    _prompt = action
    _render()


func _clear_prompt() -> void:
    if is_instance_valid(_password): _password.clear()
    _password = null
    _prompt = ""
    _target = {}


func cancel_prompt() -> bool:
    if _pairing:
        _answer(false)
        return true
    if not _prompt: return false
    _clear_prompt()
    _render()
    return true


func _confirmation(card: Control) -> void:
    var wifi := _radio == "wifi"
    var action := "Turn off" if _prompt=="power" else _prompt.capitalize()
    var target: String = L10n.text(TITLES[_radio]) if _prompt=="power" else _name(_target)
    var warning := _prompt in ["power", "disconnect", "forget"]
    var needs_key: bool = wifi and _prompt=="connect" and _target.get("secure",false) and not _target.get("saved",false)
    var external: bool = needs_key and _target.get("security") in ["802.1X","WEP"]
    U.gap(card)
    U.glyph(U.row(card, 0, BoxContainer.ALIGNMENT_CENTER), "lock" if needs_key else _radio, U.ICON_FEATURE, U.PINE)
    var title := U.trim(U.txt(card, target, U.HEADING, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    title.tooltip_text = target
    var hint := ""
    match _prompt:
        "power": hint = L10n.text("Turning off %s disconnects all active connections.") % L10n.text(TITLES[_radio])
        "disconnect": hint = L10n.text("Disconnect this computer from the network?") if wifi else L10n.text("Disconnect this accessory? It will stay paired.")
        "forget": hint = L10n.text("Remove this saved network and its password from this computer?") if wifi else L10n.text("Remove the pairing? You’ll need to pair again to reconnect.")
        "pair": hint = L10n.text("Put this accessory in pairing mode. If it shows a code, you’ll check it here.")
        "connect":
            if not wifi: hint = L10n.text("Connect to this paired accessory?")
            elif external: hint = L10n.text("Set up this network in your system settings first.")
            elif needs_key: hint = L10n.text("Enter the Wi-Fi password. Your system manages saved passwords.")
            elif _target.get("saved",false): hint = L10n.text("Join this network using your saved settings?")
            else: hint = L10n.text("Join this network without a password?")
    U.wrap(U.txt(card, hint, U.BODY, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
    if needs_key and not external:
        var password_row := U.row(U.pad(card, U.GUTTER, U.XS), U.SM)
        _password = U.input(password_row, L10n.text("Wi-Fi password"))
        _password.name = "NetworkPassword"
        _password.secret = true
        _password.text_submitted.connect(func(_text): _accept())
        _password.grab_focus.call_deferred()
        U.round_btn(password_row, "eye", L10n.text("Show or hide password"), _reveal, U.ACTION, U.FOG, U.DARK).name = "RevealPassword"
    var buttons := U.row(card, U.GAP, BoxContainer.ALIGNMENT_CENTER)
    U.button(buttons, L10n.text("Cancel"), cancel_prompt).name = "CancelConnection"
    if not external:
        var accept := U.button(buttons, action, _accept, BRICK if warning else U.PINE, U.WHITE)
        accept.name = "ConfirmConnection"
        if is_instance_valid(_password):
            accept.disabled = true
            _password.text_changed.connect(func(value): accept.disabled = value.is_empty())
    U.gap(card)


func _pairing_dialog(card: Control) -> void:
    var kind: String = _pairing.kind
    var code: String = str(_pairing.get("code", ""))
    var device := _pairing_name if _pairing_name else str(_pairing.get("id", "this accessory"))
    U.gap(card)
    U.glyph(U.row(card, 0, BoxContainer.ALIGNMENT_CENTER), "lock" if kind in ["pin", "passkey"] else "bluetooth",
        U.ICON_FEATURE, U.PINE)
    var title := U.trim(U.txt(card, L10n.text("Pair with ") + device, U.HEADING, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    title.name = "PairingTitle"
    title.tooltip_text = device
    var hint := ""
    match kind:
        "confirm": hint = L10n.text("Pair only if your accessory shows the same code.")
        "pin": hint = L10n.text("Enter the PIN from the accessory or its manual. Many headsets use 0000.")
        "passkey": hint = L10n.text("Enter the 6-digit code shown on the accessory.")
        "display": hint = L10n.text("Type this code on the accessory, then press Enter on it.")
    U.wrap(U.txt(card, hint, U.BODY, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)).name = "PairingHint"
    if code:
        var digits := U.txt(card, code, U.DISPLAY, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
        digits.name = "PairingCode"
        digits.accessibility_name = L10n.text("Pairing code ") + " ".join(code.split(""))
    if kind in ["pin", "passkey"]:
        var field_row := U.row(U.pad(card, U.GUTTER, U.XS), U.SM)
        _code = U.input(field_row, L10n.text("PIN") if kind == "pin" else L10n.text("6-digit code"))
        _code.name = "PairingEntry"
        _code.accessibility_name = L10n.text("Pairing PIN") if kind == "pin" else L10n.text("Pairing code")
        _code.max_length = 16 if kind == "pin" else 6
        if kind == "passkey": _code.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
        _code.text_submitted.connect(func(_text): _answer(true))
        _code.grab_focus.call_deferred()
    var buttons := U.row(card, U.GAP, BoxContainer.ALIGNMENT_CENTER)
    U.button(buttons, L10n.text("Cancel"), _answer.bind(false)).name = "DeclinePairing"
    if kind != "display":
        var accept := U.button(buttons, L10n.text("Pair"), _answer.bind(true), U.PINE, U.WHITE)
        accept.name = "ConfirmPairing"
        accept.accessibility_name = L10n.text("Pair with ") + device
        if is_instance_valid(_code):
            accept.disabled = true
            _code.text_changed.connect(func(value: String):
                if kind == "passkey":
                    var digits := ""
                    for character in value:
                        if character >= "0" and character <= "9": digits += character
                    if digits != value:
                        _code.text = digits
                        _code.caret_column = digits.length()
                accept.disabled = _code.text.is_empty())
    U.gap(card)


func _reveal() -> void:
    _password.secret = not _password.secret
    _password.grab_focus()


func _accept() -> void:
    if _prompt.is_empty(): return
    var params := {"enabled":false} if _prompt=="power" else {"id":_target.id}
    if is_instance_valid(_password):
        if _password.text.is_empty(): return
        params.password = _password.text
    _send(_prompt, params)
