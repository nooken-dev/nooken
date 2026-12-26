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
        check(game.args.get("section") == group and is_instance_valid(sheet) and sheet == _field("BuildCatalogWindow")
            and sheet.get_global_rect().is_equal_approx(frame),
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
    room.grab_focus()
    await keyboard(KEY_F10, false, true)
    check("room" not in ui.pinned and room.has_focus() and not room.get_node("PinnedMark").visible,
        "Shift + F10 unpins in place without losing the matching tile")
    await keyboard(KEY_MENU)
    check("room" in ui.pinned and room.has_focus() and room.get_node("PinnedMark").visible,
        "The Menu key pins a piece without changing the search or starting placement")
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
    ui.buttons.room.grab_focus()
    await keyboard(KEY_F10, false, true)
    await _settle()
    check(ui.visible_choices.is_empty() and ui.buttons.Pins.has_focus(),
        "Removing the last pin returns focus to the pin control")
    game.close_all()
    await keyboard(KEY_I)
    await _settle()
    check(game.mode == "bag" and _field("PocketsWindow") and not _field("MenuBook"),
        "I opens Pockets in its own window")
    var pockets=game.modules.pockets
    await click(pockets.item_buttons.pocket_usb)
    await _settle()
    check(game.mode=="storage" and game.args.get("id")=="pocket_usb","Open the carried drive directly from Pockets")
    if await _press("StorageDetails") and await _press("OpenStorage"):
        await keyboard(KEY_ESCAPE)
        await _settle()
        check(game.mode=="bag","Switching between Details and storage never adds a Back loop")
    if game.mode!="bag":game.open("bag")
    if await _press("ItemDetails_pocket_usb"):
        check(game.mode=="item" and game.args.id=="pocket_usb","The separate details control never starts a drag or opens the drive")
        await keyboard(KEY_ESCAPE)
        await _settle()
    pockets.item_buttons.pocket_usb.grab_focus()
    await keyboard(KEY_F10,false,true)
    await _settle()
    check(game.mode=="item" and game.args.get("id")=="pocket_usb","Keyboard context opens the same drive details")
    await keyboard(KEY_ESCAPE)
    await _settle()
    check(game.mode=="bag" and pockets.item_buttons.pocket_usb.has_focus(),"Returning from details retains the selected pocket")
    if await _press("IslandArchive"):
        check(game.mode == "archive" and _field("WindowClose") and not _field("MenuBook"),
            "Pockets opens a standalone archive")
        await keyboard(KEY_ESCAPE)
        await _settle()
        check(game.mode == "bag", "Back from the archive returns to Pockets")
    game.close_all()
    game.open("build",{"id":"pocket_usb","only":true})
    await _settle()
    var cancel=game.ui.action.find_child("CancelPlacement",true,false)
    var exits=game.ui.action.find_children("*","Button",true,false).filter(func(button):return button.text in ["Done","Cancel"] and button.is_visible_in_tree())
    check(exits==[cancel] and not game.ui.action.find_child("BuilderTray",true,false),
        "A single-item placement has one Cancel action and no unrelated catalog")
    if cancel:await click(cancel)
    check(not game.mode and db.parent("pocket_usb")=="bag","Cancelling placement leaves the item where it was")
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
    game.open("send_to",{"id":"gift_letter"})
    await _settle()
    var destination := _field("SendTo_pocket_usb")
    var destination_title := destination.get_parent().find_child("DestinationTitle",true,false) as Label if destination else null
    check(destination_title and _field("SendToWindow").get_global_rect().encloses(destination.get_global_rect()) and
        destination_title.size.x >= destination_title.get_theme_font("font").get_string_size(
            destination_title.text,HORIZONTAL_ALIGNMENT_LEFT,-1,destination_title.get_theme_font_size("font_size")).x and
        destination_title.get_global_rect().end.y <= destination.global_position.y,
        "A narrow destination keeps its name above the action")
    game.open("storage",{"id":"pocket_usb"})
    await _settle()
    var storage := _field("StorageWindow")
    var move := _field("StoreHere_gift_letter")
    if not storage or not move:
        check(false,"Compact USB storage keeps the letter available")
        await done()
        return
    move.grab_focus()
    await _settle()
    check(Rect2(Vector2.ZERO,overlay.size).encloses(storage.get_global_rect()) and
        storage.get_global_rect().encloses(move.get_global_rect()) and move.get_meta("button_symbol")=="up",
        "Stacked storage scrolls the focused transfer into view and points to the upper list")
    overlay.size = normal
    await _settle()
    check(move.get_meta("button_symbol")=="back" and storage.get_global_rect().encloses(move.get_global_rect()),
        "Widening the same window restores side-by-side storage")
    await done()
