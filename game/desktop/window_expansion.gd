extends RefCounted
## Connect a moving FlatWindow to the background views selected by its Rust
## layout. Retain the live textures only until completion or interruption.
signal settled

const View := preload("res://desktop/flat_window.gd")

var _front: View
var _behind: Array[View] = []


func begin(view: View) -> bool:
    if not view or not view.in_transition(): return false
    _front = view
    _front.move_to_front()
    _front.motion_finished.connect(_finish)
    return true


func moving() -> bool:
    return is_instance_valid(_front)


func retain(view: View, cursor) -> void:
    if cursor.slot == view.id: cursor.leave()
    view.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    _behind.append(view)


func retained(view: View) -> bool:
    return view in _behind


func cancel() -> void:
    _release(false)


func _finish() -> void:
    _release(true)
    settled.emit()


func _release(completed: bool) -> void:
    if moving(): _front.motion_finished.disconnect(_finish)
    _front = null
    for view: View in _behind:
        if not is_instance_valid(view): continue
        view.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
        if completed: view.hide_view()
    _behind.clear()
