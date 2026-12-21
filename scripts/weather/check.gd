extends SceneTree
## Run from an isolated copy of the real game under target/weather/island.
## Captures + save data stay inside the scratch folder. No OS input.

const Stage = preload("res://world/stage.gd")
const State = preload("res://runtime/state.gd")
const Props = preload("res://world/scenery/pieces.gd")
const SAMPLES := 180
const WARMUP := 78

var stage := Stage.new()
var db := State.new()
var wx = stage.weather
var running := false
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var checks := 0
var failed := 0


func _initialize() -> void:
    boot.call_deferred()


func _process(dt: float) -> bool:
    if running:
        stage.tick(dt, Vector2.ZERO, false)
    return false


func boot() -> void:
    if not output.ends_with("/target/weather"):
        printerr("Run only in an isolated copy under target/weather/island. Actual: ", output)
        stage.free()
        quit(1)
        return
    var profile := output.path_join("qa-%s-%s" % [Time.get_ticks_usec(), randi()])
    var issue := db.setup(profile)
    if issue:
        printerr("Failed boot: ", issue)
        stage.free()
        quit(1)
        return
    var args := OS.get_cmdline_user_args()
    db.settings.quality = 0 if args.has("q0") else (3 if args.has("q3") else 2)
    db.settings.ambience = .57
    db.settings.weather = "Snow" if args.has("restore") else "Clear"
    root.add_child(stage)
    stage.setup(db)
    running = true
    await create_timer(.43).timeout
    for id: String in args:
        if id == "bench":
            await benchmark()
        elif id == "gallery":
            for mode: String in ["Clear", "Rain", "Snow", "Clear"]:
                wx.set_weather(mode)
                await take(mode.to_lower())
        elif id == "restore":
            expect(wx.mode == "Snow" and wx._active and wx._audio.playing, "Saved snow at boot")
        elif id == "check":
            await validate()
    running = false
    stage.free()
    expect(Props.precipitation.is_zero_approx(), "Weather cache clears on exit")
    print("WEATHER QA ", checks-failed, "/", checks)
    quit(1 if failed else 0)


func expect(test: bool, label: String) -> void:
    checks += 1
    if not test:
        failed += 1
        push_error("FAILED " + label)


func take(tag: String) -> void:
    await create_timer(.31).timeout
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    var code := image.save_png(output.path_join(tag+".png"))
    expect(code == OK, "Capture " + tag)
    print("CAPTURE ", tag)


func measured(numbers: Array) -> Dictionary:
    numbers.sort()
    var total := 0.
    for number: float in numbers:
        total += number
    return {
        "median": snappedf(numbers[floori(numbers.size()*.5)], .001),
        "p95": snappedf(numbers[floori(numbers.size()*.95)], .001),
        "mean": snappedf(total/numbers.size(), .001)
    }


func benchmark() -> void:
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    Engine.max_fps = 0
    var viewport := root.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(viewport, true)
    var report := {
        "version": Engine.get_version_info().string,
        "renderer": RenderingServer.get_current_rendering_method(),
        "device": RenderingServer.get_video_adapter_name(),
        "size": str(root.size),
        "quality": stage.light.quality,
        "msaa_3d": root.msaa_3d,
        "samples_per_pass": SAMPLES, "warmup_per_pass": WARMUP,
        "passes": [], "summary": {}
    }
    var runs := {}
    print("BENCH ", report)
    # Reverse order on the second pass to reduce startup and time drift bias.
    for mode: String in ["Clear", "Rain", "Snow", "Snow", "Rain", "Clear"]:
        wx.set_weather(mode)
        for _n in WARMUP:
            await RenderingServer.frame_post_draw
        var wall := []
        var gpu := []
        var cpu := []
        var t := Time.get_ticks_usec()
        for _n in SAMPLES:
            await RenderingServer.frame_post_draw
            var now := Time.get_ticks_usec()
            wall.append((now-t)*.001)
            t = now
            gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
            cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport))
        if not runs.has(mode):
            runs[mode] = {"wall": [], "gpu": [], "cpu": []}
        runs[mode].wall.append_array(wall)
        runs[mode].gpu.append_array(gpu)
        runs[mode].cpu.append_array(cpu)
        var row := {
            "mode": mode, "wall_ms": measured(wall), "viewport_gpu_ms": measured(gpu),
            "viewport_cpu_ms": measured(cpu),
            "draws": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
            "primitives": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
        }
        print("PASS ", row)
        report.passes.append(row)
    RenderingServer.viewport_set_measure_render_time(viewport, false)
    for mode: String in runs:
        var summary := {
            "wall_ms": measured(runs[mode].wall),
            "viewport_gpu_ms": measured(runs[mode].gpu),
            "viewport_cpu_ms": measured(runs[mode].cpu),
        }
        summary.fps = snappedf(1000./summary.wall_ms.mean, .1)
        report.summary[mode] = summary
        print("RESULT ", mode, " ", summary)
    var file := FileAccess.open(output.path_join("timing-%s.json" % stage.light.quality), FileAccess.WRITE)
    file.store_string(JSON.stringify(report, "  "))
    file.close()


