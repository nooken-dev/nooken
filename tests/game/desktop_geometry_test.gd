extends SceneTree
## Run with --headless --path island --script res://qa/desktop_geometry_test.gd
## Uses the window manager with fake feeds. No host windows, synthetic OS input or island profile.
const Monitors = preload("res://desktop/monitors.gd")
const U = preload("res://ui/paint.gd")
var checks := 0
var failed := 0

class Profile extends RefCounted:
    var area := "island"
    var settings := {"hud_animation":{"style":"instant"}}

    func remember(_now := false) -> void: pass

class Island extends Node:
    signal screen_change(before: String, after: String)
    var play := Control.new()
    var companions = self
    var removable_drives = self
    var ui = self
    var carry = self
    var stage = self
    var footpath = self
    var work_focus := preload("res://desktop/work_focus.gd").new()
    var db := Profile.new()
    var modules := {}
    var light := {"env":Environment.new()}
    var player := Node3D.new()
    var camera := Camera3D.new()
    var boxes := {}
    var velocity := Vector2.ZERO
    var yaw := .0
    var screen_view := {}
    var flight := {"active":false}
    var mode := ""
    var moving_view := false
    var interest := ""
    var first_input := false
    var source := ""
    var desktop
    var blocker := ""

    func frame_screens(angle:float,focus:Vector3,distance:float,tilt:float):
        var axes := Basis(Vector3.UP,angle) * Basis(Vector3.RIGHT,-deg_to_rad(tilt))
        camera.transform = Transform3D(axes,focus + axes.z * distance)

    func _ready() -> void:
        player.rotation.y = PI
        add_child(camera)
        add_child(player)
        add_child(play)
        camera.fov = 39.8
        camera.position = Vector3(0., 6.73, 8.52)
        camera.look_at(Vector3(0., 1.21, -.67))
        camera.make_current()

    func set_visor(equipped: bool, _save_now := true) -> bool:
        desktop.set_spatial_view(equipped)
        return true

    func set_play_visible(on: bool, _slide := false):
        play.visible = on

    func badge(id: String, _glyph_paint: Variant = null) -> Texture2D:
        return U.badge_texture("res://assets/badges/" + id.trim_prefix("app_") + ".svg")

    func allow_host_apps() -> bool: return true
    func has_app(_id: int) -> bool: return false
    func clear_app_drag() -> void: pass
    func routes_pointer(_event: InputEventMouse) -> bool: return false
    func hover(_label: String, _details: String, _at: Vector2) -> void: pass
    func cancel(): pass
    func pick(_point): return blocker
    func blocks_pointer(): return false

    func _input(event: InputEvent) -> void:
        if desktop and desktop.handle(event):
            get_viewport().set_input_as_handled()

class Sources extends RefCounted:
    var nested := false
    var stats: RefCounted:
        get: return self
    var entries := [
        {"token":"wide", "title":"Sunset", "exe":"example.exe", "pid":11, "width":2400, "height":600, "minimized":false},
        {"token":"tall", "title":"Morning", "exe":"second.exe", "pid":12, "width":360, "height":1080, "minimized":false},
    ]
    var streams := {}
    var surfaces := {}
    var events := []
    var active := -1
    var opened := ""
    var pending := false
    var resized := []
    var tick_usec := -1

    func frame_time_usec() -> int:
        return tick_usec if tick_usec >= 0 else Time.get_ticks_usec()

    func routes_pointer(_event: InputEventMouse) -> bool: return false
    func windows(): return entries.duplicate(true)
    func info(id): return streams.get(id, {})
    func texture(id): return surfaces.get(id)
    func launch(kind):
        opened = kind
        pending = kind == "calculator"
        return {"started":true, "pending":pending}
    func cancel_launch(): pending = false
    func launch_status():
        if pending:
            pending = false
            return {"pending":true}
        return {"pending":false, "token":"calc"}
    func resize_client(id, pixels):
        resized.append([id, pixels])
        streams[id].width = pixels.x
        streams[id].height = pixels.y
        return {"requested":true}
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
    desk.set_spatial_equipment(game.set_visor)
    # The mock speaks the Windows picker protocol, even on a Linux CI runner.
    desk.controls.nested = false
    await process_frame
    await process_frame

func point(id: int, uv := Vector2(.5, .5)) -> Vector2:
    if desk.flat.id == id:
        var rect := desk.flat.display_rect
        return (rect.position + rect.size * uv) / desk.flat.density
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

