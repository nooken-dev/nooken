extends Node
## Applies one bounded status snapshot to a single installed model instance.

const GROUP := &"live_plugin_models"
const MAX_PARTS := 16
const MAX_MODELS := 4
const STEP := .25
const CLIP := preload("res://plugins/host/live_preview.gdshader")

var plugin_id: String
var model_id: String
var _declaration: Dictionary
var _parts: Dictionary[String, Dictionary] = {}
var _scene: Node3D
var _parent: Node3D
var _bounds: AABB
var _preview_limit: Vector3
var _preview: Node3D
var _preview_key := ""
var _preview_bounds: AABB
var _materials: Array[ShaderMaterial] = []
var _elapsed := STEP


static func attach(scene: Node3D, plugin: String, model: String, spec: Dictionary, bounds: AABB) -> void:
    if spec.is_empty(): return
    var live := new()
    live.plugin_id = plugin
    live.model_id = model
    live._declaration = spec
    live._scene = scene
    live._bounds = bounds
    scene.add_child(live)


static func contains_parts(scene: Node3D, spec: Dictionary) -> bool:
    for name: String in spec.parts:
        if not scene.get_node_or_null(NodePath(name)) is Node3D: return false
    return not spec.has("preview") or not _meshes(scene.get_node(NodePath(spec.preview.parent))).is_empty()


func _ready() -> void:
    set_process(false)
    if not contains_parts(_scene, _declaration): return
    for name: String in _declaration.parts:
        var node := _scene.get_node(NodePath(name)) as Node3D
        _parts[name] = {"node": node, "rest": node.transform, "visible": node.visible, "color": "",
            "surfaces": _surfaces(node), "from": Vector3.ZERO, "offset": Vector3.ZERO,
            "from_rotation": Vector3.ZERO, "rotation": Vector3.ZERO, "target_offset": Vector3.ZERO,
            "target_rotation": Vector3.ZERO}
    if _declaration.has("preview"):
        _parent = _parts[_declaration.preview.parent].node
        var bed := AABB()
        var inverse := _parent.global_transform.affine_inverse()
        for mesh: MeshInstance3D in _meshes(_parent):
            var bounds: AABB = (inverse * mesh.global_transform) * mesh.get_aabb()
            bed = bed.merge(bounds) if bed.has_volume() else bounds
        _preview_limit = Vector3(minf(bed.size.x, _bounds.size.x), _bounds.size.y, minf(bed.size.z, _bounds.size.z))
    add_to_group(GROUP)


func visible_model() -> bool:
    return _scene.is_visible_in_tree()


func apply(parts: Dictionary, animate: bool) -> void:
    var moving := false
    for name: String in _parts:
        var part := _parts[name]
        var data: Variant = parts.get(name)
        var node: Node3D = part.node
        var values: Dictionary = data if data is Dictionary else {}
        var extent := _bounds.size.max(Vector3.ONE * .02)
        part.from = part.offset
        part.from_rotation = part.rotation
        part.target_offset = _vector(values.get("offset")).clamp(-extent, extent)
        part.target_rotation = _vector(values.get("rotation")).clamp(-Vector3.ONE * TAU, Vector3.ONE * TAU)
        var visible: Variant = values.get("visible")
        node.visible = visible if visible is bool else part.visible
        _tint(part, values.get("color"))
        moving = moving or part.offset != part.target_offset or part.rotation != part.target_rotation
    _elapsed = 0. if animate and moving else STEP
    set_process(_elapsed < STEP)
    _pose()


func _process(delta: float) -> void:
    _elapsed = minf(_elapsed + delta, STEP)
    _pose()
    if _elapsed == STEP: set_process(false)


func _pose() -> void:
    var amount := _elapsed / STEP
    for part: Dictionary in _parts.values():
        var node: Node3D = part.node
        part.offset = part.from.lerp(part.target_offset, amount)
        var a: Vector3 = part.from_rotation
        var b: Vector3 = part.target_rotation
        part.rotation = Vector3(lerp_angle(a.x, b.x, amount), lerp_angle(a.y, b.y, amount), lerp_angle(a.z, b.z, amount))
        var rest: Transform3D = part.rest
        node.transform = Transform3D(rest.basis * Basis.from_euler(part.rotation), rest.origin + part.offset)


