"""Export Landside's wrist and head accessories with Blender 5.2."""
import argparse
import json
from pathlib import Path
import struct
import sys

import bpy
import numpy as np

SOURCES = Path(__file__).resolve().parent
GAME = SOURCES.parents[1] / "game"
MODELS = {"Visor": "visor/visor.glb", "Wristwatch": "watch/wristwatch.glb"}


def sculpture(name):
    """Merge the workshop objects into one indexed surface in the socket frame."""
    bpy.ops.wm.open_mainfile(filepath=str(SOURCES / (name + ".blend")), load_ui=False, use_scripts=False)
    rows = []
    for obj in sorted(bpy.context.scene.objects, key=lambda item: item.name):
        if obj.type != "MESH":
            continue
        mesh = obj.data
        if len(mesh.materials) != 6:
            raise ValueError(f"Keep the six finish slots on {obj.name}")
        mesh.calc_loop_triangles()
        uv = mesh.uv_layers["Surface"].data
        atlas = mesh.uv_layers["Workshop"].data
        patina = mesh.attributes["Patina"].data
        transform = obj.matrix_world
        normal_matrix = transform.to_3x3().inverted().transposed()
        for tri in mesh.loop_triangles:
            a, b, c = (atlas[k].uv for k in tri.loops)
            if not (b - a).cross(c - a) > 1e-10:
                raise ValueError(f"Collapsed or reversed Workshop UVs on {obj.name}")
            for k in tri.loops:
                j = mesh.loops[k].vertex_index
                p = transform @ mesh.vertices[j].co
                n = (normal_matrix @ mesh.corner_normals[k].vector).normalized()
                u, v = uv[k].uv
                rows.append((p.x, p.z, -p.y, n.x, n.z, -n.y, u, 1 - v, tri.material_index, patina[j].value))
    data, order = np.unique(np.array(rows, dtype="<f4"), axis=0, return_inverse=True)
    faces = order.reshape(-1, 3)
    if len(data) >= 65536 or not np.isfinite(data).all() or set(data[:, 8]) != set(range(6)):
        raise ValueError(f"{name} must have finite data, 16-bit indices and all six finishes")
    # Each UV or finish seam can split an exported vertex. Match edges
    # by geometric position to verify the closed shells and their winding.
    _, welded = np.unique(data[:, :3], axis=0, return_inverse=True)
    tri = welded.ravel()[faces]
    edges = np.vstack((tri[:, (0, 1)], tri[:, (1, 2)], tri[:, (2, 0)]))
    ordered, count = np.unique(edges, axis=0, return_counts=True)
    if np.any(count != 1) or not np.array_equal(ordered, np.unique(edges[:, ::-1], axis=0)):
        raise ValueError(f"Open or non-manifold edges in {name}")
    a, b, c = data[faces, 6:8].transpose(1, 0, 2).astype(float)
    ab, ac = b - a, c - a
    if np.any(np.abs(ab[:, 0] * ac[:, 1] - ab[:, 1] * ac[:, 0]) < 1e-10):
        raise ValueError(f"Collapsed UV triangle in {name}")
    a, b, c = data[faces, :3].transpose(1, 0, 2).astype(float)
    planes = np.cross(b - a, c - a)
    if np.any(np.einsum("ij,ikj->ik", planes, data[faces, 3:6]) <= 0):
        raise ValueError(f"Check {name} for collapsed triangles or reversed corner normals")
    print(f"{name} has {len(faces)} triangles and {len(data)} exported vertices")
    return data, faces.astype("<u2")


def glb(name):
    data, indices = sculpture(name)
    blob = bytearray()
    views, accessors = [], []

    def write(values, kind="VEC3", bounds=False):
        views.append(dict(buffer=0, byteOffset=len(blob), byteLength=values.nbytes))
        scalar = 5123 if kind == "SCALAR" else 5126
        slot = dict(bufferView=len(views) - 1, componentType=scalar, count=len(values), type=kind)
        if bounds:
            slot.update(min=values.min(0).tolist(), max=values.max(0).tolist())
        accessors.append(slot)
        blob.extend(values.tobytes())
        blob.extend(bytes(-len(blob) % 4))
        return len(accessors) - 1

    channels = dict(POSITION=write(data[:, :3], bounds=True), NORMAL=write(data[:, 3:6]),
                    TEXCOORD_0=write(data[:, 6:8], "VEC2"), TEXCOORD_1=write(data[:, 8:], "VEC2"))
    primitive = dict(attributes=channels, indices=write(indices.ravel(), "SCALAR"))
    doc = dict(asset=dict(version="2.0", generator="Landside / Blender 5.2"),
               scene=0, scenes=[dict(nodes=[0])], nodes=[dict(name=name, mesh=0)],
               meshes=[dict(name=name, primitives=[primitive])], accessors=accessors,
               bufferViews=views, buffers=[dict(byteLength=len(blob))])
    header = json.dumps(doc, separators=(",", ":")).encode()
    header += b" " * (-len(header) % 4)
    return (struct.pack("<4sIII4s", b"glTF", 2, 28 + len(header) + len(blob), len(header), b"JSON")
            + header + struct.pack("<I4s", len(blob), b"BIN\0") + blob)


def main(args):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--out", type=Path, default=GAME / "plugins/bundled")
    opts = parser.parse_args(args)
    for name, destination in MODELS.items():
        payload = glb(name)
        path = opts.out / destination
        if path.is_file() and payload == path.read_bytes():
            print(f"OK {destination}")
        elif opts.check:
            raise RuntimeError(f"Stale accessory {destination}")
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(payload)
            print(f"Updated {destination}")


if __name__ == "__main__":
    main(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
