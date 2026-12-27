"""Export the editable garden, interior and pattern meshes, or verify them with --check."""

import argparse
import json
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory

import bpy
import numpy as np


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def array(items, field, width=1, dtype="<f4"):
    values = np.empty(len(items) * width, dtype=dtype)
    items.foreach_get(field, values)
    return values.reshape(-1, width) if width > 1 else values


def y_up(items, field):
    values = array(items, field, 3)
    values[:, 1] *= -1
    return values[:, [0, 2, 1]].copy()


def mesh_data(name):
    bpy.ops.wm.open_mainfile(filepath=str(HERE / f"{name}.blend"), load_ui=False, use_scripts=False)
    obj, = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    mesh = obj.data
    if obj.name != name or not obj.matrix_world.is_identity or obj.modifiers or mesh.shape_keys:
        raise ValueError(f"{name} needs its original object name and all transforms and modifiers applied")
    if len(mesh.materials) != 1 or mesh.materials[0].name != "BayPigment":
        raise ValueError(f"{name} needs one BayPigment material")
    if len(mesh.loops) != len(mesh.polygons) * 3:
        raise ValueError(f"Triangulate {name} before export")

    indices = array(mesh.loops, "vertex_index", dtype="<u4")
    faces = indices.reshape(-1, 3)
    positions = y_up(mesh.vertices, "co")
    if not len(faces) or len(np.unique(indices)) != len(positions) or not np.isfinite(positions).all():
        raise ValueError(f"{name} has missing faces, loose vertices or invalid coordinates")
    corners = y_up(mesh.corner_normals, "vector")
    normals = np.empty_like(positions)
    normals[indices] = corners
    if not np.allclose(normals[indices], corners, atol=3e-4, rtol=0):
        raise ValueError(f"Split {name} vertices at sharp shading seams")
    a, b, c = positions[faces.T]
    geometric = np.cross(b - a, c - a)
    if not np.all((geometric * normals[faces].mean(1)).sum(1) > 0):
        raise ValueError(f"Check {name} for degenerate faces or inverted normals")

    # The studio tint and Blender's flipped UV layer are preview data.
    colors = array(mesh.color_attributes["COLOR_0"].data, "color", 4)
    finish = array(mesh.attributes["Finish"].data, "value", dtype="<i4")
    motion = array(mesh.attributes["Motion"].data, "value")
    if any(len(values) != len(positions) for values in (colors, finish, motion)):
        raise ValueError(f"{name} needs per-vertex paint, finish and motion")
    if not np.isfinite(motion).all() or not np.isfinite(colors).all():
        raise ValueError(f"Check {name} paint and motion values")
    if finish.min() < 0 or finish.max() > 31 or np.ptp(finish[faces], axis=1).any():
        raise ValueError(f"Give each {name} triangle one finish in 0..31")
    uv = np.column_stack((finish / 32, motion)).astype("<f4")
    rgba = np.rint(np.clip(colors, 0, 1) * 255).astype("u1")
    return positions, normals, rgba, uv, indices


def glb(name):
    # One indexed surface, linear normalized byte colors and exact float motion keys.
    blob = bytearray()
    views, accessors = [], []
    formats = [(5126, "VEC3"), (5126, "VEC3"), (5121, "VEC4"), (5126, "VEC2"), (5125, "SCALAR")]
    for i, (data, (component, kind)) in enumerate(zip(mesh_data(name), formats, strict=True)):
        views.append(dict(buffer=0, byteOffset=len(blob), byteLength=data.nbytes,
                          target=34963 if kind == "SCALAR" else 34962))
        accessor = dict(bufferView=i, componentType=component, count=len(data), type=kind)
        if i == 0:
            accessor.update(min=data.min(0).tolist(), max=data.max(0).tolist())
        if component == 5121:
            accessor["normalized"] = True
        accessors.append(accessor)
        blob.extend(data.tobytes())
    attributes = dict(POSITION=0, NORMAL=1, COLOR_0=2, TEXCOORD_0=3)
    surface = dict(attributes=attributes, indices=4, material=0)
    pbr = dict(metallicFactor=0.0, roughnessFactor=0.77)
    document = dict(
        asset=dict(version="2.0", generator="Nooken / Blender 5.2.3"),
        scene=0, scenes=[dict(nodes=[0])], nodes=[dict(mesh=0, name=name)],
        meshes=[dict(name=name, primitives=[surface])],
        materials=[dict(name="BayPigment", pbrMetallicRoughness=pbr)],
        buffers=[dict(byteLength=len(blob))], bufferViews=views, accessors=accessors,
    )
    data = json.dumps(document, separators=(",", ":")).encode()
    data += b" " * (-len(data) % 4)
    header = struct.pack("<4sIII4s", b"glTF", 2, 28 + len(data) + len(blob), len(data), b"JSON")
    return header + data + struct.pack("<I4s", len(blob), b"BIN\0") + blob


