extends RefCounted
## The MCP transport carries public game data only. Resolve an opaque ID afresh
## against the current island or pockets before acting on the original object.
const Stage := preload("res://world/stage.gd")
const Build := preload("res://runtime/build.gd")
const Homes := preload("res://runtime/project_home.gd")
const SharedObjects := preload("res://features/objects/shared_objects.gd")
const STARTER_HOME := "agent_starter_home"
const STARTER_PLOT := Vector2(-4.14,.32)
const SECTIONS := ["Homes", "Garden", "Studio", "Storage", "Media", "Homeware", "Christmas", "Office"]
const PLANS := ["study", "workshop", "media"]
const PAGE := ["offset", "limit"]
const POSE := ["x", "y", "z", "yaw", "style", "on", "preview"]
const FIELDS := {
    "puffin_area": PAGE,
    "puffin_build_catalog": PAGE + ["section"],
    "puffin_objects": PAGE + ["kind", "layer", "area"],
    "puffin_inventory": PAGE + ["container"],
    "puffin_home_plots": PAGE + ["yaw"],
    "puffin_build": POSE + ["kind", "plan", "width", "depth", "roof"],
    "puffin_build_starter_village": ["preview"],
    "puffin_edit_object": POSE + ["id"],
    "puffin_store": ["id", "container", "preview"],
    "puffin_despawn": ["id", "preview"],
    "puffin_clear_area": ["area", "kind", "include_rooms", "include_tiles", "preview"],
    "puffin_paint": ["kind", "x", "z", "width", "depth", "style", "preview"],
    "puffin_history": ["action"],
    "puffin_walk": ["x", "z", "stop"],
    "puffin_camera": ["yaw", "pitch", "zoom", "reset"],
    "puffin_travel": ["action", "id", "x", "z"],
    "puffin_interact": ["action", "id"],
}
const INVALID := {"error":"Invalid world tool arguments."}
const UNAVAILABLE := {"error":"Choose a current object from puffin_objects or puffin_inventory."}


static func _number(value, low: float, high: float) -> bool:
    return (value is int or value is float) and is_finite(value) and low <= value and value <= high


static func _integer(value, low: int, high: int) -> bool:
    return _number(value, low, high) and value == int(value)


# Check inbox calls too. A local writer can skip the Python schema entirely.
static func _valid(tool: String, args: Dictionary) -> bool:
    if args.has("x") != args.has("z"): return false
    for key in args:
        if key not in FIELDS[tool]: return false
        var value = args[key]
        match key:
            "id", "on", "container", "area":
                if not value is String or value.length() != 24 or not value.is_valid_hex_number(false): return false
            "action", "kind":
                if not value is String or value.is_empty() or value.length() > 48: return false
            "layer":
                if value not in ["objects", "tiles"]: return false
            "section":
                if value not in SECTIONS and value != "Sets" and not (
                        value is String and value.begins_with(SharedObjects.PREFIX)
                        and SharedObjects.slug(value.trim_prefix(SharedObjects.PREFIX))): return false
            "plan":
                if value not in PLANS: return false
            "stop", "reset", "roof", "preview", "include_rooms", "include_tiles":
                if not value is bool: return false
            "offset":
                if not _integer(value, 0, 1000000): return false
            "limit":
                if not _integer(value, 1, 50): return false
            "width", "depth":
                if not _integer(value, 1, 10 if tool == "puffin_paint" else 5): return false
            "style":
                if not _integer(value, 0, 5): return false
            "x", "z":
                var extent := 19 if key == "x" else 15
                if tool == "puffin_walk": extent = 30
                if not _number(value, -extent, extent): return false
                if tool == "puffin_paint" and not _integer(value, -extent, extent - 1): return false
            "yaw":
                if not _number(value, -180., 180.): return false
            "pitch":
                if not _number(value, 7., 64.): return false
            "zoom":
                if not _number(value, Stage.MIN_ORBIT_ZOOM, Stage.MAX_ORBIT_ZOOM): return false
            "y":
                if not _number(value, 0., 3.): return false
    return true


