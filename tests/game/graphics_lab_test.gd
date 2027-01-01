extends "res://qa/ui_test.gd"
## Exercise the live overlay against the same stage, settings and input as play.
const Effects := preload("res://world/graphics_effects.gd")
const Materials := preload("res://world/effects/materials.gd")
const Props := preload("res://world/props.gd")
var _patch: String


func _control(id: String) -> Control:
    return game.graphics_lab.find_child(id, true, false)


func _group(index: int) -> void:
    var group := _control("GraphicsLabGroup") as OptionButton
    group.select(index)
    group.item_selected.emit(index)
    await process_frame
    await process_frame


func _press(id: String) -> void:
    var control := _control(id)
    if not control:
        check(false, "Find " + id)
        return
    var scroll := _control("GraphicsLabScroll") as ScrollContainer
    if scroll.is_ancestor_of(control): scroll.ensure_control_visible(control)
    await process_frame
    await click(control)
    if id == "GraphicsDetailsBack":
        # Let the rebuilt group's scroll position settle before the next click.
        await process_frame
        await process_frame


func _override(source: String) -> void:
    var revision := GameConfig.revision
    var file := FileAccess.open(_patch, FileAccess.WRITE)
    file.store_string(source)
    file.close()
    for i in 100:
        if GameConfig.revision != revision: return
        await create_timer(.05).timeout
    check(false, "The live configuration reloaded")


func _shot(label: String) -> void:
    if "--capture-lab" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
        await capture("graphics-" + label)


