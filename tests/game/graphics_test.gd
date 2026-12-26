extends "res://qa/ui_test.gd"
## Real viewport and walk on a disposable island. The elapsed time is a
## measurement, never a universal FPS assertion across machines.
const Walk = preload("res://runtime/diagnostic.gd")

func exercise():
    await boot()
    if "--fullscreen" in OS.get_cmdline_user_args():
        game.windows.fullscreen(true)
        var deadline := Time.get_ticks_msec()+3500
        var target := DisplayServer.screen_get_size(root.current_screen)
        while (root.mode!=Window.MODE_FULLSCREEN or root.size!=target) and Time.get_ticks_msec()<deadline:
            await process_frame
        check(root.mode==Window.MODE_FULLSCREEN and root.size==target,"Walk fills the requested display")
        if failures:
            await done()
            return
    var native_size := root.size
    var screen := root.get_visible_rect()
    var light = game.stage.light
    var saved: int = db.graphics_quality()
    print("GRAPHICS ",RenderingServer.get_video_adapter_name()," · ",native_size," · default ",saved)
    if RenderingServer.get_video_adapter_type()==RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU and OS.get_name()=="Linux":
        check(saved==0,"A new island starts on Light on a Linux integrated GPU")
    db.settings.quality = 0
    game.apply_settings()
    game.set_vsync(false)
    for frame in 18: await process_frame
    var scale := root.scaling_3d_scale
    var lod := root.mesh_lod_threshold
    var pixels := Vector2(native_size) * scale
    var compact: bool = light.compact_gpu()
    var integrated: bool = light.integrated_scene()
    var limit := 1152.*648. if compact else 1920.*1080.
    if integrated: limit = 1536.*864.
    var area := float(native_size.x) * native_size.y
    check(is_equal_approx(pixels.x*pixels.y, minf(area,limit)), "Light preserves detail within the world pixel budget")
    if compact and area > 1920.*1080.:
        light.set_desktop(true)
        var behind := 1344.*756. if integrated else 960.*540.
        check(is_equal_approx(area * root.scaling_3d_scale**2, behind), "Desktop uses its separate world pixel budget")
        light.set_desktop(false)
        check(is_equal_approx(root.scaling_3d_scale, scale), "Closing the desktop recovers the full world budget")
    if native_size.x*native_size.y >= 3000000:
        check(scale < 1. and lod > 1., "Large displays use simpler geometry at the lower internal resolution")
    check(root.size == native_size and root.get_visible_rect() == screen, "The desktop keeps its full canvas")
    check(light.daylight.shadow_enabled, "The sun still casts shadows on Light")
    var scenery := preload("res://assets/shaders/scenery_lighting.gdshaderinc")
    check(scenery.code.contains("vertex_lighting")==integrated,"Only integrated hardware switches scenery lighting on Light")
    var walking_preset := 1 if OS.get_environment("NOOKEN_BENCH_BALANCED")=="1" else 0
    if walking_preset:
        db.settings.quality = walking_preset
        game.apply_settings()
        scale = root.scaling_3d_scale
        for frame in 18: await process_frame
    print("ISLAND ",Vector2i((Vector2(native_size)*scale).round())," · 3D scale ",scale,
        " · mesh threshold ",root.mesh_lod_threshold)
    var walk = Walk.new()
    game.add_child(walk)
    walk.app = game
    await walk.measure()
    check(walk.problems.is_empty(), "Movement and camera input cover the standard walking route")
    await _shoreline_visibility()
    await RenderingServer.frame_post_draw
    var before := root.get_texture().get_image().get_size()
    game.work_focus.enter()
    check(root.disable_3d and is_equal_approx(root.scaling_3d_scale,.1), "Focus releases the island buffers")
    game.apply_settings()
    check(root.disable_3d and is_equal_approx(root.scaling_3d_scale,.1), "Settings changes leave Focus quiet")
    game.work_focus.leave()
    check(not root.disable_3d and is_equal_approx(root.scaling_3d_scale,scale), "Leaving Focus restores the 3D budget")
    db.settings.quality = 1
    game.apply_settings()
    var balanced := root.scaling_3d_scale
    var aa := root.screen_space_aa==Viewport.SCREEN_SPACE_AA_SMAA if integrated else root.msaa_3d==Viewport.MSAA_2X
    check(balanced>=scale and aa and light.env.glow_enabled,
        "Balanced retains finer edges and glow")
    if light.compact_gpu():
        var budget := 1792.*1008. if integrated else 1440.*810.
        check(is_equal_approx(area*balanced*balanced, minf(area,budget)) and
            light.daylight.directional_shadow_mode==DirectionalLight3D.SHADOW_ORTHOGONAL,
            "Balanced controls world pixels and sun passes on shared GPUs")
    db.settings.quality = 2
    game.apply_settings()
    # The camera applies distance blur when it updates the view.
    await process_frame
    await RenderingServer.frame_post_draw
    check(not scenery.code.contains("vertex_lighting"),"High restores per-pixel scenery shading")
    var sun: DirectionalLight3D = light.daylight
    if integrated:
        check(is_equal_approx(area * root.scaling_3d_scale**2, minf(area, 1408. * 784.)) and
            root.msaa_3d == Viewport.MSAA_DISABLED and root.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA,
            "High on integrated hardware controls shaded pixels and uses screen-space antialiasing")
        check(sun.shadow_enabled and sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS and
            not light.env.glow_enabled and not light.env.ssao_enabled and not light.lens.dof_blur_far_enabled,
            "The integrated High budget keeps soft shadows and skips the expensive post-processing passes")
    else:
        var large_discrete: bool = light._discrete_high() and area >= 1920. * 1080.
        var aa_ok := (root.msaa_3d == Viewport.MSAA_DISABLED and root.screen_space_aa == Viewport.SCREEN_SPACE_AA_SMAA
            if large_discrete else root.msaa_3d == Viewport.MSAA_4X)
        check(is_equal_approx(root.scaling_3d_scale,1.) and is_equal_approx(root.mesh_lod_threshold,1.) and
            aa_ok, "High keeps native 3D, full geometry and antialiasing for the output")
    if OS.get_name()=="Linux" and RenderingServer.get_current_rendering_method()=="forward_plus" and \
            RenderingServer.get_video_adapter_type()==RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
        check(sun.shadow_enabled and sun.directional_shadow_mode==DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS and
            is_equal_approx(sun.directional_shadow_max_distance,41.), "High keeps all four cascades and full sun coverage")
        check(is_zero_approx(sun.light_angular_distance) and not sun.directional_shadow_blend_splits and
            sun.shadow_blur>1., "High filters one soft sun shadow per pixel")
        var limited_blur := DisplayServer.get_name() == "Wayland" and "(NVK " in RenderingServer.get_video_adapter_name()
        var supports_blur := not limited_blur or root.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
        check(light.env.glow_enabled and (light.env.ssao_enabled or light.contact!=null) and
            light.lens.dof_blur_far_enabled == supports_blur, "High keeps glow and contact shading, with distance blur on supported drivers and window modes")
    if light.lens.dof_blur_far_enabled:
        # At High an app screen far behind the player, as in a big plugin town, stays sharp too.
        var far_eye: Camera3D = root.get_camera_3d()
        var far_screen := MeshInstance3D.new()
        far_screen.add_to_group(light.SHARP_SCREENS)
        game.stage.add_child(far_screen)
        far_screen.global_position = far_eye.global_position - far_eye.global_transform.basis.z * (game.stage.distance + 30.)
        await create_timer(.6).timeout
        check(light.lens.dof_blur_far_distance > game.stage.distance + 30.,
            "At High an app screen far behind the player stays in focus (%.1f)" % light.lens.dof_blur_far_distance)
        far_screen.queue_free()
        await create_timer(.6).timeout
    await _ultra(sun, light)
    db.settings.quality = walking_preset
    game.apply_settings()
    await RenderingServer.frame_post_draw
    check(root.get_texture().get_image().get_size()==before and before==native_size and
        is_equal_approx(root.scaling_3d_scale,scale), "Changing presets preserves the output texture dimensions")
    # Let the final MSAA and shadow atlas changes present before teardown.
    for frame in 18: await process_frame
    await done()