static func call_tool(game, tool: String, args: Dictionary) -> Dictionary:
    if not FIELDS.has(tool): return {}
    if not _valid(tool, args): return INVALID
    var db = game.db
    match tool:
        "puffin_area": return _area(game, args)
        "puffin_build_catalog": return _catalog(db, args)
        "puffin_objects": return _objects(db, args)
        "puffin_inventory": return _inventory(db, args)
        "puffin_home_plots": return _plots(db, args)
    var desk = game.monitors
    if "work_focus" in game and game.work_focus.active:
        return {"error":"Leave Focus before changing the island."}
    if (game.busy or game.mode or game.carry.source or desk.spatial.busy()
            or desk.mode not in [desk.Mode.WALK, desk.Mode.USE]
            or ("moving_view" in game and game.moving_view)
            or ("file_picker" in game and is_instance_valid(game.file_picker))):
        return {"error":"Finish the current island action first."}
    match tool:
        "puffin_build": return _build(game, args)
        "puffin_build_starter_village": return _starter_village(game, args)
        "puffin_edit_object": return _edit(game, args)
        "puffin_store": return _store(game, args)
        "puffin_despawn": return _remove(game, args, false)
        "puffin_clear_area": return _remove(game, args, true)
        "puffin_paint": return _paint(game, args)
        "puffin_history": return _history(game, args)
        "puffin_walk": return _walk(game, args)
        "puffin_camera": return _camera(game, args)
        "puffin_travel": return _travel(game, args)
        "puffin_interact": return _interact(game, args)
    return INVALID


static func _token(db, key: String) -> String:
    if not db.has_meta(&"agent_salt"):
        db.set_meta(&"agent_salt", Crypto.new().generate_random_bytes(16).hex_encode())
    return (str(db.get_meta(&"agent_salt")) + key).sha256_text().left(24)


static func _public(db, kind: String) -> bool:
    var spec: Dictionary = db.catalog.get(kind, {})
    if kind.begins_with(SharedObjects.PREFIX): return not spec.is_empty()
    return kind not in ["link", "code_pin"] and not spec.get("file", false) and spec.get("section") in SECTIONS


# Explicit area tokens allow inspection and furnishing without moving the player.
# Preserve the local-only scope of existing interactive edits via _find below.
static func placed(db, token) -> Dictionary:
    if not token is String or token.length() != 24: return {}
    for obj: Dictionary in db.objects.values():
        if not obj.holder and _public(db, obj.kind) and _token(db, obj.id) == token and db.item_available(obj.id):
            return obj
    return {}


static func area_id(db, token) -> String:
    if token == null: return db.area
    for where in ["bay"] + db.islands.keys() + db.location_areas.keys():
        if token == _token(db, where): return where
    var obj := placed(db, token)
    return obj.id if obj and db.spec(obj.id).get("room", false) else ""


static func _find(db, token) -> Dictionary:
    if not token: return {}
    for o: Dictionary in db.objects.values():
        if not _public(db, o.kind) or _token(db, o.id) != token: continue
        if not db.item_available(o.id): continue
        var root: String = db.outermost(o.id)
        if root == "bag" or db.objects.get(root, {}).get("area") == db.area:
            return o
    return {}


static func _page(rows: Array, args: Dictionary) -> Dictionary:
    var start := int(args.get("offset", 0))
    var end := start + int(args.get("limit", 25))
    var result := {"items":rows.slice(start, end), "total":rows.size()}
    if end < rows.size(): result.next_offset = end
    return result


static func _view(stage) -> Dictionary:
    return {"yaw":wrapf(rad_to_deg(stage.orbit), -180., 180.),
        "pitch":stage.pitch, "zoom":stage.clamp_zoom(stage.zoom,Stage.WALKING_CAMERA)}


static func _agent_edit(game, back: bool) -> bool:
    var db = game.db
    var index: int = db.history_index(back, db.area)
    var stack: Array = db.undo_stack if back else db.redo_stack
    if index < 0 or not stack[index][3].get("agent", false): return false
    var ids := []
    for piece: Dictionary in stack[index][1].get("put", []): ids.append(piece.id)
    if _protected(game, ids): return false
    # A redo can encounter new mounted content or a now active workstation.
    var removing: Array = stack[index][0 if back else 1].get("remove", [])
    if not removing: return true
    var candidates := {}
    for id: String in removing: candidates[id] = true
    return _prune_removal(game, candidates) == 0


