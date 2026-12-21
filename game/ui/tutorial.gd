extends Control
## Stable save IDs. The order of the tour can change independently of old saves,
## including islands that already finished (7) or never had a tutorial marker.
const U := preload("res://ui/paint.gd")
const Card := preload("res://ui/tutorial_card.gd")
const Windows := preload("res://ui/tutorial_windows.gd")
enum Step { WALK, ORBIT, ZOOM, POCKETS, PHONE, CORNERS, VISOR, DONE, BUILD, APPS, SETTINGS,
    BROWSER, CALCULATOR, TILED, NIRI, SWITCH, RETURN }
const WINDOWS := {Step.BROWSER:"browser", Step.CALCULATOR:"calculator", Step.TILED:"tiled",
    Step.NIRI:"niri", Step.SWITCH:"switch", Step.RETURN:"return"}
const LESSONS := [Step.WALK, Step.ORBIT, Step.ZOOM, Step.POCKETS, Step.PHONE,
    Step.BUILD, Step.CORNERS, Step.APPS, Step.BROWSER, Step.CALCULATOR, Step.TILED,
    Step.NIRI, Step.SWITCH, Step.RETURN, Step.SETTINGS, Step.VISOR]
const ACTIONS := {Step.POCKETS:"bag", Step.PHONE:"phone", Step.BUILD:"build",
    Step.CORNERS:"projects", Step.APPS:"app_library", Step.SETTINGS:"settings", Step.VISOR:"visor"}
const KEYS := {KEY_I:"bag", KEY_TAB:"phone", KEY_B:"build", KEY_M:"projects", KEY_V:"visor"}
const CLOSE := {"phone":"PhoneClose", "settings":"CloseOptions", "app_library":"CloseLibrary",
    "quick_find":"DismissPalette"}
const WALK_SPOTS := [Vector2(1.9,-1.5), Vector2(-1.9,-1.5), Vector2(2.9,.15),
    Vector2(0,-2.8), Vector2(-2.3,1.2), Vector2(1.2,1.6)]

var step := Step.DONE
var point := Vector2.INF
var _app
var _card := Card.new()
var _windows: Windows
var _start := Vector2.ZERO
var _orbit := 0.
var _pitch := 0.
var _zoom := 0.
var _visor := false
var _opened := false
var _age := 0.
var _look_again := 0.
var _ground := Vector2.INF
var _target: Control
var _outline := U.plate(&"tutorial.target_fill",U.R_GROUP,0,0,0,&"tutorial.target_border",U.SELECT)


func setup(app, first: int) -> void:
    _app = app
    name = "IslandTutorial"
    mouse_filter = MOUSE_FILTER_IGNORE
    U.fill(self)
    U.watch_draw(self)
    add_child(_card)
    _card.setup(_skip, _action, _skip_windows)
    if app.feeds.nested: _windows = Windows.new(app)
    app.screen_change.connect(_screen_changed)
    # Live apps belong to a session. A new launch needs a browser again.
    _enter(Step.BROWSER if first in WINDOWS else first)


func active() -> bool:
    return step != Step.DONE


func _available(lesson: int) -> bool:
    if lesson in WINDOWS: return _windows != null
    if lesson == Step.CORNERS: return _app.work_corners() != null
    if lesson == Step.VISOR: return _app.monitors.spatial_available()
    return true


func _command() -> String:
    if step == Step.APPS and not _app.feeds.nested: return "launcher"
    return ACTIONS.get(step,"")


func shortcuts(corner: String) -> Array:
    if corner != "top" or step not in [Step.POCKETS,Step.BUILD,Step.APPS,Step.VISOR]: return []
    return [_command()] if _available(step) else []


