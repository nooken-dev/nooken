extends "res://qa/ui_test.gd"

const OfficeFixture := preload("res://qa/fixtures/office_location.gd")
## Real location changes, pocket slots, Builder views and machine-facing catalog.
const World := preload("res://desktop/agent_world.gd")
const OFFICE := "nooken.office"


func _catalog(section: String) -> Array:
    var page := World.call_tool(game, "nooken_build_catalog", {"section":section, "limit":50})
    return page.items.map(func(o): return o.kind)


func _locked(slot: int) -> bool:
    var button: Button = game.ui.quick_slot(slot)
    return button.disabled and not button.has_meta("carry_id") and button.tooltip_text == "Reserved in another location"


func _check_search(name: String, hidden: String) -> void:
    game.open("search", {"query":name})
    check(not game.modules.pockets.item_buttons.has(hidden), "Locate hides " + name)
    game.open("quick_find", {"query":name})
    check(not game.modules.quick_find.results.any(func(r): return r.get("id") == hidden), "Launcher hides " + name)
    game.close_all()


func _layouts(shown: String, hidden: String) -> void:
    game.open("my_layouts")
    var labels: Array = game.ui.overlay.find_children("*", "Label", true, false).map(func(label): return label.text)
    check(shown in labels and hidden not in labels, "Your layouts shows only compatible sets in " + game.locations.current())
    game.close_all()


func _partitions(b) -> void:
    check(b.strokes.accepts("office_divider"), "Draw glass partitions in a line")
    var door: Dictionary = db.objects[OfficeFixture.furnishing("door_tide")]
    for kind in ["office_divider", "door"]:
        b.choose(kind)
        var candidate: Dictionary = b.placement(Vector2(door.x, door.z))
        check(candidate.put.size() == 1 and candidate.put[0].id == door.id and b.commit(candidate)
            and db.objects[door.id].kind == kind, "Replace the Tide office panel in place with " + kind)
    b.reset()


