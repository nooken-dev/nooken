extends SceneTree
## Independent of Windows, captured application state, or the world save.
const Gesture = preload("res://desktop/spatial_gesture.gd")
const Surface = preload("res://desktop/monitor_surface.gd")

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
    func open_panel(id: int): focus = id
    func pick_window(id: int): picker = id

var desk := Desk.new()
var gesture := Gesture.new()
var screen := Surface.new()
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
    screen.setup(3, "island", func(_info): return null)
    var image := GradientTexture2D.new()
    image.gradient = Gradient.new()
    image.width = 320
    image.height = 180
    screen.present({"state":"live", "width":image.width, "height":image.height}, image)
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

    var rim := Vector2.ONE * Surface.RIM
    var ext := screen.aperture * .5 + rim * .6
    for axis: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1),
            Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
        screen.global_transform = placed
        screen.set_frame(Vector2.ZERO)
        var pivot := point(-ext * axis)
        var handle := point(ext * axis)
        var delta := Vector2(.42, -.28) * axis + Vector2(.24, .34) * (Vector2.ONE - axis.abs())
        var target := point(ext * axis + delta)
        var expected := screen.aperture + delta * axis
        press(handle)
        drag(target)
        gesture.handle(click(target, false), {})
        var next_extent := screen.aperture * .5 + rim * .6
        check(screen.aperture.is_equal_approx(expected) and point(-next_extent * axis).distance_to(pivot) < .01,
            "Resize %s changes the grabbed axes and holds the opposite side" % axis)
    var custom := screen.frame
    var size: Vector3 = screen.shell.get_aabb().size
    check(screen.content == custom and screen.panel.mesh.size == custom
        and Vector2(size.x, size.y).is_equal_approx(custom + rim * 2.),
        "The resized case and live quad use the same aperture")
    var sample := point(custom * Vector2(.31, .27))
    var ray := screen.ray(camera.project_ray_origin(sample), camera.project_ray_normal(sample))
    check(ray.get("pixel") == Vector2i(259, 41), "The full image maps to the resized frame's pointer coordinates")
    var resized_pose := screen.global_transform
    var handle := point(Vector2(custom.x * .5, 0.))
    press(handle)
    drag(point(Vector2(custom.x * .5 - .4, .12)))
    check(screen.aperture.x < custom.x, "The preview changes shape again")
    gesture.handle(esc, {})
    check(screen.global_transform.is_equal_approx(resized_pose) and screen.frame == custom and screen.content == custom,
        "Escape restores the previously resized frame and pose")
    screen.set_frame(Vector2.ZERO)
    # Start from a rolled legacy pose and an elevated camera. Neither the
    # old bank nor the camera's pitch should leak into a horizontal turn.
    screen.global_transform = start
    var origin := point()
    press(origin, MOUSE_BUTTON_RIGHT)
    var end := origin + Vector2(100, -125)
    drag(end)
    var initial := start.basis.orthonormalized().get_euler()
    var turned := screen.global_basis.orthonormalized().get_euler()
    check(is_equal_approx(turned.y,initial.y + deg_to_rad(30.)) and is_equal_approx(turned.x,initial.x)
        and is_zero_approx(turned.z), "A diagonal right drag turns about world up, keeping tilt and eliminating roll")
    var rotated := screen.global_transform
    drag(end + Vector2(65,0),true)
    check(rotated.is_equal_approx(screen.global_transform),"Holding Shift mid-turn ignores sideways motion without jumping")
    drag(end + Vector2(100,345),true)
    var tilted := screen.global_basis.orthonormalized().get_euler()
    check(is_equal_approx(tilted.x,deg_to_rad(20.)) and is_equal_approx(tilted.y,turned.y)
        and is_zero_approx(tilted.z), "Shift tilts down by at most 20 degrees and preserves heading")
    drag(end + Vector2(100,337),true)
    check(is_equal_approx(screen.rotation.x,deg_to_rad(19.)),"Reversing off the tilt limit responds immediately")
    drag(end + Vector2(70,-140),true)
    var limited := screen.global_transform
    check(is_equal_approx(screen.rotation.x,deg_to_rad(-20.)) and is_zero_approx(screen.rotation.z),
        "The upward stop also stays level")
    gesture.handle(click(end + Vector2(70,-140), false, MOUSE_BUTTON_RIGHT), {})
    check(limited.is_equal_approx(screen.global_transform) and desk.picker == -1, "Releasing Shift before the button keeps the visible tilt")
    check(screen.global_position.is_equal_approx(start.origin) and screen.scale.is_equal_approx(start.basis.get_scale()),
        "Rotation leaves the center and scale alone")
    for i in 2:
        var at_turn := point()
        press(at_turn,MOUSE_BUTTON_RIGHT)
        for step in range(1,13):drag(at_turn + Vector2(step*50,20))
        gesture.handle(click(at_turn + Vector2(600,20),false,MOUSE_BUTTON_RIGHT),{})
        if not i:check(screen.global_basis.x.dot(limited.basis.x)<0., "Yaw can turn past the edge to the back")
    check(limited.is_equal_approx(screen.global_transform),"A full horizontal turn returns to the same pose")
    press(point(), MOUSE_BUTTON_RIGHT)
    drag(point()+Vector2(80,100))
    gesture.handle(esc,{})
    check(limited.is_equal_approx(screen.global_transform), "Esc cancels a rotation")
    press(point())
    drag(point() + Vector2(14, 5))
    gesture.clear()
    check(not gesture.visible and limited.is_equal_approx(screen.global_transform), "Blur clears hints and cancels the gesture")
    press(point())
    desk.screens.erase(3)
    drag(point() + Vector2(44, -10))
    check(not gesture.busy(), "Removal during a drag safely releases pointer capture")
    print("QA checks ", checks, " failures ", failed)
    desk.queue_free()
    await process_frame
    quit(1 if failed else 0)
