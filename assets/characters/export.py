"""Export the Nooken character masters with Blender 5.2. Run from the project root."""
import argparse
import base64
from copy import deepcopy
import json
from pathlib import Path
import struct
import sys
import tempfile
import zlib

import bpy
import numpy as np

SOURCES = Path(__file__).resolve().parent
PROJECT = SOURCES.parents[1]
MASTERS = (
    "Kitt", "Gaze", "Bramble", "axolotl", "fox", "otter", "owl", "puffin", "rabbit", "red_panda",
    "ant", "cricket", "fritillary", "hoverfly", "ladybird", "sanderling", "harbor-robot", "messenger",
    "Hermes",
)


def read_array(collection, attribute, width):
    values = np.empty((len(collection), width), np.float32)
    collection.foreach_get(attribute, values.ravel())
    return values


def mesh_channels(obj):
    """Get the live edit cage in glTF coordinates, including split UVs."""
    mesh = obj.data
    indices = np.empty(len(mesh.loops), np.int32)
    mesh.loops.foreach_get("vertex_index", indices)
    if f"{zlib.crc32(indices.tobytes()):08x}" != obj["landside_indices"]:
        raise ValueError(f"{obj.name} needs a new binding after a topology change")
    _, first = np.unique(indices, return_index=True)
    vertices = mesh.shape_keys.reference_key.data if mesh.shape_keys else mesh.vertices
    xyz = read_array(vertices, "co", 3)
    if len(xyz) != len(first):
        raise ValueError(f"Unreferenced vertices in {obj.name}")
    a, b, c = xyz[indices.reshape(-1, 3)].transpose(1, 0, 2)
    if np.any(np.linalg.norm(np.cross(b - a, c - a), axis=1) < 1e-11):
        raise ValueError(f"Collapsed triangle in {obj.name}")
    corners = read_array(mesh.corner_normals, "vector", 3)
    normals = corners[first]
    if np.any(np.linalg.norm(corners - normals[indices], axis=1) > .004):
        raise ValueError(f"{obj.name} needs a new seam for its split normals")
    # Blender packs split normals and flips V. Retain their original float
    # precision where the artist has left those values unchanged.
    original = read_array(mesh.attributes["Split normal"].data, "vector", 3)
    keep = np.linalg.norm(normals - original, axis=1) < .004
    normals[keep] = original[keep]
    yield "indices", indices[:, None]
    yield "POSITION", xyz[:, [0, 2, 1]] * [1, 1, -1]
    yield "NORMAL", normals[:, [0, 2, 1]] * [1, 1, -1]
    for i, layer in enumerate(mesh.uv_layers):
        loops = read_array(layer.data, "uv", 2)
        uv = loops[first]
        if not np.array_equal(uv[indices], loops):
            raise ValueError(f"{obj.name} needs a new seam for {layer.name}")
        v = read_array(mesh.attributes[layer.name + " V"].data, "value", 1).ravel()
        uv[:, 1] = np.where(uv[:, 1] == 1. - v, v, 1. - uv[:, 1])
        yield f"TEXCOORD_{i}", uv
    if "expression_key" in obj:
        # The resident shader reads one travel vector and a control weight.
        # Keep the palette preview in Blender and pack only the motion in glTF.
        shape = mesh.shape_keys.key_blocks[obj["expression_key"]]
        delta = (read_array(shape.data, "co", 3) - xyz)[:, [0, 2, 1]] * [1, 1, -1]
        travel = (delta * [2000., 1250., 2000.] + 128.) / 255.
        mix = read_array(mesh.attributes["Expression weight"].data, "value", 1)
        encoded = np.column_stack((travel, mix))
        if not np.isfinite(encoded).all() or (encoded < 0.).any() or (encoded > 1.).any():
            raise ValueError(f"Expression exceeds the travel range on {obj.name}")
        yield "COLOR_0", encoded
    elif "Color" in mesh.color_attributes:
        yield "COLOR_0", read_array(mesh.color_attributes["Color"].data, "color", 4)


_INDEX_TYPES = {5121: "u1", 5123: "<u2", 5125: "<u4"}


