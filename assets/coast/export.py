"""Export the editable shoreline, tide and waterfall for Landside."""

import argparse
from pathlib import Path
import sys

import bpy
from mathutils import Matrix
import numpy as np


SOURCE = Path(__file__).resolve().parent
OUTPUT = SOURCE.parents[1] / "game" / "world" / "scenery" / "coast"
MODELS = ("meadow", "tide", "spring")
sys.path.insert(0, str(SOURCE.parent))
from scenery.export import game_axes, pack_glb, read


def check_bank(points, uv):
    # The lawn occupies its own UV island. The 288 stations around the other
    # island supply the terrain query table, independent of import vertex order.
    bank = uv[:, 0] > -5
    if np.any(points[~bank, 1] != 0):
        raise ValueError("Keep the build pad level at Y=0")
    x, y, z = points[bank].T
    angles = np.arctan2(z / 18.85, x / 22.65)
    stations = np.rint(angles * 288 / (2 * np.pi))
    if not np.allclose(angles, stations * (2 * np.pi / 288), atol=2e-6, rtol=0):
        raise ValueError("Move bank vertices along their existing radial lines")
    levels = np.array([0, -.016, -.064, -.136, -.236, -.281, -.312, -.411,
                       -.592, -.83, -1.26, -2.05], dtype="<f4")
    if not np.array_equal(np.unique(y), levels[::-1]):
        raise ValueError("Keep the contour heights in sync with Bay.LAND_Y")
    indices = np.searchsorted(-levels, -y)
    distances = np.full((288, len(levels)), np.nan)
    distances[stations.astype(int) % 288, indices] = np.hypot(x, z)
    if not np.all(np.diff(distances, axis=1) > 0):
        raise ValueError("Missing or reversed shore contours")


def export(name):
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE / f"{name}.blend"), load_ui=False, use_scripts=False)
    obj, = [item for item in bpy.context.scene.objects if item.type == "MESH"]
    mesh = obj.data
    if obj.matrix_world != Matrix.Identity(4) or obj.modifiers or mesh.shape_keys:
        raise ValueError(f"{name} needs applied transforms and geometry")
    if not mesh.polygons or len(mesh.loops) != 3 * len(mesh.polygons):
        raise ValueError(f"Triangulate {name} before export")

    points = game_axes(read(mesh.vertices, "co", 3))
    normals = game_axes(read(mesh.vertices, "normal", 3))
    loops = read(mesh.loops, "vertex_index", 1, "<i4").ravel()
    corners = read(mesh.uv_layers["TEXCOORD_0"].data, "uv", 2)
    corners[:, 1] = 1 - corners[:, 1]
    # Split only the exported UV seams. Keep the master's smooth normals.
    _, first, inverse = np.unique(np.column_stack((loops, corners)), axis=0,
                                  return_index=True, return_inverse=True)
    ids, uv = loops[first], corners[first]
    if len(ids) > 65535 or len(np.unique(ids)) != len(points):
        raise ValueError(f"{name} exceeds 16-bit indices or has loose vertices")
    if not np.isfinite(uv).all() or not np.isfinite(points).all():
        raise ValueError(f"{name} needs finite coordinates")
    a, b, c = corners.reshape(-1, 3, 2).transpose(1, 0, 2)
    u, v = (b - a).T
    s, t = (c - a).T
    if np.any(u * t - v * s >= -1e-8):
        raise ValueError(f"Collapsed or inverted {name} UVs")
    a, b, c = points[loops].reshape(-1, 3, 3).transpose(1, 0, 2)
    face = np.cross(b - a, c - a)
    if not np.all(np.sum(face[:, None] * normals[loops].reshape(-1, 3, 3), axis=2) > 0):
        raise ValueError(f"Collapsed or inverted {name} triangles")
    if name == "meadow":
        check_bank(points[ids], uv)
    colors = None
    if name != "tide":
        layer = mesh.color_attributes["COLOR_0"]
        if layer.domain != "POINT":
            raise ValueError(f"Use point colors for {name}")
        colors = read(layer.data, "color", 4)[ids]
        if not np.isfinite(colors).all() or colors.min() < 0 or colors.max() > 1:
            raise ValueError(f"Keep {name} paint values in [0, 1]")
        colors = np.rint(colors * 255).astype("u1")
    return pack_glb(name, points[ids], normals[ids], colors, uv, inverse.ravel().astype("<u2"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Compare GLB bytes without writing files")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if not args.check:
        OUTPUT.mkdir(exist_ok=True)
    changed = []
    for name in MODELS:
        target = OUTPUT / f"{name}.glb"
        data = export(name)
        if not target.exists() or target.read_bytes() != data:
            changed.append(name)
            if not args.check:
                target.write_bytes(data)
    if args.check and changed:
        raise ValueError(f"Missing or stale coast GLBs {changed}")
    print(f"Checked {len(MODELS)} coast models, updated {len(changed)}")


if __name__ == "__main__":
    main()
