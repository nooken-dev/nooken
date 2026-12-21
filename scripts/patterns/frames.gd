extends SceneTree
## Orthographic frames for the pocket icons. Render on a scratch game, import
## the atlas there, then run with "-- check" for a gallery and cache tests.
const Kit := preload("res://features/patterns/kit.gd")
const SIDE := Kit.ICON
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")


func _initialize() -> void:
    _go.call_deferred()


func _go() -> void:
    if not output.ends_with("/target/patterns"):
        printerr("Run on the isolated target/patterns/island copy.")
        quit(1)
        return
    if OS.get_cmdline_user_args().has("check"):
        quit(0 if _check() else 1)
        return
    var camera := Camera3D.new()
    var viewport := SubViewport.new()
    viewport.size = Vector2i.ONE*SIDE*3
    viewport.transparent_bg = true
    viewport.own_world_3d = true
    viewport.msaa_3d = Viewport.MSAA_4X
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(viewport)
    viewport.add_child(camera)
    camera.current = true
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    var light := preload("res://world/light.gd").new()
    viewport.add_child(light)
    light.setup(camera)
    light.env.background_mode = Environment.BG_COLOR
    light.env.background_color = Color.TRANSPARENT
    light.env.glow_enabled = false
    light.env.fog_enabled = false
    light.daylight.shadow_enabled = false
    light.daylight.light_energy = 1.2
    light.env.ambient_light_energy = .83
    light.vignette.set_shader_parameter("amount",0.)
    var sheet := Image.create_empty(3*SIDE,6*SIDE,false,Image.FORMAT_RGBA8)
    for style in 6:
        for i in 3:
            var piece := Kit.make(Kit.IDS[i],style)
            viewport.add_child(piece)
            var panel: MeshInstance3D = piece.get_node("Weave")
            var size: int = Kit.WINDOWS[i].size.x + (6 if i==1 else 0)
            var span: float = panel.mesh.size.x
            camera.size = span*SIDE/float(size)
            var middle: Vector2 = Kit.WINDOWS[i].get_center()
            var material := StandardMaterial3D.new()
            material.albedo_color = Color(Kit.Objects.DYES[style].split(" ")[5]) if i==1 else Color("50413e")
            panel.material_override = material
            camera.rotation = Vector3(-PI*.5,0.,0.) if i==0 else panel.rotation
            camera.position = panel.position + camera.basis.z*9. + camera.basis.y*(middle.y-SIDE*.5)*(span/size)
            await process_frame
            await RenderingServer.frame_post_draw
            var image := viewport.get_texture().get_image()
            image.convert(Image.FORMAT_RGBA8)
            image.resize(SIDE,SIDE,Image.INTERPOLATE_LANCZOS)
            image.fix_alpha_edges()
            sheet.blit_rect(image,Rect2i(0,0,SIDE,SIDE),Vector2i(i,style)*SIDE)
            piece.free()
    var error := sheet.save_png(ProjectSettings.globalize_path(Kit.POCKET_ATLAS))
    print("Generated ",sheet.get_size()," pocket atlas ",error_string(error))
    quit(0 if error==OK else 1)


func _check() -> bool:
    var sheet := Image.create_empty(6*SIDE,3*SIDE,false,Image.FORMAT_RGBA8)
    sheet.fill(Color("f6f1dc"))
    if Kit.pocket({}) or Kit.pocket({"kind":"garden_flag","pattern":{}}):
        return false
    var timings := []
    for i in 90:
        var kind := i%3
        var style := floori(i/3.)%6
        var pattern: Dictionary = Kit.Design.Motifs.DESIGNS[posmod(i+floori(i/18.),10)].duplicate()
        # Ensure a new colour key for each item, even after a page of icons.
        pattern.palette = pattern.palette.left(94)+("%02x"%i)
        var item := {"kind":Kit.IDS[kind],"style":style,"pattern":pattern}
        var start := Time.get_ticks_usec()
        var texture := Kit.pocket(item)
        var time := Time.get_ticks_usec() - start
        if i > 0:
            timings.append(time)
        if not texture or texture != Kit.pocket(item):
            printerr("Invalid or uncached pocket ",i)
            return false
        var icon := texture.get_image()
        icon.clear_mipmaps()
        var opening: Rect2i = Kit.WINDOWS[kind]
        var swatch := Kit.Design.picture(pattern)
        swatch.convert(Image.FORMAT_RGBA8)
        swatch.resize(opening.size.x,opening.size.y,Image.INTERPOLATE_NEAREST)
        if swatch.get_data() != icon.get_region(opening).get_data():
            printerr("Wrong artwork in ",i)
            return false
        if i < 18:
            sheet.blend_rect(icon,Rect2i(0,0,SIDE,SIDE),Vector2i(style,kind)*SIDE)
    if Kit._icons.size() != Kit.ICON_LIMIT:
        return false
    timings.sort()
    print("Exact swatch on 90/90 icons, cache bounded at ",Kit.ICON_LIMIT,", warm median ",timings[44]," us")
    return sheet.save_png(output.path_join("pocket.png")) == OK
