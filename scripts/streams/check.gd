extends SceneTree
## Run only in a complete, imported scratch copy under target/streams/island.
const Streams := preload("res://world/streams/streams.gd")
const Stage := preload("res://world/stage.gd")
const State := preload("res://runtime/state.gd")
const PLACE := "bay_0bbe222f2918af91abc14f29188e2565"
const OTHER := "bay_3de99367f3896abe23d4a573d8671ffe"
const WORKSHOP := "cedar_house"
const SIZE := Vector2i(19,15)
const CROPS := ["meadow","water"]
var stage := Stage.new()
var db := State.new()
var field
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var count := 0
var failed := 0
var args := OS.get_cmdline_user_args()
var report := {}


func _initialize() -> void:
    start.call_deferred()


func expect(condition: bool, label: String) -> void:
    count += 1
    if not condition:
        failed += 1
        push_error(label)


func start() -> void:
    if not output.ends_with("/target/streams"):
        printerr("Use a copy of the game under target/streams/island.")
        stage.free()
        quit(1)
        return
    var issue := db.setup(output.path_join("qa-%s-%s" % [Time.get_ticks_usec(),randi()]))
    if issue:
        printerr(issue)
        stage.free()
        quit(1)
        return
    db.settings.quality = 2
    root.add_child(stage)
    stage.setup(db)
    stage.snap_view()
    field = stage.ground.streams
    issue = db.change({"islands":{PLACE:{"name":"Weavers' Brook","style":"bay"},
        OTHER:{"name":"Foxfield","style":"autumn"}},
        "put":[db.create("house",WORKSHOP,Vector2(-.5,-3.),.0,1,PLACE)]})
    expect(not issue,"Create island "+issue)
    if issue:
        finish()
        return
    stage.arrive(PLACE,Vector2(1.51,2.54),.0)
    expect(not field.visible and not field.is_processing(),"No cost on unpainted land")
    await integration()
    if failed:
        finish()
        return
    if args.has("gallery"):
        await gallery()
    if args.has("bench"):
        await bench()
    finish()


func finish() -> void:
    stage.free()
    # Release the profile's exclusive lock before booting a second bridge.
    db.native = null
    var restored := State.new()
    var issue := restored.setup(db.root)
    expect(not issue,"Reload native save "+issue)
    if not issue:
        expect(restored.area==PLACE and restored.region_style()=="bay","Resume on the custom island")
        for name: String in db.tiles:
            if not name.begins_with(PLACE+":"):
                continue
            expect(restored.tiles.has(name) and int(restored.tiles[name].style)==db.tiles[name].style and
                restored.tiles[name].kind==db.tiles[name].kind,"Saved tile "+name)
    print("STREAMS ",count-failed,"/",count)
    quit(1 if failed else 0)


func tile(group: Dictionary, x: int, z: int, style := 0, kind := "water") -> void:
    group[Vector2i(x,z)] = {"kind":kind,"style":style}


func saved(group: Dictionary, area := PLACE) -> Dictionary:
    var data := {}
    for cell: Vector2i in group:
        data["%s:%d:%d"%[area,cell.x,cell.y]] = group[cell]
    return data