static func _area(game, args: Dictionary) -> Dictionary:
    var db = game.db
    var stage = game.stage
    var size: Vector2 = db.dimensions(db.area)
    var region: String = db.region_of(db.area)
    var rows := []
    for id: String in ["bay"] + db.islands.keys():
        rows.append({"id":_token(db, id), "style":db.islands.get(id, {}).get("style", "bay"),
            "current":id == region, "home":id == "bay"})
    var result := _page(rows, args)
    result.islands = result.items
    result.erase("items")
    result.area = _token(db, db.area)
    result.outdoors = db.outdoors(db.area)
    result.bounds = {"x":[-size.x, size.x], "z":[-size.y, size.y]}
    result.player = {"x":db.player.x, "z":db.player.y, "yaw":rad_to_deg(db.heading)}
    if db.hand and _public(db, db.objects[db.hand].kind): result.player.held = _token(db, db.hand)
    result.can_undo = _agent_edit(game, true)
    result.can_redo = _agent_edit(game, false)
    if "footpath" in stage:
        result.camera = _view(stage)
        result.player.walking = stage.footpath.active
        if stage.footpath.active:
            var at: Vector2 = stage.footpath.target
            result.player.target = {"x":at.x, "z":at.y}
        if stage.sit: result.player.seat = _token(db, stage.sit)
    return result


static func _offered(db, kind: String) -> bool:
    if not _public(db, kind) or not db.build_kind_enabled(kind): return false
    var section: String = db.catalog[kind].section
    return section != "Christmas" or db.build_collections.has(section)


static func _catalog(db, args: Dictionary) -> Dictionary:
    var rows := []
    var outside: bool = db.outdoors(db.area)
    for kind: String in db.catalog:
        var spec: Dictionary = db.catalog[kind]
        if not _offered(db, kind): continue
        if args.has("section") and args.section != spec.section: continue
        var row := {"kind":kind, "name":spec.name, "section":spec.section, "size":spec.size}
        if kind.begins_with(SharedObjects.PREFIX):
            row.collection = db.build_collections[spec.section].name
            row.type = spec.type
        for flag in ["small", "surface", "shelves", "wall", "segment", "roof", "room", "paint", "seat"]:
            if spec.has(flag): row[flag] = spec[flag]
        if "small" in spec.get("accept", []): row.storage = spec.capacity
        rows.append(row)
    if args.get("section", "Sets") == "Sets":
        rows.append({"kind":"room", "name":"Quick room", "section":"Sets"})
        for kind: String in Build.SETS:
            if kind == "project_home" and not outside: continue
            rows.append({"kind":kind, "name":Build.SETS[kind], "section":"Sets"})
    return _page(rows, args)


static func _describe(db, o: Dictionary) -> Dictionary:
    var row := {"id":_token(db, o.id), "kind":o.kind, "style":int(o.style)}
    if db.catalog[o.kind].get("resizable",false) or o.kind.begins_with(SharedObjects.PREFIX):
        row.size = db.spec(o.id).size
    if db.hand == o.id: row.held = true
    if o.holder: return row
    var pose: Transform3D = db.world_transform(o)
    row.merge({"x":pose.origin.x, "y":pose.origin.y, "z":pose.origin.z,
        "yaw":rad_to_deg(pose.basis.get_euler().y)})
    if o.on:
        row.on = _token(db, o.on)
        row.local = {"x":o.x, "y":o.y, "z":o.z, "yaw":rad_to_deg(o.yaw)}
    if o.group: row.grouped = true
    if o.kind in ["door", "gate"]: row.open = o.open
    if o.kind in ["lamp_desk", "wall_light", "fan"]: row.enabled = o.get("lit", o.kind != "fan")
    return row


# Resolve world transforms and hash IDs only for the requested page.
static func _item_page(db, items: Array, args: Dictionary) -> Dictionary:
    var result := _page(items, args)
    result.items = result.items.map(func(o): return _describe(db, o))
    return result


static func _objects(db, args: Dictionary) -> Dictionary:
    var area := area_id(db, args.get("area"))
    if not area: return {"error":"Choose an existing island or room."}
    var rows := []
    if args.get("layer") == "tiles":
        for key: String in db.tiles:
            if not key.begins_with(area + ":"): continue
            var tile: Dictionary = db.tiles[key]
            if not db.kind_available(tile.kind): continue
            if args.has("kind") and args.kind != tile.kind: continue
            var coords := key.split(":")
            rows.append({"kind":tile.kind, "style":int(tile.style), "x":int(coords[1]), "z":int(coords[2])})
        return _page(rows, args)
    for o: Dictionary in db.objects.values():
        if o.holder or db.objects.get(o.on, o).area != area or not _public(db, o.kind) or not db.item_available(o.id): continue
        if args.has("kind") and args.kind != o.kind: continue
        rows.append(o)
    var result := _item_page(db, rows, args)
    var size: Vector2 = db.dimensions(area)
    result.bounds = {"x":[-size.x, size.x], "z":[-size.y, size.y]}
    return result


