extends SceneTree
## No global settings or user windows are touched. The normal suite uses
## simulated screens. --native also checks the visible test process itself.
const Layout = preload("res://runtime/window_layout.gd")
const LEGACY_WEB = "web"
const FRAME = Rect2i(8, 31, 16, 39)
const PRIMARY = Rect2i(0, 0, 1920, 1040)
const LEFT = Rect2i(-2560, -309, 2560, 1392)
const DESK = Rect2i(160, 65, 1600, 960)
const PIP = Rect2i(1290, 626, 570, 383)
const PIP_MIN = Vector2i(318, 224)
var checks := 0
var errors := 0


func _initialize():
    exercise.call_deferred()


func check(ok: bool, title: String):
    checks += 1
    if not ok:
        printerr("FAIL ", title)
        errors += 1
    else:
        print("PASS ", title)


func outside(rect: Rect2i, frame := FRAME) -> Rect2i:
    return Rect2i(rect.position - frame.position, rect.size + frame.size)


func exercise():
    var record := Layout.store_rect(1, PRIMARY, outside(PIP), PIP.size)
    var stored: Variant = JSON.parse_string(JSON.stringify(record))
    check(Layout.valid(record) and Layout.valid(stored), "A placement survives JSON")
    check(Layout.screen_slot(stored, 0, 2) == 1, "Remember the second monitor")
    check(Layout.screen_slot(stored, 0, 1) == 0, "Removed monitor falls back to the game display")
    check(Layout.screen_slot(null, 1, 2) == 1, "First popout follows the game to its own monitor")
    check(Layout.fit(PRIMARY, FRAME, PIP_MIN, DESK, stored) == PIP, "Pixel-exact return to a resized video")
    var smaller := Rect2i(40, 0, 1326, 720)
    var fit := Layout.fit(smaller, FRAME, Layout.MIN_MAIN, DESK, null)
    check(smaller.encloses(outside(fit)) and fit.size == Vector2i(1310, 681), "Make room for taskbar, window border and title bar")
    var tiny := Rect2i(0, 0, 1010, 680)
    var narrow := Layout.fit(tiny, FRAME, Layout.MIN_MAIN, DESK, null)
    check(outside(narrow) == tiny, "Do not push the title bar off a small display")
    var large := Layout.fit(LEFT, FRAME, PIP_MIN, PIP, stored)
    check(LEFT.encloses(outside(large)) and large.size == PIP.size and large.position.x<0, "Restore to a display on the left")
    var docked: Array = [1, 1., 1., 606, 342, false]
    check(outside(Layout.fit(LEFT, FRAME, PIP_MIN, PIP, docked)).end==LEFT.end, "Lower right anchoring follows the new work area")
    var very_small: Array = [0, 0., .25, 100, 70, false]
    check(Layout.fit(LEFT, FRAME, PIP_MIN, PIP, very_small).size == PIP_MIN, "Keep media buttons accessible")
    var rejected := true
    for broken in [{}, 2, [], [1], [0, -3., .5, 1000, 742, false], [0, .5, .1, 300, 400, "bad"],
            [1.5, .5, .5, 91, 20, true], [false, .5, 1., -10, 8, 0], [0, 1., .4, INF, 300, false],
            [2, "9", .5, 800, 800, false], [2,.5, .5, 800, 2147483667, false]]:
        rejected = rejected and not Layout.valid(broken) and Layout.fit(PRIMARY, FRAME, Layout.MIN_MAIN, DESK, broken)==DESK
    check(rejected, "Malformed preferences fall back to a visible window")
    check(Layout.screen_slot([256., 0., 1., 1., 65536., true], 0, 257) == 256
        and not Layout.valid([257, 1., .5, 1, 1, true])
        and not Layout.valid([0, .4, NAN, 1, 1, false])
        and not Layout.valid([0, .4, .5, true, 1, false])
        and not Layout.valid([0, .4, .5, 1, 1, 1]),
        "Check monitor, pixel and type boundaries on legacy records")
    var rng := RandomNumberGenerator.new()
    rng.seed = 572583
    var exact := true
    var contained := true
    for i in 2000:
        var work := Rect2i(rng.randi_range(-9000,9000), rng.randi_range(-3000,3000),
            rng.randi_range(1000,7680), rng.randi_range(650,4380))
        var frame := Rect2i(15, 62, 30, 77) if i % 2 else FRAME
        var size := Vector2i(rng.randi_range(345, 920), rng.randi_range(239, 560))
        var free := work.size - size - frame.size
        var pos := work.position + frame.position + Vector2i(rng.randi_range(0,free.x), rng.randi_range(0,free.y))
        var rect := Rect2i(pos, size)
        var state := Layout.store_rect(0,work,outside(rect,frame),size)
        exact = exact and Layout.fit(work,frame,PIP_MIN,DESK,state)==rect
        var result := Layout.fit(smaller,FRAME,PIP_MIN,PIP,state)
        contained = contained and smaller.encloses(outside(result))
    check(exact, "Two thousand client pixel round trips across simulated monitors")
    check(contained, "Every move to a smaller display keeps the full frame accessible")
    var layout := Layout.new()
    var config := {}
    layout.setup(root, config, true)
    layout.remember(Layout.MAIN, root)
    check(not layout.enabled and config.is_empty(), "Isolated profiles leave test window sizing alone")
    if "--native" in OS.get_cmdline_user_args():
        match DisplayServer.get_name():
            "Windows": await windows()
            "Wayland": await wayland()
            _: check(false, "Native window checks require Windows or Wayland")
    print("QA checks ", checks, " issues ",errors)
    quit(1 if errors else 0)