def _read_morph(doc, buffers, index, count, used):
    """Decode one tightly packed, independently bound glTF target stream."""
    if type(index) is not int or not 0 <= index < len(doc["accessors"]):
        raise ValueError("Invalid morph accessor")
    info = doc["accessors"][index]
    if (not isinstance(info, dict) or info.get("componentType") != 5126 or info.get("type") != "VEC3"
            or info.get("count") != count or info.get("normalized") or info.get("byteOffset", 0)):
        raise ValueError(f"Morph accessor {index} must be a packed float VEC3 per vertex")

    def read(entry, size, dtype):
        view = entry.get("bufferView") if isinstance(entry, dict) else None
        if (type(view) is not int or not 0 <= view < len(doc["bufferViews"])
                or view not in buffers or view in used or entry.get("byteOffset", 0)):
            raise ValueError(f"Missing, shared or offset morph view on accessor {index}")
        layout = doc["bufferViews"][view]
        if (not isinstance(layout, dict) or layout.get("buffer") != 0 or "byteStride" in layout
                or len(buffers[view]) != size * np.dtype(dtype).itemsize):
            raise ValueError(f"Invalid packed morph view {view}")
        used.add(view)
        return np.frombuffer(buffers[view], dtype)

    if "sparse" in info:
        sparse = info["sparse"]
        if not isinstance(sparse, dict) or not isinstance(sparse.get("indices"), dict):
            raise ValueError(f"Invalid sparse morph layout on accessor {index}")
        n = sparse.get("count")
        indices = sparse["indices"]
        component = indices.get("componentType")
        dtype = _INDEX_TYPES.get(component) if type(component) is int else None
        if "bufferView" in info or type(n) is not int or not 0 < n <= count or not dtype:
            raise ValueError(f"Invalid sparse morph layout on accessor {index}")
        rows = read(indices, n, dtype)
        if rows[-1] >= count or np.any(rows[1:] <= rows[:-1]):
            raise ValueError(f"Invalid sparse morph indices on accessor {index}")
        values = np.zeros((count, 3), "<f4")
        values[rows] = read(sparse.get("values", {}), n * 3, "<f4").reshape(-1, 3)
    else:
        values = read(info, count * 3, "<f4").reshape(-1, 3).copy()
    if not np.isfinite(values).all():
        raise ValueError(f"Non-finite morph values on accessor {index}")
    return values


def _write_morph(doc, buffers, index, values, bounds=False):
    info = doc["accessors"][index]
    if not np.isfinite(values).all():
        raise ValueError(f"Non-finite morph edit on accessor {index}")
    if bounds or "min" in info or "max" in info:
        info["min"] = values.min(axis=0).tolist()
        info["max"] = values.max(axis=0).tolist()
    if "sparse" in info:
        sparse = info["sparse"]
        rows = np.flatnonzero(np.any(values != 0, axis=1))
        if not len(rows):  # The glTF sparse count must be positive, even for a reset key.
            rows = np.array([0])
        sparse["count"] = len(rows)
        indices = sparse["indices"]
        dtype = _INDEX_TYPES[indices["componentType"]]
        if rows[-1] > np.iinfo(dtype).max:
            indices["componentType"], dtype = (5123, "<u2") if rows[-1] <= 65535 else (5125, "<u4")
        buffers[indices["bufferView"]] = rows.astype(dtype).tobytes()
        values = values[rows]
        info = sparse["values"]
    buffers[info["bufferView"]] = values.astype("<f4", copy=False).tobytes()


