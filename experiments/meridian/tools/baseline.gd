extends "res://qa/high_refresh.gd"
## Boot the existing release in a private copy of its runtime. Never reuse a save.
var _start_cpu := 0.0
var _clock_ticks := 100

func _usage() -> float:
    var proc := FileAccess.open("/proc/self/stat",FileAccess.READ).get_line().rsplit(") ",true,1)
    var fields := proc[1].split(" ")
    return (float(fields[11])+float(fields[12]))/_clock_ticks

func _draw_finished():
    if _draw_times.is_empty():
        _start_cpu = _usage()
    super()

func exercise():
    output = OS.get_environment("PUFFIN_WAYLAND_QA")
    if not output.is_absolute_path() or DirAccess.dir_exists_absolute(output.path_join("island")) or not OS.is_debug_build():
        quit(2)
        return
    root.unfocusable = true
    await boot(output.path_join("island"))
    desk = game.monitors
    feeds = game.feeds
    game.force_input = true
    db.settings.quality = 0
    game.apply_settings()
    game.set_vsync(false)
    _viewport = root.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(_viewport, true)
    feeds.toggle_stats()
    feeds.stats.hide()
    print("BASELINE ", JSON.stringify({"gpu": RenderingServer.get_video_adapter_name(), "resolution": str(root.size),
        "quality": game.stage.light.quality, "scale": root.scaling_3d_scale, "msaa": root.msaa_3d}))
    var hz := []
    if OS.execute("/usr/bin/getconf",["CLK_TCK"],hz)==0:
        _clock_ticks = maxi(1,int(str(hz[0]).strip_edges()))
    await _walk("island")
    if samples:
        print("CPU_CORES ",snappedf((_usage()-_start_cpu)/samples[0].seconds,0.01))
    RenderingServer.viewport_set_measure_render_time(_viewport, false)
    feeds.toggle_stats()
    game.force_input = false
    await done()