func exercise():
    await boot()
    check(game.plugins.plugin(OFFICE) != null, "Stage the Office extension for this test")
    if failures:
        await done()
        return
    prepare_pockets()
    var b = game.builder
    var ui = game.build_ui
    var plans = b.layouts
    var pocket = game.modules.pockets
    check(_catalog("Office").is_empty() and "fir" in _catalog("Garden"), "Island catalog excludes office-only pieces")
    var garden: Dictionary = plans.from_selection(["trunk", "door_tulips"])
    check(not garden.yard and not plans.save(garden, "Garden pair"), "Save a tagged set with a shared icon and no yard flag")
    check(not db.transfer("red_pear", "bag"), "Pocket an island tree")
    var tree_slot: int = db.objects.red_pear.slot
    game.hotkey(tree_slot)
    check(db.hand == "red_pear", "Hold the tree before travel")
    ui.pinned = ["fir", "office_chair", "desk"]
    game.open("islands")
    await game.locations.choose(OfficeFixture.destination())
    check(game.locations.current() == OfficeFixture.kind(), "Enter the office")
    if failures:
        await done()
        return
    check(not db.hand and _locked(tree_slot) and not game.carry.portable("red_pear"), "Travel reserves the occupied pocket without exposing its item")
    game.open("islands")
    var pocket_button: Button = game.ui.quick_slot(tree_slot)
    await game.locations.choose(OfficeFixture.destination())
    check(not game.mode and game.ui.quick_slot(tree_slot) == pocket_button,
        "Dismissing Travel at the current location keeps the pocket controls")
    game.hotkey(tree_slot)
    check(not db.hand and not game._choosing_file(), "The reserved shortcut cannot hold or import")
    game.open("bag")
    check(not pocket.item_buttons.has("red_pear") and pocket.grid.get_child(tree_slot).disabled, "The bag keeps the slot unavailable")
    game.close_all()
    _check_search("Shell Cottage", "cottage")
    check(_catalog("Garden").is_empty() and "house" not in _catalog("Homes") and "office_chair" in _catalog("Office"),
        "Agent catalog follows the same location rules as Builder")
    check(not World.call_tool(game, "nooken_inventory", {}).items.any(func(item): return item.kind == "pear_tree"),
        "The agent inventory hides reserved items")
    game.open("build_catalog", {"section":"Garden"})
    check(game.args.section == "Office" and "office_chair" in ui.visible_choices and not game.ui.overlay.find_child("CatalogGarden", true, false),
        "An unavailable catalog tab falls back to Office")
    game.open("build")
    await process_frame
    check(b.section == "Office" and not ui.buttons.has("Garden"), "Office opens on its own collection")
    ui.buttons.Pins.pressed.emit()
    await process_frame
    check(ui.visible_choices == ["office_chair", "desk"], "Pins keep shared furniture and skip island-only pieces")
    ui.start_search()
    await process_frame
    ui._query("")
    check("house" not in ui.visible_choices and "fir" not in ui.visible_choices and "roof" not in ui.visible_choices
        and db.journal.layouts[0].uid not in ui.visible_choices and "door" in ui.visible_choices,
        "Search skips buildings, trees, roofs and mixed sets")
    b.choose("house")
    b.reuse(garden)
    check(not b.kind and not b.plan, "Direct Builder requests cannot preview a hidden piece or set")
    _partitions(b)
    var desks: Dictionary = plans.from_selection([OfficeFixture.furnishing("pc_1_desk")])
    check(db.mounted(OfficeFixture.furnishing("pc_1_desk")).all(func(item):return item.kind!="keypad"), "New Office desks have no keypad")
    check(desks.icon == "computer" and not plans.save(desks, "Office pair"), "Save a furnished desk with its shared computer portrait")
    game.close_all()
    _layouts("Office pair", "Garden pair")

    var chair: Dictionary = db.at_slot(db.create("office_chair", "test_chair"), "bag", 7)
    var shared: Dictionary = db.at_slot(db.create("desk", "test_desk"), "bag", 8)
    chair.group = "work_pair"
    shared.group = chair.group
    var supplies: Dictionary = db.at_slot(db.create("office_supplies", "pens"), "travel")
    var chest: Dictionary = db.at_slot(db.objects.travel, "bag", 9)
    check(not db.change({"put":[chair, shared, chest, supplies]}), "Pack a mixed group and use a shared chest for office supplies")
    await game.locations.choose("island")
    check(not _locked(tree_slot) and _locked(7) and _locked(8) and _locked(game.ui.quick.find("travel")),
        "Returning unlocks the tree and reserves the complete group and chest")
    _check_search("Reception counter", OfficeFixture.furnishing("reception"))
    _layouts("Garden pair", "Office pair")
    game.open("build")
    await process_frame
    check(b.section == "Homes" and not ui.buttons.has("Office") and ui.buttons.has("Garden"), "Island restores its original sections")
    ui.buttons.Pins.pressed.emit()
    await process_frame
    check(ui.visible_choices == ["fir", "desk"], "Switching preserves the original pins")
    b.choose("office_desk")
    b.reuse(desks)
    check(not b.kind and not b.plan, "Reject office furniture through direct build shortcuts")
    game.close_all()
    game.locations.choose(OfficeFixture.destination())
    var stage = game.stage
    var incoming = stage._arrival_models
    check(incoming and not incoming.root.is_visible_in_tree() and db.area == "bay" and stage.nodes.has("cottage"),
        "Prepare the Office while the Island remains visible and interactive geometry stays local")
    var renamed: Dictionary = db.objects[OfficeFixture.furnishing("door_tide")].duplicate(true)
    renamed.name = "Tide workspace"
    check(not db.change({"put":[renamed]}) and not stage._arrival_models, "An edit invalidates prepared furnishings")
    var deadline := Time.get_ticks_msec() + 5000
    while game.busy and Time.get_ticks_msec() < deadline: await process_frame
    var door: Node3D = stage.nodes.get(renamed.id)
    var sign := door.get_node_or_null("RoomSign") if door else null
    var lettering := sign.get_child(0) as Label3D if sign else null
    check(not game.busy and lettering and lettering.text == renamed.name, "The arriving Office shows the committed edit")
    check(not _locked(7) and not _locked(8) and db.item_available("travel") and db.parent("pens") == "travel",
        "Travel restores the packed group and nested contents")
    check(not game.plugins.set_enabled(OFFICE, false) and game.locations.current() == "island" and _locked(7),
        "Disabling Office returns to Island and preserves the reserved slots")
    check(not db.item_available(OfficeFixture.furnishing("door_access")) and _catalog("Office").is_empty(),
        "A shared door on a disabled floor cannot be found or used")
    await done()
