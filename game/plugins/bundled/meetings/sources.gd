extends RefCounted
## Only the player can create a grant. Bind it to the actual files present at
## that moment so a later move into a shared drawer cannot widen permission.
const BROWSE := "puffin_meeting_sources"
const READ := "puffin_read_source"
const OFF := {"error":"Ask the player to share one labelled container in Settings > Integrations > Agent access > Meeting sources."}
const STALE := {"error":"That file is no longer shared. Check puffin_meeting_sources again."}
const PENDING := {"pending":true,"retry_after_ms":150}
const READER := "res://bin/puffin-meeting-reader"
const World := preload("res://desktop/agent_world.gd")

static func _format(item: Dictionary) -> String:
    var asset: String = item.get("asset","")
    var filename: String = item.get("filename","")
    if asset.length()!=32 or not asset.is_valid_hex_number(false): return ""
    if filename.is_empty() or filename.get_file()!=filename or filename.strip_escapes()!=filename: return ""
    var ext := filename.get_extension().to_lower()
    match item.kind:
        "paper","sheet","archive":
            if ext in ["txt","md","markdown","rst","csv","tsv","org","srt","vtt"]: return "text"
        "pdf":
            if ext=="pdf": return "pdf"
        "photo": return "image"
        "tape": return "video"
    return ""

static func _container(db, id: String) -> bool:
    var item: Dictionary = db.objects.get(id,{})
    if not item or not item.name.strip_edges() or db.stored(id): return false
    var spec: Dictionary = db.spec(id)
    var accepts: Array = spec.get("accept",[])
    return spec.get("capacity",0)>1 and ("file" in accepts or "small" in accepts)

static func _identity(item: Dictionary) -> Array:
    return [item.kind,item.asset,item.filename]

static func members(db, id: String) -> Dictionary:
    var files := {}
    if _container(db,id):
        for item: Dictionary in db.inside(id):
            if _format(item): files[item.id] = _identity(item)
    return files

static func options(db) -> Array:
    var holders := {}
    for item: Dictionary in db.objects.values():
        if item.holder and _format(item) and _container(db,item.holder):
            if not holders.has(item.holder):
                holders[item.holder] = {"id":item.holder,"name":db.title(item.holder),
                    "location":db.location(item.holder),"count":0}
            holders[item.holder].count += 1
    var result := holders.values()
    result.sort_custom(func(a,b): return a.name.naturalnocasecmp_to(b.name)<0)
    return result

static func _token(access, id: String) -> String:
    return (access.source_salt+"|"+id).sha256_text().left(24)

static func _permitted(access, item: Dictionary) -> bool:
    return (not item.is_empty() and item.holder==access.source_container
        and not _format(item).is_empty() and access.source_members.get(item.id)==_identity(item))

# The only binding used by both the reader and the meeting display. Recheck
# the live holder and the original island asset even after a token was issued.
static func resolve(db, access, token: String) -> Dictionary:
    if access.source_salt and token.length()==24 and _container(db,access.source_container):
        for id: String in access.source_members:
            if token==_token(access,id):
                var item: Dictionary = db.objects.get(id,{})
                if _permitted(access,item): return item
    return {}

static func _valid(tool: String, args: Dictionary) -> bool:
    var keys := ["query","container","offset","limit"] if tool==BROWSE else ["source","offset","page","seconds","view"]
    if tool==READ and not args.has("source"): return false
    for key in args:
        if key not in keys: return false
        var v = args[key]
        match key:
            "source","container":
                if not v is String or v.length()!=24 or not v.is_valid_hex_number(false): return false
            "query":
                if not v is String or v.length()>120 or not v.strip_edges() or v.strip_escapes()!=v: return false
            "view":
                if not v is String or v not in ["text","image"]: return false
            _:
                if typeof(v) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(v): return false
                if key=="seconds":
                    if not (0<=v and v<=86400): return false
                    continue
                if not (0<=v and v<=8388608) or v!=int(v): return false
                if key=="page" and not (1<=v and v<=100000): return false
                if key=="limit" and not (1<=v and v<=50): return false
    return true