func exercise() -> void:
    if "--benchmark-lab" in OS.get_cmdline_user_args():
        await _benchmark()
        return
    var profile := profile_root().path_join("graphics-lab-%d" % Time.get_ticks_usec())
    _patch = profile.path_join("lab.toml")
    OS.set_environment("NOOKEN_GAME_CONFIG", _patch)
    await boot(profile)
    var stage = game.stage
    var light = stage.light
    var water = stage.bay.water_effects
    db.settings.quality = 0
    game.apply_settings()
    check(Effects.entries().size() == 23 and Effects.defaults(stage).size() == 59, "Every effect and detail has a preset value")
    check(Effects.values(db.settings).is_empty() and not water.is_processing() and not stage.nature.get_child_count(),
        "No manual overrides, extra outdoor nodes or reflection updates on a new island")
    check(Effects.saved({"graphics_effects": {"bad": 60, "decals": 101, "tone_mapping": "test", "vertex_wind": -1}}) == {"decals": 100},
        "Ignore unknown or invalid values and bound saved percentages")
    game.open("settings", {"category":"graphics"})
    await create_timer(.45).timeout
    var link := game.ui.overlay.find_child("OpenVisualEffects", true, false) as Button
    check(is_instance_valid(link), "Display & graphics offers Visual effects")
    if not link:
        await done()
        return
    game.ui.overlay.find_child("SettingsScroll",true,false).ensure_control_visible(link)
    await _shot("settings")
    await click(link)
    await create_timer(.3).timeout
    var preview := game.ui.overlay.find_child("GraphicsLivePreview", true, false) as Button
    check(game.mode == "visual_effects" and not game.graphics_lab and preview and not preview.disabled,
        "Visual effects offers live preview inside Settings")
    if not preview:
        await done()
        return
    check(preview.tooltip_text.contains("F7") and preview.accessibility_description.contains("F7"),
        "Live preview announces the default shortcut")
    await _shot("visual-effects")
    await click(preview)
    await create_timer(.45).timeout
    check(game.mode == "" and game.graphics_lab and game.graphics_lab.is_visible_in_tree(), "Open a modeless panel over live play")
    if not game.graphics_lab:
        await done()
        return
    var panel := _control("GraphicsLabPanel")
    check(root.get_visible_rect().grow(1.).encloses(panel.get_global_rect()), "Keep the entire lab in view")
    var start := panel.global_position
    var header := _control("GraphicsLabHeader").get_global_rect()
    var point := header.position + Vector2(header.size.x * .25, header.size.y * .5)
    for step in 3:
        var event: InputEventMouse
        if step == 1:
            event = InputEventMouseMotion.new()
            event.button_mask = MOUSE_BUTTON_MASK_LEFT
            point.x -= 70.
        else:
            event = InputEventMouseButton.new()
            event.button_index = MOUSE_BUTTON_LEFT
            event.pressed = step == 0
        event.position = point
        event.global_position = point
        root.push_input(event,true)
        await process_frame
    check(panel.global_position.x < start.x - 50., "Dragging the header moves the lab")
    var zoom: float = stage.zoom
    await hit(panel.get_global_rect().get_center(), MOUSE_BUTTON_WHEEL_DOWN)
    check(stage.zoom == zoom, "Scrolling the lab leaves the camera alone")
    await hit(Vector2(110, 250), MOUSE_BUTTON_WHEEL_DOWN)
    check(stage.zoom != zoom, "Zoom remains live beside the lab")
    var start_position: Vector3 = stage.player.position
    game.force_input = true
    for down in [true, false]:
        var key := InputEventKey.new()
        key.keycode = KEY_D
        key.physical_keycode = KEY_D
        key.pressed = down
        Input.parse_input_event(key)
        await create_timer(.18).timeout
    check(stage.player.position.distance_to(start_position) > .03 and game.graphics_lab != null,
        "Walk on the island while the panel is open")
    # Low uses hard shadows on Compatibility and filtered shadows elsewhere.
    var preset_shadows := 0 if light.compatibility else 50
    if not preset_shadows:
        await _press("GraphicsToggle_soft_shadows")
        check(light._effects.soft_shadows > 0, "Enable filtering on the Compatibility renderer")
    await _press("GraphicsToggle_soft_shadows")
    check(light.daylight.shadow_blur == 0. and not stage.footpath.active, "Click a toggle without walking underneath it")
    await _press("GraphicsToggle_soft_shadows")
    var shadow := _control("GraphicsSlider_soft_shadows") as HSlider
    shadow.value = 68.
    shadow.grab_focus()
    await keyboard(KEY_RIGHT)
    check(shadow.value == 69 and db.settings.graphics_effects.soft_shadows == 69, "Adjust strength with the focused slider")
    await _press("GraphicsCompare")
    check(stage.preview_preset and not shadow.editable and shadow.value == preset_shadows and db.settings.graphics_effects.soft_shadows == 69
        and _control("GraphicsLabStatus").text == "Comparing" and _control("GraphicsReset").disabled,
        "Compare locks the controls and keeps the custom value")
    await keyboard(KEY_ESCAPE)
    check(not game.graphics_lab and not stage.preview_preset and light._effects.soft_shadows == 69, "Escape restores custom rendering")
    for frame in 90:
        if not db.settings_autosaving: break
        await process_frame
    check(Effects.saved(db.prefs("settings")).get("soft_shadows") == 69, "Persist the choice after closing")
    await keyboard(KEY_F7)
    check(game.graphics_lab != null and not game.mode, "F7 reopens the lab while playing")
    if not game.graphics_lab:
        await done()
        return
    await _press("GraphicsReset_soft_shadows")
    check(not db.settings.has(Effects.KEY) and light._effects.is_empty(), "Reset a single row to the active preset")
    await _test_details()
    await _all_groups()
    await _press("GraphicsReset")
    check(not db.settings.has(Effects.KEY) and not water.is_processing() and not water._mirror
        and not stage.nature.get_child_count() and Materials.Paint._defines.is_empty() and light._effects.is_empty(),
        "Global reset releases optional resources and restores stock materials")
    await _group(Effects.groups().find("Camera"))
    var damping := _control("GraphicsSlider_camera_damping") as HSlider
    damping.value = 0.
    stage.orbit += .3
    stage.update_view(.01)
    check(is_zero_approx(angle_difference(stage.yaw, stage.orbit)), "Zero damping snaps the camera to the target")
    damping.value = 85.
    stage.orbit += .3
    stage.update_view(.01)
    check(absf(angle_difference(stage.yaw, stage.orbit)) > .25, "Strong damping eases the same turn")
    await _override("[profile]\noverride_saved_preferences = true\n[preferences.graphics_effects]\ncamera_damping = 25\n")
    check(not damping.editable and damping.value == 25 and stage._damping_rate > 1., "Live TOML can lock an individual strength")
    await _override("")
    check(damping.editable and damping.value == 85 and stage._damping_rate < 1., "Removing a file override recovers the saved setting")
    await _settings_round_trip()
    if not game.graphics_lab:
        await done()
        return
    await _press("GraphicsCompare")
    await keyboard(KEY_I)
    check(not game.graphics_lab and game.mode == "bag" and not stage.preview_preset, "Opening another menu ends comparison")
    game.close_all()
    await keyboard(KEY_F7)
    await keyboard(KEY_F7)
    check(not game.graphics_lab and not game.mode, "The same shortcut returns to unobstructed play")
    OS.unset_environment("NOOKEN_GAME_CONFIG")
    await done()


