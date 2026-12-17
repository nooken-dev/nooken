"""Validate the Blender master and export the two Godot assets with -- export."""

from math import isfinite
from pathlib import Path
import sys

import bmesh
import bpy


OUTPUT = Path(__file__).resolve().parents[2] / "island" / "people"
SCENE = bpy.context.scene
WARDROBE = bpy.data.collections["01 • Wardrobe"]
RIG = bpy.data.objects["Kitt"]
SKIN = bpy.data.objects["Courier"]
FITTINGS = [bpy.data.objects["Fitting." + name] for name in ("Locks", "HatPost")]


def validate():
    """Inspect the actual edit cages, joint weights and evaluated animation."""
    assert RIG.animation_data.action.name == "GoThere"
    assert (SCENE.frame_start, SCENE.frame_end, SCENE.render.fps) == (1, 73, 30)
    quads = faces = vertices = 0
    for obj in [*WARDROBE.objects, SKIN, *FITTINGS]:
        if obj.type != "MESH":
            continue
        mesh = obj.data
        assert not mesh.validate(verbose=True), obj.name
        assert len(mesh.uv_layers) == 2, obj.name
        cage = bmesh.new()
        cage.from_mesh(mesh)
        try:
            assert all(e.is_manifold and e.is_contiguous for e in cage.edges), obj.name
            assert all(v.is_manifold for v in cage.verts), obj.name
            assert all(f.calc_area() > 1e-12 for f in cage.faces), obj.name
            if obj in WARDROBE.objects.values():
                continue
            quads += sum(len(f.verts) == 4 for f in cage.faces)
            faces += len(cage.faces)
            vertices += len(cage.verts)
        finally:
            cage.free()
        for v in mesh.vertices:
            assert 1 <= len(v.groups) <= 4
            assert abs(sum(g.weight for g in v.groups) - 1.0) < 1e-5
            assert all(obj.vertex_groups[g.group].name in RIG.data.bones for g in v.groups)

    # Use the weighted shoe vertices, including the rubber rim and toe caps.
    shoe_groups = {SKIN.vertex_groups[name].index for name in ("FootL", "FootR")}
    sole = [v.index for v in SKIN.data.vertices if v.groups[0].group in shoe_groups]
    assert sole
    depsgraph = bpy.context.evaluated_depsgraph_get()
    for frame in range(1, 74):
        SCENE.frame_set(frame)
        for obj in [SKIN, *FITTINGS]:
            evaluated = obj.evaluated_get(depsgraph)
            assert all(isfinite(c) and abs(c) < 4 for v in evaluated.data.vertices for c in v.co), frame
            if obj == SKIN:
                bottom = min(evaluated.data.vertices[i].co.z for i in sole)
                assert bottom > -.003, (frame, bottom)
                if frame in (1, 5, 57, 58, 59, 73):
                    assert bottom < .006, (frame, bottom)
        head = RIG.pose.bones["Head"].matrix.to_scale()
        assert max(head) - min(head) < 0.001, (frame, head)
        if frame == 21:
            bones = RIG.pose.bones
            assert bones["Body"].matrix.to_scale().z > 2.4
            assert bones["HandR"].matrix.translation.x < -1.5
            assert bones["FootL"].matrix.translation.x > 1.5
            assert bones["Worry"].scale.z > .99 and bones["Smile"].scale.z < .02
    print(f"Checked all 73 frames, {len(RIG.data.bones)} bones, {vertices} weighted vertices, "
          f"{quads}/{faces} quads, closed orientable shells and two UV layers.")


def export(name, objects, animated):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.hide_set(False)
        obj.hide_render = False
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    # Baking global joint transforms avoids shear when the jacket stretches
    # independently of the head. Leave the source hierarchy fully editable.
    result = bpy.ops.export_scene.gltf(
        filepath=str(OUTPUT / (name + ".glb")),
        export_format="GLB",
        export_yup=True,
        use_selection=True,
        export_materials="NONE",
        export_vertex_color="NONE",
        export_animations=animated,
        export_animation_mode="ACTIVE_ACTIONS",
        export_nla_strips_merged_animation_name="GoThere",
        export_hierarchy_flatten_bones=animated,
        export_force_sampling=True,
        export_frame_range=True,
        export_anim_slide_to_zero=True,
        export_skins=animated,
    )
    assert result == {"FINISHED"}


if __name__ == "__main__":
    validate()
    SCENE.frame_set(1)
    if "--" in sys.argv and "export" in sys.argv[sys.argv.index("--") + 1:]:
        # The game attaches the current hair and headwear to the Head bone.
        export("kitt_portal", [RIG, SKIN], True)
        WARDROBE.hide_viewport = False
        WARDROBE.hide_render = False
        bpy.context.view_layer.update()
        export("player", [o for o in WARDROBE.objects
                          if o.name not in {"Worry", "Frown", "Surprised"}], False)
