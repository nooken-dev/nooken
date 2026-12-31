extends RefCounted
## Validate self-contained package geometry before involving the GLB decoder.

const Package := preload("res://plugins/host/package.gd")
const CharacterGLB := preload("res://plugins/host/character_glb.gd")
const CharacterAnimation := preload("res://world/people/character_animation.gd")
const LiveModel := preload("res://plugins/host/live_model.gd")
const PNG_MAGIC := [137, 80, 78, 71, 13, 10, 26, 10]
const ICON_EDGE := 256
const IMAGE_EDGE := 1024
const MAX_IMAGE_PIXELS := 2 * IMAGE_EDGE * IMAGE_EDGE
const MAX_GLB := 8 * 1024 * 1024
const MAX_JSON := 256 * 1024
const MAX_ACCESSOR_COUNT := 90_000
const MAX_STATIC_TRIANGLES := 75_000
const MAX_CHARACTER_TRIANGLES := 30_000
const MAX_VERTICES := 90_000
const MAX_SURFACES := 40
const TABLE_LIMITS := {"nodes": 48, "meshes": 24, "accessors": 128, "bufferViews": 128,
    "materials": 16, "textures": 8, "images": 8, "samplers": 8}
const COMPONENT_BYTES := {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4}
const LANES := {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
const ATTRIBUTES := {"POSITION": ["VEC3"], "NORMAL": ["VEC3"], "TANGENT": ["VEC4"],
    "TEXCOORD_0": ["VEC2"], "TEXCOORD_1": ["VEC2"], "COLOR_0": ["VEC3", "VEC4"]}
const EXCLUDED_KEYS := ["uri", "extensions", "extensionsUsed", "extensionsRequired", "extras",
    "cameras", "camera", "sparse", "targets", "weights"]


static func validate(manifest: Dictionary, files: Dictionary, installing := false) -> String:
    var icons := {}
    var models := {}
    var live_models := {}
    if not manifest.icon.is_empty(): icons[manifest.icon] = true
    if not manifest.visitor.is_empty(): models[manifest.visitor.asset] = false
    for group: String in Package.GROUPS:
        for entry: Dictionary in manifest[group]:
            if not entry.icon.is_empty(): icons[entry.icon] = true
            if entry.has("asset"):
                var playable := group == "playable_characters"
                var path: String = entry.asset
                if installing and models.has(path) and models[path] != playable:
                    return L10n.text("Use separate GLBs for playable characters and static assets. Both entries reference %s.") % path
                models[path] = playable and models.get(path, true)
                if entry.has("live"):
                    if not live_models.has(path): live_models[path] = []
                    live_models[path].append(entry.live)
    for path: String in icons:
        var bytes: PackedByteArray = files.get(path, PackedByteArray())
        if _png_pixels(bytes, 0, bytes.size(), ICON_EDGE) == 0:
            return L10n.text("%s needs a PNG icon up to %d by %d pixels.") % [path, ICON_EDGE, ICON_EDGE]
    for path: String in models:
        var bytes: PackedByteArray = files.get(path, PackedByteArray())
        var problem: String
        if live_models.has(path) or (installing and models[path]):
            var decoded := model(bytes, models[path], installing and models[path])
            problem = decoded.get("error", "")
            if decoded.has("scene"):
                if live_models.has(path):
                    for live: Dictionary in live_models[path]:
                        if not _direct_parts(bytes, live) or not LiveModel.contains_parts(decoded.scene, live):
                            problem = L10n.text("Live model parts must match unique direct GLB nodes.")
                            break
                decoded.scene.free()
        else:
            problem = _check_glb(bytes, models[path])
        if not problem.is_empty(): return "%s · %s" % [path, problem]
    return ""


static func _direct_parts(bytes: PackedByteArray, live: Dictionary) -> bool:
    # The GLB passed _check_glb before this reads the exact authored names.
    var document: Dictionary = JSON.parse_string(bytes.slice(20, 20 + bytes.decode_u32(12)).get_string_from_utf8())
    var roots: Array = document.scenes[int(document.get("scene", 0))].nodes
    var names := {}
    for index: Variant in roots:
        var name: Variant = document.nodes[int(index)].get("name")
        if name is String: names[name] = int(names.get(name, 0)) + 1
    return live.parts.all(func(name): return names.get(name, 0) == 1)


static func icon(bytes: PackedByteArray) -> Texture2D:
    var image := read_png(bytes, ICON_EDGE)
    return ImageTexture.create_from_image(image) if image else null


static func read_png(bytes: PackedByteArray, max_edge: int) -> Image:
    if _png_pixels(bytes, 0, bytes.size(), max_edge) == 0: return null
    var image := Image.new()
    if image.load_png_from_buffer(bytes) != OK: return null
    return image


static func model(bytes: PackedByteArray, playable := false, require_clips := false) -> Dictionary:
    var problem := _check_glb(bytes, playable, require_clips)
    if not problem.is_empty(): return {"error": problem}
    var document := GLTFDocument.new()
    var state := GLTFState.new()
    if document.append_from_buffer(bytes, "", state) != OK:
        return {"error": L10n.text("Couldn’t import the GLB model.")}
    var animated := playable and (require_clips or not state.get_animations().is_empty())
    var scene := document.generate_scene(state, 30., false, not animated)
    if not scene is Node3D:
        if scene: scene.free()
        return {"error": L10n.text("Couldn’t create a model from this GLB.")}
    var bounds := _bounds(scene, animated)
    if not bounds.is_finite() or bounds.size.length_squared() <= .000001:
        scene.free()
        return {"error": L10n.text("The GLB needs a visible mesh with finite dimensions.")}
    if animated:
        problem = CharacterAnimation.prepare(scene)
        if problem:
            scene.free()
            return {"error": problem}
    return {"scene": scene, "bounds": bounds}


## Pack a validated static model and release its temporary scene.
static func pack_static(model: Dictionary) -> Dictionary:
    var root: Node3D = model.scene
    for child: Node in root.find_children("*", "Node3D", true, false):
        child.owner = root
    var scene := PackedScene.new()
    var problem := scene.pack(root)
    root.free()
    if problem != OK: return {"error": L10n.text("Couldn’t prepare this model for placement.")}
    return {"scene": scene, "bounds": model.bounds}


static func _be32(bytes: PackedByteArray, at: int) -> int:
    return (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) | bytes[at + 3]


static func _png_pixels(bytes: PackedByteArray, start: int, length: int, edge: int) -> int:
    var end := start + length
    if length < 45 or start < 0 or end > bytes.size(): return 0
    for index in PNG_MAGIC.size():
        if bytes[start + index] != PNG_MAGIC[index]: return 0
    if _be32(bytes, start + 8) != 13 or bytes.slice(start + 12, start + 16).get_string_from_ascii() != "IHDR":
        return 0
    var width := _be32(bytes, start + 16)
    var height := _be32(bytes, start + 20)
    if width < 1 or width > edge or height < 1 or height > edge: return 0
    var at := start + 33
    var image_data := false
    for _chunk in 512:
        if at + 12 > end: return 0
        var size := _be32(bytes, at)
        if size > end - at - 12: return 0
        var type := bytes.slice(at + 4, at + 8).get_string_from_ascii()
        if type in ["IHDR", "iCCP", "iTXt", "zTXt", "acTL", "fcTL", "fdAT"]: return 0
        if type == "IDAT": image_data = true
        at += size + 12
        if type == "IEND": return width * height if image_data and size == 0 and at == end else 0
    return 0


static func _check_glb(bytes: PackedByteArray, playable: bool, require_clips := false) -> String:
    if bytes.size() < 28 or bytes.size() > MAX_GLB or bytes.decode_u32(0) != 0x46546c67 \
            or bytes.decode_u32(4) != 2 or bytes.decode_u32(8) != bytes.size():
        return L10n.text("Choose a binary glTF 2.0 model up to 8 MiB.")
    var json_size := bytes.decode_u32(12)
    var binary := 28 + json_size
    var json_limit := CharacterGLB.MAX_JSON if playable else MAX_JSON
    if json_size == 0 or json_size > json_limit or json_size % 4 != 0 or binary >= bytes.size() or bytes.size() % 4 != 0 \
            or bytes.decode_u32(16) != 0x4e4f534a or bytes.decode_u32(binary - 4) != 0x004e4942 \
            or bytes.decode_u32(binary - 8) != bytes.size() - binary:
        return L10n.text("The GLB needs one JSON chunk and one embedded binary chunk.")
    var json := bytes.slice(20, 20 + json_size)
    if not _limited_nesting(json): return L10n.text("The GLB description is nested too deeply.")
    var data: Variant = JSON.parse_string(json.get_string_from_utf8())
    if not data is Dictionary or not data.get("asset") is Dictionary or data.asset.get("version") != "2.0":
        return L10n.text("The GLB needs a valid glTF 2.0 description.")
    var animated: bool = playable and (require_clips or data.has("animations"))
    if not _plain_data(data, animated):
        return L10n.text("Use a self-contained GLB. Remove extensions, custom properties, and unsupported geometry.")
    for key: String in TABLE_LIMITS:
        var entries: Variant = data.get(key, [])
        var limit: int = CharacterGLB.TABLE_LIMITS.get(key, TABLE_LIMITS[key]) if animated else TABLE_LIMITS[key]
        if not _objects(entries, limit): return L10n.text("The GLB has too many or invalid %s.") % key
    var buffers: Variant = data.get("buffers")
    if not _objects(buffers, 1) or buffers.size() != 1 or not _uint(buffers[0].get("byteLength"), bytes.size() - binary):
        return L10n.text("The GLB needs exactly one embedded buffer.")
    var length := int(buffers[0].byteLength)
    if bytes.size() - binary - length > 3: return L10n.text("The GLB buffer length is invalid.")
    var views: Array = data.get("bufferViews", [])
    var accessors: Array = data.get("accessors", [])
    if not _check_views(views, length) or not _check_accessors(accessors, views, animated):
        return L10n.text("The GLB has an invalid or oversized geometry buffer.")
    if not _check_images(data, bytes, binary, views):
        return L10n.text("Use embedded PNG textures up to %d pixels per side and %d pixels in total.") % [IMAGE_EDGE, MAX_IMAGE_PIXELS]
    var joint_count := 0
    if animated:
        var problem := CharacterGLB.validate(data, bytes, binary)
        if problem: return problem
        if data.has("skins"): joint_count = data.skins[0].joints.size()
    var triangle_limit := MAX_CHARACTER_TRIANGLES if playable else MAX_STATIC_TRIANGLES
    var costs := _mesh_costs(data, accessors, views, bytes, binary, joint_count, triangle_limit)
    if costs.is_empty() or not _check_nodes(data, costs, triangle_limit):
        return L10n.text("Use one scene with at most %d triangles and %d vertices.") % [triangle_limit, MAX_VERTICES]
    return ""


static func _limited_nesting(json: PackedByteArray) -> bool:
    var depth := 0
    var quoted := false
    var escaped := false
    for byte: int in json:
        if escaped:
            escaped = false
        elif byte == 34:
            quoted = not quoted
        elif quoted:
            escaped = byte == 92
        elif byte in [123, 91]:
            depth += 1
            if depth > 24: return false
        elif byte in [125, 93]:
            depth -= 1
            if depth < 0: return false
    return depth == 0


static func _plain_data(data: Dictionary, animated: bool) -> bool:
    var pending: Array = [data]
    while not pending.is_empty():
        var entry: Variant = pending.pop_back()
        if entry is Dictionary:
            for key: String in entry:
                if key in EXCLUDED_KEYS or (not animated and key in ["animations", "skins", "skin"]): return false
            pending.append_array(entry.values())
        elif entry is Array:
            pending.append_array(entry)
        elif entry is float and not is_finite(entry):
            return false
    return true


static func _objects(entries: Variant, limit: int) -> bool:
    if not entries is Array or entries.size() > limit: return false
    for entry: Variant in entries:
        if not entry is Dictionary: return false
    return true


static func _uint(value: Variant, limit: int) -> bool:
    return (value is int or value is float) and value >= 0 and value <= limit and value == floorf(value)


static func _check_views(views: Array, size: int) -> bool:
    for view: Dictionary in views:
        if view.get("buffer") != 0: return false
        var offset: Variant = view.get("byteOffset", 0)
        var length: Variant = view.get("byteLength")
        if not _uint(offset, size) or not _uint(length, size - int(offset)) or length == 0: return false
        var stride: Variant = view.get("byteStride", 4)
        if not _uint(stride, 252) or stride < 4 or int(stride) % 4 != 0: return false
    return true


static func _check_accessors(accessors: Array, views: Array, animated: bool) -> bool:
    for accessor: Dictionary in accessors:
        if not _uint(accessor.get("bufferView"), views.size() - 1): return false
        var view: Dictionary = views[int(accessor.bufferView)]
        var count: Variant = accessor.get("count")
        var offset: Variant = accessor.get("byteOffset", 0)
        if not _uint(count, MAX_ACCESSOR_COUNT) or count == 0 or not _uint(offset, int(view.byteLength)): return false
        var component: Variant = accessor.get("componentType")
        var type: Variant = accessor.get("type")
        if not _uint(component, 5126) or not COMPONENT_BYTES.has(int(component)) or not type is String:
            return false
        var lanes: int = LANES.get(type, 16 if animated and type == "MAT4" and component == 5126 else 0)
        if lanes == 0: return false
        var component_bytes: int = COMPONENT_BYTES[int(component)]
        var element: int = component_bytes * lanes
        var stride: int = int(view.get("byteStride", element))
        if stride < element or (int(view.get("byteOffset", 0)) + int(offset)) % component_bytes != 0 \
                or int(offset) + (int(count) - 1) * stride + element > int(view.byteLength):
            return false
    return true


static func _check_images(data: Dictionary, bytes: PackedByteArray, binary: int, views: Array) -> bool:
    var images: Array = data.get("images", [])
    var samplers: Array = data.get("samplers", [])
    var pixels := 0
    for image: Dictionary in images:
        if image.get("mimeType") != "image/png" or not _uint(image.get("bufferView"), views.size() - 1): return false
        var view: Dictionary = views[int(image.bufferView)]
        if view.has("byteStride"): return false
        var count := _png_pixels(bytes, binary + int(view.get("byteOffset", 0)), int(view.byteLength), IMAGE_EDGE)
        if count == 0 or count + pixels > MAX_IMAGE_PIXELS: return false
        pixels += count
    for texture: Dictionary in data.get("textures", []):
        if not _uint(texture.get("source"), images.size() - 1): return false
        if texture.has("sampler") and not _uint(texture.sampler, samplers.size() - 1): return false
    return true


static func _mesh_costs(data: Dictionary, accessors: Array, views: Array, bytes: PackedByteArray, binary: int,
        joint_count: int, triangle_limit: int) -> Array[Vector3i]:
    var costs: Array[Vector3i] = []
    var total := Vector3i.ZERO
    var materials: Array = data.get("materials", [])
    for mesh: Dictionary in data.get("meshes", []):
        var primitives: Variant = mesh.get("primitives")
        if not _objects(primitives, MAX_SURFACES - total.x) or primitives.is_empty(): return []
        var mesh_cost := Vector3i.ZERO
        for primitive: Dictionary in primitives:
            if primitive.has("material") and not _uint(primitive.material, materials.size() - 1): return []
            var cost := _primitive_cost(primitive, accessors, views, bytes, binary, joint_count)
            if cost == Vector3i.ZERO: return []
            mesh_cost += cost
            if not _within_budget(total + mesh_cost, triangle_limit): return []
        total += mesh_cost
        costs.append(mesh_cost)
    return costs


static func _primitive_cost(primitive: Dictionary, accessors: Array, views: Array, bytes: PackedByteArray,
        binary: int, joint_count: int) -> Vector3i:
    var attributes: Variant = primitive.get("attributes")
    if primitive.get("mode", 4) != 4 or not attributes is Dictionary \
            or not _uint(attributes.get("POSITION"), accessors.size() - 1):
        return Vector3i.ZERO
    var position: Dictionary = accessors[int(attributes.POSITION)]
    var vertices := int(position.count)
    if position.componentType != 5126: return Vector3i.ZERO
    for key: String in attributes:
        if key in ["JOINTS_0", "WEIGHTS_0"] and joint_count > 0: continue
        if not ATTRIBUTES.has(key) or not _uint(attributes[key], accessors.size() - 1): return Vector3i.ZERO
        var accessor: Dictionary = accessors[int(attributes[key])]
        if accessor.type not in ATTRIBUTES[key] or accessor.count != vertices: return Vector3i.ZERO
    if attributes.has("JOINTS_0") or attributes.has("WEIGHTS_0"):
        if not CharacterGLB.weights(attributes, vertices, joint_count, accessors, views, bytes, binary):
            return Vector3i.ZERO
    if not primitive.has("indices"):
        return Vector3i(1, vertices / 3, vertices) if vertices % 3 == 0 else Vector3i.ZERO
    if not _uint(primitive.indices, accessors.size() - 1): return Vector3i.ZERO
    var indices: Dictionary = accessors[int(primitive.indices)]
    var size := int(indices.count)
    # The JSON parser represents glTF numbers as floats. Array membership is type-sensitive.
    var component := int(indices.componentType)
    if indices.type != "SCALAR" or component not in [5121, 5123, 5125] or size % 3 != 0:
        return Vector3i.ZERO
    var view: Dictionary = views[int(indices.bufferView)]
    if view.has("byteStride"): return Vector3i.ZERO
    var at := binary + int(view.get("byteOffset", 0)) + int(indices.get("byteOffset", 0))
    var width: int = COMPONENT_BYTES[component]
    for index in size:
        var offset := at + index * width
        var vertex := bytes[offset] if width == 1 else (bytes.decode_u16(offset) if width == 2 else bytes.decode_u32(offset))
        if vertex >= vertices: return Vector3i.ZERO
    return Vector3i(1, size / 3, vertices)


static func _check_nodes(data: Dictionary, costs: Array[Vector3i], triangle_limit: int) -> bool:
    var nodes: Array = data.get("nodes", [])
    var scenes: Variant = data.get("scenes")
    if not _objects(scenes, 1) or scenes.size() != 1 or data.get("scene", 0) != 0: return false
    var roots: Variant = scenes[0].get("nodes")
    if not roots is Array or roots.size() > nodes.size(): return false
    var pending: Array = roots.duplicate()
    var visited := {}
    var total := Vector3i.ZERO
    while not pending.is_empty():
        var id: Variant = pending.pop_back()
        if not _uint(id, nodes.size() - 1) or visited.has(int(id)): return false
        visited[int(id)] = true
        var node: Dictionary = nodes[int(id)]
        if not _node_transform(node): return false
        if node.has("mesh"):
            if not _uint(node.mesh, costs.size() - 1): return false
            total += costs[int(node.mesh)]
            if not _within_budget(total, triangle_limit): return false
        var children: Variant = node.get("children", [])
        if not children is Array or children.size() > nodes.size(): return false
        pending.append_array(children)
    return total.x > 0 and visited.size() == nodes.size()


static func _within_budget(cost: Vector3i, triangle_limit: int) -> bool:
    # X is draw surfaces, Y is triangles, and Z is vertices.
    return cost.x <= MAX_SURFACES and cost.y <= triangle_limit and cost.z <= MAX_VERTICES


static func _node_transform(node: Dictionary) -> bool:
    for key: String in ["matrix", "rotation", "translation", "scale"]:
        if not node.has(key): continue
        var count := 16 if key == "matrix" else (4 if key == "rotation" else 3)
        var values: Variant = node[key]
        if not values is Array or values.size() != count: return false
        for value: Variant in values:
            if (not value is float and not value is int) or absf(value) > 1024.0: return false
    return true


static func _bounds(scene: Node3D, animated: bool) -> AABB:
    var pending: Array[Node3D] = [scene]
    var transforms: Array[Transform3D] = [Transform3D.IDENTITY]
    var bounds := AABB()
    var found := false
    while not pending.is_empty():
        var node: Node3D = pending.pop_back()
        var parent: Transform3D = transforms.pop_back()
        var pose := parent * node.transform
        if not pose.is_finite() or node.get_script() != null: return AABB()
        if node.get_class() not in [&"Node3D", &"MeshInstance3D"]:
            if not animated or node.get_class() not in [&"Skeleton3D", &"BoneAttachment3D"]: return AABB()
        if node is MeshInstance3D and node.mesh:
            var box: AABB = pose * node.mesh.get_aabb()
            if not box.is_finite() or box.position.length_squared() > 1e8 or box.end.length_squared() > 1e8:
                return AABB()
            bounds = bounds.merge(box) if found else box
            found = true
        for child: Node in node.get_children():
            if animated and child.get_class() == &"AnimationPlayer" and not child.get_script() and child.get_child_count() == 0:
                continue
            if not child is Node3D: return AABB()
            pending.append(child)
            transforms.append(pose)
    return bounds
