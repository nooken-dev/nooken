"""Export the saved crew and pendant scenes with Blender 5.2. See Wearables.md."""

import argparse
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

import bpy


SOURCES = Path(__file__).resolve().parent
ROOT = SOURCES.parents[1]
CREW = ROOT / "game/world/people"
LIBRARIES = {
    "WorkerWardrobe": (CREW / "agent_wardrobe.glb", "Beret Headset Scarf Spectacles"),
    "FieldKit": (
        CREW / "field_kit.glb",
        "Approve ButtonBase Cursor Decline Folder Glass KeyFace Lens Lid Review Sheet Terminal",
    ),
    "AttentionProps": (
        CREW / "attention_props.glb",
        "Bell BloomEye BloomFace BloomMouth BloomRuff Blush Buckle Canopy Catchlight Cinder "
        "Cork CorkBand Filaments GlassLens GlassTap Grip HarnessPack HeliumEnvelope LampCase LanternTrim "
        "Leaves Mitten Pollen Ribs RubberGrip SeaGlass SeaGlassEnamel SeaGlassGold SeaGlassTrim "
        "Seal Shaft Sleeve Slipper SweatDrop TetherClip TwistedCord TwistTie Webbing Wings",
    ),
    "TailscalePendant": (ROOT / "plugins/tailscale/godot/pendant.glb", "Medallion Network"),
}


def export(source, names, output):
    bpy.ops.wm.open_mainfile(
        filepath=str(SOURCES / f"{source}.blend"), load_ui=False, use_scripts=False
    )
    # Only export the parts mounted by the game. The linked fittings are for posing.
    bpy.ops.object.select_all(action="DESELECT")
    for name in names.split():
        part = bpy.context.scene.objects[name]
        mesh = part.data
        uv_count = 2 if source == "WorkerWardrobe" or name in {"Canopy", "Medallion", "Wings"} else 1
        if len(mesh.uv_layers) < uv_count or "Pigment" not in mesh.color_attributes:
            raise ValueError(f"{source}/{name} needs {uv_count} UV maps and Pigment colours")
        mesh.uv_layers[0].active_render = True
        mesh.color_attributes.active_color = mesh.color_attributes["Pigment"]
        part.select_set(True)
        if not part.select_get():
            raise ValueError(f"Make {source}/{name} visible and selectable before exporting")
    bpy.ops.export_scene.gltf(
        filepath=str(output), export_format="GLB", use_selection=True,
        export_animations=False, export_skins=False, export_apply=False,
        export_vertex_color="ACTIVE", export_materials="EXPORT",
        export_texcoords=True, export_normals=True, export_yup=True,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Compare bytes without changing game files")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    changes = {}
    with TemporaryDirectory() as folder:
        for source, (target, names) in LIBRARIES.items():
            output = Path(folder) / target.name
            export(source, names, output)
            data = output.read_bytes()
            if target.is_file() and target.read_bytes() == data:
                print("Matched", target.relative_to(ROOT))
            else:
                changes[target] = data
    if args.check and changes:
        stale = ", ".join(str(p.relative_to(ROOT)) for p in changes)
        raise RuntimeError(f"Stale or missing GLBs: {stale}")
    for target, data in changes.items():
        target.write_bytes(data)
        print("Updated", target.relative_to(ROOT))


if __name__ == "__main__":
    main()
