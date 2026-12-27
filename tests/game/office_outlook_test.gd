extends "res://qa/office_test.gd"
## Render a real walk up to the glass. The same camera must recover on the island.
var _photos := false


func _photo(tag: String, target: Vector3, yaw: float, tilt: float, zoom: float) -> void:
    if not _photos: return
    var stage = game.stage
    stage.frame_screens(yaw, target, zoom, tilt)
    await create_timer(.27).timeout
    await capture("outlook-" + tag)
    print("Captured ", tag)


func _climate(time: String, weather: String, quality: int) -> void:
    db.settings.lighting = time
    db.settings.weather = weather
    db.settings.quality = quality
    game.apply_settings()
    await process_frame
    await process_frame


func _office_controls() -> void:
    await keyboard(KEY_T)
    await create_timer(.4).timeout
    await _press(game.ui.overlay, "TravelDestination_" + game.locations.current_instance())


func _check_cutaway(city: MeshInstance3D) -> void:
    if DisplayServer.get_name() == "headless": return
    var stage = game.stage
    var layers := []
    for layer: CanvasLayer in game.find_children("*", "CanvasLayer", true, false):
        if layer.visible:
            layers.append(layer)
            layer.hide()
    # From the desk bank the cutaway leaves a strip above the north cornice.
    # Toggle just the district so the test is independent of its palette.
    stage.frame_screens(0., Vector3(0.,1.21,-6.5), 13., 20.)
    await create_timer(.3).timeout
    await RenderingServer.frame_post_draw
    var scene := root.get_texture().get_image()
    if _photos: scene.save_png(OUT+"outlook-cutaway.png")
    city.hide()
    await RenderingServer.frame_post_draw
    var sky := root.get_texture().get_image()
    city.show()
    check(_changed_samples(scene, sky, 1.55) > 40, "The waterfront is visible through the north glazing")
    check(_changed_samples(scene, sky, 3.5) == 0, "The waterfront cannot appear above the cutaway roof")
    for layer in layers: layer.show()


func _changed_samples(scene: Image, sky: Image, bottom: float) -> int:
    # The camera projects into logical canvas units. Read actual image pixels
    # even when the game is scaled to a narrow window.
    var to_pixels := root.get_final_transform()
    var camera: Camera3D = game.stage.camera
    var changed := 0
    for i in 60:
        for j in 8:
            var point := Vector3(lerpf(-5.,5.,i/59.), bottom+.11*j, -12.08)
            var at := Vector2i(to_pixels * camera.unproject_position(point))
            if not Rect2i(Vector2i.ZERO,scene.get_size()).has_point(at): continue
            if absf(scene.get_pixelv(at).get_luminance()-sky.get_pixelv(at).get_luminance()) >= .05:
                changed += 1
    return changed


