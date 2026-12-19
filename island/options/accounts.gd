extends RefCounted
## Only names and local account IDs cross the bridge. The native terminal
## handles authentication and password entry, including for a new account.
const U := preload("res://ui/paint.gd")
const BRICK := &"settings.warning_text"

var _request: Callable
var _authorize: Callable
var _body: VBoxContainer
var _users := []
var _loading := false
var _prompt := ""
var _target := {}
var _problem := ""
var _username: LineEdit
var _full_name: LineEdit
var _error: Label


func setup(_controller, host) -> void:
    _request = host.request
    _authorize = host.authorize


func draw(parent: VBoxContainer) -> void:
    _body = U.col(parent, 12)
    U.stretch(_body, true)
    if _loading: _render()
    else: _refresh()


func leave() -> void:
    _body = null
    _users = []
    _problem = ""
    _clear_prompt()


func _clear_prompt() -> void:
    _prompt = ""
    _target = {}
    _username = null
    _full_name = null
    _error = null


func cancel_prompt() -> bool:
    if not _prompt: return false
    _clear_prompt()
    _render()
    return true


func _refresh() -> void:
    if _loading: return
    _loading = true
    _problem = ""
    _render()
    _request.call("accounts", {"action":"status"}, _received.bind(_body.get_instance_id()))


func _received(result: Dictionary, page_id: int) -> void:
    _loading = false
    if not is_instance_valid(_body): return
    if _body.get_instance_id() != page_id:
        _refresh()
        return
    _users = result.get("users", [])
    _problem = result.get("error", result.get("message", ""))
    _render()


func _render() -> void:
    U.clear(_body)
    var panel := U.sheet(_body, U.WHITE, 26, 21, 17, 0)
    U.stretch(panel, true)
    if _prompt:
        # Keep the entire login visible even for long existing usernames.
        var prompt := U.col(U.scroll(panel), 14)
        U.stretch(prompt, true)
        _confirmation(prompt)
        return
    var card := U.col(panel, 14)
    var admin := _users.any(func(u): return u.current and u.admin)
    if _users.is_empty():
        card.alignment = BoxContainer.ALIGNMENT_CENTER
        U.glyph(U.row(card, 0, BoxContainer.ALIGNMENT_CENTER), "laptop", 42, U.PINE)
        var title := "Reading local accounts…" if _loading else "Local accounts unavailable"
        U.txt(card, title, 23, U.DARK, 930, HORIZONTAL_ALIGNMENT_CENTER)
    else:
        var heading := U.row(card, 10)
        U.glyph(heading, "laptop", 28, U.PINE)
        U.stretch(U.txt(heading, "On this computer", 23, U.DARK, 930))
        if admin:
            var add := U.button(heading, "Add user", _choose.bind("add", {}), U.PINE, U.WHITE, "plus", 43, 16, 16, 17)
            add.name = "AddAccount"
            add.disabled = _loading
        var list := U.col(U.scroll(card), 9)
        U.stretch(list)
        for user: Dictionary in _users:
            _row(list, user, admin)
    var footer := U.row(_body, 10)
    var hint := "Complete changes in Terminal, then reopen Accounts to see the result."
    if not admin: hint = "An administrator can edit names and manage other accounts."
    if _loading: hint = "Reading local accounts…"
    if _problem: hint = _problem
    var status := U.trim(U.txt(footer, hint, 16, BRICK if _problem else U.SOFT, 770))
    status.name = "AccountsError" if _problem else "AccountsStatus"
    status.mouse_filter = Control.MOUSE_FILTER_PASS
    status.tooltip_text = hint
    var refresh := U.button(footer, "Refresh", _refresh, U.MINT, U.PINE, "reload", 39, 13, 14, 16)
    refresh.name = "RefreshAccounts"
    refresh.disabled = _loading