func integration() -> void:
    var group := {}
    for i in 6:
        tile(group,i-3,2,i)
        tile(group,i-3,4,i,"meadow")
    tile(group,-4,2,3,"path")
    tile(group,-4,4,1,"floor")
    var plan := saved(group)
    stage.ground.rebuild(db,plan)
    expect(field.visible and field._tiles.size()==12,"Brush preview local to current floor")
    expect(not db.tiles.has(PLACE+":0:2"),"Preview did not commit")
    expect(stage.ground.mesh.get_faces().size()==12,"Original inlay contains only the two plain tiles")
    stage.ground.rebuild(db)
    expect(not field.visible and not stage.ground.mesh,"Cancelled preview")
    var issue := db.change({"tiles":plan},true)
    expect(not issue,"Paint both beds via native validation "+issue)
    if issue:
        return
    expect(field.visible and field._tiles.size()==12,"Connected batch committed")
    for kind: String in CROPS:
        for style in 6:
            var icon := Streams.preview(kind,style)
            expect(icon.get_child_count()==1,"Catalog thumbnail")
            var strip = icon.get_child(0)
            expect(strip._miniature and strip.visible and strip._plane,"Thumbnail geometry")
            expect(strip._banks.batches.size()>0,"Matching miniature details")
            icon.free()
    for i in 6:
        var p := Vector2(i-2.5,2.5)
        var sound: String = ["water","water","water","stone","wood","wood"][i]
        var height: float = [.002,.002,.002,.063,.074,.074][i]
        expect(field.step(p)==sound,"Step sound "+str(i))
        expect(is_equal_approx(stage.altitude(p),height),"Crossing height "+str(i))
        p.y += 2.
        expect(field.step(p)=="grass" and is_equal_approx(stage.altitude(p),.011),"Meadow surface")
    expect(field.step(Vector2(-3.5,2.5))=="","Keep existing footsteps")
    expect(field.is_processing(),"Ripples active")
    var east := Vector2(1.5,2.5)
    var north := Vector2(2.5,2.5)
    expect(stage.altitude(east+Vector2(.491,.0))>.07 and stage.altitude(east+Vector2(.0,.452))<.01,"Timber along X")
    expect(stage.altitude(north+Vector2(.0,.491))>.07 and stage.altitude(north+Vector2(.452,.0))<.01,"Timber along Z")
    expect(field.step(Vector2(.835,2.51))=="stone","Raised side stone")
    for normal: Vector2i in [Vector2i.RIGHT,Vector2i.LEFT,Vector2i.UP,Vector2i.DOWN]:
        expect(field.joins_path(Vector2i(0,2),normal),"Stones accept all path directions")
        expect(field.joins_path(Vector2i(1,2),normal)==(normal.x!=0),"Timber X joins aligned path")
        expect(field.joins_path(Vector2i(2,2),normal)==(normal.y!=0),"Timber Z joins aligned path")
        expect(not field.joins_path(Vector2i(-1,2),normal),"Path stops at open water")
    expect(field.step(Vector2(.273,2.727))=="water","Wade between stones")
    field._process(1.17)
    expect(not field.is_processing() and not field._paint.get_shader_parameter("wading"),"Ripples expire")
    var expected: PackedByteArray = field._field.get_image().get_data()
    var key := PLACE+":0:2"
    stage.ground.rebuild(db,{key:null})
    expect(field.step(Vector2(.5,2.5))=="" and field._tiles.size()==11,"Eraser preview")
    expect(not db.change({"tiles":{key:null}},true),"Commit erasure")
    expect(not db.undo() and field.step(Vector2(.5,2.5))=="stone","Undo")
    expect(not db.undo(false) and field.step(Vector2(.5,2.5))=="","Redo")
    expect(not db.undo() and field._field.get_image().get_data()==expected,"Undo restores identical flow")
    for bad in [{WORKSHOP+":0:0":{"kind":"water","style":0}}, {WORKSHOP+":0:0":{"kind":"meadow","style":3}},
            {PLACE+":0:0":{"kind":"meadow","style":6}}, {PLACE+":19:15":{"kind":"water","style":2}}]:
        expect(not db.change({"tiles":bad},false,true).is_empty(),"Reject invalid cell")
    stage.weather.set_weather("Snow")
    expect(field._paint.get_shader_parameter("precipitation")==Vector2.DOWN,"Snow cover")
    stage.lighting(.79)
    expect(is_equal_approx(field._paint.get_shader_parameter("evening"),.79),"Dusk")
    stage.weather.set_weather("Rain")
    expect(field._banks.paint.get_shader_parameter("precipitation")==Vector2.RIGHT,"Rain cover")
    field.step(Vector2(-2.5,2.5))
    stage.arrive(WORKSHOP,Vector2(.0,2.),PI)
    await RenderingServer.frame_post_draw
    expect(not field.is_processing() and not field.visible and field._tiles.is_empty(),"No streams in rooms")
    expect(stage.ground.mesh!=null and not stage.weather._active,"Keep house floor and shelter")
    stage.arrive(OTHER,Vector2(1.5,2.5),.0)
    expect(not field.visible and field.step(east)=="","No prior island geometry")
    stage.arrive(PLACE,Vector2(1.5,2.5),.0)
    expect(field.visible and field.step(east)=="wood" and stage.weather._active,"Wet bridges on return")
    stage.weather.set_weather("Clear")
    stage.lighting(.0)
    expect(field._paint.get_shader_parameter("precipitation")==Vector2.ZERO,"Clear restored")
    topology()
    stage.ground.rebuild(db)


