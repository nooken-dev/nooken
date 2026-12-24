extends Node
## The same directory opens from the world, the dock, or the launcher.
const U := preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")

var app
var locations


func setup(controller) -> void:
    app = controller
    locations = app.locations
    app.pages.merge({"islands":directory, "location_types":types,
        "location_details":details, "location_form":form})


func directory(params: Dictionary) -> void:
    var entries: Array[Dictionary] = locations.destinations()
    var current: String = locations.current_instance()
    entries.sort_custom(func(a, b):
        if (a.id == current) != (b.id == current): return a.id == current
        return a.name.naturalnocasecmp_to(b.name) < 0)
    _directory(L10n.text("Travel"), entries, false, params.get("query", ""))


func types(params: Dictionary) -> void:
    var entries: Array = locations.options()
    entries.sort_custom(func(a, b): return a.name.naturalnocasecmp_to(b.name) < 0)
    _directory(L10n.text("New location"), entries, true, params.get("query", ""))


func _window(title: String, subtitle := "", compact := false) -> VBoxContainer:
    var height := U.px(U.BOOK_HEIGHT) * (.5 if compact else 1.)
    return app.ui.window(title, roundi(U.px(U.BOOK_WIDTH)), roundi(height), subtitle)


func _directory(title: String, entries: Array, type_picker: bool, query: String) -> void:
    var root := _window(title)
    root.name = "TravelDirectory"
    var toolbar := U.row(root, U.MD)
    var field := U.col(toolbar, U.XS)
    U.stretch(field)
    var label := L10n.text("Search location types") if type_picker else L10n.text("Search locations")
    U.txt(field, label, U.SMALL, U.INK, U.HEAVY)
    var search := U.input(field, L10n.text("Name") if type_picker else L10n.text("Name or type"), query)
    search.name = "TravelSearch"
    search.accessibility_name = label
    search.clear_button_enabled = true
    if not type_picker:
        var create := U.button(toolbar, L10n.text("New location"), app.open.bind("location_types"),
            U.ACTIVE, U.ACTIVE_INK, "plus", U.LARGE)
        create.size_flags_vertical = Control.SIZE_SHRINK_END
        create.name = "NewLocation"
    var empty := U.wrap(U.txt(root, "", U.BODY, U.SOFT))
    empty.name = "NoTravelResults"
    var scroll := U.scroll(root)
    scroll.name = "TravelResults"
    scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
    var list := U.col(U.stretch(U.pad(scroll, U.SM, U.SM)), U.GAP)
    var buttons: Array[Button] = []
    var current: String = locations.current_instance()
    for entry: Dictionary in entries:
        var kind_label: String = "" if type_picker else locations.type_name(entry.kind)
        var active: bool = not type_picker and entry.id == current
        var invoke := _new_location.bind(entry.id) if type_picker else _open_destination.bind(entry)
        var button := _row(list, entry, kind_label, active, invoke)
        buttons.append(button)
    var filter := func(value: String):
        app.args.query = value
        var term := value.strip_edges()
        var found := false
        for button in buttons:
            var words: String = button.get_meta(&"search")
            button.visible = not term or words.findn(term) >= 0
            found = found or button.visible
        empty.text = L10n.text("No matching location types.") if type_picker else L10n.text("No matching locations.")
        empty.visible = not found
        scroll.scroll_vertical = 0
    search.text_changed.connect(filter)
    search.text_submitted.connect(func(_value):
        for button in buttons:
            if button.visible:
                button.pressed.emit()
                return)
    filter.call(query)
    search.grab_focus()


