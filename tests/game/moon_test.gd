extends "res://qa/ui_test.gd"

const OfficeFixture := preload("res://qa/fixtures/office_location.gd")
## Exercise the installed extension through Travel and real Builder transactions.
const U := preload("res://ui/paint.gd")
const ID := "nooken.moon"
var _render := false
var _quick := false
var _film := false
var _bench := false
var _parked_rover: Dictionary


func _shot(tag: String, clean := false) -> void:
    if not _render: return
    var layers := []
    if clean:
        for node: CanvasLayer in game.find_children("*","CanvasLayer",true,false):
            if node.visible:
                layers.append(node)
                node.hide()
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    image.save_webp(OUT+"moon-"+tag+".webp",true,.94)
    for node: CanvasLayer in layers: node.show()


func _trip(to: String, record := false) -> void:
    var deadline := Time.get_ticks_msec()+(60000 if _film else 9000)
    game.open("islands")
    await create_timer(.32).timeout
    var id := "bay" if to == "island" else to
    var button := game.ui.overlay.find_child("TravelDestination_" + id, true, false) as Button
    if not button or not button.is_visible_in_tree() or button.disabled:
        check(false,"Find Travel destination "+to)
        return
    var from: String = game.locations.current()
    var relay := from == OfficeFixture.kind() or to == OfficeFixture.destination()
    var outbound := from=="island" and to=="moon"
    var frames := PackedFloat64Array()
    var slowest := 0.
    var phase := 0.
    var compilations := int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))
    await click(button)
    # The offline preview supplies its own Travel panel and HUD during playback.
    var hide_hud: bool = _film and game.ui.visible
    if hide_hud: game.ui.hide()
    var start := Time.get_ticks_usec()
    var previous := start
    var sample := 0
    var samples := [.31,.56,.72,.96,1.21] if relay else [.32,.90,1.45,2.19,2.72]
    if outbound: samples = [.32,.82,1.57,2.11,2.82]
    var stage = game.stage
    var animated := stage.travel_director != null
    var orbit: ShaderMaterial
    var home_sky: MeshInstance3D
    var nearest_earth := 0.
    var first_crossing := -1.
    var last_crossing := 0.
    if animated:
        var plugin = game.plugins.plugin(ID)
        check(stage.travel_director == (plugin._relay if relay else plugin._trip),
            "Office uses the relay and the open island uses the rocket (%s to %s)"%[from,to])
        check(not relay or not is_instance_valid(plugin._trip) or not plugin._trip.visible,
            "Keep the rocket out of the Office transfer")
        if relay:
            var pad = stage.travel_director
            check(pad._screen.is_visible_in_tree() and pad._field.is_visible_in_tree()
                and pad._sparks.multimesh.instance_count>0 and pad._sparks.is_visible_in_tree(),
                "The transfer draws the refractive lens, column and ice particles together")
        else:
            orbit = plugin._trip._stars.material_override
            check(orbit.get_shader_parameter("outbound")==outbound,
                "The outbound rocket uses its orbital view and the return uses a passing cloud bank")
            if not outbound:
                home_sky = plugin._trip._home_sky
                check(home_sky.visible and not plugin._trip._lunar_sky.visible,
                    "The return takes over the lunar sky before climbing")
                check(home_sky.material_override.get_shader_parameter("weather")==stage.weather.MODES.find(stage.weather.mode),
                    "The return flight keeps the island weather on Earth")
    var footage := from+"-"+to if relay else to
    while game.busy and Time.get_ticks_msec()<deadline:
        var cover: Variant = orbit.get_shader_parameter("cover") if orbit else null
        if cover is float and cover>.94:
            var crossing: float = orbit.get_shader_parameter("crossing")
            if first_crossing<0.: first_crossing = crossing
            last_crossing = crossing
        if home_sky and home_sky.visible:
            var planet: Vector4 = home_sky.material_override.get_shader_parameter("approach")
            nearest_earth = maxf(nearest_earth, planet.w)
        if _film:
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_jpg(OUT+"moon-%s-%03d.jpg"%[footage,sample],.96)
            sample += 1
        elif _render and not _bench and record and stage.travel_director and sample<samples.size() and stage.travel_director.elapsed>=samples[sample]:
            var tag := (footage if relay else "trip")+str(sample)
            await _shot(tag)
            if sample==2 and not relay:
                var image := Image.load_from_file(OUT+"moon-"+tag+".webp")
                image.resize(96,54,Image.INTERPOLATE_BILINEAR)
                var red := 0
                for y in range(14,40):
                    for x in range(27,70):
                        var px := image.get_pixel(x,y)
                        # Compatibility exposes the paint more brightly than
                        # Forward+. Check the red channel's dominance in both.
                        if px.r>.62 and maxf(px.g,px.b)<.55*px.r: red += 1
                check(red>8,"The warm-up rig leaves the real red rocket visible in space")
            sample += 1
        await process_frame
        if _bench:
            var now := Time.get_ticks_usec()
            var ms := (now-previous)*.001
            if ms>slowest:
                slowest = ms
                phase = (now-start)*.000001
            frames.append(ms)
            previous = now
    if hide_hud: game.ui.show()
    if _bench and animated and frames:
        frames.sort()
        print("MOON draw pipeline compilations during flight ",int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))-compilations)
        print("MOON flight to %s %.2fs p95 %.2f ms max %.2f ms at %.2fs" % [to,(previous-start)*.000001,frames[int(.95*frames.size())],slowest,phase])
    check(not game.busy and game.locations.current() == (OfficeFixture.kind() if to == OfficeFixture.destination() else to), "Travel to " + to)
    if outbound and animated:
        check(first_crossing>=0. and last_crossing-first_crossing>.25,
            "The orbital view advances toward the Moon")
    if home_sky:
        check(nearest_earth>.3 and first_crossing>=0. and not home_sky.visible,
            "Earth grows in the carried sky before clouds cover the landing")
    if relay and animated:
        var pad = game.plugins.plugin(ID)._relay
        check(not pad._screen.is_visible_in_tree() and not pad._sparks.is_visible_in_tree(),
            "Transfer effects stop after landing")
    if to!="moon": check(stage.camera.attributes==stage.light.lens,"Restore the destination camera lens")
    check(animated == (not U.reduced_motion),"Flight respects reduced motion")
    check(not stage.travel_director and stage.player.visible and stage.player.scale.is_equal_approx(Vector3.ONE),
        "Restore the avatar and the camera")
    await create_timer(.3).timeout


