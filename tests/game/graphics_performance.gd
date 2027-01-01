extends "res://qa/performance_stress.gd"
## Deterministic, rendered A/B routes. Keep --fixed-fps 60, size, quality and
## frame count identical. The clock below is wall time, independent of delta.
const Effects := preload("res://world/graphics_effects.gd")
# Camera target, pitch, zoom, yaw, sweep.
const ROUTES := {
    "plain": [Vector2(-10.,5.46), 21., 9.4, .18, .65],
    "shore": [Vector2(-5.,-13.), 16., 7., .03, .54],
    "dock": [Vector2(.16,13.6), 19., 8.25, PI, .54],
    "town": [Vector2(.16,4.95), 31., 10.72, 0., .82],
    "inland": [Vector2(.16,4.95), 35.5, 10.72, 0., .15],
    "crossing": [Vector2(.16,4.95), 34., 10.72, 0., .14],
    "house": [Vector2(-4.1,4.25), 12., 7.5, .03, .54],
}
const EDITS := {"bloom": "emissive_bloom", "fog": "volumetric_fog", "shadows": "soft_shadows"}
const WATER := {"gerstner_waves": 75, "wave_speed": 72, "wave_length": 64, "caustics": 72,
    "shoreline": 80, "shore_width": 65, "shore_foam": 72, "planar_reflections": 68}
var _count := 480
var _warm := 180
var _instrument := false
var _water
var _all := {}
var _custom := {}
var _compare: Button
var _slider: HSlider
var _log: FileAccess


func _record(line: String) -> void:
    if _log:
        _log.store_line(line)
        _log.flush()
    else:
        print(line)


func exercise() -> void:
    # Release templates can suppress stdout. Keep I/O outside the frame timer.
    var path := OS.get_environment("NOOKEN_FX_RESULTS")
    if not path.is_empty():
        if path.is_absolute_path() and not FileAccess.file_exists(path):
            _log = FileAccess.open(path,FileAccess.WRITE)
        if not _log:
            printerr("NOOKEN_FX_RESULTS must name a new file at an absolute path.")
            quit(2)
            return
    var folder := OS.get_environment("NOOKEN_QA_PROFILES")
    if DisplayServer.get_name() == "headless" or not folder.is_absolute_path():
        printerr("Use a rendered window and a disposable absolute NOOKEN_QA_PROFILES directory.")
        quit(2)
        return
    var cases := "plain-stock,plain-mirror,inland-mirror,shore-water,plain-all,house-bloom,plain-compare"
    var quality := 2
    var busy := false
    for arg in OS.get_cmdline_user_args():
        var value := arg.trim_prefix(arg.get_slice("=",0) + "=")
        match arg.get_slice("=",0):
            "--counters": _instrument = true
            "--busy": busy = true
            "--quality": quality = clampi(value.to_int(),0,3)
            "--warm": _warm = maxi(60,value.to_int())
            "--frames": _count = maxi(60,value.to_int())
            "--cases": cases = value
            "--profile":
                var settings = JSON.parse_string(FileAccess.get_file_as_string(value))
                _custom = Effects.saved({Effects.KEY: settings})
    seed(11987)
    await boot()
    game.close_all()
    stage = game.stage
    _water = stage.bay.water_effects
    world_rendering = game.world_rendering
    viewport = root.get_viewport_rid()
    db.settings.quality = quality
    db.settings.render_percent = 100
    db.settings.lighting = "Day"
    db.settings.weather = "Clear"
    game.apply_settings()
    game.set_vsync(false)
    Engine.max_fps = 0
    if busy:
        _furnish()
        _populate(32)
    for row: Dictionary in Effects.entries():
        if not Effects.unavailable(stage,row.id).is_empty(): continue
        _all[row.id] = 65
        for item: Dictionary in Effects.tuning(row.id): _all[item.id] = 60
    _record("BUILD " + JSON.stringify({"device": RenderingServer.get_video_adapter_name(), "version": Engine.get_version_info().string,
        "debug": OS.is_debug_build(), "quality": db.graphics_quality(), "scale": root.scaling_3d_scale,
        "msaa": root.msaa_3d, "aa": root.screen_space_aa, "size": str(root.size), "count": _count, "warm": _warm,
        "busy": extra_objects, "visitors": crowd.size(), "controls": _all.size(), "counters": _instrument}))
    for id in cases.split(",",false):
        if failures: break
        await _route(id)
    if _log: _record("QA checks %d issues %d" % [checks,failures])
    await done()


