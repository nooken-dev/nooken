extends Node
## The same keypad can be reached from the desk, a keyboard or the island.
## Layouts are per corner. Editing is staged until Save so a drag, bad URL or
## interruption never turns a live shortcut into a half-written one.
const U = preload("res://ui/paint.gd")
const Keypads = preload("res://keypad/kit.gd")
const Layout = preload("res://keypad/layout.gd")
const Actions = preload("res://keypad/actions.gd")
const Cap = preload("res://keypad/button.gd")
const Inspector = preload("res://keypad/inspector.gd")
const BODIES := [&"keypad.case_finish_1", &"keypad.case_finish_2", &"keypad.case_finish_3", &"keypad.case_finish_4", &"keypad.case_finish_5", &"keypad.case_finish_6"]
const COLOUR_ERROR := &"keypad.colour_error"

var app
var db
var actions
var inspector
var source := ""
var corner := ""
var active_corner := ""
var saved := []
var keys := []
var drafts := {}
var selected := 0
var editing := false
var swapping := false
var confirm := false
var controls := {}
var switches: Array = []
var refresh_queued := false

func setup(controller) -> void:
    app = controller
    db = app.db
    app.pages["keypad"] = open_pad
    actions = Actions.new(app)
    inspector = Inspector.new(self)
    db.changed.connect(_changed)
    app.stage.regenerated.connect(_schedule_refresh)
    app.screen_change.connect(_leave)
    active_corner = db.active
    set_process_input(false)

func _process(_dt: float) -> void:
    if app.initialized and db.active != active_corner:
        active_corner = db.active
        _schedule_refresh()

func _changed(ids: Array, _tiles: Array) -> void:
    for id in ids:
        if db.objects.get(id, {}).get("kind") in ["computer", "keypad"]:
            _schedule_refresh()
            return

func _schedule_refresh() -> void:
    if not refresh_queued:
        refresh_queued = true
        _refresh.call_deferred()

func _refresh() -> void:
    refresh_queued = false
    _each_pad(func(model, _id, obj): Keypads.update_model(db, model, obj))

func _each_pad(visit: Callable) -> void:
    for id in app.stage.nodes:
        var obj: Dictionary = db.objects.get(id, {})
        if obj.get("kind") == "keypad" and is_instance_valid(app.stage.nodes[id]):
            visit.call(app.stage.nodes[id], id, obj)
    if db.objects.get(db.hand, {}).get("kind") == "keypad" and is_instance_valid(app.stage.hands):
        visit.call(app.stage.hands, db.hand, db.objects[db.hand])

func _animate(project: String, index: int) -> void:
    _each_pad(func(model, _id, obj):
        if Layout.corner_for(db, obj) == project:
            Keypads.press(model, index))

func trigger(index: int, id := "") -> bool:
    if index < 0 or index > 8 or not app.initialized or app.busy:
        return false
    if id and not db.objects.has(id):
        app.toast("That desk has moved away.", "help")
        return false
    var project := Layout.corner_for(db, db.objects.get(id, {}))
    var key: Dictionary = Layout.bank(db.projects[project])[index]
    if key.action == "clear":
        app.open("keypad", {"id": id, "edit": true, "index": index})
        return true
    _animate(project, index)
    if app.mode == "":
        if app.sound.typing_enabled(project):app.sound.keystroke(project)
        else:app.sound.cue("click")
    return actions.run(project, key, db.objects.get(id,{}).get("computer",""))

func dirty() -> bool:
    return not drafts.is_empty() or (editing and changed_count() > 0)

func _leave(previous: String, _next: String) -> void:
    if previous != "keypad":
        return
    if editing and changed_count():
        drafts[corner] = {"keys": keys, "saved": saved, "index": selected}
    editing = false
    swapping = false
    inspector.clear()
    switches.clear()
    controls.clear()
    keys = []
    saved = []
    set_process_input(false)

func open_pad(params: Dictionary) -> void:
    source = params.get("id", "")
    corner = Layout.corner_for(db, db.objects.get(source, {}))
    if not source and params.get("edit",false) and db.projects.has(params.get("corner","")):
        corner = params.corner
    saved = Layout.bank(db.projects[corner])
    keys = saved.duplicate(true)
    selected = clampi(int(params.get("index", 0)), 0, 8)
    editing = false
    set_process_input(true)
    app.ui.dim(0.40)
    if params.get("edit", false):
        edit_layout()
    else:
        _compose()

