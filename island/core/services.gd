extends Node
## Dispatches bounded native jobs. The main thread owns all Godot resources.
## Imported bytes are copied on workers and exposed only after an atomic save.
signal notice(text:String, glyph:String)
signal printer_changed(which:int, data:Dictionary)
signal agent_changed(project:String)
# Sent once for the beginning and end of each visual action. Token bursts
# can still refresh chat text without scheduling hundreds of gestures.
signal work_changed(project:String)
const Activity = preload("res://core/worker_activity.gd")
signal inventory_changed
signal arrived(holder:String,items:Array)
signal landed(id:String)
var db
var callbacks:Dictionary={}
var printer_data:Dictionary={}
var printer_cooldowns:Dictionary={}
# A pending request has a unique ticket. Device edits can move the ticket to
# its new index or discard it before a late callback reaches this service.
var printer_busy:Dictionary={}
var _printer_ticket:=0
var chats=preload("res://core/chats.gd").new()
# Each work corner owns one independent stream, identified by the native job.
# Keep references to the original task even when another corner opens.
var turns:Dictionary={}
# The HUD shows one badge per corner. Keep each unread conversation behind it.
var unseen:Dictionary={}
var _unread:Dictionary={}
var running_id:int:
    get:return turn_id(primary_task()) if turns else 0

var deliveries:Array=[]
# Only filenames and reasons, only for this run. Review or clear in Pockets.
var skipped_files:Array=[]
var delivering:=false
var pending:Dictionary={}
var active_transfer:=""
var first_install:=false
var _welcome_started:=false
const WELCOME_IDS=["gift_picture","gift_tape","gift_record","gift_snap","gift_letter","gift_table","gift_code"]
var timers:=0.
var auto_query:=true
var persist_time:=0.
var qa:=false

func setup(database, isolated:bool):
    db=database
    qa=isolated
    chats.setup(db)
    for key in db.tasks:
        var logs=db.tasks[key]
        for entry in logs:
            if entry.get("pending",false):
                entry.pending=false
                entry.state="Interrupted"
                if not entry.response:entry.response="The game closed before this task returned."
            if entry.get("unread",false) and db.projects.get(key,{}).get("chats",{}).has(entry.get("chat","")):
                _remember_reply(key,entry)
    first_install=not db.settings.get("souvenirs",false)
    var known: Array=[]
    for o in db.objects.values():
        if o.has("asset"):known.append(o.asset)
    for entry in db.archive.values():
        if entry.item.has("asset"):known.append(entry.item.asset)
    request("recover",{"known":known},_recover)
    auto_query=not isolated and db.settings.get("query_devices",true)
    if auto_query:query_devices()

func request(job:String,args:Dictionary,complete:Callable,progress:Callable=Callable())->int:
    var result:Dictionary=JSON.parse_string(db.native.start(job,JSON.stringify(args)))
    if result.has("error"):
        if complete.is_valid():complete.call_deferred(result)
        return 0
    callbacks[int(result.id)]=[complete,progress]
    return int(result.id)

func cancel(id:int):
    db.native.cancel(id)

func _process(delta:float):
    timers-=delta
    if timers>0.:return
    timers=.042
    if not callbacks.is_empty():
        var events:Array=JSON.parse_string(db.native.poll())
        for event in events:
            var id:=int(event.id)
            if not callbacks.has(id):continue
            var cbs:Array=callbacks[id]
            var ongoing:bool=event.phase=="progress"
            if not ongoing:callbacks.erase(id)
            var cb:Callable=cbs[1 if ongoing else 0]
            if cb.is_valid():cb.call(event.data)
    if auto_query:query_devices()
    if turns and Time.get_ticks_msec()*.001>persist_time:
        db.persist("tasks",db.tasks)
        persist_time=Time.get_ticks_msec()*.001+4.
    if not delivering and deliveries:_next()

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
            else:notice.emit("Recovered %d files. Check Pockets and Locker."%changes.size(),"bag")
    if first_install:_souvenirs()

