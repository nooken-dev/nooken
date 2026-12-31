extends "res://qa/ui_test.gd"

const OfficeFixture := preload("res://qa/fixtures/office_location.gd")
## Uncapped, repeatable renderer comparison. Requires Office and NOOKEN_QA_MOON_PACKAGE.
const FRAMES := 540


func exercise() -> void:
    seed(11987)
    await boot()
    if not install_moon():
        await done()
        return
    game.force_input = true
    db.settings.merge({"quality":2, "focus":true, "cinematic":true, "reduced_motion":false}, true)
    game.stage.apply_graphics()
    game.close_all()
    for id in ["nooken.office", "nooken.moon"]:
        var location = game.plugins.plugin(id)
        if not location or location.prepare():
            check(false, "Prepare " + id)
            await done()
            return
    # Drive a fixed camera path manually. Real-time input, the HUD and app
    # updates would otherwise give each run a different workload.
    for layer: CanvasLayer in game.find_children("*", "CanvasLayer", true, false):
        layer.hide()
    game.set_process(false)
    game.set_physics_process(false)
    RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    Engine.max_fps = 0
    print("Device ", RenderingServer.get_video_adapter_name(), " ", root.size, " Q", game.stage.light.quality)
    await sample("cottage", "cottage", Vector2(0,2.5), 0., 22., 8.4)
    await sample("lobby", OfficeFixture.floor(OfficeFixture.RECEPTION), Vector2(0,8.95), 0., 29., 10.)
    await sample("windows", OfficeFixture.floor(OfficeFixture.RECEPTION), Vector2(1,-8.45), -.42, 9., 5.55)
    await sample("studio", OfficeFixture.floor(OfficeFixture.STUDIO), Vector2(0,1.5), .31, 23., 9.4)
    await sample("landing", "@moon", Vector2(0,2.5), 0., 14., 11.)
    await sample("ridge", "@moon", Vector2(11.,-15.), -.31, 11., 8.)
    await sample("habitat", "moon_home", Vector2(0,2.4), .22, 17., 8.)
    await sample("bay", "bay", Vector2(-10,5.46), .18, 10., 6.9)
    await done()


func sample(label: String, area: String, at: Vector2, orbit: float, pitch: float, zoom: float) -> void:
    var stage = game.stage
    stage.arrive(area, at, PI)
    check(db.area == area, "Enter " + label)
    if db.area != area: return
    stage.lighting(0.)
    stage.orbit = orbit
    stage.pitch = pitch
    stage.zoom = zoom
    stage.snap_view()
    for i in 150:
        stage.tick(.012, Vector2.ZERO, false)
        await RenderingServer.frame_post_draw
    var viewport := root.get_viewport_rid()
    var gpu: Array[float] = []
    var intervals: Array[float] = []
    var start := Time.get_ticks_usec()
    var last := start
    for i in FRAMES:
        stage.orbit = orbit + sin(float(i)/FRAMES*TAU)*.65
        stage.tick(.011, Vector2.ZERO, false)
        await RenderingServer.frame_post_draw
        var now := Time.get_ticks_usec()
        intervals.append((now-last)*.001)
        last = now
        gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
    intervals.sort()
    gpu.sort()
    var p95 := floori(FRAMES*.95)
    print("%s %.1f FPS, frame median %.3f ms p95 %.3f ms, GPU median %.3f ms p95 %.3f ms" %
        [label, FRAMES*1.e6/(last-start), intervals[FRAMES/2], intervals[p95], gpu[FRAMES/2], gpu[p95]])
