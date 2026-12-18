extends RefCounted
## Windows does not push clipboard updates into the game. Reading happens
## only at an explicit Paste action while no app is receiving text input.
const U = preload("res://ui/paint.gd")
const Links = preload("res://board/cards.gd")
const Actions = preload("res://keypad/actions.gd")
const LIMIT = 262144

var app
var db
var read_clipboard: Callable = _read
# An untouched clipboard preview never becomes a draft. Edited notes only
# live in this process and are private to their originating work corner.
var drafts: Dictionary = {}
var _paste := ""
var _note: Dictionary = {}
var _discard: Button
var _page: TextEdit
var _name: LineEdit
var _compass: Button
var _keep: Button
var _pin: Button


func setup(controller):
    app = controller
    db = app.db
    app.pages.note = show_editor
    app.screen_change.connect(_left)


func _read() -> Variant:
    if DisplayServer.clipboard_has_image():
        return DisplayServer.clipboard_get_image()
    if DisplayServer.clipboard_has():
        return DisplayServer.clipboard_get()
    return null


func paste():
    if app.mode not in ["", "bag", "album"] or app.busy or app.carry.dragging:
        return
    var value: Variant = read_clipboard.call()
    if value is Image:
        app.modules.web_photo.from_local(value)
        return
    if value is String and value.length() > LIMIT:
        app.toast("For long text, bring a file with Ctrl + O.", "help")
        return
    if not value is String or value.strip_edges().is_empty():
        app.toast("Copy a picture, text or a web address first. Drag files from Windows.", "help")
        return
    if drafts.has(db.active):
        app.open("note")
        app.toast("Finish this note first or paste into its text area.", "edit")
        return
    # Never put clipboard data in navigation arguments or journal snapshots.
    _paste = value
    app.open("note")
    _paste = ""


func _left(old: String, new: String):
    if old != "note" or new == old:
        return
    var edited := drafts.has(_note.get("key",""))
    _note = {}
    _page = null
    _name = null
    _keep = null
    _pin = null
    _compass = null
    if not edited and app.trail and app.trail.back()[0] == "note":
        app.trail.pop_back()


func _link(text: String) -> bool:
    return text.length() <= 4096 and Actions.web_address(text.strip_edges())


func show_editor(_parameters: Dictionary):
    var resumed: bool = drafts.has(db.active)
    var pasted := not _paste.is_empty()
    var title := "Unfinished note" if resumed else ("Paste into Pockets" if pasted else "New document")
    var intro := "Edit to keep a draft until you quit, or save a file to keep it on the island."
    if pasted:intro = "Check the content before saving. A link stays local until you open it."
    var box = app.ui.window(title, 778, 626, intro)
    var row = U.row(box, 15)
    U.texture(row, U.Art.icon("paper"), 48)
    var suggest := "Island notes.md"
    if pasted:
        suggest = Links.host(_paste.strip_edges()).validate_filename().left(78) + ".txt" if _link(_paste) else "Clipping.txt"
    _note = drafts.get(db.active, {"key": db.active, "label": suggest, "suggest": suggest,
        "text": _paste, "saving": false, "line": 0, "column": 0})
    _name = U.input(row, "Name and extension", _note.label)
    _name.name = "PaperName"
    _name.max_length = 96
    _name.select_all_on_focus = true
    U.stretch(_name)
    _page = U.text_box(box, "Start writing…", 286)
    _page.name = "PaperBody"
    U.stretch(_page, true)
    _page.text = _note.text
    if resumed:
        _page.set_caret_line(_note.line)
        _page.set_caret_column(_note.column)
    var actions = U.row(box, 9)
    _discard = U.button(actions, "Discard" if resumed else "Cancel", discard, U.FOG, U.INK)
    _discard.name = "PaperDiscard"
    U.gap(actions)
    _compass = U.button(actions, "Make compass", make_compass, U.MINT, U.PINE, "browser", 47, 12, 16, 17)
    _compass.name = "MakeCompass"
    _compass.tooltip_text = "Keep just the link in Pockets, without visiting the site."
    _pin = U.button(actions, "Pin to board", save.bind(true), U.SUN, U.INK, "pin", 47, 12, 16, 17)
    _pin.name = "PaperPin"
    _pin.tooltip_text = "Save a file and pin it to " + db.projects[db.active].name
    _keep = U.button(actions, "Save to pockets", save.bind(false), U.PINE, U.WHITE, "bag", 47, 14, 16, 17)
    _keep.name = "PaperSave"
    _keep.tooltip_text = "Save to Pockets    Ctrl + S"
    _page.text_changed.connect(_changed)
    _name.text_changed.connect(_changed)
    _refresh()
    if not pasted:
        _page.grab_focus.call_deferred()


