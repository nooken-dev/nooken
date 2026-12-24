extends RefCounted
## A transfer owns immutable source and destination choices. Changing desks,
## opening another app or leaving the drawer never retargets a pending copy.
signal updated
signal finished(result: Dictionary)

var app
var db
var active := false
var stopping := false
var job := 0
var importing := true
var project := ""
var folder := ""
var holder := ""
var title := ""
var items: Array = []
var index := 0
var total := 0
var bytes := 0
var file_bytes := 0
var phase := ""
var copied: Array[Dictionary] = []
var issues: Array[Dictionary] = []
var target_parent := ""

func setup(controller) -> void:
    app = controller
    db = app.db

func room(target: String) -> int:
    if target == "bag":
        return db.pocket_slots - db.inside("bag").size()
    if db.objects.get(target, {}).get("kind") != "usb":
        return 0
    return maxi(0, int(db.spec(target).capacity) - db.inside(target).size())

func start(records: Array, to_island: bool, path: String, relative: String, destination: String, target: String) -> void:
    if active or records.is_empty():
        return
    active = true
    stopping = false
    importing = to_island
    project = path
    folder = relative
    holder = destination
    title = target
    items = records.duplicate(true)
    target_parent = "" if holder == "bag" else db.parent(holder)
    index = 0
    total = 0
    bytes = 0
    copied = []
    issues = []
    for entry in items:
        total += int(entry.bytes)
    _next()

func cancel() -> void:
    if not active or stopping:
        return
    stopping = true
    if job:
        app.service.cancel(job)
    updated.emit()

func _next() -> void:
    if stopping or index >= items.size():
        _finish()
        return
    var item: Dictionary = items[index]
    var args := {"project": project}
    if importing:
        if room(holder) == 0 or (holder != "bag" and db.parent(holder) != target_parent):
            _stop(item, db.POCKET_FULL if holder=="bag" else "The drive moved or ran out of room.")
            return
        args.merge({"action": "import", "relative": item.relative, "ticket": item.ticket})
    else:
        if db.objects.get(item.id, {}).get("asset") != item.asset:
            _stop(item, "An island file changed. Review the selection.")
            return
        args.merge({"action": "export", "asset": item.asset, "folder": folder})
    phase = "Copying"
    file_bytes = 0
    job = app.service.request("drawer", args, _complete, _progress)
    updated.emit()

func _stop(item: Dictionary, error: String) -> void:
    issues.append({"file": item.filename, "message": error})
    _finish()

func _progress(data: Dictionary) -> void:
    phase = data.get("state", phase)
    file_bytes = int(data.get("bytes", file_bytes))
    updated.emit()

func _deliver(data: Dictionary, item: Dictionary) -> void:
    var prop: Dictionary = db.file_item(data)
    var destination := holder
    if holder != "bag" and (room(holder) == 0 or db.parent(holder) != target_parent or not db.accepts(holder, prop)):
        destination = "bag"
    var new_prop: Dictionary = db.incoming(prop) if destination=="bag" else db.at_slot(prop, destination)
    var problem: String = db.change({"put": [new_prop]})
    if problem and destination != "bag":
        destination = "bag"
        new_prop = db.incoming(prop)
        problem = db.change({"put": [new_prop]})
    if problem:
        # The vault copy remains recoverable at next startup.
        issues.append({"file": item.filename, "message": L10n.text("Reopen the game to recover this copy in Pockets.")})
        stopping = true
        return
    destination = new_prop.holder
    copied.append({"key": item.key, "file": item.filename, "id": prop.id, "kind": prop.kind,
        "destination": db.title(destination)})
    var in_pockets := destination in ["bag",db.UNNUMBERED_POCKETS]
    if destination != holder and not (holder == "bag" and in_pockets):
        issues.append({"file": item.filename, "message": L10n.text("The destination changed. This copy is safe in ")+db.title(destination)+"."})
        stopping = true
    app.service.inventory_changed.emit()
    if not in_pockets:
        app.service.arrived.emit(destination, [new_prop])

func _complete(data: Dictionary) -> void:
    job = 0
    var item: Dictionary = items[index]
    if data.has("error"):
        if not stopping or not data.error.contains("cancelled"):
            issues.append({"file": item.filename, "message": data.error})
    elif importing:
        _deliver(data, item)
    else:
        copied.append({"key": item.key, "file": data.relative, "kind": item.kind,
            "destination": title, "renamed": data.renamed})
    bytes += int(item.bytes)
    index += 1
    _next()

func _finish() -> void:
    active = false
    var result := {"items": copied, "issues": issues, "total": items.size(), "cancelled": stopping,
        "holder": holder, "destination": title, "importing": importing, "project": project, "folder": folder}
    items = []
    finished.emit(result)

