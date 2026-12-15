extends SceneTree
## Run with --headless --path island --script res://qa/desktop_geometry_test.gd
## No extension, Windows enumeration, synthetic OS input or island profile.
const Monitors = preload("res://desktop/monitors.gd")
var checks := 0
var failed := 0

class Island extends Node:
    signal screen_change(before: String, after: String)
    var play := Control.new()
    var ui = self
    var carry = self
    var stage = self
    var footpath = self
    var db := {"area":"island"}
    var light := {"env":Environment.new()}
    var player := Node3D.new()
    var camera := Camera3D.new()
    var boxes := {}
    var velocity := Vector2.ZERO
    var yaw := .0
    var mode := ""
    var moving_view := false
    var interest := ""
    var first_input := false
    var source := ""
    var desktop
    var blocker := ""

    func _ready() -> void:
        add_child(camera)
        add_child(player)
        add_child(play)
        camera.fov = 39.8
        camera.position = Vector3(0., 6.73, 8.52)
        camera.look_at(Vector3(0., 1.21, -.67))
        camera.make_current()

    func cancel(): pass
    func pick(_point): return blocker
    func blocks_pointer(): return false

    func _input(event: InputEvent) -> void:
        if desktop and desktop.handle(event):
            get_viewport().set_input_as_handled()

class Sources extends RefCounted:
    var entries := [
        {"token":"wide", "title":"Sunset", "exe":"example.exe", "pid":11, "width":2400, "height":600, "minimized":false},
        {"token":"tall", "title":"Morning", "exe":"second.exe", "pid":12, "width":360, "height":1080, "minimized":false},
    ]
    var streams := {}
    var surfaces := {}
    var events := []
    var active := -1
    var opened := ""

    func windows(): return entries.duplicate(true)
    func info(id): return streams.get(id, {})
    func texture(id): return surfaces.get(id)
    func launch(kind):
        opened = kind
        return {"started":true}
    func focus(id):
        active = id
        return true
    func blur(): active = -1
    func release(id):
        streams.erase(id)
        surfaces.erase(id)
    func bind_window(id, token):
        for entry in entries:
            if entry.token == token:
                streams[id] = entry.duplicate()
                streams[id].state = "live"
                var tex := GradientTexture2D.new()
                tex.gradient = Gradient.new()
                tex.width = entry.width
                tex.height = entry.height
                surfaces[id] = tex
                return {}
        return {"error":"Window gone."}
    func key(id, event):
        events.append([id, event.keycode, event.pressed])
        return true
    func pointer(id, event, pixel):
        events.append([id, event, pixel])
        return true
    func show_on_desktop(_id): return {}

var game := Island.new()
var sources := Sources.new()
var desk := Monitors.new()

func _initialize():
    call_deferred("run")

func check(ok: bool, label: String):
    checks += 1
    if not ok:
        failed += 1
        printerr("FAIL ", label)
    else:
        print("PASS ", label)

func boot():
    root.add_child(game)
    game.add_child(desk)
    game.desktop = desk
    desk.setup(game, sources)
    await process_frame
    await process_frame

func point(id: int, uv := Vector2(.5, .5)) -> Vector2:
    var screen := desk.screens[id]
    var at := screen.content * (uv - Vector2(.5, .5))
    return root.get_camera_3d().unproject_position(screen.to_global(Vector3(at.x, -at.y, 0.)))

func button(at: Vector2, down: bool, index := MOUSE_BUTTON_LEFT, shift := false) -> InputEventMouseButton:
    var event := InputEventMouseButton.new()
    event.button_index = index
    event.position = at
    event.global_position = at
    event.pressed = down
    event.shift_pressed = shift
    return event

func motion(at: Vector2) -> InputEventMouseMotion:
    var event := InputEventMouseMotion.new()
    event.position = at
    event.global_position = at
    return event

func tap(control: Control):
    var at := control.get_global_rect().get_center()
    root.push_input(motion(at), true)
    await process_frame
    root.push_input(button(at, true), true)
    root.push_input(button(at, false), true)
    await process_frame
    await process_frame

func key(code: Key) -> InputEventKey:
    var event := InputEventKey.new()
    event.pressed = true
    event.keycode = code
    return event

func settled():
    await create_timer(.31).timeout
    await process_frame

