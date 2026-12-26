"""Export the Landside character masters with Blender 5.2. Run from the project root."""
import argparse
import base64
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
    "Kitt", "Gaze", "axolotl", "fox", "otter", "owl", "puffin", "rabbit", "red_panda",
    "ant", "cricket", "fritillary", "hoverfly", "ladybird", "sanderling", "harbor-robot", "messenger",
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
    xyz = read_array(mesh.vertices, "co", 3)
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
    if "Color" in mesh.color_attributes:
        yield "COLOR_0", read_array(mesh.color_attributes["Color"].data, "color", 4)


def encode(doc, buffers, obj, primitive):
    channels = dict(mesh_channels(obj))
    expected = set(primitive["attributes"]) - {"JOINTS_0", "WEIGHTS_0"}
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


def build(scene, relative, doc, bindings):
    # Only the rig, animation and shape-key data come from the binding.
    buffers = {int(k): zlib.decompress(base64.b64decode(v)) for k, v in bindings.items()}
    meshes = [o for o in scene.objects if o.get("landside_file") == relative]
    parts = {o["landside_node"]: o for o in meshes}
    if len(parts) != len(meshes) or parts.keys() != {n["name"] for n in doc["nodes"] if "mesh" in n}:
        raise ValueError(f"Missing or duplicate parts for {relative}")
    for node in doc["nodes"]:
        if "mesh" in node:
            primitive, = doc["meshes"][node["mesh"]]["primitives"]
            encode(doc, buffers, parts[node["name"]], primitive)
    for image in doc.get("images", ()):
        buffers[image["bufferView"]] = bpy.data.images[image["name"]].packed_file.data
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
    """Bake the two iris maps and the inner eyelid paint from the packed studio sources."""
    for scene in bpy.data.scenes:
        bpy.context.window.scene = scene
        obj, = scene.objects
        target = obj.active_material.node_tree.nodes.active
        portrait = scene.name == "Portrait"
        if portrait:
            target.image = bpy.data.images["Original portrait"].copy()
        else:
            target.image = bpy.data.images.new("Gaze", width=256, height=256, alpha=False)
        layer = scene.view_layers[0]
        layer.objects.active = obj
        obj.select_set(True, view_layer=layer)
        bpy.ops.object.bake(type="EMIT", margin=0 if portrait else 128, margin_type="EXTEND",
                            use_clear=not portrait)
        name = "courier_face.png" if portrait else f"courier_{scene.name.split()[1]}.jpg"
        with tempfile.TemporaryDirectory() as tmp:
            image = Path(tmp) / name
            target.image.save_render(str(image), scene=scene)
            yield "game/world/people/" + name, image.read_bytes()


def export(path):
    bpy.ops.wm.open_mainfile(filepath=str(path), load_ui=False, use_scripts=False)
    if path.stem == "Gaze":
        yield from paint()
        return
    scene = bpy.context.scene
    for relative, (doc, bindings) in json.loads(zlib.decompress(scene["landside_bindings"])).items():
        yield relative, build(scene, relative, doc, bindings)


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
            if not file.is_relative_to(root) or file.suffix not in (".glb", ".jpg", ".png"):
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
