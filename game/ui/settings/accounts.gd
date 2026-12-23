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
    _body = U.col(parent, U.MD)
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
    var panel := U.sheet(_body, U.WHITE, U.R_GROUP, U.XL, U.LG)
    U.stretch(panel, true)
    if _prompt:
        # Keep the entire login visible even for long existing usernames.
        var prompt := U.col(U.scroll(panel), U.MD)
        U.stretch(prompt, true)
        _confirmation(prompt)
        return
    var card := U.col(panel, U.MD)
    var admin := _users.any(func(u): return u.current and u.admin)
    if _users.is_empty():
        card.alignment = BoxContainer.ALIGNMENT_CENTER
        U.glyph(U.row(card, 0, BoxContainer.ALIGNMENT_CENTER), "laptop", U.ICON_FEATURE, U.PINE)
        var title := L10n.text("Reading local accounts…") if _loading else L10n.text("Local accounts unavailable")
        U.txt(card, title, U.HEADING, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    else:
        var heading := U.row(card, U.GAP)
        U.glyph(heading, "laptop", U.ICON_LG, U.PINE)
        U.stretch(U.txt(heading, L10n.text("On this computer"), U.HEADING, U.DARK, U.HEAVY))
        if admin:
            var add := U.button(heading, L10n.text("Add user"), _choose.bind("add", {}), U.PINE, U.WHITE, "plus", U.TOOL)
            add.name = "AddAccount"
            add.disabled = _loading
        var list := U.col(U.scroll(card), U.SM)
        U.stretch(list)
        for user: Dictionary in _users:
            _row(list, user, admin)
    var footer := U.row(_body, U.GAP)
    var hint := L10n.text("Complete changes in Terminal, then reopen Accounts to see the result.")
    if not admin: hint = L10n.text("An administrator can edit names and manage other accounts.")
    if _loading: hint = L10n.text("Reading local accounts…")
    if _problem: hint = _problem
    var status := U.wrap(U.txt(footer, hint, U.SMALL, BRICK if _problem else U.SOFT))
    status.name = "AccountsError" if _problem else "AccountsStatus"
    status.mouse_filter = Control.MOUSE_FILTER_PASS
    status.tooltip_text = hint
    var refresh := U.button(footer, L10n.text("Refresh"), _refresh, U.MINT, U.PINE, "reload", U.TOOL)
    refresh.name = "RefreshAccounts"
    refresh.disabled = _loading


func _row(parent: VBoxContainer, user: Dictionary, admin: bool) -> void:
    var mine: bool = user.current
    var panel := U.sheet(parent, U.MINT if mine else &"settings.inactive_card", U.R_CONTROL, U.MD, U.MD)
    panel.name = "Account" + str(int(user.uid))
    var row := U.row(panel, U.GAP)
    var title: String = user.full_name if user.full_name else user.username
    var avatar := U.sheet(row, U.WHITE, U.R_GROUP, 0, 0)
    avatar.custom_minimum_size = Vector2(46, 46)
    avatar.size_flags_vertical = U.MID
    U.txt(avatar, title.left(1).to_upper(), U.HEADING, U.PINE, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    var text := U.col(row, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(text)
    var label := U.trim(U.txt(text, title, U.LEAD, U.DARK, U.HEAVY))
    label.name = "AccountTitle"
    label.mouse_filter = Control.MOUSE_FILTER_PASS
    label.tooltip_text = title
    var role := "Administrator" if user.admin else "Standard"
    var detail: String = role if title == user.username else user.username + "  ·  " + role
    if mine: detail = L10n.text("You  ·  ") + detail
    var info := U.wrap(U.txt(text, detail, U.SMALL, U.SOFT, U.REGULAR))
    info.name = "AccountDetails"
    info.mouse_filter = Control.MOUSE_FILTER_PASS
    info.tooltip_text = detail
    if admin:
        var edit := U.button(row, L10n.text("Edit name"), _choose.bind("name", user), U.WHITE, U.DARK, "edit", U.TOOL)
        edit.name = "EditAccountName"
        edit.disabled = _loading
    if mine or admin:
        var words := L10n.text("Change password") if mine else L10n.text("Set password")
        var password := U.button(row, words, _choose.bind("password", user),
            U.PINE if mine else U.WHITE, U.WHITE if mine else U.DARK, "lock", U.TOOL)
        password.name = "ChangePassword" if mine else "ResetPassword"
        password.disabled = _loading


func _choose(action: String, user: Dictionary) -> void:
    _target = user
    _prompt = action
    _render()


func _confirmation(card: VBoxContainer) -> void:
    card.alignment = BoxContainer.ALIGNMENT_CENTER
    var add := _prompt == "add"
    var title := L10n.text("Add a standard user")
    var hint := L10n.text("Create the account in Terminal. Password sign-in stays disabled until you reopen Accounts, choose Set password for the new user and finish in Terminal.")
    var icon := "plus"
    if _prompt == "name":
        title = L10n.text("Edit display name for %s") % _target.username
        hint = L10n.text("Confirm as an administrator in Terminal. The username stays the same.")
        icon = "edit"
    elif _prompt == "password":
        icon = "lock"
        if _target.current:
            title = L10n.text("Change your password?")
            hint = L10n.text("In Terminal, enter your current password for %s, then your new password twice.") % _target.username
        else:
            title = L10n.text("Set a password for %s?") % _target.username
            hint = L10n.text("This replaces any existing password. Confirm as an administrator in Terminal, then enter the new password twice.")
    U.glyph(U.row(card, 0, BoxContainer.ALIGNMENT_CENTER), icon, U.ICON_FEATURE, U.PINE)
    U.wrap(U.txt(card, title, U.HEADING, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    U.wrap(U.txt(card, hint, U.BODY, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
    if _prompt != "password":
        var fields := U.row(U.pad(card, U.GUTTER, 0))
        if add:
            _username = _field(fields, L10n.text("Username"), L10n.text("alex"), "AccountUsername")
            _username.text_submitted.connect(func(_text): _full_name.grab_focus())
        _full_name = _field(fields, L10n.text("Display name") + (" (optional)" if add else ""), L10n.text("Alex Lee"), "AccountFullName")
        _full_name.text = _target.get("full_name", "")
        _full_name.text_submitted.connect(func(_text): _confirm())
        _focus_entry.call_deferred()
        _error = U.wrap(U.txt(card, "", U.SMALL, BRICK, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER))
        _error.name = "AccountsError"
        _error.visible = false
    var buttons := U.row(card, U.GAP, BoxContainer.ALIGNMENT_CENTER)
    U.button(buttons, L10n.text("Cancel"), cancel_prompt).name = "CancelAccount"
    U.button(buttons, L10n.text("Open Terminal"), _confirm, U.PINE, U.WHITE, "terminal").name = "ConfirmAccount"


func _focus_entry() -> void:
    var field := _username if _prompt == "add" else _full_name
    if is_instance_valid(field) and field.is_inside_tree(): field.grab_focus()


func _field(parent: Control, label: String, hint: String, id: String) -> LineEdit:
    var col := U.col(parent, U.SNUG)
    U.stretch(col)
    U.txt(col, label, U.SMALL, U.PINE, U.HEAVY)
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
            _invalid(L10n.text("Start with a lowercase letter. Use up to 32 lowercase letters, digits, dashes or underscores."))
            return
        for user: Dictionary in _users:
            if user.username == args.username:
                _invalid(L10n.text("That username is already in use. Choose another."))
                return
    else:
        args.username = _target.username
        args.uid = int(_target.uid)
    if _prompt != "password":
        var value := _full_name.text.strip_edges()
        if _prompt == "name" and (value.is_empty() or value == _target.full_name):
            _invalid(L10n.text("Enter a new display name."))
            return
        var names := RegEx.create_from_string("^[\\p{L}\\p{N}][\\p{L}\\p{N} .’'·-]*$")
        if value.to_utf8_buffer().size() > 128 or (value and not names.search(value)):
            _invalid(L10n.text("Use a short name with letters, digits, spaces, dots, apostrophes or dashes."))
            return
        args.full_name = value
    cancel_prompt()
    _authorize.call("accounts", args)


func _invalid(message: String) -> void:
    _error.text = message
    _error.visible = true
