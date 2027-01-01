extends "res://qa/ui_test.gd"
## Exercise preference changes and repeated Compare/Resume without a GPU.
const Effects := preload("res://world/graphics_effects.gd")


func exercise() -> void:
    var profile := profile_root().path_join("graphics-effects-%d" % Time.get_ticks_usec())
    DirAccess.make_dir_recursive_absolute(profile)
    _check_preferences(profile)
    await boot(profile)
    game.close_all()
    db.settings.reduced_motion = false
    game.stage.arrive("bay", Vector2(-5., -13.), PI)
    game.open_graphics_lab()
    _check_nature()
    _check_lighting()
    _check_coast()
    _check_mirror_motion()
    if DisplayServer.get_name() != "headless": await _check_mirror()
    game.close_graphics_lab()
    _check_island_caustics()
    await done()


func _check_island_caustics() -> void:
    var stage = game.stage
    var water = stage.bay.water_effects
    var coral: String = "bay_" + db.native.uid()
    check(db.change({"islands": {coral: {"name": "Reef", "style": "coral"}}}).is_empty(),
        "Create a coral island with an inherited caustics preset")
    db.settings[Effects.KEY] = {"caustic_speed": 79}
    stage.apply_graphics()
    stage.arrive(coral, Vector2(0.,2.75), 0.)
    check(water._caustics == .5 and is_equal_approx(water.material.get_shader_parameter("caustic_speed"), .79),
        "Travel applies saved ripple speed to the coral preset")
    stage.arrive("bay", Vector2(0.,2.75), 0.)
    check(water._caustics < 0. and not water._settings.has("caustic_speed"),
        "The bay uses its own water after leaving the reef")
    stage.preview_preset = true
    stage.bay.set_region("coral")
    check(not water._settings.has("caustic_speed") and db.settings[Effects.KEY].caustic_speed == 79,
        "Changing island style in Compare preserves the saved speed without applying it")
    stage.preview_preset = false
    db.settings.erase(Effects.KEY)
    stage.bay.set_region("bay")


func _check_preferences(profile: String) -> void:
    var patch := profile.path_join("effects.toml")
    var config := GameConfig.new()
    config.paths = [patch]
    root.add_child(config)
    var saved := {"graphics_effects": {"vertex_wind": 70, "wind_heading": 30}}
    check(Effects.values({}).is_empty(), "Start without any configured effects")
    var file := FileAccess.open(patch, FileAccess.WRITE)
    file.store_string("[preferences.graphics_effects]\nvertex_wind = 0\ndecals = 125\n")
    file.close()
    config._poll(true)
    var levels := Effects.values(saved)
    check(levels == {"vertex_wind": 70, "wind_heading": 30, "decals": 100}
        and not Effects.managed("vertex_wind"), "Prefer saved choices and clamp file defaults")
    levels.clear()
    check(Effects.values({}) == {"vertex_wind": 0, "decals": 100},
        "Comparing reads fresh levels independent of edits and saved choices")

    file = FileAccess.open(patch, FileAccess.WRITE)
    file.store_string("[profile]\noverride_saved_preferences = true\n[preferences.graphics_effects]\n"
        + "vertex_wind = 0\nwind_heading = -1\ndecals = 1.5\n")
    file.close()
    config._poll(true)
    check(Effects.managed("vertex_wind") and not Effects.managed("wind_heading")
        and not Effects.managed("decals"), "Reload locks only explicit valid levels, including zero")
    check(Effects.values(saved) == {"vertex_wind": 0, "wind_heading": 30},
        "Override the locked key and preserve saved detail levels")
    var replacement := GameConfig.new()
    replacement.paths = [profile.path_join("absent.toml")]
    root.add_child(replacement)
    check(not Effects.managed("vertex_wind") and Effects.values(saved) == saved.graphics_effects,
        "Replacing the configuration removes old locks before any change signal")
    var other := profile.path_join("other")
    DirAccess.make_dir_recursive_absolute(other)
    file = FileAccess.open(other.path_join(GameConfig.STOCK_PATCH), FileAccess.WRITE)
    file.store_string("[preferences.graphics_effects]\nvertex_wind = 25\n")
    file.close()
    replacement.use_profile(other)
    config.free()
    check(Effects.values({}).get("vertex_wind") == 25, "The replacement reads the new profile")
    replacement.use_profile("")
    check(not Effects.values({}).has("vertex_wind"), "Switching profiles drops the previous defaults")
    replacement.free()