func _souvenirs():
    # The bundled film, two photos and soundtrack go through the same import
    # pipeline as the user's files. A stable id prevents replacing moved gifts.
    _welcome_started=true
    var staging:String=db.root.path_join("Welcome")
    DirAccess.make_dir_recursive_absolute(staging)
    for gift in [
        ["gift_picture","Spring","North Point.jpg","daylight"],
        ["gift_tape","Tour","Welcome to Puffin Bay.mp4","bag"],
        ["gift_record","Tidepool","Tidepool.ogg","bag"],
        ["gift_snap","Pier","South pier.jpg","bag"],
    ]:
        if db.objects.has(gift[0]) or db.archive.has(gift[0]):continue
        var file:String=staging.path_join(gift[2])
        var res_path="res://art/samples/"+gift[1]+".bin"
        if not FileAccess.file_exists(res_path):continue
        if not FileAccess.file_exists(file):
            var out=FileAccess.open(file,FileAccess.WRITE)
            if out:
                out.store_buffer(FileAccess.get_file_as_bytes(res_path))
                out.close()
        deliveries.append({"op":"import","params":{"path":file},"id":gift[0],"holder":gift[3],"quiet":true})
    var note="Hello from Puffin Bay\n\nYou're holding a real text file. Edit this letter at a computer, store it on a USB drive, or put it on the shelf.\n\nPick a work corner from your phone to bring back its project files, browser tabs and Codex conversation. Drop any file onto the island to make a separate copy.\n\nSee you at the pier!\nPip"
    if not db.objects.has("gift_letter") and not db.archive.has("gift_letter"):
        deliveries.append({"op":"import","params":{"name":"Letter from Pip.txt","text":note},"id":"gift_letter","holder":"bag","quiet":true})
    if not db.objects.has("gift_table") and not db.archive.has("gift_table"):
        var planting="Plot,Plant,Color,Count,Light,Notes\r\nCottage gate,Lupine,Violet,8,Sun,Next to the letterbox\r\nBack step,Nasturtium,Orange,14,Sun,Climbing the trellis\r\nSouth pier,Sea thrift,Pink,12,Sun,Sheltered by rocks\r\nHill path,Hellebore,Cream,6,Shade,By the bench\r\nMill walk,Sunflower,Lemon,11,Sun,Tall variety\r\nKoi pond,Iris,Indigo,9,Partial shade,Divide in autumn\r\nOrchard,Bluebell,Blue,17,Shade,Under pear trees\r\n"
        deliveries.append({"op":"import","params":{"name":"Garden plan.csv","text":planting},"id":"gift_table","holder":"bookcase","quiet":true})
    if not db.objects.has("gift_code") and not db.archive.has("gift_code"):
        deliveries.append({"op":"import","params":{"name":"tides.ts","text":"// A small notebook from the island\nexport function tideAt(hour: number): number {\n  const angle = hour * Math.PI * 2 / 12.42\n  return Math.round(100 * Math.cos(angle))\n}\n"},"id":"gift_code","holder":"trunk","quiet":true})
    if not deliveries and not delivering:_finish_welcome()

func _finish_welcome():
    # Deliveries can also arrive from Windows while recovery is running.
    # Only declare success once all seven starter files have been saved.
    first_install=false
    for id in WELCOME_IDS:
        if not db.objects.has(id) and not db.archive.has(id):
            notice.emit("A welcome item couldn’t be saved. We’ll try again next time.","help")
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
            notice.emit("Choose a project folder from Work corners to edit it in place.","folder")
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
    pending=deliveries.pop_front()
    delivering=true
    var params:Dictionary=pending.params
    if not pending.get("quiet",false):active_transfer=params.get("path",params.get("name","")).get_file()
    request(pending.op,params,_delivered,_import_progress)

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
    var used:={"bag":{},db.LOCKER:{}}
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
        if holder==db.LOCKER or slot<int(db.spec(holder).get("capacity",0)):
            slots.used[holder][slot]=true
            return db.at_slot(item,holder,slot)
        holder=db.LOCKER if holder=="bag" else "bag"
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
        var holder:String=item.holder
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
            var placed:=preload("res://core/landing.gd").group(db,aim,updates,attempt%turns)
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
            if batches.has(db.LOCKER) and requested!=db.LOCKER:
                notice.emit("Pockets full   ·   %d of %d saved in Locker"%[batches[db.LOCKER].size(),updates.size()],"bag")
            elif batches.size()==1:
                notice.emit(("%s · "%updates[0].name if updates.size()==1 else "%d items · "%updates.size())+db.title(updates[0].holder),"bag")
            else:
                notice.emit("%d in %s · %d in Pockets"%[batches[requested].size(),db.title(requested),batches.bag.size()],"bag")
            for tray:String in batches:
                if tray not in ["bag",db.LOCKER]:arrived.emit(tray,batches[tray])
    if skipped:
        notice.emit("%d copied, %d skipped   ·   Check Pockets"%[updates.size(),skipped.size()],"help")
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
        else:notice.emit("Exported "+res.path.get_file(),"check")
    )

func query_devices(force:=false):
    for i in db.devices.printers.size():_query_printer(i,force)

func query_printer(uid:String):
    if not uid:return
    for i in db.devices.printers.size():
        if db.devices.printers[i].get("id")==uid:
            _query_printer(i,true)
            return

