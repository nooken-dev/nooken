extends "res://qa/ui_test.gd"
## The Python runner isolates HOME, XDG directories and the profile root.
var api


func tool(name_: String, args := {}) -> Dictionary:
    # Reproduce the float conversion used for numeric JSON arguments.
    return api.call_tool(game, "puffin_" + name_, JSON.parse_string(JSON.stringify(args)))


func exercise():
    var scratch := OS.get_environment("PUFFIN_QA_PROFILES")
    if not scratch.is_absolute_path() or scratch != OS.get_environment("XDG_RUNTIME_DIR"):
        quit(2)
        return
    var here: String = get_script().resource_path.get_base_dir()
    api = load(here.path_join("../../island/desktop/agent_world.gd").simplify_path())
    await boot()
    var catalog := tool("build_catalog", {"limit":2})
    check(catalog.next_offset == 2 and catalog.total > 50, "Paginated build catalog")
    var next := tool("build_catalog", {"offset":2, "limit":2})
    check(catalog.items != next.items, "Offsets select distinct catalog pages")
    check(tool("objects", {"offset":1000000}).items.is_empty(), "Past-end object page is empty")
    check(tool("objects", {"limit":51}).has("error"), "Respect the result size limit")
    check(tool("inventory", {"limit":true}).has("error"), "Booleans are not page sizes")
    var houses := tool("objects", {"kind":"house"})
    check(houses.total == 1 and houses.items[0].id.length() == 24, "Current area supplies opaque IDs")
    var inventory := tool("inventory")
    var visible := JSON.stringify([houses, inventory])
    for private in ["Shell Cottage", "pocket_usb", "filename", "url", "gift_tape", "asset", "link"]:
        check(not private in visible, "Omit personal field or value " + private)
    check(tool("objects", {"layer":"tiles"}).total > 0, "Read painted tiles")
    check(tool("home_plots").total > 0, "Find free home plots")
    check(api.call_tool(game, "puffin_unknown", {}).is_empty(), "Leave other tools to the dispatcher")
    for invalid in [{"kind":"paper"}, {"kind":"link"}, {"kind":"code_pin"},
                    {"kind":"unknown"}, {"kind":"rug", "path":"/tmp/no"},
                    {"kind":"rug", "style":1.5}, {"kind":"rug", "y":2.}]:
        invalid.merge({"x":0, "z":8})
        check(tool("build", invalid).has("error"), "Reject unsupported fields or pieces")
    check(api.call_tool(game, "puffin_build", {"kind":"chair", "x":NAN, "z":2.}).has("error"),
        "Reject non-finite direct inbox requests")
    check(tool("edit_object", {"id":"cottage", "x":1, "z":2}).has("error"), "Reject raw IDs")
    game.open("phone")
    check(tool("build", {"kind":"plant", "x":0, "z":7}).has("error"), "Respect a busy player")
    game.close_all()

    var land: String = "bay_" + db.native.uid()
    check(not db.change({"islands":{land:{"name":"Test · private", "style":"coral"}}}), "Make a spare island")
    var region := tool("area")
    var island_id: String = region.islands[1].id
    check("private" not in JSON.stringify(region), "Keep player island names private")
    check(tool("travel", {"action":"island", "id":island_id, "x":0, "z":6}).area == island_id,
        "Travel through the normal arrival code")
    check(tool("edit_object", {"id":houses.items[0].id, "style":4}).has("error"), "Refuse cross-area moves")

    var before: int = db.revision
    var table := {"kind":"table", "x":0, "z":0}
    check(not tool("build", table.merged({"preview":true})).saved and db.revision == before,
        "Preview does not save")
    var desk = game.monitors
    desk.mode = desk.Mode.USE
    var result := tool("build", table)
    check(result.saved and desk.mode == desk.Mode.USE, "World writes keep focused apps active")
    desk.mode = desk.Mode.WALK
    check(tool("build", table).has("error"), "Reject collisions through Rust")
    var plant := tool("build", {"kind":"plant", "x":0, "z":0, "on":result.id})
    check(plant.saved and tool("objects", {"kind":"plant"}).items[0].on == result.id, "Mount on a table")
    check(tool("despawn", {"id":houses.items[0].id}).has("error"), "Reject a remote despawn")
    check(tool("clear_area", {"area":region.area}).has("error"), "No clearing a different island")
    check(tool("clear_area", {}).has("error"), "Never guess an island for a clear")
    check(tool("clear_area", {"area":island_id, "include_rooms":1}).has("error"), "Check inbox flag types")
    check(tool("clear_area", {"area":island_id, "kind":"link"}).has("error"), "Reject private kinds")
    before = db.revision
    var plan := tool("despawn", {"id":result.id, "preview":true})
    check(plan.pieces == 2 and not plan.saved and db.revision == before, "Preview includes the plant without saving")
    check(tool("despawn", {"id":result.id}).pieces == 2 and tool("objects").total == 0, "Remove support with mounted plant")
    check(not tool("clear_area", {"area":island_id}).saved and db.revision == before+1, "No empty edit")
    check(tool("history", {"action":"undo"}).can_redo and tool("objects").total == 2, "Both return in one undo")
    var local: Dictionary = api.placed(db, plant.id)
    db.devices.get_or_add("bindings", {})[local.id] = "protected"
    check(tool("history", {"action":"redo"}).has("error"), "A new pairing blocks a removal redo")
    db.devices.bindings.erase(local.id)
    check(tool("store", {"id":result.id}).has("error"), "Protect mounted children")
    var moved := tool("edit_object", {"id":result.id, "x":1, "z":0, "yaw":90, "style":2})
    check(moved.saved and tool("objects", {"kind":"plant"}).items[0].x == 1, "Move support and child together")
    check(tool("store", {"id":plant.id}).saved, "Put a public item in pockets")
    check(tool("despawn", {"id":plant.id}).has("error"), "Stored pieces are outside the despawn scope")
    check(tool("interact", {"action":"hold", "id":plant.id}).held == plant.id, "Equip from pockets")
    check(tool("area").player.held == plant.id, "Report the held item without its private label")
    check(tool("walk", {"x":0, "z":8}).has("error"), "Respect occupied hands before walking")
    check(tool("interact", {"action":"put_away"}).held == null and not db.hand, "Put away a prop")
    var basket := tool("build", {"kind":"basket", "x":3, "z":2})
    check(tool("store", {"id":plant.id, "container":basket.id}).saved, "Use normal storage slots")
    check(tool("inventory", {"container":basket.id}).items[0].id == plant.id, "Inspect storage")
    check(tool("despawn", {"id":basket.id}).has("error"), "Never erase the contents of a basket")
    check(tool("edit_object", {"id":plant.id, "x":-2, "z":2}).saved, "Place from storage")
    check(tool("history", {"action":"undo"}).can_redo, "Undo an agent edit")
    check(tool("history", {"action":"redo"}).can_undo, "Redo an agent edit")
    check(tool("edit_object", {"id":plant.id, "y":.75}).saved, "Lift a small prop")
    check(tool("edit_object", {"id":plant.id, "x":-2, "z":3}).saved, "Move the lifted prop")
    check(tool("objects", {"kind":"plant"}).items[0].y == .75, "Preserve height during a move")
    var player_piece: Dictionary = db.create("flowers", "", Vector2(-3, 4))
    check(not db.direct_move({"put":[player_piece]}, []), "Record a player move")
    check(tool("history", {"action":"undo"}).has("error") and db.objects.has(player_piece.id),
        "Never undo unrelated player work")

    var table_id: String = db.objects.values().filter(func(o): return o.kind == "table" and o.area == land)[0].id
    var link: Dictionary = db.create("link")
    link.merge({"on":table_id, "name":"PRIVATE", "y":db.catalog.table.size[2]}, true)
    check(not db.change({"put":[link]}), "Add a private bookmark to the support")
    check(tool("edit_object", {"id":result.id, "x":2, "z":0}).has("error"), "Protect private descendants")
    check(tool("despawn", {"id":result.id}).has("error"), "Keep a privately occupied support")
    check("PRIVATE" not in JSON.stringify(tool("objects")), "No private labels in responses")

    check(tool("paint", {"kind":"meadow", "x":0, "z":0, "width":3, "depth":2}).tiles == 6, "Paint a patch")
    check(tool("objects", {"kind":"meadow", "layer":"tiles"}).total == 6, "Read painted patch")
    check(tool("paint", {"kind":"floor", "x":18, "z":0, "width":2}).has("error"), "Reject spillover")
    var room := tool("build", {"kind":"room", "x":-10, "z":-8, "width":2, "depth":2, "yaw":90})
    check(room.pieces == 12 and room.tiles == 16, "Build an atomic roofed room")
    var door: Dictionary = tool("objects", {"kind":"door"}).items[0]
    check(tool("interact", {"id":door.id, "action":"open"}).saved, "Open an island door")
    check(tool("objects", {"kind":"door"}).items[0].open, "Read the updated door state")
    var fan := tool("build", {"kind":"fan", "x":-4, "z":-4})
    check(tool("interact", {"id":fan.id, "action":"on"}).saved, "Turn on a local fan")
    var local_fan: Dictionary = db.objects.values().filter(func(o): return o.kind == "fan" and o.area == land)[0]
    var home = game.plugins.plugin("puffin.home_assistant")
    home.site = "offline-test"
    home.links[local_fan.id] = "fan.test"
    check(home._save(), "Save an offline test pairing")
    check(tool("interact", {"id":fan.id, "action":"off"}).has("error"), "Refuse linked switches")
    check(tool("history", {"action":"undo"}).has("error"), "Refuse undo affecting a linked device")
    check(not db.undo(true, land) and not db.undo(true, land) and not db.objects.has(local_fan.id),
        "Player undo can remove the paired fan")
    check(tool("history", {"action":"redo"}).has("error"), "Do not restore a removed Home Assistant pairing")
    home.site = ""
    home.links.clear()
    check(home._save(), "Remove the offline test pairing")
    for kind in ["station", "screening", "atelier", "project_home"]:
        var preview := tool("build", {"kind":kind, "x":10, "z":-6, "preview":true})
        check(preview.get("pieces", 0) > 1 and not preview.get("saved", true), "Preview " + kind)

    var station := tool("build", {"kind":"station", "x":-12, "z":7})
    var shift := tool("edit_object", {"id":station.id, "x":-9, "z":7, "yaw":90})
    check(shift.get("pieces", 0) == 3, "Reposition and rotate a group as one transaction")
    check(tool("despawn", {"id":station.id, "preview":true}).get("pieces",0) >= 3, "Account for a whole group")
    var panel := tool("build", {"kind":"wall", "x":6, "z":6})
    var clock := tool("build", {"kind":"wall_clock", "x":0, "y":1.2, "z":.131, "on":panel.id})
    check(clock.get("saved", false), "Affix a wall accessory")
    check(tool("store", {"id":clock.id}).has("error"), "Do not pack a wall accessory")
    var seat := tool("build", {"kind":"chair", "x":-1, "z":4})
    check(tool("interact", {"action":"sit", "id":seat.id}).seated, "Use a seat")
    check(not tool("area").can_undo, "Do not offer to undo an occupied chair")
    check(not tool("interact", {"action":"stand"}).seated, "Stand up")
    check(tool("area").can_undo, "An empty chair can be undone again")
    check(tool("camera", {"yaw":45, "pitch":36, "zoom":8}).pitch == 36, "Set the player camera")
    check(tool("camera", {"reset":true}).pitch == 31, "Reset the player camera")
    check(tool("walk", {"x":0, "z":7}).walking, "Submit a real path")
    for i in 250:
        if not game.stage.footpath.active: break
        await create_timer(.015).timeout
    check(db.player.distance_to(Vector2(0, 7)) < .1, "Arrive by walking")
    var house := tool("build", {"kind":"house", "x":9, "z":-4})
    check(tool("travel", {"action":"enter", "id":house.id}).traveling, "Enter a house")
    await create_timer(1.).timeout
    check(not tool("area").outdoors, "Read interior status")
    check(tool("build", {"kind":"rug", "x":-1, "z":-1}).saved, "Furnish an interior before clearing")
    check(tool("clear_area", {"area":island_id}).has("error"), "A previous area token cannot clear a room")
    check(tool("build", {"kind":"fir", "x":0, "z":0}).has("error"), "Refuse outdoor-only objects in a room")
    check(tool("travel", {"action":"exit"}).traveling, "Leave a house")
    await create_timer(1.).timeout
    check(tool("area").area == island_id, "Return to the right island")
    check(tool("despawn", {"id":house.id}).has("error"), "An ordinary removal never empties a room")
    check(tool("clear_area", {"area":island_id, "preview":true}).skipped >= 2, "Keep rooms and protected supports by default")
    var all := {"area":island_id,"include_rooms":true,"include_tiles":true}
    var snapshot: Dictionary = db.objects.duplicate(true)
    var tiles: Dictionary = db.tiles.duplicate(true)
    var clear := tool("clear_area", all)
    check(clear.get("saved",false) and clear.skipped == 1 and clear.tiles >= 22 and clear.pieces > 16,
        "Clear an island with interiors, groups, wall mounts, floors and ground tiles")
    check(db.objects.has(link.id) and db.objects.has(table_id) and db.objects.has("cottage")
        and tool("objects").total == 1 and tool("objects", {"layer":"tiles"}).total == 0,
        "Keep a private support and the other island")
    check("PRIVATE" not in JSON.stringify(clear) and not tool("clear_area", all).saved, "No leaked labels or duplicate edits")
    check(tool("history", {"action":"undo"}).can_redo and db.objects == snapshot and db.tiles == tiles,
        "One undo restores each object, room, mount and floor")
    _device_safety()
    await done()


