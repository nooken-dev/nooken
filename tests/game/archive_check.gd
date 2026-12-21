extends SceneTree
## Run via --script res://qa/archive_check.gd. Pass -- gallery to save renders.
const Cabinet := preload("res://features/archive/cabinet.gd")
const Interiors := preload("res://features/interiors/interiors.gd")
const Kit := preload("res://features/objects/kit.gd")
const StageLight := preload("res://world/light.gd")

var scene := Node3D.new()
var camera := Camera3D.new()
var light: StageLight
var props := Node3D.new()
var failures := 0
var checks := 0
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")


func _initialize() -> void:
    exercise.call_deferred()


func check(ok: bool, why: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        push_error(why)


func make(style: int) -> Node3D:
    var item := Node3D.new()
    Cabinet.build(item, style)
    return item


func detached() -> void:
    var mesh: Mesh
    var paints := {}
    for i in 6:
        var item := make(i)
        Cabinet.file(item)
        Cabinet.build(item, i)
        var body := item.get_node("IndexCabinet") as MeshInstance3D
        if not mesh:
            mesh = body.mesh
        check(item.get_child_count() == 1 and mesh == body.mesh and mesh.get_surface_count() == 1, "One shared surface")
        check(not body.has_meta("gliding"), "Safe outside the tree")
        paints[body.material_override] = true
        item.free()
    check(paints.size()==6, "Six distinct paints")
    var bounds := mesh.get_aabb()
    check(bounds.position.distance_to(Vector3(-.615,0,-.38)) < .001, "Floor origin")
    check(bounds.size.distance_to(Vector3(1.23,1.36,.76)) < .001, "Physical footprint")
    var data := mesh.surface_get_arrays(0)
    var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
    var ix: PackedInt32Array = data[Mesh.ARRAY_INDEX]
    var joints := {}
    var mixed := 0
    for i in range(0,ix.size(),3):
        var joint := roundi(-uv[ix[i]].y)
        joints[joint] = true
        if joint != roundi(-uv[ix[i+1]].y) or joint != roundi(-uv[ix[i+2]].y):
            mixed += 1
    check(mixed == 0 and joints.size() == 19, "Independent leaves, pulls and trays")
    print("Cabinet ", bounds, "  vertices ", uv.size(), "  triangles ", ix.size()/3)


func animate() -> void:
    var a := make(0)
    var b := make(0)
    props.add_child(a)
    props.add_child(b)
    b.position.x = -2.
    var moving := a.get_child(0) as MeshInstance3D
    var other := b.get_child(0) as MeshInstance3D
    check(moving.material_override == other.material_override, "Sharing a palette")
    var still: Variant = other.get_instance_shader_parameter("filing")
    for n in range(1,7):
        Cabinet._pose(.648,moving,n)
        var v: Vector4 = moving.get_instance_shader_parameter("filing")
        check(v.x == float(n) and v.y > .99 and v.z > .99, "Open drawer %s" % n)
        check(other.get_instance_shader_parameter("filing") == still, "Isolated articulation")
    Cabinet._pose(Cabinet.DURATION,moving,6)
    Cabinet.file(a)
    Cabinet.file(a)
    check(moving.get_meta("next_drawer") == 2, "No competing motions")
    if DisplayServer.get_name() != "headless":
        await create_timer(.61).timeout
        var pose: Vector4 = moving.get_instance_shader_parameter("filing")
        check(pose.x==1. and pose.y > .9 and pose.z>.8, "Card emerged")
    await create_timer(Cabinet.DURATION+.16).timeout
    check(not moving.has_meta("gliding"), "Motion finished")
    check(moving.get_instance_shader_parameter("filing")==Vector4.ZERO, "Drawer closed")
    Cabinet.file(a)
    check(moving.get_meta("next_drawer") == 3, "Use another drawer")
    a.free()
    b.free()
    await process_frame


func exercise() -> void:
    if not output.ends_with("/target/archive"):
        output = output.path_join("target/archive")
    detached()
    root.add_child(scene)
    scene.add_child(camera)
    camera.current = true
    camera.fov = 38.
    camera.near = .026
    camera.position = Vector3(.0,1.,3.)
    camera.look_at(Vector3(0,.65,0))
    scene.add_child(props)
    if DisplayServer.get_name() != "headless":
        light = StageLight.new()
        scene.add_child(light)
        light.setup(camera)
        light.set_quality(2)
        light.apply(.0,true)
        if "gallery" in OS.get_cmdline_user_args():
            DirAccess.make_dir_recursive_absolute(output)
            await gallery()
        await animate()
    scene.free()
    print("Cabinet QA ",checks-failures,"/",checks)
    quit(1 if failures else 0)


func take(label:String, focus:Vector3, distance:float, pitch:float, yaw:float) -> void:
    var ray := Vector3.BACK.rotated(Vector3.RIGHT,-deg_to_rad(pitch)).rotated(Vector3.UP,deg_to_rad(yaw))
    camera.position = focus + distance * ray
    camera.look_at(focus)
    light.focus(distance,true)
    for i in 9:
        await RenderingServer.frame_post_draw
    var img := root.get_texture().get_image()
    check(img.save_png(output.path_join(label+".png")) == OK, "Save "+label)


func add(node: Node3D, x:float, y:float, z:float, yaw:=0.) -> void:
    props.add_child(node)
    node.position = Vector3(x,y,z)
    node.rotation.y = deg_to_rad(yaw)


func gallery() -> void:
    var plank := BoxMesh.new()
    plank.size = Vector3(2.15,.063,.415)
    var wood := StandardMaterial3D.new()
    wood.albedo_color = Color("c4864e")
    wood.roughness = .778
    plank.material = wood
    for row in range(-5,9):
        for x in range(-3,4):
            var part := MeshInstance3D.new()
            part.mesh = plank
            add(part, x*2.157 + row%2*.617, -.0315, row*.419)
    for i in range(-3,4):
        add(Kit.make("wall"), i*2., 0., -1.633)
    var top := make(0)
    add(top,0.,0.,0.)
    var main := top.get_child(0) as MeshInstance3D
    await take("closed",Vector3(.0,.684,.0),2.783,22.3,24.)
    Cabinet._pose(.64, main, 1)
    await take("open",Vector3(.0,.664,.075),2.855,26.,-17.)
    await take("detail",Vector3(.034,.926,.331),1.644,21.,23.)
    top.rotation.y = PI
    await take("back",Vector3(.0,.69,.0),2.783,24.,-36.)
    top.free()
    for i in 6:
        var sample := make(i)
        add(sample, (i%3-1)*1.48,0.,-1.0+floorf(i/3.)*2.36, 9.5)
        if i == 1 or i == 4:
            Cabinet._pose(.64,sample.get_child(0),i)
    await take("paints",Vector3(.0,.816,.23),6.174,41.,-8.)
    for item in props.get_children().slice(-6):
        item.free()
    var hero := make(0)
    add(hero,.04,0.,-.779)
    Cabinet._pose(.64,hero.get_child(0),1)
    add(Interiors.make("workbench",0),-2.05,0.,-.873)
    add(Interiors.make("wall_shelf",0),-1.17,1.611,-1.51)
    add(Interiors.make("calendar",0),.268,1.487,-1.502)
    add(Interiors.make("floor_plant",1),1.241,0.,-.756)
    add(Kit.make("computer",0),-2.264,.86,-.96)
    add(Kit.make("keyboard",0),-2.09,.86,-.556)
    add(Kit.make("lamp_desk",0),-1.147,.86,-1.057,-11.)
    await take("counter",Vector3(-.17,.944,-.771),3.915,23.,18.)