func _settings_round_trip() -> void:
    await _press("GraphicsDetails_camera_damping")
    var turn := _control("GraphicsSlider_turn_damping") as HSlider
    turn.value = 67
    await _press("GraphicsCompare")
    await _press("GraphicsSettings")
    await process_frame
    var target := game.ui.overlay.find_child("GraphicsSlider_turn_damping",true,false) as HSlider
    check(game.mode == "visual_effects" and not game.graphics_lab and not game.stage.preview_preset
        and target and target.editable and target.value == 67, "Return from Compare to the same custom detail in Settings")
    if not target: return
    target.grab_focus()
    await keyboard(KEY_RIGHT)
    check(target.value == 68 and db.settings.graphics_effects.turn_damping == 68,
        "Keyboard tuning in Settings updates the shared preference")
    await keyboard(KEY_F7)
    check(game.mode.is_empty() and game.trail.is_empty() and game.graphics_lab
        and _control("GraphicsLabGroup").text == "Camera" and _control("GraphicsSlider_turn_damping")
        and _control("GraphicsSlider_turn_damping").value == 68,
        "F7 previews the selected group and detail with the latest Settings edit")


func _test_details() -> void:
    var stage = game.stage
    var env: Environment = stage.light.env
    await _press("GraphicsDetails_emissive_bloom")
    var emission := _control("GraphicsSlider_bloom_emission") as HSlider
    check(not emission.editable, "Open the tuning page before enabling bloom")
    await _press("GraphicsToggle_emissive_bloom")
    stage.lighting(1.)
    emission.value = 82
    var threshold := _control("GraphicsSlider_bloom_threshold") as HSlider
    threshold.value = 30
    check(is_equal_approx(Props.Kit._window_emission,.82) and env.glow_enabled
        and env.glow_hdr_threshold < 1.45 and env.glow_blend_mode == Environment.GLOW_BLEND_MODE_ADDITIVE,
        "Night windows emit above an adjustable bloom threshold")
    var lamp := Props.Kit.make("lamp_desk",0)
    for on in [false,true]:
        Props.update_model(db,lamp,{"kind":"lamp_desk","lit":on})
        check(lamp.get_node("Craft").get_instance_shader_parameter("bulb_lit") == on, "Desk bulb follows its switch")
    lamp.free()
    await _press("GraphicsToggle_emissive_bloom")
    check(not emission.editable and not env.glow_enabled and Props.Kit._window_emission == 0.
        and not stage.light._effects.has("bloom_emission"), "Switch off window emission without losing the tuning")
    await _press("GraphicsToggle_emissive_bloom")
    check(emission.editable and emission.value == 82 and threshold.value == 30, "Restore the bulb tuning")
    await _press("GraphicsCompare")
    check(not emission.editable and not env.glow_enabled and emission.value == 50, "Compare with the Low preset on a detail page")
    await _press("GraphicsCompare")
    await _press("GraphicsReset_bloom_threshold")
    check(emission.value == 82 and threshold.value == 50, "Reset one detail independently")
    await _press("GraphicsReset_emissive_bloom")
    check(not db.settings.has(Effects.KEY) and not env.glow_enabled, "Reset the parent and all its details")
    await _press("GraphicsDetailsBack")
    check(_control("GraphicsDetails_emissive_bloom").has_focus(), "Return to the original detail button")
    stage.lighting(0.)
    if stage.light.compatibility:
        db.settings.quality = 1
        game.apply_settings()
    await _press("GraphicsDetails_soft_shadows")
    var reach := _control("GraphicsSlider_shadow_distance") as HSlider
    reach.value = 68
    check(stage.light._effects.get("soft_shadows") == 50 and not db.settings.graphics_effects.has("soft_shadows"),
        "A tuned detail can use an inherited parent")
    await _override("[profile]\noverride_saved_preferences = true\n[preferences.graphics_effects]\nshadow_distance = 10\n")
    check(reach.value == 10 and not reach.editable and _control("GraphicsSlider_soft_shadows").editable,
        "Lock one tuning value without blocking the parent")
    await _override("")
    check(reach.value == 68 and reach.editable, "Removing a detail lock restores the saved value")
    await _press("GraphicsDetailsBack")
    await _press("GraphicsReset_soft_shadows")
    check(not db.settings.has(Effects.KEY), "Reset a parent with only a detail override")
    if stage.light.compatibility:
        db.settings.quality = 0
        game.apply_settings()