func topology() -> void:
    # Every local neighbour mask. Four- and eight-way lines must meet at their
    # shared edges and corners, and placement order cannot alter the current.
    for bits in 256:
        var group := {}
        var backward := {}
        var tiles := {}
        tile(group,0,0,0)
        for n in 8:
            if bits & (1<<n):
                var dir: Vector2 = Streams.Currents.DIR[n]
                tile(group,int(dir.x),int(dir.y),n%6)
        var keys := group.keys()
        keys.reverse()
        for k: Vector2i in keys:
            backward[k] = group[k]
            tiles[k] = group[k].style
        field.rebuild(group)
        expect(field._wet(Vector2(.5,.5)),"centre "+str(bits))
        for key: Vector2i in keys:
            var centre := Vector2(.5,.5)
            var other := Vector2(key)+centre
            for j in 5:
                expect(field._wet(centre.lerp(other,.25*j)),"Connected %s %s"%[bits,key])
        var swapped := Streams.Currents.layout(tiles)
        expect(field._field.get_image().get_data()==swapped.get_data(),"Order independence "+str(bits))
        field.rebuild(backward)
        expect(field._tiles.size()==keys.size(),"Stable count")
    var diagonal := {}
    tile(diagonal,0,0)
    tile(diagonal,1,1)
    field.rebuild(diagonal)
    expect(field.step(Vector2(.944,1.033))=="water","Splash on diagonal corner")
    expect(field.step(Vector2(.58,1.33))=="","Dry grass beside the diagonal")
    field.rebuild({})
    expect(not field.is_processing() and not field.visible,"Clear last cell")
    var invalid := {}
    for pos in [Vector2i(-20,-15),Vector2i(19,14),Vector2i(-18,-16),Vector2i(15,15)]:
        invalid[pos] = {"kind":"water","style":0}
    field.rebuild(invalid)
    expect(not field.visible,"No brush spill beyond build limits")


func mask_actors(visible: bool) -> void:
    stage.player.visible = visible
    stage.ecology.visible = visible
    stage.ecology.set_process(visible)
    for entry in stage.visitors.values():
        entry.actor.visible = false


func show_design(group: Dictionary) -> void:
    var plan := {}
    for name: String in db.tiles:
        if name.begins_with(PLACE+":"):
            plan[name] = null
    plan.merge(saved(group),true)
    var result := db.change({"tiles":plan},true)
    expect(not result,"Paint scenic layout "+result)


func scenic() -> Dictionary:
    var layout := {}
    for x in range(-15,16):
        var z0 := roundi(2.17+.62*cos(.64*x)+1.25*sin(x*.674))
        var code := 2 if x< -1 else (1 if x>3 else 0)
        for dz in range(-1,1):
            tile(layout,x,z0+dz,code)
        for dz in [-2,1]:
            tile(layout,x,z0+dz,posmod(floori(x/2.),6),"meadow")
        if x>0:
            tile(layout,x,z0+2,4 if x<3 else 3,"meadow")
    for x in range(-7,-1):
        for z in range(-1,4):
            if Vector2(x+4.35,z-1.46).length()<2.15:
                tile(layout,x,z,2)
    for z in range(-1,11):
        var deck := z>=1 and z<=3
        tile(layout,-1,z,5 if deck else 0,"water" if deck else "path")
    for x in range(3,6):
        tile(layout,x,2,3)
    return layout