static func call_tool(db, access, tool: String, args: Dictionary) -> Dictionary:
    if tool not in [BROWSE,READ]: return {}
    if not _valid(tool,args): return {"error":L10n.text("Invalid meeting source arguments.")}
    if not access.source_salt or not _container(db,access.source_container): return OFF
    if tool==BROWSE: return _browse(db,access,args)
    var item := resolve(db,access,args.source)
    if not item: return STALE
    var format := _format(item)
    var view: String = args.get("view","image" if format in ["image","video"] else "text")
    if args.has("seconds") and format!="video": return {"error":L10n.text("Only videos accept seconds.")}
    if args.has("page") and format!="pdf": return {"error":L10n.text("Only PDFs accept page.")}
    if view=="text" and format in ["image","video"]: return {"error":L10n.text("Choose view=image for photos and video frames.")}
    if view=="image" and format=="text": return {"error":L10n.text("Choose view=text for a text file.")}
    if view=="image" and args.has("offset"): return {"error":L10n.text("Only text views accept offset.")}
    var result := _read(access,db.root,item,format,view,args)
    if not result.has("error") and not result.has("pending"): result.merge(_entry(db,access,item))
    return result

static func _entry(db, access, item: Dictionary) -> Dictionary:
    return {"source":_token(access,item.id),"name":db.title(item.id),"filename":item.filename,
        "kind":item.kind,"format":_format(item)}

static func _browse(db, access, args: Dictionary) -> Dictionary:
    var id: String = access.source_container
    var container := _token(access,id)
    if args.has("container") and args.container!=container:
        return {"error":L10n.text("Choose a current container from puffin_meeting_sources.")}
    var files := []
    var query: String = args.get("query","").strip_edges()
    for item: Dictionary in db.inside(id):
        if not _permitted(access,item): continue
        var entry := _entry(db,access,item)
        if query and args.has("container") and (entry.name+" "+entry.filename).findn(query)<0: continue
        files.append(entry)
    var field := "sources" if args.has("container") else "containers"
    var rows := files
    if field=="containers":
        rows = []
        var label: String = db.title(id)
        if not query or label.findn(query)>=0:
            rows.append({"container":container,"name":label,"kind":db.objects[id].kind,
                "location":db.location(id),"file_count":files.size(),
                "area":World._token(db,db.objects[db.outermost(id)].area)})
    var start := int(args.get("offset",0))
    var end := start+int(args.get("limit",25))
    var result := {"total":rows.size()}
    result[field] = rows.slice(start,end)
    if end<rows.size(): result.next_offset = end
    return result

# One bounded decoder per game. The adapter polls the same request while the
# island keeps drawing. Discard late replies after revocation or a file move.
static func _read(access, root: String, item: Dictionary, format: String, view: String, args: Dictionary) -> Dictionary:
    var params := [root,item.asset,item.filename,format,view,int(args.get("page",1)),
        int(args.get("offset",0)),float(args.get("seconds",0.))]
    var key: String = args.source+JSON.stringify(params).sha256_text()
    var worker: Thread = access.source_thread
    if worker.is_alive(): return PENDING
    if worker.is_started():
        var previous = worker.wait_to_finish()
        if key==access.source_request: return previous
    access.source_request = key
    if worker.start(_decode.bind(JSON.stringify(params)))!=OK:
        return {"error":L10n.text("Could not start the meeting reader.")}
    return PENDING

static func _decode(params: String) -> Dictionary:
    var output := []
    var reader := OS.get_environment("PUFFIN_MEETING_READER")
    if not reader.is_absolute_path(): reader = ProjectSettings.globalize_path(READER)
    # OS.execute may interpret quotes on Linux. Keep every player-controlled
    # string, including the filename, out of shell syntax.
    var payload := Marshalls.utf8_to_base64(params)
    if OS.get_name()=="Linux" and OS.execute(reader,[payload],output)==0 and output:
        var value = JSON.parse_string(output[0])
        if value is Dictionary and value: return value
    return {"error":L10n.text("The island reader could not open this file.")}
