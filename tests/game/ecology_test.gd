extends SceneTree
## Real seeded scenery, validated placements, camera cuts and deterministic
## wildlife sequences. The optional gallery flag writes the art checks too.

const State := preload("res://runtime/state.gd")
const Stage := preload("res://world/stage.gd")
const Wildlife := preload("res://world/ecology/ecology.gd")
const Piper := preload("res://world/ecology/sanderling.gd")
const Habitat := preload("res://world/ecology/habitat.gd")
const Config := preload("res://config/game_config.gd")
const DT := 1./60.
var db := State.new()
var stage := Stage.new()
var config := Config.new()
var life: Wildlife
var checks := 0
var failures := 0
var gallery := false
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")


func _initialize() -> void:
    start.call_deferred()


func expect(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        push_error(label)


func start() -> void:
    if not output.ends_with("/target/ecology"):
        output = output.path_join("target/ecology")
    DirAccess.make_dir_recursive_absolute(output)
    var profile := output.path_join("qa-%s-%s" % [Time.get_ticks_usec(),randi()])
    gallery = OS.get_cmdline_user_args().has("gallery") and DisplayServer.get_name()!="headless"
    var issue := db.setup(profile)
    if issue:
        printerr(issue)
        stage.free()
        config.free()
        quit(1)
        return
    root.add_child(config)
    config.use_profile(profile)
    root.add_child(stage)
    stage.ecology._rng.seed = 24371
    stage.bay._seascape._flight_rng.seed = 41903
    stage.setup(db)
    life = stage.ecology
    life.set_process(false)
    stage.light.focus(4.,false)
    expect(life.visible and life.birds.size()==3,"Three shoreline patrols")
    expect(life.habitat.blooms.size()>=3,"Unobstructed flowers")
    expect(life.shoal.multimesh.instance_count==40,"One shared school field")
    expect(life.birds[0].body.mesh.get_surface_count()==1,"Single-surface bird")
    expect(life.butterflies[0].mesh.get_surface_count()==1,"Single-surface butterfly")
    await shore()
    scenery_flight()
    await flowers()
    await visitor()
    clearance()
    await small_insects(profile)
    var voices := states()
    stage.free()
    config.free()
    life = null
    db = null
    # Both weather loops start and stop in a single tick. AudioServer owns
    # their playbacks until a later mix, independent of the display clock.
    # Track only instance IDs so the test cannot keep a decoder alive.
    var deadline := Time.get_ticks_msec() + 2000
    for voice in voices:
        while is_instance_id_valid(voice) and Time.get_ticks_msec() < deadline:
            await process_frame
        expect(not is_instance_id_valid(voice), "Weather playback released after stopping")
    print("ECOLOGY QA ",checks-failures,"/",checks)
    quit(1 if failures else 0)


func photo(label: String, eye: Vector3, aim: Vector3) -> void:
    if not gallery:
        return
    stage.camera.position = eye
    stage.camera.look_at(aim)
    stage.light.focus(eye.distance_to(aim),false)
    if label=="visitor":
        stage._occlusion(1.)
    for _n in 9:
        await RenderingServer.frame_post_draw
    var img := root.get_texture().get_image()
    expect(img.save_png(output.path_join(label+".png"))==OK,label)
    print("CAPTURE ",label)


func shore() -> void:
    var bird := life.birds[0]
    var perch := bird.position
    var start := Vector2(perch.x,perch.z)
    bird.forage(.13,Vector2.ZERO)
    await photo("sandpiper",perch+Vector3(.84,.589,1.37),perch+Vector3(.0,.206,.0))
    await photo("silversides",Vector3(-4.16,3.12,-19.96),Vector3(-4.24,-.83,-25.16))
    var safe := true
    for flyer in life.birds:
        expect(flyer.route.size()>15,"The beach offers a range of safe feeding spots")
        for point: Vector2 in flyer.route:
            safe = safe and stage.bay.can_walk(point) and (absf(point.x)>19.54 or absf(point.y)>15.54)
    expect(safe,"All shoreline feeding spots stay off the building rectangle")
    var person := start+Vector2(0.,.864)
    for i in 16:
        bird.forage(DT,person)
    expect(bird.state == Piper.FLY and bird.position.y>perch.y+.5,"Approach triggers flight")
    expect(bird.body.get_instance_shader_parameter("pose").y>.85,"Wings open")
    await photo("takeoff",bird.position+Vector3(1.46,.497,1.638),bird.position+Vector3(0.,.18,.0))
    for i in 94:
        bird.forage(DT,person)
    expect(bird.state==Piper.REST and bird.position.distance_to(perch)>1.74,"Lands at another feeding spot")
    expect(is_equal_approx(bird.position.y,stage.bay.ground_height(Vector2(bird.position.x,bird.position.z))),"Landing height")
    var clips := 0
    var feeders := 0
    for flyer in life.birds:
        var destinations := {}
        for frame in 2340:
            flyer.forage(DT,Vector2.ZERO)
            if flyer.state == Piper.REST:
                destinations[flyer.stop] = true
            var p := flyer.position
            if absf(p.x)<19.46 and absf(p.z)<15.46:
                clips += 1
            if p.y+.002<stage.bay.ground_height(Vector2(p.x,p.z)):
                clips += 1
            if flyer.body.get_instance_shader_parameter("pose").x>.85:
                feeders += 1
        expect(destinations.size()>=5,"Forages at varied spots along the shore")
    expect(clips==0,"No terrain or building intersections in 117 simulated patrol seconds")
    expect(feeders>80,"Foraging pecks")


func scenery_flight() -> void:
    var arch := stage.bay._seascape
    var bird: Node3D = arch._birds[0]
    var cells := {}
    for i in 330:
        arch._process(.066)
        cells[bird.position.snapped(Vector3.ONE*.5)] = true
    expect(cells.size()>22,"Gulls vary position and height across the bay")
    expect(arch._meadow_wings.multimesh.instance_count==arch.MEADOWS.size(),
        "Meadow butterflies share one animated mesh batch")


func flowers() -> void:
    var point := life.habitat.blooms[0]
    var at := Vector2(point.x,point.z)
    var wing := life.butterflies[0]
    for _n in 52:
        life._process(DT)
    await photo("nectar",point+Vector3(-.01,.687,1.076),point+Vector3(.089,.041,.05))
    var original := wing.position
    for _n in 39:
        wing.flutter(point,at,DT)
    expect(wing.position.y>1.85 and original.distance_to(wing.position)>.91,"Butterfly lifts above a walker")
    for _n in 145:
        wing.flutter(point,Vector2.INF,DT)
    expect(wing.position.y<1.24,"Return to flower")
    var feeding := {}
    var furthest := 0.
    for _n in 2100:
        wing.flutter(point,Vector2.INF,DT)
        if wing.get_instance_shader_parameter("rest")>.98:
            feeding[wing.position.snapped(Vector3.ONE*.025)] = true
        furthest = maxf(furthest,wing.position.distance_to(point))
    expect(feeding.size()>=4 and furthest<1.3,"Fluttering stays near the bloom and settles in different spots")
    var place := wing.position
    wing.flutter(point,at,0.)
    expect(wing.position==place,"Zero butterfly speed freezes flight")
    var id := ""
    for key: String in stage.boxes:
        var v: Vector3 = stage.boxes[key].center
        if at.distance_squared_to(Vector2(v.x,v.z))<.001:
            id = key
            break
    expect(not id.is_empty(),"Real flower anchor")
    var o: Dictionary = db.objects[id].duplicate(true)
    o.x = 14.
    o.z = 6.
    var reason := db.change({"put":[o]},true)
    expect(reason.is_empty(),"Move flower "+reason)
    expect(not life.habitat.blooms.has(point),"Moved patch no longer attracts wildlife at old location")
    expect(db.undo().is_empty() and life.habitat.blooms.has(point),"Undo restores flower anchor")
    var parcel: Dictionary = db.objects[id].duplicate(true)
    parcel.packed = true
    expect(db.change({"put":[parcel]},true).is_empty(),"Pack an island flower patch")
    expect(stage.boxes[id].packed and not life.habitat.blooms.has(point) and not life.habitat.blooms.is_empty(),
        "A parcel stays an obstacle without interrupting the other flowers")
    expect(db.undo().is_empty() and life.habitat.blooms.has(point),"Unpacking restores the bloom")
    life.set_process(false)


func visitor() -> void:
    stage.settle("reading")
    stage.snap_view()
    for _n in 160:
        stage.tick(DT,Vector2.ZERO,false)
        life._process(DT)
    expect(life.visit_state==Wildlife.AWAY,"No immediate arrival")
    for _n in 216:
        stage.tick(DT,Vector2.ZERO,false)
        life._process(DT)
    expect(life.visit_state==Wildlife.VISITING and life.guest.visible,"Patient bench visitor")
    var p := stage.player.position
    await photo("visitor",p+Vector3(-.914,1.877,4.149),p+Vector3(.468,.614,.488))
    await photo("visitor_profile",life.guest.position+Vector3(-.727,.397,1.052),
        life.guest.position+Vector3(.021,.208,.0))
    var hits := 0
    for i in 101:
        var pos := Habitat.flight_at(life._landing,life._bearing,i/100.)
        for item: Dictionary in stage.boxes.values():
            if item.box.grow(.413).has_point(item.inv*pos):
                hits += 1
    expect(hits==0,"Entire approach clears every prop")
    var next := life.habitat.landing_near(Vector2(p.x,p.z),stage.player.rotation.y,life._rng,life._recent_landings)
    expect(not next.is_empty() and next[0].distance_to(life._landing)>.74,"A second visit to the same bench chooses a different landing")
    stage.stand()
    for i in 14:
        life._process(DT)
    expect(life.visit_state==Wildlife.LEAVING,"Exit on standing")
    for i in 95:
        life._process(DT)
    expect(life.visit_state==Wildlife.AWAY and not life.guest.visible,"Flight completes")
    var costs := []
    for i in 360:
        var t := Time.get_ticks_usec()
        life._process(DT)
        costs.append(Time.get_ticks_usec()-t)
    costs.sort()
    print("Wildlife CPU median ",costs[180]," us, p95 ",costs[342]," us")


func clearance() -> void:
    var center := Vector2(14.,6.)
    var base := Vector3(14.,stage.altitude(center),6.)
    var dir := Vector2(1.183,1.411).normalized()
    expect(life.habitat.flight_clear(base,dir),"Open flight lane")
    stage.arrive("bay",center-Vector2(1.183,1.411),.0)
    life._cooldown = .0
    for _n in 1420:
        life._process(DT)
    expect(life.visit_state==Wildlife.VISITING,"Quiet standing visitor")
    var landing := Vector2(life._landing.x,life._landing.z)
    var roof := db.create("roof","ecology_roof",landing)
    var reason := db.change({"put":[roof]},true)
    expect(reason.is_empty(),"Create roof "+reason)
    expect(not life.habitat.flight_clear(life._landing,life._bearing),"Roof blocks landing")
    expect(not life.guest.visible,"No bird remains through a new build")
    expect(db.undo().is_empty() and life.habitat.flight_clear(base,dir),"Undo restores lane")
    var wall := db.create("wall","ecology_wall",center+dir*.425,.723)
    reason = db.change({"put":[wall]},true)
    expect(reason.is_empty(),"Create rotated wall "+reason)
    expect(not life.habitat.flight_clear(base,dir),"Off-axis wall blocks landing")
    expect(db.undo().is_empty(),"Remove wall")
    life.set_process(false)


func small_insects(profile: String) -> void:
    var h := life.habitat
    var batch := life.insects
    stage.vanish.clear()
    stage.lighting(0.)
    stage.light.set_quality(3)
    var patches := h.ant_trails+h.cricket_sites+h.ladybird_sites
    var spaced := true
    for i in patches.size():
        for j in i:
            spaced = spaced and patches[i].distance_to(patches[j])>2.6
    expect(spaced,"Crickets, ladybirds and ant trails have separate territories")
    for group: MultiMeshInstance3D in [batch.flies,batch.ladybirds,batch.ants,batch.crickets]:
        var mesh := group.multimesh.mesh
        expect(mesh is ArrayMesh and mesh.get_surface_count()==1 and mesh.get_aabb().size.y>.05,
            "%s have a single sculpted surface" % group.name)
    var bud := h.blooms[0]
    await inspect_insects(Vector2(bud.x+1.7,bud.z),[batch.flies])
    # Patches move when the island layout changes. Stand near the actual
    # habitats so both species fall inside the insect viewing radius.
    var leaf: Vector3 = h.ladybird_sites[1]
    await inspect_insects(Vector2(leaf.x,leaf.z),[batch.ladybirds])
    var picnic: Vector3 = h.ant_trails[1].lerp(h.cricket_sites[1],.5)
    await inspect_insects(Vector2(picnic.x,picnic.z),[batch.ants,batch.crickets])
    stage.snap_view()
    await photo("insect-meadow",stage.camera.position,stage.look)
    stage.zoom = 5.2
    stage.pitch = 43.
    stage.snap_view()
    await photo("insect-walk",stage.camera.position,stage.look)
    if not batch.ants.homes.is_empty():
        var trail := batch.ants.homes[0]
        await photo("ant-trail",trail+Vector3(.41,1.02,1.28),trail)
        var key := "bay:%d:%d" % [floori(trail.x),floori(trail.z)]
        var issue := db.change({"tiles":{key:{"kind":"water","style":0}}},true)
        expect(not issue and not h.ant_trails.has(trail),"A stream displaces a trail even on a level tile")
        if not issue:
            expect(not db.undo() and h.ant_trails.has(trail),"Undo restores the same trail")
    life.set_process(false)
    insect_motion()
    await cricket_escape()
    stage.lighting(.96)
    life._process(DT)
    expect(batch.visible and batch.crickets.visible and not batch.flies.visible and
        not batch.ladybirds.visible and not batch.ants.visible,"Only crickets stay out after dark")
    stage.lighting(0.)
    life._process(DT)
    var override := profile.path_join(Config.STOCK_PATCH)
    var file := FileAccess.open(override,FileAccess.WRITE)
    file.store_string("[world.wildlife]\ninsects = false\nbutterfly_speed = 0.0\ncricket_flee_radius = 0.0\n")
    file.close()
    config._poll(true)
    var wing := life.butterflies[0]
    var at := wing.position
    life._process(DT)
    expect(not batch.visible and wing.visible and wing.position==at,"Config disables small insects and freezes local butterflies independently")
    expect(batch.cricket_flee_radius==0.,"Reload the cricket reaction distance")
    DirAccess.remove_absolute(override)
    config._poll(true)
    stage.arrive("bay",Vector2(0.,27.),0.)
    life._process(DT)
    expect(not batch.visible,"Distant insect habitat does not submit a batch")
    life.set_process(false)


func inspect_insects(point: Vector2, groups: Array) -> void:
    stage.arrive("bay",point,0.)
    life.insects.refresh()
    life._process(DT)
    for group: MultiMeshInstance3D in groups:
        expect(group.visible and group.multimesh.visible_instance_count>0,"Nearby "+group.name)
        if not gallery or not group.visible: continue
        var insect := group.multimesh.get_instance_transform(0)
        var aim := insect.origin+Vector3.UP*(0. if group==life.insects.flies else .06)
        await photo(group.name.to_lower(),aim+insect.basis*Vector3(.39,.41,.51),aim)


func insect_motion() -> void:
    var insects := life.insects
    var ants := insects.ants.multimesh
    var crickets := insects.crickets.multimesh
    var closest := INF
    var separation := INF
    var stepped := false
    var jumped := false
    var landed := false
    for q in 4:
        stage.light.quality = q
        life._process(DT)
        var total := ants.visible_instance_count+crickets.visible_instance_count
        total += insects.flies.multimesh.visible_instance_count+insects.ladybirds.multimesh.visible_instance_count
        expect(total<=[7,10,13,15][q] and ants.visible_instance_count>0,"Insect quality budget")
    if ants.visible_instance_count<3 or crickets.visible_instance_count<1:
        expect(false,"The picnic lawn has a trail and a cricket")
        return
    # The dummy renderer discards MultiMesh buffers. Inspect the actual
    # submitted positions and pigments in every windowed run, gallery or not.
    if DisplayServer.get_name()=="headless":
        return
    var first := ants.get_instance_transform(0).origin
    var colors := {}
    for i in 3:
        colors[ants.get_instance_custom_data(i).to_html(false)] = true
    expect(colors.size()==3,"Three distinct ant coats on the trail")
    for frame in 1200:
        life._process(DT)
        var cricket := crickets.get_instance_transform(0).origin
        var height := cricket.y-stage.altitude(Vector2(cricket.x,cricket.z))
        jumped = jumped or height>.18
        landed = landed or (jumped and absf(height)<.001)
        stepped = stepped or first.distance_to(ants.get_instance_transform(0).origin)>.4
        for i in ants.visible_instance_count:
            var ant := ants.get_instance_transform(i).origin
            separation = minf(separation,ant.distance_to(cricket))
            for j in i:
                closest = minf(closest,ant.distance_to(ants.get_instance_transform(j).origin))
    expect(stepped and closest>.30,"Foragers walk without overlapping for 20 seconds")
    expect(jumped and landed and separation>1.5,"Crickets hop and land clear of the trail")


func cricket_escape() -> void:
    var h := life.habitat
    var batch := life.insects
    batch.resettle(h.cricket_sites)
    var site := h.cricket_sites[0]
    var cricket := batch._hoppers[site]
    var origin := cricket.point
    stage.arrive("bay",origin+Vector2(-.43,-1.9),0.)
    life._process(DT)
    expect(cricket.point==origin and cricket.lift==0.,"Cricket waits outside the alarm distance")
    for i in 20:
        stage.walk(DT,Vector2.DOWN.rotated(stage.yaw),false)
        life._process(DT)
        if cricket.lift>0.: break
    var walker := db.player
    expect(cricket.lift>0. and walker.distance_to(origin)>1.4,"A walking approach immediately startles the cricket")
    for i in 9:
        life._process(DT)
    expect(cricket.lift*cricket.peak>.5,"Alarm jump clears the normal hop height")
    var aim := Vector3(origin.x,.57,origin.y)
    await photo("cricket-escape",aim+Vector3(-3.2,3.3,.52),aim)
    if DisplayServer.get_name()!="headless":
        var model := batch.crickets.multimesh.get_instance_transform(batch.crickets.homes.find(site))
        expect(model.origin.y>.5 and model.basis.z.z>.5,"Cricket mesh faces away and lifts off the grass")
    for i in 18:
        life._process(DT)
    var landing := cricket.point
    expect(cricket.lift==0. and landing.distance_to(walker)>walker.distance_to(origin)+1.3,
        "Escape lands farther from the player")
    for i in 240:
        life._process(DT)
    expect(cricket.point==landing and cricket.lift==0.,"A waiting player blocks the hop back")
    stage.arrive("bay",landing.lerp(origin,.63),0.)
    for i in 30:
        life._process(DT)
    expect(cricket.point.distance_to(db.player)>landing.distance_to(db.player)+.25,
        "Coming closer again gives chase")
    stage.arrive("bay",origin+Vector2.UP*2.8,0.)
    # Allow up to six seconds for both hops back and their rest intervals.
    for i in 360:
        life._process(DT)
        # Once home the cricket can resume its normal patrol.
        if cricket.point.distance_to(origin)<.01 and cricket.lift==0.:break
    expect(cricket.point.distance_to(origin)<.01 and cricket.lift==0.,"Cricket returns once the route is clear")
    var key := "bay:%d:%d" % [floori(landing.x),floori(landing.y)]
    var issue := db.change({"tiles":{key:{"kind":"water","style":0}}},true)
    expect(not issue and not h.cricket_lane(site,origin,landing),"A new stream blocks the escape")
    if not issue:
        var diverted := batch._hoppers[site]
        for i in 30:
            diverted.advance(DT,walker,batch.cricket_flee_radius,h)
        expect(diverted.point.distance_to(walker)>origin.distance_to(walker) and
            h.cricket_lane(site,origin,diverted.point),"A startled cricket finds a dry alternative")
        expect(not db.undo() and h.cricket_lane(site,origin,landing),"Undo reopens the escape route")
    life.set_process(false)


func states() -> Array[int]:
    var voices: Array[int] = []
    for q in 4:
        stage.light.quality = q
        life._process(DT)
        expect(life.shoal.multimesh.visible_instance_count==[20,30,30,40][q],"Shoal quality")
    db.settings.ambience = .57
    for mode: String in ["Rain", "Snow"]:
        stage.weather.set_weather(mode)
        var speaker: AudioStreamPlayer = stage.weather._audio
        var playback := speaker.get_stream_playback() if speaker.playing else null
        expect(playback != null, mode + " weather loop starts")
        if playback:
            voices.append(playback.get_instance_id())
        life._process(DT)
        if mode == "Rain":
            expect(not life.butterflies[0].visible and not life.birds[0].visible and not life.insects.visible,"Shelter from rain")
        else:
            expect(not life.butterflies[0].visible and life.birds[0].visible,"Cold weather behaviour")
    stage.weather.set_weather("Clear")
    stage.lighting(.96)
    life._process(DT)
    expect(not life.butterflies[0].visible and not life.birds[0].visible,"Roost after dark")
    stage.lighting(.0)
    stage.editing = true
    life._process(DT)
    expect(not life.visible,"No wildlife in build view")
    stage.editing = false
    root.disable_3d = true
    life._process(DT)
    expect(not life.visible,"Hidden in full-screen work views")
    root.disable_3d = false
    db.settings.wildlife = false
    life._process(DT)
    expect(not life.visible,"Respect wildlife setting")
    expect(not stage.bay._seascape._birds[0].visible,"Wildlife preference also hides distant gulls")
    db.settings.wildlife = true
    life._process(DT)
    expect(life.visible and life.birds[0].visible,"Resume outdoors")
    stage.arrive("cottage",Vector2(-1.,2.),PI)
    expect(not life.visible and not life.is_processing(),"Indoors")
    stage.arrive("bay",Vector2(.16,4.95),0.)
    expect(life.visible and life.is_processing(),"Resume on return")
    return voices
