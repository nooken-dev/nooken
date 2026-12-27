extends RefCounted
## Bounds the extra GLB tables used by characters and visitors. The asset host
## validates the buffer and accessor ranges before these checks read them.

const Clips := preload("res://world/people/character_clips.gd")
const MAX_JSON := 1024 * 1024
const TABLE_LIMITS := {"nodes": 128, "accessors": 4096, "bufferViews": 4096}
const MAX_JOINTS := 96
const MAX_TRACKS := 4096
const MAX_KEYS := 180_000
const MAX_SECONDS := 12.
const CHANNELS := {"translation": "VEC3", "rotation": "VEC4", "scale": "VEC3"}


static func validate(data: Dictionary, bytes: PackedByteArray, binary: int, animated: bool) -> String:
    var nodes: Array = data.get("nodes", [])
    var accessors: Array = data.get("accessors", [])
    var views: Array = data.get("bufferViews", [])
    if animated:
        var problem := _clips(data, nodes, accessors, views, bytes, binary)
        if problem: return problem
    for node: Dictionary in nodes:
        var name: Variant = node.get("name", "")
        if not name is String or name.length() > 80: return L10n.text("Use character node names up to 80 characters.")
    return "" if _skin(data, nodes, accessors, views, bytes, binary) else "The character has an invalid skin or joint binding."


static func _clips(data: Dictionary, nodes: Array, accessors: Array, views: Array,
        bytes: PackedByteArray, binary: int) -> String:
    var animations: Variant = data.get("animations", [])
    if not animations is Array or animations.size() > Clips.ALLOWED.size():
        return L10n.text("List one animation for each named character clip.")
    var names := {}
    for clip: Variant in animations:
        if not clip is Dictionary or not clip.get("name") is String:
            return L10n.text("Each character animation needs an exact clip name.")
        var name := StringName(clip.name)
        if name not in Clips.ALLOWED or names.has(name):
            return L10n.text("Unknown or repeated character clip: %s.") % name
        names[name] = true
    var missing := Clips.missing_message(names.keys())
    if missing: return missing
    var tracks := 0
    var keys := 0
    for clip: Dictionary in animations:
        var name: String = clip.name
        var channels: Variant = clip.get("channels")
        var samplers: Variant = clip.get("samplers")
        if not channels is Array or channels.is_empty() or not samplers is Array or samplers.is_empty() \
                or samplers.size() > channels.size() or tracks + channels.size() > MAX_TRACKS:
            return L10n.text("A character clip has an invalid number of tracks.")
        tracks += channels.size()
        var targets := {}
        var used := {}
        var duration := 0.
        for channel: Variant in channels:
            if not channel is Dictionary or not _index(channel.get("sampler"), samplers.size()) \
                    or not channel.get("target") is Dictionary:
                return L10n.text("A character clip has an invalid track.")
            var target: Dictionary = channel.target
            var path: Variant = target.get("path")
            if not path is String or not CHANNELS.has(path) or not _index(target.get("node"), nodes.size()) \
                    or nodes[int(target.node)].has("matrix"):
                return L10n.text("Animate node translation, rotation or scale in %s.") % name
            var key := Vector2i(int(target.node), CHANNELS.keys().find(path))
            if targets.has(key):
                return L10n.text("A character clip has duplicate tracks in %s.") % name
            targets[key] = true
            var spec: Variant = samplers[int(channel.sampler)]
            if not spec is Dictionary: return L10n.text("A character clip has an invalid sampler.")
            var sampler: Dictionary = spec
            used[int(channel.sampler)] = true
            if sampler.get("interpolation", "LINEAR") not in ["LINEAR", "STEP"] \
                    or not _index(sampler.get("input"), accessors.size()) or not _index(sampler.get("output"), accessors.size()):
                return L10n.text("Bake %s with linear or step interpolation.") % name
            var time: Dictionary = accessors[int(sampler.input)]
            var values: Dictionary = accessors[int(sampler.output)]
            keys += int(time.count)
            if keys > MAX_KEYS or not _float_accessor(time, "SCALAR") or not _float_accessor(values, CHANNELS[path]) \
                    or time.count != values.count or views[int(time.bufferView)].has("byteStride") \
                    or views[int(values.bufferView)].has("byteStride"):
                return L10n.text("A character animation has an invalid or oversized keyframe buffer.")
            if not _keys(path, time, values, views, bytes, binary):
                return L10n.text("%s has invalid keyframes or exceeds %s seconds.") % [name, MAX_SECONDS]
            var last := _offset(time, views[int(time.bufferView)], binary) + (int(time.count) - 1) * 4
            duration = maxf(duration, bytes.decode_float(last))
        if used.size() != samplers.size():
            return L10n.text("Each sampler in %s needs a track.") % name
        if duration <= 0.:
            return L10n.text("%s needs a nonzero duration.") % name
    return ""


static func _index(value: Variant, size: int) -> bool:
    return (value is int or value is float) and value >= 0 and value < size and value == floorf(value)


static func _float_accessor(accessor: Dictionary, kind: String) -> bool:
    return accessor.type == kind and accessor.componentType == 5126 and accessor.get("normalized", false) == false


static func _offset(accessor: Dictionary, view: Dictionary, binary: int) -> int:
    return binary + int(view.get("byteOffset", 0)) + int(accessor.get("byteOffset", 0))


