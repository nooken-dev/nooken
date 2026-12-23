extends Node
## Puts an existing compositor texture on a physical TV for this play session.
const U := preload("res://ui/paint.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const IDLE := preload("res://features/cinema/cove.png")

var _app
var _shares := {}
var _preview: TextureRect


func setup(app) -> void:
    _app = app
    _app.pages.conference_tv = _show_tv
    _app.pages.conference_tv_sources = _show_sources
    _app.stage.area_changed.connect(func(_previous, _current): stop_all())
    set_process(false)


func projecting() -> bool:
    return not _shares.is_empty()


func _placed(id: String) -> bool:
    var item: Dictionary = _app.db.objects.get(id, {})
    return item.get("kind") == "meeting_tv" and not item.get("holder") \
        and not item.get("packed", false) and is_instance_valid(_app.stage.nodes.get(id))


func _window(slot: int) -> Dictionary:
    if not _app.feeds.nested or not _app.feeds.running or not _app.monitors.assigned(slot): return {}
    var info: Dictionary = _app.feeds.info(slot)
    if info.get("state") != "live" or info.get("minimized", false) or not info.get("token"): return {}
    return info


func _show_tv(params: Dictionary) -> void:
    var id: String = params.get("id", "")
    if not _placed(id):
        _app.back()
        return
    var body: VBoxContainer = _app.ui.window(_app.db.title(id), U.px(U.BOOK_WIDTH), U.px(U.BOOK_HEIGHT))
    var sharing := _shares.has(id)
    var hint := L10n.text("Choose an open app window to show on this TV.")
    if sharing:
        hint = L10n.text("Sharing %s") % _shares[id].label
    elif not _app.feeds.nested or not _app.feeds.running:
        hint = L10n.text("Open apps in the Linux player to share their windows on this TV.")
    U.wrap(U.txt(body, hint, U.SMALL, U.SOFT)).name = "ConferenceTvStatus"
    var screen := U.sheet(body, &"media.video_backdrop", U.R_CONTROL, U.SNUG, U.SNUG)
    U.stretch(screen, true)
    _preview = U.texture(screen, _app.stage.screen_source.get(id, IDLE), U.BADGE)
    U.stretch(_preview, true)
    _preview.name = "ConferenceTvPreview"
    var actions := U.row(body, U.SM)
    var share := U.button(actions, L10n.text("Share screen"),
        _app.open.bind("conference_tv_sources", {"id":id}), U.ACTIVE, U.ACTIVE_INK, "desktop", U.TOOL)
    share.name = "ConferenceTvShare"
    share.disabled = not _app.feeds.nested or not _app.feeds.running
    if sharing:
        U.button(actions, L10n.text("Stop sharing"), _stop.bind(id), U.FACE, U.INK,
            "stop", U.TOOL).name = "ConferenceTvStop"


func _show_sources(params: Dictionary) -> void:
    var id: String = params.get("id", "")
    if not _placed(id):
        _app.close_all()
        return
    var body: VBoxContainer = _app.ui.window(L10n.text("Share screen"), U.px(U.BOOK_WIDTH),
        U.px(U.BOOK_HEIGHT), _app.db.title(id))
    U.wrap(U.txt(body, L10n.text("Choose a window. Anyone looking at this TV can see it."), U.SMALL, U.SOFT))
    var list := U.col(U.scroll(body), U.SM)
    U.stretch(list)
    var slots: Array = _app.feeds.clients.keys()
    slots.sort()
    for slot: int in slots:
        var info := _window(slot)
        if info.is_empty() or not _app.feeds.texture(slot): continue
        var label := L10n.text("%s · Screen %d") % [Apps.name_of(info), slot + 1]
        var button := U.button(list, label, _share.bind(id, slot, info.token, label), U.FACE, U.INK,
            "desktop", U.ACTION)
        U.stretch(button)
        button.name = "ConferenceTvSource%d" % slot
    if list.get_child_count() == 0:
        U.wrap(U.txt(list, L10n.text("Open an app on this workspace to share it here."), U.SMALL, U.SOFT)).name = "ConferenceTvEmpty"


func _share(id: String, slot: int, token: String, label: String) -> void:
    var frame: Texture2D = _app.feeds.texture(slot)
    if not _placed(id) or _window(slot).get("token") != token or not frame:
        _app.toast(L10n.text("That window is no longer available."), "help")
        _app.redraw()
        return
    _shares[id] = {"slot":slot, "token":token, "label":label}
    _app.stage.set_screen(id, null if _app.work_focus.active else frame)
    set_process(true)
    _app.back()


func _stop(id: String) -> void:
    if not _shares.erase(id): return
    _app.stage.set_screen(id, null)
    set_process(projecting())
    if _app.mode == "conference_tv" and _app.args.get("id") == id:
        _app.redraw()


func stop_all() -> void:
    for id: String in _shares:
        _app.stage.set_screen(id, null)
    _shares.clear()
    set_process(false)


func _process(_delta: float) -> void:
    for id: String in _shares.keys():
        var share: Dictionary = _shares[id]
        if not _placed(id) or _window(share.slot).get("token") != share.token:
            _stop(id)
            continue
        # The compositor updates the texture in place. Swap the material input
        # only when the window resizes or the island goes into Work Focus.
        var frame: Texture2D = null if _app.work_focus.active else _app.feeds.texture(share.slot)
        if _app.stage.screen_source.get(id) == frame: continue
        _app.stage.set_screen(id, frame)
        if _app.mode == "conference_tv" and _app.args.get("id") == id and is_instance_valid(_preview):
            _preview.texture = frame if frame else IDLE