func _changed(_label := ""):
    if not _note or _note.saving:return
    _note.label = _name.text
    _note.text = _page.text
    _note.line = _page.get_caret_line()
    _note.column = _page.get_caret_column()
    if not _note.text and _note.label == _note.suggest:
        drafts.erase(_note.key)
        _discard.text = "Cancel"
    else:
        drafts[_note.key] = _note
        _discard.text = "Discard"
    _compass.visible = _link(_note.text)


func discard():
    if not _note or _note.saving:return
    drafts.erase(_note.key)
    app.back()


func _refresh():
    _compass.visible = _link(_page.text)
    _name.editable = not _note.saving
    _page.editable = not _note.saving
    _compass.disabled = _note.saving
    _pin.disabled = _note.saving
    _keep.disabled = _note.saving
    _discard.disabled = _note.saving
    _keep.text = "Saving…" if _note.saving else "Save to pockets"


func make_compass():
    if not _note or _note.saving or not is_instance_valid(_page):
        return
    var link := _page.text.strip_edges()
    if not _link(link):
        app.toast("Keep a single web address without sign-in details.", "help")
        return
    var item: Dictionary = db.create("link", "", Vector2.ZERO, 0., int(db.next_slot("bag")) % 6)
    var label := _name.text.strip_edges().trim_suffix(".txt").trim_suffix(".md")
    item.name = (Links.host(link) if not label or _name.text.strip_edges() == _note.suggest else label).left(85)
    item.url = link
    _store(item, "", _note)


func save(pin := false):
    if not _note or _note.saving or not is_instance_valid(_page):
        return
    var label := _name.text.strip_edges()
    if not label or not label.is_valid_filename() or label.to_utf8_buffer().size() > 180:
        app.toast("Use a short, valid document name.", "help")
        _name.grab_focus()
        return
    if not label.get_extension():
        label += ".txt"
    _changed()
    _note.saving = true
    drafts[_note.key] = _note
    _refresh()
    var corner: String = _note.key if pin else ""
    app.service.request("import", {"name": label, "text": _page.text}, _saved.bind(corner, _note))


func _saved(data: Dictionary, corner: String, note: Dictionary):
    if data.has("error"):
        _failed(data.error, note)
        return
    _store(db.file_item(data), corner, note)


func _failed(text: String, note: Dictionary):
    note.saving = false
    if is_same(_note,note) and is_instance_valid(_page):
        _refresh()
    app.toast(text, "help")


func _store(item: Dictionary, corner: String, note: Dictionary):
    item = db.incoming(item)
    var problem: String = db.change({"put": [item]})
    if problem:
        _failed(problem, note)
        return
    drafts.erase(note.key)
    if is_same(_note, note) and app.mode == "note":
        app.back()
    app.sound.cue("paper")
    app.service.inventory_changed.emit()
    if corner and db.projects.has(corner):
        app.modules.board.pin_item(item.id, corner)
    else:
        app.toast(db.title(item.id) + "   ·   Saved to "+db.title(item.holder), "bag")