func _query_printer(index:int,force:bool):
    if printer_busy.has(index):return
    if not force and Time.get_ticks_msec()<printer_cooldowns.get(index,0):return
    var host:String=db.devices.printers[index].host
    _printer_ticket+=1
    printer_busy[index]=_printer_ticket
    request("printer",{"host":host},_finish_print.bind(_printer_ticket,host))

func _finish_print(data:Dictionary,ticket:int,host:String):
    var index:Variant=printer_busy.find_key(ticket)
    if index==null:return
    printer_busy.erase(index)
    _received_print(data,index,host)

func _received_print(data:Dictionary,which:int,host:String):
    if which<0 or which>=db.devices.printers.size() or host!=db.devices.printers[which].host:return
    printer_data[which]=data
    var interval:=27000 if data.has("error") else (2300 if data.get("state")=="printing" else 12000)
    printer_cooldowns[which]=Time.get_ticks_msec()+interval
    printer_changed.emit(which,data)

func turn_id(project:String)->int:
    return int(turns[project].id) if turns.has(project) else 0

func question_count()->int:
    var count:=0
    for turn:Dictionary in turns.values():
        if turn.get("question",{}):count+=1
    return count

func primary_task()->String:
    for corner:String in turns:
        if turns[corner].get("question",{}):return corner
    if turns.has(db.active):return db.active
    if turns:return turns.keys().front()
    return unseen.keys().back() if unseen else ""

func summary(key:String)->String:
    if turns.has(key):
        if turns[key].get("question",{}):return "Needs input"
        return "Stopping…" if turns[key].stopping else str(turns[key].task.state)
    if unseen.has(key):return str(unseen[key].state)
    return ""

func status_title(key:String)->String:
    if turns.size()>1:return "Codex  ·  %d active"%turns.size()
    if turns.has(key):return "Codex  ·  "+summary(key).left(18)
    if turns:return "Codex  ·  1 active"
    return "Codex"

func has_update(key:String,chat:String)->bool:
    return _unread.get(key,{}).has(chat)

func updates(key:String)->Array:
    return _unread.get(key,{}).values()

func update_count()->int:
    var count:=0
    for chats_in_corner:Dictionary in _unread.values():count+=chats_in_corner.size()
    return count

# Keep the marker on the existing task. Upgrading a save never turns older
# history into notifications, and reading one chat leaves its siblings alone.
func _remember_reply(key:String,task:Dictionary):
    if not _unread.has(key):_unread[key]={}
    var replies:Dictionary=_unread[key]
    if replies.has(task.chat):replies[task.chat].erase("unread")
    task.unread=true
    replies[task.chat]=task
    unseen[key]=task

func mark_read(key:String,chat:String):
    if not has_update(key,chat):return
    var pending_chats:Dictionary=_unread[key]
    pending_chats[chat].erase("unread")
    pending_chats.erase(chat)
    db.persist("tasks",db.tasks)
    if pending_chats:
        unseen[key]=pending_chats.values().back()
    else:
        _unread.erase(key)
        unseen.erase(key)
    work_changed.emit(key)
    agent_changed.emit(key)

func answer_turn(key:String,id:int,request_id:String,answers:Dictionary)->String:
    var turn:Dictionary=turns.get(key,{})
    if not id or turn_id(key)!=id or turn.stopping or not request_id or turn.get("question",{}).get("request","")!=request_id:
        return "That question is no longer waiting."
    var result=JSON.parse_string(db.native.start("codex_answer",JSON.stringify({"id":id,"request":request_id,"answers":answers})))
    if not result is Dictionary or not result.get("accepted",false):
        return str(result.get("error","Couldn’t deliver the answer.")) if result is Dictionary else "The connection was interrupted."
    Activity.clear_question(turn)
    turn.task.state="Working"
    turn.task.note="Answer sent"
    Activity.update(turn,{"activity":"think"})
    work_changed.emit(key)
    agent_changed.emit(key)
    return ""

func stop_turn(key:String,id:int):
    if not turns.has(key) or turns[key].id!=id or turns[key].stopping:return
    turns[key].stopping=true
    turns[key].erase("subagents")
    Activity.clear_question(turns[key])
    cancel(turn_id(key))
    work_changed.emit(key)
    agent_changed.emit(key)

