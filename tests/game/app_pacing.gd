extends "res://qa/desktop_shortcuts.gd"
## Reports *delivered* app frames separately from game draws. No capture or
## injection outside this QA viewport. See docs/LinuxPerformance.md.
var duration := 2.5
var probe_number := 0

func _timings(v: Array) -> Array:
    if v.is_empty(): return []
    v.sort()
    var out := []
    for p: float in [.5, .95, .99]:
        out.append(snappedf(float(v[ceili(v.size()*p)-1]), .01))
    return out


func _presenting(slot: int) -> bool:
    return "direct" in feeds and feeds.direct.slot==slot

func _measure(label: String, slot: int, seconds: float) -> Dictionary:
    await pause(.48)
    var stats = feeds.stats
    var direct: int = feeds.direct.submitted if "direct" in feeds else 0
    var serial := int(feeds.info(slot).frames)
    var intervals := []
    var ticks := []
    var last_update := 0
    var last_draw := 0
    _draw_gpu.clear()
    RenderingServer.frame_post_draw.connect(_draw_finished)
    var start := _usage()
    stats.begin_measurement(feeds.clients)
    if label=="filled": OS.set_environment("PUFFIN_PACING_SAMPLE","1")
    var t := Time.get_ticks_usec()
    while Time.get_ticks_usec()-t < 1000000.*seconds:
        # A direct presentation does not generate a Godot post-draw event.
        await process_frame
        var now := Time.get_ticks_usec()
        if last_draw: ticks.append((now-last_draw)*.001)
        last_draw = now
        var frame := int(feeds.info(slot).frames)
        if frame == serial: continue
        if last_update: intervals.append((now-last_update)*.001)
        last_update = now
        serial = frame
    if label=="filled": OS.unset_environment("PUFFIN_PACING_SAMPLE")
    var end: Dictionary = stats.finish_measurement(feeds.clients)
    RenderingServer.frame_post_draw.disconnect(_draw_finished)
    var client: Dictionary = feeds.info(slot)
    var report := {
        "label": label, "size": [client.width,client.height], "seconds": end.seconds,
        "draws": end.game_fps, "updates": end.presented/end.seconds,
        "direct": (int(feeds.direct.submitted)-direct) if "direct" in feeds else 0,
        "draw_ms": _timings(ticks), "update_ms": _timings(intervals),
        "gpu_ms": _timings(Array(_draw_gpu)), "feed_ms": end.processing_ms.median,
        "upload_ms": end.transfer_ms.median, "upload_p95": end.transfer_ms.p95,
        "app_draw_ms": end.latency_estimate_ms.median,
        "cores": (_usage()[0]-start[0])/end.seconds, "dropped": end.dropped,
        "long_draws": ticks.filter(func(x): return x>=12.5).size(),
        "samples": ticks.size(), "game_frame_ms": end.frame_ms
    }
    print("APP_PACING ",JSON.stringify(report))
    return report


func _probe(slot: int, label: String) -> void:
    # JS changes the page color and title on KeyG. Wait for *both* a fresh
    # texture and the app's acknowledgement. This is a software proxy only.
    var samples := []
    var trials := 12
    for i in trials:
        await pause(.047)
        probe_number += 1
        var wanted := "Puffin probe %d " % probe_number
        var frame := int(feeds.info(slot).frames)
        var time := Time.get_ticks_usec()
        _event(KEY_G,true,0,103)
        _event(KEY_G,false,0)
        var ack := false
        while Time.get_ticks_usec()-time<750000:
            await process_frame
            if not ack:
                for client: Dictionary in feeds._call("info").get("monitors",[]):
                    if int(client.id)==slot and str(client.title).begins_with(wanted): ack = true
            if ack and int(feeds.info(slot).frames)>frame:
                samples.append(.001*(Time.get_ticks_usec()-time))
                break
        if samples.size()<=i: break
    check(samples.size()==trials,"Browser acknowledges every synthetic key on "+label)
    print("APP_PROBE ",label," ",samples.size()," ",_timings(samples))

