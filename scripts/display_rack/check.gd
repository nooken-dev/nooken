extends SceneTree
## Run against an isolated project copy. Geometry also runs headless.
## A native run makes front, rear and size comparisons with the stock Glaze kit.
const Kit := preload("res://features/objects/kit.gd")
const SIZE := Vector3(2.24, 1.74, .64)
const TOPS := [.30, 1.02, 1.74]
const EPS := .00004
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
    var degenerate := 0
    var intrusions := 0
    for i in range(0, tris.size(), 3):
        var a := tris[i]
        var b := tris[i+1]
        var c := tris[i+2]
        if selectors[a] != selectors[b] or selectors[a] != selectors[c]:
            mixed += 1
        var normal := (vertices[c]-vertices[a]).cross(vertices[b]-vertices[a])
        if normal.length_squared() < 1.e-19:
            degenerate += 1
        var x0 := minf(vertices[a].x, minf(vertices[b].x, vertices[c].x))
        var x1 := maxf(vertices[a].x, maxf(vertices[b].x, vertices[c].x))
        # Every triangle touching the center must be entirely inside a board.
        if x0 < .99-EPS and x1 > -.99+EPS:
            var bottom := minf(vertices[a].y, minf(vertices[b].y, vertices[c].y))
            var top := maxf(vertices[a].y, maxf(vertices[b].y, vertices[c].y))
            var board := false
            for h: float in TOPS:
                if bottom >= h-.08-EPS and top <= h+EPS:
                    board = true
            if not board:
                intrusions += 1
        if normal.dot(normals[a] + normals[b] + normals[c]) < -1.e-9:
            if flips < 3:
                print("Inverted ", vertices[a], " UV ", selectors[a])
            flips += 1
    print(part.name, ": ", vertices.size(), " vertices, ", tris.size()/3, " triangles, ", flips, " inverted")
    verify(valid and mixed == 0, "Unmixed stock Glaze materials")
    verify(flips == 0, "Proper winding of all visible surfaces")
    verify(degenerate == 0, "Found %d degenerate triangles" % degenerate)
    verify(intrusions == 0, "Found %d faces reaching into the clear display area" % intrusions)
    return tris.size()/3


func geometry() -> void:
    var unit := Kit.make("display_rack")
    var body := unit.get_node("Craft") as MeshInstance3D
    verify(body and unit.get_child_count() == 1, "One opaque assembly")
    verify(body.transform == Transform3D.IDENTITY, "Object origin")
    var bounds := body.get_aabb()
    print("Rack ", bounds)
    verify(bounds.size.is_equal_approx(SIZE), "Exact extents")
    verify(bounds.position.is_equal_approx(Vector3(-SIZE.x*.5, 0., -SIZE.z*.5)), "Grounded and centered")
    verify(check_mesh(body) < 20000, "Triangle budget")
    var bvh := body.mesh.generate_triangle_mesh()
    var hits := 0
    for h: float in TOPS:
        for level: float in [h, h-.08]:
            for col in range(-8,9):
                for row in range(-5,6):
                    var p := Vector3(.98*col/8.,level,.31*row/5.)
                    var delta := Vector3.UP*.035 if level == h else Vector3.DOWN*.035
                    var contact := bvh.intersect_segment(p+delta, p-delta)
                    if contact and p.distance_to(contact.position) < EPS and absf(contact.normal.y) > .9999:
                        hits += 1
    print(hits, " flush contacts")
    verify(hits == 3*2*17*11, "Level usable surfaces and exact thickness")
    var colors := {}
    for i in 6:
        var rack := Kit.make("display_rack", i)
        var craft := rack.get_node("Craft") as MeshInstance3D
        var mat := craft.material_override as ShaderMaterial
        verify(craft.mesh == body.mesh and mat and mat.shader == Kit.GLAZE, "Shared mesh with stock shader")
        var dyes: PackedColorArray = mat.get_shader_parameter("dyes")
        verify(dyes.size() == 21, "Glaze palette")
        colors[dyes[5]] = true
        rack.free()
    verify(colors.size() == 6, "Six distinct finishes")
    unit.free()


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
    camera.fov = 34.
    camera.near = .025
    root.msaa_3d = Viewport.MSAA_4X
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color("d1e5dd")
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("dcecff")
    env.ambient_light_energy = .798
    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    env.tonemap_white = 5.
    env.tonemap_exposure = .89
    env.ssao_enabled = true
    env.ssao_radius = .5
    env.ssao_intensity = 1.7
    camera.environment = env
    var sun := DirectionalLight3D.new()
    studio.add_child(sun)
    sun.light_energy = 1.37
    sun.shadow_enabled = true
    sun.shadow_blur = 1.2
    sun.directional_shadow_max_distance = 14.
    RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
    sun.light_angular_distance = .4
    sun.light_color = Color("fff0ce")
    sun.rotation_degrees = Vector3(-47., -36., 0.)
    var edge := DirectionalLight3D.new()
    studio.add_child(edge)
    edge.light_energy = .30
    edge.rotation_degrees = Vector3(-26., 141., 0.)
    var floorboard := MeshInstance3D.new()
    var floor_plane := PlaneMesh.new()
    floor_plane.size = Vector2(160.,160.)
    var chalk := StandardMaterial3D.new()
    chalk.albedo_color = Color("b7cfc6")
    floor_plane.material = chalk
    floorboard.mesh = floor_plane
    studio.add_child(floorboard)
    var hero := Kit.make("display_rack")
    studio.add_child(hero)
    aim(Vector3(0., .79, .0), 4.16, 18., 31.)
    await save("detail")
    aim(Vector3(0., .84, .0), 3.63, 5., -179.5)
    await save("rear")
    aim(Vector3(0., .78, .0), 4.53, 14., 63.)
    await save("side")
    for part in [
        ["frame", 0, -.455, 2, 0., .09],
        ["plant", 2, .481, 2, 0., 0.],
        ["photo", 1, -.632, 1, .03, .10],
        ["code", 4, -.055, 1, .04, -.12],
        ["tuner", 3, .564, 1, .01, -.05],
        ["paper", 0, -.697, 0, .0, -.12],
        ["radio", 1, -.042, 0, .0, .04],
        ["disc", 4, .633, 0, -.07, .05],
        ["usb", 0, .607, 0, .17, -.13]
    ]:
        var obj := Kit.make(part[0],part[1])
        hero.add_child(obj)
        obj.position = Vector3(part[2],TOPS[part[3]],part[4])
        obj.rotation.y = part[5]
    aim(Vector3(0., 1.265, 0.), 5.45, 16., 21.)
    await save("collection")
    hero.free()
    floorboard.free()
    sun.shadow_enabled = false
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = 5.09
    aim(Vector3.ZERO, 9., 0., 0.)
    for i in 6:
        var pivot := Node3D.new()
        pivot.position = Vector3((i%3-1)*2.64, 1.214 if i < 3 else -1.214, 0.)
        pivot.basis = Basis(Vector3.RIGHT, deg_to_rad(15.))*Basis(Vector3.UP, deg_to_rad(-26.))
        studio.add_child(pivot)
        var model := Kit.make("display_rack",i)
        model.position.y = -.87
        pivot.add_child(model)
    await save("finishes")
    studio.free()


func inspect() -> void:
    geometry()
    if DisplayServer.get_name() != "headless":
        if not target.ends_with("/target/godot/display_rack"):
            target = target.path_join("target/godot/display_rack")
            DirAccess.make_dir_recursive_absolute(target)
        await stills()
    print("Shelf ", checks-errors, "/", checks)
    quit(1 if errors else 0)
