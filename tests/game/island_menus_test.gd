extends "res://qa/ui_test.gd"
## Follow the same route from the phone to the catalog and the placement HUD
## that a player uses. In particular, the sheet and dock must share pin state.

func _field(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func _settle():
    await create_timer(.24).timeout
    await RenderingServer.frame_post_draw


func _press(id: String) -> bool:
    var button := _field(id)
    if not button or not button.is_visible_in_tree():
        check(false, "Missing control " + id)
        return false
    await click(button)
    await _settle()
    return true


func exercise():
    await boot()
    game.force_input = true
    await keyboard(KEY_TAB)
    await _settle()
    if not await _press("PhoneIsland") or not await _press("PhoneToolBuild"):
        await done()
        return
    var ui = game.build_ui
    var sheet := _field("MenuSheet")
    check(game.mode == "build_catalog" and sheet != null, "Phone opens the build catalog sheet")
    if not sheet:
        await done()
        return
    var frame := sheet.get_global_rect()
    for group in ["Studio", "Media", "Homes"]:
        if not await _press("Catalog" + group): break
        check(game.args.get("section") == group and _field("MenuSheet").get_global_rect().is_equal_approx(frame),
            "Switch to %s without moving or resizing the book" % group)
    await capture("island_catalog")
    var search := _field("CatalogSearch") as LineEdit
    if not search:
        check(false, "Catalog search remains available")
        await done()
        return
    search.text = "Quick room"
    search.text_changed.emit(search.text)
    await _settle()
    check(ui.visible_choices == ["room"], "Search filters the active category")
    if not ui.buttons.has("room"):
        await done()
        return
    var room: Button = ui.buttons.room
    var caption := room.find_child("CatalogLabel", true, false) as Label
    check(caption and caption.text == "Quick room" and caption.size.y > 0 and room.get_global_rect().encloses(caption.get_global_rect()),
        "The visual label remains visible inside its illustrated tile")
    check(frame.encloses(room.get_global_rect()) and room.accessibility_name == "Quick room",
        "Results fit the sheet and expose their label")
    await hit(room.get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
    await _settle()
    check("room" in ui.pinned and game.mode == "build_catalog", "Right-click pins a piece without placing it")
    await click(ui.buttons.room)
    await _settle()
    check(game.mode == "build" and game.builder.kind == "room" and game.builder.mode == "room",
        "The catalog starts real room placement")
    if not ui.buttons.has("Pins"):
        check(false, "Builder shows the pin tool")
        await done()
        return
    await capture("island_room_tools")
    await click(ui.buttons.Pins)
    await _settle()
    check(ui.buttons.has("room") and game.builder.section == "Pins", "Pinned pieces also appear in the dock")
    await click(ui.buttons.Catalog)
    await _settle()
    check(game.mode == "build_catalog", "The dock reopens the full catalog")
    await keyboard(KEY_ESCAPE)
    await _settle()
    check(game.mode == "build" and game.builder.section == "Pins", "Back restores the previous dock")
    game.close_all()
    game.open("bag")
    await _settle()
    check(_field("MenuSheet").get_global_rect().is_equal_approx(frame), "Pockets and catalog use the same frame")
    await _press("IslandBuild")
    check(game.mode == "build_catalog", "The island rail goes to the same catalog")
    var overlay: Control = game.ui.overlay
    var normal := overlay.size
    overlay.size = Vector2(420, 560)
    for page in ["build_catalog", "bag", "player_characters", "phone"]:
        game.open(page)
        await _settle()
        var menu := _field("OptionsPage" if page == "player_characters" else "MenuSheet")
        var viewport := _field("MenuScroll") as ScrollContainer
        var compact := Rect2(Vector2.ZERO, overlay.size)
        check(menu and viewport and compact.encloses(menu.get_global_rect()) and
            not viewport.get_h_scroll_bar().visible, "Compact %s uses the available paper width" % page)
        if page == "build_catalog":
            check(ui._catalog_grid.columns in [2, 3] and ui._catalog_grid.size.y > 0, "Catalog reflows on a narrow screen")
        if page == "bag":
            check(game.modules.pockets.grid.columns in [2, 3] and game.modules.pockets.grid.size.y > 0,
                "Pocket previews reflow on a narrow screen")
    overlay.size = normal
    await done()