static func _inventory(db, args: Dictionary) -> Dictionary:
    var holder := "bag"
    if args.has("container"):
        var container := _find(db, args.container)
        if not container or not db.spec(container.id).get("capacity", 0): return UNAVAILABLE
        holder = container.id
    var rows := []
    for o: Dictionary in db.inside(holder):
        if _public(db, o.kind) and db.item_available(o.id): rows.append(o)
    return _item_page(db, rows, args)


static func _plots(db, args: Dictionary) -> Dictionary:
    if not db.outdoors(db.area): return {"error":"Look for a plot outdoors."}
    var rows := []
    for at: Vector2 in db.native.home_plots(db.area, db.player, deg_to_rad(args.get("yaw", 0.))):
        rows.append({"x":at.x, "z":at.y})
    return _page(rows, args)


# A change to a support also moves its contents. Keep files, linked devices
# and anything in active use out of both direct and indirect agent edits.
static func _protected(game, ids: Array) -> bool:
    if not ids: return false
    var db = game.db
    var stage = game.stage
    if db.hand in ids or ("sit" in stage and stage.sit in ids): return true
    var bindings: Dictionary = db.devices.get("bindings", {})
    # Player undo can remove the prop while its device pairing survives.
    # Check the stored IDs before a redo could bring that pairing back.
    var home = db.devices.get("home")
    var links = home.get("links") if home is Dictionary else null
    for id: String in ids:
        if bindings.get(id, "") or (links is Dictionary and links.has(id)): return true
    for o: Dictionary in db.objects.values():
        if (_public(db, o.kind) and not bindings.get(o.id, "")
                and not (links is Dictionary and links.has(o.id))):
            continue
        var owner: String = o.id
        for depth in 12:
            if owner in ids: return true
            if not db.objects.has(owner): break
            var parent: Dictionary = db.objects[owner]
            owner = parent.on if parent.on else parent.holder
    return false


static func _apply(game, patch: Dictionary, args: Dictionary) -> Dictionary:
    var preview: bool = args.get("preview", false)
    var context := {"direct":true, "agent":true}
    var issue: String = game.db.change(patch, true, preview, false, context)
    # Native validation errors can contain the names of other objects.
    if issue: return {"error":"Change blocked. Check space, supports, area bounds and the player's position."}
    var items: Array = patch.get("put", [])
    var reply := {"saved":not preview, "pieces":items.size(), "tiles":patch.get("tiles", {}).size()}
    if items:
        var first: Dictionary = items[0]
        if not preview: reply.id = _token(game.db, first.id)
        if not first.holder:
            reply.x = first.x
            reply.z = first.z
    if not preview: game.toast(L10n.text("Agent updated the island   ·   Ctrl + Z to undo"), "check")
    return reply


static func _history(game, args: Dictionary) -> Dictionary:
    if args.get("action") not in ["undo", "redo"]: return INVALID
    var db = game.db
    var back: bool = args.action == "undo"
    if not _agent_edit(game, back):
        return {"error":"There is no agent change available here."}
    if db.undo(back, db.area):
        return {"error":"That change is blocked by the current island state."}
    game.toast(L10n.text("Agent undid a change") if back else L10n.text("Agent restored a change"), "history")
    return {"action":args.action, "can_undo":_agent_edit(game, true), "can_redo":_agent_edit(game, false)}


static func _template(db, args: Dictionary, at: Vector2, yaw: float, style: int) -> Dictionary:
    if args.has("on") or args.has("y"): return INVALID
    if args.kind == "project_home":
        if not db.outdoors(db.area): return {"error":"Build a project home outdoors."}
        var plan := PLANS.find(args.get("plan", "study"))
        var shell := Homes.outside(db, db.native.uid(), at, yaw, style, plan)
        var home := Homes.new().furnish(db, shell, plan)
        # The workshop recipe includes a legacy device index. Leaving it on a
        # new printer would pair it to the player's first printer on next load.
        for piece: Dictionary in home.put:
            if piece.kind == "printer":
                piece.erase("printer")
                piece.name = ""
        return home
    if args.kind == "room" and not is_zero_approx(fmod(args.get("yaw", 0.), 90.)):
        return {"error":"Use a multiple of 90 degrees for a quick room."}
    # Generate the same atomic plan as the builder without opening it, moving
    # the player's camera or overwriting their current builder preferences.
    var builder := Build.new()
    builder.add_child(builder.lines)
    builder.add_child(builder.ghosts)
    builder.db = db
    builder.seed = db.native.uid()
    builder.kind = args.kind
    builder.angle = yaw
    builder.tint = style
    var patch: Dictionary
    if args.kind == "room":
        builder.prefab_width = int(args.get("width", 2))
        builder.prefab_depth = int(args.get("depth", 2))
        builder.prefab_roof = args.get("roof", true)
        patch = builder.room_plan(builder.snap(at, "room", yaw, false))
    else:
        patch = builder.station_plan(at)
    builder.free()
    return patch


