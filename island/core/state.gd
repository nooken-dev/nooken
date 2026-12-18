extends RefCounted
## Spatial index. A floor location is absolute to an island or room. A supported
## item is relative to the table/wall. A stored item follows its slot's owner.
## Rust validates the whole operation and durably commits before the scene moves.
signal changed(ids: Array, tile_keys: Array)
signal corner_changed(previous: String, current: String)

const TELEVISIONS=["tv","wall_cinema"]
const PLAYERS=TELEVISIONS+["radio"]
const PHOTO_FRAMES=["frame","wall_frame","wall_cinema"]

var native
var root: String
var catalog: Dictionary
var objects: Dictionary
var archive: Dictionary = {}
var tiles: Dictionary
var islands: Dictionary={}
var revision := 0
var info: Dictionary
var settings: Dictionary
var projects: Dictionary
var devices: Dictionary
var profiles: Dictionary
var tasks: Dictionary
var journal: Dictionary
var player := Vector2(0.16, 4.95)
var heading := 0.02
var area := "bay"
var hand := ""
var active := "studio":
    set(key):
        if key==active:return
        var previous:=active
        active=key
        corner_changed.emit(previous,key)
var warning := ""
var undo_stack: Array = []
var redo_stack: Array = []

func setup(folder: String) -> String:
    if preload("res://desktop/platform.gd").hosted():
        native = load("res://desktop/presenter.gd").new()
    elif ClassDB.class_exists("IslandBridge"):
        native = ClassDB.instantiate("IslandBridge")
    else:
        return "The Rust extension is missing. Run Setup to build the game."
    root = folder
    var ready: Dictionary = JSON.parse_string(native.configure(folder))
    if ready.has("error"): return ready.error
    catalog = JSON.parse_string(native.catalog())
    info = _setup_info()
    var load_result: Dictionary = JSON.parse_string(native.load_island())
    if load_result.has("error"): return load_result.error
    objects = load_result.objects
    archive = load_result.get("archive", {})
    tiles = load_result.tiles
    islands = load_result.get("islands",{})
    revision = int(load_result.revision)
    if load_result.recovered: warning = "Recovered the last good save. Check your pockets for recovered files."
    settings = prefs("settings")
    if not settings.has("quality") and preload("res://world/light.gd").compact_gpu():
        settings.quality = 0
    # WSLg double-paces OpenGL. Vulkan needs its regular presentation interval.
    if OS.get_environment("PUFFIN_WSLG") == "1" and RenderingServer.get_current_rendering_method() == "gl_compatibility":
        if not settings.has("vsync"): settings.vsync = false
    projects = prefs("projects")
    profiles = prefs("browser")
    devices = prefs("devices")
    tasks = prefs("tasks")
    journal = prefs("journal")
    if not projects.has("studio"):
        projects.studio = project_entry("Seaside Studio", info.studio)
    if not projects.has("paper"):
        projects.paper = project_entry("Field Notes", root.path_join("Field Notes"))
        DirAccess.make_dir_recursive_absolute(projects.paper.path)
    active = settings.get("corner","studio")
    if not projects.has(active): active="studio"
    # A local slicer profile is only a suggestion. Keep previously paired devices.
    if not devices.has("printers"): devices.printers = []
    if not devices.has("hubs"): devices.hubs = []
    if revision == 0:
        var problem: String = change(preload("res://core/seed.gd").make(self),false)
        if problem: return "Couldn’t place the first furniture. "+problem
        persist("projects",projects)
        persist("devices",devices)
    var saved: Array = settings.get("where",[])
    if saved.size()==4 and (outdoors(saved[0]) or (objects.has(saved[0]) and spec(saved[0]).get("room",false))):
        area = saved[0]
        player = Vector2(saved[1],saved[2])
        heading = saved[3]
    hand = settings.get("hand","")
    if not objects.has(hand) or objects[hand].holder!="bag": hand=""
    return ""

# WSLg may need mailbox mode, while the Windows development view can
# synchronize directly to its physical output. Remember each independently.
func vsync_enabled() -> bool:
    return settings.get("host_vsync" if preload("res://desktop/platform.gd").hosted() else "vsync",true)

func store_vsync(value: bool) -> void:
    settings["host_vsync" if preload("res://desktop/platform.gd").hosted() else "vsync"] = value

func _setup_info() -> Dictionary:
    return JSON.parse_string(native.setup_info())

