extends SceneTree
var db
var stage
var out:=ProjectSettings.globalize_path("res://../target/godot").simplify_path()+"/"
func _initialize():
    call_deferred("start")
func start():
    db=load("res://runtime/state.gd").new()
    var problem=db.setup(out.path_join("sample"+str(Time.get_unix_time_from_system()).replace(".","")))
    if problem:
        printerr(problem)
        quit(1)
        return
    stage=load("res://world/stage.gd").new()
    root.add_child(stage)
    stage.setup(db)
    stage.lighting(0.)
    for i in 24:
        stage.tick(.016,Vector2.ZERO,false)
        await process_frame
    await shot("outside")
    print("Frame ",Performance.get_monitor(Performance.TIME_FPS),"  calls ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"   tris ",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
    stage.lighting(.94)
    for i in 5: await process_frame
    await shot("night")
    stage.lighting(0.)
    db.player=Vector2(0.,-11.)
    stage.pitch=14.
    stage._resolve_pose()
    stage.snap_view()
    for i in 5:await process_frame
    await shot("lookout")
    quit()
func shot(tag):
    await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_png(out+tag+".png")