func check_window_lifetimes() -> void:
    var desktop = ClassDB.instantiate(&"NookenDesktop")
    var first := {"kind":"editor", "instance":1, "state":"starting", "token":"first"}
    var second := {"kind":"editor", "instance":2, "state":"starting", "token":"second"}
    var other := {"kind":"editor", "instance":10.0, "state":"live", "token":"other"}
    var picture := {"kind":"browser", "state":"live", "token":"overlay", "picture":true}
    var clients := {2:first, 5:second}
    var list: Array = desktop.list_windows([other, second, first, picture, {"state":"closed", "token":"gone"}], clients)
    check(list == [first,second,other], "Order the picker by bound screen and include detached applications once")
    check(desktop.list_windows([other,second,first], {}) == [first,second,other],
        "Detached numbered profiles keep numeric order without using random process tokens")
    check(not desktop.track_start(2,first) and not desktop.track_start(5,second) and desktop.has_starts(),
        "Concurrent starts are tracked until a client becomes live")
    check(not desktop.needs_windows(clients) and desktop.finish_starts(clients,[],true,2).is_empty(),
        "Bound starts need no second broker listing")
    clients[2] = other
    second.state = "live"
    check(desktop.needs_windows(clients) and desktop.finish_starts(clients,[],false,5)
        == [{"window":second, "focus":true}] and desktop.has_starts(),
        "A failed enumeration retains displaced starts while the active client can finish")
    first.state = "live"
    check(desktop.finish_starts(clients,[first],true,2) == [{"window":first, "focus":false}] and not desktop.has_starts(),
        "A detached start can update recents without taking focus from the new slot occupant")
    first.state = "starting"
    desktop.track_start(1,first)
    desktop.track_start(5,first)
    first.state = "live"
    check(desktop.finish_starts({5:first},[],true,5) == [{"window":first, "focus":true}],
        "Rebinding a starting token produces one completion on the new slot")
    var closed := {"state":"closed", "token":"gone"}
    var pictures := {8:picture, 9:closed}
    clients.merge({7:closed, 8:picture, 9:closed})
    check(desktop.poll_clients(clients,pictures) == {7:"remove", 9:"forget_picture"} and desktop.changed(1),
        "Picture overlays close separately and never count as dock windows")
    clients.erase(7)
    clients.erase(9)
    picture.title = "Changed overlay"
    check(desktop.poll_clients(clients,pictures).is_empty() and not desktop.changed(1),
        "An unchanged set of normal clients leaves the dock alone")
    second.minimized = true
    check(desktop.poll_clients(clients,pictures) == {5:"minimize"} and desktop.changed(1),
        "A minimize request suspends once and updates the dock")
    second.suspended = true
    check(desktop.poll_clients(clients,pictures).is_empty() and not desktop.changed(1),
        "An acknowledged suspension needs no duplicate request or repaint")
    second.app_kind = "terminal"
    desktop.poll_clients(clients,pictures)
    check(desktop.changed(1), "A presentation change refreshes the dock even when the title is unchanged")
    clients.clear()
    desktop.poll_clients(clients,pictures)
    check(desktop.changed(1) and not desktop.changed(1) and desktop.changed(2),
        "Removing the last client and changing the crew catalog each refresh exactly once")

func check_launch_plans() -> void:
    var session = ClassDB.instantiate(&"NookenWindowSession")
    var windows := [
        {"kind":"firefox", "instance":0, "token":"default"},
        {"kind":"firefox", "instance":1, "token":"second"},
        {"kind":"firefox", "instance":1, "token":"child", "opener":"second"},
        {"kind":"editor", "instance":1, "token":"document"},
    ]
    var recent := [{"kind":"firefox", "instance":7}, {"kind":"firefox", "instance":1.0}]
    check(session.resolve_launch("firefox", -1, false, {}, windows, recent) == {"focus":"second"},
        "Scoped browser activation prefers a live recent root over a newer closed profile or child")
    check(session.resolve_launch("firefox", 7, false, {}, windows, recent) == {"instance":7, "fresh":false},
        "Restoring a named profile never selects a different window")
    check(session.resolve_launch("firefox", 1, true, {"shared":true, "new_window":true}, windows, recent)
        == {"token":"default", "instance":0, "fresh":false}, "Shared browser forwards a new window to profile zero")
    check(session.resolve_launch("firefox", -1, true, {"new_window":true}, windows, recent)
        == {"instance":2, "fresh":true}, "Scoped extra browser windows use independent profiles")
    check(session.resolve_launch("editor", 1, false, {"relative":"file.md"}, windows, recent)
        == {"instance":2, "fresh":true}, "Opening another document allocates a separate profile")
    check(session.resolve_launch("editor", -1, false, {"link":"example"}, windows, recent)
        == {"token":"document", "instance":1, "fresh":false}, "A link still reaches a running application")
    check(session.resolve_launch("firefox", -1, false, {}, [], [{"kind":"firefox", "instance":-3},
        {"kind":"firefox", "instance":2.5}, {"kind":"firefox", "instance":4.0}]) == {"instance":4, "fresh":false},
        "Invalid JSON profile numbers cannot redirect a launch")

func numbered_profiles():
    var apps=preload("res://desktop/linux_apps.gd")
    var finder=preload("res://runtime/find_index.gd").new()
    for pair in [[2,1],[2,2],[1,2]]:
        var row:={"kind":"firefox","instance":pair[1]-1,"type":"window","tag":"Open","detail":"Desk %d  ·  Island"%pair[0]}
        row.app_name=apps.name_of(row)
        check(row.app_name=="Firefox","A profile number never becomes part of the app name")
        row.title=row.app_name+"  ·  Report 2026"
        finder.add(row,apps.keywords(row),50)
    var exact:=finder.find("firefox 2 desk 2","Windows")
    check(exact.size()==1 and exact[0].instance==1 and exact[0].detail.begins_with("Desk 2"),"Desk and application numbers are independent")
    var first:=finder.find("browser 1","Windows")
    check(first.size()==1 and first[0].instance==0,"Find the first profile even when it has no visible suffix")
    check(finder.find("browser 2026","Windows").size()==3,"Larger numbers still match words in a window title")
    check(finder.find("browser report 2026","Windows").size()==3,"Larger numbers still match words in a window title")
    check(finder.find("profile 2026","Windows").is_empty(),"An explicit profile query stays separate from the title")