func decor() -> void:
    var put := []
    for entry in [
        ["pear_tree",-4.86,-2.29,2],["cherry_tree",3.79,-2.67,0],
        ["cherry_tree",-5.763,4.537,1],["fir",6.031,.576,3],["fir",-7.056,-2.119,1],
        ["mailbox",1.19,-.09,1],["stone_lantern",-2.179,.428,1],["bush",-4.18,-.64,2],
        ["bush",3.587,-1.19,1],["lamp",2.783,1.163,0],["garden_bench",-3.23,4.739,1],
        ["rock",4.229,.11,0],["fence",3.026,5.874,1],["fence",5.026,5.874,1],
        ["flowers",2.116,.24,2],["flowers",2.962,.19,0],["flowers",-1.703,4.544,4]]:
        var o := db.create(entry[0],"",Vector2(entry[1],entry[2]),.0,entry[3],PLACE)
        var issue := db.change({"put":put+[o]},false,true)
        if issue:
            print("Skipped ",entry," ",issue)
        else:
            put.append(o)
    var result := db.change({"put":put})
    expect(not result,"Set design "+result)


func gallery() -> void:
    stage.table.hide()
    mask_actors(false)
    var design := {}
    for x in range(-8,9):
        var y := roundi(1.675*sin(x*.54))
        tile(design,x,y)
        for z in range(2,4):
            tile(design,x,y+z,posmod(x+4,6),"meadow")
    show_design(design)
    await photo("first",Vector3(.0,5.13,6.3),Vector3(.0,.0,.42))
    for kind: String in CROPS:
        design.clear()
        for i in 6:
            tile(design,(i%3-1)*2,-1 if i<3 else 1,i,kind)
        show_design(design)
        await photo(kind,Vector3(.51,4.086,4.38),Vector3(.5,.0,.53))
    design.clear()
    for x in range(-7,8):
        for z in range(-5,6):
            if Vector2(x*.67,z).length()<3.26:
                tile(design,x,z,2)
    for x in range(-5,6):
        tile(design,x,-1,4)
    for z in range(-4,5):
        if z!=-1:
            tile(design,2,z,3)
    show_design(design)
    await photo("bridge",Vector3(-3.89,3.812,4.529),Vector3(.07,.01,-.22))
    await photo("deck",Vector3(-1.01,.993,1.741),Vector3(-.773,.0,-.369))
    await photo("stones",Vector3(1.483,1.232,3.015),Vector3(2.417,.0,1.134))
    field.step(Vector2(.42,1.418))
    field._process(.24)
    await photo("wake",Vector3(.32,1.409,3.423),Vector3(.426,.0,1.363))
    stage.table.show()
    decor()
    show_design(scenic())
    mask_actors(true)
    stage.arrive(PLACE,Vector2(-.52,2.53),.295)
    stage.lighting(.067)
    await photo("garden",Vector3(1.849,5.294,9.394),Vector3(-.96,.454,1.375))
    await photo("crossing",Vector3(2.951,1.66,5.461),Vector3(-.727,.713,2.297))
    stage.lighting(.822)
    await photo("evening",Vector3(1.849,4.863,9.394),Vector3(-.96,.61,1.375))
    stage.lighting(.16)
    for weather: String in ["Rain","Snow"]:
        stage.weather.set_weather(weather)
        await photo(weather.to_lower(),Vector3(1.849,4.863,9.394),Vector3(-.96,.61,1.375))
    stage.weather.set_weather("Clear")
    stage.arrive(PLACE,Vector2(1.388,2.518),-.731)
    field.step(db.player)
    field._process(.298)
    await photo("wade",Vector3(.422,1.979,5.796),Vector3(1.49,.503,2.516))


