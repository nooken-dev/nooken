extends RefCounted
## Clipboard bytes are requested only on an explicit paste. The Pockets
## button still offers a preview. The keyboard shortcut places a copy.
const U = preload("res://ui/paint.gd")
const Book = preload("res://ui/menu_book.gd")
const Layout = preload("res://ui/menu_layout.gd")
const Links = preload("res://features/board/cards.gd")
const Actions = preload("res://features/keypad/actions.gd")
const LIMIT = 262144

var app
var db
var read_clipboard: Callable = _read
var _host_generation := 0
var _preview_request := 0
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
    if OS.get_name()=="macOS":
        var paths: Array = app.feeds._call("clipboard_files").get("paths",[])
        if paths: return PackedStringArray(paths)
    if DisplayServer.clipboard_has_image():
        return DisplayServer.clipboard_get_image()
    if DisplayServer.clipboard_has():
        return DisplayServer.clipboard_get()
    return null


func host_focus() -> void:
    # Switching out lets a new host copy take precedence over an old app
    # selection. The counter changes on the next in-game copy, not on reads.
    if db.native.has_method("desktop_clipboard_generation"):
        _host_generation = db.native.desktop_clipboard_generation()


func _uses_windows_clipboard() -> bool:
    return OS.get_name() == "Linux" and OS.has_environment("WSL_DISTRO_NAME") and read_clipboard == _read


func paste_here(destination: Dictionary) -> void:
    if db.native.has_method("desktop_clipboard_generation"):
        var generation: int = db.native.desktop_clipboard_generation()
        if generation and generation != _host_generation:
            app.service.watch(db.native.desktop_paste(), receive_offer.bind(destination))
            return
    if _uses_windows_clipboard():
        app.service.request("clipboard_host", {}, _host_pasted.bind(destination))
    else:
        _paste_value(read_clipboard.call(), destination)


func _host_pasted(data: Dictionary, destination: Dictionary) -> void:
    if data.is_empty():
        _paste_value(read_clipboard.call(), destination)
    else:
        receive_offer(data, destination)


func _paste_value(value: Variant, destination: Dictionary) -> void:
    if value is Image and not value.is_empty():
        var image: Image = value
        if image.get_width() > 10000 or image.get_height() > 5760 or image.get_size().x * image.get_size().y > 24000000:
            app.toast(L10n.text("Copy the image file itself for pictures over 24 megapixels."), "help")
            return
        if image.has_mipmaps() or image.get_format() not in [Image.FORMAT_RGBA8,Image.FORMAT_RGB8]:
            image = image.duplicate()
            image.clear_mipmaps()
            image.convert(Image.FORMAT_RGBA8)
        app.service.watch(db.native.print_photo("Clipboard.png", image.get_size(), image.get_data()),
            app.service.commit_delivery.bind(destination))
    elif value is PackedStringArray:
        receive_offer({"paths":value}, destination)
    elif value is String and not value.is_empty():
        _paste_text(value, destination)
    else:
        app.service.request("clipboard_files", {}, receive_offer.bind(destination))


func receive_offer(data: Dictionary, destination: Dictionary, note_name := "Clipboard.txt") -> void:
    if data.has("paths"):
        if data.paths.size()>64:
            app.toast(L10n.text("Copy up to 64 files at a time."), "help")
        elif data.paths.is_empty():
            app.toast(L10n.text("Copy files, an image, text or a web link first."), "help")
        else:
            app.service.queue_import(PackedStringArray(data.paths), destination.holder, "import", destination.spot)
    elif data.has("clipboard_text"):
        _paste_text(data.clipboard_text, destination, note_name)
    else:
        app.service.commit_delivery(data, destination)


func _paste_text(value: String, destination: Dictionary, note_name := "Clipboard.txt") -> void:
    var text := value.strip_edges()
    if not text:
        app.toast(L10n.text("Copy some text or a web link first."), "help")
    elif value.length() > LIMIT:
        app.toast(L10n.text("For long text, copy the file itself."), "help")
    elif _link(text):
        app.service.commit_delivery({"kind":"link","url":text,"name":Links.host(text).left(85)}, destination)
    else:
        app.service.request("import", {"name":note_name,"text":value}, app.service.commit_delivery.bind(destination))


func paste():
    if app.mode not in ["", "bag", "album"] or app.busy or app.carry.dragging:
        return
    if _uses_windows_clipboard():
        _preview_request += 1
        app.service.request("clipboard_host", {"preview":true}, _host_preview.bind(_preview_request, db.active))
    else:
        _preview(read_clipboard.call())