# Positions are absolute unless a support is explicitly supplied. In that
# case they use the support's local coordinates, just like the island index.
static func _position(db, item: Dictionary, args: Dictionary, area := "", support := {}) -> String:
    var spec: Dictionary = db.catalog[item.kind]
    if not area:
        area = db.area
        support = _find(db, args.get("on"))
    if args.has("on") and (not support or support.holder or support.on or support.id == item.id):
        return "Choose a placed tabletop, shelf or wall."
    var at := Vector2(args.x, args.z)
    # New rooms in a batch have no persisted dimensions until the patch lands.
    var size: Vector2 = db.dimensions(area) if db.area_available(area) else Vector2(6, 5)
    if at.abs().x > size.x or at.abs().y > size.y: return "Choose a point inside the area."
    var y := 2.64 if spec.get("roof", false) else 0.
    if spec.get("wall", false):
        y = 1.
        if support:
            if support.kind != "wall": return "Choose a solid wall panel."
            if not args.has("yaw"): item.yaw = PI if at.y < 0. else 0.
    elif support:
        var base: Dictionary = db.catalog[support.kind]
        if not spec.get("small", false) or not base.get("surface", false):
            return "Choose a small item and a tabletop or shelf."
        y = base.size[2]
    if args.has("y") and not (spec.get("small", false) or spec.get("wall", false)):
        return "Only small objects and wall fittings have adjustable height."
    var destination: String = support.get("id", "")
    if args.has("id") and not item.holder:
        if item.on == destination:
            y = item.y
        elif not args.has("yaw") and not spec.get("wall", false):
            # Preserve its world orientation when changing support frames.
            item.yaw += db.objects.get(item.on, {}).get("yaw", 0.) - support.get("yaw", 0.)
    item.merge({"x":at.x, "y":args.get("y", y), "z":at.y, "area":area,
        "on":destination, "holder":"", "slot":0}, true)
    return ""


static func _build(game, args: Dictionary) -> Dictionary:
    if not args.has_all(["kind", "x", "z"]): return INVALID
    var db = game.db
    var kind: String = args.kind
    if kind != "room" and (args.has("width") or args.has("depth") or args.has("roof")): return INVALID
    if kind != "project_home" and args.has("plan"): return INVALID
    var yaw := deg_to_rad(args.get("yaw", 0.))
    var style := int(args.get("style", 0))
    if kind == "room" or kind in Build.SETS:
        var patch := _template(db, args, Vector2(args.x, args.z), yaw, style)
        if patch.has("error"): return patch
        return _apply(game, patch, args)
    if not _offered(db, kind) or db.catalog[kind].get("paint", false):
        return {"error":"Choose a piece from puffin_build_catalog or use puffin_paint for a brush."}
    var item: Dictionary = db.create(kind, "", Vector2.ZERO, yaw, style)
    if kind == "computer": item.project = db.active
    var issue := _position(db, item, args)
    if issue: return {"error":issue}
    return _apply(game, {"put":[item]}, args)