func validate() -> void:
    wx.set_weather("Clear")
    expect(not wx._active and not wx.is_processing(), "Clear needs no processing")
    var clear_lights := lamps()
    wx.set_weather("  rain ")
    expect(wx.mode == "Rain" and wx.is_processing(), "Canonical mode")
    expect(wx._drops.visible and wx._ripples.visible, "Both instanced draws")
    expect(wx._audio.playing and wx._audio.stream.loop, "Looping clip started")
    expect(wx.is_sheltered(Vector2(-4.14, .32)), "Cottage shelter")
    expect(wx.is_sheltered(Vector2(-14.24, 2.68)), "Parasol shelter")
    expect(not wx.is_sheltered(db.player), "Open footpath")
    expect(not wx.is_sheltered(Vector2(48,48)), "Out of bounds")
    expect(lamps() != clear_lights, "Overcast lights")
    var rainy_lights := lamps()
    stage.lighting(0.)
    stage.lighting(0.)
    expect(lamps() == rainy_lights, "Daylight notification is idempotent")
    expect(Props.precipitation == Vector2.RIGHT, "Rain material")
    expect(stage.ground.material.get_shader_parameter("precipitation") == Vector2.RIGHT, "Wet paving")
    var original_quality: int = stage.light.quality
    for i in 4:
        stage.light.quality = i
        wx._process(.1)
        expect(wx._drops.multimesh.visible_instance_count == wx.RAIN[i], "Rain quality %s" % i)
        expect(wx._ripples.multimesh.visible_instance_count == wx.SPLASH[i], "Splash quality %s" % i)
    stage.light.quality = original_quality
    db.settings.ambience = 0.
    wx._process(.1)
    expect(not wx._audio.playing and wx._level == 0., "Mute ambience")
    db.settings.ambience = .57
    wx._process(2.)
    expect(wx._audio.playing and absf(wx._level-.57)<.001, "Unmute ambience")
    root.disable_3d = true
    wx._process(0.)
    expect(not wx._drops.visible and not wx._ripples.visible, "No weather in work views")
    root.disable_3d = false
    wx._process(0.)
    expect(wx._drops.visible and wx._ripples.visible, "Weather resumes")
    wx.set_weather("Snow")
    expect(wx._drops.visible and not wx._ripples.visible, "Snow without rain impacts")
    expect(Props.precipitation == Vector2.DOWN, "Snow material")
    for i in 4:
        stage.light.quality = i
        wx._process(.1)
        expect(wx._drops.multimesh.visible_instance_count == wx.SNOW[i], "Snow quality %s" % i)
    stage.light.quality = original_quality
    stage.lighting(.96)
    expect(is_equal_approx(wx._rain.get_shader_parameter("evening"), .96), "Night particle tint")
    stage.lighting(0.)
    wx.set_weather("No such forecast")
    expect(lamps() == clear_lights and wx.mode == "Clear", "Invalid mode restores daylight")
    expect(Props.precipitation.is_zero_approx(), "Untinted materials")
    expect(not wx._audio.playing and not wx._audio.stream, "No residual audio")
    expect(not wx.is_sheltered(Vector2(-4.14,.32)), "No stale canopy state")
    wx.set_weather("Rain")
    db.area = "cottage"
    db.player = Vector2(.24, 1.93)
    stage.rebuild()
    stage.snap_view()
    expect(not wx._active and not wx._audio.playing, "Inside the cottage")
    expect(not wx._drops.visible and not wx._ripples.visible, "Both fields hidden indoors")
    expect(stage.ground.material.get_shader_parameter("precipitation") == Vector2.ZERO, "Dry flooring")
    wx.set_weather("Snow")
    expect(not wx._active and not wx.is_processing(), "Change weather from inside")
    db.area = "bay"
    db.player = Vector2(.16, 4.95)
    stage.rebuild()
    stage.snap_view()
    expect(wx._active and wx.mode == "Snow" and wx._audio.playing, "Outdoor snow resumed")
    await roof_check()


