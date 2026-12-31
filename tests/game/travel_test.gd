extends "res://qa/ui_test.gd"

const OfficeFixture := preload("res://qa/fixtures/office_location.gd")
## Exercise the public Travel window with the real layout store and destination plug-ins.
const U := preload("res://ui/paint.gd")


class FieldStation extends Node:
    func build_interior(_stage) -> void:
        pass


func _button(key: String) -> Button:
    return game.ui.overlay.find_child(key, true, false) as Button


func _press(key: String) -> bool:
    await create_timer(.24).timeout
    var button := _button(key)
    check(button != null and button.is_visible_in_tree() and not button.disabled, "Travel control is available: " + key)
    if not button or not button.is_visible_in_tree() or button.disabled: return false
    await click(button)
    return true


func _open_travel() -> bool:
    await keyboard(KEY_T)
    await create_timer(.28).timeout
    check(game.mode == "islands" and game.ui.overlay.find_child("TravelDirectory", true, false)
        and not game.ui.overlay.find_child("MenuBook", true, false), "T opens the standalone Travel window")
    return game.mode == "islands"


func _arrived(message: String) -> void:
    var until := Time.get_ticks_msec() + 12000
    while game.busy and Time.get_ticks_msec() < until: await process_frame
    check(not game.busy and not game.mode, message)


func _name(value: String) -> void:
    var box := game.ui.overlay.find_child("LocationName", true, false) as LineEdit
    check(box != null and box.accessibility_name == "Location name", "Name uses a labeled Paint field")
    if box: box.text = value


func _new_form(kind: String) -> bool:
    return await _open_travel() and await _press("NewLocation") and await _press("TravelDestination_" + kind)


func _create(kind: String, label: String) -> String:
    if not await _new_form(kind): return ""
    _name(label)
    if not await _press("SaveLocation"): return ""
    await _arrived("Create and visit " + label)
    var id: String = game.locations.current_instance()
    var record: Dictionary = db.location_instances.get(id, {})
    check(record.get("kind") == kind and record.get("name") == label, "Arrive at the newly saved " + label)
    return id if record else ""


func _select(id: String, action := "TravelDestination_") -> bool:
    if not await _open_travel(): return false
    var search := game.ui.overlay.find_child("TravelSearch", true, false) as LineEdit
    var entry: Dictionary = game.locations.destination(id)
    if search and entry:
        search.text = entry.name
        search.text_changed.emit(search.text)
    return await _press(action + id)


func _visit(id: String) -> void:
    if await _select(id): await _arrived("Visit directly from the destination row")
    check(game.locations.current_instance() == id, "Arrive at the selected destination")


func _rename_item(id: String, label: String) -> void:
    var item: Dictionary = db.objects.get(id, {}).duplicate()
    check(not item.is_empty(), "Starter furnishing exists in this location")
    if not item: return
    item.name = label
    check(db.change({"put":[item]}).is_empty(), "Edit a real item in the location")