func _all_groups() -> void:
    var stage = game.stage
    var light = stage.light
    var water = stage.bay.water_effects
    stage.arrive("bay", Vector2(.15,-13.), PI)
    stage.orbit = 0.
    stage.pitch = 16.
    stage.zoom = 6.
    stage.snap_view()
    for index in Effects.groups().size():
        await _group(index)
        var group: String = Effects.groups()[index]
        for entry: Dictionary in Effects.entries():
            if entry.group != group: continue
            var slider := _control("GraphicsSlider_" + entry.id) as HSlider
            var toggle := _control("GraphicsToggle_" + entry.id) as Button
            check(slider != null and toggle != null and slider.accessibility_name.contains(entry.label), "Find " + entry.label)
            if not slider.editable:
                check(toggle.disabled and not toggle.accessibility_description.is_empty(), "Explain the limit for " + entry.label)
                continue
            slider.value = 71.
            check(Effects.saved(db.settings).get(entry.id) == 71, "Live strength for " + entry.label)
            await _press("GraphicsDetails_" + entry.id)
            for detail: Dictionary in Effects.tuning(entry.id):
                var control := _control("GraphicsSlider_" + detail.id) as HSlider
                check(control.editable and control.value == detail["default"], "Open " + detail.label)
                control.value = 62.
                check(Effects.saved(db.settings).get(detail.id) == 62, "Live tuning for " + detail.label)
            await _press("GraphicsDetailsBack")
        await _shot(group.to_lower())
    await create_timer(.3).timeout
    if light.cinematic_supported:
        check(light.lens.auto_exposure_enabled and light.env.volumetric_fog_enabled and light.env.glow_enabled, "Activate HDR, fog and bloom on Light")
        check(light.env.ssao_enabled or light.contact and light.contact.visible, "Enable ambient occlusion")
        if not light.contact: check(light.env.ssil_enabled, "Enable indirect lighting")
    if not Effects.unavailable(stage, "depth_of_field"):
        check(light.lens.dof_blur_far_enabled, "Opt into depth of field on Light")
    check(light.env.adjustment_enabled and light.env.tonemap_white > 5., "Apply grading and tone mapping")
    check(Materials.CONTROLS.all(func(id): return is_equal_approx(Materials._values[id], .71))
        and Materials.TUNING.all(func(id): return is_equal_approx(Materials._values[id], .62)), "Update the shared material channels")
    if light.cinematic_supported:
        check(is_equal_approx(light.env.volumetric_fog_length,57.6) and light.env.volumetric_fog_density > .06
            and is_equal_approx(light.env.volumetric_fog_sky_affect,.62), "Adjust mist range, density and sky coverage")
    else:
        check(not light.env.volumetric_fog_enabled and not Effects.unavailable(stage, "fog_sky").is_empty(),
            "Keep volumetric fog and its controls unavailable outside Forward+")
    check(is_equal_approx(stage.nature._wind, 1.42) and stage.nature._pollen != null, "Set foliage motion and emit pollen")
    check(is_equal_approx(stage.nature._pollen.speed_scale,1.24) and stage.nature._heading != Vector2.RIGHT,
        "Set pollen speed and turn the breeze")
    if not light.compatibility: check(stage.nature._decals.size() == 8 and stage.nature._decals[0].size.x > 3.4, "Bound and resize meadow decals")
    check(is_equal_approx(water.material.get_shader_parameter("gerstner_waves"), .71)
        and is_equal_approx(water.material.get_shader_parameter("caustics"), .71), "Update the live ocean shader")
    if DisplayServer.get_name() != "headless":
        check(water._mirror and water._mirror.size.x <= 1024, "Reflect a visible shoreline in a bounded viewport")
        check(water._camera and not water._camera.is_physics_interpolated(),
            "Reflect the current view without a second interpolation step")
        check(water._max_side > (320 if water._compact else 512) and water._moving_interval < 1./30.,
            "Raise mirror resolution and follow moving cameras faster")
    check(is_equal_approx(water.material.get_shader_parameter("shore_width"),.62)
        and is_equal_approx(stage.bay._lawn.get_shader_parameter("shore_width"),.62)
        and is_equal_approx(water.material.get_shader_parameter("swell_speed"),.62),
        "Use the same shallow band on wet sand and moving water")
    await _check_reduced_motion()
    var house := Props.Pieces.material_for(0)
    var tuned: Shader = house.shader
    var strokes: Texture2D = house.get_shader_parameter("strokes")
    check(tuned != Props.Pieces.FORM and Materials.Paint.original(tuned) == Props.Pieces.FORM
        and Props.Pieces.material_for(1).shader == tuned, "Share one tuned shader across scenery palettes")
    await _press("GraphicsCompare")
    check(not water._mirror and not stage.nature._pollen and not light.env.volumetric_fog_enabled, "Compare restores the original render budget")
    check(house.shader == Props.Pieces.FORM, "Compare uses the original shader without changing its code")
    await _press("GraphicsCompare")
    check(stage.nature._pollen != null and water.is_processing(), "Resume restores outdoor effects")
    check(house.shader == tuned and strokes != null and house.get_shader_parameter("strokes") == strokes,
        "Resume reuses the compiled variant and keeps the material's textures")


