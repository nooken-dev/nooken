extends "res://qa/ui_test.gd"
## Use the real plugin manager, Builder, Rust validator and a disposable island.
const Kit := preload("res://plugins/external/christmas/kit.gd")
const World := preload("res://desktop/agent_world.gd")
const ID := "puffin.christmas"
var area: String
var profile: String


func exercise():
    profile = profile_root().path_join("christmas-" + str(Time.get_ticks_usec()))
    await boot(profile)
    check(not game.plugins.plugin(ID), "Christmas starts disabled on a new profile")
    check(not game.plugins.set_enabled(ID, true) and game.plugins.plugin(ID) != null,
        "Enable the Christmas collection for the winter village")
    if not game.plugins.plugin(ID):
        await done()
        return
    area = "bay_" + db.native.uid()
    check(not db.change({"islands":{area:{"name":"Snowfall", "style":"alpine"}}}), "Create test island")
    game.stage.arrive(area, Vector2(0., 6.), 0.)
    var catalog := World.call_tool(game, "puffin_build_catalog", {"section":Kit.SECTION, "limit":48})
    check(catalog.get("items", []).size() == Kit.IDS.size(), "All Christmas pieces are available to island tools")
    for kind in Kit.IDS:
        var model: MeshInstance3D = game.stage.Props.make(kind, 0)
        check(model.mesh and model.mesh.get_surface_count() == 1 and model.material_override.shader == Kit.SKIN,
            "One shared painted surface for " + kind)
        model.free()
    for kind in Kit.PORTRAITS:
        for style in 6:
            var art: AtlasTexture = game.ui.U.Art.icon(kind, style)
            check(art and art.atlas and Rect2(Vector2.ZERO, art.atlas.get_size()).encloses(art.region),
                "Portrait %s %d" % [kind, style])
    game.open("build")
    await create_timer(.33).timeout
    var ui = game.build_ui
    await click(ui.buttons[Kit.SECTION])
    check(ui.visible_choices.size() == Kit.IDS.size() + 3, "Builder has 24 pieces and three arrangements")
    if DisplayServer.get_name() != "headless": await capture("christmas_builder")
    ui.start_search()
    await process_frame
    for pair in [["xmas carpet", "snowflake_rug"], ["new year fireworks", "new_year_stars"], ["holiday house", "winter_chalet"]]:
        ui._query(pair[0])
        check(pair[1] in ui.visible_choices, "Find " + pair[0])
    ui.close_search()
    await process_frame
    var layouts: Array = db.build_collections[Kit.SECTION].layouts
    for i in layouts.size():
        var entry: Dictionary = layouts[i]
        ui.buttons[entry.uid].pressed.emit()
        await process_frame
        check(game.builder.kind == "layout" and game.builder.plan == entry, "Select " + entry.name)
        var at: Vector2 = [Vector2.ZERO, Vector2(0., 9.), Vector2(0., -8.)][i]
        var patch: Dictionary = game.builder.layouts.create(entry, "scene%d" % i, at, 0.)
        var issue: String = db.change(patch, true)
        check(not issue, "Build " + entry.name + " " + issue)
        game.builder.reset()
        await process_frame
    game.close_all()
    if failures:
        await done()
        return
    check(db.mounted("scene1_2").size() == 4, "Table carries the tree, cookies, cocoa and gingerbread")
    var table_items: Array = db.mounted("scene1_2")
    check(not db.change(db.pocket_resize(4)), "Use a small pocket bar")
    game.builder.selected = ["scene1_2"]
    game.builder.store_selected()
    check(db.mounted("scene1_2").size() == 4, "Pocket keeps the table and four decorations together when five slots are unavailable")
    prepare_pockets()
    game.builder.selected = ["scene1_2"]
    game.builder.erase_selected()
    check(not db.objects.has("scene1_2") and table_items.all(func(o): return db.parent(o.id) == "bag"),
        "Pack all the decorations when removing the table")
    game.builder.history(true)
    check(db.mounted("scene1_2").size() == 4, "Undo puts all four decorations back on the table")
    check(db.native.can_stand(area, Vector2(0., 9.), .1), "Walk across the carpet")
    for id in ["scene1_1", "scene1_3"]:
        game.use(id)
        check(game.stage.sit == id, "Sit on " + db.title(id))
        game.use(id)
    for id in ["scene0_1", "scene0_2"]:
        check(game.stage.nodes[id].has_meta("bay_entry"), "The door has its own hinge")
        await game.enter_room(id)
        check(db.area == id, "Enter " + db.title(id))
        var indoors := World.call_tool(game, "puffin_build_catalog", {"section":Kit.SECTION, "limit":48})
        check(indoors.items.size() == Kit.IDS.size() - 3, "Skip houses and fireworks indoors")
        var inside: Dictionary = game.builder.layouts.create(layouts[1], id + "_inside", Vector2.ZERO, .0)
        var issue: String = db.change(inside)
        check(not issue, "Furnish " + db.title(id) + " " + issue)
        await game.enter_room(area)
        check(db.area == area, "Leave " + db.title(id))
    var deco := []
    for i in Kit.WALL.size():
        var panel: Dictionary = db.create("wall", "panel%d" % i, Vector2(10., i*3.))
        var piece: Dictionary = db.create(Kit.WALL[i])
        piece.merge({"on":panel.id, "z":.131, "y":1.}, true)
        deco.append_array([panel, piece])
    check(not db.change({"put":deco}), "Mount a wreath and garland on separate walls")
    var paint: ShaderMaterial = game.stage.nodes.scene0_0.material_override
    check(paint.get_shader_parameter("animate"), "Toy and decoration animation is on")
    db.settings.reduced_motion = true
    game.apply_settings()
    check(not paint.get_shader_parameter("animate"), "Reduced motion steadies existing pieces")
    db.settings.reduced_motion = false
    game.apply_settings()
    game.open("plugins")
    var card: Node = game.ui.find_child("Plugin_" + ID.validate_node_name(), true, false)
    card.pressed.emit()
    game.ui.find_child("ChristmasCollection", true, false).pressed.emit()
    check(game.mode == "build_catalog" and game.args.section == Kit.SECTION, "Open the seasonal collection from plugin settings")
    game.back()
    game.ui.find_child("TogglePlugin", true, false).pressed.emit()
    check(not game.plugins.plugin(ID) and not paint.get_shader_parameter("animate"), "Disable from the Plugins page")
    game.close_all()
    game.open("build")
    await process_frame
    check(not ui.buttons.has(Kit.SECTION), "Disabling removes the tab")
    ui.start_search()
    await process_frame
    ui._query("christmas")
    check(ui.visible_choices.is_empty(), "Disabled pieces and sets stay out of search")
    game.close_all()
    var count: int = db.objects.size()
    await game.shutdown()
    game.queue_free()
    db = null
    ui = null
    await process_frame
    await process_frame
    await boot(profile)
    check(not game.plugins.plugin(ID) and db.objects.size() == count and game.stage.nodes.has("scene0_0"),
        "Reload the island with Christmas off without losing any objects")
    await game.enter_room("scene0_1")
    check(db.area == "scene0_1" and db.mounted("scene0_1_inside_2").size() == 4,
        "A saved house and its contents still work while disabled")
    check(not game.plugins.set_enabled(ID, true) and db.build_collections.has(Kit.SECTION), "Restore the collection")
    await game.shutdown()
    game.queue_free()
    db = null
    await process_frame
    await process_frame
    var patch := profile.path_join("default-off.toml")
    var config := FileAccess.open(patch, FileAccess.WRITE)
    config.store_string("[plugins]\nchristmas_enabled = false\n")
    config.close()
    OS.set_environment("PUFFIN_GAME_CONFIG", patch)
    await boot()
    check(not game.plugins.plugin(ID) and not db.build_collections.has(Kit.SECTION),
        "A new island respects the Christmas startup setting")
    await done()
