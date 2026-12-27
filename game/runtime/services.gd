extends Node
## Dispatches bounded native jobs. The main thread owns all Godot resources.
## Imported bytes are copied on workers and exposed only after an atomic save.
signal notice(text:String, glyph:String)
signal inventory_changed
signal arrived(holder:String,items:Array)
signal landed(id:String)
var db
var callbacks:Dictionary={}
var deliveries:Array=[]
# Only filenames and reasons, only for this run. Review or clear in Pockets.
var skipped_files:Array=[]
var delivering:=false
var pending:Dictionary={}
var active_transfer:=""
var first_install:=false
var _welcome_started:=false
const WELCOME_IDS=["gift_picture","gift_tape","gift_record","gift_snap","gift_letter","gift_table","gift_code"]
const QUIET_POLL_SECONDS := .042
# Match the admission limit in Jobs::submit. Leave excess imports queued.
const WORKER_SLOTS := 16
var _quiet_seconds := 0.
var _regular_wait := 0.
var auto_query:=true
var qa:=false

func setup(database, isolated:bool):
    db=database
    qa=isolated
    first_install=not db.settings.get("souvenirs",false)
    var known: Array=[]
    for o in db.objects.values():
        if o.has("asset"):known.append(o.asset)
    for entry in db.archive.values():
        if entry.item.has("asset"):known.append(entry.item.asset)
    request("recover",{"known":known},_recover)
    auto_query=not isolated and db.settings.get("query_devices",true)
    if not isolated and not OS.has_feature("web"):
        db.link_icons.start(request)
    db.changed.connect(_prepare_links)


func _prepare_links(ids: Array, _tiles: Array) -> void:
    for id in ids:
        var item: Dictionary = db.objects.get(id, {})
        if item.get("kind") == "link":
            db.link_icons.texture(preload("res://features/objects/link_icons.gd").origin(item.get("url", "")))

func request(job:String,args:Dictionary,complete:Callable,progress:Callable=Callable())->int:
    return watch(db.native.start(job,JSON.stringify(args)),complete,progress)

func watch(response:String,complete:Callable,progress:Callable=Callable())->int:
    return _watch_result(JSON.parse_string(response), complete, progress)

func _watch_result(result: Dictionary, complete: Callable, progress: Callable) -> int:
    if result.has("error"):
        if complete.is_valid():complete.call_deferred(result)
        return 0
    callbacks[int(result.id)]=[complete,progress]
    _wake_jobs()
    return int(result.id)

func cancel(id:int):
    db.native.cancel(id)
    if callbacks.has(id): _wake_jobs()

func _wake_jobs() -> void:
    _quiet_seconds = 0.

func _process(delta:float):
    # Extra polls must never postpone a regular check for a slower worker.
    _regular_wait -= delta
    var due := _regular_wait <= 0.
    if due: _regular_wait = QUIET_POLL_SECONDS
    if not callbacks.is_empty() and (due or _quiet_seconds < QUIET_POLL_SECONDS):
        _poll_jobs(delta)
    if not delivering and deliveries and callbacks.size() < WORKER_SLOTS: _next()

func _poll_jobs(delta: float) -> void:
    # One bounded batch per frame, including when callbacks submit more work.
    # After a full interval without updates, check only once per interval.
    var batch: String = db.native.poll()
    if batch == "[]":
        _quiet_seconds += delta
        return
    _wake_jobs()
    var events: Array = JSON.parse_string(batch)
    for event in events:
        var id := int(event.id)
        if not callbacks.has(id): continue
        var cbs: Array = callbacks[id]
        var ongoing: bool = event.phase == "progress"
        if not ongoing: callbacks.erase(id)
        var cb: Callable = cbs[1 if ongoing else 0]
        if cb.is_valid(): cb.call(event.data)

func _recover(data:Dictionary):
    if not data.get("items",[]).is_empty():
        var known:={}
        for o in db.objects.values():
            if o.has("asset"):known[o.asset]=true
        for row in db.archive.values():
            if row.item.has("asset"):known[row.item.asset]=true
        var changes:=[]
        var slots:=_delivery_slots("bag")
        for m in data.items:
            if known.has(m.asset):continue
            changes.append(_allocate(slots,db.file_item(m)))
        if changes:
            var problem:String=db.change({"put":changes})
            if problem:notice.emit(problem,"help")
            else:notice.emit(L10n.plural("Recovered %d file in Pockets.","Recovered %d files in Pockets.",changes.size())%changes.size(),"bag")
    if first_install:_souvenirs()

