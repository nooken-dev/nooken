extends Node
## Mac apps open on the game’s virtual display by default. The picker
## can switch back to the host desktop without recreating the island.
const U = preload("res://ui/paint.gd")
var desk
var projecting := true
var placement := 0
var _placements: HBoxContainer
var _next := 0

func setup(monitors):
    desk = monitors
    projecting = "--native-desktop" not in OS.get_cmdline_user_args()
    if desk.app.qa_path.is_empty(): desk.feeds._call("virtual_intro")
    desk.mode_changed.connect(sync)
    desk.app.windows.fullscreen_settled.connect(sync)
    sync()

func _process(_dt):
    if Time.get_ticks_msec() >= _next: sync()

func sync():
    _next = Time.get_ticks_msec() + 160
    if not desk.feeds.running: return
    var state := -1
    if desk.app.windows.is_fullscreen():
        state = 1 if projecting or desk.is_focused() or desk.app.mode else 0
    var result: Dictionary = desk.feeds._call("native_sync",state)
    if result.get("picker",false):
        get_window().grab_focus()
        desk.app.open_desktop.call_deferred()
    if result.get("message",""): desk.app.toast(result.message,"computer")

func switch_picker():
    projecting = not projecting
    if not projecting:
        for id in desk.feeds.clients.keys():
            desk.feeds.release(id)
    desk.pick_window(desk.selected)

func request(kind: String, url: String) -> String:
    if kind in ["claude","claude_resume"]:
        return JSON.stringify({"kind":"claude","folder":desk.app.db.project().path,"resume":kind=="claude_resume"})
    return JSON.stringify({"kind":kind,"url":url}) if url else kind

func open(kind: String, url := ""):
    var reply: Dictionary = desk.feeds._call("native_open",placement,request(kind,url))
    if not reply.get("started",false):
        var error: String = reply.get("error",L10n.text("Could not open this Mac app."))
        if desk.is_focused(): desk.controls.warning(error)
        else: desk.app.toast(error,"computer")
        return
    desk.leave()

func layout_buttons(page: Control):
    placement = 0
    _placements = U.row(page,U.XS)
    var labels := ["Keep","Left","Center","Right","Fill"]
    var tips := [L10n.text("Keep the app’s position"),L10n.text("Left half"),L10n.text("Center on this display"),L10n.text("Right half"),L10n.text("Fill the work area")]
    for i in labels.size():
        var button := U.button(_placements,labels[i],_place.bind(i),U.FOG,U.PINE,"",U.COMPACT,U.SNUG)
        button.tooltip_text = tips[i]
        button.name = "Place"+labels[i]
        U.stretch(button)
    _place(0)

func _place(index: int):
    placement = index
    for i in _placements.get_child_count():
        var button: Button = _placements.get_child(i)
        button.text = ("✓ " if i == index else "") + button.name.trim_prefix("Place")

func windows(access: Button) -> Array:
    var reply: Dictionary = desk.feeds._call("native_list")
    desk.feeds.last_problem = reply.get("error","")
    var allowed := bool(reply.get("control",false))
    access.visible = not allowed
    access.text = L10n.text("Allow layout")
    access.tooltip_text = L10n.text("Optional. Allow Accessibility to choose individual windows and arrange them.")
    _placements.visible = allowed
    if not allowed: placement = 0
    if reply.has("error"): desk.controls.warning(reply.error)
    return reply.get("windows",[])
