extends SceneTree

const Stage := preload("res://world/stage.gd")
const State := preload("res://runtime/state.gd")
const Region := preload("res://world/regions/region.gd")
var stage := Stage.new()
var db := State.new()
var life
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var checks := 0
var failed := 0


func _initialize() -> void:
    start.call_deferred()


func expect(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failed += 1
        push_error(label)


func start() -> void:
    if not output.ends_with("/target/regions"):
        printerr("Copy the island to target/regions/island first.")
        stage.free()
        quit(1)
        return
    var issue := db.setup(output.path_join("qa-%s-%s" % [Time.get_ticks_usec(),randi()]))
    if issue:
        printerr(issue)
        stage.free()
        quit(1)
        return
    root.add_child(stage)
    stage.setup(db)
    stage.light.focus(7.,false)
    life = stage.ecology
    var args := OS.get_cmdline_user_args()
    var sample := {}
    for x in range(-24,25):
        for z in range(-21,31):
            var spot := Vector2(x+.213,z+.014)
            sample[spot] = [stage.bay.ground_height(spot),stage.bay.can_walk(spot)]
    for style: String in Region.IDS:
        if args.has("single") and not args.has(style):
            continue
        stage.bay.set_region(style)
        stage.lighting(.0)
        stage.weather.set_weather("Clear")
        verify(style,sample)
        if args.has("gallery"):
            await photo(style,Vector3(.0,1.509,-14.139),Vector3(.0,1.594,-31.625))
        if args.has("village"):
            await photo(style+"_village",Vector3(.33,5.311,11.673),Vector3(.0,.931,3.693))
        if args.has("gardens"):
            await photo(style+"_garden",Vector3(-9.556,4.346,9.711),Vector3(-10.711,.537,.249))
        if args.has("shore"):
            await photo(style+"_shore",Vector3(-4.44,4.758,-11.16),Vector3(.18,-.221,-17.429))
        if args.has("night"):
            stage.lighting(.946)
            await photo(style+"_night",Vector3(.0,1.544,-14.119),Vector3(.0,1.471,-31.625))
        if args.has("snow"):
            stage.lighting(.0)
            stage.weather.set_weather("Snow")
            await photo(style+"_snow",Vector3(.0,1.919,-14.132),Vector3(.0,1.451,-31.625))
        if args.has("rain"):
            stage.lighting(.374)
            stage.weather.set_weather("Rain")
            await photo(style+"_rain",Vector3(.0,1.919,-14.132),Vector3(.0,1.451,-31.625))
    stage.bay.set_region("missing")
    expect(stage.bay.region=="bay" and stage.bay._seascape._native,"Unknown ID returns to bay")
    expect(stage.bay._region._district.get_child_count()==0,"No old meshes")
    if args.has("travel"):
        await travel()
    await preload("res://release_stage.gd").finish(self, stage, db)
    print("REGIONS ",checks-failed,"/",checks)
    quit(1 if failed else 0)


func verify(style: String, sample: Dictionary) -> void:
    var land := stage.bay
    expect(land.region==style,"Active region")
    expect(land._seascape._native==(style=="bay"),"Default lighthouse visibility")
    var marker := Region.landmark(style)
    expect(marker is MeshInstance3D and marker.mesh.get_surface_count()==1,"Thumbnail mesh")
    print(style," local bounds ",marker.mesh.get_aabb())
    marker.free()
    var count := land._region._district.get_child_count()
    land.set_region(style)
    expect(land._region._district.get_child_count()==count,"Repeated selection")
    for p: Vector2 in sample:
        expect(land.ground_height(p)==sample[p][0] and land.can_walk(p)==sample[p][1],"Unchanged coastline")
    for x in range(-19,20):
        for z in range(-15,16):
            var spot := Vector2(x,z)
            expect(land.can_walk(spot) and land.ground_height(spot)==.0,"Flat gameplay area")
    expect(land.Pieces.region_id==Region.IDS.find(style),"Prop shade")
    var water: ShaderMaterial = land.get_node("Tide").material_override
    expect(water.get_shader_parameter("harbour_reflections")==true,"Reflections enabled")
    expect(water.get_shader_parameter("region_id")==Region.IDS.find(style),"Correct reflection")
    var cape: Vector3 = land.Archipelago.HEADLAND if style=="bay" else Region.ANCHOR
    expect(water.get_shader_parameter("landmark_position")==Vector2(cape.x,cape.z),"Projection aligned to cape")
    var atlas: Texture2D = water.get_shader_parameter("harbour_map")
    expect(atlas and atlas.get_size()==Vector2(512,1024),"Reflection atlas bound")
    expect(land._region._cars.size()==(2 if style=="alpine" else 0),"Only Alpine has moving cable cars")


func photo(label: String, eye: Vector3, aim: Vector3) -> void:
    stage.camera.position = eye
    stage.camera.look_at(aim)
    stage.light.focus(eye.distance_to(aim),false)
    for _k in 11:
        await RenderingServer.frame_post_draw
    var shot := root.get_texture().get_image()
    expect(shot.save_png(output.path_join(label+".png"))==OK,label)
    print("CAPTURE ",label," ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)," draws")


## Check the weather cover, habitat and sky on real Rust-validated island changes.
func travel() -> void:
    var climate := stage.weather
    var sky := stage.light.atmosphere
    var terrace := Vector2(14.,6.)
    var flower := Vector2(-3.,1.)
    var dock := Vector2(11.5,6.5)
    var start_at := Vector2(.0,5.)
    var old := db.area
    stage.lighting(.147)
    for style: String in ["coral","alpine","autumn","mist","bay"]:
        var key: String = "bay_"+db.native.uid()
        var house: String = db.native.uid()
        var patch := {
            "islands":{key:{"name":"Test "+style,"style":style}},
            "put":[db.create("roof","",terrace,.0,0,key),
                db.create("flowers","",flower,.0,0,key),
                db.create("house",house,Vector2(7.,-5.),.0,0,key)],
            "tiles":{key+":11:6":{"kind":"path","style":2}}
        }
        var issue := db.change(patch)
        expect(issue.is_empty(),"Create "+style+" "+issue)
        if issue:
            return
        climate.set_weather("Snow" if style=="alpine" else "Rain")
        stage.arrive(key,start_at,.0)
        await RenderingServer.frame_post_draw
        expect(stage.bay.visible and stage.bay.region==style,"Arrive "+style)
        expect(sky.get_shader_parameter("region_id")==Region.IDS.find(style),"Sky "+style)
        expect(not stage.nodes.has("cottage") and stage.nodes.has(house),"No stale models")
        expect(climate._active and climate.is_sheltered(terrace),"Roof on new island")
        expect(not climate.is_sheltered(Vector2(-4.14,.32)),"No stale roof from Landside")
        expect(is_equal_approx(stage.altitude(dock),.013),"Active path raised")
        expect(life.visible and life.habitat.blooms.size()==1,"New habitat")
        if life.habitat.blooms.size()==1:
            var point: Vector3 = life.habitat.blooms[0]
            expect(Vector2(point.x,point.z)==flower,"Butterflies follow local flowers")
        stage.arrive(house,Vector2(.0,2.),PI)
        await RenderingServer.frame_post_draw
        expect(not stage.bay.visible and not life.visible and not life.is_processing(),"No wildlife indoors")
        expect(not climate._active and not climate._drops.visible,"No indoor weather")
        expect(sky.get_shader_parameter("region_id")==0,"Neutral sky in rooms")
        stage.arrive(key,start_at,.0)
        await RenderingServer.frame_post_draw
        expect(stage.bay.region==style and climate._active and life.visible,"Recover island settings")
        stage.arrive(old,start_at,.0)
        await RenderingServer.frame_post_draw
        expect(stage.bay.region=="bay" and stage.nodes.has("cottage") and not stage.nodes.has(house),"Home")
        expect(climate._active and not climate.is_sheltered(terrace),"Remove cover when changing islands")
        expect(climate.is_sheltered(Vector2(-4.14,.32)),"Cottage restored")
        expect(life.visible and life.habitat.blooms.size()>1,"Original habitat restored")
        print("TRAVEL ",style," complete")
    climate.set_weather("Clear")