func _souvenirs():
    # The bundled film, two photos and soundtrack go through the same import
    # pipeline as the user's files. A stable id prevents replacing moved gifts.
    _welcome_started=true
    var staging:String=db.root.path_join("Welcome")
    DirAccess.make_dir_recursive_absolute(staging)
    for gift in [
        ["gift_picture","Spring","North Point.jpg","daylight"],
        ["gift_tape","Tour","Welcome to Nooken.mp4",db.UNNUMBERED_POCKETS],
        ["gift_record","Tidepool","Tidepool.ogg",db.UNNUMBERED_POCKETS],
        ["gift_snap","Pier","South pier.jpg",db.UNNUMBERED_POCKETS],
    ]:
        if db.objects.has(gift[0]) or db.archive.has(gift[0]):continue
        var file:String=staging.path_join(gift[2])
        var res_path="res://assets/art/samples/"+gift[1]+".bin"
        if not FileAccess.file_exists(res_path):continue
        if not FileAccess.file_exists(file):
            var out=FileAccess.open(file,FileAccess.WRITE)
            if out:
                out.store_buffer(FileAccess.get_file_as_bytes(res_path))
                out.close()
        deliveries.append({"op":"import","params":{"path":file},"id":gift[0],"holder":_welcome_holder(gift[3]),"quiet":true})
    var note="Hello from Nooken\n\nYou're holding a real text file. Edit this letter at a computer, store it on a USB drive, or put it on the shelf.\n\nDrop any file onto the island to make a separate copy.\n\nSee you at the pier!\nPip"
    if not db.objects.has("gift_letter") and not db.archive.has("gift_letter"):
        deliveries.append({"op":"import","params":{"name":"Letter from Pip.txt","text":note},"id":"gift_letter","holder":db.UNNUMBERED_POCKETS,"quiet":true})
    if not db.objects.has("gift_table") and not db.archive.has("gift_table"):
        var planting="Plot,Plant,Color,Count,Light,Notes\r\nCottage gate,Lupine,Violet,8,Sun,Next to the letterbox\r\nBack step,Nasturtium,Orange,14,Sun,Climbing the trellis\r\nSouth pier,Sea thrift,Pink,12,Sun,Sheltered by rocks\r\nHill path,Hellebore,Cream,6,Shade,By the bench\r\nMill walk,Sunflower,Lemon,11,Sun,Tall variety\r\nKoi pond,Iris,Indigo,9,Partial shade,Divide in autumn\r\nOrchard,Bluebell,Blue,17,Shade,Under pear trees\r\n"
        deliveries.append({"op":"import","params":{"name":"Garden plan.csv","text":planting},"id":"gift_table","holder":_welcome_holder("bookcase"),"quiet":true})
    if not db.objects.has("gift_code") and not db.archive.has("gift_code"):
        deliveries.append({"op":"import","params":{"name":"tides.ts","text":"// A small notebook from the island\nexport function tideAt(hour: number): number {\n  const angle = hour * Math.PI * 2 / 12.42\n  return Math.round(100 * Math.cos(angle))\n}\n"},"id":"gift_code","holder":_welcome_holder("trunk"),"quiet":true})
    if not deliveries and not delivering:_finish_welcome()

func _welcome_holder(holder: String) -> String:
    return holder if db.objects.has(holder) else db.UNNUMBERED_POCKETS

func _finish_welcome():
    # Deliveries can also arrive from Windows while recovery is running.
    # Only declare success once all seven starter files have been saved.
    first_install=false
    for id in WELCOME_IDS:
        if not db.objects.has(id) and not db.archive.has(id):
            notice.emit(L10n.text("A welcome item couldn’t be saved. We’ll try again next time."),"help")
            return
    db.settings.souvenirs=true
    db.remember()

func inbox(corner:="")->String:
    var project:Dictionary=db.projects.get(corner if corner else db.active,{})
    var selected:String=project.get("inbox","")
    if db.objects.get(selected,{}).get("kind")=="sorter" and not db.stored(selected):return selected
    return "bag"

func queue_import(paths:PackedStringArray,holder:="bag",op:="import",spot:Dictionary={}):
    var files:=[]
    for path in paths:
        if DirAccess.dir_exists_absolute(path):
            notice.emit(L10n.text("Choose individual files to bring them onto the island."),"folder")
            continue
        if op=="import" and paths.size()>1:
            files.append(path)
        else:
            var delivery={"op":op,"params":{"path":path},"holder":holder}
            if spot and op=="import" and paths.size()==1 and holder=="bag":delivery.spot=spot
            deliveries.append(delivery)
    # One worker and one world revision per group. The caller can still
    # select any number of loose files. Each ZIP has its own transaction.
    for i in range(0,files.size(),64):
        var group:=files.slice(i,i+64)
        var batch:={"op":"file_set","params":{"paths":group,"name":"Copying %d files"%group.size()},"holder":holder}
        if spot and holder=="bag" and files.size()<=64:batch.spot=spot
        deliveries.append(batch)

func new_note(name:String,value:String=""):
    deliveries.append({"op":"import","params":{"name":name,"text":value},"holder":"bag"})

func _next():
    var delivery: Dictionary = deliveries.front()
    var params: Dictionary = delivery.params
    var result: Dictionary = JSON.parse_string(db.native.start(delivery.op, JSON.stringify(params)))
    # A completed callback can arrive just before its thread releases the slot.
    if result.get("busy", false): return
    pending = deliveries.pop_front()
    delivering = true
    if not pending.get("quiet",false):active_transfer=params.get("path",params.get("name","")).get_file()
    _watch_result(result, _delivered, _import_progress)