func _enter(next: int) -> void:
    step = next
    _age = 0.
    _opened = false
    _ground = Vector2.INF
    _target = null
    point = Vector2.INF
    _look_again = 0.
    _start = _app.db.player
    _orbit = _app.stage.orbit
    _pitch = _app.stage.pitch
    _zoom = _app.stage.zoom
    _visor = _app.monitors.wearing_visor()
    if not _available(step):
        _advance()
        return
    if step in WINDOWS: _windows.enter(WINDOWS[step])
    if active(): _explain()


func _advance() -> void:
    var index := LESSONS.find(step) + 1
    while index < LESSONS.size() and not _available(LESSONS[index]):
        index += 1
    if index == LESSONS.size():
        _finish()
        _app.toast("The island is yours. Replay the tour in Settings → Controls.","check")
        return
    _enter(LESSONS[index])
    _save_step()


func _save_step() -> void:
    _app.db.settings.tutorial_step = step
    _app.db.remember()
    _app.ui.reveal_hud()
    if _app.ui.shortcuts.actions: _app.ui.shortcuts.rebuild()


func _skip() -> void:
    if step in WINDOWS: _windows.leave()
    _finish()
    if _app.mode: _app.close_all()


func _skip_windows() -> void:
    _windows.leave()
    _enter(Step.SETTINGS)
    _save_step()


func _finish() -> void:
    step = Step.DONE
    hide()
    set_process(false)
    _save_step()
    if _app.feeds.nested: _app.monitors.workspace.refresh_dock()


func _action() -> void:
    if _app.mode:
        _app.close_all()
    elif step in WINDOWS:
        _windows.act()
    elif step in [Step.WALK,Step.ORBIT,Step.ZOOM,Step.VISOR]:
        _advance()
    else:
        _app.open(_command())


func _screen_changed(_previous: String, page: String) -> void:
    if not active(): return
    if page.is_empty() and _opened:
        _advance()
        return
    if page and (page == _command() or (step == Step.APPS and page == "quick_find")):
        _opened = true
    _target = null
    point = Vector2.INF
    _age = 0.
    _explain()


