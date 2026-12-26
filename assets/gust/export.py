"""Export the gust master with Blender 5.2.3 or compare the GLB with --check."""

import argparse
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

import bpy


HERE = Path(__file__).resolve().parent
OUTPUT = HERE.parents[1] / "game/world/gust.glb"


def export():
    bpy.ops.wm.open_mainfile(filepath=str(HERE / "gust.blend"), load_ui=False, use_scripts=False)
    for obj in bpy.context.scene.objects:
        obj.select_set(False)
    for name in ("Throat", "Leaf"):
        obj = bpy.context.scene.objects[name]
        mesh = obj.data
        if obj.parent or obj.modifiers or not obj.matrix_world.to_3x3().is_identity:
            raise ValueError(f"Apply {name}'s rotation, scale and modifiers before export")
        layer = mesh.uv_layers.active
        paint = mesh.color_attributes.active_color
        if not layer or not paint or paint.name != "COLOR_0" or paint.domain != "POINT":
            raise ValueError(f"Check {name}'s UVs and active vertex colors")
        seam = {0: set(), 1: set()}
        for face in mesh.polygons:
            if len(face.vertices) != 3 or face.area <= 0:
                raise ValueError(f"Check {name} face {face.index} for invalid triangulation")
            if any(face.normal.dot(mesh.corner_normals[i].vector) <= 0 for i in face.loop_indices):
                raise ValueError(f"Check {name} face {face.index} for reversed shading")
            a, b, c = [layer.uv[i].vector for i in face.loop_indices]
            if (b - a).cross(c - a) == 0:
                raise ValueError(f"Check {name} face {face.index} for collapsed UVs")
            if name == "Throat":
                for vertex, (u, v) in zip(face.vertices, (a, b, c)):
                    if u in seam:
                        seam[u].add((vertex, v))
        if name == "Throat" and (not seam[0] or seam[0] != seam[1]):
            raise ValueError("Keep U=0 and U=1 welded at matching depths along the throat")
        # Blender lays out the objects side by side. Both are used in local space.
        obj.location = (0, 0, 0)
        obj.select_set(True)

    with TemporaryDirectory() as folder:
        path = Path(folder) / OUTPUT.name
        bpy.ops.export_scene.gltf(
            filepath=str(path), export_format="GLB", use_selection=True,
            export_materials="NONE", export_active_vertex_color_when_no_material=True,
            export_vertex_color="ACTIVE", export_animations=False, export_skins=False,
        )
        return path.read_bytes()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Compare without writing to the project")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    data = export()
    if not OUTPUT.exists() or OUTPUT.read_bytes() != data:
        if args.check:
            raise ValueError("The gust mesh is missing or stale. Run the exporter without --check.")
        OUTPUT.write_bytes(data)
    print("Verified" if args.check else "Exported", OUTPUT.name)