func _import_progress(data):
    if pending.get("quiet",false):return
    if data.has("copy_index"):
        pending.current="%d / %d   ·   %s"%[data.copy_index,data.count,data.name]
        active_transfer=pending.current
    if data.has("bytes") and data.total>0:
        active_transfer="%d%%   ·   %s"%[int(data.bytes*100./data.total),pending.get("current","Copying")]

func _delivered(data:Dictionary):
    delivering=false
    active_transfer=""
    commit_delivery(data,pending)
    if first_install and _welcome_started and not deliveries:_finish_welcome()

func _delivery_slots(holder:String,preferred:=-1)->Dictionary:
    var used:={"bag":{},db.UNNUMBERED_POCKETS:{}}
    used[holder]={}
    for item:Dictionary in db.objects.values():
        if used.has(item.holder):used[item.holder][int(item.slot)]=true
    return {"used":used,"cursor":{},"holder":holder,"preferred":preferred}

func _allocate(slots:Dictionary,item:Dictionary)->Dictionary:
    # Try the chosen device first, then free circles. Reserve the exact
    # circle clicked for the first file. Never evict an earlier arrival.
    var holder:String=slots.holder
    if holder!="bag" and not db.accepts(holder,item):holder="bag"
    while true:
        var slot:int=slots.cursor.get(holder,0)
        while slots.used[holder].has(slot):slot+=1
        slots.cursor[holder]=slot
        if holder=="bag" and slots.preferred>=0:
            if slots.preferred<db.pocket_slots and not slots.used.bag.has(slots.preferred):
                slot=slots.preferred
            slots.preferred=-1
        if holder==db.UNNUMBERED_POCKETS or slot<int(db.spec(holder).get("capacity",0)):
            slots.used[holder][slot]=true
            return db.at_slot(item,holder,slot)
        holder=db.UNNUMBERED_POCKETS if holder=="bag" else "bag"
    return {}

# A clipboard job can complete during a file import. Each callback owns its
# destination and must leave the active transfer's progress and slots alone.
func commit_delivery(data:Dictionary,delivery:Dictionary):
    if data.has("error"):
        notice.emit(data.error,"help")
        return
    var skipped:Array=data.get("skipped",[])
    skipped_files.append_array(skipped)
    var items:Array=data.get("items",[data])
    var requested:String=delivery.get("holder","bag")
    var spot:Dictionary=delivery.get("spot",{})
    var slots:=_delivery_slots(requested,spot.get("pocket",-1))
    var updates:Array=[]
    var batches:={}
    for m in items:
        var o:Dictionary=db.file_item(m)
        if m.kind=="link":o.url=m.url
        if delivery.has("id"):o.id=delivery.id
        var item:=_allocate(slots,o)
        var holder:String="bag" if item.holder==db.UNNUMBERED_POCKETS else item.holder
        updates.append(item)
        if not batches.has(holder):batches[holder]=[]
        batches[holder].append(item)
    var placed_all:=false
    if updates and spot.has("area"):
        var turns:=1 if updates.size()==1 else 4
        # Repeated pastes at the same cursor should land beside one another.
        for attempt in (turns+8 if spot.get("paste",false) else turns):
            var aim:=spot
            if attempt>=turns:
                var offset:=Vector2.RIGHT.rotated((attempt-turns)*TAU/8.)*.68
                aim=spot.merged({"floor":spot.floor+offset},true)
            var placed:=preload("res://runtime/landing.gd").group(db,aim,updates,attempt%turns)
            if not placed:break
            if not db.change({"put":placed},true,false,false,{"direct":true,"landing":updates}):
                placed_all=true
                landed.emit(placed[0].id)
                break
    if updates and not placed_all:
        var problem:String=db.change({"put":updates})
        if problem:
            notice.emit(problem,"help")
            return
        if not delivery.get("quiet",false):
            if batches.size()==1:
                notice.emit(("%s · "%updates[0].name if updates.size()==1 else L10n.text("%d items · ")%updates.size())+db.title(updates[0].holder),"bag")
            else:
                notice.emit(L10n.text("%d in %s · %d in Pockets")%[batches[requested].size(),db.title(requested),batches.bag.size()],"bag")
            for tray:String in batches:
                if tray!="bag":arrived.emit(tray,batches[tray])
    if skipped:
        notice.emit(L10n.text("%d copied, %d skipped   ·   Check Pockets")%[updates.size(),skipped.size()],"help")
    if skipped or updates:inventory_changed.emit()

func export_item(id:String,path:String):
    if not db.objects.has(id):return
    var args={"path":path}
    var o:Dictionary=db.objects[id]
    if o.kind=="usb":args.items=db.inside(id).filter(func(item):return item.kind!="code_pin")
    else:args.asset=o.asset
    active_transfer="Exporting "+db.title(id)
    request("export",args,func(res):
        active_transfer=""
        if res.has("error"):notice.emit(res.error,"help")
        else:notice.emit(L10n.text("Exported ")+res.path.get_file(),"check")
    )

