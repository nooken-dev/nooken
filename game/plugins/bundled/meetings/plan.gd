extends RefCounted
## Resolve local aliases, room references and attachments in request order.
## Commit the whole layout through the normal native placement validator.
const World := preload("res://desktop/agent_world.gd")
const Content := preload("res://plugins/bundled/meetings/content.gd")
const INVALID := {"error":"Invalid meeting layout. Check coordinates, names and references."}
const UNKNOWN := {"error":"Choose an existing island, house or studio."}
const PIECE := ["kind","x","z","y","yaw","style","key","room","on","label","content"]


static func _pose(args: Dictionary) -> bool:
    return World._number(args.get("x"), -19, 19) and World._number(args.get("z"), -15, 15) \
        and World._number(args.get("yaw", 0), -180, 180) and World._integer(args.get("style", 0), 0, 5) \
        and World._number(args.get("y", 0), 0, 3)


static func prepare(room, args: Dictionary) -> Dictionary:
    if not args.get("topic") is String or not args.topic.strip_edges() or args.topic.length() > 100:
        return {"error":L10n.text("Supply a meeting topic.")}
    if args.has("x") != args.has("z") or not _pose(args.merged({"x":0, "z":0})): return INVALID
    var db = room.db
    var build := not args.has("area")
    var current: String = db.region_of(db.area)
    var area: String = current if build else World.area_id(db, args.area)
    if args.has("island"):
        if not build or not args.island is String: return INVALID
        area = World.area_id(db, args.island)
        if not db.outdoors(area): return {"error":L10n.text("Choose an island ID from puffin_area.")}
    if not area: return UNKNOWN
    var style := int(args.get("style", 0))
    var at := Vector2(args.get("x", 0), args.get("z", 0))
    var yaw := deg_to_rad(args.get("yaw", 0))
    var items := []
    if build:
        var turn: float = args.get("yaw", 0.)
        if not args.has("x"):
            # Try the current island first. Never clear scenery or silently
            # move a requested site. Preview returns a reproducible pose.
            var islands := [area]
            if not args.has("island"):
                for id in ["bay"] + db.islands.keys():
                    if id != area: islands.append(id)
            var turns := [turn] if args.has("yaw") else [0.,90.,-90.,180.]
            var found := false
            for id: String in islands:
                var near: Vector2 = db.player if db.area == id else Vector2.ZERO
                for angle: float in turns:
                    var plots = db.native.home_plots(id, near, deg_to_rad(angle))
                    if plots.is_empty(): continue
                    area = id
                    turn = angle
                    at = plots[0]
                    found = true
                    break
                if found: break
            if not found: return {"error":L10n.text("No open plot. Choose an existing room or clear a site outdoors.")}
        items.append({"kind":"shop", "label":args.topic.left(60), "key":"room",
            "style":style, "x":at.x, "z":at.y, "yaw":turn})
        at = Vector2.ZERO
        yaw = 0.
    var art := Content.materials(args)
    var defaults := {"whiteboard":art.board, "meeting_tv":art.display,
        "meeting_banner":art.banner, "handout":art.handout}
    var layout = args.get("layout")
    if not args.has("layout"):
        layout = _preset(args.topic, build or db.dimensions(area).x >= 6)
    if not layout is Array or layout.is_empty() or layout.size() > 63:
        return {"error":L10n.text("Supply 1 to 63 pieces for a custom meeting layout.")}
    for i in layout.size():
        if not layout[i] is Dictionary or layout[i].has("room") or not _pose(layout[i]): return INVALID
        var piece: Dictionary = layout[i].duplicate()
        if not piece.get("kind") is String: return INVALID
        if not piece.has("key"): piece.key = "piece_%d" % (i + 1)
        if not piece.has("style"): piece.style = style
        if not piece.has("on"):
            # Attachments are already in the support's local frame.
            var p := at + Vector2(piece.x,piece.z).rotated(-yaw)
            piece.x = p.x
            piece.z = p.y
            if yaw or piece.has("yaw"): piece.yaw = wrapf(rad_to_deg(yaw) + piece.get("yaw",0), -180., 180.)
        if build: piece.room = "room"
        if defaults.has(piece.kind) and not piece.has("content"): piece.content = defaults[piece.kind]
        items.append(piece)
    var reply := furnish(room, args, area, items, true)
    if build and not reply.has("error"):
        reply.island = World._token(db,area)
        reply.other_island = area != current
        reply.yaw = items[0].yaw
    return reply


