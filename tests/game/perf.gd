extends SceneTree
func _initialize():call_deferred("start")
func start():
    seed(11987)
    root.add_child(preload("res://config/game_config.gd").new())
    var db=preload("res://runtime/state.gd").new()
    var problem=db.setup(ProjectSettings.globalize_path("res://../target/godot/cases").simplify_path().path_join(str(randi())).path_join("profile_%d"%Time.get_ticks_usec()))
    if problem:
        printerr(problem)
        quit(1)
        return
    var stage=preload("res://world/stage.gd").new()
    root.add_child(stage)
    stage.setup(db)
    var viewport=root.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(viewport,true)
    print("Device ",RenderingServer.get_video_adapter_name(),", ",root.size)
    var args=OS.get_cmdline_user_args()
    var qualities=Array(args)
    qualities.erase("--coast")
    if qualities.is_empty():qualities.append("2")
    for quality in qualities:
        stage.light.set_quality(int(quality))
        await sample(stage,db,viewport,quality,false)
        if args.has("--coast"):await sample(stage,db,viewport,quality,true)
    quit()

func sample(stage,db,viewport,quality,coast):
    db.player=Vector2(-6.1,-15.82) if coast else Vector2(.16,4.95)
    db.heading=0.
    stage._resolve_pose()
    stage.zoom=6.69 if coast else 10.72
    stage.pitch=9. if coast else 31.
    var bearing=-.38 if coast else .0
    stage.orbit=bearing
    stage.snap_view()
    for i in 190:
        stage.tick(.012,Vector2.ZERO,false)
        await RenderingServer.frame_post_draw
    var count=720
    var points:Array[float]=[]
    var gpu:Array[float]=[]
    var taken=0
    var prim=0.
    var calls=0.
    var start_time=Time.get_ticks_usec()
    var last=start_time
    for i in count:
        stage.orbit=bearing+sin(float(i)/count*TAU)*.82
        var move=Vector2.ZERO if coast or i>=480 else (Vector2.UP if i<240 else Vector2.DOWN)
        var before=Time.get_ticks_usec()
        stage.tick(.011,move,false)
        taken+=Time.get_ticks_usec()-before
        await RenderingServer.frame_post_draw
        var now=Time.get_ticks_usec()
        points.push_back(float(now-last)*.001)
        last=now
        gpu.push_back(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
        prim+=RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
        calls+=RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
    var elapsed=last-start_time
    points.sort()
    gpu.sort()
    print("Route %s quality %s GPU median %.3fms p95 %.3fms"%["coast" if coast else "walk",quality,gpu[count/2],gpu[floori(count*.95)]])
    print("Sample %d frames  %.1f FPS  median %.2fms   p95 %.2fms   p99 %.2fms   max %.2fms   tick %.3fms   calls %.1f   prim %.0f"%[count,count*1000000./elapsed,points[count/2],points[floori(count*.95)],points[floori(count*.99)],points.back(),float(taken)*.001/count,calls/count,prim/count])