func exercise() -> void:
    _photos = "--outlook" in OS.get_cmdline_user_args()
    await boot()
    game.force_input = true
    var stage = game.stage
    var host_sky: Material = stage.light.env.sky.sky_material
    var host_environment: Environment = stage.camera.environment
    await _climate("Day", "Clear", 3)
    await _choose("Office")
    var view = stage.room_shell.find_child("OfficeView", true, false)
    check(view != null, "Office has an exterior beyond the glass")
    if not view:
        await done()
        return
    var city := view.get_node("Waterfront") as MeshInstance3D
    var glass: Array = stage.room_shell.find_children("WindowGlass", "MeshInstance3D", true, false)
    check(glass.size() == 7 and not stage.room_shell.find_child("Skyline", true, false),
        "All seven window runs have glazing instead of painted views")
    check(city.get_aabb().size.x > 155. and city.get_aabb().size.z > 155. and city.get_aabb().size.y > 32.,
        "A full district surrounds the building at different depths")
    var bounds := city.global_position
    var district := city.mesh
    var sky: Sky = stage.camera.environment.sky
    check(sky.sky_material != host_sky and view._direct == stage.light.cinematic_supported and
        not stage.camera.environment.volumetric_fog_enabled, "Only sunlit windows scatter light on Ultra Forward+")
    var office_environment: Environment = stage.camera.environment
    var island_environment: Environment = stage.light.env
    check(office_environment.tonemap_mode == island_environment.tonemap_mode and
        is_equal_approx(office_environment.tonemap_exposure, island_environment.tonemap_exposure) and
        office_environment.adjustment_color_correction == island_environment.adjustment_color_correction,
        "Office inherits the island's tone mapping, exposure and colour correction")
    check(office_environment.ambient_light_energy <= island_environment.ambient_light_energy * 1.2,
        "Office daylight keeps contrast in shadowed areas")
    var sun := stage.light.daylight as DirectionalLight3D
    var day_strength := sun.light_energy
    check(sun.basis.z.z < -.45 and sun.basis.z.y > .2, "Morning sun comes through the windows")
    var window := Vector3(-1., 1.45, -10.)
    var desks := Vector3(-2., .95, -7.4)
    var angle := deg_to_rad(-26.)
    await _office_controls()
    await _press(game.ui.overlay,"OfficeCurtains2")
    check(is_equal_approx(sun.light_energy,day_strength), "Drawing the Studio curtains leaves Reception bright")
    await _press(game.ui.overlay,"OfficeCurtains1")
    await create_timer(.45).timeout
    check(view._opened == 0. and is_zero_approx(sun.light_energy) and
        view._windows.all(func(w): return not w.beam.visible), "Closed curtains block direct sunlight and shafts on Reception")
    game.close_all()
    var layers := []
    if _photos:
        for node: CanvasLayer in game.find_children("*", "CanvasLayer", true, false):
            if node.visible:
                layers.append(node)
                node.hide()
    await _photo("curtains",desks,angle,24.,8.3)
    await _photo("curtain-detail",window,0.,7.,4.1)
    for node in layers: node.show()
    await _office_controls()
    await _press(game.ui.overlay,"OfficeCurtains1")
    await create_timer(.45).timeout
    check(view._opened == 1. and is_equal_approx(sun.light_energy,day_strength), "Opening the curtains restores direct sunlight")
    game.close_all()
    var saved: Dictionary = db.prefs("settings").get("location_curtains",{})
    check(saved.get(OfficeFixture.floor(OfficeFixture.RECEPTION),false) and not saved.get(OfficeFixture.floor(OfficeFixture.STUDIO),true), "The profile remembers each floor independently")
    if _photos:
        for node: CanvasLayer in game.find_children("*", "CanvasLayer", true, false): node.hide()
    stage.frame_screens(0.,window,4.1,7.)
    await process_frame
    var lens: CameraAttributesPractical = stage.light.lens
    if stage.light.cinematic_supported:
        var cinematic := lens.dof_blur_amount
        check(lens.dof_blur_far_enabled and not lens.dof_blur_near_enabled and lens.dof_blur_far_distance > 6.,
            "Ultra only blurs the distance beyond the glass")
        db.settings.cinematic = false
        game.apply_settings()
        check(lens.dof_blur_far_enabled and not lens.dof_blur_near_enabled and lens.dof_blur_amount < cinematic,
            "Standard distance blur has a lighter touch")
        db.settings.focus = false
        db.settings.cinematic = true
        game.apply_settings()
        check(not lens.dof_blur_near_enabled and not lens.dof_blur_far_enabled,
            "Distance blur can be disabled independently of cinematic lighting")
        await _photo("clear-focus",window,0.,7.,4.1)
        db.settings.focus = true
        game.apply_settings()
    stage.frame_screens(.4,Vector3(0.,1.,0.),5.,56.)
    check(not city.visible and not lens.dof_blur_far_enabled, "An interior-only view skips the city and depth of field")
    await _climate("Day","Rain",3)
    check(not view._field.multimesh and not view._clouds_visible, "An unseen storm allocates no particles or cloud updates")
    stage.frame_screens(angle,desks,8.3,24.)
    check(view._field.visible and view._field.multimesh, "Rain begins immediately when the windows enter view")
    await _climate("Day","Clear",3)
    await _photo("morning", desks, angle, 24., 8.3)
    await _photo("rays",Vector3(-2.,1.,-8.75),-.94,19.,6.8)
    await _photo("sunroom",Vector3(2.2,1.45,-9.),.42,12.,5.3)
    await _photo("walking", desks, angle, 36., 9.45)
    await _photo("horizon", window, 0., 7., 4.1)
    await _photo("corner", Vector3(-11., 1., -8.6), .55, 19., 8.2)
    await _photo("low", Vector3(-3.8, 1.47, -9.), -.28, 10., 5.)
    await _photo("bridge", Vector3(10.9,1.35,-10.), -.74, 18., 6.3)
    check(city.global_position == bounds and city.mesh == district, "Orbit leaves the world anchored outside")
    await _climate("Sunset", "Clear", 3)
    check(sun.basis.z.x < 0. and stage.night > .4, "Sunset lights the other side of the city")
    await _photo("sunset", Vector3(-2.,1.55,-10.3), .36, 8., 4.7)
    await _climate("Night", "Clear", 3)
    check(not view._direct and sun.light_energy < day_strength * .35,
        "Night lights the towers and turns off sunbeams")
    await _check_cutaway(city)
    await _photo("night", window, 0., 7., 4.1)
    await _photo("night-room", desks, angle, 23., 8.3)
    await _climate("Local time","Clear",2)
    check(view._clock == "Local time" and is_equal_approx(stage.night,game.daylight()) and not view._direct,
        "High follows local time and skips Ultra sun shafts")
    for weather in ["Rain", "Snow"]:
        await _climate("Day", weather, 3)
        var field := view.get_node("OutsideWeather") as MultiMeshInstance3D
        check(not stage.weather._active and field.visible and field.multimesh.visible_instance_count > 0 and
            not view._direct and sun.light_energy < day_strength,
            weather + " falls outside only and clouds block direct rays")
        await _photo(weather.to_lower(), window, 0., 7., 4.1)
        await _photo(weather.to_lower()+"-room", desks, angle, 18., 8.3)
    await _climate("Day", "Clear", 0)
    check(not view.get_node("OutsideWeather").visible and not view._direct and
        city.is_visible_in_tree() and not lens.dof_blur_far_enabled and is_equal_approx(sun.light_energy,day_strength), "Low keeps the view without Ultra effects")
    await _photo("budget", window, 0., 7., 4.1)
    await _climate("Day", "Clear", 3)
    for i in 3: stage.lighting(0.)
    check(is_equal_approx(sun.light_energy,day_strength), "Reapplying daylight never accumulates exposure")
    stage.arrive(OfficeFixture.floor(OfficeFixture.STUDIO), Vector2(0.,9.), PI)
    await process_frame
    var upper := stage.room_shell.find_child("Waterfront",true,false) as MeshInstance3D
    check(upper.mesh == district and upper.global_position.y < bounds.y - 3., "Studio overlooks the same city from upstairs")
    var studio = upper.get_parent()
    check(studio._opened == 0. and is_zero_approx(sun.light_energy), "The Studio restores its closed curtains on arrival")
    studio.set_curtains(true,false)
    check(studio._opened == 1., "Reduced motion can open the curtains immediately")
    stage.frame_screens(0.,window,4.1,7.)
    await _climate("Day","Rain",3)
    check(studio._field.multimesh.visible_instance_count > 0, "Rain survives a floor change")
    await _climate("Day","Clear",3)
    var landing := Vector3(-4.,1.21,8.51)
    var lounge := Vector3(-7.81,1.3,7.)
    await _photo("studio",Vector3(-9.,1.35,-10.),.25,16.,5.4)
    await _photo("landing",landing,0.,36.,9.45)
    await _photo("lounge",lounge,1.32,19.,4.5)
    await _photo("inside",lounge,-1.56,22.,4.)
    await _climate("Night","Clear",3)
    studio.set_curtains(false,false)
    await _photo("landing-night",landing,0.,36.,9.45)
    await _photo("lounge-night",lounge,1.32,19.,4.5)
    stage.arrive("bay", Vector2(0.,7.), 0.)
    await process_frame
    check(stage.camera.environment == host_environment and stage.light.env.sky.sky_material == host_sky and
        not stage.light.exterior_depth.is_valid() and
        not stage.room_shell.find_child("OfficeView",true,false), "Return restores the island sky, camera and weather")
    await done()