def _deformed_normals(faces, positions, before, after, basis_normals, normals):
    """Rotate the authored endpoint normals with the edit, only on incident faces."""
    if np.array_equal(after, positions):
        normals.fill(0)
        return
    changed = np.any(before != after, axis=1)
    affected = np.unique(faces[changed[faces].any(axis=1)])
    # Include the complete fan of each affected vertex, preserving glTF seam splits.
    fan = faces[np.isin(faces, affected).any(axis=1)]

    def unit(v):
        size = np.linalg.norm(v, axis=1, keepdims=True)
        if np.any(size < 1e-11):
            raise ValueError("Collapsed face or undefined normal on a shape key")
        return v / size

    def directions(points):
        triangles = points[fan].astype(np.float64)
        edges = np.roll(triangles, -1, axis=1) - triangles
        opposing = -np.roll(edges, 1, axis=1)
        cross = np.cross(edges, opposing)
        angles = np.arctan2(np.linalg.norm(cross, axis=2), np.sum(edges * opposing, axis=2))
        sums = np.zeros(points.shape, np.float64)
        np.add.at(sums, fan, unit(cross[:, 0])[:, None] * angles[:, :, None])
        return unit(sums[affected])

    old, new = directions(before), directions(after)
    # Shortest rotation from the old angle-weighted normal to the edited one.
    turn = np.cross(old, new)
    divisor = 1 + np.sum(old * new, axis=1, keepdims=True)
    if np.any(divisor < 1e-10):
        raise ValueError("Shape key reverses a surface normal")
    authored = basis_normals[affected] + normals[affected]
    step = np.cross(turn, authored)
    edited = unit(authored + step + np.cross(turn, step) / divisor)
    normals[affected] = edited - basis_normals[affected]
    # Remove residual shading when an entire fan has been restored to neutral.
    moving = np.any(after != positions, axis=1)
    active = fan[moving[fan].any(axis=1)]
    normals[affected[~np.isin(affected, active)]] = 0


def _key_positions(key):
    points = read_array(key.data, "co", 3)[:, [0, 2, 1]]
    points[:, 2] *= -1
    return points


def _encode_shapes(doc, buffers, obj, mesh, channels, used):
    targets = mesh["primitives"][0].get("targets", [])
    extras = mesh.get("extras", {})
    names = extras.get("targetNames", []) if isinstance(extras, dict) else []
    if "targets" not in mesh["primitives"][0] and not names and "weights" not in mesh:
        return
    keys = obj.data.shape_keys
    weights = mesh.get("weights", [])
    if (not keys or not keys.use_relative or not isinstance(targets, list)
            or not isinstance(names, list) or not names
            or any(not isinstance(name, str) or not name for name in names)
            or len(names) != len(targets) or len(set(names)) != len(names)
            or set(names) != {key.name for key in keys.key_blocks[1:]}
            or ("weights" in mesh and (not isinstance(weights, list) or len(weights) != len(names)))):
        raise ValueError(f"Rebind the named relative shape keys on {obj.name}")

    position = channels["POSITION"].astype(np.float32)
    for name, target in zip(names, targets):
        key = keys.key_blocks[name]
        if (not isinstance(target, dict) or key.vertex_group or not key.relative_key
                or key.relative_key == key or len(key.data) != len(position)
                or set(target) not in ({"POSITION"}, {"POSITION", "NORMAL"})):
            raise ValueError(f"Unsupported shape key or target on {obj.name} / {name}")
        bound = {k: _read_morph(doc, buffers, i, len(position), used) for k, i in target.items()}
        delta = bound["POSITION"]
        live = _key_positions(key)
        reference = position if key.relative_key == keys.reference_key else _key_positions(key.relative_key)
        if not np.isfinite(live).all() or not np.isfinite(reference).all():
            raise ValueError(f"Non-finite shape key on {obj.name} / {name}")
        # A float32 endpoint can lose bits of a small displacement. Keep every
        # untouched component, including its precise original delta and sign.
        edited = live - reference
        change = (live != reference + delta) & (edited != delta)
        if not change.any():
            continue
        before = position + delta
        delta[change] = edited[change]
        _write_morph(doc, buffers, target["POSITION"], delta, bounds=True)
        if "NORMAL" in target:
            _deformed_normals(
                channels["indices"].reshape(-1, 3), position, before, position + delta,
                channels["NORMAL"], bound["NORMAL"],
            )
            _write_morph(doc, buffers, target["NORMAL"], bound["NORMAL"])


