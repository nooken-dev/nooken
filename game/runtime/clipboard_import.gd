extends RefCounted
## Import clipboard and app drag offers into the captured island destination.
const Links = preload("res://features/board/cards.gd")
const LIMIT = 262144

var app
var db
var read_clipboard: Callable = _read
var _host_generation := 0


func setup(controller):
    app = controller
    db = app.db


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
    elif Links.bookmark_url_ok(text):
        app.service.commit_delivery({"kind":"link","url":text,"name":Links.host(text).left(85)}, destination)
    else:
        app.service.request("import", {"name":note_name,"text":value}, app.service.commit_delivery.bind(destination))