func lamps() -> Array:
    var env := stage.light.env
    var sun := stage.light.daylight
    return [sun.light_color, sun.light_energy, env.fog_depth_begin, env.fog_depth_end,
        env.fog_density, env.fog_light_color, env.ambient_light_color, env.ambient_light_energy]


func roof_check() -> void:
    # Commit real roof pieces through the Rust validator. A camera looking down
    # into the cutaway must see exactly the same grey test plane as when the
    # precipitation node is hidden. Removing the roof must change those pixels.
    var roofs := []
    for x in [12,14,16]:
        for z in [4,6,8]:
            roofs.append(db.create("roof", "wx_%s" % roofs.size(), Vector2(x,z), 0., 3))
    var issue := db.change({"put": roofs}, true)
    expect(issue.is_empty(), "Construct joined roof " + issue)
    if issue:
        return
    var center := Vector2(14, 6)
    db.player = center
    stage.walk(0.,Vector2.ZERO,false)
    stage.snap_view()
    wx.set_weather("Rain")
    wx._process(2.)
    expect(stage.canopies.size() == 1 and stage.canopies[0].size() == 9, "Joined roof")
    expect(wx._cutaway and wx.is_sheltered(center), "Cutaway still provides shelter")
    expect(absf(wx._level-.57*.314)<.001, "Weather damped under roof")
    await take("sheltered")
    running = false
    stage.table.hide()
    stage.bay.hide()
    stage.ground.hide()
    stage.player.hide()
    for item in stage.visitors.values():
        item.actor.hide()
    var mesh := PlaneMesh.new()
    mesh.size = Vector2(13., 13.)
    var paint := StandardMaterial3D.new()
    paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    paint.albedo_color = Color("475763")
    mesh.material = paint
    var screen := MeshInstance3D.new()
    screen.mesh = mesh
    screen.position = Vector3(center.x, .003, center.y)
    stage.add_child(screen)
    stage.camera.fov = 23.
    stage.camera.position = screen.position + Vector3.UP*7.35
    stage.camera.look_at(screen.position, Vector3.FORWARD)
    var probes := {}
    for mode: String in ["Rain", "Snow"]:
        wx.set_weather(mode)
        wx.hide()
        probes[mode] = await pixels()
        wx.show()
        expect(await pixels() == probes[mode], mode+" cutaway pixel occlusion")
        expect(await pixels() == probes[mode], mode+" second blocked frame")
    issue = db.undo()
    expect(issue.is_empty(), "Remove roof " + issue)
    wx._process(2.)
    expect(not wx.is_sheltered(center) and not wx._cutaway, "Open after removal")
    expect(absf(wx._level-.57)<.001, "Unsheltered gain")
    for mode: String in ["Rain", "Snow"]:
        wx.set_weather(mode)
        var first := await pixels()
        expect(first != probes[mode], mode+" visible after roof removal")
        await create_timer(.075).timeout
        expect(first != await pixels(), mode+" moves in real time")
    var layer := CanvasLayer.new()
    layer.layer = 100
    var pane := ColorRect.new()
    pane.color = Color("a2ddee")
    pane.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    layer.add_child(pane)
    root.add_child(layer)
    var ui := await pixels()
    wx.set_weather("Rain")
    expect(await pixels() == ui, "Weather never covers canvas controls")
    layer.free()
    wx.set_weather("Snow")


func pixels() -> int:
    for _n in 6:
        await RenderingServer.frame_post_draw
    return hash(root.get_texture().get_image().get_data())