func check_case_logos():
    if ClassDB.class_exists(&"NookenMonitorSurface"):
        var dimensions: Dictionary = ClassDB.class_call_static(&"NookenMonitorSurface", &"dimensions")
        check(dimensions.size == Monitors.Surface.SIZE and is_equal_approx(dimensions.rim, Monitors.Surface.RIM)
            and is_equal_approx(dimensions.minimum, Monitors.Surface.MIN_SCALE) and is_equal_approx(dimensions.maximum, Monitors.Surface.MAX_SCALE)
            and is_equal_approx(dimensions.pixels_per_metre, Monitors.Surface.PIXELS_PER_METRE)
            and is_equal_approx(dimensions.max_tilt, Monitors.Surface.MAX_TILT), "Spatial input and the case mesh use the same dimensions")
    var screen := Monitors.Surface.new()
    screen.setup(0, "bay", desk.controls.window_icon)
    var paint := screen.shell.material_override as ShaderMaterial
    var client := {"state":"live", "exe":"T3.exe", "width":360, "height":1080}
    var pixels := GradientTexture2D.new()
    screen.present(client, pixels)
    var logo: Texture2D = paint.get_shader_parameter("logo")
    check(logo == U.badge_texture("res://assets/badges/t3.svg") and screen.video.albedo_texture == pixels,
        "The case uses the application badge independently of live front pixels")
    var ratio: Vector2 = paint.get_shader_parameter("back_aspect")
    check(ratio.x == 1. and ratio.y > 2., "Portrait cases size the logo by their width")
    client.calculator = true
    screen.present(client, pixels)
    check(screen.region.position == Vector2i(3, 32), "Calculator can reuse an existing image size")
    client.dpi = 144
    screen.present(client, pixels)
    check(screen.region.position == Vector2i(3, 48), "Changing DPI refreshes the crop even without a resize")
    client.calculator = false
    screen.present(client, pixels)
    check(screen.region == Rect2i(0, 0, 360, 1080), "A regular client restores the complete image")
    screen.set_frame(Vector2(3., 1.))
    client.title = "Changed title"
    screen.present(client, pixels)
    ratio = paint.get_shader_parameter("back_aspect")
    check(paint.get_shader_parameter("logo") == logo and ratio.x > 2. and ratio.y == 1.
        and screen.shell.mesh.get_surface_count() == 1, "A resize keeps the logo on the single molded surface")
    client.exe = "notepad.exe"
    screen.present(client, pixels)
    check(paint.get_shader_parameter("logo") == desk.controls.window_icon(client)
        and paint.get_shader_parameter("logo") != logo, "Reusing a slot replaces the previous app mark")
    screen.preview = true
    screen.present(client, pixels)
    check(paint.get_shader_parameter("logo") == null, "A new neighbour preview has no borrowed logo")
    screen.preview = false
    screen.present(client, pixels)
    screen.present({}, null)
    check(paint.get_shader_parameter("logo") == null and paint.get_shader_parameter("logo_rect") == Vector4.ZERO,
        "Releasing a window clears its case artwork")
    desk.controls.nested = true
    for kind in ["opencode", "codex"]:
        screen.present({"state":"live", "kind":kind, "exe":"foot"}, null)
        check(paint.get_shader_parameter("logo") == U.badge_texture("res://assets/badges/" + kind + ".svg"),
            "A shared terminal still identifies " + kind)
    desk.controls.nested = false
    screen.free()