def skin_channels(doc, obj, skin):
    """Write the painted joint groups in skin order, ignoring selection groups."""
    bones = [doc["nodes"][i]["name"] for i in skin["joints"]]
    rig = obj.find_armature()
    if not rig or set(bones) != set(rig.data.bones.keys()):
        raise ValueError(f"Rebind the armature for {obj.name}")
    groups = {g.index: bones.index(g.name) for g in obj.vertex_groups if g.name in bones}
    vertices = obj.data.vertices
    joints = np.zeros((len(vertices), 4), np.uint16)
    weights = np.zeros((len(vertices), 4), np.float32)
    for vertex in vertices:
        influence = sorted((groups[g.group], g.weight) for g in vertex.groups
                           if g.group in groups and g.weight != 0.)
        if not 1 <= len(influence) <= 4:
            raise ValueError(f"{obj.name} vertex {vertex.index} needs one to four weights")
        joints[vertex.index, :len(influence)], weights[vertex.index, :len(influence)] = zip(*influence)
    if (weights < 0.).any() or not np.allclose(weights.sum(axis=1), 1., atol=1e-5, rtol=0.):
        raise ValueError(f"Normalize the joint weights on {obj.name}")
    return {"JOINTS_0": joints, "WEIGHTS_0": weights}


def encode(doc, buffers, obj, primitive, skin=None):
    channels = dict(mesh_channels(obj))
    expected = set(primitive["attributes"]) - {"JOINTS_0", "WEIGHTS_0"}
    if skin is not None:
        channels.update(skin_channels(doc, obj, skin))
        expected = set(primitive["attributes"])
    if channels.keys() != expected | {"indices"}:
        raise ValueError(f"Changed vertex layers on {obj.name}")
    for name, values in channels.items():
        slot = primitive if name == "indices" else primitive["attributes"]
        info = doc["accessors"][slot[name]]
        if len(values) != info["count"] or not np.isfinite(values).all():
            raise ValueError(f"Invalid {name} in {obj.name}")
        if info["type"] == "VEC3":
            values = values[:, :3]
        dtype = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[info["componentType"]]
        if info.get("normalized"):
            values = np.rint(values.clip(0., 1.) * np.iinfo(dtype).max)
        values = values.astype(dtype)
        payload = values.tobytes()
        index = info["bufferView"]
        if index in buffers and buffers[index] != payload:
            # Some mirrored parts share one stream until edited independently.
            slot[name] = len(doc["accessors"])
            index = len(doc["bufferViews"])
            info = dict(info, bufferView=index)
            doc["accessors"].append(info)
            doc["bufferViews"].append({"buffer": 0})
        buffers[index] = payload
        if "min" in info:
            info["min"] = values.min(axis=0).tolist()
            info["max"] = values.max(axis=0).tolist()
    return channels


def _reserved_views(doc):
    # A resized target must never overwrite a skin, animation or shared mesh channel.
    reserved = set()
    for mesh in doc["meshes"]:
        for primitive in mesh["primitives"]:
            reserved.update(primitive["attributes"].values())
            reserved.add(primitive["indices"])
    for skin in doc.get("skins", ()):
        if "inverseBindMatrices" in skin:
            reserved.add(skin["inverseBindMatrices"])
    for animation in doc.get("animations", ()):
        for sampler in animation["samplers"]:
            reserved.update((sampler["input"], sampler["output"]))
    used = {doc["accessors"][i]["bufferView"] for i in reserved if "bufferView" in doc["accessors"][i]}
    used.update(image["bufferView"] for image in doc.get("images", ()))
    return used


def build(scene, relative, doc, bindings):
    # Shape edits can resize sparse views. Keep the source layout reusable.
    doc = deepcopy(doc)
    for model_scene in doc.get("scenes", ()):
        if model_scene.get("name") == "Kitt • Puffin Bay":
            model_scene["name"] = "Kitt • Nooken"
    used = _reserved_views(doc)
    buffers = {int(k): zlib.decompress(base64.b64decode(v)) for k, v in bindings.items()}
    if "tripo_textures" in scene:
        import runpy
        encode_parts = runpy.run_path(str(SOURCES / "islander.py"))["encode_parts"]
        encode_parts(scene, relative, doc, buffers, _write_morph)
        return pack(doc, buffers)
    meshes = [o for o in scene.objects if o.get("landside_file") == relative]
    parts = {o["landside_node"]: o for o in meshes}
    if len(parts) != len(meshes) or parts.keys() != {n["name"] for n in doc["nodes"] if "mesh" in n}:
        raise ValueError(f"Missing or duplicate parts for {relative}")
    for node in doc["nodes"]:
        if "mesh" in node:
            obj = parts[node["name"]]
            mesh = doc["meshes"][node["mesh"]]
            primitive, = mesh["primitives"]
            skin = doc["skins"][node["skin"]] if "skin" in node and scene.get("painted_weights") else None
            channels = encode(doc, buffers, obj, primitive, skin)
            _encode_shapes(doc, buffers, obj, mesh, channels, used)
    for image in doc.get("images", ()):
        buffers[image["bufferView"]] = bpy.data.images[image["name"]].packed_file.data
    return pack(doc, buffers)


