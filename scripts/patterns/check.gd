extends SceneTree
## Use an imported scratch game copied to target/patterns/island.
const Stage := preload("res://world/stage.gd")
const State := preload("res://runtime/state.gd")
const Kit := preload("res://features/patterns/kit.gd")
const Design := Kit.Design
const PLACE := "bay_9820ebfa55b7d5e50efe82035387cad2"
var stage := Stage.new()
var db := State.new()
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var failed := 0
var checks := 0


func _initialize() -> void:
    start.call_deferred()


func expect(condition: bool, label: String) -> void:
    checks += 1
    if not condition:
        failed += 1
        push_error(label)


func start() -> void:
    if not output.ends_with("/target/patterns"):
        printerr("Run on a copy under target/patterns/island.")
        stage.free()
        quit(1)
        return
    var issue := db.setup(output.path_join("test-" + str(Time.get_ticks_usec()) + str(randi())))
    expect(not issue, "Isolated island " + issue)
    if issue or not db.catalog.has("garden_flag"):
        stage.free()
        quit(1)
        return
    for value in Design.Motifs.DESIGNS:
        var doc := Design.new(value)
        expect(Design.valid(value) and doc.data() == value, value.name)
        for _k in 4:
            doc.rotate()
        expect(doc.data() == value, "Full turn matches " + value.name)
    db.settings.quality = 2
    root.add_child(stage)
    stage.setup(db)
    stage.snap_view()
    var patch := []
    for f in [
        ["crest_rug", .02, .55, 1, 1, .173],
        ["studio_sign", 1.35, -.68, 4, 3, -.205],
        ["garden_flag", -1.37, -.683, 0, 0, .145],
        ["fence", 1.35, -1.3, 1], ["fence", -.659, -1.3, 1],
        ["pear_tree", 2.95, -1.768, 1], ["pear_tree", -2.706, -1.565, 3],
        ["bush", 2.894, .08, 1], ["bush", -2.64, -.11, 1],
        ["flowers", -1.71, .306, 1], ["flowers", 1.86, .16, 2],
        ["flowers", -.415, -.818, 1], ["flowers", .377, -.807, 2],
        ["flowers", 1.86, 1.98, 1],
        ["house", -.806, -5.09, 1]
    ]:
        var item := db.create(f[0], "", Vector2(f[1],f[2]), f[5] if f.size()>5 else .0, f[3], PLACE)
        if f.size() > 4:
            item.pattern = Design.Motifs.DESIGNS[f[4]].duplicate(true)
        patch.append(item)
    issue = db.change({"islands":{PLACE:{"name":"Spooling Green","style":"bay"}}, "put":patch})
    expect(not issue, "Display gallery " + issue)
    if issue:
        stage.free()
        quit(1)
        return
    stage.arrive(PLACE,Vector2(.11,3.83),.0)
    stage.player.visible = false
    stage.lighting(.025)
    for entry in stage.visitors.values():
        entry.actor.hide()
    await photo("crest", Vector3(.438,3.018,4.172),Vector3(0,.69,.06))
    await photo("pennant", Vector3(-.726,1.789,1.094),Vector3(-1.375,1.393,-.608))
    await photo("easel", Vector3(.574,1.411,1.073),Vector3(1.32,.831,-.578))
    await photo("pile", Vector3(.263,2.972,1.85),Vector3(.0,.0,.55))
    if OS.get_cmdline_user_args().has("bench"):
        await bench(patch)
    stage.free()
    db.native = null
    var reopened := State.new()
    issue = reopened.setup(db.root)
    expect(not issue, "Reopen native profile " + issue)
    for item in patch.slice(0,3):
        expect(reopened.objects.get(item.id,{}).get("pattern") == item.pattern, "Retained " + item.kind)
    print("Patterns frames ", checks-failed, "/", checks)
    quit(1 if failed else 0)


func photo(label: String, eye: Vector3, aim: Vector3) -> void:
    stage.camera.position = eye
    stage.camera.look_at(aim)
    stage.light.focus(eye.distance_to(aim), false)
    for _k in 8:
        await RenderingServer.frame_post_draw
    var shot := root.get_texture().get_image()
    expect(shot.save_png(output.path_join(label+".png")) == OK, label)


func _stats(values: Array) -> Dictionary:
    values.sort()
    return {"median":snappedf(values[floori(values.size()*.5)],.001),
        "p95":snappedf(values[floori(values.size()*.95)],.001)}


func bench(patch: Array) -> void:
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    Engine.max_fps = 0
    var rid := root.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(rid,true)
    var report := {"resolution":str(root.size), "model":RenderingServer.get_video_adapter_name(),
        "quality":2, "frames":156, "passes":2, "warmup":54}
    stage.camera.position = Vector3(.31,4.394,6.87)
    stage.camera.look_at(Vector3(.0,.62,.12))
    var layer := Node3D.new()
    stage.add_child(layer)
    for j in 4:
        for i in range(-4,5):
            var obj := Kit.make("garden_flag", posmod(i*3+j,6))
            obj.position = Vector3(i*1.1,.0,(float(j)-1.56)*1.35)
            layer.add_child(obj)
            var v: Dictionary = Design.Motifs.DESIGNS[posmod(i+j*9,10)]
            Kit.update_model(db,obj,{"pattern":v})
    var groups := {}
    for count: int in [0,3,36,36,3,0]:
        for o in patch.slice(0,3):
            stage.nodes[o.id].visible = count == 3
        layer.visible = count == 36
        if not groups.has(count):
            groups[count] = {"gpu":[],"wall":[],"draws":[]}
        var group: Dictionary = groups[count]
        for _n in 54:
            await RenderingServer.frame_post_draw
        var last := Time.get_ticks_usec()
        for _n in 156:
            await RenderingServer.frame_post_draw
            var now := Time.get_ticks_usec()
            group.wall.append(.001*(now-last))
            last = now
            group.gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
            group.draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
    for count in groups:
        var g: Dictionary = groups[count]
        report[str(count)] = {"wall_ms":_stats(g.wall),"gpu_ms":_stats(g.gpu),"draws":_stats(g.draws)}
    var panel: Node3D = stage.nodes[patch[1].id]
    var document := Design.new()
    var strokes := []
    for i in 110:
        var t := Time.get_ticks_usec()
        document.begin()
        document.color = i%16
        document.line(Vector2i(0,i%24),Vector2i(23,i%24))
        var image := document.image()
        Kit.preview(panel,image)
        document.finish()
        if i>=10:
            strokes.append((Time.get_ticks_usec()-t)*.001)
        await RenderingServer.frame_post_draw
    report.strokes_ms = _stats(strokes)
    var result := FileAccess.open(output.path_join("timing.json"),FileAccess.WRITE)
    result.store_string(JSON.stringify(report,"  "))
    result.close()
    print("Pattern performance ", report)
    RenderingServer.viewport_set_measure_render_time(rid,false)