func _shoreline_visibility() -> void:
    var viewport := SubViewport.new()
    viewport.size = Vector2i(640,360)
    viewport.world_3d = root.world_3d
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(viewport)
    var camera := Camera3D.new()
    # These are instant cuts. At high frame rates both views can be drawn
    # in one physics tick, before an interpolated camera has turned around.
    camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    camera.cull_mask = 1 << 19
    viewport.add_child(camera)
    camera.make_current()
    var shore: Node3D = game.stage.bay.get_node("Archipelago")
    for kind: String in ["Verge", "Shingle", "Starfish"]:
        var batches := shore.find_children(kind+"*", "MultiMeshInstance3D", false, false)
        check(not batches.is_empty(), "%s batches are generated on the shoreline"%kind)
        if batches.is_empty(): continue
        var detail := batches[0] as MultiMeshInstance3D
        var layers := detail.layers
        detail.layers = camera.cull_mask
        var center := detail.global_transform * detail.get_aabb().get_center()
        var eye := center + Vector3(0.,16.,30.)
        camera.look_at_from_position(eye,center)
        await process_frame
        # Render statistics trail by a frame; under load one frame can still report the last view.
        for _frame in 3: await RenderingServer.frame_post_draw
        check(viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_OBJECTS_IN_FRAME)>0,
            "%s renders when the zoomed-out camera can see it"%kind)
        camera.look_at(2.*eye-center)
        await process_frame
        for _frame in 3: await RenderingServer.frame_post_draw
        check(viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_OBJECTS_IN_FRAME)==0,
            "%s is culled when the camera looks away"%kind)
        detail.layers = layers
    viewport.queue_free()


