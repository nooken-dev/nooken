extends SceneTree
func _initialize():call_deferred("start")
func start():
    var db=preload("res://runtime/state.gd").new()
    var problem=db.setup(ProjectSettings.globalize_path("res://../target/godot/cases").simplify_path().path_join(str(randi())).path_join("profile_%d"%Time.get_ticks_usec()))
    if problem:
        printerr(problem)
        quit(1)
        return
    var stage=preload("res://world/stage.gd").new()
    root.add_child(stage)
    stage.setup(db)
    var quality=2
    if OS.get_cmdline_user_args().size()>0:quality=int(OS.get_cmdline_user_args()[0])
    stage.light.set_quality(quality)
    print("Device ",RenderingServer.get_video_adapter_name(),", ",root.size," quality ",quality)
    for i in 150:
        stage.tick(.012,Vector2.ZERO,false)
        await process_frame
    var count=720
    var points:Array[float]=[]
    var start_time=Time.get_ticks_usec()
    var taken=0
    var prim=0.
    var calls=0.
    for i in count:
        var last=Time.get_ticks_usec()
        stage.orbit=sin(float(i)/count*TAU)*.82
        var before=Time.get_ticks_usec()
        stage.tick(.011,Vector2.UP if i<240 else (Vector2.DOWN if i<480 else Vector2.ZERO),false)
        taken+=Time.get_ticks_usec()-before
        await process_frame
        points.push_back(float(Time.get_ticks_usec()-last)*.001)
        prim+=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
        calls+=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
    var elapsed=Time.get_ticks_usec()-start_time
    points.sort()
    print("Sample %d frames  %.1f FPS  median %.2fms   p95 %.2fms   p99 %.2fms   max %.2fms   tick %.3fms   calls %.1f   prim %.0f"%[count,count*1000000./elapsed,points[count/2],points[floori(count*.95)],points[floori(count*.99)],points.back(),float(taken)*.001/count,calls/count,prim/count])
    quit()