# Compatibility layout for callers that have not supplied their own pieces.
static func _preset(topic: String, wide: bool) -> Array:
    var layout := [
        ["board","whiteboard",-2.48,-2.66,14], ["display","meeting_tv",.29,-3.05,0],
        ["banner","meeting_banner",2.64,-2.95,-14], ["table","conference_table",0.,.08,0],
        ["seat1","chair",-1.08,1.44,180], ["seat2","chair",1.08,1.44,180],
        ["seat3","chair",-1.08,-1.29,0], ["seat4","chair",1.08,-1.29,0],
        ["plant","floor_plant",3.22,-1.64,-25], ["drawer","files_drawer",-3.18,.15,90]
    ]
    if wide:
        layout.append_array([["fern","floor_plant",-4.59,-2.75,24], ["side","floor_plant",4.88,2.81,-36]])
    var pieces := []
    for row in layout:
        var piece := {"key":row[0],"kind":row[1],"x":row[2],"z":row[3],"yaw":row[4]}
        if row[0] == "drawer": piece.label = topic.left(60)
        pieces.append(piece)
    pieces.append({"kind":"handout","key":"handout","on":"table","x":.36,"z":.27,"yaw":-8})
    return pieces


static func furnish(room, args: Dictionary, area: String, items, recipe := false) -> Dictionary:
    if not area: return UNKNOWN
    if not items is Array or items.is_empty() or items.size() > 64: return INVALID
    var db = room.db
    var placed := []
    var keyed := {}
    var ids := {}
    for row in items:
        if not row is Dictionary or not _pose(row) or not row.get("kind") is String: return INVALID
        for key in row:
            if key not in PIECE: return INVALID
        for key in ["key","room","on","label"]:
            if not row.has(key): continue
            if not row[key] is String or not row[key].strip_edges() or row[key].length() > (60 if key == "label" else 32):
                return INVALID
        if keyed.has(row.get("key")): return {"error":L10n.text("Use a unique key for every piece.")}
        var where := area
        if row.has("room"):
            var shell: Dictionary = keyed.get(row.room, {})
            if not shell or not db.catalog[shell.kind].get("room", false): return UNKNOWN
            where = shell.id
        var base: Dictionary = keyed.get(row.get("on"), {})
        if row.has("on"):
            if not base: base = World.placed(db, row.on)
            if not base or (base.area != where and (row.has("room") or not keyed.has(row.on))):
                return {"error":L10n.text("Choose a support in the selected room.")}
            where = base.area
        # A meeting can target a different island or a room in this batch.
        if (not World._public(db, row.kind) or not db.kind_available(row.kind)
                or not db.build_kind_enabled(row.kind, where) or db.catalog[row.kind].get("paint", false)):
            return {"error":L10n.text("Use a buildable catalog piece.")}
        var obj: Dictionary = db.create(row.kind, "", Vector2.ZERO, deg_to_rad(row.get("yaw",0)),
            int(row.get("style",0)), where)
        if obj.kind == "computer": obj.project = db.active
        if db.catalog[row.kind].get("room", false): obj.size = 1
        var issue := World._position(db, obj, row, where, base)
        if not issue and row.has("content"): issue = Content.assign(room, obj, row.content)
        if issue: return {"error":issue, "piece":placed.size() + 1}
        if row.has("label"): obj.name = row.label.strip_edges()
        placed.append(obj)
        if row.has("key"):
            keyed[row.key] = obj
            ids[row.key] = World._token(db, obj.id)
    var destination := area
    if recipe:
        destination = placed.back().area
        var primary := {}
        for obj: Dictionary in placed:
            if not obj.has("meeting"): continue
            if not primary or obj.kind == "meeting_tv": primary = obj
            if obj.kind == "meeting_tv": break
        for obj: Dictionary in placed:
            if obj.has("meeting"): obj.meeting_group = primary.id
    var result := World._apply(room.app, {"put":placed}, args)
    if result.get("saved"):
        result.objects = ids
        result.area = World._token(db, destination)
        result.ids = placed.map(func(o): return World._token(db, o.id))
        for obj: Dictionary in placed:
            if obj.has("meeting"): room.remember(obj)
    return result