func _tint(part: Dictionary, raw: Variant) -> void:
    var color: String = raw if raw is String and raw.length() == 7 and raw.begins_with("#") \
        and raw[1] not in ["+", "-"] and raw.substr(1).is_valid_hex_number() else ""
    if color == part.color: return
    part.color = color
    for surface: Dictionary in part.surfaces:
        if color.is_empty():
            surface.mesh.set_surface_override_material(surface.slot, surface.override)
        else:
            if not surface.material: surface.material = surface.source.duplicate()
            surface.material.albedo_color = Color(color)
            surface.mesh.set_surface_override_material(surface.slot, surface.material)


func show_preview(key: String, packed: Dictionary, data: Dictionary) -> void:
    if not is_instance_valid(_parent) or _preview_limit.x <= 0. or _preview_limit.z <= 0.: return
    if key != _preview_key:
        clear_preview()
        if packed.is_empty(): return
        _preview_key = key
        _preview_bounds = packed.bounds
        _preview = Node3D.new()
        _preview.name = "LiveModelPreview"
        _parent.add_child(_preview)
        var model := packed.scene.instantiate() as Node3D
        _preview.add_child(model)
        for mesh: MeshInstance3D in _meshes(model):
            _clip_mesh(mesh)
    if not is_instance_valid(_preview): return
    var size: Vector3 = data.size.min(_preview_limit)
    var ratios := size / _preview_bounds.size.max(Vector3.ONE * .0001)
    var ratio := minf(ratios.x, minf(ratios.y, ratios.z))
    var margin := (_preview_limit - _preview_bounds.size * ratio).max(Vector3.ZERO) * .5
    var offset: Vector3 = data.offset.clamp(-margin, margin)
    var foot := _preview_bounds.get_center()
    foot.y = _preview_bounds.position.y
    _preview.transform = Transform3D(Basis.from_scale(Vector3.ONE * ratio), offset - foot * ratio)
    var cutoff: float = _preview_bounds.position.y + _preview_bounds.size.y * data.progress
    _preview.visible = data.progress > 0.
    for material: ShaderMaterial in _materials:
        material.set_shader_parameter("cutoff", cutoff)


func _clip_mesh(mesh: MeshInstance3D) -> void:
    for slot in mesh.get_surface_override_material_count():
        var original := mesh.get_active_material(slot) as BaseMaterial3D
        var material := ShaderMaterial.new()
        material.shader = CLIP
        material.set_shader_parameter("preview_space", _preview.global_transform.affine_inverse() * mesh.global_transform)
        if original:
            material.set_shader_parameter("paint", original.albedo_color)
            material.set_shader_parameter("albedo_map", original.albedo_texture)
            material.set_shader_parameter("vertex_paint", original.vertex_color_use_as_albedo)
            material.set_shader_parameter("metallic_amount", original.metallic)
            material.set_shader_parameter("roughness_amount", original.roughness)
        _materials.append(material)
        mesh.set_surface_override_material(slot, material)


func clear_preview() -> void:
    if is_instance_valid(_preview):
        _parent.remove_child(_preview)
        _preview.queue_free()
    _preview = null
    _preview_key = ""
    _materials.clear()


func reset() -> void:
    apply({}, false)
    clear_preview()


static func vector(value: Variant) -> Variant:
    if not value is Array or value.size() != 3: return null
    for lane: Variant in value:
        if not (lane is int or lane is float) or not is_finite(lane) or absf(lane) > 100.: return null
    return Vector3(value[0], value[1], value[2])


static func _vector(value: Variant) -> Vector3:
    var parsed: Variant = vector(value)
    return parsed if parsed is Vector3 else Vector3.ZERO


static func _meshes(node: Node3D) -> Array[MeshInstance3D]:
    var result: Array[MeshInstance3D] = []
    if node is MeshInstance3D and node.mesh: result.append(node)
    for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
        if mesh.mesh: result.append(mesh)
    return result


static func _surfaces(node: Node3D) -> Array[Dictionary]:
    var surfaces: Array[Dictionary] = []
    for mesh: MeshInstance3D in _meshes(node):
        for slot in mesh.get_surface_override_material_count():
            var source := mesh.get_active_material(slot) as BaseMaterial3D
            if source:
                surfaces.append({"mesh": mesh, "slot": slot, "source": source, "material": null,
                    "override": mesh.get_surface_override_material(slot)})
    return surfaces