func _check_reduced_motion() -> void:
    var stage = game.stage
    var water = stage.bay.water_effects
    db.settings.reduced_motion = true
    game.apply_settings()
    check(not stage.nature._pollen and stage.nature._wind == 0., "Reduce motion suppresses pollen and wind overrides")
    check(water.material.get_shader_parameter("still_water_effects") and stage.bay._lawn.get_shader_parameter("still_water_effects"),
        "Reduce motion holds both the sea and its wet shoreline still")
    await _press("GraphicsCompare")
    check(stage.preview_preset and stage.nature._wind == 0., "Reduce motion also suppresses the preset breeze")
    await _press("GraphicsCompare")
    await _group(Effects.groups().find("Water"))
    for row in [["gerstner_waves","wave_speed","wave_length"], ["caustics","caustic_speed","caustic_scale"]]:
        await _press("GraphicsDetails_" + row[0])
        var speed := _control("GraphicsSlider_" + row[1]) as HSlider
        var scale := _control("GraphicsSlider_" + row[2]) as HSlider
        check(not speed.editable and speed.value == 62 and speed.accessibility_description.contains("Reduce motion"),
            "Explain the paused speed and keep its value for " + row[0])
        check(scale.editable and _control("GraphicsSlider_" + row[0]).editable,
            "Keep static water controls available for " + row[0])
        await _press("GraphicsDetailsBack")
    db.settings.reduced_motion = false
    game.apply_settings()
    check(is_equal_approx(stage.nature._wind, 1.42) and stage.nature._pollen and not water.material.get_shader_parameter("still_water_effects")
        and Effects.unavailable(stage,"wave_speed").is_empty() and Effects.unavailable(stage,"caustic_speed").is_empty(),
        "Turning off Reduce motion restores the wind, pollen and both water speeds")