func agent(text:String,allow_write:bool,photos:Array=[],labels:Array=[],plain:="")->String:
    var prompt:=text.strip_edges()
    var provider:String=chats.provider(db.active)
    if not prompt:return "Write a message first."
    if turns.has(db.active):return "Another chat is already working in this corner."
    if provider=="claude":
        if not db.info.apps.get("claude",false):return "Install Claude Code for this user, then reopen Puffin Bay."
    elif not db.info.apps.codex:return "Install and sign in to the Codex CLI on this computer."
    var project:Dictionary=db.project()
    var entry:Dictionary=chats.current(db.active)
    var folder:String=entry.get("source_folder",project.path) if provider=="claude" else project.path
    if not DirAccess.dir_exists_absolute(folder):return "This conversation’s folder is unavailable. Open a new chat or restore the folder."
    var contents:={"prompt":prompt,"project":folder,"thread":entry.get("thread",""),"edit":allow_write,
        "photos":photos,"fork":entry.get("fork","")}
    if provider=="claude":
        contents.external=folder!=project.path
        if contents.external and allow_write:return "Open the original project to edit files."
    else:
        contents.model=project.get("model","")
        contents.effort=project.get("effort","")
    # Keep the compose box intact if the worker queue cannot accept a turn.
    var result:Dictionary=JSON.parse_string(db.native.start(provider,JSON.stringify(contents)))
    if result.has("error"):return result.error
    _begin_turn(db.active,int(result.id),prompt,plain,allow_write,photos,labels)
    return ""

func _begin_turn(key:String,id:int,prompt:String,plain:String,allow_write:bool,photos:Array,labels:Array):
    var chat:String=chats.on_start(key,prompt)
    if not db.tasks.has(key):db.tasks[key]=[]
    var provider:String=chats.provider(key)
    var task:={"prompt":prompt,"plain":plain if plain else prompt,"response":"","state":"Connecting","note":"Starting "+provider.capitalize(),"edit":allow_write,"provider":provider,
        "pending":true,"when":Time.get_unix_time_from_system(),"model":"","changed":[],"chat":chat,
        "photos":photos.duplicate(),"labels":labels.duplicate(),"thread":db.projects[key].thread}
    db.tasks[key].append(task)
    callbacks[id]=[_agent_end.bind(key,id),_agent_step.bind(key,id)]
    turns[key]={"id":id,"task":task,"stopping":false,"activity":"start","serial":0,"steps":[]}
    work_changed.emit(key)
    db.persist("projects",db.projects)
    db.persist("tasks",db.tasks)
    agent_changed.emit(key)

func _agent_step(data:Dictionary,project:String,id:int):
    if turn_id(project)!=id:return
    var turn:Dictionary=turns[project]
    # The snapshot belongs only to the live world. It cannot change the
    # parent chat, its request for input, or the task saved in history.
    if data.has("subagents"):
        if not turn.stopping and data.subagents is Dictionary:
            turn.subagents=data.subagents
            work_changed.emit(project)
        return
    var task:Dictionary=turn.task
    var before:int=turn.get("serial",0)
    var model:String=task.get("model","")
    var ticket:String=turn.get("question",{}).get("request","")
    Activity.update(turn,data)
    var incoming:String=turn.get("question",{}).get("request","")
    if data.has("thread"):
        chats.on_thread(project,task,data.thread)
        db.persist("projects",db.projects)
    for key in ["model","state","note","response","mcp_servers","skills"]:
        if data.has(key):task[key]=data[key]
    if data.has("delta"):
        if task.get("item","")!=data.item:
            task.response=""
            task.item=data.item
        task.response+=data.delta
    if incoming!=ticket or turn.get("serial",0)!=before or task.model!=model:
        work_changed.emit(project)
        if incoming and ticket!=incoming and not Activity.confirmation(turn):
            var claude:bool=task.get("provider")=="claude"
            notice.emit(("Claude" if claude else "Pip")+" needs your input   ·   "+db.projects[project].name,"claude" if claude else "agent")
    agent_changed.emit(project)

func _agent_end(data:Dictionary,project:String,id:int):
    if turn_id(project)!=id:return
    var turn:Dictionary=turns[project]
    var task:Dictionary=turn.task
    task.pending=false
    if data.has("error"):
        task.state="Stopped" if turn.stopping or data.error=="Task cancelled." else "Failed"
        task.note=data.error
    else:
        task.state="Done"
        task.response=data.response
        task.changed=data.get("changed",[])
        if data.get("diff",""):task.diff=data.diff
        task.model=data.get("model",task.model)
        task.note="Task finished"
        if data.has("thread"):chats.on_thread(project,task,data.thread)
    task.finished=Time.get_unix_time_from_system()
    turns.erase(project)
    _remember_reply(project,task)
    work_changed.emit(project)
    db.persist("projects",db.projects)
    db.persist("tasks",db.tasks)
    agent_changed.emit(project)
    var provider:String=task.get("provider","codex")
    notice.emit(provider.capitalize()+" · "+db.projects[project].name+" · "+task.state,"claude" if provider=="claude" else "agent")