func exercise() -> void:
    var profile := profile_root().path_join("travel-" + str(Time.get_ticks_usec()))
    await boot(profile)
    if not install_moon():
        await done()
        return
    game.force_input = true
    db.settings.reduced_motion = true
    game.apply_settings()
    check(game.locations.options().size() >= 3, "Office and Moon are enabled for the scenario")
    if failures:
        await done()
        return

    if game.feeds.nested:
        await _dock_visit_office()
    else:
        await _visit(OfficeFixture.destination())
    check(db.area == OfficeFixture.floor(OfficeFixture.RECEPTION) and db.objects.has(OfficeFixture.furnishing("reception")), "Office arrives at the furnished reception")
    if failures:
        await done()
        return
    if await _open_travel(): _check_alignment(OfficeFixture.destination())
    game.close_all()
    var size := root.size
    var appearance := U.theme_mode(db.settings)
    root.size = Vector2i(1000, 654)
    U.apply_theme("dark")
    if await _open_travel(): _check_alignment(OfficeFixture.destination())
    game.close_all()
    root.size = size
    U.apply_theme(appearance)
    _rename_item(OfficeFixture.furnishing("reception"), "Original reception")
    var office := await _create(OfficeFixture.kind(), "Design Office")
    if office.is_empty():
        await done()
        return
    var office_floor: String = game.locations.instance_area(office, OfficeFixture.RECEPTION)
    var studio: String = game.locations.instance_area(office, OfficeFixture.STUDIO)
    var reception := OfficeFixture.furnishing("reception", OfficeFixture.RECEPTION, office)
    check(db.area == office_floor and db.objects[reception].area == office_floor, "The new office has its own furnished reception")
    _rename_item(reception, "Design reception")
    if await _select(office) and await _press("OfficeLobby2"): await _arrived("Go to the studio in this office")
    check(db.area == studio, "The studio is part of the selected office")
    if await _select(office): await _press("OfficeCurtains2")
    check(not db.settings.location_curtains[studio], "Curtains are saved per office floor")
    game.close_all()

    var other_office := ""
    if await _new_form(OfficeFixture.kind()):
        _name("design office")
        if await _press("SaveLocation"):
            var issue := game.ui.overlay.find_child("LocationError", true, false) as Label
            check(issue and issue.visible and game.mode == "location_form", "Duplicate names report an inline error")
        _name("Meeting Office")
        if await _press("SaveLocation"):
            await _arrived("Create the second custom office")
            other_office = game.locations.current_instance()
    check(other_office not in ["", OfficeFixture.destination(), office], "Offices can be created repeatedly")
    if other_office and await _select(other_office, "TravelRename_"):
        _name("Event Office")
        if await _press("SaveLocation"):
            check(db.location_instances[other_office].name == "Event Office", "Rename a saved location in place")
            game.close_all()
    await _visit(office)
    check(db.area == studio and db.objects[reception].name == "Design reception"
        and db.objects[OfficeFixture.furnishing("reception")].name == "Original reception", "Return to the saved floor and independent office edits")

    await _visit("moon")
    check(db.area == "@moon" and db.objects.has("moon_jeep"), "Existing Moon base keeps its rover and area")
    _rename_item("moon_jeep", "Original rover")
    var moon := await _create("moon", "South Moon Base")
    if moon.is_empty():
        await done()
        return
    var moon_surface: String = game.locations.instance_area(moon, "@moon")
    var rover := "moon_jeep_" + moon
    var cabin := "moon_home_" + moon
    check(db.area == moon_surface and db.objects[rover].area == moon_surface and db.objects[cabin].area == moon_surface,
        "New Moon base has an independent rover and cabin")
    _rename_item(rover, "South rover")
    await game.enter_room(cabin)
    check(db.area == cabin and game.locations.current_instance() == moon, "A cabin belongs to its own base")
    var second_moon := await _create("moon", "North Moon Base")
    check(second_moon not in ["", moon, "moon"], "Moon bases can be created repeatedly")
    check(db.objects[rover].name == "South rover" and db.objects.moon_jeep.name == "Original rover",
        "Rover edits in one base leave the other bases intact")

    if await _new_form("island"):
        var field := game.ui.overlay.find_child("IslandNameField", true, false) as LineEdit
        check(field != null, "New island has a labeled name field")
        if field: field.text = "Test Island"
        if await _press("SaveIsland"): await _arrived("Create an island through the same Travel window")
        if game.mode == "region_form":
            var issue := game.ui.overlay.find_child("IslandError", true, false) as Label
            check(false, "Island creation result: " + (issue.text if issue else "missing validation message"))
            await done()
            return
    var island: String = game.locations.current_instance()
    check(db.islands.get(island, {}).get("name") == "Test Island", "Island creation still creates a named region")
    if await _select(island, "TravelMap_"):
        check(game.mode == "island_map" and _button("VisitIsland") != null, "Open the island map from its details")
        game.close_all()
    await _many_locations()

    await _visit(moon)
    check(db.area == cabin, "The Moon base remembers which room you were in")
    await game.shutdown()
    game.queue_free()
    db = null
    await process_frame
    await boot(profile)
    game.force_input = true
    check(game.locations.current_instance() == moon and db.area == cabin and db.objects[rover].name == "South rover",
        "Restart inside the saved Moon base with its edits")
    await _visit(office)
    check(db.area == studio and not db.settings.location_curtains[studio]
        and db.objects[reception].name == "Design reception", "Restart preserves the custom office and its floor settings")
    check(db.location_instances.get(other_office, {}).get("name") == "Event Office"
        and db.islands.get(island, {}).get("name") == "Test Island", "Other saved destinations are still listed after restart")
    check(not game.plugins.set_enabled("nooken.office", false) and game.locations.current() == "island",
        "Disabling Office returns to an island")
    check(game.locations.destination(office).is_empty() and db.objects[reception].name == "Design reception",
        "A disabled location disappears from Travel and keeps its saved furnishings")
    check(not game.plugins.set_enabled("nooken.office", true), "Re-enable Office")
    await _visit(office)
    check(db.area == studio and db.objects[reception].name == "Design reception",
        "A re-enabled location restores its own floor and furnishings")
    await done()