# Keep measurement separate from the input suite. Warm each pass before the
# orbit so shader compilation and loading do not dominate steady-state cost.
func _benchmark() -> void:
    if DisplayServer.get_name() == "headless":
        check(false, "Graphics lab benchmarks require a rendered viewport")
        quit(1)
        return
    seed(11987)
    await boot()
    game.close_all()
    game.force_input = true
    var shore := "--shore" in OS.get_cmdline_user_args()
    var high := shore and "--high" in OS.get_cmdline_user_args()
    db.settings.quality = 2 if high else 0
    db.settings.render_percent = 100
    game.stage.apply_graphics()
    game.set_vsync(false)
    Engine.max_fps = 0
    var stage = game.stage
    print("GRAPHICS LAB ", RenderingServer.get_video_adapter_name(), " ", root.size, " High" if high else " Low")
    RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
    if shore:
        await _benchmark_shore(400 if high else 250)
        await done()
        return
    stage.arrive("bay", Vector2(-10.,5.46), PI)
    stage.lighting(0.)
    stage.pitch = 21.
    stage.zoom = 9.4
    stage.orbit = .18
    stage.snap_view()
    for i in 90: await RenderingServer.frame_post_draw
    for i in 3: await _sample("preset")
    game.open_graphics_lab()
    for i in 45: await RenderingServer.frame_post_draw
    for i in 2: await _sample("panel")
    var all := {}
    for entry: Dictionary in Effects.entries():
        var reason := Effects.unavailable(stage,entry.id)
        if reason:
            print("SKIP ", entry.id, " ", reason)
            continue
        all[entry.id] = 65
        game.set_graphics_effects({entry.id: 65})
        game.graphics_lab.refresh()
        for i in 75: await RenderingServer.frame_post_draw
        await _sample(entry.id,150)
    game.set_graphics_effects(all)
    game.graphics_lab.refresh()
    for i in 120: await RenderingServer.frame_post_draw
    await _sample("all",240)
    for percent in [85,75,65,60,50]:
        db.settings.render_percent = percent
        stage.apply_graphics()
        for i in 60: await RenderingServer.frame_post_draw
        await _sample("all-scale-%d" % percent)
    db.settings.render_percent = 100
    game.set_graphics_effects({})
    game.close_graphics_lab()
    for i in 60: await RenderingServer.frame_post_draw
    await _sample("reset")
    check(not stage.bay.water_effects.is_processing() and not stage.nature.get_child_count()
        and Materials.Paint._defines.is_empty(), "Release optional effects after the sweep")
    await done()


func _benchmark_shore(count: int) -> void:
    var stage = game.stage
    game.wall_clock_mode = "Day"
    stage.arrive("bay", Vector2(-5., -13.), PI)
    stage.orbit = .02
    stage.pitch = 16.
    stage.zoom = 7.
    stage.lighting(0.)
    stage.snap_view()
    game.open_graphics_lab()
    var scenes := {
        "stock": {},
        "mirror": {"planar_reflections": 68},
        "waves": {"gerstner_waves": 75, "caustics": 50, "shoreline": 80, "shore_width": 65},
        "ground": {"ground_detail": 90, "ground_wetness": 74, "normal_mapping": 70,
            "procedural_noise": 65, "pbr_materials": 60},
        "fog": {"volumetric_fog": 55, "fog_sunlight": 68},
        "reset": {},
        "dark": {"emissive_bloom": 0},
        "bloom": {"emissive_bloom": 75, "bloom_emission": 74, "bloom_spread": 70},
    }
    for label: String in scenes:
        if label == "dark":
            stage.arrive("bay", Vector2(-4.1, 4.25), PI)
            stage.orbit = 0.
            stage.pitch = 12.
            stage.zoom = 7.5
            stage.snap_view()
            game.wall_clock_mode = "Night"
            stage.lighting(.98)
        game.set_graphics_effects(scenes[label])
        game.graphics_lab.refresh()
        for i in 105: await RenderingServer.frame_post_draw
        await _sample(label, count, .03, .54)


func _sample(label: String, count := 180, center := .18, sweep := .65) -> void:
    var intervals: Array[float] = []
    var gpu: Array[float] = []
    var water = game.stage.bay.water_effects
    var pose := Transform3D()
    var reflected := 0
    var calls := 0
    var primitives := 0
    var draws := 0
    var start := Time.get_ticks_usec()
    var last := start
    for i in count:
        game.stage.orbit = center + sin(float(i) / count * TAU) * sweep
        await RenderingServer.frame_post_draw
        var now := Time.get_ticks_usec()
        intervals.append((now-last)*.001)
        last = now
        gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
        draws += root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
        # A capped SubViewport retains its previous counters between updates.
        if water._mirror and water._camera.global_transform != pose:
            pose = water._camera.global_transform
            reflected += 1
            calls += water._mirror.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
            primitives += water._mirror.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
    intervals.sort()
    gpu.sort()
    var mid := count >> 1
    var seconds := (last-start) * .000001
    print("BENCH %s fps=%.2f median=%.2f ms p95=%.2f ms gpu=%.2f ms draws=%.1f" % [
        label, count/seconds, intervals[mid], intervals[int(count*.95)], gpu[mid], float(draws)/count])
    if reflected:
        print("MIRROR %d/%d camera updates (%.1f Hz), %.1f draws and %.0f primitives per update" % [
            reflected, count, reflected/seconds, float(calls)/reflected, float(primitives)/reflected])
