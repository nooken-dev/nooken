extends Node
## Share one render pipeline across the meeting UI and remote requests.
## Only the source ID and a public result survive a completed export.
signal finished(id: String)

const PowerPoint := preload("res://plugins/bundled/meetings/pptx.gd")

var app
var db
var _render: Callable
var _active := ""
var _results := {}
var _staged := ""
var _worker := Thread.new()
var _importing := false
var _disabled := false


func setup(game, render: Callable) -> void:
    app = game
    db = app.db
    _render = render


func status(id: String) -> Dictionary:
    return _results.get(id, {}).duplicate()


func start(item: Dictionary, on: String = "", at := Vector2.ZERO) -> String:
    if _active:
        return L10n.text("Wait for the current meeting export to finish.")
    if not item.get("id") is String or not item.id or not item.get("meeting") is Dictionary:
        return L10n.text("Add meeting content before exporting.")
    var content: Dictionary = item.meeting
    if not content.get("title", "") is String:
        return L10n.text("Check the meeting title.")
    match item.get("kind"):
        "meeting_tv":
            if not _render.is_valid() or not content.get("slides") is Array or not content.slides:
                return L10n.text("Add slides before exporting a PowerPoint file.")
            for slide in content.slides:
                if not slide is Dictionary:
                    return L10n.text("Check the slides before exporting.")
        "handout":
            if not content.get("markdown") is String or not content.markdown.strip_edges():
                return L10n.text("Add text before exporting a handout.")
        _:
            return L10n.text("Choose a meeting TV or a handout.")

    var spot := {}
    var table: Dictionary = db.objects.get(on, {})
    if table and not table.holder and table.area == item.area and db.spec(on).get("surface", false):
        spot = {"on": on, "at": at, "area": table.area, "pose": db.world_transform(table)}
    _active = item.id
    _results.erase(_active)
    if _results.size() >= 64:
        _results.erase(_results.keys().front())
    _results[_active] = {"state": "pending"}
    _prepare.call_deferred(item.kind, content.duplicate(true), spot)
    return ""


func _prepare(kind: String, content: Dictionary, spot: Dictionary) -> void:
    if _disabled: return
    # A fixed prefix avoids reserved device names. The source title is never
    # a path, and only the exporter chooses the file extension.
    var title: String = content.get("title", "")
    var clean := RegEx.create_from_string(r"[\p{Cc}\p{Cf}]").sub(title, "", true)
    var stem := clean.validate_filename().left(48).strip_edges().rstrip(". ")
    var suffix := " - " + stem if stem else ""
    if kind == "handout":
        var args := {"name": "Handout" + suffix + ".md", "text": content.markdown}
        _import(args, spot)
        return

    var images := []
    for index in content.slides.size():
        var image: Image = await _render.call(content, index)
        if _disabled: return
        if not image or image.is_empty():
            _fail(L10n.text("Could not render slide %d.") % (index + 1))
            return
        var bytes = await _background(image.save_png_to_buffer)
        if _disabled: return
        if not bytes is PackedByteArray or bytes.is_empty():
            _fail(L10n.text("Could not encode slide %d.") % (index + 1))
            return
        images.append(bytes)
    var folder: String = db.root.path_join("Meeting-" + db.native.uid())
    if DirAccess.make_dir_absolute(folder) != OK:
        _fail(L10n.text("Could not prepare a PowerPoint copy."))
        return
    _staged = folder.path_join("Slides" + suffix + ".pptx")
    var problem = await _background(PowerPoint.write.bind(_staged, title, content.slides, images))
    if _disabled: return
    if problem != "":
        _cleanup()
        _fail(L10n.text("Could not write the PowerPoint copy."))
        return
    _import({"path": _staged}, spot)


func _import(args: Dictionary, spot: Dictionary) -> void:
    _importing = true
    app.service.request("import", args, _imported.bind(spot))


func deactivate() -> void:
    _disabled = true
    # Once a copy is submitted, finish the import so it has a place in the save.
    if not _importing or app.busy: queue_free()


# Keep encoding and archive I/O off the render thread. The single export
# queue retains the image until encoding is complete, even during shutdown.
func _background(job: Callable) -> Variant:
    if _worker.start(job, Thread.PRIORITY_LOW) != OK: return null
    while _worker.is_alive(): await get_tree().process_frame
    return _worker.wait_to_finish()


func _imported(data: Dictionary, spot: Dictionary) -> void:
    _cleanup()
    if data.has("error"):
        _fail(L10n.text("Could not import the meeting file."))
        return
    var pocket: Dictionary = db.incoming(db.file_item(data))
    var placed := _place(pocket, spot)
    if not placed and db.change({"put": [pocket]}):
        _fail(L10n.text("Could not store the meeting file in Pockets."))
        return
    _results[_active] = {"state": "ready", "destination": "surface" if placed else db.title(pocket.holder).to_lower()}
    if placed:
        app.service.landed.emit(pocket.id)
    else:
        app.toast(pocket.filename + "   ·   "+db.title(pocket.holder), "bag")
    app.service.inventory_changed.emit()
    _complete()


func _place(pocket: Dictionary, spot: Dictionary) -> bool:
    # The table can move or fill up while slides render. Native validation
    # checks the final footprint. Undo retrieves the newly imported file.
    if not spot:
        return false
    var table: Dictionary = db.objects.get(spot.on, {})
    if not table or table.holder or table.area != spot.area or not db.spec(spot.on).get("surface", false):
        return false
    if not spot.pose.is_equal_approx(db.world_transform(table)):
        return false
    var placed := pocket.duplicate(true)
    placed.merge({"holder": "", "slot": 0, "on": spot.on, "area": spot.area,
        "x": spot.at.x, "y": db.catalog[table.kind].size[2], "z": spot.at.y}, true)
    return not db.change({"put": [placed]}, true, false, false, {"direct": true, "landing": pocket})


func _fail(reason: String) -> void:
    _results[_active] = {"state": "failed", "reason": reason}
    app.toast(reason, "help")
    _complete()


func _complete() -> void:
    var id := _active
    _active = ""
    _importing = false
    if _disabled: queue_free()
    finished.emit(id)


func _cleanup() -> void:
    if _staged:
        DirAccess.remove_absolute(_staged)
        DirAccess.remove_absolute(_staged.get_base_dir())
        _staged = ""


func _exit_tree() -> void:
    if _worker.is_started(): _worker.wait_to_finish()
    _cleanup()
