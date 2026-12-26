extends RefCounted
## Capture the actual Edit HUD width tween before the frame clock advances it.

const Book := preload("res://ui/menu_book.gd")

var _game: Node
var _tree: SceneTree
var _book: Book
var _tween: Tween
var _ms := -1
var _issue := ""
var _start_usec := 0


func arm(game: Node, phase: Variant) -> String:
    reset()
    if game.mode and game.mode != "settings":
        return "Start the Edit HUD width sample from the island HUD or Settings."
    if not (phase is String and phase == "settled"):
        if not (phase is int or phase is float) or not is_finite(phase) or phase < 0 or phase != int(phase):
            return "Edit HUD width phase requires nonnegative whole milliseconds or settled."
        _ms = int(phase)
    _game = game
    _tree = game.get_tree()
    _tree.node_added.connect(_watch_book)
    return ""


func reset() -> void:
    if _tree and _tree.node_added.is_connected(_watch_book): _tree.node_added.disconnect(_watch_book)
    if _tween and _tween.is_valid(): _tween.play()
    _game = null
    _tree = null
    _book = null
    _tween = null
    _ms = -1
    _issue = ""
    _start_usec = 0


func _watch_book(node: Node) -> void:
    if not node is Book or _game.mode != "hud_shortcuts": return
    _tree.node_added.disconnect(_watch_book)
    _book = node
    _book.width_expansion_started.connect(_sample, CONNECT_ONE_SHOT)


func _sample(tween: Tween) -> void:
    _start_usec = Time.get_ticks_usec()
    _tween = tween
    if _ms < 0: return
    if not tween or tween.get_total_elapsed_time() != 0.:
        _issue = "The live Edit HUD width tween did not start at zero."
        return
    tween.pause()
    if _ms > 0 and not tween.custom_step(_ms / 1000.):
        _issue = "The requested phase is past the Edit HUD width tween."


func frame() -> Dictionary:
    if not _tree: return {}
    if _issue: return {"mode":"error", "reason":_issue}
    if not is_instance_valid(_book) or not _start_usec or (_ms < 0 and _tween and _tween.is_running()):
        return {"mode":"pending"}
    # The page entrance controls opacity and transforms the entire book.
    # Let it finish independently so these frames measure only the width tween.
    var entrance: Tween = _game.ui._window_entry
    if entrance and entrance.is_running(): return {"mode":"pending"}
    var elapsed := _tween.get_total_elapsed_time() if _tween else 0.
    if _ms < 0 and _book._expansion != 1.:
        return {"mode":"error", "reason":"Edit HUD did not reach its full width."}
    if _ms >= 0 and (_tween.is_running() or not is_equal_approx(elapsed, _ms / 1000.)):
        return {"mode":"error", "reason":"The Edit HUD width tween did not stay at its requested phase."}
    var sheet := _book.sheet
    var transform := sheet.get_viewport().get_final_transform() * sheet.get_global_transform_with_canvas()
    var rect := transform * Rect2(Vector2.ZERO, sheet.size)
    return {"mode":"settled" if _ms < 0 else "sampled", "animation":"menu_book_width", "page_entrance":"settled",
        "engine_elapsed_ms":elapsed * 1000., "elapsed_ms":null if _ms < 0 else _ms,
        "wall_elapsed_ms":(Time.get_ticks_usec() - _start_usec) / 1000., "expansion":_book._expansion,
        "pixel_rect":[rect.position.x,rect.position.y,rect.size.x,rect.size.y]}