func check_hidden_cases() -> void:
    var screen := desk.screens[desk.add_screen()]
    var reference := Monitors.Surface.new()
    reference.setup(screen.id, screen.area, desk.controls.window_icon)
    var image := GradientTexture2D.new()
    var client := {"state":"live", "exe":"T3.exe", "width":720, "height":450}
    screen.show()
    screen.present(client, image)
    reference.present(client, image)
    var original := screen.shell.mesh
    var paint := screen.shell.material_override as ShaderMaterial
    var expected := reference.shell.material_override as ShaderMaterial
    screen.hide()
    client.calculator = true
    client.dpi = 144
    for size: Vector2i in [Vector2i(650, 400), Vector2i(528, 354), Vector2i(360, 1080)]:
        client.width = size.x
        client.height = size.y
        screen.present(client, image)
        reference.present(client, image)
        check(screen.shell.mesh == original and screen.pixels == size and screen.region == reference.region
            and screen.aperture == reference.aperture and screen.content == reference.content
            and screen.panel.mesh.size == reference.content and screen.video.albedo_texture == image
            and screen.video.uv1_offset == reference.video.uv1_offset and screen.video.uv1_scale == reference.video.uv1_scale
            and paint.get_shader_parameter("back_aspect") == expected.get_shader_parameter("back_aspect"),
            "Hidden resize %s updates both views without rebuilding the rim" % size)
    var center := screen.ray(screen.to_global(Vector3.BACK), -screen.global_basis.z)
    check(center.pixel.distance_to(screen.region.get_center()) <= 1.5, "Hidden picking follows the latest crop")
    # A palette change after the last fit cannot recolor only the deferred case.
    var dark := U.Palette.dark
    U.apply_theme("light" if dark else "dark")
    screen.show()
    check(screen.shell.mesh != original and screen.shell.mesh.surface_get_arrays(0) == reference.shell.mesh.surface_get_arrays(0)
        and paint.get_shader_parameter("logo") == expected.get_shader_parameter("logo"),
        "Showing the final size immediately restores the same vertices, normals, colors, UVs, indices and logo")
    U.apply_theme("dark" if dark else "light")
    var current := screen.shell.mesh
    screen.hide()
    screen.show()
    check(screen.shell.mesh == current, "A visibility toggle alone keeps the existing case")
    screen.hide()
    screen.set_frame(Vector2(3., 1.), true)
    reference.set_frame(Vector2(3., 1.), true)
    var neighbour := desk.screens[desk.add_screen()]
    neighbour.preview = true
    neighbour.set_frame(screen.aperture)
    check(screen.shell.mesh.surface_get_arrays(0) == reference.shell.mesh.surface_get_arrays(0),
        "Sizing a different hidden screen settles the previous case before a group reveal")
    neighbour.show()
    check(neighbour.shell.mesh.get_aabb().size == screen.shell.mesh.get_aabb().size and not neighbour.panel.visible,
        "A new neighbour shows its matching empty frame immediately")
    screen.set_frame(Vector2(1., 3.))
    reference.set_frame(Vector2(1., 3.))
    desk.remove_child(screen)
    screen.show()
    desk.add_child(screen)
    check(screen.shell.mesh.surface_get_arrays(0) == reference.shell.mesh.surface_get_arrays(0),
        "A screen shown while detached has the right case as soon as it rejoins the world")
    reference.free()
    desk.remove_screen(neighbour.id)
    desk.remove_screen(screen.id)

func run():
    if "--reference" not in OS.get_cmdline_user_args():
        check_window_lifetimes()
        check_launch_plans()
    numbered_profiles()
    # The dummy display starts at 64 x 64, regardless of project overrides.
    root.size = Vector2i(1600, 960)
    await boot()
    if "--reference" not in OS.get_cmdline_user_args(): check_companion_actions()
    check_case_logos()
    check_hidden_cases()
    await check_launch_status()
    var initial := game.camera.global_transform
    desk.open_desktop()
    await settled()
    var ui := desk.controls
    check(desk.screens.size() == 3 and desk.selected == 0 and ui.search != null, "Three screens and an empty first slot")
    check(not game.play.visible and desk.is_focused() and game.camera.current, "Bare picker keeps the walking camera")
    check(desk.screens.values().all(func(s): return not s.visible) and desk.ray_at(point(0)).is_empty(), "No 3D preview or hits without the headset")
    check(not ui.in_place.visible and not ui.root.find_child("ArrangeScreens", true, false), "No 3D-only controls before wearing the headset")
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
    check(desk.flat.visible and not desk.screens[0].visible and game.camera.current, "Flat window hides the duplicate without moving the camera")
    var heading := point(0, Vector2(.5, 0.)) - Vector2(0, 20) / desk.flat.density
    hit = desk.ray_at(heading)
    check(hit.get("pixel") == Vector2i(-1, -1), "Game title bar has no native pixel")
    desk.handle(button(heading, true))
    desk.handle(button(heading, false))
    check(sources.events.is_empty(), "Clicking the bar is never sent to Windows")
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
    check(not desk.screens[0].visible and not desk.hovering(point(0)), "Removing the flat window leaves no invisible pointer target")
    check(not desk.handle(button(point(0), true)) and not desk.spatial.busy(), "Walk clicks pass through the hidden app")
    desk.focus_screen(0, false)
    check(desk.flat.visible and sources.active == 0, "In-place requests fall back to flat without a headset")
    check(action_matches(desk.flat._world, "visor", L10n.text("Put on the VR headset and view this screen on the island")),
        "Without a headset the spatial action offers to put it on")
    desk.leave()
    game.set_visor(true)
    check(desk.screens[0].visible and not desk.screens[1].visible, "Putting on the headset reveals live screens only")
    desk.pick_window(1)
    await settled()
    check(game.camera.current and not desk.screens[1].visible, "An empty picker slot has no world surface")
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
    check(not desk.flat.hit(point(1, Vector2(-.15, .5))) and desk.screens[1].content.is_equal_approx(desk.screens[1].aperture), "Portrait windows have no pillarbox")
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
    var back_hit := screen.ray(screen.to_global(Vector3.FORWARD), screen.global_basis.z, false, true)
    check(back_hit.get("case",false) and back_hit.pixel == Vector2i(-1,-1), "The back can be turned without providing an app pixel")
    var side_origin := screen.to_global(Vector3(-3., 0., -.04))
    var side_dir := screen.global_basis.x.normalized()
    var side_hit := screen.ray(side_origin, side_dir, false, true)
    check(side_hit.get("case",false) and not side_hit.inside and not screen.ray(side_origin,side_dir),
        "The narrow rim remains grabbable when the screen is exactly edge-on")
    n = sources.events.size()
    var projected := point(0)
    desk.handle(button(projected, true))
    desk.handle(button(projected, false))
    check(desk.mode == desk.Mode.USE and sources.events.size() == n, "Walking click focuses without clicking a native control")
    # The client is still projected at the island position at the start of the transition.
    desk.handle(button(projected, true))
    desk.handle(button(projected, false))
    check(sources.events.size() == n + 2 and sources.events.back()[0] == 0, "Immediate second click reaches the visible app")
    await settled()
    check(desk.lens.ready_for_input(), "Camera stays stable while using a window")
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
    var before_edit := screen.global_transform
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
    desk.handle(button(p + Vector2(-50, 15), false, MOUSE_BUTTON_RIGHT))
    var turn := screen.rotation
    check(not is_equal_approx(turn.y,saved.basis.orthonormalized().get_euler().y) and is_zero_approx(turn.z),
        "A right drag in Arrange turns around world up without roll")
    p = point(0)
    desk.handle(button(p,true,MOUSE_BUTTON_RIGHT,true))
    var tilt := motion(p + Vector2(60,300))
    tilt.shift_pressed = true
    desk.handle(tilt)
    check(is_equal_approx(screen.rotation.y,turn.y) and is_zero_approx(screen.rotation.z)
        and is_equal_approx(screen.rotation.x,deg_to_rad(20.)) and "Tilt" in ui.title.text, "Arrange shows the active tilt and stops at 20 degrees")
    desk.handle(button(tilt.position,false,MOUSE_BUTTON_RIGHT))
    desk.handle(key(KEY_ESCAPE))
    check(screen.global_transform.is_equal_approx(before_edit), "Cancel restores all arrangement edits")
    desk.focus_screen(1, false)
    check(game.camera.current and desk.is_focused(), "In-place input keeps the original view")
    desk.stop()
    check(sources.streams.has(0) and not sources.streams.has(1), "Stop detaches only the selected feed")
    desk.leave()
    await flat_checks()
    await layout_checks()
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
    game.set_visor(false)
    check(game.camera.current and not desk.is_focused() and not desk.controls.root.get_child_count(), "Removing headset releases spatial controls and the lens")
    desk.arrange()
    check(desk.screens.values().all(func(s): return not s.visible), "Gathering monitors never reveals a bare screen")
    desk.shutdown()
    check(sources.streams.is_empty() and desk.screens.is_empty() and not desk.is_focused(), "Shutdown releases all captures")
    print("QA checks ", checks, " failures ", failed)
    game.queue_free()
    await process_frame
    quit(1 if failed else 0)