func edit_layout() -> void:
    if drafts.has(corner):
        var draft: Dictionary = drafts[corner]
        drafts.erase(corner)
        keys = draft.keys
        saved = draft.saved
        selected = draft.index
        app.toast("Your layout draft is here. Save keys to apply it.", "edit")
    editing = true
    _compose()

func changed_count() -> int:
    var count := 0
    for i in keys.size():
        if keys[i] != saved[i]:
            count += 1
    return count

func _cancel() -> void:
    if editing and changed_count() and not confirm:
        confirm = true
        _footer()
        return
    editing = false
    if app.args.has("corner"):
        app.back()
        return
    app.args.erase("edit")
    saved = Layout.bank(db.projects[corner])
    keys = saved.duplicate(true)
    _compose()

func _keep_editing() -> void:
    confirm = false
    _footer()

func save() -> bool:
    if not editing or not db.projects.has(corner):
        return false
    var project: Dictionary = db.projects[corner]
    if saved != Layout.bank(project):
        app.toast("The saved layout changed. Cancel to reload it.", "help")
        return false
    for i in 9:
        if keys[i] == saved[i]:
            continue
        var reason: String = actions.validate(keys[i])
        if reason:
            select_key(i)
            if keys[i].action in ["web", "draft"]:
                var field: TextEdit = inspector.fields["addresses" if keys[i].action == "web" else "body"]
                field.grab_focus()
            elif keys[i].action in Actions.TARGETS:
                inspector.draw(keys[i].action)
            # Keep the warning attached to the editor so it clears as soon as
            # the field is corrected, even after a fast paste and save.
            controls.note.tooltip_text = reason
            return false
    var count := changed_count()
    if count:
        var normalized := keys.duplicate(true)
        for key in normalized:
            key.label = str(key.label).strip_edges()
            if not key.label:
                key.label = Layout.default_label(key.action)
            if key.action == "web":
                key.addresses = "\n".join(actions.urls(key))
            elif key.action == "draft":
                key.body = str(key.get("body", "")).strip_edges()
        # Save a detached snapshot so failure cannot change the live keys.
        var record: Dictionary = project.duplicate()
        record[Layout.FIELD] = normalized
        var snapshot: Dictionary = db.projects.duplicate()
        snapshot[corner] = record
        if not db.persist("projects", snapshot):
            app.toast(db.warning, "help")
            return false
        project[Layout.FIELD] = normalized
        saved = Layout.bank(project)
        keys = saved.duplicate(true)
        _refresh()
    editing = false
    if app.args.has("corner"):
        app.back()
    else:
        app.args.erase("edit")
        _compose()
    if count:
        app.toast("Saved %d key%s in %s" % [count, "" if count == 1 else "s", project.name], "check")
    return true

func _style() -> int:
    return posmod(int(db.objects.get(source, {}).get("style", db.projects[corner].get("style", 0))), 6)

func _compose() -> void:
    swapping = false
    confirm = false
    inspector.clear()
    if is_instance_valid(controls.get("shell")):
        var old: Control = controls.shell
        old.get_parent().remove_child(old)
        old.queue_free()
    controls = {}
    switches = []
    var shell := U.sheet(app.ui.overlay, U.PAPER, 34, 23, 18, 15)
    controls.shell = shell
    U.anchor(shell, Control.PRESET_CENTER, Vector2(1322 if editing else 704, 808))
    var root := U.col(shell, 11)
    _header(root)
    var body := U.row(root, 22)
    U.stretch(body, true)
    _rack(body)
    if editing:
        var surface := U.sheet(body, &"keypad.compose_panel", 25, 17, 15, 0)
        U.stretch(surface, true)
        controls.inspector = U.col(surface, 9)
        inspector.draw()
    controls.footer = U.col(root, 0)
    refresh_keys()
    _footer()
    app.ui.set_window_panel(shell)