func _check_nature() -> void:
    var stage = game.stage
    var lab = game.graphics_lab
    var nature = stage.nature
    var meadow := stage.bay.get_node("Meadow") as MeshInstance3D
    var layers := meadow.layers
    var custom := {"decals": 60, "decal_size": 75, "gpu_particles": 45, "pollen_speed": 80, "pollen_size": 90}
    lab.values_changed.emit(custom)
    check(is_instance_valid(nature._pollen), "Enable pollen on the island")
    if not nature._pollen: return
    # Avoid keeping the emitter's resources alive from inside the test.
    var drift_id: int = nature._pollen.process_material.get_instance_id()
    var mote_id: int = nature._pollen.draw_pass_1.get_instance_id()
    var stamp_id: int
    var transform: Transform3D
    if not stage.light.compatibility:
        check(nature._decals.size() == 8, "Enable all leaf projections")
        if nature._decals.is_empty(): return
        stamp_id = nature._decals[0].texture_albedo.get_instance_id()
        transform = nature._decals[0].transform
    lab.compare_changed.emit(true)
    check(nature.get_child_count() == 0 and meadow.layers == layers,
        "Compare frees the particle emitter and projections and restores the meadow")
    lab.compare_changed.emit(false)
    check(is_instance_valid(nature._pollen), "Resume restores the emitter")
    if not nature._pollen: return
    check(nature._pollen.process_material.get_instance_id() == drift_id
        and nature._pollen.draw_pass_1.get_instance_id() == mote_id
        and is_equal_approx(nature._pollen.speed_scale, 1.6), "Resume reuses pollen resources and reapplies speed")
    if not stage.light.compatibility:
        check(nature._decals.size() == 8 and nature._decals[0].texture_albedo.get_instance_id() == stamp_id
            and nature._decals[0].transform == transform and is_equal_approx(nature._decals[0].size.x, 4.42),
            "Resume reuses the leaf stamp at the same position and scale")
    lab.values_changed.emit({})
    check(nature.get_child_count() == 0 and meadow.layers == layers and not db.settings.has(Effects.KEY),
        "Reset removes the effects and saved overrides")
    lab.values_changed.emit({"gpu_particles": 50})
    check(is_equal_approx(nature._pollen.draw_pass_1.material.get_shader_parameter("mote_scale"), 1.)
        and is_equal_approx(nature._pollen.speed_scale, 1.), "Reusing the mesh restores default size and speed")
    lab.values_changed.emit({})


func _check_lighting() -> void:
    var stage = game.stage
    var light = stage.light
    var lab = game.graphics_lab
    db.settings.quality = 2
    stage.apply_graphics()
    stage.lighting(.3)
    var sun: float = light.daylight.light_energy
    var exposure: float = light.env.tonemap_exposure
    var preset: int = light._shadow_filter
    check(light._applied_shadow_filter == preset, "Apply the preset shadow kernel")
    lab.values_changed.emit({"soft_shadows": 0})
    check(light._applied_shadow_filter == RenderingServer.SHADOW_QUALITY_HARD, "Switch to hard shadows")
    lab.values_changed.emit({"soft_shadows": 0, "emissive_bloom": 68, "bloom_spread": 90})
    check(light._applied_shadow_filter == RenderingServer.SHADOW_QUALITY_HARD
        and is_equal_approx(sun, light.daylight.light_energy), "Keep the active kernel and sunlight during glow edits")
    lab.compare_changed.emit(true)
    check(light._applied_shadow_filter == preset, "Compare restores the preset shadow kernel")
    lab.compare_changed.emit(false)
    check(light._applied_shadow_filter == RenderingServer.SHADOW_QUALITY_HARD, "Resume restores the custom kernel")
    lab.values_changed.emit({"tone_mapping": 70, "tone_exposure": 100})
    check(is_equal_approx(light.env.tonemap_exposure, exposure * 2.), "Recalculate exposure from base lighting")
    if Effects.unavailable(stage, "hdr_lighting").is_empty():
        lab.values_changed.emit({"hdr_lighting": 60})
        check(is_equal_approx(light.daylight.light_energy, sun * 1.36)
            and is_equal_approx(light.env.tonemap_exposure, exposure), "HDR reapplies the sun and clears custom exposure")
    lab.values_changed.emit({})
    check(light._applied_shadow_filter == preset and is_equal_approx(light.daylight.light_energy, sun),
        "Reset returns to the original sun and kernel without compounding light")