func _explain() -> void:
    var lessons := LESSONS.filter(_available)
    var title := ""
    var instruction := ""
    var button := "Next step"
    var key := ""
    var art := _command()
    var panel: bool = not _app.mode.is_empty()
    _card.skip_windows.visible = step in WINDOWS and step != Step.RETURN and not panel
    if not panel and step in WINDOWS:
        var item: Array = Windows.LESSONS[WINDOWS[step]]
        title = item[0]
        instruction = _windows.instructions()
        button = item[2]
        art = item[3]
        key = _windows.hint()
    elif panel:
        button = "Continue"
        key = "Esc"
        match _app.mode:
            "bag":
                title = "Carry items and files"
                instruction = "Your pockets hold furniture, photos and real files. Close Pockets to keep exploring."
            "phone":
                title = "Your island tools"
                instruction = "The Island tab holds Build, Camera and Travel. Close the phone to try building."
            "build":
                var outdoors: bool = _app.db.outdoors(_app.db.area)
                title = "Plant some flowers" if outdoors else "Place a plant"
                instruction = "Move the preview to an open spot and left-click once to place it. It stays on your island."
                button = "Leave Builder"
                art = "flowers" if outdoors else "floor_plant"
            "projects":
                title = "A desk for each project"
                instruction = "Each corner keeps its files and apps together. Close this window to find your apps."
            "app_library", "quick_find":
                title = "Your real apps"
                instruction = "Search here to open an app inside the game. Close All apps to try working in two windows." if _windows else "Search for an app or file. Press Esc to return to your island."
            "settings":
                title = "Make it yours"
                instruction = "Change the look, sound and controls here. Find Replay tutorial under Controls. Close Settings to continue."
            _:
                title = "Back to the tour"
                instruction = "Return to the island to pick up where you left off."
                button = "Return to island"
                key = ""
    else:
        match step:
            Step.WALK:
                title = "Welcome to Puffin Bay"
                instruction = "Left-click the golden pin to walk there. You can walk on any open ground."
                art = "walk"
            Step.ORBIT:
                title = "Turn the camera"
                instruction = "Hold the right mouse button, drag sideways, then release."
                var left: String = _app.ui.key_hint("orbit_left","Q")
                var right: String = _app.ui.key_hint("orbit_right","R")
                if left and right: instruction += " Or hold %s or %s." % [left,right]
                art = "orbit"
            Step.ZOOM:
                title = "Take a closer look"
                instruction = "Scroll the mouse wheel up or down over the island to zoom."
                art = "zoom"
            Step.POCKETS:
                title = "Look in your pockets"
                instruction = "Open the highlighted bag to see what you brought to the island."
                key = _app.ui.key_hint("bag","I")
                button = "Open Pockets"
            Step.PHONE:
                title = "Take out your phone"
                instruction = "Open the phone at the top left to find your island tools."
                key = _app.ui.key_hint("phone","Tab")
                button = "Open phone"
            Step.BUILD:
                title = "Build on your island"
                instruction = "Open Builder to try placing a plant. You can also build homes and furnish them."
                key = _app.ui.key_hint("build","B")
                button = "Open Builder"
            Step.CORNERS:
                title = "Meet your work corners"
                instruction = "Open the project at the top left to see how you can switch between workspaces."
                key = _app.ui.key_hint("projects","M")
                button = "Work corners"
                art = "work"
            Step.APPS:
                title = "Use your computer here"
                instruction = "Open All apps to see what’s installed on your computer. After the tour, click a desk to work there, too."
                button = "All apps"
                art = "all_apps"
                if _app.feeds.nested:
                    key = "Ctrl + Alt + A" if _app.monitors.workspace.keys.alternate() else _app.ui.key_hint("app_library","Super + Alt + Space")
                else:
                    instruction = "Open Launcher to find apps and files without leaving your island."
                    button = "Open Launcher"
                    art = "launcher"
            Step.SETTINGS:
                title = "Open Settings"
                instruction = "Press Esc on the island or click the gear to find your controls and preferences."
                key = "Esc"
                button = "Open Settings"
            Step.VISOR:
                title = "Try virtual screens"
                instruction = "Click the headset to see app windows around you, or finish the tour without wearing it."
                if _visor: instruction = "Click the headset to take it off, or finish the tour to keep wearing it."
                button = "Finish"
                key = _app.ui.key_hint("visor","V")
    var side: bool = panel and _app.mode != "build"
    var picture: Texture2D
    if art in ["flowers","floor_plant"]: picture = U.Art.icon(art)
    elif not side and art not in ["walk","orbit","zoom"]: picture = _app.ui.badge(art)
    _card.present(lessons.find(step)+1, lessons.size(), title, instruction, button, key, art, picture, side)


# The launcher layer is above the desktop. Let the card receive its own
# clicks and keyboard traversal before a hosted window grabs the event.
func gui_input_only(event: InputEvent) -> bool:
    if event is InputEventMouse and visible and _app.monitors.is_focused():
        return _card.get_global_rect().has_point(event.position) and not _app.monitors._held
    if not event is InputEventKey or event.keycode != KEY_TAB or _resting(): return false
    if event.alt_pressed or event.ctrl_pressed or event.meta_pressed: return false
    if event.shift_pressed or step != Step.PHONE: return true
    var bindings = _app.monitors.workspace.keys.bindings if _app.feeds.nested else null
    return bindings != null and bindings.lookup(event) != "phone"