func _performance() -> void:
    if not _render: return
    var stage = game.stage
    var start := Time.get_ticks_usec()
    var last := start
    var samples := PackedFloat64Array()
    while last-start < 4000000:
        stage.orbit = float(last-start)*.0000015
        await RenderingServer.frame_post_draw
        var now := Time.get_ticks_usec()
        samples.append((now-last)*.001)
        last = now
    samples.sort()
    print("MOON orbit %s %s %s quality %s FPS %.1f p95 %.2f ms draws %d" % [RenderingServer.get_video_adapter_name(),
        root.size,RenderingServer.get_current_rendering_method(),stage.light.quality,1.e6*samples.size()/(last-start),
        samples[int(.95*samples.size())],Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
    stage.orbit = 0.
    stage.snap_view()


func exercise() -> void:
    var args := OS.get_cmdline_user_args()
    _render = DisplayServer.get_name()!="headless" and "--capture-moon" in args
    _quick = "--quick" in args
    _film = "--film" in args
    _bench = "--bench" in args
    DirAccess.make_dir_recursive_absolute(OUT)
    var path := profile_root().path_join("moon-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
    await boot(path)
    game.force_input = true
    var stage = game.stage
    check(db.area=="bay" and not db.objects.has("moon_home"),"No buildings until the first visit")
    check(game.locations.options().any(func(e):return e.id=="moon"),"Moon is installed")
    if _film and ("--comets" in args or "--earth" in args):
        db.settings.merge({"quality":3,"cinematic":true,"focus":true},true)
        stage.apply_graphics()
        await game.locations.choose("moon")
        for layer: CanvasLayer in game.find_children("*","CanvasLayer",true,false): layer.hide()
        var earth := "--earth" in args
        if earth: stage.surface._heavens._age = -20.
        for mode in (["Clear","Rain","Snow"] if earth else ["Clear"]):
            db.settings.weather = mode
            game.apply_settings()
            var tag := "earth-"+str(mode).to_lower() if earth else "comets"
            var frames := (90 if mode=="Clear" else 240) if earth else 646
            if earth: stage.surface._time = 0.
            for i in frames:
                await RenderingServer.frame_post_draw
                root.get_texture().get_image().save_jpg(OUT+"moon-%s-%03d.jpg"%[tag,i],.985)
                await process_frame
        await done()
        return
    if _film and "--office" in args:
        await game.locations.choose(OfficeFixture.destination())
        await _trip("moon")
        await _trip(OfficeFixture.destination())
        await done()
        return
    await _trip("moon",true)
    if not _film and not "--rover-only" in args and not "--film-highlands" in args and game.plugins.plugin("nooken.office"):
        await _trip(OfficeFixture.destination(),true)
        await _trip("moon",true)
    if _bench:
        await _trip("island")
        await _trip("moon")
    if _film:
        await _trip("island")
        await done()
        return
    if db.area!="@moon":
        print("Moon staging failed ",game.plugins.plugin(ID))
        if game.plugins.plugin(ID): print(game.plugins.plugin(ID).prepare())
        await done()
        return
    check(stage.surface!=null and not stage.bay.visible and stage.nodes.has("moon_home"),"Furnished landing site on a globe")
    await _shot("landing",true)
    await _shot("hud")
    if "--film-highlands" in args:
        await _rover_highlands()
        await done()
        return
    if "--rover-only" in args:
        await _rover()
        if not "--film-rover" in args: await _rover_highlands()
        await done()
        return
    await _crew_grounding()
    await _earth_weather()
    var entry: Dictionary = game.locations.current_entry()
    check(U.badge_texture(entry.badge_path)!=null and entry.ribbon==&"desktop.dock_moon","Repaintable Moon dock badge and gray ribbon")
    var globe = stage.surface
    _check_regolith(globe)
    var at := Vector2(1.4,1.8)
    var pos := Vector3(at.x,0.,at.y)
    var screen: Vector2 = stage.camera.unproject_position(stage.table.transform*globe.frame(pos)*pos)
    var hit_position: Variant = stage.point(screen)
    check(hit_position!=null and hit_position.distance_to(pos)<.005 and stage.footpath.ground(screen).distance_to(at)<.005,
        "Builder and walking intersect the curved surface")
    var home: Node3D = stage.nodes.moon_home
    check(home.global_basis.y.dot(Vector3.UP)<.98 and stage.pick(stage.camera.unproject_position(home.to_global(Vector3.UP*2.)))=="moon_home",
        "House tilts outward and is pickable")
    stage.orbit = 1.62
    stage.snap_view()
    await _shot("far",true)
    stage.orbit = 0.
    stage.snap_view()
    if _render:
        for area in [Vector2(60.,0.),Vector2(0.,30.),Vector2(0.,-30.)]:
            stage.arrive("@moon",area,0.)
            stage.pitch = 36.
            stage.snap_view()
            await _shot("join"+str(int(area.y)),true)
        stage.arrive("@moon",Vector2(0.,2.5),PI)
    if _render and stage.light.cinematic_supported:
        if not _quick: await _performance()
        db.settings.merge({"quality":3,"cinematic":true,"focus":true},true)
        stage.apply_graphics()
        await create_timer(.34).timeout
        check(stage.light.cinematic,"Ultra keeps Cinematic lighting on the Moon")
        var optics: MeshInstance3D = stage.surface.get_node("Firmament/LunarFocus")
        var sun: Color = stage.light.daylight.light_color
        check(not optics.is_visible_in_tree() and stage.camera.attributes==null,
            "Ultra keeps the lunar terrain and buildings sharp with Cinematic enabled")
        await _shot("cinematic",true)
        db.settings.cinematic=false
        stage.apply_graphics()
        check(not optics.is_visible_in_tree() and stage.camera.attributes==null and sun!=stage.light.daylight.light_color,
            "Ultra keeps the Moon sharp with Cinematic disabled")
        _check_comets()
        db.settings.cinematic=true
        stage.apply_graphics()
        if not _quick: await _performance()
        db.settings.quality=2
        stage.apply_graphics()
        check(optics.is_visible_in_tree() and stage.camera.attributes==null,
            "High applies lunar distance blur before drawing the visor")
        db.settings.focus=false
        stage.apply_graphics()
        check(not optics.is_visible_in_tree(),"High respects the Distance blur switch on the Moon")
        db.settings.focus=true
        stage.apply_graphics()
    if _quick:
        await done()
        return
    await _screens()
    await _walk()
    await _build()
    await _rover()
    await _rover_highlands()
    await _house(path)
    await done()


func _earth_weather() -> void:
    var stage = game.stage
    var sky: ShaderMaterial = stage.surface.flight_sky().material_override
    for mode in ["Rain","Snow","Clear"]:
        db.settings.weather = mode
        game.apply_settings()
        await process_frame
        check(sky.get_shader_parameter("weather")==stage.weather.MODES.find(mode)
            and not stage.weather._active and not stage.weather._audio.playing and stage.light.env.fog_density==0.,
            "%s updates Earth without precipitation, sound or fog on the Moon"%mode)
        await _shot("earth-"+mode.to_lower(),true)
        if mode!="Clear":
            db.settings.reduced_motion = true
            game.apply_settings()
            await process_frame
            var frozen: Variant = sky.get_shader_parameter("elapsed")
            await process_frame
            check(sky.get_shader_parameter("still")==true and sky.get_shader_parameter("elapsed")==frozen,
                "Reduced motion keeps %s still on Earth"%mode)
            db.settings.reduced_motion = false
            game.apply_settings()
            await process_frame
            check(sky.get_shader_parameter("still")==false and sky.get_shader_parameter("elapsed")!=frozen,
                "%s on Earth animates again after restoring motion"%mode)


func _check_comets() -> void:
    var stage = game.stage
    var sky: MeshInstance3D = stage.surface.get_node("Firmament")
    var pass_by = stage.surface._heavens.get_script().new()
    var dust: MultiMeshInstance3D = sky.get_node("CometDust")
    pass_by.advance(sky,stage.camera,1.5)
    var first: Vector4 = sky.material_override.get_shader_parameter("comet")
    var axes: Basis = sky.material_override.get_shader_parameter("comet_axes")
    var birth: Vector4 = dust.material_override.get_shader_parameter("passage")
    stage.orbit += .38
    stage.snap_view()
    pass_by.advance(sky,stage.camera,2.)
    check(pass_by._duration>=6. and axes==sky.material_override.get_shader_parameter("comet_axes"),
        "The slow comet stays anchored to the sky while the view turns")
    var now: Vector4 = dust.material_override.get_shader_parameter("passage")
    check(dust.visible and dust.multimesh.use_custom_data and now.y>birth.y
        and now==sky.material_override.get_shader_parameter("passage")
        and axes==dust.material_override.get_shader_parameter("comet_axes"),
        "The fragments advance on the same flight clock and sky axes as the nucleus")
    stage.orbit -= .38
    stage.snap_view()
    pass_by.advance(sky,stage.camera,10.)
    check(not dust.visible,"No particle draw between flybys")
    pass_by.advance(sky,stage.camera,.7-pass_by._age)
    var second: Vector4 = sky.material_override.get_shader_parameter("comet")
    check(first.z*second.z<0. and not is_equal_approx(first.w,second.w),"Successive comets vary direction and slope")
    var track: Vector3 = dust.material_override.get_shader_parameter("track")
    check(dust.visible and second.z*track.x>0.,"The ice trail changes course with the second comet")


func _screens() -> void:
    if not _render: return
    var original := U.theme_mode(db.settings)
    var size := root.size
    for pixels in [Vector2i(1920,1080),Vector2i(1000,654)]:
        if pixels.x<1920: root.mode=Window.MODE_WINDOWED
        root.size=pixels
        await create_timer(.34).timeout
        for theme in ["light","dark"]:
            U.apply_theme(theme)
            for page in ["islands","build_catalog","build","plugins"]:
                game.open(page)
                await create_timer(.51).timeout
                if page=="build" and theme=="light" and pixels.x==1920: await _shot("builder",true)
                await _shot("%s-%s-%d"%[page,theme,pixels.x])
                game.close_all()
                await create_timer(.23).timeout
    U.apply_theme(original)
    root.size=size
    await create_timer(.4).timeout


func _crew_grounding() -> void:
    var stage = game.stage
    var crew = game.modules.crew
    var original: Vector2 = db.player
    var heading: float = db.heading
    var start := Vector2(25., 17.8)
    stage.arrive(db.area, start, 0.)
    game.feeds.agent_snapshot.disconnect(crew._native_events)
    var info := {"token":"moon-crew-fixture", "kind":"t3", "state":"live", "computer":""}
    check(crew.external(info, "think", true), "Report live agent activity on the Moon")
    var name := ""
    var deadline := Time.get_ticks_msec() + 2500
    while name.is_empty() and Time.get_ticks_msec() < deadline:
        await process_frame
        name = crew.for_app(info.token)
    var guest: Dictionary = stage.visitors.get(name, {})
    check(not guest.is_empty() and guest.actor.visible, "Spawn an agent on the lunar highlands")
    if not guest.is_empty() and guest.actor.visible:
        var actor: Node3D = guest.actor
        var spawn := actor.position
        crew._follow(guest.work, true)
        check(stage.footpath.go(start + Vector2(-6., 1.), true), "Set a walking route for the player to lead the agent")
        var max_error := .0
        var moved := .0
        var walkable := true
        var elapsed := .0
        while elapsed < 4.:
            var map := actor.position
            var point := Vector3(map.x, .0, map.z)
            var lunar: Vector3 = stage.surface.to_local(actor.global_position)
            var soil: Vector3 = stage.surface.frame(point) * point
            max_error = maxf(max_error, lunar.distance_to(soil))
            walkable = walkable and db.native.can_stand(db.area, Vector2(map.x, map.z), .315)
            moved = maxf(moved, spawn.distance_to(map))
            await process_frame
            elapsed += root.get_process_delta_time()
        check(moved > 2. and walkable, "Agent walks %.2f m along open ground in the lunar highlands" % moved)
        check(max_error < .025, "Agent stays on the curved terrain from spawn through the walk (%.3f m)" % max_error)
    if not guest.is_empty(): crew._release(guest.work.identity)
    game.feeds.agent_snapshot.connect(crew._native_events)
    stage.arrive(db.area, original, heading)


func _walk() -> void:
    var stage = game.stage
    # Two clear great circles. The equator runs through the landing site.
    var start := Vector2(30.,0.)
    for direction in [Vector2(.8,.6),Vector2.UP]:
        stage.arrive("@moon",start,0.)
        for i in 600:
            db.player=stage.surface.advance(db.player,(direction*.2).rotated(-stage.yaw),stage.RADIUS)
        check(db.player.distance_to(start)<.06,"Walk a full circuit across seam or poles "+str(db.player))
    stage.arrive("@moon",Vector2(59.,0.),0.)
    stage.footpath.go(Vector2(-59.,0.))
    await wait_for_walk()
    check(db.player.distance_to(Vector2(-59.,0.))<.08,"Click across the longitude seam")
    stage.arrive("@moon",Vector2(0.,5.2),PI)
    stage.footpath.go(Vector2(.35,.1))
    await create_timer(.86).timeout
    var dust = stage.surface.get_node("Footprints")
    check(dust.multimesh.visible_instance_count>0,"Footsteps lift lunar dust")
    await _shot("dust",true)
    await wait_for_walk()
    check(db.player.distance_to(Vector2(.35,.1))<.15,"Follow a walking route on the globe")
    await create_timer(1.52).timeout
    check(dust.multimesh.visible_instance_count==0,"Dust settles at rest")


func _build() -> void:
    game.open("build",{"kind":"moon_beacon"})
    await create_timer(.36).timeout
    var item: Dictionary=db.create("moon_beacon","qa_beacon",Vector2(1.37,1.69),.32,3)
    check(game.builder.commit({"put":[item]}),"Place a beacon in Builder")
    if db.objects.has("qa_beacon"):
        game.builder.history(true)
        check(not db.objects.has("qa_beacon"),"Undo a lunar placement")
        game.builder.history(false)
    game.close_all()
    check(not db.change({"put":[db.create("moon_flag","bad_flag",Vector2(0.,22.))]},false,true).is_empty(),
        "Reserve polar terrain for exploration")
    check(not db.change({"put":[db.create("moon_flag","bad_flag",Vector2(12.,10.),0.,0,"bay")]},false,true).is_empty(),
        "Respect the Moon collection boundary")


func _drive_key(key: Key, pressed: bool) -> void:
    var event := InputEventKey.new()
    event.keycode = key
    event.physical_keycode = key
    event.pressed = pressed
    Input.parse_input_event(event)


func _drive(key: Key, seconds: float) -> void:
    _drive_key(key,true)
    await create_timer(seconds).timeout
    _drive_key(key,false)
    await create_timer(.37).timeout


func _rover() -> void:
    var stage = game.stage
    var starter: Dictionary = db.objects.moon_jeep
    var beside := Vector2(starter.x,starter.z) + Vector2.RIGHT.rotated(-starter.yaw)*1.6
    stage.arrive("@moon",beside,starter.yaw)
    check(game.label_for("moon_jeep")=="Drive Lunar rover","The existing landing-site rover offers boarding")
    var model: Node3D = stage.nodes.moon_jeep
    await hit(stage.camera.unproject_position(model.to_global(Vector3(0.,.78,0.))))
    await wait_for_walk()
    check(stage.ride and stage.ride.id=="moon_jeep","Click the starter rover to take the driver's seat")
    if not stage.ride: return
    await create_timer(.6).timeout
    await _shot("rover",true)
    await _shot("rover-boarded")
    check(game.ui.info.visible and game.ui.info_text.text=="Get off rover","Show the mounted interaction prompt")
    if _render and "--film-rover" in OS.get_cmdline_user_args():
        await _film_rover()
        return
    await keyboard(KEY_E)
    check(not stage.ride and db.objects.moon_jeep==starter,"Get off with the same interaction key")

    var id := "qa_rover"
    var start := Vector2(22.,0.)
    game.open("build",{"kind":"moon_rover"})
    check(game.builder.commit({"put":[db.create("moon_rover",id,start,0.,3)]}),"Build a second rover")
    game.close_all()
    check(db.change({"put":[db.create("moon_crate","qa_rover_block",start+Vector2.DOWN*4.)]}).is_empty(),"Place a crate ahead of the rover")
    stage.arrive("@moon",start+Vector2.LEFT*1.63,0.)
    await process_frame
    game.mouse_id = ""
    await keyboard(KEY_E)
    check(stage.ride and stage.ride.id==id,"Board the new rover using the nearby keyboard action")
    if not stage.ride: return
    var tracks: MultiMesh = stage.surface.get_node("RoverTracks").multimesh
    var dust: MultiMeshInstance3D = stage.surface.get_node("RoverDust")
    check(tracks.visible_instance_count==0 and dust.multimesh.visible_instance_count==0,"A parked rover leaves the ground clear")
    await _drive(KEY_W,.75)
    var stopped: Vector2 = stage.ride.at
    check(stopped.y>1.65 and stopped.y<2.13,"The rover stops at the crate with its full footprint clear")
    # Autosave can replace the rover node during the drive.
    var wheels: Node3D = stage.nodes[id].get_node("Wheels")
    check(absf(wheels.get_child(0).rotation.x)>.1 and stage.player._seated,"The wheels turn while the rider stays seated")
    var stamps := tracks.visible_instance_count
    var left := tracks.get_instance_transform(0).origin
    var right := tracks.get_instance_transform(1).origin
    check(stamps>=8 and left.distance_to(right)>1.7 and left.distance_to(right)<1.9
        and absf(left.length()-stage.surface.RADIUS)<.03 and absf(right.length()-stage.surface.RADIUS)<.03,
        "Leave two spaced tire tracks on the lunar surface")
    check(dust.visible and dust.multimesh.visible_instance_count>0,"Moving wheels kick up regolith")
    db.settings.reduced_motion = true
    game.apply_settings()
    await _drive(KEY_S,.74)
    check(stage.ride.at.y < stopped.y-.8,"Reverse away from an obstacle")
    check(tracks.visible_instance_count>stamps and not dust.visible,"Reverse adds tracks with lunar dust hidden in Reduced motion")
    db.settings.reduced_motion = false
    game.apply_settings()
    await _drive(KEY_RIGHT,.4)
    check(db.heading<-.45,"Steer with the arrow keys")
    var before: Vector2 = stage.ride.at
    await _drive(KEY_UP,.68)
    check(stage.ride.at.x < before.x-1.,"Drive in the new heading")
    var parked_at: Vector2 = stage.ride.at
    game.save()
    check(stage.ride and parked_at.is_equal_approx(Vector2(db.objects[id].x,db.objects[id].z)),"Save the rover's position during a ride")
    await keyboard(KEY_ESCAPE)
    check(not stage.ride and not game.mode and db.native.can_stand(db.area,db.player,stage.RADIUS),"Escape parks the rover and places the player on clear ground")
    check(db.objects[id].style==3 and parked_at.is_equal_approx(Vector2(db.objects[id].x,db.objects[id].z)),"The parked rover keeps its finish and position")
    stamps = tracks.visible_instance_count
    await create_timer(1.5).timeout
    check(tracks.visible_instance_count==stamps and tracks.get_instance_transform(0).origin.is_equal_approx(left)
        and dust.multimesh.visible_instance_count==0,"Dust settles and tire tracks stay behind after parking")
    _parked_rover = db.objects[id].duplicate()
    stage.arrive("@moon",Vector2(0.,2.5),PI)


func _film_rover(frames := 48, drive_frames := 34) -> void:
    for layer: CanvasLayer in game.find_children("*","CanvasLayer",true,false): layer.hide()
    _drive_key(KEY_W,true)
    for frame in frames:
        if frame==drive_frames: _drive_key(KEY_W,false)
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_jpg(OUT+"moon-rover-drive-%03d.jpg"%frame,.94)
        await process_frame
    _drive_key(KEY_W,false)
    game.stage.dismount()


func _check_regolith(globe) -> void:
    # Measure the imported triangles, including the UV seams and both poles.
    # The analytic surface is also the reference for wheel travel and picking.
    var ground: Mesh = globe.get_node("Regolith").mesh
    var arrays := ground.surface_get_arrays(0)
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var belt := 0.
    var highlands := 0.
    var least_area := INF
    for i in range(0,indices.size(),3):
        var a := vertices[indices[i]]
        var b := vertices[indices[i+1]]
        var c := vertices[indices[i+2]]
        least_area = minf(least_area,(b-a).cross(c-a).length()*.5)
        for point: Vector3 in [(a+b+c)/3.,(a+b)*.5,(a+c)*.5,(b+c)*.5]:
            var n := point.normalized()
            var gap := absf(point.length()-globe.RADIUS-globe.Terrain.elevation(n))
            if absf(n.z)<.68: belt = maxf(belt,gap)
            else: highlands = maxf(highlands,gap)
    check(indices.size()>0 and least_area>.000001,"No collapsed triangles at the lunar poles")
    check(belt<.002 and highlands<.011,
        "Lunar ground stays within wheel clearance (belt %.2f mm, ridges %.2f mm)"%[belt*1000.,highlands*1000.])


func _rover_highlands() -> void:
    var stage = game.stage
    var start := Vector2(26.,9.7)
    var id := "qa_highland_rover"
    check(db.change({"put":[db.create("moon_rover",id,start)]}).is_empty(),"Set a rover near the rocky highlands")
    if not stage.nodes.has(id): return
    stage.arrive("@moon",start+Vector2.RIGHT*1.65,0.)
    game.use_world(id)
    await wait_for_walk()
    if not stage.ride:
        check(false,"Board the highland rover")
        return
    if _render and "--film-highlands" in OS.get_cmdline_user_args():
        db.settings.quality = 3
        stage.apply_graphics()
        stage.pitch = 19.
        stage.snap_view()
        await _film_rover(84,68)
        return
    await _drive(KEY_W,1.6)
    var reached: Vector2 = stage.ride.at
    check(reached.y > 17.,"Drive beyond the build belt onto the rocky highlands (reached %.2f m)" % reached.y)
    await keyboard(KEY_ESCAPE)
    check(not stage.ride and is_equal_approx(db.objects[id].z,reached.y),"Park the rover at its actual highland position")
    game.mouse_id = ""
    await keyboard(KEY_E)
    check(stage.ride and stage.ride.id==id,"Reboard beside a parked rover in the highlands")
    stage.dismount()

    var seam := Vector2(58.1,20.)
    var parked: Dictionary = db.objects[id].duplicate()
    parked.merge({"x":seam.x,"z":seam.y,"yaw":PI*.5},true)
    check(db.change({"put":[parked],"drive_rover":id}).is_empty(),"Park near the far-side seam for a crossing")
    stage.arrive("@moon",seam+Vector2.UP*1.65,0.)
    game.use_world(id)
    await wait_for_walk()
    if not stage.ride:
        check(false,"Board the rover at the seam")
        return
    var tracks: MultiMesh = stage.surface.get_node("RoverTracks").multimesh
    var first := tracks.visible_instance_count
    await _drive(KEY_W,.72)
    var local_tracks := tracks.visible_instance_count > first
    var aligned := true
    for index in range(first,tracks.visible_instance_count):
        var stamp := tracks.get_instance_transform(index)
        var normal := stamp.origin.normalized()
        local_tracks = local_tracks and normal.y < 0.
        # Recover the rotation in rover_tracks.gdshader. A missing lane
        # rotates the highland relief underneath the wheel at the seam.
        var data := tracks.get_instance_custom_data(index)
        var axis := Vector3(data.g,data.b,data.a)
        var k := axis.length_squared()
        var q := Quaternion(2.*axis.x,2.*axis.y,2.*axis.z,1.-k)/(1.+k)
        aligned = aligned and (q*Vector3.UP).distance_to(normal)<.001 and (q*Vector3.RIGHT).distance_to(stamp.basis.x)<.001
    check(aligned and tracks.visible_instance_count>first,"Highland tread projections follow both wheel axes")
    check(stage.ride.at.x < -45. and local_tracks and stage.look.distance_to(stage.player.position)<5.,
        "Carry the camera and tire tracks across the short arc at the seam")
    stage.arrive("@moon",Vector2(0.,2.5),PI)


func _house(path: String) -> void:
    var stage = game.stage
    var hatch: Vector2 = stage.camera.unproject_position(stage.nodes.moon_home.to_global(Vector3(0.,1.2,2.)))
    game.click_world(stage.pick(hatch),hatch)
    await wait_for_walk()
    await process_frame
    var until := Time.get_ticks_msec()+4000
    while game.busy and Time.get_ticks_msec()<until: await process_frame
    check(db.area=="moon_home" and game.locations.current()=="moon","Enter the lunar habitat")
    if db.area!="moon_home":return
    var sky := stage.room_shell.get_node_or_null("Firmament") as MeshInstance3D
    check(sky != null and sky.material_override.get_shader_parameter("above_hull") == true,
        "Keep the sky above the cutaway hull in space without a second Earth")
    await _shot("cabin",true)
    db.settings.weather = "Snow"
    game.apply_settings()
    await process_frame
    var port := stage.room_shell.find_child("Porthole",true,false) as MeshInstance3D
    check(port and port.material_override.get_shader_parameter("weather")==2,
        "The habitat porthole follows island weather")
    var count: int=db.objects.size()
    await game.shutdown()
    game.queue_free()
    db=null
    await process_frame
    await boot(path)
    game.force_input=true
    check(db.area=="moon_home" and db.objects.size()==count and db.objects.has("qa_beacon"),"Reopen the furnished cabin and preserve edits")
    var rover: Dictionary = db.objects.get("qa_rover",{})
    check(not rover.is_empty() and not game.stage.ride and rover.style==_parked_rover.style
        and is_equal_approx(rover.yaw,_parked_rover.yaw) and is_equal_approx(rover.x,_parked_rover.x)
        and is_equal_approx(rover.z,_parked_rover.z),"Reload the parked rover without resuming its ride")
    check(absf(db.objects.get("qa_highland_rover",{}).get("z",0.))>17.,"Reload the rover parked outside the construction belt")
    await game.enter_room("@moon")
    check(db.area=="@moon" and game.stage.surface!=null,"Step back through the airlock")
    check(not game.stage.room_shell.has_node("Firmament"),"Leave the cabin sky behind on the surface")
    check(game.stage.surface.flight_sky().material_override.get_shader_parameter("weather")==2,
        "Saved snow is visible on Earth after leaving the habitat")
    var returned: Vector2=db.player
    await _trip("island")
    check(game.stage.weather._active and game.stage.weather.mode=="Snow","Snow resumes on the island")
    check(db.area=="bay" and not game.stage.surface and not game.stage.player.get_accessory(&"LunarHelmet") and
        game.stage.table.transform==Transform3D.IDENTITY,"Restore island pose and outfit")
    db.settings.reduced_motion=true
    game.apply_settings()
    await _trip("moon")
    check(db.player.distance_to(returned)<.04,"Resume the saved Moon position")
    check(not game.stage.surface.get_node("Firmament/CometDust").visible,"Reduced motion suppresses comet particles")
    if game.plugins.plugin("nooken.office"):
        await _trip(OfficeFixture.destination())
        await _trip("moon")
    check(game.plugins.set_enabled(ID,false)=="" and db.area=="bay" and db.objects.has("qa_beacon"),"Disable safely without losing furnishings")
    check(game.plugins.set_enabled(ID,true)=="" and db.objects.size()==count,"Re-enable without duplicating the outpost")