func _prepare(place: String, kind: String) -> void:
    if game.graphics_lab: game.close_graphics_lab()
    game.wall_clock_mode = "Night" if place == "house" else "Day"
    db.settings.lighting = game.wall_clock_mode
    seed(1048)
    var route: Array = ROUTES[place]
    stage.arrive("bay",route[0],PI)
    stage.pitch = route[1]
    stage.zoom = route[2]
    stage.orbit = route[3]
    stage.snap_view()
    stage.lighting(game.daylight())
    var options := {"stock": {}, "mirror": {"planar_reflections": 68}, "water": WATER,
        "all": _all, "compare": _all, "user": _custom, "bloom": {"emissive_bloom": 50},
        "fog": {"volumetric_fog": 50}, "shadows": {"soft_shadows": 50}}
    # Pair the same explicit override at zero and at 65. Presets can
    # enable some of these effects already, so "stock" is not "off".
    if kind.begins_with("off_") or kind.begins_with("on_"):
        var effect := kind.substr(kind.find("_") + 1)
        for entry: Dictionary in Effects.entries():
            if effect == entry.id and _all.has(effect):
                options[kind] = {effect: 65 if kind.begins_with("on_") else 0}
                break
    if not options.has(kind) or (kind == "user" and _custom.is_empty()):
        check(false,"Missing effect values for " + kind)
        return
    db.settings[Effects.KEY] = options[kind].duplicate()
    stage.apply_graphics()
    _slider = null
    _compare = null
    if kind == "compare" or EDITS.has(kind):
        game.open_graphics_lab()
        if kind == "compare":
            _compare = game.graphics_lab.find_child("GraphicsCompare",true,false)
            check(_compare and not _compare.disabled,"Compare is available")
        else:
            _slider = game.graphics_lab.find_child("GraphicsSlider_" + EDITS[kind],true,false)
            check(_slider and _slider.editable,"Editable slider for " + kind)


func _route(id: String) -> void:
    var place := id.get_slice("-",0)
    if not ROUTES.has(place):
        check(false,"Unknown camera route " + place)
        return
    _prepare(place,id.get_slice("-",1))
    if failures: return
    var route: Array = ROUTES[place]
    var intervals := PackedFloat64Array()
    var edits := PackedFloat64Array()
    var camera_sum := Vector3.ZERO
    var updates_count := 0
    var targets := 0
    var last_pose := Transform3D()
    var last_target := 0
    var calls := [0,0,0,0]
    var start := 0
    var last := 0
    for i in range(-_warm,_count):
        if i == 0:
            if _water._camera: last_pose = _water._camera.global_transform
            if _water._mirror: last_target = _water._mirror.get_instance_id()
            start = Time.get_ticks_usec()
            last = start
        var phase := i * TAU / _count
        stage.orbit = route[3] + route[4] * sin(phase)
        if place == "crossing": stage.pitch = 34. + 4.5 * sin(phase * 8.)
        world_rendering.wake()
        if _slider or (_compare and (i in [-48,-24] or (i >= 0 and i % 6 == 0))):
            var before := Time.get_ticks_usec()
            if _slider: _slider.value = 20 + absi(posmod(i,120)-60)
            else: _compare.pressed.emit()
            if i >= 0: edits.append((Time.get_ticks_usec()-before)*.001)
        await RenderingServer.frame_post_draw
        if i < 0: continue
        var now := Time.get_ticks_usec()
        intervals.append((now-last)*.001)
        last = now
        camera_sum += stage.camera.global_position
        var mirror: SubViewport = _water._mirror
        if _instrument: _draw_counts(root,calls,0)
        if not mirror: continue
        var changed: bool = mirror.get_instance_id() != last_target
        if changed:
            last_target = mirror.get_instance_id()
            targets += 1
        if not changed and last_pose == _water._camera.global_transform: continue
        updates_count += 1
        last_pose = _water._camera.global_transform
        if _instrument: _draw_counts(mirror,calls,2)
    var elapsed := last - start
    var result := {"case": id, "drawn": intervals.size(), "fps": 1e6*_count/elapsed, "mean": elapsed*.001/_count,
        "frame": _distribution(intervals), "input": _distribution(edits), "camera": str(camera_sum),
        "mirror": updates_count, "created": targets, "objects": db.objects.size()}
    if _instrument:
        result.draws = {"visible": calls[0], "shadow": calls[1], "mirror_visible": calls[2], "mirror_shadow": calls[3]}
    _record("PERF " + JSON.stringify(result))


func _draw_counts(view: Viewport, counts: Array, offset: int) -> void:
    counts[offset] += view.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
    counts[offset+1] += view.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