func run_desks() -> void:
    var owner: String = space.computer
    var current := OS.get_environment("PUFFIN_PACING_SECONDS").to_float()
    if current>0.: duration = clampf(current,.5,30.)
    db.settings.quality = 0
    game.apply_settings()
    var sync := OS.get_environment("PUFFIN_PACING_VSYNC")=="1"
    game.set_vsync(sync)
    var windowed := OS.get_environment("PUFFIN_PACING_WINDOWED")=="1"
    if not windowed: game.windows.fullscreen(true)
    await pause(.65)
    _viewport = root.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(_viewport,true)
    print("APP_DISPLAY ",root.size," ",DisplayServer.screen_get_refresh_rate()," ",RenderingServer.get_video_adapter_name(),
        " quality=",game.stage.light.quality," vsync=",DisplayServer.window_get_vsync_mode())
    if windowed:
        check(root.mode in [Window.MODE_WINDOWED,Window.MODE_MAXIMIZED], "Windowed Wayland player")
    else:
        check(root.mode==Window.MODE_FULLSCREEN, "Fullscreen Wayland player")
    var exploring := root.scaling_3d_scale
    space.set_layout("floating")
    check(space.launch("firefox",owner),"Launch isolated Firefox")
    var web := await ready_slot("firefox",owner)
    if web<0 or not await title_has(web,"Puffin second",5.):
        check(false,"Firefox loaded the pacing fixture")
        return
    if not space.showing: desk.focus_screen(web)
    var view = space.views[web]
    # Keep the reference window on large displays and leave room for the
    # title and dock when testing a small laptop or tiled host window.
    var size := Vector2i(1748,919).min(Vector2i(space.room().size) - Vector2i(0,36))
    check(view.place_floating((Vector2(root.size-size)*.5).floor(),size),"Resize the app to the reference size")
    await pause(.65)
    var work_scale := root.scaling_3d_scale
    var compact: bool = game.stage.light.compact_gpu() and root.size.x*root.size.y>1920*1080
    check(work_scale < exploring if compact else is_equal_approx(work_scale,exploring),
        "Only Light on a high-resolution shared GPU saves extra bandwidth behind apps")
    check(feeds.texture(web) != null and feeds.texture(web).get_size()==Vector2(size),"The application texture keeps its native dimensions")
    feeds.stats.start(feeds.clients)
    feeds.stats.hide()
    await _measure("rest",web,minf(duration,1.75))
    await _probe(web,"island")
    await keyboard(KEY_S)
    if not await title_has(web,"Puffin moving",3.):
        check(false,"Start continuous browser scrolling")
        feeds.stats.stop()
        return
    var live := await _measure("island",web,duration)
    check(live.updates>5,"Firefox delivers changing frames to the island")
    space.set_focus(true)
    var test_hz := OS.get_environment("PUFFIN_PACING_HZ").to_int()
    if test_hz in range(30,241):
        # For private headless Wayland tests whose virtual clock differs from
        # the target monitor. Leave real fullscreen measurements unchanged.
        OS.low_processor_usage_mode_sleep_usec = floori(1000000. / test_hz)
    var quiet := await _measure("focus",web,duration)
    check(quiet.updates>5 and game.work_focus.active,"Focus receives new browser frames")
    space.toggle_fullscreen(web)
    var large := await _measure("filled",web,duration)
    check(large.updates>5 and large.size[0]>live.size[0],"Browser itself fills the desktop")
    await keyboard(KEY_S)
    await pause(.28)
    await _probe(web,"filled")
    feeds.stats.stop()
    if OS.get_environment("PUFFIN_PACING_CHECK")=="1":
        await _check_return(web)
    space.toggle_fullscreen(web)
    await pause(.25)
    check(RenderingServer.render_loop_enabled and not _presenting(web) and feeds.active==web,
        "The same browser has keyboard focus and a regular texture after fullscreen")
    space.set_focus(false)
    check(is_equal_approx(root.scaling_3d_scale,work_scale),"Focus returns to the desktop's 3D budget")
    space.minimize(web)
    await pause(.16)
    check(not space.showing and is_equal_approx(root.scaling_3d_scale,exploring),
        "Minimizing the last app restores island detail")
    if sync:
        check(DisplayServer.window_get_vsync_mode()==DisplayServer.VSYNC_ENABLED,
            "Returning to the game restores VSync")
    game.windows.fullscreen(false)