# Intercept before the desktop and plugin dispatchers. Focused apps, system
# locking, text fields and Escape inside a panel retain their normal controls.
func blocks_shortcut(event: InputEvent) -> bool:
    if _resting(): return false
    if event is InputEventMouseButton:
        if not event.pressed: return false
        if step in WINDOWS and _app.monitors.is_focused(): return false
        if not _app.mode and _card._strip.visible and _card._strip.get_global_rect().has_point(event.position):
            if step == Step.WALK and event.button_index == MOUSE_BUTTON_LEFT and _ground.is_finite():
                _app.stage.footpath.go(_ground)
            if step == Step.ORBIT and event.button_index == MOUSE_BUTTON_RIGHT:
                _app.moving_view = true
                _app.view_start = event.position
                _app.drag_total = 0.
            if step == Step.ZOOM and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
                _app.stage.dolly(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
            return true
        if step == Step.WALK and event.button_index == MOUSE_BUTTON_LEFT and _over_pin(event.position):
            _app.stage.footpath.go(_ground)
            return true
        if _app.mode and _app.mode != "build": return false
        if event.button_index == MOUSE_BUTTON_RIGHT: return step != Step.ORBIT
        if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]: return step != Step.ZOOM
        return event.button_index != MOUSE_BUTTON_LEFT
    if not event is InputEventKey or not event.pressed: return false
    var code: int = event.keycode if event.keycode else event.physical_keycode
    var plain: bool = not event.get_modifiers_mask()
    var bindings = _app.monitors.workspace.keys.bindings if _app.feeds.nested else null
    var id: String = bindings.lookup(event) if bindings else (KEYS.get(code,"") if plain else "")
    if id == "lock": return false
    if step in WINDOWS and not _app.mode:
        if plain and code == KEY_ESCAPE:
            if step == Step.RETURN: _windows.leave()
            else: _skip_windows()
            return true
        if _windows.allows(event,id): return false
        if plain and code in [KEY_ENTER,KEY_KP_ENTER] and get_viewport().gui_get_focus_owner(): return false
        if _app.monitors.app_has_keyboard() and not event.meta_pressed and not event.alt_pressed and not event.ctrl_pressed:
            return false
        return true
    if plain and code in [KEY_ENTER,KEY_KP_ENTER] and get_viewport().gui_get_focus_owner(): return false
    if _app.mode:
        if plain and code == KEY_ESCAPE: return false
        if _app.mode == "build": return true
        var focus := get_viewport().gui_get_focus_owner()
        if focus is LineEdit or focus is TextEdit:
            return event.meta_pressed or event.alt_pressed or (event.ctrl_pressed and code not in [KEY_A,KEY_C,KEY_X,KEY_V,KEY_Z,KEY_Y])
        if id == _app.mode and id in ["bag","phone"]: return false
        return not plain or code not in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_ENTER,KEY_KP_ENTER]
    if plain and code == KEY_ESCAPE:
        if step == Step.SETTINGS: _app.open("settings")
        elif _app.stage.footpath.active: _app.stage.footpath.cancel()
        return true
    if step == Step.APPS and id == "all_apps": return false
    if step == Step.APPS and _windows and not bindings and not event.shift_pressed:
        if event.ctrl_pressed and event.alt_pressed and code == KEY_A: return false
        if event.meta_pressed and event.alt_pressed and code == KEY_SPACE: return false
    if id and id == _command(): return false
    return true


func _resting() -> bool:
    return ((_app.monitors.is_focused() and step not in WINDOWS) or _app.work_focus.active or _app.busy
        or _app.stage.flight.active or _app.carry.dragging or _app._choosing_file()
        or (_app.feeds.nested and _app.monitors.workspace.palette.visible))


