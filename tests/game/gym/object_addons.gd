extends RefCounted
## The gym never starts extension lifecycles or reads an installed profile.
## Optional scene and script references must be resolved only on demand.
const Scenery := preload("object_scenery.gd")
const Assets := preload("res://plugins/host/assets.gd")
const Visual := preload("res://world/people/playable_model.gd")
const OFFICE := "res://plugins/external/office/"
const MOON := "res://plugins/external/moon/"
const U1 := "res://plugins/external/snapmaker/instrument.gd"


static func make(path: String, kind: String, style: int) -> Node3D:
    if path.ends_with(".zip"):
        return _sample(path, kind == "harbor-robot")
    if path.begins_with(OFFICE):
        return _office(kind, style)
    if path.begins_with(MOON):
        return _moon(kind, style)
    if kind == "print_bed":
        var bed: Node3D = load(path).instantiate()
        bed.get_node("PrintBed").material_override = Scenery.skin("plugins/external/snapmaker/bed")
        return bed
    if "/christmas/" in path:
        var kit: GDScript = load("res://plugins/external/christmas/kit.gd")
        if kind == "snow_globe_glass":
            var globe: Node3D = kit.make("snow_globe", 0)
            var glass := globe.get_child(0) as MeshInstance3D
            globe.remove_child(glass)
            globe.free()
            return glass
        return kit.make(kind, style)
    return null


static func _sample(path: String, robot: bool) -> Node3D:
    var archive := ZIPReader.new()
    if archive.open(path) != OK: return null
    var bytes := archive.read_file("harbor-robot.glb" if robot else "marker.glb")
    archive.close()
    var imported := Assets.model(bytes, robot, robot)
    if imported.has("error"): return null
    if not robot: return imported.scene
    var packed := Visual.pack(imported.scene, imported.bounds)
    if not packed: return null
    return packed.instantiate()


static func _office(kind: String, style: int) -> Node3D:
    var kit: GDScript = load(OFFICE + "kit.gd")
    if kind in kit.IDS: return kit.make(kind, style)
    if kind == "deck":
        return load(OFFICE + "interior.gd")._deck(2 * style, style == 1)
    if kind == "waterfront":
        # The skyline usually discards rays which miss the office windows.
        # There are no panes between the model and the inspection camera.
        var city := Scenery.skin("plugins/external/office/skyline")
        var open_air := Shader.new()
        open_air.code = city.shader.code.replace("if (!through_glass(CAMERA_POSITION_WORLD,ray,range)) discard;", "")
        city.shader = open_air
        return Scenery.part(kit.mesh("waterfront", "Waterfront"), city)
    if kind == "office_teleport":
        var frame: Node3D = kit.part("building", "Frame", style)
        var leaf: Node3D = kit.part("building", "Leaf", style)
        leaf.position.x = -.5 * load(OFFICE + "teleport.gd").WIDTH
        frame.add_child(leaf)
        return frame
    if kind.begins_with("curtain") or kind.begins_with("window"):
        var span := str(kind.to_int())
        var window := Node3D.new()
        if kind.begins_with("window"):
            window.add_child(kit.part("building", kind, style))
            window.add_child(Scenery.part(kit.mesh("building", "glass" + span),
                Scenery.skin("plugins/external/office/window")))
        var cloth := Scenery.skin("plugins/external/office/curtain")
        for side: int in [-1, 1]:
            var panel := Scenery.part(kit.mesh("curtains", "Curtain" + span), cloth)
            panel.name = "LeftCurtain" if side < 0 else "RightCurtain"
            panel.scale.x = -side
            panel.position = Vector3(side * float(span) * .5, 0., -side * .004)
            window.add_child(panel)
        return window
    return kit.part("building", kind, style)


static func _moon(kind: String, style: int) -> Node3D:
    var kit: GDScript = load(MOON + "kit.gd")
    if kind in kit.IDS: return kit.make(kind, style)
    match kind:
        "rocket": return kit.rocket(style)
        "relay_pad": return kit.relay_pad()
        "helmet": return load(MOON + "suit.gd").helmet()
        "firmament": return load(MOON + "heavens.gd").firmament()
        "regolith":
            var moon := Node3D.new()
            load(MOON + "terrain.gd").build(moon, load(MOON + "globe.gd").RADIUS, Vector2.ZERO)
            return moon
    var mesh: Mesh = kit.Models.mesh(kind)
    if kind.begins_with("cabin_"):
        var panel := Scenery.part(mesh, kit._paint(style))
        if kind == "cabin_window":
            var glass: ShaderMaterial = load(MOON + "heavens.gd").material()
            glass.set_shader_parameter("porthole", true)
            var port := Scenery.part(kit.Models.mesh(&"cabin_lens"), glass)
            port.transform = Transform3D(Basis(Vector3.RIGHT, PI * .5), Vector3(0., 1.64, .181))
            panel.add_child(port)
        return panel
    match kind:
        "conduit": return Scenery.part(mesh, Scenery.skin("plugins/external/moon/conduit"))
        "exhaust": return Scenery.part(mesh, Scenery.skin("plugins/external/moon/plume"))
        "tread":
            var paint := Scenery.skin("plugins/external/moon/rover_tracks")
            paint.set_shader_parameter("lifetime", 1.)
            paint.set_shader_parameter("radius", load(MOON + "globe.gd").RADIUS)
            return Scenery.part(mesh, paint)
    var finish := StandardMaterial3D.new()
    finish.albedo_color = Color({"basalt":"a8aabe", "ember":"ffb32e",
        "dust_clump":"ddd8df", "visor_fit":"8cdde4"}[kind])
    finish.vertex_color_use_as_albedo = kind == "basalt"
    finish.cull_mode = BaseMaterial3D.CULL_DISABLED
    return Scenery.part(mesh, finish)