static func _starter_village(game, args: Dictionary) -> Dictionary:
    if not game.ui.teaching() or not game.ui.tutorial.agent_build_ready():
        return {"error":"Open the starter village lesson after connecting your agent."}
    var db = game.db
    if db.objects.has(STARTER_HOME):
        var existing: Dictionary = db.objects[STARTER_HOME]
        return {"saved":true,"already_built":true,"id":_token(db,STARTER_HOME),"x":existing.x,"z":existing.z}
    if not db.outdoors(db.area):
        return {"error":"Return outdoors to build the starter village."}
    var plots: Array = [STARTER_PLOT] if db.area == "bay" else []
    for at: Vector2 in db.native.home_plots(db.area,db.player,0.): plots.append(at)
    for at: Vector2 in plots:
        var shell := Homes.outside(db,STARTER_HOME,at,0.,0,0)
        shell.name = "Shell Cottage" if not db.objects.has("cottage") else "Harbour Cottage"
        var patch := Homes.new().furnish(db,shell,0)
        patch.tiles = {}
        var frontage := floori(at.y + float(db.catalog.house.size[1]) * .5)
        var left := roundi(at.x) - 1
        var limit := floori(db.dimensions(db.area).y)
        for z in range(frontage,mini(frontage+3,limit)):
            # On the starter lot the two outer rows meet the original landing path.
            var right := -1 if db.area == "bay" and at == STARTER_PLOT and z > frontage else left+2
            for x in range(left,right):
                var key := "%s:%d:%d" % [db.area,x,z]
                if not db.tiles.has(key): patch.tiles[key] = {"kind":"path","style":0}
        # Try the complete lot before committing any part of it.
        var result := _apply(game,patch,{"preview":true})
        if not result.has("error"):
            return result if args.get("preview",false) else _apply(game,patch,args)
    return {"error":"There is no clear cottage plot on this island. Try a roomier island."}


static func _edit(game, args: Dictionary) -> Dictionary:
    var db = game.db
    var item := _find(db, args.get("id"))
    if not item: return UNAVAILABLE
    var moving := args.has("x")
    if (args.has("on") and not moving) or (not moving and not args.has("yaw")
            and not args.has("style") and not args.has("y")):
        return INVALID
    if item.holder and not moving: return {"error":"Supply x and z to place a stored item."}
    var ids: Array = db.group_ids(item.id) if moving or args.has("yaw") else [item.id]
    if _protected(game, ids): return {"error":"This item or its contents are protected or in use."}
    var updated := item.duplicate(true)
    if args.has("style"): updated.style = int(args.style)
    if args.has("yaw"): updated.yaw = deg_to_rad(args.yaw)
    if moving:
        var issue := _position(db, updated, args)
        if issue: return {"error":issue}
    elif args.has("y"):
        var spec: Dictionary = db.spec(item.id)
        if not spec.get("small", false) and not spec.get("wall", false): return INVALID
        updated.y = args.y
    var put := [updated]
    if ids.size() > 1:
        if item.on or updated.on or args.has("y"): return {"error":"Keep the group together on the ground."}
        var turn: float = updated.yaw - item.yaw
        for id: String in ids:
            if id == item.id: continue
            var other: Dictionary = db.objects[id].duplicate(true)
            var delta := Vector2(other.x - item.x, other.z - item.z).rotated(-turn)
            other.merge({"x":updated.x + delta.x, "z":updated.z + delta.y, "yaw":other.yaw + turn}, true)
            put.append(other)
    if item == updated: return {"saved":false, "unchanged":true}
    return _apply(game, {"put":put}, args)


static func _store(game, args: Dictionary) -> Dictionary:
    var db = game.db
    var item := _find(db, args.get("id"))
    if not item: return UNAVAILABLE
    if _protected(game, [item.id]) or db.mounted(item.id) or item.group:
        return {"error":"Clear the support or choose an ungrouped, unused item."}
    var target := "bag"
    if args.has("container"):
        var container := _find(db, args.container)
        if not container or "small" not in db.spec(container.id).get("accept", []):
            return {"error":"Choose a compatible storage container."}
        target = container.id
    if item.holder == target: return {"saved":false, "unchanged":true}
    var patch: Dictionary = db.transfer_plan(item.id, target)
    if patch.has("error"): return {"error":"There is no compatible free slot here."}
    return _apply(game, patch, args)