func _row(parent: Control, entry: Dictionary, kind_label: String, active: bool, invoke: Callable) -> Button:
    if kind_label == entry.name: kind_label = ""
    var button := U.button(parent, "", invoke, U.FACE, U.INK, "", U.ROW_SM, 0)
    button.name = "TravelDestination_" + entry.id
    var caption: String = entry.name + (", " + kind_label if kind_label else "")
    button.set_meta(&"search", caption)
    button.accessibility_name = caption + (L10n.text(", you’re here") if active else "")
    button.tooltip_text = button.accessibility_name
    var line := U.row(button, U.MD)
    U.fill(line, U.MD)
    U.glyph(line, entry.icon, U.ICON_LG, U.PINE)
    var copy := U.col(line, U.XXS, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(copy)
    U.trim(U.txt(copy, entry.name, U.BODY, U.INK, U.HEAVY))
    if kind_label: U.trim(U.txt(copy, kind_label, U.SMALL, U.SOFT, U.REGULAR))
    if active: U.badge(line, L10n.text("You’re here"), U.MINT)
    U.glyph(line, "right", U.ICON, U.SOFT)
    return button


func _new_location(kind: String) -> void:
    app.open("region_form" if kind == "island" else "location_form", {"kind":kind})


func _open_destination(entry: Dictionary) -> void:
    app.open("location_details", {"id":entry.id})


func details(params: Dictionary) -> void:
    var entry: Dictionary = locations.destination(params.get("id", locations.current_instance()))
    if not entry:
        app.back.call_deferred()
        return
    var active: bool = locations.current_instance() == entry.id
    var local_controls: bool = active and entry.kind != "island" and entry.provider.has_method("draw_directory")
    var root := _window(entry.name, locations.type_name(entry.kind), not local_controls)
    var toolbar := Layout.flow(root)
    if active: U.badge(toolbar, L10n.text("You’re here"), U.MINT)
    else:
        U.button(toolbar, L10n.text("Visit"), locations.choose_instance.bind(entry.id),
            U.ACTIVE, U.ACTIVE_INK, "right").name = "VisitLocation"
    if app.db.location_instances.has(entry.id):
        U.button(toolbar, L10n.text("Rename"), app.open.bind("location_form", {"kind":entry.kind, "id":entry.id}),
            U.FACE, U.INK, "edit").name = "RenameLocation"
    if entry.kind == "island":
        U.button(toolbar, L10n.text("Open map"), app.open.bind("island_map", {"view":entry.id}),
            U.FACE, U.INK, "location").name = "OpenIslandMap"
    elif local_controls:
        var content := U.col(U.stretch(U.pad(U.scroll(root), U.HAIR, U.SM)), U.MD)
        entry.provider.draw_directory(content)


func form(params: Dictionary) -> void:
    var kind: String = params.get("kind", "")
    var id: String = params.get("id", "")
    if kind == "island" or not locations.options().any(func(place): return place.id == kind):
        app.back.call_deferred()
        return
    var title := L10n.text("Rename location") if id else L10n.text("New location")
    var root := _window(title, locations.type_name(kind), true)
    var field := U.col(root, U.XS)
    U.txt(field, L10n.text("Location name"), U.SMALL, U.INK, U.HEAVY)
    var initial: String = locations.destination(id).get("name", "") if id else locations.default_name(kind)
    var name_box := U.input(field, L10n.text("Location name"), initial)
    name_box.name = "LocationName"
    name_box.accessibility_name = L10n.text("Location name")
    name_box.max_length = 52
    var issue := U.wrap(U.txt(root, "", U.SMALL, U.CORAL, U.REGULAR))
    issue.name = "LocationError"
    issue.hide()
    U.gap(root, 0, 0)
    var actions := Layout.flow(root)
    actions.alignment = FlowContainer.ALIGNMENT_END
    var save := func():
        var result: Dictionary = locations.save_instance(kind, name_box.text, id)
        if result.has("error"):
            issue.text = result.error
            issue.show()
            name_box.grab_focus()
        elif id:
            app.back()
        else:
            locations.choose_instance(result.id)
    U.button(actions, L10n.text("Cancel"), app.back, U.CANCEL_FILL, U.ACTIVE_INK)
    U.button(actions, L10n.text("Save name") if id else L10n.text("Create and visit"), save,
        U.ACTIVE, U.ACTIVE_INK, "check" if id else "right").name = "SaveLocation"
    name_box.text_submitted.connect(func(_value): save.call())
    name_box.grab_focus()
    name_box.select_all()