func check_launch_status():
    var flat := desk.flat
    var info := {"title":"Calculator", "exe":"Calculator.exe"}
    flat.show_feed(0)
    flat.refresh_feed("starting", Vector2i.ZERO, Rect2i(), null, info)
    flat.refit()
    await process_frame
    var status := flat._status
    var client := flat.content_area(flat.bounds)
    var viewport_client := Rect2(client.position / flat.density, client.size / flat.density)
    var group := status._badge.get_global_rect().merge(status._heading.get_global_rect())
    check(status.clip_contents and status.get_global_rect().is_equal_approx(viewport_client)
        and viewport_client.encloses(group) and group.get_center().distance_to(viewport_client.get_center()) < 1.,
        "The launch indicator is centered and clipped to the client area")

    flat.assign(Rect2(100., 100., 122., 91.))
    await process_frame
    check(not status._badge.visible and status._heading.visible
        and status.get_global_rect().encloses(status._heading.get_global_rect()),
        "A compact window fits the launch label without spilling into the chrome")

    flat.assign(Rect2(100., 100., 208., 134.))
    var error := "The app did not respond. ".repeat(20)
    flat.refresh_feed("error", Vector2i.ZERO, Rect2i(), null, {"error":error})
    await process_frame
    check(status._heading.text == "Window unavailable" and status._detail.visible
        and status.get_global_rect().encloses(status._detail.get_global_rect()),
        "Long errors wrap inside the same client area")

    var pixels := Vector2i(208, 102)
    var region := Rect2i(Vector2i.ZERO, pixels)
    flat.refresh_feed("live", pixels, region, null, info)
    check(status.visible and status._heading.text == "Connecting…", "A mapped app still waits for its first frame")
    flat.refresh_feed("live", pixels, region, GradientTexture2D.new(), info)
    check(not status.visible and not status.is_processing(), "The first frame removes the indicator and stops animation")
    if "--reference" in OS.get_cmdline_user_args():
        check(not ClassDB.class_exists("NookenWindowMotion") and not flat.has_method("in_transition"),
            "Only the original desktop omits the new transition contract")
    else:
        await check_window_motion()
    flat.warn(error)
    await process_frame
    check(status.visible and status._banner and Rect2(Vector2.ZERO, status.size).encloses(status._banner_rect)
        and status.get_global_rect().encloses(status._detail.get_global_rect()),
        "A warning stays inside the live app's frame")
    flat.assign(Rect2())
    flat.clear()