# Remove only a closed set of placed pieces. A kept child protects its
# storage, mount and room. A group must survive intact if any member stays.
# Walk the ownership edges once even when clearing a whole island.
static func _prune_removal(game, selected: Dictionary) -> int:
    var db = game.db
    var before := selected.size()
    var pinned := {db.hand:true, db.area:true}
    for key in ["sit", "desk_keyboard"]:
        if key in game.stage: pinned[game.stage.get(key)] = true
    var workspace = game.monitors.workspace
    if workspace and "sessions" in workspace:
        for client in workspace.all_windows():
            pinned[workspace.sessions.desk_id(client.computer)] = true
    var bindings: Dictionary = db.devices.get("bindings", {})
    var home = db.devices.get("home")
    var links = home.get("links") if home is Dictionary else null
    var groups := {}
    var keep := []
    for o: Dictionary in db.objects.values():
        if o.group: groups.get_or_add(o.group, []).append(o.id)
        if (not selected.has(o.id) or o.holder or not _public(db, o.kind)
                or pinned.has(o.id) or bindings.get(o.id, "")
                or (links is Dictionary and links.has(o.id))):
            selected.erase(o.id)
            keep.append(o.id)
    while keep:
        var id: String = keep.pop_back()
        var parent: String = db.parent(id)
        if selected.erase(parent): keep.append(parent)
        var group: String = db.objects[id].group
        if group and groups.has(group):
            for peer in groups[group]:
                if selected.erase(peer): keep.append(peer)
            groups.erase(group)
    return before - selected.size()


# The console clears loose furnishings and scenery in the current area.
# Keep all rooms, flooring and consoles. Pruning also keeps their supports.
static func console_removal(game) -> Dictionary:
    var db = game.db
    var selected := {}
    for o: Dictionary in db.objects.values():
        if o.holder or db.objects.get(o.on, o).area != db.area: continue
        if o.kind != "debug_console" and not db.spec(o.id).get("room", false):
            selected[o.id] = true
    _prune_removal(game, selected)
    return {"remove": selected.keys()}


static func _remove(game, args: Dictionary, bulk: bool) -> Dictionary:
    var db = game.db
    var areas := {db.area:true}
    var selected := {}
    if bulk:
        # A clear planned before a trip must never hit the new destination.
        if args.get("area") != _token(db, db.area):
            return {"error":"Travel there first, then use the current area ID from puffin_area."}
        if args.has("kind") and (not _public(db, args.kind) or args.get("include_tiles", false)):
            return INVALID
        if args.get("include_rooms", false):
            if not db.outdoors(db.area): return INVALID
            for room: Dictionary in db.objects.values():
                if room.area == db.area and db.spec(room.id).get("room", false): areas[room.id] = true
        for o: Dictionary in db.objects.values():
            if o.holder or not _public(db, o.kind) or (args.has("kind") and o.kind != args.kind): continue
            if areas.has(db.objects.get(o.on, o).area): selected[o.id] = true
    else:
        var item := placed(db, args.get("id"))
        if not item or db.objects.get(item.on, item).area != db.area: return UNAVAILABLE
        for id in db.group_ids(item.id): selected[id] = true
        for child in db.objects.values():
            if selected.has(child.on): selected[child.id] = true
    var skipped := _prune_removal(game, selected)
    if not bulk and skipped:
        return {"error":"This piece, group or attachment is protected or in use. Empty storage and rooms first."}
    # Floors inside a removed house cannot exist without it. Outdoor paths
    # and the floors of surviving rooms stay unless explicitly selected.
    var tiles := {}
    for key: String in db.tiles:
        var area := key.get_slice(":", 0)
        if selected.has(area) or (args.get("include_tiles", false) and areas.has(area)): tiles[key] = null
    var counts := {}
    for id in selected:
        var kind: String = db.objects[id].kind
        counts[kind] = counts.get(kind, 0) + 1
    var result := {"saved":false, "pieces":selected.size(), "tiles":tiles.size(),
        "by_kind":counts, "skipped":skipped}
    if skipped: result.note = "Kept protected, occupied or grouped pieces and their supports."
    if not selected and not tiles: return result
    var reply := _apply(game, {"remove":selected.keys(), "tiles":tiles}, args)
    if reply.has("error"): return reply
    result.saved = reply.saved
    return result


static func _paint(game, args: Dictionary) -> Dictionary:
    if not args.has_all(["kind", "x", "z"]) or args.kind not in ["floor", "path", "meadow", "water"]:
        return INVALID
    var db = game.db
    if not db.kind_available(args.kind): return INVALID
    var tiles := {}
    for x in range(int(args.x), int(args.x) + int(args.get("width", 1))):
        for z in range(int(args.z), int(args.z) + int(args.get("depth", 1))):
            tiles["%s:%d:%d" % [db.area, x, z]] = {"kind":args.kind, "style":int(args.get("style", 0))}
    return _apply(game, {"tiles":tiles}, args)