func _header(parent: Control) -> void:
    var line := U.row(parent, 13)
    U.texture(line, preload("res://keypad/desk_keys.svg"), 68)
    var legend := U.col(line, -3, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(legend)
    U.txt(legend, "Edit desk keys" if editing else "Desk keys", 29, U.DARK, 960)
    var item: Dictionary = db.objects.get(source, {})
    var name: String = "Shared by this corner’s keyboards"
    if item.get("kind") == "keyboard":
        name = "On this keyboard and its desk pad"
    var instructions := "Drag to swap or tap a key to change its action." if editing else name
    if app.args.has("corner"): instructions = db.projects[corner].name+"  ·  "+instructions
    U.trim(U.txt(legend, instructions, 17, U.SOFT, 740))
    if editing:
        controls.count = U.txt(line, "", 18, U.PINE, 870)
        controls.swap = U.button(line, "Swap", _swap_mode, U.SEA, U.PINE, "move", 47, 15)
        controls.swap.tooltip_text = "Swap this key with another"
        controls.cancel = U.button(line, _return_label(), _cancel, U.FOG, U.INK, "back", 47, 15)
    else:
        U.button(line, "Edit draft" if drafts.has(corner) else "Edit keys", edit_layout, U.SUN, U.INK, "edit", 47, 15)
        U.round_btn(line, "close", "Back to island", app.back, 47, U.FOG, U.INK)

func _rack(parent: Control) -> void:
    var tint: StringName = BODIES[_style()]
    var rack := U.sheet(parent, tint, 37, 19, 12, 5)
    rack.custom_minimum_size.x = 656
    rack.size_flags_vertical = U.MID
    if not editing:
        U.stretch(rack)
    var housing := U.plate(tint, 37, 18, 13, 5, U.blend(tint, &"keypad.case_shade", 0.22), 1)
    housing.border_width_bottom = 8
    rack.add_theme_stylebox_override("panel", housing)
    var front := U.col(rack, 9)
    var title := U.row(front, 7)
    U.gap(title, 7)
    for light in [&"keypad.ready_indicator", &"keypad.activity_indicator", &"keypad.alert_indicator"]:
        var bulb := U.panel(title, light, 7)
        bulb.custom_minimum_size = Vector2(13, 13)
        bulb.size_flags_vertical = U.MID
    U.trim(U.txt(title, db.projects[corner].name, 21, U.WHITE, 900, HORIZONTAL_ALIGNMENT_CENTER)).tooltip_text = db.projects[corner].name
    for i in 4:
        var groove := U.panel(title, U.blend(tint, &"keypad.case_shade", 0.32), 5)
        groove.custom_minimum_size = Vector2(8, 16)
        groove.size_flags_vertical = U.MID
    U.gap(title, 7)
    var bed := U.sheet(front, &"keypad.rack_panel", 35, 14, 14, 0)
    var grid := U.grid(bed, 3, 12)
    for i in 9:
        var cap = Cap.new()
        cap.name = "DeskKey%d" % (i + 1)
        grid.add_child(cap)
        cap.size_flags_horizontal = U.H
        cap.pressed.connect(_pressed.bind(i))
        cap.swap_requested.connect(swap_keys)
        cap.mouse_entered.connect(_hover.bind(i))
        cap.mouse_exited.connect(_hover.bind(-1))
        cap.focus_entered.connect(_hover.bind(i))
        cap.focus_exited.connect(_hover.bind(-1))
        switches.append(cap)

func _footer() -> void:
    U.clear(controls.footer)
    var line := U.row(controls.footer, 10)
    line.custom_minimum_size.y = 50
    if not editing:
        controls.hint = U.trim(U.txt(line, "", 18, U.PINE, 815))
        _hover(-1)
        U.key(line, "Alt + 0", U.MINT, U.PINE)
        U.txt(line, "Open", 17, U.SOFT, 800)
    elif confirm:
        U.glyph(line, "help", 29, COLOUR_ERROR)
        U.stretch(U.txt(line, "Discard your unsaved changes?", 20, COLOUR_ERROR, 880))
        U.button(line, "Keep editing", _keep_editing, U.MINT, U.PINE, "edit", 49)
        U.button(line, "Discard changes", _cancel, U.CORAL, U.WHITE, "trash", 49)
    else:
        var helper := U.row(line, 7)
        helper.custom_minimum_size.x = 655
        U.key(helper, "1 – 9", U.FOG, U.INK)
        U.txt(helper, "Select a key", 17, U.SOFT)
        U.gap(helper, 11)
        U.key(helper, "Ctrl + S", U.FOG, U.INK)
        U.txt(helper, "Save", 17, U.SOFT)
        U.gap(helper)
        U.button(helper, "Reset key", _reset, U.FOG, U.INK, "reload", 44, 12, 14, 17)
        controls.note = U.trim(U.txt(line, "", 17, U.SOFT, 780))
        U.button(line, "Save keys", save, U.PINE, U.WHITE, "check", 50, 23)
        _status()

func _return_label() -> String:
    return "Back to settings" if app.args.has("corner") else "Try keys"

func _status() -> void:
    if not editing:
        return
    var count := changed_count()
    controls.count.text = "%d unsaved" % count if count else ""
    controls.cancel.text = "Cancel" if count else _return_label()
    controls.swap.text = "Pick another key" if swapping else "Swap"
    if confirm or not is_instance_valid(controls.get("note")):
        return
    var key: Dictionary = keys[selected]
    var warning: String = actions.validate(key)
    controls.note.text = warning if warning else ("Pick the other key to swap." if swapping else "Alt + %d on the island" % (selected + 1))
    controls.note.tooltip_text = controls.note.text
    U.font_color(controls.note, COLOUR_ERROR if warning else U.SOFT)

func _hover(i: int) -> void:
    if editing or not is_instance_valid(controls.get("hint")):
        return
    var hint := "1 – 9 here    ·    Alt + 1 – 9 on the island"
    if i >= 0 and i < keys.size():
        hint = actions.describe(keys[i])
    controls.hint.text = hint
    controls.hint.tooltip_text = hint

func refresh_keys() -> void:
    for i in 9:
        _refresh_key(i)
    _status()

func _refresh_key(i: int) -> void:
    var key: Dictionary = keys[i]
    var cap = switches[i]
    cap.set_key(i, key, editing, i == selected, keys[i] != saved[i], not actions.validate(key).is_empty())
    cap.tooltip_text = "%s   ·   Alt + %d\n%s" % [key.label, i + 1, actions.describe(key)]

func changed() -> void:
    if confirm:
        _keep_editing()
    swapping = false
    _refresh_key(selected)
    _status()

func _pressed(i: int) -> void:
    if app.mode != "keypad" or app.busy:
        return
    app.sound.cue("click")
    switches[i].pulse()
    if editing:
        if swapping and selected != i:
            swap_keys(selected, i)
        else:
            select_key(i)
        return
    if keys[i].action == "clear":
        selected = i
        edit_layout()
        return
    if not trigger(i, source) and app.mode == "keypad" and actions.validate(keys[i]):
        selected = i
        edit_layout()

func select_key(i: int) -> void:
    var last := selected
    selected = i
    if i != last:
        _refresh_key(last)
    changed()
    inspector.draw()

func swap_keys(a: int, b: int) -> void:
    if not editing or a == b or a < 0 or b < 0 or a > 8 or b > 8:
        return
    var temp = keys[a]
    keys[a] = keys[b]
    keys[b] = temp
    _refresh_key(a)
    select_key(b)
    switches[b].pulse()

func _swap_mode() -> void:
    swapping = not swapping
    if confirm:
        _keep_editing()
    _status()

func _reset() -> void:
    keys[selected] = Layout.fresh(Layout.DEFAULTS[selected])
    select_key(selected)

func _input(event: InputEvent) -> void:
    if app.mode != "keypad" or app.busy or not event is InputEventKey or not event.pressed or event.echo:
        return
    if app._choosing_file():
        return
    var key: int = event.keycode
    var ctrl: bool = event.ctrl_pressed or event.meta_pressed
    var focus := get_viewport().gui_get_focus_owner()
    var typing := focus is TextEdit or focus is LineEdit
    if editing and key == KEY_ESCAPE:
        if confirm:
            _keep_editing()
        elif swapping:
            _swap_mode()
        elif inspector.page:
            inspector.draw()
        elif typing:
            focus.release_focus()
        else:
            _cancel()
    elif editing and ctrl and key == KEY_S:
        save()
    elif not typing and not ctrl and not event.shift_pressed and key >= KEY_1 and key <= KEY_9:
        _pressed(key - KEY_1)
    elif not typing and not ctrl and key >= KEY_KP_1 and key <= KEY_KP_9:
        _pressed(key - KEY_KP_1)
    elif not editing and key == KEY_E and not ctrl:
        edit_layout()
    elif editing and not typing and key in [KEY_UP, KEY_LEFT, KEY_DOWN, KEY_RIGHT]:
        var direction: int = {KEY_UP: -3, KEY_LEFT: -1, KEY_DOWN: 3, KEY_RIGHT: 1}[key]
        select_key(posmod(selected + direction, 9))
    else:
        return
    app.consume()