func frame(eye: Vector3, aim: Vector3) -> void:
    stage.camera.position = eye
    stage.camera.look_at(aim)
    stage.light.focus(eye.distance_to(aim),false)


func photo(label: String, eye: Vector3, aim: Vector3) -> void:
    frame(eye,aim)
    for _k in 9:
        await RenderingServer.frame_post_draw
    var shot := root.get_texture().get_image()
    expect(shot.save_png(output.path_join(label+".png"))==OK,label)
    print("CAPTURE ",label," ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)," draws")


func bench() -> void:
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    Engine.max_fps = 0
    RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
    report = {"resolution":str(root.size),"gpu":RenderingServer.get_video_adapter_name(),
        "renderer":RenderingServer.get_current_rendering_method(),"quality":2,
        "engine":Engine.get_version_info().string,"pass_frames":175,"warmup_frames":64}
    if not args.has("gallery"):
        decor()
    stage.lighting(.11)
    stage.arrive(PLACE,Vector2(-.52,2.53),.273)
    frame(Vector3(1.849,5.294,9.394),Vector3(-.96,.454,1.375))
    var design := scenic()
    stage.ground.rebuild(db,saved(design))
    await workload("garden",design)
    for profile: String in ["water","flowers","crossings","mixed"]:
        design.clear()
        for x in range(-19,19):
            for z in range(-15,15):
                match profile:
                    "water": tile(design,x,z,1)
                    "flowers": tile(design,x,z,5,"meadow")
                    "crossings": tile(design,x,z,4)
                    "mixed":
                        var choice := posmod(hash(Vector2i(x,z)),12)
                        tile(design,x,z,choice%6,"water" if choice<6 else "meadow")
        stage.ground.rebuild(db,saved(design))
        await workload(profile,design)
    var results := FileAccess.open(output.path_join("timing.json"),FileAccess.WRITE)
    results.store_string(JSON.stringify(report,"  "))
    results.close()
    RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),false)


func stats(values: Array) -> Dictionary:
    values.sort()
    return {"median":snappedf(values[floori(values.size()*.5)],.001),
        "p95":snappedf(values[floori(values.size()*.95)],.001)}


func workload(profile: String, group: Dictionary) -> void:
    var times := {}
    var samples := []
    var stage_samples := []
    var point := Vector2i(-1,2)
    var old: Dictionary = group[point]
    for i in 26:
        group[point] = {"kind":"meadow","style":4} if i%2==0 else old
        var changed := Time.get_ticks_usec()
        field.rebuild(group)
        var elapsed := Time.get_ticks_usec()-changed
        var next := saved(group)
        next[PLACE+":-1:2"] = {"kind":"water","style":1 if i%2==0 else 2}
        changed = Time.get_ticks_usec()
        stage.ground.rebuild(db,next)
        var whole := Time.get_ticks_usec()-changed
        if i>=4:
            samples.append(elapsed*.001)
            stage_samples.append(whole*.001)
        await RenderingServer.frame_post_draw
    field.rebuild(group)
    var summary := {"tiles":group.size(),"rebuild_ms":stats(samples),"floor_rebuild_ms":stats(stage_samples)}
    for enabled in [false,true,true,false]:
        field.visible = enabled
        var label := "on" if enabled else "off"
        if not times.has(label):
            times[label] = {"gpu":[],"wall":[],"draws":[],"triangles":[]}
        for _i in 64:
            await RenderingServer.frame_post_draw
        var last := Time.get_ticks_usec()
        for _i in 175:
            await RenderingServer.frame_post_draw
            var now := Time.get_ticks_usec()
            times[label].wall.append((now-last)*.001)
            last = now
            times[label].gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
            times[label].draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
            times[label].triangles.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
    field.show()
    for k: String in times:
        summary[k] = {"gpu_ms":stats(times[k].gpu),"wall_ms":stats(times[k].wall),
            "draws":stats(times[k].draws).median,"triangles":stats(times[k].triangles).median}
    report[profile] = summary
    print(profile," ",summary)
