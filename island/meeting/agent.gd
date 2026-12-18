extends RefCounted
const Plan := preload("res://meeting/plan.gd")
const World := preload("res://desktop/agent_world.gd")
const Content := preload("res://meeting/content.gd")
const Sources := preload("res://meeting/sources.gd")
const INVALID := {"error":"Check meeting parameters."}
const MISSING := {"error":"Choose a placed meeting object from puffin_meetings."}
const FIELDS := {
    "puffin_prepare_meeting":["topic","subtitle","accent","slides","elements","markdown","photo","video",
        "x","z","yaw","style","area","island","preview","layout","infinite","image","fit","width","height"],
    "puffin_furnish":["items","area","preview"],
    "puffin_meeting_material":["id","content","preview"],
    "puffin_meetings":["id","offset","limit"],
    "puffin_present":["id","action","on","x","z","source","window","page"]
}


static func call_tool(game, tool: String, args: Dictionary) -> Dictionary:
    if tool == "puffin_upload_artwork" and game.modules.has("meeting"):
        return game.modules.meeting.uploads.upload(game,args)
    if tool not in FIELDS: return {}
    for key in args:
        if key not in FIELDS[tool]: return INVALID
    if args.has("area") and not args.area is String: return INVALID
    if not game.modules.has("meeting"): return {"error":"Open the island to prepare a meeting."}
    if not args.get("preview", false) is bool: return INVALID
    if tool == "puffin_meetings": return _list(game, args)
    if game.mode == "build" or game.carry.source or game.monitors.spatial.busy() or game.moving_view:
        return {"error":"Finish the current placement first."}
    var db = game.db
    if tool == "puffin_prepare_meeting": return Plan.prepare(game, args)
    if tool == "puffin_furnish": return Plan.furnish(game, args, World.area_id(db, args.get("area")), args.get("items"))
    var item := World.placed(db, args.get("id"))
    if not item or not Content.FIELDS.has(item.kind): return MISSING
    if tool == "puffin_present": return _present(game, item, args)
    if World._protected(game,[item.id]) or (game.mode == "meeting" and game.args.get("id") == item.id):
        return {"error":"Finish editing this item before replacing it."}
    var copy := item.duplicate(true)
    var error := Content.assign(game, copy, args.get("content"))
    if error: return {"error":error}
    var result := World._apply(game, {"put":[copy]}, args)
    if result.get("saved"):
        game.modules.meeting.remember(copy)
        game.modules.meeting.reset(copy.id)
    return result


static func _list(game, args: Dictionary) -> Dictionary:
    if not World._integer(args.get("offset",0),0,1000000) or not World._integer(args.get("limit",25),1,50):
        return INVALID
    var rows := []
    var db = game.db
    var room = game.modules.meeting
    for item: Dictionary in db.objects.values():
        if item.holder or not Content.FIELDS.has(item.kind): continue
        var token := World._token(db, item.id)
        if args.has("id") and args.id != token: continue
        var row := {"id":token,"kind":item.kind,"area":World._token(db,item.area),
            "x":item.x,"z":item.z,"yaw":rad_to_deg(item.yaw),"here":db.area == item.area}
        if item.on: row.on = World._token(db, item.on)
        if item.has("meeting_group"):
            row.group = World._token(db,item.meeting_group)
            if db.objects.get(item.meeting_group,{}).get("kind") == "meeting_tv": row.display = row.group
        if item.kind == "meeting_banner":
            row.width = item.get("meeting",{}).get("width",.88)
            row.height = item.get("meeting",{}).get("height",1.76)
        if item.kind == "meeting_tv":
            row.slides = room.count(item)
            row.has_video = db.objects.get(item.get("meeting",{}).get("video",""),{}).get("kind") == "tape"
            row.page = room.index(item) + 1 if row.slides else 0
            row.source = room.av.source(item.id)
            if not row.source: row.source = "deck" if row.slides else "idle"
            if row.source == "video": row.paused = room.av.paused(item.id)
        var status: Dictionary = room.exporter.status(item.id)
        if status: row.export = status
        if room.authored(item):
            row.title = item.meeting.get("title", "")
            if args.has("id"):
                # A photo is an island identity, never an MCP capability.
                var data: Dictionary = item.meeting.duplicate(true)
                _public_art(room,data)
                data.erase("video")
                for slide in data.get("slides", []): _public_art(room,slide)
                row.content = data
        if args.has("id"): return row
        rows.append(row)
    return MISSING if args.has("id") else World._page(rows, args)


static func _public_art(room, data: Dictionary) -> void:
    data.erase("photo")
    data.erase("shared_image")
    if data.has("image"):
        var token = room.uploads.assets.find_key(data.image)
        if token: data.image = token
        else: data.erase("image")


static func _present(game, item: Dictionary, args: Dictionary) -> Dictionary:
    var room = game.modules.meeting
    var id: String = item.id
    var action = args.get("action")
    var error := ""
    if action == "ready":
        room.invite(id)
    elif action == "export":
        if not World._number(args.get("x",0),-19,19) or not World._number(args.get("z",0),-15,15):
            return INVALID
        var table := World.placed(game.db, args.get("on"))
        if args.has("on") and (not table or item.area != table.area or not game.db.spec(table.id).get("surface",false)):
            return {"error":"Choose a table in the meeting room."}
        if not table and (args.has("x") or args.has("z")): return INVALID
        error = room.exporter.start(item, table.get("id",""), Vector2(args.get("x",0),args.get("z",0)))
    elif item.kind != "meeting_tv":
        return {"error":"Choose a meeting TV."}
    else:
        match action:
            "slide", "next", "previous":
                var page: int = room.index(item) + (2 if action == "next" else 0)
                if action == "slide":
                    if not World._integer(args.get("page"),1,30): return INVALID
                    page = int(args.page)
                if page < 1 or page > room.count(item): return {"error":"No such slide."}
                room.go(id, page - 1)
            "mirror":
                if not args.get("window") is String: return INVALID
                error = room.av.bind_window(id, args.window)
            "video":
                if not args.get("source") is String: return INVALID
                var tape := Sources.resolve(game, args.source)
                if tape.get("kind") != "tape": return {"error":"Choose a shared video."}
                error = room.av.play_video(id, tape)
            "pause", "resume":
                if room.av.source(id) != "video": return {"error":"Play a video first."}
                if room.av.paused(id) != (action == "pause"): room.av.toggle_pause(id)
            "stop": room.av.stop(id)
            _: return INVALID
    if error: return {"error":error}
    var result := {"id":args.id, "action":action}
    if room.count(item): result.page = room.index(item) + 1
    if action == "export": result.export = room.exporter.status(id)
    return result
