extends "res://qa/ui_test.gd"
## Exercise the installed extension through Travel and real Builder transactions.
const U := preload("res://ui/paint.gd")
const ID := "puffin.moon"
var _render := false
var _quick := false
var _film := false
var _bench := false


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
    var button := game.ui.overlay.find_child("Travel"+to.capitalize(),true,false) as Button
    if not button:
        check(false,"Find Travel destination "+to)
        return
    var from: String = game.locations.current()
    var relay := from=="office" or to=="office"
    var outbound := from=="island" and to=="moon"
    var frames := PackedFloat64Array()
    var slowest := 0.
    var phase := 0.
    var compilations := int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))
    await click(button)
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
                        if px.r>.62 and px.g<.33 and px.b<.36: red += 1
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
    if _bench and animated and frames:
        frames.sort()
        print("MOON draw pipeline compilations during flight ",int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))-compilations)
        print("MOON flight to %s %.2fs p95 %.2f ms max %.2f ms at %.2fs" % [to,(previous-start)*.000001,frames[int(.95*frames.size())],slowest,phase])
    check(not game.busy and game.locations.current()==to,"Travel to "+to)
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
    if _film and "--comets" in args:
        db.settings.merge({"quality":3,"cinematic":true,"focus":true},true)
        stage.apply_graphics()
        await game.locations.choose("moon")
        for layer: CanvasLayer in game.find_children("*","CanvasLayer",true,false): layer.hide()
        for i in 646:
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_jpg(OUT+"moon-comets-%03d.jpg"%i,.985)
            await process_frame
        await done()
        return
    if _film and "--office" in args:
        await game.locations.choose("office")
        await _trip("moon")
        await _trip("office")
        await done()
        return
    await _trip("moon",true)
    if not _film and game.plugins.plugin("puffin.office"):
        await _trip("office",true)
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
    var entry: Dictionary = game.locations.current_entry()
    check(U.badge_texture(entry.badge_path)!=null and entry.ribbon==&"desktop.dock_moon","Repaintable Moon dock badge and gray ribbon")
    var globe = stage.surface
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
        check(stage.light.cinematic and stage.light.lens.dof_blur_far_enabled,"Cinematic distance blur on the Moon")
        var optics: MeshInstance3D = stage.surface.get_node("Firmament/LunarFocus")
        var sun: Color = stage.light.daylight.light_color
        check(optics.visible and stage.camera.attributes==null and optics.material_override.get_shader_parameter("cinematic"),
            "Use the lunar disk before transparent glass instead of defocusing the entire image")
        await _shot("cinematic",true)
        db.settings.focus=false
        stage.apply_graphics()
        check(not stage.light.lens.dof_blur_far_enabled and not optics.visible and sun==stage.light.daylight.light_color,
            "Disabling blur preserves the Cinematic light")
        db.settings.merge({"focus":true,"cinematic":false},true)
        stage.apply_graphics()
        check(stage.light.lens.dof_blur_far_enabled and optics.visible and not optics.material_override.get_shader_parameter("cinematic")
            and sun!=stage.light.daylight.light_color,"Ultra keeps standard blur while Cinematic changes the sunlight and aperture")
        _check_comets()
        db.settings.cinematic=true
        stage.apply_graphics()
        if not _quick: await _performance()
        db.settings.quality=2
        stage.apply_graphics()
    if _quick:
        await done()
        return
    await _screens()
    await _walk()
    await _build()
    await _house(path)
    await done()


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
    await _shot("cabin",true)
    var count: int=db.objects.size()
    await game.shutdown()
    game.queue_free()
    db=null
    await process_frame
    await boot(path)
    game.force_input=true
    check(db.area=="moon_home" and db.objects.size()==count and db.objects.has("qa_beacon"),"Reopen the furnished cabin and preserve edits")
    await game.enter_room("@moon")
    check(db.area=="@moon" and game.stage.surface!=null,"Step back through the airlock")
    var returned: Vector2=db.player
    await _trip("island")
    check(db.area=="bay" and not game.stage.surface and not game.stage.player.get_accessory(&"LunarHelmet") and
        game.stage.table.transform==Transform3D.IDENTITY,"Restore island pose and outfit")
    db.settings.reduced_motion=true
    game.apply_settings()
    await _trip("moon")
    check(db.player.distance_to(returned)<.04,"Resume the saved Moon position")
    check(not game.stage.surface.get_node("Firmament/CometDust").visible,"Reduced motion suppresses comet particles")
    if game.plugins.plugin("puffin.office"):
        await _trip("office")
        await _trip("moon")
    check(game.plugins.set_enabled(ID,false)=="" and db.area=="bay" and db.objects.has("qa_beacon"),"Disable safely without losing furnishings")
    check(game.plugins.set_enabled(ID,true)=="" and db.objects.size()==count,"Re-enable without duplicating the outpost")
