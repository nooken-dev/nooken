extends Node
## Only the native host can resolve, install, or start an approved companion.

signal status_changed

var _native: Object
var _service: Node
var _pending: Dictionary[String, Dictionary] = {}
var _sequence := 0


func setup(app) -> void:
    _native = app.db.native
    _service = app.service


func describe(plugin_id: String, companion: String) -> Dictionary:
    if not _available():
        return {"error": L10n.text("This companion needs the Linux edition of Nooken.")}
    return _reply(_native.companion_describe(companion, plugin_id))


func provision(plugin_id: String, companion: String, digest: String, complete: Callable) -> void:
    var description := describe(plugin_id, companion)
    var problem: String = description.get("error", "")
    if problem.is_empty() and _pending.has(plugin_id):
        problem = L10n.text("This companion is already being installed.")
    if not problem.is_empty():
        complete.call_deferred(problem)
        return

    _sequence += 1
    var token := _sequence
    var job: String = _native.companion_provision(companion, plugin_id, digest)
    problem = _reply(job).get("error", "")
    if not problem.is_empty():
        complete.call_deferred(problem)
        return
    var id: int = _service.watch(job, _provisioned.bind(plugin_id, token, complete))
    _pending[plugin_id] = {"id": id, "token": token}


func cancel_provision(plugin_id: String) -> void:
    var pending: Dictionary = _pending.get(plugin_id, {})
    if pending.is_empty(): return
    _pending.erase(plugin_id)
    if pending.id and is_instance_valid(_service): _service.cancel(pending.id)


func start(plugin_id: String, companion: String, digest: String) -> String:
    var description := describe(plugin_id, companion)
    var problem: String = description.get("error", "")
    if not problem.is_empty(): return problem

    var job: String = _native.companion_start(companion, plugin_id, digest)
    problem = _reply(job).get("error", "")
    if problem.is_empty():
        _service.watch(job, _started)
    return problem


func stop(plugin_id: String) -> void:
    if not _available(): return
    _native.companion_stop(plugin_id)


func status(plugin_id: String, companion: String, digest: String) -> Dictionary:
    if not _available():
        return {"state": "unsupported", "error": describe(plugin_id, companion).error}
    var result := _reply(_native.companion_status(companion, plugin_id, digest))
    return {"state": result.get("status", "error"), "error": result.get("error", "")}


func _available() -> bool:
    return is_instance_valid(_native) and _native.has_method("companion_describe")


func _provisioned(result: Dictionary, plugin_id: String, token: int, complete: Callable) -> void:
    if _pending.get(plugin_id, {}).get("token") != token: return
    _pending.erase(plugin_id)
    var problem: String = result.get("error", "")
    if problem.is_empty() and result.get("status") != "installed":
        problem = L10n.text("The companion installation did not finish.")
    if complete.is_valid(): complete.call(problem)
    status_changed.emit()


func _started(_result: Dictionary) -> void:
    status_changed.emit()


func _exit_tree() -> void:
    for plugin_id: String in _pending.keys():
        cancel_provision(plugin_id)


static func _reply(response: String) -> Dictionary:
    var result: Variant = JSON.parse_string(response)
    if result is Dictionary: return result
    return {"error": L10n.text("Couldn’t read the companion installer’s response.")}