func _settled(changes: Array, total: int) -> bool:
    var deadline := Time.get_ticks_msec() + 5000
    while changes.size() < total and Time.get_ticks_msec() < deadline:
        await process_frame
    return changes.size() == total


func wayland():
    var layout := Layout.new()
    layout.setup(root, {}, true)
    var changes := []
    var settled := func(): changes.append(layout.is_fullscreen())
    layout.fullscreen_settled.connect(settled)
    layout.fullscreen(false)
    check(await _settled(changes, 1) and not changes.back(), "Start in a regular Wayland window")
    await process_frame
    # Host tilers may report a fully allocated tile as maximized.
    var mode := root.mode
    var size := root.size
    check(mode in [Window.MODE_WINDOWED, Window.MODE_MAXIMIZED], "The host supplies an ordinary window or tile (%d)" % mode)
    layout.fullscreen(true)
    check(layout.is_fullscreen(), "F11 reflects a pending fullscreen configure immediately")
    layout.fullscreen(false)
    check(not layout.is_fullscreen(), "A second F11 reverses the pending request on the same frame")
    check(await _settled(changes, 2) and not changes.back() and root.mode == mode,
        "Both commands settle once in the original mode (%d, %s)" % [root.mode, changes])
    layout.fullscreen(true)
    check(await _settled(changes, 3) and changes.back() and root.mode == Window.MODE_FULLSCREEN,
        "A fresh fullscreen request still works")
    layout.fullscreen(false)
    check(await _settled(changes, 4) and not changes.back() and root.mode == mode,
        "A final exit restores the original mode (%d, %s)" % [root.mode, changes])
    await process_frame
    check(root.size == size, "Fullscreen round trips preserve the original client size")
    layout.fullscreen_settled.disconnect(settled)


func windows():
    var layout := Layout.new()
    var config := {}
    layout.setup(root, config, false)
    check(layout.enabled and config.window_layout.has(Layout.MAIN), "Use physical window edges")
    var area:=DisplayServer.screen_get_usable_rect(root.current_screen)
    var size:=Vector2i(1180,705).min(root.size)
    root.size = size
    root.position = area.get_center() - size / 2
    await process_frame
    layout.remember(Layout.MAIN, root)
    var at := Rect2i(root.position,root.size)
    var pip := Window.new()
    pip.visible = false
    pip.force_native = true
    pip.min_size = PIP_MIN
    pip.size = Vector2i(482,312)
    pip.position = at.position + Vector2i(48, 90)
    root.add_child(pip)
    pip.show()
    await process_frame
    var film := Rect2i(pip.position,pip.size)
    layout.remember(Layout.FILM,pip)
    pip.position += Vector2i(70,33)
    pip.size += Vector2i(70,20)
    await process_frame
    var web := Rect2i(pip.position,pip.size)
    layout.remember(LEGACY_WEB,pip)
    check(web != film and layout.positions.size()==3,"The main window and two players have separate records")
    var second := Layout.new()
    var cold:Dictionary = JSON.parse_string(JSON.stringify(config))
    root.position -= Vector2i(26,11)
    root.size -= Vector2i(21,18)
    second.setup(root,cold,false)
    second.restore(Layout.FILM, pip)
    await process_frame
    check(Rect2i(root.position,root.size)==at, "A fresh game restores the client rectangle")
    check(Rect2i(pip.position,pip.size)==film, "The film player remembers its own placement")
    second.restore(LEGACY_WEB, pip)
    await process_frame
    check(Rect2i(pip.position,pip.size)==web, "A legacy web position survives alongside the current players")
    pip.queue_free()
    await process_frame
