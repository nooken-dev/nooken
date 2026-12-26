"""Pack the Blender props in assets/studio/ for Landside's palette shaders.

Run with Blender 5.2 in background mode. Pass stems after -- to export a subset.
The finish codes are data. Preserve corner splits, linear light, pivots, and UV
values outside 0..1 without emitting the guide colours or an extra UV channel.
"""

import json
from pathlib import Path
import struct
import sys

import bpy
import numpy as np


ROOT = Path(__file__).resolve().parents[2]
STUDIO = ROOT / "assets" / "studio"


def read(data, field, width, dtype=np.float32):
    values = np.empty(len(data) * width, dtype=dtype)
    data.foreach_get(field, values)
    return values.reshape(-1, width)


def y_up(points):
    return points[:, [0, 2, 1]] * np.array([1, 1, -1], dtype=np.float32)


def geometry(mesh):
    mesh.calc_loop_triangles()
    triangles = mesh.loop_triangles
    loops = read(triangles, "loops", 3, np.int32)
    # Only faces completely buried inside the same rigid assembly are marked.
    # Keep those faces in the source so a part can be moved or cut open later.
    interior = mesh.attributes.get("Interior")
    if interior:
        hidden = read(interior.data, "value", 1, np.bool_).ravel()
        polygons = read(triangles, "polygon_index", 1, np.int32).ravel()
        loops = loops[~hidden[polygons]]
    corners = loops.ravel()
    vertex_ids = read(mesh.loops, "vertex_index", 1, np.int32).ravel()
    positions = y_up(read(mesh.vertices, "co", 3))[vertex_ids[corners]]
    normals = y_up(read(mesh.corner_normals, "vector", 3))[corners]
    uv = read(mesh.uv_layers["Finish and movement"].data, "uv", 2)[corners]
    uv[:, 1] = 1 - uv[:, 1]
    paint = read(mesh.color_attributes["Underpaint"].data, "color", 4)[corners]
    values = np.column_stack((positions, normals, uv, paint))
    if not len(values) or not np.isfinite(values).all():
        raise ValueError(f"Empty or non-finite mesh {mesh.name}")
    if np.max(np.abs(np.linalg.norm(normals, axis=1) - 1)) > .001:
        raise ValueError(f"Invalid corner normals on {mesh.name}")

    # Keep the first-use order. A point shared across two different finishes or
    # hard normals must expand to separate render vertices in the index buffer.
    _, first, inverse = np.unique(values, axis=0, return_index=True, return_inverse=True)
    order = np.argsort(first)
    rows = first[order]
    remap = np.empty(len(rows), dtype=np.uint16 if len(rows) < 65536 else np.uint32)
    remap[order] = np.arange(len(rows))
    colors = np.rint(np.clip(paint[rows], 0, 1) * 255).astype(np.uint8)
    return positions[rows], normals[rows], uv[rows], colors, remap[inverse.ravel()]


class Model:
    def __init__(self, shader):
        self.data = bytearray()
        self.views = []
        self.accessors = []
        self.meshes = []
        self.nodes = []
        self.glaze = shader == "Glaze"
        self.material = {
            "name": shader,
            "pbrMetallicRoughness": {
                "metallicFactor": 0,
                "roughnessFactor": .5 if self.glaze else .77,
            },
        }
        if self.glaze:
            self.material["doubleSided"] = True

    def add(self, values, *, bounds=False):
        self.data.extend(b"\0" * (-len(self.data) % 4))
        index = values.ndim == 1
        accessor = {
            "bufferView": len(self.views),
            "componentType": {"uint8": 5121, "uint16": 5123, "uint32": 5125,
                              "float32": 5126}[values.dtype.name],
            "count": len(values),
            "type": "SCALAR" if index else f"VEC{values.shape[1]}",
        }
        if bounds:
            accessor["min"] = values.min(axis=0).tolist()
            accessor["max"] = values.max(axis=0).tolist()
        if values.dtype == np.uint8:
            accessor["normalized"] = True
        self.views.append({
            "buffer": 0, "byteOffset": len(self.data), "byteLength": values.nbytes,
            "target": 34963 if index else 34962,
        })
        self.accessors.append(accessor)
        self.data.extend(values.tobytes())
        return len(self.accessors) - 1

    def part(self, obj):
        if obj.parent or not np.allclose(np.array(obj.matrix_world)[:3, :3], np.eye(3)):
            raise ValueError(f"Apply scale and rotation and keep {obj.name} unparented")
        position, normal, uv, color, indices = geometry(obj.data)
        primitive = {
            "attributes": {
                "POSITION": self.add(position, bounds=True),
                "NORMAL": self.add(normal),
                "TEXCOORD_0": self.add(uv),
                "COLOR_0": self.add(color),
            },
            "indices": self.add(indices),
            "material": 0,
        }
        node = {"mesh": len(self.meshes), "name": obj.name}
        origin = y_up(np.array([obj.location], dtype=np.float32))[0]
        if origin.any():
            node["translation"] = origin.tolist()
        self.nodes.append(node)
        self.meshes.append({"name": obj.name + ("Mesh" if self.glaze else ""),
                            "primitives": [primitive]})

    def encode(self):
        doc = {
            "asset": {"version": "2.0", "generator": "Blender / Landside studio"},
            "scene": 0, "scenes": [{"nodes": list(range(len(self.nodes)))}],
            "nodes": self.nodes, "meshes": self.meshes, "materials": [self.material],
            "accessors": self.accessors, "bufferViews": self.views,
            "buffers": [{"byteLength": len(self.data)}],
        }
        blob = json.dumps(doc, separators=(",", ":"), allow_nan=False).encode()
        blob += b" " * (-len(blob) % 4)
        self.data.extend(b"\0" * (-len(self.data) % 4))
        size = 28 + len(blob) + len(self.data)
        return (struct.pack("<4sIII4s", b"glTF", 2, size, len(blob), b"JSON") + blob
                + struct.pack("<I4s", len(self.data), b"BIN\0") + self.data)


def export(source, check):
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    output = (ROOT / scene["Runtime model"]).resolve()
    if not output.is_relative_to(ROOT / "game") or output.suffix != ".glb":
        raise ValueError(f"Unexpected output for {source.name}")
    model = Model(scene["Material"])
    parts = [obj for obj in scene.objects if obj.type == "MESH" and "GLTF part" in obj]
    if not parts or len({obj["GLTF part"] for obj in parts}) != len(parts):
        raise ValueError(f"Missing or duplicate GLTF part numbers in {source.name}")
    for obj in sorted(parts, key=lambda ob: ob["GLTF part"]):
        model.part(obj)
    packed = model.encode()
    if check:
        if not output.exists() or output.read_bytes() != packed:
            raise ValueError(f"Stale model {output}")
    else:
        output.write_bytes(packed)
    print(output.relative_to(ROOT), len(parts), "parts", len(packed), "bytes")


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    check = "--check" in args
    names = set(args) - {"--check"}
    scenes = {p.stem: p for p in STUDIO.glob("*.blend")}
    for name in sorted(names or scenes):
        export(scenes[name], check)