func _device_safety():
    # The disposable profile never queries a device. Exercise the real binding
    # index, including migration of a printer index when the island reopens.
    var links = game.modules.devices.links
    db.devices.printers = [{"id":"test-printer", "name":"Personal printer", "host":""}]
    db.devices.hubs = [{"id":"test-hub", "name":"Private dashboard", "url":""}]
    var table := tool("build", {"kind":"table", "x":-5, "z":10})
    check(table.get("saved", false), "Build a support for the dashboard")
    if not table.get("saved", false): return
    var plot: Dictionary = tool("home_plots").items[0]
    var workshop := tool("build", plot.merged({"kind":"project_home", "plan":"workshop"}))
    check(workshop.get("saved", false), "Build an agent workshop with local furniture")
    if not workshop.get("saved", false): return
    var printer: Dictionary = db.objects.values().filter(func(o):
        return o.kind == "printer" and db.region_of(o.area) == db.area)[0]
    links.setup(db, game.service)
    check(not links.linked(printer.id), "Reloading an agent workshop must not pair its printer")
    check(db.title(printer.id) != "Personal printer", "Do not copy a paired printer name into an agent workshop")
    check(links.attach(printer.id, "test-printer"), "Pair the workshop printer in the test profile")
    check(tool("history", {"action":"undo"}).has("error"), "Protect a workshop containing a paired printer from undo")
    var hub := tool("build", {"kind":"hub", "x":0, "z":0, "on":table.id})
    check(hub.get("saved", false), "Build a local dashboard prop")
    if not hub.get("saved", false): return
    var console: Dictionary = db.objects.values().filter(func(o): return o.kind == "hub" and o.area == db.area)[0]
    var turn := {"id":table.id, "yaw":90, "preview":true}
    check(not tool("edit_object", turn).has("error"), "An unpaired dashboard can move with its table")
    check(links.attach(console.id, "test-hub"), "Pair the local dashboard in the test profile")
    check(tool("edit_object", turn).has("error"), "Protect the support of a paired dashboard")
    check(tool("edit_object", {"id":hub.id, "style":1, "preview":true}).has("error"),
        "Protect paired dashboard props from agent edits")
    check(not tool("area").can_undo, "Do not offer an undo for a paired dashboard")
    check(tool("history", {"action":"undo"}).has("error"), "Protect paired dashboard props from undo")
    check(not db.undo(true, db.area) and not db.objects.has(console.id), "The player can still undo the dashboard")
    check(not tool("area").can_redo, "Do not offer a redo for a paired dashboard")
    check(tool("history", {"action":"redo"}).has("error") and not db.objects.has(console.id),
        "Agent redo cannot bring back a paired dashboard hidden by player undo")