func check_window_motion() -> void:
    var flat := desk.flat
    var initial := flat.bounds
    var target := Rect2(574, 326, 480, 280)
    var reduced := U.reduced_motion
    U.reduced_motion = false
    game.db.settings.hud_animation = {"style":"slide", "return_ms":220}
    sources.tick_usec = Time.get_ticks_usec()
    flat.assign(target, true)
    check(flat.in_transition() and flat.presented_frame() == initial and flat.bounds == target,
        "A moving window configures its destination while presenting its previous frame")
    # The display clock advances once. Give the real viewport a full pass
    # and verify that another redraw at the same instant does not drift.
    sources.tick_usec += 55000
    await process_frame
    await process_frame
    var visible := flat.presented_frame()
    await process_frame
    check(visible == flat.presented_frame(), "A second sample on the same display tick keeps its pose")
    var transform := flat.get_global_transform()
    var grip := Vector2.ONE * flat._grip
    var start := (transform * grip) * flat.density
    var end := (transform * (grip + target.size)) * flat.density
    check(visible != initial and visible != target and start.is_equal_approx(visible.position) and end.is_equal_approx(visible.end),
        "The visible intermediate frame follows the texture transform")
    var pixel := Vector2(88, 53)
    var point := flat.point_for(pixel)
    var hit := flat.hit(point)
    check(hit.get("pixel") == Vector2i(pixel) and visible.has_point(point * flat.density),
        "An app pixel round-trips through the moving window at its displayed position")
    flat.assign(initial, true)
    check(flat.in_transition() and flat.presented_frame() == visible and flat.point_for(pixel).is_equal_approx(point),
        "Reversing before the next draw preserves position and input mapping")
    sources.tick_usec += 250000
    await process_frame
    await process_frame
    sources.tick_usec = -1
    check(not flat.is_processing() and flat.presented_frame() == initial,
        "The restored frame lands exactly and stops scheduling display work")
    U.reduced_motion = true
    flat.assign(target, true)
    check(not flat.in_transition() and flat.presented_frame() == target, "Reduce motion places windows immediately")
    U.reduced_motion = false
    game.db.settings.hud_animation.style = "instant"
    flat.assign(initial, true)
    check(not flat.in_transition() and flat.presented_frame() == initial, "Instant skips the window animation")
    game.db.settings.erase("hud_animation")
    flat.assign(target, true)
    flat.hide_view()
    check(not flat.is_processing() and flat.presented_frame() == target, "Hiding a moving window releases its animation")
    flat.show()
    flat.assign(initial)
    U.reduced_motion = reduced

func action_matches(control: Button, symbol: String, hint: String) -> bool:
    return control.icon == U.Ink.line(symbol, Color.WHITE) \
        and control.tooltip_text == hint and control.accessibility_name == hint

func check_companion_actions() -> void:
    # Use a fixed output area without attaching a second display.
    var output := preload("res://desktop/companion_windows.gd").new()
    var keys := preload("res://desktop/desktop_keys.gd").new()
    var bindings := preload("res://desktop/keybindings.gd").new()
    bindings.bindings.maximize = KEY_F7
    keys.bindings = bindings
    output.keys = keys
    output._windows.attach(0)
    var view := Monitors.FlatWindow.new()
    view.window_space = output
    desk.controls.add_child(view)
    view.setup(desk)
    view.show_feed(0)
    var area := Rect2(0, 0, 640, 480)
    view._fit_frame(area)
    check(not view._maximize.visible and action_matches(view._maximize, "window_maximize", L10n.text("Maximize window") + "    F7"),
        "Hidden edge actions start with the companion shortcut")
    output._windows.zoom(0, 0, false)
    view._fit_frame(area)
    check(action_matches(view._maximize, "window_restore", L10n.text("Restore window") + "    F7"),
        "Zoom updates Restore before the corner controls appear")
    var changes := []
    var changed := func(): changes.append(true)
    view._maximize.theme_changed.connect(changed)
    view._world.theme_changed.connect(changed)
    bindings.bindings.maximize = KEY_F6
    view.refresh_keys()
    check(action_matches(view._maximize, "window_restore", L10n.text("Restore window") + "    F6"),
        "Rebinding Restore changes its tooltip and accessible name without a zoom change")
    view._fit_frame(area)
    view.refresh_spatial_button()
    check(changes.is_empty(), "Refitting and changing shortcuts preserve unchanged title button themes")
    var stock := view._maximize.icon
    U.set_plugin_appearance("qa.window", {}, {}, {
        "interface":{"icons":{"window_restore":U.Ink.STROKES.plus}},
        "colors":{"shared":{"desktop.window_icon":"#68bdb8"}}})
    check(view._maximize.icon != stock and view._maximize.icon == U.Ink.line("window_restore", Color.WHITE)
        and view._maximize.get_theme_color("icon_hover_color") == Color("68bdb8"),
        "A live theme still replaces the bound Restore symbol and hover ink")
    U.set_plugin_appearance("qa.window", {}, {})
    view.free()
    output.free()