def panel_glb():
    # These use true print UVs instead of BayPigment finish and motion keys.
    bpy.ops.wm.open_mainfile(filepath=str(HERE / "panels.blend"), load_ui=False, use_scripts=False)
    for obj in bpy.context.scene.objects:
        obj.select_set(False)
    for name, width in (("crest_rug", 1.64), ("garden_flag", .864), ("studio_sign", .84)):
        obj = bpy.context.scene.objects[name]
        mesh = obj.data
        if obj.parent or obj.modifiers or not obj.matrix_world.to_3x3().is_identity:
            raise ValueError(f"Apply {name} panel rotation, scale and modifiers")
        if len(mesh.loops) != 3 * len(mesh.polygons) or mesh.uv_layers.keys() != ["Print"]:
            raise ValueError(f"Keep {name} triangulated with a single Print UV layer")
        positions = y_up(mesh.vertices, "co")
        axes = positions[:, [0, 2]] if name == "crest_rug" else positions[:, [0, 1]] * [1, -1]
        expected = .5 + axes / width
        indices = array(mesh.loops, "vertex_index", dtype="<u4")
        uv = array(mesh.uv_layers["Print"].uv, "vector", 2)
        uv[:, 1] = 1 - uv[:, 1]
        if not np.allclose(uv, expected[indices], atol=1e-6, rtol=0):
            raise ValueError(f"Align {name} UVs to its {width} m print field")
        paint = mesh.color_attributes.active_color
        if not paint or paint.name != "COLOR_0" or paint.domain != "POINT":
            raise ValueError(f"Check {name} panel paint")
        obj.select_set(True)
    with TemporaryDirectory() as folder:
        path = Path(folder) / "panels.glb"
        bpy.ops.export_scene.gltf(
            filepath=str(path), export_format="GLB", use_selection=True,
            export_materials="NONE", export_vertex_color="ACTIVE",
            export_active_vertex_color_when_no_material=True,
            export_animations=False, export_skins=False,
        )
        return path.read_bytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Compare bytes without writing files")
    parser.add_argument("names", nargs="*", help="Asset IDs, defaults to all three collections")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    outputs = {}
    for family in ("garden", "interiors", "patterns"):
        catalog = ROOT / "scripts" / family / "catalog.json"
        for name in json.loads(catalog.read_text(encoding="utf-8")):
            outputs[name] = ROOT / "game/features" / family / f"{name}.glb"
    outputs["panels"] = ROOT / "game/features/patterns/panels.glb"
    outputs["bramble_stool"] = ROOT / "game/features/interiors/bramble_stool.glb"
    unknown = set(args.names) - outputs.keys()
    if unknown:
        raise ValueError(f"Unknown asset IDs {sorted(unknown)}")
    selected = args.names or sorted(outputs)
    stale = []
    for name in selected:
        data = panel_glb() if name == "panels" else glb(name)
        path = outputs[name]
        if path.exists() and path.read_bytes() == data:
            continue
        if args.check:
            stale.append(name)
        else:
            path.write_bytes(data)
            print("Wrote", path.relative_to(ROOT))
    if stale:
        raise ValueError(f"Missing or stale GLBs {stale}")
    print("Verified" if args.check else "Exported", len(selected), "GLBs")


if __name__ == "__main__":
    main()
