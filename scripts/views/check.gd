extends SceneTree
## Native checks for the windows with a disposable save and capture area.
const Stage := preload("res://world/stage.gd")
const State := preload("res://runtime/state.gd")
const Views := preload("res://views/windows.gd")
var stage := Stage.new()
var db := State.new()
var output := ProjectSettings.globalize_path("res://../target/godot/views/check").simplify_path()
var checks := 0
var fails := 0


func _initialize() -> void:
    exercise.call_deferred()


func check(ok:bool, message:String) -> void:
    checks += 1
    if not ok:
        printerr("FAIL ",message)
        fails += 1


func save(label:String) -> void:
    for i in 4:
        await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    check(image.save_png(output.path_join(label+".png"))==OK, label)
    print(label)


func aim(eye:Vector3, target:Vector3, angle:=39.8) -> void:
    stage.camera.position = eye
    stage.camera.fov = angle
    stage.camera.look_at(target)


func weather(night:float, mode:String) -> void:
    stage.lighting(night)
    stage.weather.set_weather(mode)
    await process_frame
    await process_frame
    var panes := stage.room_shell.find_children("Glass","MeshInstance3D",true,false)
    check(not panes.is_empty(),"Window panes")
    if panes:
        var glass = panes[0].material_override
        check(glass is ShaderMaterial and glass.shader==Views.WINDOW,"Window shader")
        check(is_equal_approx(glass.get_shader_parameter("evening"),night),"Time follows stage")
        check(glass.get_shader_parameter("weather")==["Clear","Rain","Snow"].find(mode),"Weather follows stage")
        for p in panes:
            check(p.material_override==glass,"One shared window material")
            check(p.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"Direct room illumination")


func exercise() -> void:
    DirAccess.make_dir_recursive_absolute(output)
    var profiles := OS.get_environment("NOOKEN_QA_PROFILES")
    if not profiles.is_absolute_path():profiles=output.path_join("profiles")
    var issue := db.setup(profiles.path_join("windows-%d-%d" % [Time.get_ticks_usec(),randi()]))
    if issue:
        printerr(issue)
        stage.free()
        quit(1)
        return
    root.add_child(stage)
    stage.setup(db)
    stage.arrive("cottage",Vector2(.1,1.1),0.)
    stage.light.set_quality(2)
    await weather(0.,"Clear")
    stage.orbit = .456
    stage.snap_view()
    await save("day")
    stage.orbit = -.566
    stage.snap_view()
    await save("corner")
    stage.orbit = 0.
    stage.snap_view()
    aim(Vector3(1.47,2.49,-1.85),Vector3(3.,1.58,-5.08))
    await save("light")
    aim(Vector3(-2.2,2.45,1.93),Vector3(-6.08,1.53,.0))
    await save("village")
    await weather(.55,"Rain")
    await save("drizzle")
    await weather(1.,"Clear")
    await save("night")
    if not "--proof" in OS.get_cmdline_user_args():
        await more()
    stage.free()
    print("QA checks ",checks," issues ",fails)
    quit(1 if fails else 0)


func more() -> void:
    stage.arrive("printshop",Vector2(0.,.0),0.)
    stage.orbit = .37
    stage.snap_view()
    await weather(.54,"Clear")
    await save("golden")
    for angle in 16:
        stage.orbit = angle*TAU/16.
        stage.pitch = 60. if angle%2 else 16.
        stage.snap_view()
        var hidden := 0
        var seen := 0
        for wall in stage.room_shell.get_children():
            if wall.get_meta("section","") != "window":
                continue
            var glass = wall.get_node("Glass")
            var cut = stage.cut_faces.has(wall.get_meta("normal").round())
            if cut:
                hidden += 1
            else:
                seen += 1
            check(glass.is_visible_in_tree()!=cut,"Glazing follows its cutaway")
        if angle in [3,9,14]:
            await save("orbit%d"%angle)
    stage.arrive("cottage", Vector2(.0,1.1),.0)
    aim(Vector3(-2.2,2.45,1.93),Vector3(-6.08,1.53,.0))
    await save("sunset")
    stage.arrive("bay",Vector2(0.,3.),.0)
    for region:String in Views.REGIONS:
        db.islands["bay_qa"] = {"style":region}
        db.objects.cottage.area = "bay_qa"
        stage.arrive("cottage",Vector2(-2.,-1.),0.)
        await weather(.0,"Clear")
        aim(Vector3(1.47,2.49,-1.85),Vector3(3.,1.58,-5.08))
        await save(region)
        if region=="alpine":
            await weather(.22,"Snow")
            await save("snow")
        stage.arrive("bay",Vector2(0.,3.),0.)
        check(stage.room_shell.get_child_count()==0,"Clean shell after leaving")


