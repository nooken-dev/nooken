extends RefCounted
## A saved printer for the edit and object-link captures, with polling suspended.

const RECORD := {"id": "ui-audit-printer", "type": "moonraker", "name": "Harbor printer", "host": "127.0.0.1"}

var _status: Node
var _devices := {}


func prepare(game: Node) -> String:
    if not game.qa_path or _status: return "The printer fixture requires a fresh capture profile."
    var status: Node = game.modules.devices.providers.get("printer")
    if not status or not status.links.items("printer").is_empty():
        return "The printer fixture requires an available provider and no saved printers."
    if not game.db.objects.values().any(func(item: Dictionary) -> bool: return item.kind == "printer"):
        return "The printer fixture needs a printer object on the island."
    _status = status
    _devices = game.db.devices.duplicate(true)
    _status.poll.stop()
    game.db.devices.printers.append(RECORD.duplicate())
    _status.links.changed.emit()
    return ""


func reset() -> String:
    if not _status: return ""
    if not _status.db.persist("devices", _devices): return "Could not restore the capture profile's devices."
    _status.db.devices = _devices
    _status.links.changed.emit()
    _status.poll.setup(_status.links, _status.service)
    _status = null
    _devices = {}
    return ""
