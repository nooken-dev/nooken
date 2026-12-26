"""Export the Blender object library, or compare it with the game using --check."""

import argparse
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

import bpy


MASTERS = Path(__file__).resolve().parent
MESHES = MASTERS.parents[1] / "game/features/objects/meshes"


def export(source, target):
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH":
            continue
        mesh = obj.data
        if len(mesh.uv_layers) != 1 or mesh.uv_layers.active.name != "Finish":
            raise ValueError(f"{source.name} / {obj.name} requires one Finish UV layer")
        # Replace studio materials in memory and export only the underpaint.
        mesh.color_attributes.active_color = mesh.color_attributes["Dye"]
        mesh.materials.clear()
        mesh.materials.append(bpy.data.materials["Glaze"])
        obj.select_set(True)
    bpy.context.view_layer.objects.active = bpy.data.objects["Craft"]
    bpy.context.view_layer.update()
    result = bpy.ops.export_scene.gltf(
        filepath=str(target),
        export_format="GLB",
        export_animations=False,
        export_vertex_color="MATERIAL",
        export_all_vertex_colors=False,
        export_texcoords=True,
        export_normals=True,
        export_yup=True,
        export_apply=False,
        use_selection=True,
        export_cameras=False,
        export_lights=False,
    )
    if "FINISHED" not in result:
        raise RuntimeError(f"Export failed for {source.name}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare without writing game files")
    parser.add_argument("objects", nargs="*", help="object IDs, defaulting to the whole library")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    sources = {p.stem: p for p in sorted(MASTERS.glob("*.blend"))}
    names = args.objects or list(sources)
    unknown = set(names) - sources.keys()
    if unknown or not sources:
        parser.error(f"Missing Blender masters for {sorted(unknown) or MASTERS}")

    different = set()
    if args.check and not args.objects:
        different.update(p.stem for p in MESHES.glob("*.glb") if p.stem not in sources)
    with TemporaryDirectory() as folder:
        for name in names:
            target = MESHES / (name + ".glb")
            candidate = Path(folder) / target.name
            export(sources[name], candidate)
            data = candidate.read_bytes()
            if target.exists() and target.read_bytes() == data:
                continue
            different.add(name)
            if not args.check:
                target.write_bytes(data)
    if args.check and different:
        raise RuntimeError("GLB mismatch for " + ", ".join(sorted(different)))
    if args.check:
        print(f"All {len(names)} Blender exports match the game GLBs byte for byte")
    else:
        print(f"{len(names)} objects processed, {len(different)} GLBs updated")


if __name__ == "__main__":
    main()