func _many_locations() -> void:
    var provider := FieldStation.new()
    game.add_child(provider)
    for n in 12:
        var kind := "station_" + str(n)
        var area := "@" + kind
        var label := "Field Station %02d" % n
        game.locations.register(provider, {"id":kind,"name":label,"icon":"location","area":area,
            "spawn":Vector2.ZERO,"default_instance":false}, {area:{"name":label,"size":Vector2(6, 5)}})
        var saved: Dictionary = game.locations.save_instance(kind, label)
        check(saved.has("id"), "Save a destination for another registered location type")
    var size := root.size
    root.size = Vector2i(1000, 654)
    var open := false
    if game.feeds.nested:
        open = await _dock_browse_many()
    else:
        open = await _open_travel()
    if open:
        _check_alignment(game.locations.current_instance())
        var scroll := game.ui.overlay.find_child("TravelResults", true, false) as ScrollContainer
        var search := game.ui.overlay.find_child("TravelSearch", true, false) as LineEdit
        check(scroll and scroll.get_v_scroll_bar().visible and root.get_visible_rect().encloses(scroll.get_global_rect()),
            "Many locations scroll inside the narrow Travel window")
        if search:
            search.text = "Field Station 11"
            search.text_changed.emit(search.text)
            await keyboard(KEY_ENTER)
            await _arrived("Enter on a search result visits it directly")
            check(db.location_of(db.area) == "station_11", "The additional location opens in its own saved area")
    game.close_all()
    root.size = size


func _check_alignment(current: String) -> void:
    var search := game.ui.overlay.find_child("TravelSearch", true, false) as LineEdit
    var create := _button("NewLocation")
    var row := game.ui.overlay.find_child("TravelRow_" + current, true, false) as Control
    var label := row.find_child("TravelName", true, false) as Label if row else null
    var badge := row.find_child("TravelCurrent", true, false) as Control if row else null
    var art := row.find_child("TravelArt", true, false) as Control if row else null
    check(search and create and search.get_global_rect().position.y == create.get_global_rect().position.y
        and search.size.y == create.size.y, "Search and New location share a horizontal line")
    check(search and row and label and badge and art and row.get_index() == 0
        and absf(search.global_position.x - row.global_position.x) <= 1.
        and absf(art.get_global_rect().get_center().y - label.get_global_rect().get_center().y) <= 1.
        and absf(badge.get_global_rect().get_center().y - label.get_global_rect().get_center().y) <= 1.,
        "The current row aligns to the search field and centers its artwork, name, and status")
    if game.locations.destinations().size() <= 3:
        var scroll := game.ui.overlay.find_child("TravelResults", true, false) as ScrollContainer
        var content := scroll.get_child(0) as Control if scroll and scroll.get_child_count() else null
        check(content and not scroll.get_v_scroll_bar().visible
            and scroll.size.y - content.get_combined_minimum_size().y <= U.px(U.MD),
            "The Travel window fits the short list without excess space")


func _dock_visit_office() -> void:
    await create_timer(.35).timeout
    var dock: Control = game.monitors.workspace.dock
    var badge := dock.find_child("ReturnIsland", true, false) as Button
    if not badge:
        check(false, "Find the dock location badge")
        return
    await click(badge)
    await create_timer(.3).timeout
    var menu := dock.find_child("LocationMenu", true, false) as Control
    check(menu and not game.mode and root.get_visible_rect().encloses(menu.get_global_rect()),
        "The dock opens an anchored switcher")
    if not menu: return
    var island := menu.find_child("DockDestination_bay", true, false) as Button
    var office := menu.find_child("DockDestination_" + OfficeFixture.destination(), true, false) as Button
    var moon := menu.find_child("DockDestination_moon", true, false) as Button
    check(island and office and moon and island.icon and office.icon and moon.icon
        and island.get_theme_stylebox("normal").bg_color != office.get_theme_stylebox("normal").bg_color
        and moon.get_theme_stylebox("normal").bg_color != office.get_theme_stylebox("normal").bg_color,
        "The quick switcher shows each location’s artwork and color")
    if not office: return
    await click(office)
    await _arrived("The dock visits Office with one choice")


func _dock_browse_many() -> bool:
    await create_timer(.35).timeout
    var dock: Control = game.monitors.workspace.dock
    var badge := dock.find_child("ReturnIsland", true, false) as Button
    if not badge: return false
    await click(badge)
    await create_timer(.3).timeout
    var menu := dock.find_child("LocationMenu", true, false) as Control
    var browse := dock.find_child("DockAllLocations", true, false) as Button
    var scroll := dock.find_child("LocationChoices", true, false) as ScrollContainer
    check(menu and browse and scroll and scroll.get_v_scroll_bar().visible
        and menu.get_global_rect().encloses(browse.get_global_rect())
        and root.get_visible_rect().encloses(menu.get_global_rect()),
        "Many location types scroll while All locations stays visible in the dock switcher")
    if not browse: return false
    await click(browse)
    await create_timer(.28).timeout
    check(game.mode == "islands", "The quick switcher opens the Travel window")
    return game.mode == "islands"