func project_entry(label_text: String, path: String) -> Dictionary:
    return {"name":label_text,"path":path,"thread":"","files":[],"notes":""}

func project() -> Dictionary:
    return projects[active]

func prefs(group: String) -> Dictionary:
    var result: Dictionary = JSON.parse_string(native.prefs(group,""))
    if result.has("error"):
        warning = "Couldn’t read %s settings. %s"%[group,result.error]
        return {}
    return result

func persist(group: String, data: Dictionary) -> bool:
    var result: Dictionary = JSON.parse_string(native.prefs(group,JSON.stringify(data)))
    if result.has("error"):
        warning = "Couldn’t save %s. %s"%[group,result.error]
        push_error(warning)
        return false
    return true

func remember() -> void:
    settings.where=[area,player.x,player.y,heading]
    settings.hand=hand
    settings.corner=active
    persist("settings",settings)

func spec(id: String) -> Dictionary:
    return item_spec(objects[id]) if objects.has(id) else {}

func item_spec(o:Dictionary) -> Dictionary:
    var desc:Dictionary=catalog[o.kind]
    if o.kind!="meeting_banner" or not o.has("meeting"):return desc
    var scale_by:=preload("res://meeting/kit.gd").banner_scale(o.meeting)
    return desc.merged({"size":[desc.size[0]*scale_by.x,desc.size[1],desc.size[2]*scale_by.y]},true)

func lookup_item(id:String)->Dictionary:
    # A board, device key or download can follow an item into the archive.
    # Only a live item can be held, moved or visited.
    return archive[id].item if archive.has(id) else objects.get(id,{})

func title(id: String) -> String:
    if id=="bag":return "Pockets"
    if id=="bay":return "Puffin Bay"
    if islands.has(id):return islands[id].name
    var item:Dictionary=lookup_item(id)
    if not item:return ""
    return item.name if not item.name.is_empty() else catalog[item.kind].name

func create(kind: String, id: String="", at:=Vector2.ZERO, yaw:=0.0, style:=0, where:="") -> Dictionary:
    return {"id":id if id else native.uid(),"kind":kind,"area":where if where else area,
        "x":at.x,"y":2.64 if catalog[kind].get("roof",false) else 0.,"z":at.y,"yaw":yaw,
        "name":"","on":"","holder":"","group":"","slot":0,"style":style,"open":false}

func file_item(meta: Dictionary) -> Dictionary:
    var item=create(meta.kind)
    for k in ["name","filename","bytes","asset","text"]:
        if meta.has(k): item[k]=meta[k]
    return item

func image_path(o: Dictionary, small:=true) -> String:
    if not o.has("asset"):return ""
    return root.path_join("Objects").path_join(o.asset).path_join("thumb.png" if small else "preview.png")

func inside(holder: String) -> Array:
    var items: Array=[]
    for item: Dictionary in objects.values():
        if item.holder==holder:items.append(item)
    items.sort_custom(func(a,b):return a.slot<b.slot)
    return items

func mounted(on: String) -> Array:
    var items: Array=[]
    for item: Dictionary in objects.values():
        if item.on==on:items.append(item)
    return items

func next_slot(holder: String) -> int:
    var used: Dictionary={}
    for item in inside(holder):used[int(item.slot)]=true
    var s:=0
    while used.has(s):s+=1
    return s

func accepts(holder: String, item: Dictionary) -> bool:
    if holder=="bag":return true
    if not objects.has(holder) or holder==item.id:return false
    var a: Array=spec(holder).get("accept",[])
    var desc: Dictionary=catalog[item.kind]
    return item.kind in a or ("file" in a and desc.get("file",false)) or ("small" in a and desc.get("small",false))

func at_slot(item: Dictionary, holder: String, slot:=-1) -> Dictionary:
    var copy=item.duplicate(true)
    copy.merge({"holder":holder,"slot":next_slot(holder) if slot<0 else slot,"on":"","group":"","x":0.,"y":0.,"z":0.,"yaw":0.,"area":"bay"},true)
    return copy

func transfer(id: String, holder: String, replace:=false) -> String:
    var patch=transfer_plan(id,holder,replace)
    if patch.has("error"):return patch.error
    return change(patch)