static func _walk(game, args: Dictionary) -> Dictionary:
    var path = game.stage.footpath
    if args.get("stop", false):
        if args.size() != 1: return INVALID
        path.cancel()
        return {"walking":false}
    if not args.has("x"): return INVALID
    if game.db.hand: return {"error":"Put away the held item before walking."}
    if not path.go(Vector2(args.x, args.z)):
        return {"error":"Choose reachable open ground or the pier."}
    return {"walking":true, "x":args.x, "z":args.z}


static func _camera(game, args: Dictionary) -> Dictionary:
    var stage = game.stage
    if args.get("reset", false):
        if args.size() != 1: return INVALID
        stage.orbit = 0.
        stage.reset_walking_view()
    else:
        if not (args.has("yaw") or args.has("pitch") or args.has("zoom")): return INVALID
        if args.has("yaw"): stage.orbit = deg_to_rad(args.yaw)
        if args.has("pitch"): stage.pitch = args.pitch
        if args.has("zoom"): stage.zoom = stage.clamp_zoom(args.zoom,Stage.WALKING_CAMERA)
    return _view(stage)


static func _travel(game, args: Dictionary) -> Dictionary:
    var db = game.db
    var stage = game.stage
    var desk = game.monitors
    # A flat workspace can stay active across travel. A focused spatial
    # monitor is tied to its own area, so keep it in view.
    if (desk.mode == desk.Mode.USE and not (desk.workspace and desk.workspace.showing)
            and args.get("action") != "object"):
        return {"error":"Leave the spatial monitor before changing areas."}
    match args.get("action"):
        "island":
            var destination := ""
            for id: String in ["bay"] + db.islands.keys():
                if _token(db, id) == args.get("id"): destination = id
            if not destination: return {"error":"Choose an island ID from puffin_area."}
            var landings: Dictionary = db.settings.get("landings", {})
            if db.outdoors(db.area): landings[db.area] = [db.player.x, db.player.y]
            db.settings.landings = landings
            var previous: Array = landings.get(destination, [.16, 4.95])
            var at := Vector2(args.get("x", previous[0]), args.get("z", previous[1]))
            stage.arrive(destination, at, 0.)
        "home":
            if args.size() != 1: return INVALID
            stage.home()
        "exit":
            if args.size() != 1 or db.outdoors(db.area): return INVALID
            game.enter_room(db.region_of(db.area))
            return {"traveling":game.busy}
        "enter", "object":
            if args.has("x"): return INVALID
            var item := _find(db, args.get("id"))
            if not item or item.holder: return UNAVAILABLE
            if args.action == "enter":
                if not db.spec(item.id).get("room", false): return {"error":"Choose a house or shop."}
                game.enter_room(item.id)
                return {"traveling":game.busy}
            stage.go_to(item.id)
        _: return INVALID
    game.ui.refresh_bar()
    return {"area":_token(db, db.area), "x":db.player.x, "z":db.player.y}


static func _interact(game, args: Dictionary) -> Dictionary:
    if args.get("action") == "stand" and args.size() == 1:
        game.stage.stand()
        return {"seated":false}
    var db = game.db
    if args.get("action") == "put_away" and args.size() == 1:
        if db.hand:
            if not _public(db, db.objects[db.hand].kind): return UNAVAILABLE
            game.equip("")
        return {"held":null}
    var item := _find(db, args.get("id"))
    if args.get("action") == "hold":
        if not item or item.holder != "bag": return {"error":"Choose an item from pockets."}
        if db.hand != item.id:
            if db.hand or _protected(game, [item.id]):
                return {"error":"Free your hands and choose an unprotected pocket item."}
            game.equip(item.id)
        return {"held":args.id}
    if not item or item.holder: return UNAVAILABLE
    var updated := item.duplicate(true)
    match args.get("action"):
        "sit":
            if not db.spec(item.id).get("seat", false): return {"error":"Choose a seat."}
            game.stage.settle(item.id)
            return {"seated":game.stage.sit == item.id}
        "open", "close":
            if item.kind not in ["door", "gate"]: return {"error":"Choose a door or gate."}
            updated.open = args.action == "open"
        "on", "off":
            if item.kind not in ["lamp_desk", "wall_light", "fan"]:
                return {"error":"Choose an in-game desk lamp, wall light or fan."}
            updated.lit = args.action == "on"
        _: return INVALID
    if _protected(game, [item.id]): return {"error":"This item is linked or in use."}
    if updated == item: return {"saved":false, "unchanged":true}
    return _apply(game, {"put":[updated]}, args)
