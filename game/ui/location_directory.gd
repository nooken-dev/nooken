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
        "location_controls":controls, "location_form":form})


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


func _window(title: String, height: int, subtitle := "") -> VBoxContainer:
    return app.ui.window(title, U.px(U.BOOK_WIDTH), height, subtitle)


func _directory(title: String, entries: Array, type_picker: bool, query: String) -> void:
    var root := _window(title, 0)
    root.name = "TravelDirectory"
    var fields := U.col(U.pad(root, U.XS, 0), U.XS)
    var label := L10n.text("Search location types") if type_picker else L10n.text("Search locations")
    U.txt(fields, label, U.SMALL, U.INK, U.HEAVY)
    var toolbar := Layout.flow(fields)
    var search := U.input(toolbar, L10n.text("Name") if type_picker else L10n.text("Name or type"), query, U.ACTION)
    U.min_width(search, U.PICKER)
    search.size_flags_vertical = Control.SIZE_FILL
    search.name = "TravelSearch"
    search.accessibility_name = label
    if not type_picker:
        var create := U.button(toolbar, L10n.text("New location"), app.open.bind("location_types"),
            U.ACTIVE, U.ACTIVE_INK, "plus")
        create.size_flags_vertical = Control.SIZE_FILL
        create.name = "NewLocation"
    var empty_label := L10n.text("No matching location types.") if type_picker else L10n.text("No matching locations.")
    var scroll := U.scroll(root)
    scroll.name = "TravelResults"
    var inset := U.stretch(U.pad(scroll, U.XS, U.XS))
    var list := U.col(inset, U.SM)
    var results: Array[Dictionary] = []
    var current: String = locations.current_instance()
    for entry: Dictionary in entries:
        var kind_label: String = "" if type_picker else locations.type_name(entry.kind)
        var row := _type_row(list, entry) if type_picker else _destination_row(list, entry, kind_label, entry.id == current)
        row.search = "%s %s" % [entry.name, kind_label]
        results.append(row)
    var empty := U.wrap(U.txt(list, empty_label, U.BODY, U.SOFT))
    empty.name = "NoTravelResults"
    var filter := func(value: String):
        app.args.query = value
        var term := value.strip_edges()
        var found := false
        for row in results:
            row.control.visible = not term or row.search.findn(term) >= 0
            found = found or row.control.visible
        empty.visible = not found
        scroll.scroll_vertical = 0
    search.text_changed.connect(filter)
    search.text_submitted.connect(func(_value):
        for row in results:
            if row.action and row.control.visible:
                row.action.pressed.emit()
                return)
    filter.call(query)
    _fit_scroller(root, scroll, inset, func() -> float:
        # Keep the window steady while the filter hides rows.
        var height := float(U.px(U.SM) * maxi(0, results.size() - 1))
        for row in results: height += row.control.get_combined_minimum_size().y
        return maxf(height, empty.get_combined_minimum_size().y) + 2 * U.px(U.XS))
    search.grab_focus()


func _type_row(parent: Control, entry: Dictionary) -> Dictionary:
    var button := U.button(parent, "", _new_location.bind(entry.id), U.FACE, U.INK, "", U.ROW_SM, 0, U.R_CARD)
    button.name = "TravelDestination_" + entry.id
    button.accessibility_name = entry.name
    button.tooltip_text = entry.name
    var inset := U.pad(button, U.MD, U.SNUG)
    U.fill(inset)
    var line := U.row(inset, U.MD)
    _art(line, entry)
    U.trim(U.txt(line, entry.name, U.BODY, U.INK, U.HEAVY))
    U.glyph(line, "right", U.ICON_MD, U.PINE)
    var fit := func():
        button.custom_minimum_size.y = maxf(U.px(U.ROW_SM), inset.get_combined_minimum_size().y)
    inset.minimum_size_changed.connect(fit)
    U.watch_palette(button, fit)
    fit.call()
    return {"control":button, "action":button}