def pack(doc, buffers):
    blob = bytearray()
    for i, view in enumerate(doc["bufferViews"]):
        view.update(byteOffset=len(blob), byteLength=len(buffers[i]))
        blob.extend(buffers[i])
        blob.extend(bytes(-len(blob) % 4))
    doc["buffers"][0]["byteLength"] = len(blob)
    header = json.dumps(doc, separators=(",", ":")).encode()
    header += b" " * (-len(header) % 4)
    return (struct.pack("<4sIII4s", b"glTF", 2, 28 + len(header) + len(blob), len(header), b"JSON")
            + header + struct.pack("<I4s", len(blob), b"BIN\0") + blob)


def paint():
    """Bake the portrait patch. The two iris scenes remain packed painting references."""
    scene = bpy.data.scenes["Portrait"]
    bpy.context.window.scene = scene
    obj, = scene.objects
    target = obj.active_material.node_tree.nodes.active
    target.image = bpy.data.images["Original portrait"].copy()
    layer = scene.view_layers[0]
    layer.objects.active = obj
    obj.select_set(True, view_layer=layer)
    bpy.ops.object.bake(type="EMIT", margin=0, margin_type="EXTEND", use_clear=False)
    with tempfile.TemporaryDirectory() as tmp:
        image = Path(tmp) / "courier_face.png"
        target.image.save_render(str(image), scene=scene)
        yield "game/world/people/courier_face.png", image.read_bytes()


def export(path):
    bpy.ops.wm.open_mainfile(filepath=str(path), load_ui=False, use_scripts=False)
    if path.stem == "Bramble":
        # Preserve the three Tripo takes alongside the fitted skin and both UV sets.
        with tempfile.TemporaryDirectory() as tmp:
            model = Path(tmp) / "bramble.glb"
            bpy.ops.export_scene.gltf(filepath=str(model), export_format="GLB",
                                      export_animation_mode="ACTIONS", export_frame_range=False,
                                      export_morph=True, export_cameras=False, export_lights=False,
                                      export_image_format="AUTO", export_influence_nb=4)
            yield "game/world/people/bramble.glb", model.read_bytes()
        return
    if path.stem == "Gaze":
        yield from paint()
        return
    scene = bpy.context.scene
    for role, image in scene.get("tripo_textures", {}).items():
        packed = bpy.data.images[image]
        yield f"game/world/people/kitt_{role}{Path(packed.filepath).suffix}", packed.packed_file.data
    for relative, (doc, bindings) in json.loads(zlib.decompress(scene["landside_bindings"])).items():
        destination = "tests/game/fixtures/messenger_art/messenger.glb" if path.stem == "messenger" else relative
        yield destination, build(scene, relative, doc, bindings)


def main(args):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--out", type=Path, default=PROJECT)
    parser.add_argument("names", nargs="*", help="Blend filenames without the extension")
    options = parser.parse_args(args)
    root = options.out.resolve()
    unknown = set(options.names).difference(MASTERS)
    if unknown:
        parser.error(f"Unknown masters {sorted(unknown)}")
    stale = []
    for name in options.names or MASTERS:
        for relative, data in export(SOURCES / f"{name}.blend"):
            file = (root / relative).resolve()
            if not file.is_relative_to(root) or file.suffix not in (".glb", ".png", ".jpg"):
                raise ValueError(f"Unexpected destination {relative}")
            if file.is_file() and file.read_bytes() == data:
                print(f"OK {relative}")
            elif options.check:
                stale.append(relative)
            else:
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_bytes(data)
                print(f"Updated {relative}")
    if stale:
        raise RuntimeError(f"Stale character assets {stale}")


if __name__ == "__main__":
    main(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