static func _keys(path: String, time: Dictionary, values: Dictionary, views: Array,
        bytes: PackedByteArray, binary: int) -> bool:
    var time_at := _offset(time, views[int(time.bufferView)], binary)
    var value_at := _offset(values, views[int(values.bufferView)], binary)
    var lanes := 4 if path == "rotation" else 3
    var previous := -1.
    for index in int(time.count):
        var seconds := bytes.decode_float(time_at + index * 4)
        if not is_finite(seconds) or seconds < 0. or seconds <= previous or seconds > MAX_SECONDS: return false
        previous = seconds
        var squared := 0.
        for lane in lanes:
            var value := bytes.decode_float(value_at + (index * lanes + lane) * 4)
            if not is_finite(value) or absf(value) > 16.: return false
            if path == "scale" and (value < .001 or value > 8.): return false
            squared += value * value
        if path == "rotation" and absf(squared - 1.) > .01: return false
    return true


static func _skin(data: Dictionary, nodes: Array, accessors: Array, views: Array,
        bytes: PackedByteArray, binary: int) -> bool:
    var skins: Variant = data.get("skins", [])
    if not skins is Array or skins.size() > 1: return false
    if skins.is_empty():
        return not data.has("skins") and nodes.all(func(node: Dictionary): return not node.has("skin"))
    if not skins[0] is Dictionary: return false
    var skin: Dictionary = skins[0]
    var joints: Variant = skin.get("joints")
    if not joints is Array or joints.is_empty() or joints.size() > MAX_JOINTS: return false
    var seen := {}
    for joint: Variant in joints:
        if not _index(joint, nodes.size()) or seen.has(int(joint)): return false
        seen[int(joint)] = true
    if skin.has("skeleton") and not _index(skin.skeleton, nodes.size()): return false
    if skin.has("inverseBindMatrices"):
        if not _index(skin.inverseBindMatrices, accessors.size()): return false
        var matrices: Dictionary = accessors[int(skin.inverseBindMatrices)]
        var view: Dictionary = views[int(matrices.bufferView)]
        if not _float_accessor(matrices, "MAT4") or matrices.count != joints.size() or view.has("byteStride"):
            return false
        var at := _offset(matrices, view, binary)
        for joint in joints.size():
            for lane in 16:
                var component := bytes.decode_float(at + (joint * 16 + lane) * 4)
                if not is_finite(component) or absf(component) > 1024.: return false
                if lane % 4 == 3 and not is_equal_approx(component, float(lane == 15)): return false
    var meshes: Array = data.get("meshes", [])
    var found := false
    for node: Dictionary in nodes:
        if node.has("skin") and (not _index(node.skin, skins.size()) or not node.has("mesh")): return false
        if not node.has("mesh"): continue
        if not _index(node.mesh, meshes.size()): return false
        var primitives: Variant = meshes[int(node.mesh)].get("primitives")
        if not primitives is Array: return false
        for primitive: Variant in primitives:
            if not primitive is Dictionary or not primitive.get("attributes") is Dictionary: return false
            var attrs: Dictionary = primitive.attributes
            var bound := node.has("skin")
            if attrs.has("JOINTS_0") != bound or attrs.has("WEIGHTS_0") != bound: return false
            found = found or bound
    return found


static func weights(attributes: Dictionary, vertices: int, joints: int, accessors: Array, views: Array,
        bytes: PackedByteArray, binary: int) -> bool:
    if joints == 0 or not _index(attributes.get("JOINTS_0"), accessors.size()) \
            or not _index(attributes.get("WEIGHTS_0"), accessors.size()):
        return false
    var indices: Dictionary = accessors[int(attributes.JOINTS_0)]
    var values: Dictionary = accessors[int(attributes.WEIGHTS_0)]
    var joint_type := int(indices.componentType)
    var weight_type := int(values.componentType)
    if indices.type != "VEC4" or indices.count != vertices or joint_type not in [5121, 5123] \
            or indices.get("normalized", false) != false:
        return false
    if values.type != "VEC4" or values.count != vertices or weight_type not in [5121, 5123, 5126] \
            or values.get("normalized", false) != (weight_type != 5126):
        return false
    var joint_width := 1 if joint_type == 5121 else 2
    var weight_width := 4 if weight_type == 5126 else (1 if weight_type == 5121 else 2)
    var joint_view: Dictionary = views[int(indices.bufferView)]
    var weight_view: Dictionary = views[int(values.bufferView)]
    var joint_at := _offset(indices, joint_view, binary)
    var weight_at := _offset(values, weight_view, binary)
    var joint_stride := int(joint_view.get("byteStride", joint_width * 4))
    var weight_stride := int(weight_view.get("byteStride", weight_width * 4))
    for vertex in vertices:
        var sum := 0.
        for lane in 4:
            var offset := joint_at + vertex * joint_stride + lane * joint_width
            var joint := int(bytes[offset]) if joint_width == 1 else bytes.decode_u16(offset)
            if joint >= joints: return false
            offset = weight_at + vertex * weight_stride + lane * weight_width
            var value := bytes.decode_float(offset) if weight_width == 4 else (
                float(bytes[offset]) / 255. if weight_width == 1 else float(bytes.decode_u16(offset)) / 65535.)
            if not is_finite(value) or value < 0. or value > 1.: return false
            sum += value
        if absf(sum - 1.) > .01: return false
    return true
