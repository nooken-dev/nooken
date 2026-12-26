extends RefCounted
## The island normally supplies instance paint and path data in large batches.
## Keep a single specimen in place, with its own wind and wing articulation.
const Pieces := preload("res://world/scenery/pieces.gd")
const Region := preload("res://world/regions/region.gd")
const Banks := preload("res://world/streams/banks.gd")
const Piper := preload("res://world/ecology/sanderling.gd")
const Ecology := preload("res://world/ecology/ecology.gd")
const COATS := {
    "ant": ["ac4232","783649","e4612e"], "cricket": ["16aa75","1e9096","a56533"],
    "hoverfly": ["ffb321","37d3c1","ff7840"], "ladybird": ["ed2735","ff8e12","ee3869"],
}


static func skin(path: String) -> ShaderMaterial:
    var paint := ShaderMaterial.new()
    paint.shader = load("res://" + path + ".gdshader")
    return paint


static func part(mesh: Mesh, paint: Material) -> MeshInstance3D:
    var item := MeshInstance3D.new()
    item.mesh = mesh
    item.material_override = paint
    return item


static func make(path: String, kind: String, style: int) -> Node3D:
    if "/ecology/" in path:
        return _wildlife(path, kind, style)
    if "/streams/" in path:
        return part(Banks._shape(kind), skin("world/streams/pigment"))
    if "/regions/" in path:
        if kind in Region.IDS:
            return Region.landmark(kind)
        var island := Region._shape(kind)
        if kind.ends_with("_foam"):
            return part(island, skin("world/scenery/shorewash"))
        var paint := Pieces.material_for(0, island).duplicate() as ShaderMaterial
        var region := Region.IDS.find(kind.trim_suffix("_cay"))
        paint.set_shader_parameter("region_id", maxi(region, 0))
        var rock := part(island, paint)
        rock.set_instance_shader_parameter("canopy", 5.)
        return rock
    if "/coast/" in path:
        var brush: String = {"tide": "water", "meadow": "meadow", "spring": "fall"}[kind]
        return part(Pieces.mesh_for("coast/" + kind), skin("world/scenery/" + brush))
    if kind == "smoke":
        var chimney := MeshInstance3D.new()
        Pieces.add_chimney(chimney)
        var cloud := chimney.get_node("Smoke") as MultiMeshInstance3D
        chimney.remove_child(cloud)
        chimney.free()
        cloud.position = Vector3.ZERO
        cloud.custom_aabb = AABB(Vector3(-.35, -.22, -.79), Vector3(1.51, 2.17, 1.20))
        return cloud
    if kind == "leaf" or kind == "throat":
        var source: Node3D = load(path).instantiate()
        var piece := source.get_node(kind.capitalize()) as MeshInstance3D
        source.remove_child(piece)
        source.free()
        if kind == "throat":
            var lens := skin("world/wormhole")
            lens.set_shader_parameter("aperture", 1.)
            lens.set_shader_parameter("strength", 1.)
            piece.material_override = lens
        else:
            var leaf := StandardMaterial3D.new()
            leaf.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
            leaf.vertex_color_use_as_albedo = true
            leaf.cull_mode = BaseMaterial3D.CULL_DISABLED
            leaf.albedo_color = Color("bbff75" if style == 0 else "ffb146")
            piece.material_override = leaf
        return piece
    var model := Pieces.make(kind, style) as MeshInstance3D
    match kind:
        "cloud": model.material_override = skin("world/scenery/cloud")
        "waterline": model.material_override = skin("world/scenery/shorewash")
        "gull", "butterfly":
            var wings := skin("world/scenery/flight")
            if kind == "butterfly":
                # Drop just the flight path. The stock vertex shader also flaps the wings.
                var shader := Shader.new()
                shader.code = wings.shader.code.replace("VERTEX += ((curve*f+ease)*f+start)*f+a;", "")
                wings.shader = shader
                wings.set_shader_parameter("butterfly", true)
            model.material_override = wings
    return model


static func _wildlife(path: String, kind: String, style: int) -> Node3D:
    var source: Node3D = load(path).instantiate()
    var mesh: Mesh = source.find_children("*", "MeshInstance3D", true, false)[0].mesh
    source.free()
    if kind in COATS:
        var batch := MultiMesh.new()
        batch.transform_format = MultiMesh.TRANSFORM_3D
        batch.use_custom_data = true
        batch.mesh = mesh
        batch.instance_count = 1
        batch.set_instance_transform(0, Transform3D.IDENTITY)
        var dye := Color(COATS[kind][style]).srgb_to_linear()
        dye.a = 1. if kind == "ant" else 0.
        batch.set_instance_custom_data(0, dye)
        var insect := MultiMeshInstance3D.new()
        insect.multimesh = batch
        insect.material_override = skin("world/ecology/insects")
        return insect
    var dye := skin("world/ecology/" + kind)
    var model := part(mesh, dye)
    if kind == "sanderling":
        var pigments := ["mantle", "primaries", "bib"]
        for i in pigments.size():
            dye.set_shader_parameter(pigments[i], Color(Piper.FEATHERS[style][i]))
    elif kind == "fritillary":
        model.set_instance_shader_parameter("fore", Color(Ecology.WING_COLORS[style][0]))
        model.set_instance_shader_parameter("hind", Color(Ecology.WING_COLORS[style][1]))
    return model
