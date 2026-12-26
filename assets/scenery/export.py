"""Export the edited scenery masters with the single-surface layout used by Godot."""

import argparse
import json
from pathlib import Path
import struct
import sys

import bpy
import numpy as np
from mathutils import Matrix


SOURCE = Path(__file__).resolve().parent
OUTPUT = SOURCE.parents[1] / "game" / "world" / "scenery"


def read(items, field, width, dtype="<f4"):
    values = np.empty((len(items), width), dtype=dtype)
    items.foreach_get(field, values.ravel())
    return values


def game_axes(values):
    # Blender +Z up, -Y front becomes game +Y up, +Z front.
    return np.column_stack((values[:, 0], values[:, 2], -values[:, 1]))


def channels(source):
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    obj, = [item for item in bpy.context.scene.objects if item.type == "MESH"]
    mesh = obj.data
    if obj.matrix_world != Matrix.Identity(4) or obj.modifiers or mesh.shape_keys:
        raise ValueError(f"{source.name} needs applied transforms and final mesh geometry")
    if not 0 < len(mesh.vertices) <= 65535 or len(mesh.loops) != 3 * len(mesh.polygons):
        raise ValueError(f"{source.name} needs triangles with 16-bit indices")

    def points(name):
        attr = mesh.attributes[name]
        if attr.domain != "POINT":
            raise ValueError(f"{source.name} needs a point attribute for {name}")
        return attr.data

    positions = game_axes(read(mesh.vertices, "co", 3))
    indices = read(mesh.loops, "vertex_index", 1, "<i4").ravel()
    if len(np.unique(indices)) != len(positions):
        raise ValueError(f"{source.name} contains unused vertices")
    # Blender's native split normals are quantized. Retain the full-precision paint pass.
    if "Paint normal" in mesh.attributes:
        normals = game_axes(read(points("Paint normal"), "vector", 3))
    else:
        normals = game_axes(read(mesh.vertices, "normal", 3))
    colors = read(points("COLOR_0"), "color", 4)
    if source.stem == "waterline":
        corners = read(mesh.uv_layers["TEXCOORD_0"].data, "uv", 2)
        uv = np.empty((len(positions), 2), dtype="<f4")
        uv[indices] = corners
        if not np.array_equal(uv[indices], corners):
            raise ValueError("Split vertices at the waterline UV seams")
        uv[:, 1] = 1 - uv[:, 1]
    else:
        pigment = read(points("Pigment"), "value", 1)
        flex = read(points("Flex"), "value", 1)
        uv = np.column_stack((pigment / 32, flex))
    if not all(np.isfinite(a).all() for a in (positions, normals, colors, uv)):
        raise ValueError(f"{source.name} contains invalid attribute values")
    if not np.allclose(np.linalg.norm(normals, axis=1), 1, atol=1e-4):
        raise ValueError(f"{source.name} needs unit-length paint normals")
    colors = np.rint(colors.clip(0, 1) * 255).astype("u1")
    return positions, normals, colors, uv, indices.astype("<u2")


def pack_glb(name, positions, normals, colors, uv, indices):
    # Keep the authored vertex order, omitting pigment for unpainted water surfaces.
    blob = bytearray()
    views, accessors = [], []
    attributes = {}
    layout = [("POSITION", positions, 5126, "VEC3"), ("NORMAL", normals, 5126, "VEC3")]
    if colors is not None:
        layout.append(("COLOR_0", colors, 5121, "VEC4"))
    layout.extend([("TEXCOORD_0", uv, 5126, "VEC2"), (None, indices, 5123, "SCALAR")])
    for semantic, array, component, kind in layout:
        if semantic:
            attributes[semantic] = len(accessors)
        views.append(dict(buffer=0, byteOffset=len(blob), byteLength=array.nbytes,
                          target=34963 if kind == "SCALAR" else 34962))
        accessor = dict(bufferView=len(accessors), componentType=component, count=len(array), type=kind)
        if not accessors:
            accessor.update(min=array.min(axis=0).tolist(), max=array.max(axis=0).tolist())
        if component == 5121:
            accessor["normalized"] = True
        accessors.append(accessor)
        blob.extend(array.tobytes())
        blob.extend(b"\0" * (-len(blob) % 4))

    primitive = dict(attributes=attributes, indices=len(attributes), material=0)
    document = dict(
        asset=dict(version="2.0", generator="Puffin Bay / Blender 5.2"),
        scene=0, scenes=[dict(nodes=[0])], nodes=[dict(mesh=0, name=name)],
        meshes=[dict(name=name, primitives=[primitive])],
        materials=[dict(name="BayPigment", pbrMetallicRoughness=dict(metallicFactor=0.0, roughnessFactor=0.77))],
        buffers=[dict(byteLength=len(blob))], bufferViews=views, accessors=accessors,
    )
    header = json.dumps(document, separators=(",", ":")).encode("utf-8")
    header += b" " * (-len(header) % 4)
    size = 28 + len(header) + len(blob)
    return (struct.pack("<4sIII4s", b"glTF", 2, size, len(header), b"JSON") + header
            + struct.pack("<I4s", len(blob), b"BIN\0") + blob)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Compare bytes without writing files")
    parser.add_argument("models", nargs="*", help="Optional model names such as house shop")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    sources = {path.stem: path for path in SOURCE.glob("*.blend")}
    if not sources:
        raise FileNotFoundError(f"No scenery masters found in {SOURCE}")
    selected = set(args.models) or sources.keys()
    if unknown := selected - sources.keys():
        raise ValueError(f"Missing scenery masters {sorted(unknown)}")
    if args.check and not args.models:
        if extra := {path.stem for path in OUTPUT.glob("*.glb")} - sources.keys():
            raise ValueError(f"Missing scenery masters {sorted(extra)}")
    changed = []
    for name in sorted(selected):
        data = pack_glb(name, *channels(sources[name]))
        target = OUTPUT / f"{name}.glb"
        if not target.exists() or data != target.read_bytes():
            changed.append(name)
            if not args.check:
                target.write_bytes(data)
    if args.check and changed:
        raise ValueError(f"Missing or stale scenery GLBs {changed}")
    print(f"Checked {len(selected)} scenery models, updated {len(changed)}")


if __name__ == "__main__":
    main()