func _process(delta: float) -> void:
    if not _available(step):
        _advance()
        return
    visible = not _resting()
    if not visible: return
    _age += delta
    point = Vector2.INF
    _target = null
    var stage = _app.stage
    if _app.mode:
        if CLOSE.has(_app.mode) or _app.mode in ["bag","projects"]:
            _target = _app.ui.overlay.find_child(CLOSE.get(_app.mode,"WindowClose"),true,false)
    elif step in WINDOWS:
        if step not in [Step.BROWSER,Step.RETURN] and not _app.monitors.is_focused():
            _skip_windows()
        elif _windows.complete(delta,_card):
            if step == Step.RETURN: _windows.leave()
            _advance()
    else:
        match step:
            Step.WALK:
                if _app.db.player.distance_to(_start) > .65 and not stage.footpath.active:
                    _advance()
                else: _walk_target(delta)
            Step.ORBIT:
                var turn := absf(angle_difference(_orbit,stage.orbit))
                var tilted := absf(stage.pitch-_pitch)
                var ready := turn >= .1 or tilted >= 4.
                _card.drag_hint(_app.moving_view, ready, get_local_mouse_position().x-_app.view_start.x)
                if ready and not _app.moving_view: _advance()
            Step.ZOOM:
                if not is_equal_approx(_zoom,stage.zoom): _advance()
            Step.PHONE: _target = _app.ui.phone_btn
            Step.CORNERS: _target = _app.ui.corner_btn
            Step.SETTINGS: _target = _app.ui.settings_btn
            Step.VISOR:
                if _app.monitors.wearing_visor() != _visor: _advance()
                else: _target = _app.ui.shortcuts.button_for("visor")
            _: _target = _app.ui.shortcuts.button_for(_command())
    if is_instance_valid(_target) and _target.is_visible_in_tree():
        point = _target.get_global_rect().get_center()
    queue_redraw()


func _walk_target(delta: float) -> void:
    var stage = _app.stage
    _look_again -= delta
    if _look_again <= 0.:
        _look_again = .32
        if not _ground.is_finite() or not _open_ground(_ground):
            _ground = Vector2.INF
            for offset: Vector2 in WALK_SPOTS:
                var candidate: Vector2 = _app.db.player + offset.rotated(-stage.yaw)
                if _open_ground(candidate):
                    _ground = candidate
                    break
            _card.walk_hint(_ground.is_finite())
    if _ground.is_finite():
        point = stage.camera.unproject_position(Vector3(_ground.x,stage.altitude(_ground),_ground.y))


func _open_ground(at: Vector2) -> bool:
    var stage = _app.stage
    if _app.db.outdoors(_app.db.area) and not stage.bay.can_walk(at): return false
    var world := Vector3(at.x,stage.altitude(at),at.y)
    var camera: Camera3D = stage.camera
    if camera.is_position_behind(world): return false
    var pixel := camera.unproject_position(world)
    var bounds := Rect2(Vector2.ZERO,size).grow(-U.px(U.TILE_SM))
    return bounds.has_point(pixel) and pixel.y>U.px(U.TILE_LG) and not _card.get_rect().grow(U.px(U.HERO)).has_point(pixel) \
        and not stage.pick(pixel) and _app.db.native.can_stand(_app.db.area,at,stage.RADIUS)


func _over_pin(at: Vector2) -> bool:
    if not _ground.is_finite() or not point.is_finite(): return false
    return Rect2(point-Vector2(45,132),Vector2(90,155)).has_point(at) or (at-point).length()<58.


func _draw() -> void:
    if not active() or not point.is_finite(): return
    var pulse := 0.5 if U.reduced_motion else .5 + sin(_age*4.)*.5
    if is_instance_valid(_target):
        var rect := _target.get_global_rect()
        var margin := U.px(U.SM) + pulse * U.px(U.XS)
        draw_style_box(_outline,rect.grow(margin))
        var side := Vector2.LEFT if point.x > size.x*.5 else Vector2.RIGHT
        if _app.mode: side = Vector2.RIGHT
        var offset := side * (rect.size.x*.5 + margin + U.px(U.XXL) + pulse*U.px(U.SM))
        draw_set_transform(point+offset,(-side).angle())
        draw_texture_rect(_card.artwork.arrow,Rect2(-22,-20,44,40),false)
    elif step == Step.WALK:
        var at: Vector2 = _app.db.player
        var feet: Vector2 = _app.stage.camera.unproject_position(Vector3(at.x,_app.stage.altitude(at),at.y))
        _card.artwork.marker(self,feet,point,pulse,_over_pin(get_local_mouse_position()),_app.stage.footpath.active)