func _host_preview(data: Dictionary, request: int, corner: String) -> void:
    if request != _preview_request or corner != db.active or app.busy or app.carry.dragging:
        return
    if data.has("clipboard_png"):
        var image := Image.new()
        if image.load_png_from_buffer(Marshalls.base64_to_raw(data.clipboard_png)) == OK:
            _preview(image)
        else:
            app.toast(L10n.text("Couldn’t read this clipboard image."), "help")
    elif data.has("error"):
        app.toast(data.error, "help")
    elif data.has("clipboard_text"):
        _preview(data.clipboard_text)
    else:
        _preview(read_clipboard.call())


func _preview(value: Variant) -> void:
    if value is Image:
        if not app.pages.has("web_photo"):
            app.toast(L10n.text("Import the picture as a file or enable the Phone plugin to crop it."), "camera")
        else:
            app.plugins.call_hook(&"preview_photo", [value, false])
        return
    if value is String and value.length() > LIMIT:
        app.toast(L10n.text("For long text, bring a file with Ctrl + O."), "help")
        return
    if not value is String or value.strip_edges().is_empty():
        app.toast(L10n.text("Copy a picture, text or a web address first. Drag files from Windows."), "help")
        return
    if drafts.has(db.active):
        app.open("note")
        app.toast(L10n.text("Finish this note first or paste into its text area."), "edit")
        return
    # Never put clipboard data in navigation arguments or journal snapshots.
    _paste = value
    app.open("note")
    _paste = ""


func _left(old: String, new: String):
    if old != new:
        _preview_request += 1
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
    var title := L10n.text("Unfinished note") if resumed else (L10n.text("Paste into Pockets") if pasted else L10n.text("New document"))
    var intro := "Edit to keep a draft until you quit, or save a file to keep it on the island."
    if pasted:intro = "Check the content before saving. A link stays local until you open it."
    var box := Book.new().setup(app, title, intro)
    var row = U.row(box, U.LG)
    U.texture(row, U.Art.icon("paper"), U.ICON_HERO)
    var suggest := "Island notes.md"
    if pasted:
        suggest = Links.host(_paste.strip_edges()).validate_filename().left(78) + ".txt" if _link(_paste) else "Clipping.txt"
    _note = drafts.get(db.active, {"key": db.active, "label": suggest, "suggest": suggest,
        "text": _paste, "saving": false, "line": 0, "column": 0})
    _name = U.input(row, L10n.text("Name and extension"), _note.label)
    _name.name = "PaperName"
    _name.max_length = 96
    _name.select_all_on_focus = true
    U.stretch(_name)
    _page = U.text_box(box, L10n.text("Start writing…"), U.EDIT_PAGE, L10n.text("Note"))
    _page.name = "PaperBody"
    U.stretch(_page, true)
    _page.text = _note.text
    if resumed:
        _page.set_caret_line(_note.line)
        _page.set_caret_column(_note.column)
    var actions := Layout.flow(box)
    _discard = U.button(actions, L10n.text("Discard") if resumed else L10n.text("Cancel"), discard, U.CANCEL_FILL, U.ACTIVE_INK)
    _discard.name = "PaperDiscard"
    _compass = U.button(actions, L10n.text("Make compass"), make_compass, U.FACE, U.INK, "browser")
    _compass.name = "MakeCompass"
    _compass.tooltip_text = L10n.text("Keep just the link in Pockets, without visiting the site.")
    _pin = U.button(actions, L10n.text("Pin to board"), save.bind(true), U.FACE, U.INK, "pin")
    _pin.name = "PaperPin"
    _pin.tooltip_text = L10n.text("Save a file and pin it to ") + db.projects[db.active].name
    _keep = U.button(actions, L10n.text("Save to pockets"), save.bind(false), U.ACTIVE, U.ACTIVE_INK, "bag")
    _keep.name = "PaperSave"
    _keep.tooltip_text = L10n.text("Save to Pockets    Ctrl + S")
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
        _discard.text = L10n.text("Cancel")
    else:
        drafts[_note.key] = _note
        _discard.text = L10n.text("Discard")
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
    _keep.text = L10n.text("Saving…") if _note.saving else L10n.text("Save to pockets")


func make_compass():
    if not _note or _note.saving or not is_instance_valid(_page):
        return
    var link := _page.text.strip_edges()
    if not _link(link):
        app.toast(L10n.text("Keep a single web address without sign-in details."), "help")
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
        app.toast(L10n.text("Use a short, valid document name."), "help")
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
        app.toast(db.title(item.id) + L10n.text("   ·   Saved to ")+db.title(item.holder), "bag")