# The pointer preview and ordinary insert action share slot allocation,
# including the transfer of a displaced photo or recording back to Pockets.
func transfer_plan(id:String,holder:String,replace:=false)->Dictionary:
    if not objects.has(id):return {"error":"Pick something up first."}
    var item: Dictionary=objects[id]
    if not accepts(holder,item):return {"error":"This doesn’t fit in "+title(holder)+"."}
    if item.group:return {"error":"Ungroup the pieces before separating them."}
    var updates: Array=[]
    var slot:=next_slot(holder)
    if holder!="bag" and slot>=int(spec(holder).capacity):
        if not replace or int(spec(holder).capacity)>1:return {"error":title(holder)+" is full."}
        updates.append(at_slot(inside(holder)[0],"bag"))
        slot=0
    updates.append(at_slot(item,holder,slot))
    return {"put":updates}

func source_name(item:Dictionary)->String:
    if item.kind=="photo" and item.get("postcard") is Dictionary:
        return "Postcard   "+projects.get(item.postcard.get("corner",""),{}).get("name","")
    if item.kind!="code_pin":return ""
    return projects.get(item.project,{}).get("name","Missing corner")+"  ·  "+item.relative

func file_or_link(item:Dictionary)->bool:
    return item.kind in ["link","code_pin"] or catalog[item.kind].get("file",false)

# A pin reserves only a spatial slot. No source bytes, directory enumeration
# or Windows paths cross into the island save. Multi-pin moves are atomic.
func pin_sources(key:String,requests:Array,holder:="bag")->Dictionary:
    if not projects.has(key) or not requests:return {"error":"Choose a file from an existing corner."}
    if holder!="bag" and objects.get(holder,{}).get("kind","")!="usb":
        return {"error":"Choose Pockets or an available USB drive."}
    var slots:={}
    for item in inside(holder):slots[int(item.slot)]=true
    var slot:=0
    var updates:=[]
    for req in requests:
        while slots.has(slot):slot+=1
        if holder!="bag" and slot>=int(spec(holder).capacity):
            return {"error":"Choose a drive with enough free slots."}
        var relative:String=req.relative.replace("\\","/")
        var cursor:Dictionary=req.get("cursor",{})
        var marker=create("code_pin")
        marker.project=key
        marker.relative=relative
        marker.line=int(cursor.get("line",1))
        marker.column=int(cursor.get("column",1))
        var filename:=relative.get_file()
        marker.name=filename.left(65)+("  ·  L%d"%marker.line if marker.line>1 else "")
        marker.style=posmod(key.hash(),6)
        updates.append(at_slot(marker,holder,slot))
        slot+=1
    var problem=change({"put":updates})
    if problem:return {"error":problem}
    return {"pins":updates}

func transfer_files(selection:Dictionary,holder:String)->Dictionary:
    if not selection:return {"error":"Select a file first."}
    if holder!="bag" and not objects.has(holder):return {"error":"That storage is no longer here."}
    var slots:={}
    var cap:int=int(spec(holder).get("capacity",0))
    for item in inside(holder):slots[int(item.slot)]=true
    var updates:=[]
    var slot:=0
    for id in selection:
        if not objects.has(id) or parent(id)!=selection[id]:
            return {"error":"A file moved since you selected it. Check its location."}
        var file:Dictionary=objects[id]
        if file.holder==holder:continue
        if file.group:return {"error":"Ungroup "+title(id)+" before moving it."}
        if not file_or_link(file):return {"error":"Choose files, bookmarks or source pins."}
        if not accepts(holder,file):return {"error":title(id)+" doesn’t fit here."}
        while slots.has(slot):slot+=1
        if holder!="bag" and slot>=cap:return {"error":"There isn’t enough room for the selection."}
        updates.append(at_slot(file,holder,slot))
        slot+=1
    if not updates:return {"error":"These are already in "+title(holder)+"."}
    var error:=change({"put":updates},true)
    return {"error":error} if error else {"items":updates}

func shelve(selection:Dictionary)->String:
    if not selection:return "Choose files to archive."
    var places:={}
    for id in selection:
        if not objects.has(id) or parent(id)!=selection[id]:
            return "A file moved. Check your selection first."
        var place:=location(id)
        var label:=place.strip_escapes().strip_edges().left(400)
        places[id]=label if label else "Island"
    return change({"shelve":places})

func retrieve(ids:Array,pockets:bool)->String:
    if not ids:return "Choose files to restore."
    var restore:={}
    var used:={}
    var next:=0
    for o in inside("bag"):used[int(o.slot)]=true
    for id in ids:
        if not archive.has(id):return "That file has already been restored."
        if pockets:
            while used.has(next):next+=1
            restore[id]=next
            next+=1
        else:restore[id]=null
    return change({"retrieve":restore})

