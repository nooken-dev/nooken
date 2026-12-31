extends "res://qa/ui_test.gd"
## Exercise the live overlay against the same stage, settings and input as play.
const Effects := preload("res://world/graphics_effects.gd")
const Materials := preload("res://world/effects/materials.gd")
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
    check(Effects.entries().size() == 21 and Effects.defaults(stage).size() == 21, "Every effect has a preset value")
    check(Effects.values(db.settings).is_empty() and not water.is_processing() and not stage.nature.get_child_count(),
        "No manual overrides, extra outdoor nodes or reflection updates on a new island")
    check(Effects.saved({"graphics_effects": {"bad": 60, "decals": 101, "tone_mapping": "test", "vertex_wind": -1}}) == {"decals": 100},
        "Ignore unknown or invalid values and bound saved percentages")
    game.open("settings", {"category":"graphics"})
    await create_timer(.45).timeout
    var link := game.ui.overlay.find_child("OpenGraphicsLab", true, false) as Button
    check(is_instance_valid(link), "Settings has a Graphics lab action")
    if not link:
        await done()
        return
    game.ui.overlay.find_child("SettingsScroll",true,false).ensure_control_visible(link)
    await _shot("settings")
    await click(link)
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
    await _press("GraphicsToggle_soft_shadows")
    check(light.daylight.shadow_blur == 0. and not stage.footpath.active, "Click a toggle without walking underneath it")
    await _press("GraphicsToggle_soft_shadows")
    var shadow := _control("GraphicsSlider_soft_shadows") as HSlider
    shadow.value = 68.
    shadow.grab_focus()
    await keyboard(KEY_RIGHT)
    check(shadow.value == 69 and db.settings.graphics_effects.soft_shadows == 69, "Adjust strength with the focused slider")
    await _press("GraphicsCompare")
    check(stage.preview_preset and not shadow.editable and shadow.value == 50 and db.settings.graphics_effects.soft_shadows == 69,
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
    await _all_groups()
    await _press("GraphicsReset")
    check(not db.settings.has(Effects.KEY) and not water.is_processing() and not water._mirror
        and not stage.nature.get_child_count() and Materials._defines.is_empty() and light._effects.is_empty(),
        "Global reset releases optional resources and restores stock materials")
    await _group(3)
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
    await _press("GraphicsCompare")
    await keyboard(KEY_I)
    check(not game.graphics_lab and game.mode == "bag" and not stage.preview_preset, "Opening another menu ends comparison")
    game.close_all()
    await keyboard(KEY_F7)
    await keyboard(KEY_F7)
    check(not game.graphics_lab and not game.mode, "The same shortcut returns to unobstructed play")
    OS.unset_environment("NOOKEN_GAME_CONFIG")
    await done()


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
        await _shot(group.to_lower())
    await create_timer(.3).timeout
    if light.cinematic_supported:
        check(light.lens.auto_exposure_enabled and light.env.volumetric_fog_enabled and light.env.glow_enabled, "Activate HDR, fog and bloom on Light")
        check(light.env.ssao_enabled or light.contact and light.contact.visible, "Enable ambient occlusion")
        if not light.contact: check(light.env.ssil_enabled, "Enable indirect lighting")
    if not Effects.unavailable(stage, "depth_of_field"):
        check(light.lens.dof_blur_far_enabled, "Opt into depth of field on Light")
    check(light.env.adjustment_enabled and light.env.tonemap_white > 5., "Apply grading and tone mapping")
    check(Materials._values.values().all(func(value): return is_equal_approx(value, .71)), "Update the shared material channels")
    check(is_equal_approx(stage.nature._wind, 1.42) and stage.nature._pollen != null, "Set foliage motion and emit pollen")
    if not light.compatibility: check(stage.nature._decals.size() == 8, "Bound decals on the meadow")
    check(is_equal_approx(water.material.get_shader_parameter("gerstner_waves"), .71)
        and is_equal_approx(water.material.get_shader_parameter("caustics"), .71), "Update the live ocean shader")
    if DisplayServer.get_name() != "headless":
        check(water._mirror and water._mirror.size.x <= 512, "Reflect a visible shoreline in a bounded viewport")
    db.settings.reduced_motion = true
    game.apply_settings()
    check(not stage.nature._pollen and stage.nature._wind == 0., "Reduce motion suppresses pollen and wind overrides")
    db.settings.reduced_motion = false
    game.apply_settings()
    await _press("GraphicsCompare")
    check(not water._mirror and not stage.nature._pollen and not light.env.volumetric_fog_enabled, "Compare restores the original render budget")
    await _press("GraphicsCompare")
    check(stage.nature._pollen != null and water.is_processing(), "Resume restores outdoor effects")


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
    db.settings.quality = 0
    db.settings.render_percent = 100
    game.stage.apply_graphics()
    game.set_vsync(false)
    Engine.max_fps = 0
    var stage = game.stage
    stage.arrive("bay", Vector2(-10.,5.46), PI)
    stage.lighting(0.)
    stage.pitch = 21.
    stage.zoom = 9.4
    stage.orbit = .18
    stage.snap_view()
    print("GRAPHICS LAB ", RenderingServer.get_video_adapter_name(), " ", root.size, " Low")
    RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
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
        game._set_graphics_effects({entry.id: 65})
        game.graphics_lab.refresh()
        for i in 75: await RenderingServer.frame_post_draw
        await _sample(entry.id,150)
    game._set_graphics_effects(all)
    game.graphics_lab.refresh()
    for i in 120: await RenderingServer.frame_post_draw
    await _sample("all",240)
    for percent in [85,75,65,60,50]:
        db.settings.render_percent = percent
        stage.apply_graphics()
        for i in 60: await RenderingServer.frame_post_draw
        await _sample("all-scale-%d" % percent)
    db.settings.render_percent = 100
    game._set_graphics_effects({})
    game.close_graphics_lab()
    for i in 60: await RenderingServer.frame_post_draw
    await _sample("reset")
    check(not stage.bay.water_effects.is_processing() and not stage.nature.get_child_count()
        and Materials._defines.is_empty(), "Release optional effects after the sweep")
    await done()


func _sample(label: String, count := 180) -> void:
    var intervals: Array[float] = []
    var gpu: Array[float] = []
    var start := Time.get_ticks_usec()
    var last := start
    for i in count:
        game.stage.orbit = .18 + sin(float(i) / count * TAU) * .65
        await RenderingServer.frame_post_draw
        var now := Time.get_ticks_usec()
        intervals.append((now-last)*.001)
        last = now
        gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
    intervals.sort()
    gpu.sort()
    var mid := count >> 1
    print("BENCH %s fps=%.2f median=%.2f ms p95=%.2f ms gpu=%.2f ms" % [
        label, count*1000000./(last-start), intervals[mid], intervals[int(count*.95)], gpu[mid]])