func run():
    # The dummy display starts at 64 x 64, regardless of project overrides.
    root.size = Vector2i(1600, 960)
    await boot()
    var initial := game.camera.global_transform
    desk.open_desktop()
    await settled()
    var ui := desk.controls
    check(desk.screens.size() == 3 and desk.selected == 0 and ui.search != null, "Three screens and an empty first slot")
    check(not game.play.visible and desk.is_focused() and desk.lens.current, "Picker takes over player controls")
    check(root.get_visible_rect().encloses(ui.root.get_child(0).get_global_rect()), "Picker fits the expanded canvas")
    await tap(ui.root.find_child("LaunchNotepad", true, false))
    check(sources.opened == "notepad" and sources.streams.is_empty(), "Launching is independent of selecting a window")
    ui.search.text = "morning"
    ui.refresh(true)
    check(ui.list.get_child_count() == 1, "Search filters by window title")
    ui.search.clear()
    ui.refresh(true)
    for i in 12:
        var extra: Dictionary = sources.entries[0].duplicate()
        extra.token = "extra%d" % i
        sources.entries.append(extra)
    ui.refresh()
    await process_frame
    await process_frame
    ui.scroll.scroll_vertical = 108
    sources.entries[0].title = "Another sunset"
    ui.refresh()
    await process_frame
    await process_frame
    check(ui.list.get_child(0).get_meta("window_token").begins_with("extra"), "New windows appear first after launch")
    var changed := false
    for row in ui.list.get_children():
        if row.get_meta("window_token") == "wide":
            changed = row.tooltip_text == "Another sunset"
    check(changed, "Refresh detects title changes by identity")
    check(ui.scroll.scroll_vertical == 108, "Refresh preserves the scroll position")
    sources.entries.resize(2)
    ui.refresh(true)
    await process_frame
    await process_frame
    await tap(ui.list.get_child(0))
    await settled()
    check(sources.active == 0 and desk.mode == desk.Mode.USE, "Choosing a row binds and focuses its screen")
    if sources.active != 0:
        desk.bind_window(0, "wide")
        await settled()
    var middle := point(0)
    var hit := desk.ray_at(middle)
    check(not hit.is_empty() and hit.pixel.distance_to(Vector2i(1200, 300)) <= 1.5, "Focused center maps to the source center")
    hit = desk.ray_at(point(0, Vector2(.5, -.1)))
    check(not hit.is_empty() and hit.pixel == Vector2i(-1, -1), "Letterbox has no input pixel")
    desk.handle(button(point(0, Vector2(.5, -.1)), true))
    check(sources.events.is_empty(), "A click on a bar is never sent")
    desk.handle(button(middle, true))
    desk.handle(motion(Vector2(-100, -100)))
    desk.handle(button(Vector2(-100, -100), false))
    check(sources.events.size() == 3 and sources.events.back()[2] == Vector2i.ZERO and desk._held == 0, "Drag release outside the client goes to its original screen")
    desk.handle(button(middle, true, MOUSE_BUTTON_WHEEL_DOWN))
    check(sources.events.back()[1] is InputEventMouseButton and sources.events.back()[1].button_index == MOUSE_BUTTON_WHEEL_DOWN, "Scroll routed to selected window")
    desk.handle(key(KEY_W))
    check(sources.events.back()[1] == KEY_W, "Walking key forwarded during focus")
    desk.handle(button(middle, true))
    root.focus_exited.emit()
    var n := sources.events.size()
    desk.handle(key(KEY_A))
    check(sources.active == -1 and desk._held == 0 and sources.events.size() == n, "Focus loss stops forwarding and clears drag")
    desk.handle(button(middle, true))
    desk.handle(button(middle, false))
    check(sources.active == 0 and sources.events.size() == n + 2, "Click restores input after blur")
    desk.handle(key(KEY_ESCAPE))
    check(game.camera.current and game.play.visible and game.camera.global_transform.is_equal_approx(initial) and not desk.is_focused(), "Esc restores the original camera and HUD")
    check(sources.streams.size() == 1 and sources.active == -1, "Returning to the island keeps the monitor live")
    desk.pick_window(1)
    await settled()
    root.push_input(key(KEY_DOWN), true)
    check(ui._cursor == "tall", "Arrow navigation skips occupied windows")
    root.push_input(key(KEY_ENTER), true)
    await settled()
    check(sources.active == 1 and sources.info(1).token == "tall", "Enter binds the highlighted row")
    if sources.active != 1:
        desk.bind_window(1, "tall")
        await settled()
    n = sources.events.size()
    var enter_up := key(KEY_ENTER)
    enter_up.pressed = false
    root.push_input(enter_up, true)
    check(sources.events.size() == n, "Picker keystroke release stays out of the native app")
    check(desk.ray_at(point(1, Vector2(-.15, .5))).get("pixel") == Vector2i(-1, -1), "Pillarbox has no input pixel")
    desk.handle(button(Vector2(4, 4), true))
    check(not desk.is_focused() and sources.streams.size() == 2, "Outside click restores control without stopping captures")
    desk.screens[0].scale = Vector3.ONE * .76
    desk.screens[0].rotation = Vector3(-.35, .42, .19)
    var ok := true
    for y in 7:
        for x in 11:
            var uv := Vector2((x + .37) / 11., (y + .81) / 7.)
            var expected := Vector2i(uv * Vector2(desk.screens[0].pixels))
            var work := desk.ray_at(point(0, uv))
            if work.get("id", -1) != 0 or work.pixel.distance_to(expected) > 1.5:
                ok = false
    check(ok, "77 angled samples invert rotation, roll, scale, perspective and origin")
    game.blocker = "wall"
    game.boxes.wall = {"inv":Transform3D.IDENTITY, "box":AABB(Vector3(-1, 0, 1), Vector3(2, 8, 1))}
    check(desk.ray_at(point(0)).is_empty(), "An occluding prop receives the game click")
    game.blocker = ""
    var screen := desk.screens[0]
    check(screen.ray(screen.to_global(Vector3.FORWARD), screen.global_basis.z).is_empty(), "Back surfaces cannot receive app input")
    n = sources.events.size()
    desk.handle(button(point(0), true))
    desk.handle(button(point(0), false))
    check(desk.mode == desk.Mode.USE and sources.events.size() == n, "Walking click focuses without clicking a native control")
    desk.handle(button(point(0), true))
    desk.handle(button(point(0), false))
    check(sources.events.size() == n + 2 and sources.events.back()[0] == 0, "Immediate second click reaches the visible app")
    await settled()
    check(desk.lens.ready_for_input(), "Zoom resumes when a click finishes")
    desk.pick_window(1)
    check(ui.list.get_child(0).disabled and not ui.list.get_child(1).disabled, "Windows bound elsewhere are marked and unavailable")
    var rejected := desk.bind_window(1, "unknown")
    check(rejected.has("error") and sources.info(1).token == "tall", "Unavailable replacement leaves the previous binding intact")
    sources.streams[0].state = "starting"
    desk.focus_screen(0)
    check(sources.active == -1, "Capture startup waits for pixels before requesting input")
    sources.streams[0].state = "live"
    await process_frame
    await process_frame
    check(sources.active == 0, "First live frame activates keyboard routing")
    sources.active = -1
    await process_frame
    await process_frame
    check(not desk._keyboard, "External focus changes are observed")
    await settled()
    sources.streams[0].width = 900
    sources.streams[0].height = 900
    await process_frame
    await process_frame
    check(desk.ray_at(point(0, Vector2(.601, .801))).get("pixel") == Vector2i(540, 720), "Resized window updates aspect and pixel mapping")
    sources.streams[0].width = 1260
    sources.streams[0].height = 756
    await process_frame
    await process_frame
    var scale := Vector2(root.size) / root.get_visible_rect().size
    var top_left := point(0, Vector2.ZERO) * scale
    var span := point(0, Vector2.ONE) * scale - top_left
    check(span.distance_to(Vector2(1260, 756)) < .05 and top_left.distance_to(top_left.round()) < .05, "Near-native image edges snap to physical pixels")
    var former := root.size
    root.size = Vector2i(1000, 654)
    await process_frame
    await process_frame
    var sample := point(0, Vector2(.513, .737))
    var scaled := desk.ray_at(sample)
    check(scaled.get("pixel") == Vector2i(646, 557), "Small stretched viewport maps to the same source")
    root.size = former
    await process_frame
    await process_frame
    desk.edit()
    await settled()
    check(ui._markers.size() == 3 and ui._markers[0].visible, "Layout labels identify the selected screen")
    var saved := screen.global_transform
    var p := point(0)
    desk.handle(button(p, true))
    desk.handle(motion(p + Vector2(80, -30)))
    desk.handle(button(p + Vector2(80, -30), false))
    check(saved.origin.distance_to(screen.global_position) > .1, "World-space movement")
    desk.handle(button(point(0), true, MOUSE_BUTTON_WHEEL_UP))
    check(screen.scale.x > .76, "Wheel scales only the hovered screen")
    p = point(0)
    desk.handle(button(p, true, MOUSE_BUTTON_RIGHT))
    desk.handle(motion(p + Vector2(-50, 15)))
    desk.handle(button(p, false, MOUSE_BUTTON_RIGHT))
    check(not screen.global_basis.orthonormalized().is_equal_approx(saved.basis.orthonormalized()), "Right drag rotates a screen")
    desk.handle(key(KEY_ESCAPE))
    check(screen.global_transform.is_equal_approx(saved), "Cancel restores all arrangement edits")
    desk.focus_screen(1, false)
    check(game.camera.current and desk.is_focused(), "In-place input keeps the original view")
    desk.stop()
    check(sources.streams.has(0) and not sources.streams.has(1), "Stop detaches only the selected feed")
    desk.leave()
    game.db.area = "elsewhere"
    await process_frame
    await process_frame
    check(not screen.visible and not desk.ray_at(point(0)), "Screens stay inside their own room")
    desk.open_desktop()
    check(screen.visible and screen.area == "elsewhere", "Empty room can summon the group")
    for i in 7:
        desk.add_screen()
    check(desk.add_screen() == -1 and desk.screens.size() == 10, "Additional screens respect the native slot limit")
    desk.pick_window(9)
    await settled()
    check(root.get_visible_rect().encloses(ui.root.get_child(0).get_global_rect()), "All ten screen selectors fit in the picker")
    desk.shutdown()
    check(sources.streams.is_empty() and desk.screens.is_empty() and not desk.is_focused(), "Shutdown releases all captures")
    print("QA checks ", checks, " failures ", failed)
    game.queue_free()
    await process_frame
    quit(1 if failed else 0)
