"""Write the edited region and stream meshes as single-surface GLBs in Blender 5.2."""

import argparse
import json
from pathlib import Path
import struct
import sys

import bpy
import numpy as np


ROOT = Path(__file__).resolve().parent
WORLD = ROOT.parents[1] / "game/world"


def read(collection, field, width, dtype="<f4"):
    data = np.empty(len(collection) * width, dtype=dtype)
    collection.foreach_get(field, data)
    return data.reshape(-1, width)


def y_up(vectors):
    values = vectors[:, [0, 2, 1]].copy()
    values[:, 2] *= -1
    return values


def mesh_data(source):
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    obj, = (o for o in bpy.context.scene.objects if o.type == "MESH")
    if not obj.matrix_world.is_identity or obj.modifiers or obj.data.shape_keys:
        raise ValueError(f"{source.name} needs an applied mesh at the original pivot")
    mesh = obj.data
    if not mesh.polygons or any(p.loop_total != 3 for p in mesh.polygons):
        raise ValueError(f"Triangulate {source.name} before exporting")
    vertices = y_up(read(mesh.vertices, "co", 3))
    # Blender stores custom loop normals as pairs of shorts. The point layer keeps
    # the full precision used for the smooth paint and the split shading seams.
    normal = mesh.attributes.get("BayNormal")
    normals = y_up(read(normal.data if normal else mesh.vertex_normals, "vector", 3))
    rgba = read(mesh.color_attributes["Pigment"].data, "color", 4)
    corners = read(mesh.uv_layers.active.uv, "vector", 2)
    indices = read(mesh.loops, "vertex_index", 1, "<i4").ravel().astype("<u4")
    uv = np.empty((len(vertices), 2), dtype="<f4")
    uv[indices] = corners
    if len(np.unique(indices)) != len(vertices) or not np.array_equal(uv[indices], corners):
        raise ValueError(f"Remove loose vertices and split UV seams in {source.name}")
    if len(rgba) != len(vertices) or normals.shape != vertices.shape:
        raise ValueError(f"Use point attributes for Pigment and BayNormal in {source.name}")
    if not all(np.isfinite(a).all() for a in (vertices, normals, rgba, uv)):
        raise ValueError(f"Invalid mesh values in {source.name}")
    if not np.allclose(np.linalg.norm(normals, axis=1), 1, atol=1e-5):
        raise ValueError(f"Update BayNormal to unit vectors in {source.name}")
    return vertices, normals, np.rint(rgba.clip(0, 1) * 255).astype("u1"), uv, indices


def glb(source):
    # Preserve one shared index for geometry, pigment and shader controls.
    positions, normals, colors, uv, indices = mesh_data(source)
    views, accessors, payload = [], [], bytearray()
    for data, component, kind in (
        (positions, 5126, "VEC3"),
        (normals, 5126, "VEC3"),
        (colors, 5121, "VEC4"),
        (uv, 5126, "VEC2"),
        (indices, 5125, "SCALAR"),
    ):
        views.append(dict(buffer=0, byteOffset=len(payload), byteLength=data.nbytes,
                          target=34963 if data is indices else 34962))
        accessors.append(dict(bufferView=len(accessors), componentType=component,
                              count=len(data), type=kind))
        payload.extend(data.tobytes())
    accessors[0].update(min=positions.min(0).tolist(), max=positions.max(0).tolist())
    accessors[2]["normalized"] = True
    attributes = dict(POSITION=0, NORMAL=1, COLOR_0=2, TEXCOORD_0=3)
    primitive = dict(attributes=attributes, indices=4, material=0)
    pbr = dict(metallicFactor=0.0, roughnessFactor=0.77)
    document = dict(
        asset=dict(version="2.0", generator="Landside / Blender 5.2"),
        scene=0, scenes=[dict(nodes=[0])], nodes=[dict(mesh=0, name=source.stem)],
        meshes=[dict(name=source.stem, primitives=[primitive])],
        materials=[dict(name="BayPigment", pbrMetallicRoughness=pbr)],
        buffers=[dict(byteLength=len(payload))], bufferViews=views, accessors=accessors,
    )
    header = json.dumps(document, separators=(",", ":")).encode()
    header += b" " * (-len(header) % 4)
    size = 28 + len(header) + len(payload)
    return (struct.pack("<4sIII4s", b"glTF", 2, size, len(header), b"JSON") + header
            + struct.pack("<I4s", len(payload), b"BIN\0") + payload)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare without writing")
    parser.add_argument("names", nargs="*", help="model names, default all")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    models = {}
    for folder, destination in (("landmarks", "regions"), ("streams", "streams")):
        directory = WORLD / destination
        for source in sorted((ROOT / folder).glob("*.blend")):
            if source.stem in models:
                parser.error(f"Duplicate source name: {source.stem}")
            models[source.stem] = source, directory / source.with_suffix(".glb").name
        if args.check and not args.names:
            for path in directory.glob("*.glb"):
                if not (ROOT / folder / path.with_suffix(".blend").name).is_file():
                    parser.error(f"Missing source for {path.name}")
    unknown = set(args.names) - models.keys()
    if unknown or not models:
        parser.error(f"Missing Blender sources: {sorted(unknown)}")
    results = {}
    for name in args.names or models:
        source, path = models[name]
        results[path] = glb(source)
    if args.check:
        stale = [p.name for p, data in results.items() if not p.is_file() or p.read_bytes() != data]
        if stale:
            raise SystemExit("Stale region or stream meshes: " + ", ".join(stale))
    else:
        for path, data in results.items():
            path.write_bytes(data)
    print(f"{'Checked' if args.check else 'Exported'} {len(results)} region and stream models")


if __name__ == "__main__":
    main()