func _idle_input(web: int) -> void:
    # With the GPU idle there are no regular Vulkan swapchain callbacks.
    # A static browser must never incur Wayland's legacy suspend timeout.
    var start := Time.get_ticks_usec()
    var last := start
    var slowest := 0
    while Time.get_ticks_usec()-start < 2200000:
        await process_frame
        var now := Time.get_ticks_usec()
        slowest = maxi(slowest, now-last)
        last = now
    check(slowest<300000 and _presenting(web),"An idle app keeps a responsive seat")
    var n := int(feeds.info(web).frames)
    start = Time.get_ticks_usec()
    await keyboard(KEY_C)
    while int(feeds.info(web).frames)<=n and Time.get_ticks_usec()-start<350000: await process_frame
    check(int(feeds.info(web).frames)>n and Time.get_ticks_usec()-start<350000,
        "Key after idle repaints the browser without waiting for GPU VSync")


func _check_return(web: int) -> void:
    await keyboard(KEY_C)
    await pause(.4)
    check(_presenting(web) and not RenderingServer.render_loop_enabled,"Exclusive surface in Focus")
    print("PACING_PHASE direct-color")
    await pause(.5)
    feeds.toggle_stats()
    await pause(.35)
    check(not _presenting(web) and feeds.stats.visible and RenderingServer.render_loop_enabled,
        "Performance overlay returns to normal composition")
    print("PACING_PHASE overlay-color")
    await pause(.5)
    feeds.toggle_stats()
    await keyboard(KEY_C)
    await pause(.42)
    check(_presenting(web),"Fullscreen delivery resumes with changed pixels")
    print("PACING_PHASE direct-blue")
    await pause(.5)
    game.open("launcher")
    await pause(.25)
    check(RenderingServer.render_loop_enabled and not _presenting(web) and game.mode=="quick_find",
        "Launcher interrupts exclusive presentation")
    game.back()
    await pause(.4)
    check(_presenting(web) and feeds.active==web,"Launcher returns to the live browser")
    game.toast("Focus notification","agent")
    await pause(.22)
    check(_presenting(web) and not RenderingServer.render_loop_enabled and
        not game.ui.toast_node.is_visible_in_tree() and game.plugins.plugin("puffin.phone").handset._notices[0].message == "Focus notification",
        "Fullscreen keeps presenting and the phone receives the message")
    await pause(3.25)
    check(_presenting(web),"Exclusive presentation stays active after the message expires")
    await leave_hosted_app()
    await pause(.32)
    check(RenderingServer.render_loop_enabled and not _presenting(web) and space.fullscreen_id<0,
        "Escape returns to the existing workspace")
    space.toggle_fullscreen(web)
    await pause(.4)
    check(_presenting(web),"Re-entering fullscreen reacquires the display")
    var limit := Engine.max_fps
    await _idle_input(web)
    space.set_focus(false)
    await pause(.4)
    var clock: float = game.stage.clock
    await pause(.3)
    check(_presenting(web) and game.stage.clock>clock and Engine.max_fps>0,
        "Outside Focus the covered island still runs and the app stays paced")
    await _idle_input(web)
    space.set_focus(true)
    await pause(.34)
    check(_presenting(web) and Engine.max_fps==limit, "Focus restores the prior game limit")
