extends SceneTree
## Capture comparison pairs and time the reflection branch on the real Stage.
const Stage := preload("res://world/stage.gd")
const State := preload("res://runtime/state.gd")
const PASS_FRAMES := 270
const WARM_UP := 84
const VIEWS := {
    "lighthouse":["bay",.0,Vector3(.15,2.061,-16.54),Vector3(.0,.81,-31.27)],
    "harbour":["coral",.127,Vector3(1.8,2.49,-17.741),Vector3(.474,.49,-31.418)],
    "maple":["autumn",.845,Vector3(.23,2.974,-18.138),Vector3(.273,.462,-30.172)],
    "inlet":["mist",.936,Vector3(2.712,2.563,-16.604),Vector3(.14,.23,-30.315)],
    "mountains":["alpine",.021,Vector3(-7.664,3.236,-17.254),Vector3(.516,.216,-29.75)],
    "pier":["bay",.611,Vector3(6.933,1.264,24.341),Vector3(1.64,-.192,26.847)],
    "sloop":["bay",.028,Vector3(-10.63,1.279,-21.735),Vector3(-13.56,.119,-29.71)],
    "grazing":["autumn",.632,Vector3(-18.52,.931,-18.523),Vector3(-.19,.712,-30.871)],
    "shore":["mist",.374,Vector3(.079,4.781,-17.82),Vector3(.12,-.224,-25.93)]
}
var db := State.new()
var stage := Stage.new()
var water: ShaderMaterial
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var report := {}


func _initialize() -> void:
    start.call_deferred()


func start() -> void:
    if not output.ends_with("/target/regions"):
        printerr("Use a scratch copy under target/regions/island")
        stage.free()
        quit(1)
        return
    var issue := db.setup(output.path_join("qa-%s-%s" % [Time.get_ticks_usec(),randi()]))
    if issue:
        printerr(issue)
        stage.free()
        quit(1)
        return
    var args := OS.get_cmdline_user_args()
    db.settings.quality = 2
    root.add_child(stage)
    stage.setup(db)
    stage.snap_view()
    water = stage.bay.get_node("Tide").material_override
    if not water.get_shader_parameter("harbour_reflections"):
        push_error("Water shader was not bound")
        stage.free()
        quit(1)
        return
    if args.has("bench"):
        DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
        Engine.max_fps = 0
        RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
        report = {
            "resolution":str(root.size),"gpu":RenderingServer.get_video_adapter_name(),
            "renderer":RenderingServer.get_current_rendering_method(),"quality":2,
            "pass_frames":PASS_FRAMES,"warmup_frames":WARM_UP,"engine":Engine.get_version_info().string
        }
        print("HARBOUR BENCH ",report)
        await bench("spawn")
        for view in ["maple","shore"]:
            frame(view)
            await bench(view)
        var f := FileAccess.open(output.path_join("water_times.json"),FileAccess.WRITE)
        f.store_string(JSON.stringify(report,"  "))
        f.close()
        RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),false)
    for id: String in VIEWS:
        if args.has("gallery") or args.has(id):
            frame(id)
            for enabled in [false,true]:
                water.set_shader_parameter("harbour_reflections",enabled)
                for _k in 12:
                    await RenderingServer.frame_post_draw
                var shot := root.get_texture().get_image()
                shot.save_png(output.path_join(id+("_after" if enabled else "_before")+".png"))
            print("PAIR ",id)
    await preload("res://release_stage.gd").finish(self, stage, db)
    quit()


func frame(id: String) -> void:
    var item: Array = VIEWS[id]
    stage.bay.set_region(item[0])
    stage.lighting(item[1])
    stage.camera.position = item[2]
    stage.camera.look_at(item[3])
    stage.light.focus(12.,false)


func stats(values: Array) -> Dictionary:
    values.sort()
    var sum := .0
    for x in values:
        sum += x
    return {"median":snappedf(values[floori(values.size()*.5)],.001),
        "p95":snappedf(values[floori(values.size()*.95)],.001),"mean":snappedf(sum/values.size(),.001)}


func bench(tag: String) -> void:
    var vp := root.get_viewport_rid()
    var data := {}
    for enabled in [false,true,true,false]:
        var name := "on" if enabled else "off"
        if not data.has(name):
            data[name] = {"gpu":[],"frame":[],"draws":[]}
        water.set_shader_parameter("harbour_reflections",enabled)
        for _i in WARM_UP:
            await RenderingServer.frame_post_draw
        var previous := Time.get_ticks_usec()
        for _i in PASS_FRAMES:
            await RenderingServer.frame_post_draw
            var now := Time.get_ticks_usec()
            data[name].frame.append((now-previous)*.001)
            previous=now
            data[name].gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
            data[name].draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
    var summary := {}
    for key: String in data:
        summary[key] = {"wall_ms":stats(data[key].frame),"gpu_ms":stats(data[key].gpu),"draws":stats(data[key].draws).median}
    report[tag] = summary
    print(tag," ",summary)
