"""Bake Kitt's editable Blender actions into the terrain and gesture tracks."""

from collections import defaultdict
from math import pi

import bpy
from mathutils import Matrix, Vector, geometry

Y_UP = Matrix.Rotation(-pi / 2, 3, 'X')
RUN_JOINTS = (
    "Body", "Chest", "Head", "Neck", "Belly",
    "ArmL", "ForearmL", "HandL", "ArmR", "ForearmR", "HandR",
    "ThighL", "CalfL", "FootL", "ThighR", "CalfR", "FootR",
)


def forepaw(suit, rig, side):
    """Sagittal outline of the open, pronated paw in the Bound shape."""
    name = "Hand" + side
    pivot = rig.data.bones[name].head_local
    hand = suit.vertex_groups[name].index
    paw = suit.data.shape_keys.key_blocks["Bound"]
    sign = -1 if side == "R" else 1
    points = []
    for vertex in suit.data.vertices:
        if any(g.group == hand and g.weight > .9 for g in vertex.groups):
            delta = paw.data[vertex.index].co - pivot
            points.append(Vector((sign * delta.x, -delta.z)))
    hull = geometry.convex_hull_2d(points)
    assert len(hull) >= 3
    return [value for i in hull for value in points[i]]


def export_actions(output, rig, suit):
    scene = bpy.context.scene
    original = rig.animation_data.action
    frame = scene.frame_current
    try:
        for name in ("Run", "Wave"):
            clip = bpy.data.actions[name]
            rig.animation_data.action = clip
            start, stop = clip.frame_range
            steps = 40 if name == "Run" else round(stop - start)
            length = (stop - start) / scene.render.fps
            assert steps > 0 and length > 0
            tracks = defaultdict(list)
            for tick in range(steps + 1):
                at = start + (stop - start) * tick / steps
                scene.frame_set(int(at), subframe=at - int(at))
                time = length * tick / steps
                if name == "Run":
                    # Export full poses in actor coordinates so each planted paw
                    # can follow the island independently of the arch of the back.
                    for key in RUN_JOINTS:
                        bone = rig.pose.bones[key]
                        axes = bone.matrix.to_3x3() @ bone.bone.matrix_local.to_3x3().transposed()
                        rotation = (Y_UP @ axes @ Y_UP.transposed()).to_quaternion()
                        pos = Y_UP @ bone.matrix.translation
                        tracks[key, "position_3d"].extend((time, 1., *pos))
                        tracks[key, "rotation_3d"].extend((time, 1., rotation.x, rotation.y, rotation.z, rotation.w))
                else:
                    for side in "LR":
                        path = "Body"
                        for limb in ("Arm", "Forearm", "Hand"):
                            joint = limb + side
                            path += "/" + joint
                            bone = rig.pose.bones[joint]
                            axes = Y_UP @ bone.bone.matrix_local.to_3x3()
                            local = bone.matrix_basis.to_quaternion().to_matrix()
                            q = (axes @ local @ axes.transposed()).to_quaternion()
                            tracks[path, "rotation_3d"].extend((time, 1., q.x, q.y, q.z, q.w))
                for key in ("Laugh", "BlinkL", "LiftL", "LiftR", "Focus"):
                    tracks["Body/Head:" + key, "blend_shape"].extend((time, 1., rig[key]))
            metadata = {}
            if name == "Run":
                assert len(clip["contacts"]) == 4 and 0 < clip["stance"] < .5 and clip["stride"] > 0
                for key in ("contacts", "stance", "stride"):
                    metadata[key] = clip[key]
                for side in "LR":
                    metadata["Hand" + side] = forepaw(suit, rig, side)
            save(output, name, length, tracks, metadata)
    finally:
        rig.animation_data.action = original
        scene.frame_set(frame)


def save(output, name, seconds, tracks, metadata):
    def values(seq):
        return ", ".join(f'{v:.7g}' for v in seq)

    lines = ['[gd_resource type="Animation" format=3]', '', '[resource]',
             f'resource_name = "{name}"', f'length = {seconds:.8g}',
             f'loop_mode = {1 if name == "Run" else 2}']
    for idx, ((path, kind), data) in enumerate(tracks.items()):
        track = f'tracks/{idx}/'
        lines.extend([track + f'type = "{kind}"', track + f'path = NodePath("{path}")',
                      track + 'interp = 1', track + f'keys = PackedFloat32Array({values(data)})'])
    for key, value in metadata.items():
        if key == "contacts":
            value = f'PackedFloat32Array({values(value)})'
        elif key.startswith("Hand"):
            value = f'PackedVector2Array({values(value)})'
        lines.append(f'metadata/{key} = {value}')
    (output / f"courier_{name.lower()}.tres").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
