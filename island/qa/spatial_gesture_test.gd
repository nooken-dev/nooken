extends SceneTree
## Independent of Windows, captured application state, or the world save.
const Gesture = preload("res://desktop/spatial_gesture.gd")

class Desk extends Node3D:
    enum Mode { WALK, EDIT }
    var mode := Mode.WALK
    var workspace = null
    var app = self
    var stage = self
    var footpath = self
    var velocity := Vector2.ONE
    var screens := {}
    var selected := -1
    var focus := -1
    var picker := -1
    var cancelled := 0

    func cancel(): cancelled += 1
    func focus_screen(id: int): focus = id
    func pick_window(id: int): picker = id

class Monitor extends Node3D:
    const RIM := .069
    var aperture := Vector2(3.2, 1.8)
    var placed := false

var desk := Desk.new()
var gesture := Gesture.new()
var screen := Monitor.new()
var camera := Camera3D.new()
var checks := 0
var failed := 0

func _initialize() -> void:
    call_deferred("run")

func check(ok: bool, words: String) -> void:
    checks += 1
    if not ok:
        failed += 1
        printerr("FAIL ", words)
    else:
        print("PASS ", words)

func click(at: Vector2, down := true, button := MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
    var event := InputEventMouseButton.new()
    event.position = at
    event.pressed = down
    event.button_index = button
    return event

func drag(at: Vector2, shift := false) -> void:
    var event := InputEventMouseMotion.new()
    event.position = at
    event.shift_pressed = shift
    gesture.handle(event, {})

func point(xy := Vector2.ZERO) -> Vector2:
    return camera.unproject_position(screen.to_global(Vector3(xy.x, xy.y, 0.)))

func press(at: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
    var origin := camera.project_ray_origin(at)
    var plane := Plane(screen.global_basis.z.normalized(), screen.global_position)
    var p: Vector3 = plane.intersects_ray(origin, camera.project_ray_normal(at))
    gesture.handle(click(at, true, button), {"id": 3, "distance": origin.distance_to(p)})

func run() -> void:
    root.size = Vector2i(1600, 960)
    root.add_child(desk)
    desk.add_child(camera)
    camera.fov = 39.8
    camera.position = Vector3(0., 6.73, 8.52)
    camera.look_at(Vector3(0., 1.21, -.67))
    camera.make_current()
    desk.add_child(screen)
    desk.screens[3] = screen
    screen.position = Vector3(.2, 2.6, -1.5)
    screen.rotation = Vector3(-.25, .4, .19)
    desk.add_child(gesture)
    gesture.setup(desk)
    await process_frame
    var start := screen.global_transform
    var center := point()
    check(not gesture.handle(click(center), {}), "A miss leaves walking input alone")
    gesture.hover({"id": 3}, center)
    await process_frame
    check(gesture.visible and gesture._points.size()==4, "Four handles on the hovered plane")
    press(center)
    check(gesture.busy() and desk.focus == -1 and desk.cancelled == 1 and desk.velocity == Vector2.ZERO, "Press stops walking without opening an app")
    drag(center + Vector2.ONE)
    gesture.handle(click(center + Vector2.ONE, false), {})
    check(desk.focus == 3 and not gesture.busy() and screen.global_transform.is_equal_approx(start), "A short tap opens the flat view without moving")
    desk.focus = -1
    press(center, MOUSE_BUTTON_RIGHT)
    gesture.handle(click(center, false, MOUSE_BUTTON_RIGHT), {})
    check(desk.picker == 3, "Right click opens the window chooser")
    check(not screen.placed, "Opening a view or picker leaves automatic sizing available")
    desk.picker = -1

    var anchor := Vector2(.71, -.26)
    var at := point(anchor)
    var moved := at + Vector2(85, 58)
    press(at)
    drag(moved)
    check(point(anchor).distance_to(moved) < .01, "Dragging follows the originally grabbed pixel on a tilted monitor")
    var depth := -camera.to_local(screen.global_position).z
    gesture.handle(click(moved, true, MOUSE_BUTTON_WHEEL_UP), {})
    check(-camera.to_local(screen.global_position).z < depth and point(anchor).distance_to(moved) < .01, "Wheel brings the panel toward the camera along the pointer ray")
    gesture.handle(click(moved, false), {})
    var placed := screen.global_transform
    check(screen.placed, "A completed gesture marks the screen as manually placed")
    check(not gesture.busy() and desk.focus == -1 and desk.selected == 3 and not placed.is_equal_approx(start), "A drag stays placed and sends no app click")
    press(point())
    drag(point() + Vector2(73, 4))
    var esc := InputEventKey.new()
    esc.pressed = true
    esc.keycode = KEY_ESCAPE
    gesture.handle(esc, {})
    check(placed.is_equal_approx(screen.global_transform) and not gesture.busy(), "Escape restores the complete previous pose")

    var ext := screen.aperture * .5 + Vector2.ONE * Monitor.RIM * .6
    for axis: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(1, 0), Vector2(0, -1)]:
        screen.global_transform = placed
        var pivot := point(-ext * axis)
        var handle := point(ext * axis)
        press(handle)
        var target := point(ext * axis * 1.5)
        drag(target)
        gesture.handle(click(target, false), {})
        check(absf(screen.scale.x - 1.25) < .001 and point(-ext * axis).distance_to(pivot) < .01, "Resize %s keeps its opposite point fixed" % axis)
    screen.global_transform = start
    press(point(), MOUSE_BUTTON_RIGHT)
    var end := point() + Vector2(36, -25)
    drag(end)
    gesture.handle(click(end, false, MOUSE_BUTTON_RIGHT), {})
    check(not screen.global_basis.is_equal_approx(start.basis) and desk.picker == -1, "Right drag turns the screen without opening the picker")
    var rotated := screen.global_transform
    press(point(), MOUSE_BUTTON_RIGHT)
    var roll_end := point() + Vector2(60, 0)
    drag(roll_end, true)
    var rolled := screen.global_transform
    check(not rotated.basis.is_equal_approx(screen.global_basis), "Shift and right drag roll")
    gesture.handle(click(roll_end, false, MOUSE_BUTTON_RIGHT), {})
    check(rolled.is_equal_approx(screen.global_transform), "Releasing Shift before the button keeps the visible roll")
    press(point())
    drag(point() + Vector2(14, 5))
    gesture.clear()
    check(not gesture.visible and rolled.is_equal_approx(screen.global_transform), "Blur clears hints and cancels the gesture")
    press(point())
    desk.screens.erase(3)
    drag(point() + Vector2(44, -10))
    check(not gesture.busy(), "Removal during a drag safely releases pointer capture")
    print("QA checks ", checks, " failures ", failed)
    desk.queue_free()
    await process_frame
    quit(1 if failed else 0)