# Fail if a rebuilt shore no longer leaves the reflection guards clear.
func _check_coast() -> void:
    var bay = game.stage.bay
    var water = bay.water_effects
    var flat: Vector2 = bay.FLAT + water.MEADOW_MARGIN
    var dry: Vector2 = bay.FLAT + water.TIDE_MARGIN + Vector2(.4,.4)
    for label in ["Meadow", "Tide"]:
        var mesh: Mesh = bay.get_node(label).mesh
        var arrays := mesh.surface_get_arrays(0)
        var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
        var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
        var half := flat if label == "Meadow" else dry
        var safe := not indices.is_empty()
        for i in range(0, indices.size(), 3):
            var a := vertices[indices[i]]
            var b := vertices[indices[i+1]]
            var c := vertices[indices[i+2]]
            if label == "Meadow" and a.y == 0. and b.y == 0. and c.y == 0.: continue
            var low := a.min(b).min(c)
            var high := a.max(b).max(c)
            if low.x < half.x and high.x > -half.x and low.z < half.y and high.z > -half.y:
                safe = false
                break
        check(safe, label + " triangles leave the reflection guard clear")


# Resize a private view synchronously, independent of the window manager.
func _check_mirror_motion() -> void:
    var bay = game.stage.bay
    var view := SubViewport.new()
    view.size = Vector2i(720, 1280)
    root.add_child(view)
    var camera := Camera3D.new()
    camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    view.add_child(camera)
    camera.fov = 39.8
    camera.look_at_from_position(Vector3(0., 4., 10.), Vector3.ZERO)
    var tide := MeshInstance3D.new()
    tide.material_override = bay.water_effects.material.duplicate()
    view.add_child(tide)
    var water := preload("res://world/scenery/water_effects.gd").new()
    view.add_child(water)
    water.setup(tide, bay.TIDE, bay.FLAT)
    water.apply({"planar_reflections": 60, "reflection_refresh": 0}, false)
    water._process(.2)
    check(water._mirror != null, "Capture the portrait view at the lowest refresh rate")
    if water._mirror:
        var first := water._camera.global_transform
        camera.rotate_y(.02)
        camera.position.x += .1
        water._process(.016)
        check(water._camera.global_transform == first, "Pace small turns and steps at the chosen rate")
        camera.rotate_y(PI)
        water._process(.016)
        check(is_equal_approx(water._camera.global_basis.z.z, camera.global_basis.z.z),
            "Reflect an abrupt turn on the first frame")
        camera.position.x += 12.
        water._process(.016)
        check(is_equal_approx(water._camera.global_position.x, camera.global_position.x),
            "Reflect a teleport without waiting for the next refresh")
        var portrait := water._mirror.size
        water.apply({"planar_reflections": 60, "reflection_refresh": 0, "reflection_resolution": 0}, false)
        camera.position.x += .1
        water._process(.11)
        check(water._mirror.size == portrait, "Defer resizing during mirror resolution edits")
        view.size = Vector2i(1280, 720)
        water._process(.016)
        check(is_equal_approx(water._mirror.size.aspect(), view.size.aspect()),
            "Cover the wider view immediately even during a resolution edit")
    camera.look_at_from_position(Vector3(.16,21.91552,81.55406), Vector3(.16,1.21,4.28))
    camera.set_orthogonal(80.,.06,170.)
    check(camera.is_position_in_frustum(Vector3(29.79,-.83,-.47)) and water._sees_water(camera,view.size),
        "Parallel corner rays can straddle a visible strip of sea")
    camera.cull_mask &= ~water.WATER_LAYER
    check(not water._sees_water(camera,view.size), "An excluded water layer needs no reflection")
    view.free()


func _check_mirror() -> void:
    var stage = game.stage
    var water = stage.bay.water_effects
    var lab = game.graphics_lab
    stage.arrive("bay", Vector2(.16,4.95), PI)
    stage.orbit = 0.
    stage.zoom = 10.72
    stage.pitch = 28.
    stage.snap_view()
    lab.values_changed.emit({"planar_reflections": 60, "reflection_refresh": 100})
    for i in 3: await RenderingServer.frame_post_draw
    check(water._mirror and water._shift > 0., "Skip reflected rows covered by the island")
    if not water._mirror: return
    var target: int = water._mirror.get_instance_id()
    var rows: float = water._shift * water._mirror.size.y
    check(is_equal_approx(rows, roundf(rows)), "Preserve the mirror texel grid")
    stage.pitch = 56.
    stage.snap_view()
    water._process(.04)
    check(water._mirror and water._dry_time > 0., "Keep a dormant target during a short crossing")
    stage.pitch = 15.
    stage.snap_view()
    water._process(.04)
    check(water._mirror and water._mirror.get_instance_id() == target and water._dry_time == 0.,
        "Resume on the same viewport when water returns")
    stage.pitch = 56.
    stage.snap_view()
    water._process(.3)
    check(not water._mirror, "Release the target when the view stays inland")
    lab.values_changed.emit({})