func parent(id: String) -> String:
    if not objects.has(id):return ""
    var o: Dictionary=objects[id]
    if o.on:return o.on
    if o.holder:return o.holder
    return o.area

func outermost(id: String) -> String:
    for _depth in 12:
        if not objects.has(id):break
        var o: Dictionary=objects[id]
        if o.holder=="bag":return "bag"
        if o.holder:id=o.holder
        elif o.on:id=o.on
        else:break
    return id

func location(id: String) -> String:
    if archive.has(id):return "Island archive"
    # A file in a drive in a case moves with both. Include the objects to
    # look for, including the actual tier if one rests on a display rack.
    var places:=PackedStringArray()
    for _depth in 12:
        if not objects.has(id):return ""
        var o:Dictionary=objects[id]
        if o.holder=="bag":return "Pockets" if places.is_empty() else " · ".join(places)+" in pockets"
        if o.holder or o.on:
            if o.on and spec(o.on).has("shelves"):
                places.append(preload("res://core/display_levels.gd").name_of(spec(o.on).shelves,o.y))
            id=parent(id)
            places.append(title(id))
            continue
        var zone:=title(o.area)
        if not outdoors(o.area) and region_of(o.area)!="bay":zone+=" · "+title(region_of(o.area))
        if places.is_empty():return "%s  (%s, %s)"%[zone,snappedf(o.x,0.1),snappedf(o.z,0.1)]
        places.append(zone)
        return " · ".join(places)
    return ""

func group_ids(id: String) -> Array:
    if not objects.has(id):return []
    var tag: String=objects[id].group
    if tag.is_empty():return [id]
    var ids: Array=[]
    for o: Dictionary in objects.values():
        if o.group==tag:ids.append(o.id)
    return ids

func world_transform(o: Dictionary) -> Transform3D:
    var t=Transform3D(Basis(Vector3.UP,o.yaw),Vector3(o.x,o.y,o.z))
    if o.on and objects.has(o.on):return world_transform(objects[o.on])*t
    return t

func outdoors(place:String)->bool:
    return place=="bay" or islands.has(place)

func region_of(place:String)->String:
    return place if outdoors(place) else objects.get(place,{}).get("area","bay")

func region_style()->String:
    return islands.get(region_of(area),{}).get("style","bay")

func dimensions(place: String) -> Vector2:
    if outdoors(place):return Vector2(19,15)
    return [Vector2(4,4),Vector2(6,5),Vector2(8,6)][clampi(int(objects[place].get("size",1)),0,2)]

func _opposite(patch: Dictionary) -> Dictionary:
    var out:={"put":[],"remove":[],"tiles":{}}
    if patch.has("islands"):
        out.islands={}
        for key in patch.islands:out.islands[key]=islands.get(key)
    for o in patch.get("put",[]):
        if objects.has(o.id):out.put.append(objects[o.id].duplicate(true))
        else:out.remove.append(o.id)
    for id in patch.get("remove",[]):
        if objects.has(id):out.put.append(objects[id].duplicate(true))
    for key in patch.get("tiles",{}):
        out.tiles[key]=tiles.get(key)
    return out

func _targets(patch:Dictionary)->Dictionary:
    var ids:={}
    for id in patch.get("remove",[]):ids[id]=true
    for o in patch.get("put",[]):ids[o.id]=true
    for k in patch.get("tiles",{}):ids["#"+k]=true
    for k in patch.get("islands",{}):ids[k]=true
    return ids

func _prune(stack:Array,changed:Dictionary):
    # A background download should never throw away an hour of building.
    # Drop only edits that could overwrite newer changes and their dependencies.
    var blocked=changed.duplicate()
    for i in range(stack.size()-1,-1,-1):
        var affected:=_targets(stack[i][1])
        for id in affected:
            if blocked.has(id):
                blocked.merge(affected)
                stack.remove_at(i)
                break

func _record(patch:Dictionary,context:Dictionary):
    var reverse:=_opposite(patch)
    # A new managed file arriving on a surface has no previous world
    # location. Its first Undo must retrieve it, never remove its bytes.
    if context.has("landing"):
        for kept:Dictionary in (context.landing if context.landing is Array else [context.landing]):
            if kept.id in reverse.remove:
                reverse.remove.erase(kept.id)
                reverse.put.append(kept)
        context.erase("landing")
    undo_stack.push_back([reverse,patch.duplicate(true),area,context])
    if undo_stack.size()>80:undo_stack.pop_front()
    redo_stack.clear()

