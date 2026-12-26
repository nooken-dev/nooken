"""Bake Kitt's editable Blender actions into the terrain and gesture tracks."""

from collections import defaultdict
from itertools import product
from math import atan2, pi

import bpy
from mathutils import Matrix, Vector, geometry

Y_UP = Matrix.Rotation(-pi / 2, 3, 'X')
RUN_JOINTS = (
    "Body", "Chest", "Head", "Neck", "Ruff", "Bib", "Belly", "Fringe",
    "ArmL", "ForearmL", "HandL", "ArmR", "ForearmR", "HandR",
    "ThighL", "CalfL", "FootL", "ThighR", "CalfR", "FootR",
)


def upright(rig, joint):
    """Convert the bearcat's open bind pose to the vertical host arm axes."""
    if not joint.startswith(("Arm", "Forearm", "Hand")):
        return Matrix.Identity(3)
    side = joint[-1]
    bones = rig.data.bones
    axis = bones["Forearm" + side].head_local - bones["Arm" + side].head_local
    return Matrix.Rotation(atan2(axis.x, -axis.z), 3, 'Y')


def host_axes(rig, bone):
    basis = upright(rig, bone.name) @ bone.bone.matrix_local.to_3x3()
    return Y_UP @ bone.matrix.to_3x3() @ basis.transposed() @ Y_UP.transposed()


def forepaw(suit, rig, side):
    """Sagittal outline of the open, pronated paw in the Bound shape."""
    name = "Hand" + side
    pivot = rig.data.bones[name].head_local
    align = upright(rig, name)
    hand = suit.vertex_groups[name].index
    paw = suit.data.shape_keys.key_blocks["Bound"]
    sign = -1 if side == "R" else 1
    points = []
    for vertex in suit.data.vertices:
        if any(g.group == hand and g.weight > .9 for g in vertex.groups):
            delta = align @ (paw.data[vertex.index].co - pivot)
            points.append(Vector((sign * delta.x, -delta.z)))
    hull = geometry.convex_hull_2d(points)
    assert len(hull) >= 3
    return [value for i in hull for value in points[i]]


def resting_hulls(rig, meshes):
    """Support points on the back, paws and plume during a backward roll."""
    samples = defaultdict(list)
    for obj in meshes:
        groups = [group.name for group in obj.vertex_groups]
        for vertex in obj.data.vertices:
            joint = groups[max(vertex.groups, key=lambda g: g.weight).group]
            if joint.startswith(("Tail", "Hand", "Foot", "Mane", "Head", "Ear", "Body")):
                samples[joint].append(vertex.co.copy())
    # Cover the back and sides as the roll rotates the down vector into
    # the animal's sagittal plane. The tail also swings laterally.
    axes = [Vector(v) for v in product((-1, 0, 1), repeat=3) if any(v)]
    axes += [Vector((x, 1, z)) for x, z in product((-.2, 0., .2), (-.6, -.3, 0., .3))]
    heels = [Vector((x, y / 10., -1.)) for x in (-.1, 0., .1) for y in range(1, 13)]
    result = {}
    for joint, points in samples.items():
        local = rig.data.bones[joint].matrix_local.inverted()
        directions = axes + heels if joint.startswith("Foot") else axes
        hull = dict.fromkeys(tuple(max(points, key=axis.dot)) for axis in directions)
        result[joint] = [v for p in hull for v in local @ Vector(p)]
    return result


def tail_support(rig, suit):
    """Keep the ridge under the parcel, including points inside the convex hull."""
    result = {f"Tail{i:02}": [] for i in range(12, 17)}
    groups = [group.name for group in suit.vertex_groups]
    for vertex in suit.data.vertices:
        joint = groups[max(vertex.groups, key=lambda g: g.weight).group]
        if joint not in result:
            continue
        bone = rig.data.bones[joint]
        # The outside of the curl in the standing pose faces up in the cradle.
        if vertex.co.y - bone.head_local.y > .084:
            result[joint].extend(bone.matrix_local.inverted() @ vertex.co)
    assert all(result.values())
    return result


def export_actions(output, rig, suit, portrait, links):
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
                        rotation = host_axes(rig, bone).to_quaternion()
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
                            parent = host_axes(rig, bone.parent)
                            q = (parent.transposed() @ host_axes(rig, bone)).to_quaternion()
                            tracks[path, "rotation_3d"].extend((time, 1., q.x, q.y, q.z, q.w))
                if name == "Run":
                    for key in ("Catch", "Gather", "Drive", "Reach"):
                        tracks["Courier:" + key, "blend_shape"].extend((time, 1., rig[key]))
                for key in ("Laugh", "BlinkL", "LiftL", "LiftR", "Focus"):
                    tracks["Body/Head:" + key, "blend_shape"].extend((time, 1., rig[key]))
            metadata = {}
            if name == "Run":
                assert len(clip["contacts"]) == 4 and 0 < clip["stance"] < .5 and clip["stride"] > 0
                for key in ("contacts", "stance", "stride"):
                    metadata[key] = clip[key]
                metadata["volume_joints"] = [key for name, pair in links.items() for key in (name, *pair)]
                metadata["resting_hulls"] = resting_hulls(rig, (suit, portrait))
                metadata["tail_support"] = tail_support(rig, suit)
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
             'loop_mode = 1']
    for idx, ((path, kind), data) in enumerate(tracks.items()):
        track = f'tracks/{idx}/'
        lines.extend([track + f'type = "{kind}"', track + f'path = NodePath("{path}")',
                      track + 'interp = 1', track + f'keys = PackedFloat32Array({values(data)})'])
    for key, value in metadata.items():
        if key == "volume_joints":
            bones = ", ".join(f'"{name}"' for name in value)
            value = f'PackedStringArray({bones})'
        elif key in ("resting_hulls", "tail_support"):
            items = [f'&"{joint}": PackedVector3Array({values(points)})' for joint, points in value.items()]
            value = "{\n" + ",\n".join(items) + "\n}"
        elif key == "contacts":
            value = f'PackedFloat32Array({values(value)})'
        elif key.startswith("Hand"):
            value = f'PackedVector2Array({values(value)})'
        lines.append(f'metadata/{key} = {value}')
    (output / f"courier_{name.lower()}.tres").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