func _row(parent: VBoxContainer, user: Dictionary, admin: bool) -> void:
    var mine: bool = user.current
    var panel := U.sheet(parent, U.MINT if mine else &"settings.inactive_card", 18, 14, 12, 0)
    panel.name = "Account" + str(int(user.uid))
    var row := U.row(panel, 11)
    var title: String = user.full_name if user.full_name else user.username
    var avatar := U.sheet(row, U.WHITE, 24, 0, 0, 0)
    avatar.custom_minimum_size = Vector2(46, 46)
    avatar.size_flags_vertical = U.MID
    U.txt(avatar, title.left(1).to_upper(), 23, U.PINE, 940, HORIZONTAL_ALIGNMENT_CENTER)
    var text := U.col(row, -1, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(text)
    var label := U.trim(U.txt(text, title, 20, U.DARK, 930))
    label.name = "AccountTitle"
    label.mouse_filter = Control.MOUSE_FILTER_PASS
    label.tooltip_text = title
    var role := "Administrator" if user.admin else "Standard"
    var detail: String = role if title == user.username else user.username + "  ·  " + role
    if mine: detail = "You  ·  " + detail
    var info := U.trim(U.txt(text, detail, 16, U.SOFT, 760))
    info.name = "AccountDetails"
    info.mouse_filter = Control.MOUSE_FILTER_PASS
    info.tooltip_text = detail
    if admin:
        var edit := U.button(row, "Edit name", _choose.bind("name", user), U.WHITE, U.DARK, "edit", 41, 13, 15, 16)
        edit.name = "EditAccountName"
        edit.disabled = _loading
    if mine or admin:
        var words := "Change password" if mine else "Set password"
        var password := U.button(row, words, _choose.bind("password", user),
            U.PINE if mine else U.WHITE, U.WHITE if mine else U.DARK, "lock", 41, 13, 15, 16)
        password.name = "ChangePassword" if mine else "ResetPassword"
        password.disabled = _loading


func _choose(action: String, user: Dictionary) -> void:
    _target = user
    _prompt = action
    _render()


func _confirmation(card: VBoxContainer) -> void:
    card.alignment = BoxContainer.ALIGNMENT_CENTER
    var add := _prompt == "add"
    var title := "Add a standard user"
    var hint := "Create the account in Terminal. Password sign-in stays disabled until you reopen Accounts, choose Set password for the new user and finish in Terminal."
    var icon := "plus"
    if _prompt == "name":
        title = "Edit display name for %s" % _target.username
        hint = "Confirm as an administrator in Terminal. The username stays the same."
        icon = "edit"
    elif _prompt == "password":
        icon = "lock"
        if _target.current:
            title = "Change your password?"
            hint = "In Terminal, enter your current password for %s, then your new password twice." % _target.username
        else:
            title = "Set a password for %s?" % _target.username
            hint = "This replaces any existing password. Confirm as an administrator in Terminal, then enter the new password twice."
    U.glyph(U.row(card, 0, BoxContainer.ALIGNMENT_CENTER), icon, 40, U.PINE)
    U.wrap(U.txt(card, title, 25, U.DARK, 940, HORIZONTAL_ALIGNMENT_CENTER))
    U.wrap(U.txt(card, hint, 18, U.SOFT, 740, HORIZONTAL_ALIGNMENT_CENTER))
    if _prompt != "password":
        var fields := U.row(U.pad(card, 62, 0), 14)
        if add:
            _username = _field(fields, "Username", "alex", "AccountUsername")
            _username.text_submitted.connect(func(_text): _full_name.grab_focus())
        _full_name = _field(fields, "Display name" + (" (optional)" if add else ""), "Alex Lee", "AccountFullName")
        _full_name.text = _target.get("full_name", "")
        _full_name.text_submitted.connect(func(_text): _confirm())
        _focus_entry.call_deferred()
        _error = U.wrap(U.txt(card, "", 16, BRICK, 790, HORIZONTAL_ALIGNMENT_CENTER))
        _error.name = "AccountsError"
        _error.visible = false
    var buttons := U.row(card, 10, BoxContainer.ALIGNMENT_CENTER)
    U.button(buttons, "Cancel", cancel_prompt).name = "CancelAccount"
    U.button(buttons, "Open Terminal", _confirm, U.PINE, U.WHITE, "terminal").name = "ConfirmAccount"


func _focus_entry() -> void:
    var field := _username if _prompt == "add" else _full_name
    if is_instance_valid(field) and field.is_inside_tree(): field.grab_focus()


func _field(parent: Control, label: String, hint: String, id: String) -> LineEdit:
    var col := U.col(parent, 6)
    U.stretch(col)
    U.txt(col, label, 16, U.PINE, 890)
    var field := U.input(col, hint)
    field.name = id
    field.accessibility_name = label
    return field


func _confirm() -> void:
    if not _prompt: return
    var args := {"action":_prompt}
    if _prompt == "add":
        args.username = _username.text.strip_edges()
        if not RegEx.create_from_string("^[a-z][a-z0-9_-]{0,31}$").search(args.username):
            _invalid("Start with a lowercase letter. Use up to 32 lowercase letters, digits, dashes or underscores.")
            return
        for user: Dictionary in _users:
            if user.username == args.username:
                _invalid("That username is already in use. Choose another.")
                return
    else:
        args.username = _target.username
        args.uid = int(_target.uid)
    if _prompt != "password":
        var value := _full_name.text.strip_edges()
        if _prompt == "name" and (value.is_empty() or value == _target.full_name):
            _invalid("Enter a new display name.")
            return
        var names := RegEx.create_from_string("^[\\p{L}\\p{N}][\\p{L}\\p{N} .’'·-]*$")
        if value.to_utf8_buffer().size() > 128 or (value and not names.search(value)):
            _invalid("Use a short name with letters, digits, spaces, dots, apostrophes or dashes.")
            return
        args.full_name = value
    cancel_prompt()
    _authorize.call("accounts", args)


func _invalid(message: String) -> void:
    _error.text = message
    _error.visible = true