# Only physical changes go to the island index. A shortcut reorder is a
# preference. Its two orders travel with the move in session undo history.
func direct_move(patch:Dictionary,order:Array)->String:
    var context:={"direct":true}
    if order:context.quick=[settings.get("quick",[]).duplicate(),order.duplicate()]
    if patch:
        var problem:=change(patch,true,false,false,context)
        if problem:return problem
    elif order:_record({},context)
    if order:
        settings.quick=order
        changed.emit([],[])
    return ""

func change(patch: Dictionary, history:=false, preview:=false, replay:=false, context:Dictionary={}) -> String:
    var payload:=patch.duplicate()
    payload.player=[area,player.x,player.y]
    payload.revision=revision
    var result: Dictionary=JSON.parse_string(native.change(JSON.stringify(payload),not preview))
    if result.has("error"):return result.error
    if preview:return ""
    # Rust returns the exact records it archived or restored. Treat the
    # move like a normal object change for mounts, playback and undo pruning.
    if result.has("archived"):
        archive.merge(result.archived)
        patch={"remove":result.archived.keys()}
        history=false
    if result.has("restored"):
        patch={"put":result.restored}
        for restored in result.restored:archive.erase(restored.id)
        history=false
    if history:
        _record(patch,context)
    elif not replay and (undo_stack or redo_stack):
        var changed_ids=_targets(patch)
        _prune(undo_stack,changed_ids)
        _prune(redo_stack,changed_ids)
    revision=int(result.revision)
    var ids: Array=[]
    for key in patch.get("islands",{}):
        if patch.islands[key]==null:islands.erase(key)
        else:islands[key]=patch.islands[key].duplicate(true)
        ids.append(key)
    for id in patch.get("remove",[]):
        if objects.has(id) and objects[id].holder and objects[id].holder!="bag":ids.append(objects[id].holder)
        ids.append(id)
        objects.erase(id)
    for o: Dictionary in patch.get("put",[]):
        if objects.has(o.id) and objects[o.id].holder and objects[o.id].holder!="bag":ids.append(objects[o.id].holder)
        objects[o.id]=o.duplicate(true)
        ids.append(o.id)
    var keys: Array=[]
    for key in patch.get("tiles",{}):
        keys.append(key)
        if patch.tiles[key]==null:tiles.erase(key)
        else:tiles[key]=patch.tiles[key]
    if not objects.has(hand) or objects[hand].holder!="bag":hand=""
    changed.emit(ids,keys)
    return ""

func history_index(back:bool,place:String)->int:
    var stack=undo_stack if back else redo_stack
    # An item carried from another island may have a newer move there.
    # Keep dependent edits in order without blocking unrelated construction.
    var later:={}
    for i in range(stack.size()-1,-1,-1):
        if not place:return i
        var ids:=_targets(stack[i][1])
        if stack[i][2]==place and not ids.keys().any(func(key):return later.has(key)):return i
        later.merge(ids)
    return -1

func undo(back:=true,place:="") -> String:
    var src:=undo_stack if back else redo_stack
    var dst:=redo_stack if back else undo_stack
    var ix=history_index(back,place)
    if ix<0:return "Nothing to undo here." if back else "Nothing to redo here."
    var entry: Array=src[ix]
    var patch:Dictionary=entry[0 if back else 1].duplicate(true)
    var ids:=_targets(patch)
    var occupied:={}
    var free:=0
    for item in inside("bag"):
        if not ids.has(item.id):occupied[int(item.slot)]=true
    for item in patch.get("put",[]):
        if item.holder!="bag":continue
        if occupied.has(int(item.slot)):
            while occupied.has(free):free+=1
            item.slot=free
        occupied[int(item.slot)]=true
    var error:=change(patch,false,false,true) if entry[1] else ""
    if error:return error
    dst.append(src.pop_at(ix))
    var order:Array=entry[3].get("quick",[])
    # A later preference edit outside this move takes precedence.
    if order and settings.get("quick",[])==order[1 if back else 0]:
        settings.quick=order[0 if back else 1].duplicate()
        changed.emit([],[])
        remember()
    return ""
