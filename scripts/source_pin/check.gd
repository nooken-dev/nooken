extends SceneTree
## Isolated static mesh, swatches and in-room views. No profile needed.
const Kit := preload("res://features/objects/kit.gd")
const Props := preload("res://world/props.gd")
const Light := preload("res://world/light.gd")
const Art := preload("res://ui/art.gd")
const CELL := Art.CELL
const KIND := "code_pin"
const BOUNDS := AABB(Vector3(-.24, 0., -.12), Vector3(.48, .51, .24))

var target := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var checks := 0
var errors := 0


func _initialize() -> void:
    inspect.call_deferred()


func verify(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        push_error(label)


func geometry() -> void:
    var unit := Kit.make(KIND)
    var part := unit.get_node("Craft") as MeshInstance3D
    verify(part and part.owner == unit and unit.get_child_count() == 1, "Single authored assembly")
    var bounds := part.transform * part.get_aabb()
    print("Code pin ", bounds)
    verify(BOUNDS.position.is_equal_approx(bounds.position), "Origin at the desk surface")
    verify(BOUNDS.size.is_equal_approx(bounds.size), "Fits the catalog")
    verify(part.mesh.get_surface_count() == 1, "Single Glaze draw")
    var arrays := part.mesh.surface_get_arrays(0)
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
    var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
    var selectors: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
    var triangles: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var valid := colors.size() == vertices.size() and selectors.size() == vertices.size()
    var slots := {}
    var finishes := {}
    for i in vertices.size():
        var uv := selectors[i]
        slots[int(uv.x)] = true
        finishes[int(uv.y)] = true
        if not vertices[i].is_finite() or not normals[i].is_normalized() or not uv.is_finite() or uv.x < 0. or uv.x >= 21. or uv.y < 0. or uv.y >= 19.:
            valid = false
    var mixed := 0
    var flips := 0
    for i in range(0, triangles.size(), 3):
        var a := triangles[i]
        var b := triangles[i+1]
        var c := triangles[i+2]
        if selectors[a] != selectors[b] or selectors[a] != selectors[c]:
            mixed += 1
        var normal := (vertices[c]-vertices[a]).cross(vertices[b]-vertices[a])
        if normal.dot(normals[a] + normals[b] + normals[c]) < -1.e-9:
            flips += 1
    print(vertices.size(), " vertices, ", triangles.size()/3, " triangles, ", flips, " inverted")
    print("Dye slots ", slots.keys(), " finishes ", finishes.keys())
    verify(valid and mixed == 0, "Correct shader selectors, normals and baked colors")
    verify(flips == 0, "No inverted triangles")
    verify(slots.has(5) and slots.has(6) and slots.has(7) and slots.has(13), "Enamel, shadow, accent and brass")
    verify(finishes.has(11) and finishes.has(1) and finishes.has(4), "Glaze, wood and metal")
    verify(triangles.size()/3 < 7000, "Mesh budget")
    var variants := {}
    for style in 6:
        Kit.set_style(unit, style)
        var mat := part.material_override as ShaderMaterial
        verify(mat != null and mat.shader == Kit.GLAZE, "Stock shader")
        var dyes: PackedColorArray = mat.get_shader_parameter("dyes")
        verify(dyes.size() == 21, "Glaze palette")
        var neighbor := Props.make(KIND, style)
        var twin := neighbor.get_node("Craft") as MeshInstance3D
        verify(twin.mesh == part.mesh and twin.material_override == mat, "Shared unit resources")
        variants[dyes[5]] = true
        neighbor.free()
    verify(variants.size() == 6, "Distinct paints")
    unit.free()


func save(image: Image, label: String) -> void:
    verify(image.save_png(target.path_join(label + ".png")) == OK, "Write " + label)
    print("Shot ", target.path_join(label + ".png"))


func portraits() -> void:
    var vp := SubViewport.new()
    # These are discontinuous cuts, so never blend one tile into the next.
    vp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    vp.own_world_3d = true
    vp.transparent_bg = true
    vp.size = Vector2i(CELL, CELL)*2
    vp.msaa_3d = Viewport.MSAA_4X
    vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(vp)
    var camera := Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.current = true
    vp.add_child(camera)
    var lamp := Light.new()
    vp.add_child(lamp)
    lamp.setup(camera)
    lamp.env.background_mode = Environment.BG_COLOR
    lamp.env.background_color = Color.TRANSPARENT
    lamp.env.glow_enabled = false
    lamp.env.fog_enabled = false
    lamp.daylight.shadow_enabled = false
    lamp.daylight.light_energy = 1.23
    lamp.env.ambient_light_energy = .78
    lamp.vignette.set_shader_parameter("amount", 0.)
    var sheet := Image.create_empty(CELL*6, 3*CELL + 80, false, Image.FORMAT_RGBA8)
    sheet.fill(Color("fff0cd"))
    sheet.fill_rect(Rect2i(0, CELL, 6*CELL, CELL), Color("ede0ca"))
    sheet.fill_rect(Rect2i(0, CELL*3, 6*CELL, 80), Color("25475a"))
    var colors := {}
    var dirs := [Vector3(.24,.19,1.), Vector3(.44,.49,1.), Vector3(-.55,.33,-1.)]
    for style in 6:
        var unit := Props.make(KIND, style)
        vp.add_child(unit)
        var part := unit.get_node("Craft") as MeshInstance3D
        for i in dirs.size():
            camera.position = dirs[i].normalized()*12.
            camera.look_at(Vector3.ZERO)
            var frame := camera.global_transform.affine_inverse() * part.global_transform * part.get_aabb()
            var center := frame.get_center()
            camera.position = camera.transform * Vector3(center.x, center.y, 0.)
            camera.size = maxf(frame.size.x, frame.size.y)*1.116
            camera.reset_physics_interpolation()
            await process_frame
            await RenderingServer.frame_post_draw
            var src := vp.get_texture().get_image()
            var extent := src.get_used_rect()
            verify(extent.size.x > CELL and extent.size.y > CELL and Rect2i(8, 8, 2*CELL - 16, 2*CELL - 16).encloses(extent), "Unclipped style %d direction %d" % [style, i])
            src.convert(Image.FORMAT_RGBA8)
            src.resize(CELL, CELL, Image.INTERPOLATE_LANCZOS)
            src.fix_alpha_edges()
            sheet.blend_rect(src, Rect2i(0, 0, CELL, CELL), Vector2i(style*CELL, i*CELL))
            if i < 2:
                if i == 0:
                    colors[hash(src.get_data())] = true
                for s in [56, 38]:
                    src.resize(s, s, Image.INTERPOLATE_LANCZOS)
                    sheet.blend_rect(src, Rect2i(0,0,s,s), Vector2i(CELL*style + 9 + i*108 + (60 if s == 38 else 0), CELL*3 + (80 - s)/2))
        unit.free()
    save(sheet, "palettes")
    verify(colors.size() == 6, "All six thumbnail variants visible")
    vp.free()


func desk() -> void:
    var studio := Node3D.new()
    root.add_child(studio)
    var camera := Camera3D.new()
    camera.current = true
    camera.near = .05
    camera.fov = 39.
    studio.add_child(camera)
    var lamp := Light.new()
    studio.add_child(lamp)
    lamp.setup(camera)
    lamp.set_quality(2)
    lamp.apply(0., true)
    for x in range(-3, 5):
        var wall := Props.make("wall", 0)
        studio.add_child(wall)
        wall.position = Vector3(x*2., 0., -.885)
    var ground := MeshInstance3D.new()
    ground.mesh = PlaneMesh.new()
    ground.scale = Vector3(5., 1., 5.)
    var varnish := StandardMaterial3D.new()
    varnish.albedo_color = Color("b77d56")
    ground.material_override = varnish
    studio.add_child(ground)
    for spec in [
        ["desk", Vector3.ZERO, 0],
        ["computer", Vector3(-.209, .86, -.144), 1],
        ["keyboard", Vector3(-.313, .86, .280), 1],
        [KIND, Vector3(.938, .86, -.027), 0],
        ["usb", Vector3(.555, .86, .231), 1],
        ["wall_shelf", Vector3(1.99, 1.508, -.729), 0],
        ["floor_plant", Vector3(2.09, 0., .245), 0],
    ]:
        var obj := Props.make(spec[0], spec[2])
        studio.add_child(obj)
        obj.position = spec[1]
        if spec[0] == KIND:
            Props.shade(obj, .484, .283, .003)
    for shot in [
        ["detail", Vector3(.884, 1.119, .031), 1.013, 10., 19.],
        ["desktop", Vector3(.165, 1.195, .076), 2.249, 16., -13.3],
        ["deskspace", Vector3(.155, 1.159, .153), 3.122, 32., 13.8],
    ]:
        var dir := Vector3.BACK.rotated(Vector3.RIGHT, -deg_to_rad(shot[3])).rotated(Vector3.UP, deg_to_rad(shot[4]))
        camera.position = shot[1] + dir*shot[2]
        camera.look_at(shot[1])
        camera.reset_physics_interpolation()
        for i in 6:
            await RenderingServer.frame_post_draw
        save(root.get_texture().get_image(), shot[0])
    studio.free()


func inspect() -> void:
    geometry()
    if DisplayServer.get_name() != "headless":
        if not target.ends_with("/target/godot/source-pin"):
            target = target.path_join("target/godot/source-pin")
            DirAccess.make_dir_recursive_absolute(target)
        await portraits()
        await desk()
    print("Source pin ", checks-errors, "/", checks)
    quit(1 if errors else 0)
