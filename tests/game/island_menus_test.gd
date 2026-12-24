extends "res://qa/ui_test.gd"
## Gameplay uses standalone windows. The field guide uses the Controls category.

func _field(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func _settle():
    await create_timer(.32).timeout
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
    await keyboard(KEY_B)
    await _settle()
    var ui = game.build_ui
    var catalog := ui.buttons.get("Catalog") as Button
    check(game.mode == "build" and catalog != null, "B opens Builder with catalog access")
    if not catalog:
        await done()
        return
    await click(catalog)
    await _settle()
    var sheet := _field("BuildCatalogWindow")
    check(game.mode == "build_catalog" and sheet and not _field("MenuBook"),
        "Builder opens a standalone Build catalog")
    if not sheet:
        await done()
        return
    var frame := sheet.get_global_rect()
    for group in ["Studio", "Media", "Homes"]:
        if not await _press("Catalog" + group): break
        check(game.args.get("section") == group and _field("BuildCatalogWindow").get_global_rect().is_equal_approx(frame),
            "The catalog keeps its frame when switching to %s" % group)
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
    await keyboard(KEY_I)
    await _settle()
    check(game.mode == "bag" and _field("PocketsWindow") and not _field("MenuBook"),
        "I opens Pockets in its own window")
    if await _press("IslandArchive"):
        check(game.mode == "archive" and _field("WindowClose") and not _field("MenuBook"),
            "Pockets opens a standalone archive")
        await keyboard(KEY_ESCAPE)
        await _settle()
        check(game.mode == "bag", "Back from the archive returns to Pockets")
    game.close_all()
    await keyboard(KEY_F1)
    await _settle()
    var controls := _field("SettingsControls")
    check(game.mode == "help" and _field("GuidePage") and controls
        and controls.accessibility_name.contains("selected"),
        "F1 opens the field guide inside Settings Controls")
    if await _press("GuideAlternative"):
        check(game.mode == "search" and _field("PropSearchWindow") and not _field("MenuBook"),
            "Find a prop opens in a standalone window")
    game.close_all()
    var overlay: Control = game.ui.overlay
    var normal := overlay.size
    overlay.size = Vector2(420, 560)
    var frames := {"build_catalog": "BuildCatalogWindow", "bag": "PocketsWindow", "search": "PropSearchWindow",
        "player_characters": "OptionsPage", "help": "OptionsPage"}
    for page: String in frames:
        game.open(page)
        await _settle()
        var menu := _field(frames[page])
        var compact := Rect2(Vector2.ZERO, overlay.size)
        check(menu and compact.grow(1.).encloses(menu.get_global_rect()),
            "Compact %s fits within %s (%s)" % [page, compact, menu.get_global_rect() if menu else "missing"])
        if page == "build_catalog":
            check(ui._catalog_grid.columns in [2, 3] and ui._catalog_grid.size.y > 0, "Catalog reflows on a narrow screen")
        if page == "bag":
            var grid: Control = game.modules.pockets.grid
            check(menu and grid.size.x <= menu.size.x and grid.size.y > 0,
                "Pocket previews fit on a narrow screen")
    overlay.size = normal
    await done()
