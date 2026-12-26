extends RefCounted
## One gym stand. The caller owns the returned scene and can free it at any
## point. No live island, application services or profile inventory are used.
const Props := preload("res://world/props.gd")
const Catalog := preload("object_catalog.gd")
const Equipment := preload("object_equipment.gd")
const Scenery := preload("object_scenery.gd")
const Addons := preload("object_addons.gd")
const Motion := preload("object_motion.gd")

var motion := ""
var _root: Node3D
var _rig: Motion
var _pieces: Array[GeometryInstance3D] = []
var _boxes: Array[AABB] = []


static func catalog() -> Array[Dictionary]:
    return Catalog.catalog()


func mount(parent: Node3D, entry: Dictionary, style := 0) -> Node3D:
    motion = ""
    _root = null
    _rig = null
    _pieces.clear()
    _boxes.clear()
    # Resolve against the trusted list. Never accept an arbitrary path supplied
    # in a saved selection, CLI argument, or hand-built dictionary.
    var item := Catalog.find(entry.get("id", ""))
    if item.is_empty() or not is_instance_valid(parent): return null
    _root = _build(parent, item, posmod(style, item.styles))
    if not _root: return null
    if not _root.get_parent(): parent.add_child(_root)
    _root.show()
    for name in ["Shade", "Contact", "Smoke"]:
        var ground := _root.get_node_or_null(name) as Node3D
        if ground: ground.hide()
    _rig = Motion.new()
    motion = _rig.prepare(_root, item)
    _collect(_root)
    sample(0.)
    if _pieces.is_empty():
        _root.free()
        _root = null
    return _root


func sample(seconds: float) -> void:
    if is_instance_valid(_root):
        _rig.sample(_root, seconds)


func bounds() -> AABB:
    if not is_instance_valid(_root): return AABB()
    var result := AABB()
    var ready := false
    for i in _pieces.size():
        var part := _pieces[i]
        if not part.visible or not part.layers: continue
        var box := part.global_transform * _boxes[i]
        result = result.merge(box) if ready else box
        ready = true
    return result


func _collect(node: Node) -> void:
    if node is Node3D and not node.visible: return
    if node is GeometryInstance3D and node.layers and node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
        var box := _geometry(node)
        if box.has_surface():
            _pieces.append(node)
            _boxes.append(box)
            _rig.clock(node)
    for child in node.get_children(): _collect(child)


func _geometry(part: GeometryInstance3D) -> AABB:
    # Custom bounds on shader-driven smoke and wings cover real displacement.
    if part.custom_aabb.has_surface(): return part.custom_aabb
    if part is MultiMeshInstance3D:
        var batch: MultiMesh = part.multimesh
        if not batch or not batch.mesh: return AABB()
        var count := batch.visible_instance_count
        if count < 0: count = batch.instance_count
        var box := AABB()
        var item := batch.mesh.get_aabb()
        for i in count:
            var span := batch.get_instance_transform(i) * item
            box = span if i == 0 else box.merge(span)
        return box
    if part is MeshInstance3D and not part.mesh: return AABB()
    return part.get_aabb()


func _build(parent: Node3D, entry: Dictionary, style: int) -> Node3D:
    var kind: String = entry.kind
    var path: String = entry.path
    if entry.group in ["Wardrobe", "Attention", "Field kit"] or kind in ["messenger", "kitt_portal"]:
        return Equipment.make(parent, kind, style)
    if path.begins_with(Catalog.EXTERNAL) or path.ends_with(".zip"):
        return Addons.make(path, kind, style)
    if path.begins_with("res://world/") and not "/props/" in path:
        return Scenery.make(path, kind, style)
    if path.ends_with("/panels.glb"):
        var frame := Props.Patterns.make(kind, style)
        # Cycle through the ten built-in designs, opening with this frame's
        # actual starter. Never read the player's inventory or saved designs.
        var motifs := Catalog.Motifs.DESIGNS
        var index := motifs.find(Props.Patterns.sample(kind))
        Props.Patterns.update_model(null, frame, {"pattern": motifs[(index + style) % motifs.size()]})
        var print_layer := frame.get_node("Weave") as MeshInstance3D
        frame.remove_child(print_layer)
        frame.free()
        return print_layer
    match kind:
        "parcel": return Props.parcel([.46, .36, .32])
        "foundation":
            var plate: Node3D = load(path).instantiate()
            Props.Kit.set_style(plate, style)
            plate.scale = Vector3(3.85, .38, 3.28)
            return plate
        "pushpin": return Scenery.part(Props.Kit.shared_mesh(load(path)), null)
        "enamel":
            var compass := Props.make("link", style)
            var icons := preload("res://features/objects/link_icons.gd").new()
            var shell := Props.Compass.mount_glaze(compass, icons, "")
            shell._print("", preload("res://features/cinema/cove.png"))
            return compass
    return Props.make(kind, style)
