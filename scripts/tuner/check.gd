extends SceneTree
## Run against an isolated project copy. Geometry also runs headless.
## A native run makes three short, low-cost stills with the stock Glaze kit.
const Kit := preload("res://features/objects/kit.gd")
const SIZE := Vector3(.66, .55, .32)
const LED := Vector3(.144, .129, .119)
var target := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var checks := 0
var errors := 0
var camera: Camera3D
var studio: Node3D


func _initialize() -> void:
    inspect.call_deferred()


func verify(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        push_error(label)


func check_mesh(part: MeshInstance3D) -> int:
    var mesh := part.mesh
    verify(mesh.get_surface_count() == 1, "Batched " + part.name)
    var arrays := mesh.surface_get_arrays(0)
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
    var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
    var selectors: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
    var tris: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var valid := colors.size() == vertices.size() and selectors.size() == vertices.size()
    for i in vertices.size():
        var uv := selectors[i]
        if not vertices[i].is_finite() or not normals[i].is_normalized() or not uv.is_finite() or uv.x < 0. or uv.x >= 21. or uv.y < 0. or uv.y >= 19.:
            valid = false
    var mixed := 0
    var flips := 0
    for i in range(0, tris.size(), 3):
        var a := tris[i]
        var b := tris[i+1]
        var c := tris[i+2]
        if selectors[a] != selectors[b] or selectors[a] != selectors[c]:
            mixed += 1
        var normal := (vertices[c]-vertices[a]).cross(vertices[b]-vertices[a])
        if normal.dot(normals[a] + normals[b] + normals[c]) < -1.e-9:
            if flips < 3:
                print("Inverted ", vertices[a], " UV ", selectors[a])
            flips += 1
    print(part.name, ": ", vertices.size(), " vertices, ", tris.size()/3, " triangles, ", flips, " inverted")
    verify(valid and mixed == 0, "Unmixed stock Glaze materials")
    verify(flips == 0, "Proper winding of all visible surfaces")
    return tris.size()/3


func geometry() -> void:
    var tuner := Kit.make("tuner")
    var body := tuner.get_node("Craft") as MeshInstance3D
    var lens := tuner.get_node("Glass") as MeshInstance3D
    var lamp := tuner.get_node("Indicator") as MeshInstance3D
    verify(body and lamp and lens and tuner.get_child_count() == 3, "Three components")
    var bounds := body.transform * body.get_aabb()
    var count := 0
    for part: MeshInstance3D in tuner.get_children():
        count += check_mesh(part)
        bounds = bounds.merge(part.transform * part.get_aabb())
    print("Tuner ", bounds, "  pilot ", lamp.position, "  triangles ", count)
    verify(count <= 20000, "Geometry budget")
    verify(bounds.size.is_equal_approx(SIZE), "Exact extents")
    verify(bounds.position.is_equal_approx(Vector3(-SIZE.x*.5, 0., -SIZE.z*.5)), "Grounded and centered")
    verify(lamp.position.is_equal_approx(LED) and lamp.get_aabb().get_center().length() < .0001, "Centered light pivot")
    verify(lens.material_override is StandardMaterial3D and lens.material_override.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, "Transparent glass")
    var bvh := TriangleMesh.new()
    bvh.create_from_faces(body.mesh.get_faces())
    var ports := 0
    for row in range(-6, 7):
        for col in range(-6, 7):
            var center := Vector2(col+.5*posmod(row, 2), row*sqrt(.75))*.0237
            if center.length() <= .037 or center.length() >= .121:
                continue
            var probe := Vector3(center.x-.130, center.y+.212, .139)
            var open := not bvh.intersect_segment(probe, probe-Vector3.BACK*.0217)
            var rear := bvh.intersect_segment(probe, probe-Vector3.BACK*.027)
            if open and rear:
                ports += 1
    verify(ports == 84, "Counted %d open holes with cloth behind them" % ports)
    var colors := {}
    var glow := StandardMaterial3D.new()
    lamp.material_override = glow
    for style in 6:
        Kit.set_style(tuner, style)
        var mat := body.material_override as ShaderMaterial
        verify(mat != null and mat.shader == Kit.GLAZE, "Stock shader")
        var dyes: PackedColorArray = mat.get_shader_parameter("dyes")
        verify(dyes.size() == 21, "Glaze palette")
        verify(lamp.material_override == glow, "Light survives a change of colour")
        colors[dyes[5]] = true
    verify(colors.size() == 6, "Six distinct finishes")
    tuner.free()


func aim(at: Vector3, distance: float, pitch: float, yaw: float) -> void:
    var offset := Vector3.BACK.rotated(Vector3.RIGHT, -deg_to_rad(pitch)).rotated(Vector3.UP, deg_to_rad(yaw))
    camera.position = at + distance*offset
    camera.look_at(at)
    camera.reset_physics_interpolation()


func save(label: String) -> void:
    for i in 3:
        await RenderingServer.frame_post_draw
    var img := root.get_texture().get_image()
    verify(img.save_png(target.path_join(label+".png")) == OK, "Capture "+label)
    print("Shot ", target.path_join(label+".png"))


func stills() -> void:
    studio = Node3D.new()
    studio.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    root.add_child(studio)
    camera = Camera3D.new()
    studio.add_child(camera)
    camera.current = true
    camera.fov = 36.
    camera.near = .025
    root.msaa_3d = Viewport.MSAA_2X
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color("ffedca")
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("dcecff")
    env.ambient_light_energy = .798
    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    env.tonemap_white = 5.
    env.tonemap_exposure = .89
    camera.environment = env
    var sun := DirectionalLight3D.new()
    studio.add_child(sun)
    sun.light_energy = 1.20
    sun.light_color = Color("fff0ce")
    sun.rotation_degrees = Vector3(-47., -36., 0.)
    var edge := DirectionalLight3D.new()
    studio.add_child(edge)
    edge.light_energy = .30
    edge.rotation_degrees = Vector3(-26., 141., 0.)
    var hero := Kit.make("tuner")
    studio.add_child(hero)
    aim(Vector3(.0, .249, .052), 1.038, 11., 14.)
    await save("detail")
    aim(Vector3(.0, .249, .052), 1.029, 5., -.5)
    await save("front")
    aim(Vector3(.0, .258, -.035), 1.138, 27., -155.)
    await save("rear")
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = 1.247
    aim(Vector3.ZERO, 4., 0., 0.)
    for i in 6:
        var unit := hero if i == 0 else Kit.make("tuner", i)
        if i != 0:
            studio.add_child(unit)
        unit.rotation_degrees = Vector3(9., -14., 0.)
        unit.position = Vector3((i%3-1)*.732, .019 if i < 3 else -.58, 0.)
    await save("finishes")
    studio.free()


func inspect() -> void:
    geometry()
    if DisplayServer.get_name() != "headless":
        if not target.ends_with("/target/godot/tuner"):
            target = target.path_join("target/godot/tuner")
            DirAccess.make_dir_recursive_absolute(target)
        await stills()
    print("Sundial ", checks-errors, "/", checks)
    quit(1 if errors else 0)