func _destination_row(parent: Control, entry: Dictionary, kind_label: String, here: bool) -> Dictionary:
    var card := U.sheet(parent, U.FACE, U.R_CARD, U.MD, U.SNUG)
    card.name = "TravelRow_" + entry.id
    card.add_theme_stylebox_override(&"panel", U.plate(U.FACE, U.R_CARD, U.MD, U.SNUG, 0, U.CARD_OUTLINE, U.RULE))
    U.min_height(card, U.ROW_SM)
    var row := U.row(card)
    _art(row, entry)
    var headline := U.trim(U.txt(row, entry.name, U.BODY, U.INK, U.HEAVY))
    headline.name = "TravelName"
    headline.tooltip_text = entry.name
    if here:
        U.badge(row, L10n.text("You’re here"), U.MINT, U.PINE, U.CAPTION).name = "TravelCurrent"
    elif kind_label != entry.name:
        var kind := U.trim(U.txt(row, kind_label, U.CAPTION, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_RIGHT))
        kind.name = "TravelType"
        kind.size_flags_stretch_ratio = .35
        U.bind_appearance(kind, ^"custom_maximum_size:x", U.px.bind(U.WIDE))
        kind.tooltip_text = kind_label
    var actions := U.row(row, U.SM)
    var primary: Button
    if entry.kind == "island":
        var open_map: Callable = app.open.bind("island_map", {"view":entry.id})
        var map: Button
        if here:
            map = U.button(actions, L10n.text("Open map"), open_map, U.FACE, U.INK, "location")
        else:
            map = U.round_btn(actions, "location", L10n.text("Open map") + " · " + entry.name, open_map)
        map.name = "TravelMap_" + entry.id
        if here: primary = map
    elif app.db.location_instances.has(entry.id):
        var rename := U.round_btn(actions, "edit", L10n.text("Rename") + " · " + entry.name,
            app.open.bind("location_form", {"kind":entry.kind, "id":entry.id}))
        rename.name = "TravelRename_" + entry.id
    if not here:
        primary = U.button(actions, L10n.text("Visit"), locations.choose_instance.bind(entry.id), U.FACE, U.INK, "right")
        primary.name = "TravelDestination_" + entry.id
        primary.accessibility_name = L10n.text("Visit") + " · " + entry.name
    elif _has_controls(entry):
        primary = U.button(actions, L10n.text("Local controls"),
            app.open.bind("location_controls", {"id":entry.id}), U.FACE, U.INK, "location")
        primary.name = "TravelDestination_" + entry.id
    return {"control":card, "action":primary}


func _art(parent: Control, entry: Dictionary) -> void:
    var badge := U.sheet(parent, entry.get("ribbon", U.RIBBON), U.R_SMALL, U.XXS, U.XXS)
    badge.size_flags_vertical = U.MID
    badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
    badge.name = "TravelArt"
    U.bind_icon(U.texture(badge, null, U.ICON_XL), app.ui.location_badge.bind(entry))


func _new_location(kind: String) -> void:
    app.open("region_form" if kind == "island" else "location_form", {"kind":kind})


func _has_controls(entry: Dictionary) -> bool:
    var provider = entry.get("provider")
    return provider != null and provider.has_method("draw_directory")


func controls(params: Dictionary) -> void:
    var entry: Dictionary = locations.destination(params.get("id", locations.current_instance()))
    if not entry or entry.id != locations.current_instance() or not _has_controls(entry):
        app.back.call_deferred()
        return
    var root := _window(entry.name, 0, locations.type_name(entry.kind))
    var scroll := U.scroll(root)
    var inset := U.stretch(U.pad(scroll, U.FOCUS, U.FOCUS))
    var content := U.col(inset, U.MD)
    entry.provider.draw_directory(content)
    _fit_scroller(root, scroll, inset, func() -> float: return inset.get_combined_minimum_size().y)


func _fit_scroller(root: Control, scroll: ScrollContainer, inset: Control, content_height: Callable) -> void:
    var overlay: Control = app.ui.overlay
    var shell := root.get_parent_control()
    var fit := func():
        var height := minf(U.px(U.BOOK_HEIGHT), overlay.size.y - 2 * U.px(U.XXL))
        var chrome := shell.get_combined_minimum_size().y - scroll.get_combined_minimum_size().y
        scroll.custom_minimum_size.y = minf(content_height.call(), maxf(U.px(U.ACTION), height - chrome))
    inset.minimum_size_changed.connect(fit)
    overlay.resized.connect(fit)
    root.tree_exiting.connect(overlay.resized.disconnect.bind(fit), CONNECT_ONE_SHOT)
    U.watch_palette(root, fit)
    fit.call()


func form(params: Dictionary) -> void:
    var kind: String = params.get("kind", "")
    var id: String = params.get("id", "")
    if kind == "island" or not locations.options().any(func(place): return place.id == kind):
        app.back.call_deferred()
        return
    var title := L10n.text("Rename location") if id else L10n.text("New location")
    var root := _window(title, 0, locations.type_name(kind))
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
