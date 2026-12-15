extends SceneTree
## Real seeded scenery, validated placements, camera cuts and deterministic
## wildlife sequences. The optional gallery flag writes the art checks too.

const State := preload("res://core/state.gd")
const Stage := preload("res://world/stage.gd")
const Wildlife := preload("res://ecology/ecology.gd")
const Piper := preload("res://ecology/sanderling.gd")
const Habitat := preload("res://ecology/habitat.gd")
const DT := 1./60.
var db := State.new()
var stage := Stage.new()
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
        quit(1)
        return
    root.add_child(stage)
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
    await flowers()
    await visitor()
    clearance()
    var voices := states()
    stage.free()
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
    for flyer in life.birds:
        for point: Vector2 in flyer.route:
            expect(stage.bay.can_walk(point) and (absf(point.x)>19.54 or absf(point.y)>15.54),
                "Patrol perch stays off the building rectangle")
    var person := start+Vector2(0.,.864)
    for i in 16:
        bird.forage(DT,person)
    expect(bird.state == Piper.FLY and bird.position.y>perch.y+.5,"Approach triggers flight")
    expect(bird.body.get_instance_shader_parameter("pose").y>.85,"Wings open")
    await photo("takeoff",bird.position+Vector3(1.46,.497,1.638),bird.position+Vector3(0.,.18,.0))
    for i in 113:
        bird.forage(DT,person)
    expect(bird.state==Piper.REST and bird.position.distance_to(perch)>1.74,"Lands at another feeding spot")
    expect(is_equal_approx(bird.position.y,stage.bay.ground_height(Vector2(bird.position.x,bird.position.z))),"Landing height")
    var clips := 0
    var feeders := 0
    for flyer in life.birds:
        for frame in 1620:
            flyer.forage(DT,Vector2.ZERO)
            var p := flyer.position
            if absf(p.x)<19.46 and absf(p.z)<15.46:
                clips += 1
            if p.y+.002<stage.bay.ground_height(Vector2(p.x,p.z)):
                clips += 1
            if flyer.body.get_instance_shader_parameter("pose").x>.85:
                feeders += 1
    expect(clips==0,"No terrain or building intersections in 81 simulated patrol seconds")
    expect(feeders>80,"Foraging pecks")


func flowers() -> void:
    var point := life.habitat.blooms[0]
    var at := Vector2(point.x,point.z)
    var wing := life.butterflies[0]
    for _n in 52:
        life._process(DT)
    await photo("nectar",point+Vector3(-.01,.687,1.076),point+Vector3(.089,.041,.05))
    var original := wing.position
    for _n in 21:
        life._flutter(0,at,DT)
    expect(wing.position.y>1.85 and original.distance_to(wing.position)>.91,"Butterfly lifts above a walker")
    for _n in 135:
        life._flutter(0,Vector2.ZERO,DT)
    expect(wing.position.y<1.24,"Return to flower")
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
    var roof := db.create("roof","ecology_roof",center)
    var reason := db.change({"put":[roof]},true)
    expect(reason.is_empty(),"Create roof "+reason)
    expect(not life.habitat.flight_clear(base,dir),"Roof blocks landing")
    expect(not life.guest.visible,"No bird remains through a new build")
    expect(db.undo().is_empty() and life.habitat.flight_clear(base,dir),"Undo restores lane")
    var wall := db.create("wall","ecology_wall",center+dir*.425,.723)
    reason = db.change({"put":[wall]},true)
    expect(reason.is_empty(),"Create rotated wall "+reason)
    expect(not life.habitat.flight_clear(base,dir),"Off-axis wall blocks landing")
    expect(db.undo().is_empty(),"Remove wall")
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
            expect(not life.butterflies[0].visible and not life.birds[0].visible,"Shelter from rain")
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
    db.settings.wildlife = true
    life._process(DT)
    expect(life.visible and life.birds[0].visible,"Resume outdoors")
    stage.arrive("cottage",Vector2(-1.,2.),PI)
    expect(not life.visible and not life.is_processing(),"Indoors")
    stage.arrive("bay",Vector2(.16,4.95),0.)
    expect(life.visible and life.is_processing(),"Resume on return")
    return voices