func flat_checks():
    var flat := desk.flat
    sources.entries.append({"token":"calc", "title":"Calculator", "exe":"ApplicationFrameHost.exe",
        "width":320, "height":533, "dpi":96, "calculator":true, "resizable":true, "minimized":false})
    desk.pick_window(1)
    desk.controls._launch("calculator")
    check(desk.controls._waiting and sources.pending, "Calculator waits for the newly created frame")
    desk.leave()
    check(not sources.pending and not desk.controls._waiting, "Leaving cancels the outstanding launch")
    desk.pick_window(1)
    desk.controls._launch("calculator")
    await settled()
    check(flat.id == 1 and sources.active == 1, "Calculator launch automatically binds the selected screen")
    var screen := desk.screens[1]
    check(screen.region == Rect2i(3, 32, 314, 498), "Calculator frame excludes Windows title and capture fringe")
    check(screen.source_rect({"calculator":true, "dpi":144}, Vector2i(480, 800)).position.y == 48, "DPI-aware client crop")
    check(screen.source_rect({"dpi":144}, Vector2i(480, 800)).position == Vector2i.ZERO, "Other apps retain their tabs")
    check(flat.display_rect.size == Vector2(314, 498) and flat._visual.texture_filter == Control.TEXTURE_FILTER_NEAREST,
        "Small Calculator displays one native pixel per physical pixel")
    check(desk.ray_at(point(1, Vector2(.001, .001))).pixel == Vector2i(3, 32), "Flat hit testing includes caption offset")
    for side: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
        var tip := flat.bounds.get_center() + side * (flat.bounds.size * .5 - Vector2.ONE * 2.)
        var clipped := flat.hit(tip / flat.density)
        check(flat._edge_at(tip) == side and not clipped.inside and clipped.pixel == Vector2i(-1,-1),
            "Curved corner %s resizes without sending an app click" % side)
    var last := flat.bounds.end - Vector2(28, .5)
    check(flat._edge_at(last) == Vector2.ZERO and flat.hit(last / flat.density).pixel.y == screen.region.end.y - 1,
        "Straight bottom edge keeps the last row of app pixels")
    var captured := (flat.bounds.end - Vector2.ONE) / flat.density
    check(flat.hit(captured, true).pixel == screen.region.end - Vector2i.ONE, "A captured app drag can cross a clipped corner")
    var before := sources.events.size()
    var origin := flat.bounds.position
    var at := (origin + Vector2(80, 16)) / flat.density
    var end := at - Vector2(103, 60) / flat.density
    desk.handle(button(at, true))
    desk.handle(motion(end))
    desk.handle(key(KEY_ESCAPE))
    check(flat.visible and flat.bounds.position == origin, "Esc cancels a title drag without exiting")
    desk.handle(button(at, true))
    desk.handle(motion(end))
    desk.handle(button(end, false))
    check(flat.bounds.position == origin - Vector2(103, 60), "Dragging the caption translates the window")
    var corner := (flat.bounds.end + Vector2(3, 3)) / flat.density
    end = corner + Vector2(135, 80) / flat.density
    desk.handle(button(corner, true))
    desk.handle(motion(end))
    check(sources.resized.is_empty() and flat.display_rect.size == Vector2(314, 498), "Resize preview does not stretch live pixels or repeatedly resize the source")
    desk.handle(button(end, false))
    await settled()
    check(sources.resized == [[1, Vector2i(455, 613)]] and flat.display_rect.size == Vector2(449, 578), "Releasing the grip resizes Windows once including the caption")
    check(sources.active == 1 and sources.events.size() == before, "Window controls preserve keyboard focus and send no client click")
    check(desk.ray_at(desk.point_for(1, Vector2(332, 229))).pixel == Vector2i(332, 229), "Pixel round trip after resizing")
    check(action_matches(flat._world, "cube", L10n.text("View this screen on the island")),
        "Reopening with the headset updates the spatial icon and accessible hint")
    var saved := flat.bounds
    var configures := sources.resized.size()
    await tap(flat._maximize)
    await settled()
    check(flat.bounds.size.x > saved.size.x and flat.bounds.size.y > saved.size.y, "Maximize uses a larger source")
    check(action_matches(flat._maximize, "window_restore", L10n.text("Restore window")),
        "The maximized window offers Restore by icon, tooltip and accessible name")
    check(sources.resized.size() == configures + 1, "Animating a maximize sends a single client configure")
    await tap(flat._maximize)
    await settled()
    check(flat.bounds == saved, "Restore reinstates size and position")
    check(action_matches(flat._maximize, "window_maximize", L10n.text("Maximize window")),
        "Restoring the window reinstates the Maximize icon and accessible hint")
    check(sources.resized.size() == configures + 2, "Restore configures the saved client size once")
    await tap(flat._world)
    check(not desk.is_focused() and screen.visible, "3D button returns the app to its world surface")
    var center := screen.ray(screen.to_global(Vector3.BACK), -screen.global_basis.z)
    check(center.pixel.distance_to(Vector2i(227, 321)) <= 1.5, "3D and flat views share the same crop")
    var panel := point(1)
    desk.handle(button(panel, true))
    desk.handle(button(panel, false))
    check(flat.id == 1 and flat.bounds.size == saved.size and flat.bounds.get_center().distance_to(Vector2(root.size)*.5) <= 1.,
        "Clicking the 3D surface centers a standalone window without resizing it")
    await settled()
    await tap(flat._maximize)
    await settled()
    await tap(flat._maximize)
    await settled()
    desk.leave()
    desk.focus_screen(1)
    check(flat.bounds == saved, "The same screen reopens where the user left it")
    await tap(flat._close)
    check(not desk.is_focused() and not sources.streams.has(1) and sources.streams.has(0), "Flat close detaches only its own app")