func _ultra(sun: DirectionalLight3D, light):
    var previous := Vector3(sun.directional_shadow_split_1,sun.directional_shadow_split_2,sun.directional_shadow_split_3)
    var previous_lod := root.mesh_lod_threshold
    var stage = game.stage
    var tree: MeshInstance3D = stage.nodes.lower_pear
    var base := tree.mesh
    var paint := tree.material_override
    var center: Vector3 = stage.blocks.lower_pear.center
    db.settings.quality = 3
    game.apply_settings()
    stage.frame_screens(0.,center,3.4,7.)
    await RenderingServer.frame_post_draw
    check(is_equal_approx(root.scaling_3d_scale,1.) and root.msaa_3d==Viewport.MSAA_8X and
        root.mesh_lod_threshold < 1., "Ultra keeps native resolution with finer geometry")
    check(sun.directional_shadow_mode==DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS and
        is_equal_approx(sun.directional_shadow_max_distance,41.) and
        sun.directional_shadow_split_1 * sun.directional_shadow_max_distance < 6.2 and
        not sun.directional_shadow_blend_splits and is_zero_approx(sun.light_angular_distance) and
        sun.shadow_blur>0., "Ultra filters close shadows and keeps island coverage")
    if not light.compatibility:
        check(light.env.ambient_light_source==Environment.AMBIENT_SOURCE_SKY and
            light.env.ambient_light_sky_contribution>0., "Ultra mixes filtered skylight into the ambient fill")
    var detail := tree.mesh
    check(detail!=base and tree.material_override==paint and stage.nodes.west_pear.mesh==base,
        "Only a nearby pear tree changes mesh and retains its animated paint")
    stage.frame_screens(0.,center,5.8,7.)
    check(tree.mesh==detail, "The close model stays in place near the exit distance")
    stage.frame_screens(0.,center,7.,7.)
    check(tree.mesh==base, "Distant trees return to the standard mesh")
    stage.frame_screens(0.,center,18.,35.)
    check(is_equal_approx(root.mesh_lod_threshold,1.), "The island overview keeps the standard geometry budget")
    stage.frame_screens(0.,center,5.8,7.)
    check(tree.mesh==base, "Small movements at the boundary keep the distant mesh")
    stage.frame_screens(0.,center,3.4,7.)
    check(tree.mesh==detail, "Approaching again reuses the close model")
    if light.cinematic_supported:
        await _cinematic(light)
    db.settings.quality = 2
    game.apply_settings()
    stage.snap_view()
    var restored := Vector3(sun.directional_shadow_split_1,sun.directional_shadow_split_2,sun.directional_shadow_split_3)
    check(tree.mesh==base and previous.is_equal_approx(restored) and
        light.env.ambient_light_source==Environment.AMBIENT_SOURCE_COLOR and
        is_equal_approx(root.mesh_lod_threshold, previous_lod),
        "Leaving Ultra restores geometry, lighting and cascades")
    stage.screen_view.clear()
    stage.snap_view()


func _cinematic(light) -> void:
    var stage = game.stage
    check(light.cinematic and not light.lens.dof_blur_near_enabled, "Ultra lights the spatial workspace and keeps its screens sharp")
    stage.screen_view.clear()
    stage.snap_view()
    var radius: float = light.daylight.shadow_blur
    var focus: float = light.lens.dof_blur_far_distance
    check(light.lens.dof_blur_near_enabled and focus>stage.distance and
        light.lens.dof_blur_near_distance<stage.distance, "Cinematic bokeh keeps the camera target in the sharp band")
    # An app screen shown far behind the player, as in a big plugin town, stays sharp.
    var camera: Camera3D = root.get_camera_3d()
    var screen := MeshInstance3D.new()
    screen.add_to_group(light.SHARP_SCREENS)
    stage.add_child(screen)
    screen.global_position = camera.global_position - camera.global_transform.basis.z * (stage.distance + 24.)
    await create_timer(.6).timeout
    check(light.lens.dof_blur_far_distance > stage.distance + 24.,
        "An app screen far behind the player stays in the sharp band (%.1f)" % light.lens.dof_blur_far_distance)
    screen.global_position = camera.global_position - camera.global_transform.basis.z * maxf(.5, stage.distance * .5)
    await create_timer(.6).timeout
    check(not light.lens.dof_blur_near_enabled, "An app screen nearer than the player turns the near blur off")
    screen.queue_free()
    await create_timer(.6).timeout
    check(light.lens.dof_blur_near_enabled and light.lens.dof_blur_far_distance < stage.distance + 24.,
        "With no screen shown the island's own focus returns")
    db.settings.cinematic = false
    game.apply_settings()
    check(not light.cinematic and light.daylight.shadow_blur<radius and
        not light.lens.dof_blur_near_enabled and light.lens.dof_blur_far_distance>focus and
        root.msaa_3d==Viewport.MSAA_8X, "Disabling cinematic effects restores standard Ultra lighting and focus")
    db.settings.cinematic = true
    db.settings.focus = false
    game.apply_settings()
    check(light.cinematic and not light.lens.dof_blur_near_enabled and not light.lens.dof_blur_far_enabled,
        "Distance blur can be disabled independently of cinematic lighting")
    db.settings.focus = true
    game.apply_settings()