func layout_checks():
    var screen := desk.screens[0]
    game.player.position = Vector3(20, 0, -9)
    var axes := Basis(Vector3.UP, 2.1)
    game.camera.position = game.player.position + axes * Vector3(0, 6.73, 8.52)
    game.camera.look_at(game.player.position + axes * Vector3(0, 1.21, -.67))
    game.player.rotation.y = .47
    var rect := root.get_visible_rect()
    var previous := screen.global_transform
    desk.focus_screen(0)
    desk.pick_window(0)
    desk.edit()
    await settled()
    var room := desk.lens.unproject_position(game.player.global_position + Vector3.UP*1.75).y - 150.
    check((point(0,Vector2.ONE) - point(0,Vector2.ZERO)).y > room*.7,
        "Arrange uses the available height between toolbar and cap")
    root.push_input(key(KEY_ESCAPE),true)
    await process_frame
    check(screen.global_transform.is_equal_approx(previous) and not screen.placed,
        "Cancel restores the unplaced screen before its first 3D conversion")
    desk.focus_screen(0)
    await tap(desk.flat._world)
    check(rect.grow(-100).has_point(point(0))
        and absf(point(0).x - rect.get_center().x) < 2. and desk.ray_at(point(0)).get("id",-1) == 0,
        "3D restores picking behind the player after a camera turn")
    var from_player := screen.global_position - game.player.global_position
    check(from_player.dot(game.player.basis.z) > 1. and absf(from_player.dot(game.player.basis.x)) < .01 and
        screen.global_basis.z.y < 0., "The screen is ahead of the player and tilts down")
    var size := point(0,Vector2.ONE) - point(0,Vector2.ZERO)
    var cap := game.camera.unproject_position(game.player.global_position + Vector3.UP*1.75)
    check(size.y >= (cap.y - 150.)*.7 and point(0,Vector2.ONE).y < cap.y,
        "A large window fills the available space and leaves the player's head clear")
    check(point(0,Vector2.ZERO).y > 100. and point(0,Vector2.ONE).y < rect.end.y - 100.,
        "The full window clears the island controls")
    desk.edit()
    await settled()
    check(desk.screens.values().filter(func(s):return s.visible).size() == 1, "No empty monitors in Arrange")
    var arranged := point(0,Vector2.ONE) - point(0,Vector2.ZERO)
    check(arranged.y >= size.y * .95, "Arrange keeps a single screen at its apparent size")
    check(desk.lens.near < .2, "The arrangement view does not cut the island in half")
    desk.handle(button(point(0),true,MOUSE_BUTTON_WHEEL_DOWN))
    var scale := screen.scale
    desk.arrange()
    await settled()
    check(screen.scale.is_equal_approx(scale), "Gather preserves the edited scale")
    var ui := desk.controls
    var add := ui.root.find_child("AddRight",true,false) as Button
    check(add and add.visible and ui.root.find_child("AddAbove",true,false) != null
        and ui.root.find_child("AddLeft",true,false) != null, "The selected screen offers three add positions")
    if add and add.visible:
        await tap(add)
        await settled()
        var other := desk.screens[1]
        check(other.visible and other.scale.is_equal_approx(scale) and other.aperture.is_equal_approx(screen.aperture)
            and point(1).x > point(0,Vector2.ONE).x, "Add right copies the screen size and leaves a gap")
        var choose := ui.root.find_child("ChooseScreenApp",true,false)
        if not choose:
            check(false, "Added screen offers an app chooser")
            desk.leave()
            return
        await tap(choose)
        await settled()
        check(desk.mode == desk.Mode.PICK and desk.selected == 1, "Clicking the added screen targets its app picker")
        await tap(ui.list.get_child(1))
        await settled()
        check(sources.info(1).get("token") == "tall" and desk.mode == desk.Mode.EDIT and other.visible
            and other.aperture.is_equal_approx(screen.aperture) and other.scale.is_equal_approx(scale),
            "The chosen app stays beside the original in its matching frame")
        check(other.content.aspect() < .5 and other.content.y <= other.aperture.y,
            "A portrait client keeps its aspect in a matching frame")
        check(not ui.root.find_child("AddLeft",true,false).visible, "No add button over the occupied original screen")
        other.scale *= .7
        var second_scale := other.scale
        desk.arrange()
        await settled()
        check(screen.scale.is_equal_approx(scale) and other.scale.is_equal_approx(second_scale)
            and point(0).x < point(1).x, "Gather keeps two different sizes and centers the selected app")
        desk.leave()
        desk.focus_screen(0)
        await tap(desk.flat._world)
        check(screen.scale.is_equal_approx(scale) and desk.ray_at(point(0)).get("id",-1) == 0,
            "Recalling a second app at the same viewpoint brings it to the front at the saved size")
        screen.area = "elsewhere"
        desk.pick_window(0)
        desk.edit()
        await settled()
        check(screen.visible and desk.mode == desk.Mode.EDIT, "Arrange can bring back an app from another area")
        desk.reset_edits()
        check(screen.area == "elsewhere", "Undo restores the original area")
        screen.area = game.db.area
        desk.leave()
        sources.release(1)
    desk.leave()
