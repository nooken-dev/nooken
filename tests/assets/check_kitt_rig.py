"""Check Kitt's editable pieces against the imported armature and recorded motion."""
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils.bvhtree import BVHTree


def read(data, name, width=3, dtype=np.float32):
    array = np.empty((len(data), width), dtype)
    data.foreach_get(name, array.ravel())
    return array


def check_cage(cage, separate_cords=False):
    assert all(p.loop_total == 4 for p in cage.polygons), cage.name
    bm = bmesh.new()
    bm.from_mesh(cage)
    try:
        assert all(e.is_manifold and e.is_contiguous for e in bm.edges)
        assert all(v.is_manifold for v in bm.verts)
        assert min(p.calc_area() for p in bm.faces) > 1e-11
        assert bm.calc_volume(signed=True) > 0
        remaining = set(bm.verts)
        shells = 0
        while remaining:
            shells += 1
            todo = [remaining.pop()]
            while todo:
                v = todo.pop()
                for edge in v.link_edges:
                    neighbor = edge.other_vert(v)
                    if neighbor in remaining:
                        remaining.remove(neighbor)
                        todo.append(neighbor)
        assert shells == (2 if separate_cords else 1), (cage.name, shells)
    finally:
        bm.free()


def check_reference(path):
    bpy.ops.wm.open_mainfile(filepath=str(path), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    parts = [obj for obj in scene.objects if "Tripo source part" in obj]
    assert len(parts) == len({o["Tripo source part"] for o in parts}) == 52
    for name in ("Jersey • Body", "Jersey • Left sleeve", "Jersey • Right sleeve",
                 "Jersey • Chest pocket", "Denim • Left cuff", "Denim • Right cuff",
                 "Limbs • Left arm and hand", "Limbs • Right arm and hand"):
        assert scene.objects[name] in parts, name
    for obj in parts:
        assert obj.type == "MESH" and obj.data.uv_layers.active, obj.name
        textures = [n.image for n in obj.active_material.node_tree.nodes if n.type == "TEX_IMAGE"]
        assert textures and all(image.packed_file for image in textures), obj.name
    print(f"Verified {len(parts)} separate textured four-view source meshes")


def check_bind(scene):
    rig = scene.objects["Kitt"]
    source = scene.objects["Tripo • Mixamo skeleton"]
    assert len(rig.data.bones) == len(source.data.bones) == 65
    for bone in rig.data.bones:
        old = source.data.bones[bone.name]
        assert [b.name for b in bone.parent_recursive] == [b.name for b in old.parent_recursive]
        assert np.allclose(old.matrix_local, bone.matrix_local, atol=1e-6)
        assert abs(old.length - bone.length) < 1e-6
    parts = []
    shapes = set()
    used = set()
    for obj in scene.objects:
        if "landside_node" not in obj:
            continue
        parts.append(obj)
        mesh = obj.data
        check_cage(mesh, obj["landside_node"].startswith("KittLaces"))
        assert obj.parent == rig and obj.find_armature() == rig
        uv = read(mesh.uv_layers["Surface"].data, "uv", 2)
        assert np.isfinite(uv).all() and uv.min() >= 0 and uv.max() <= 1
        a, b, c = uv[read(mesh.loop_triangles, "loops", 3, np.int32)].transpose(1, 0, 2)
        ab, ac = b - a, c - a
        assert (ab[:, 0] * ac[:, 1] > ab[:, 1] * ac[:, 0]).all(), obj.name
        for vertex in mesh.vertices:
            groups = {obj.vertex_groups[g.group].name: g.weight for g in vertex.groups}
            assert 1 <= len(groups) <= 4 and min(groups.values()) > 0
            assert abs(sum(groups.values()) - 1) < 1e-6
            assert set(groups) <= set(rig.data.bones.keys())
            used.update(groups)
        if mesh.shape_keys:
            basis = read(mesh.shape_keys.reference_key.data, "co")
            for key in mesh.shape_keys.key_blocks[1:]:
                delta = read(key.data, "co") - basis
                assert np.isfinite(delta).all()
                if abs(delta).max() > 0:
                    shapes.add(key.name)
        if obj["landside_node"] in ("KittCap", "KittStrap", "KittVisor", "KittCurls", "KittScalp", "KittEyeL", "KittEyeR"):
            assert all(len(vertex.groups) == 1 and
                       obj.vertex_groups[vertex.groups[0].group].name == "mixamorig:Head"
                       for vertex in mesh.vertices), obj.name
        if obj["landside_node"].startswith(("KittShoe", "KittSole", "KittLaces")):
            foot = "RightFoot" if obj["landside_node"].endswith("L") else "LeftFoot"
            assert all(len(v.groups) == 1 and
                       obj.vertex_groups[v.groups[0].group].name == "mixamorig:" + foot
                       for v in mesh.vertices), obj.name
        if obj["landside_node"].startswith("KittEye"):
            side = obj["landside_node"][-1]
            assert list(mesh.shape_keys.key_blocks.keys()) == ["Basis", "Blink" + side, "SmileLid" + side]
            assert obj.active_material != scene.objects["Head"].active_material
            size = np.ptp(read(mesh.vertices, "co"), axis=0)
            assert size[0] > .09 and .91 < size[2] / size[0] < 1.1, (obj.name, "rounded eye opening")
        if obj.name == "Head":
            assert "Portrait" in mesh.uv_layers
    assert len(parts) == len({o["landside_node"] for o in parts}) == 24
    assert all("mixamorig:" + name in used for name in (
        "Hips", "Spine", "Spine1", "Spine2", "Neck", "Head", "LeftLeg", "RightLeg",
        "LeftForeArm", "RightForeArm", "LeftHandIndex1", "RightHandIndex1"))
    meshes = {obj["landside_node"]: obj.data for obj in parts}
    check_headgear(meshes)
    check_eyes(meshes)
    assert len(shapes) == 19 and all(k in scene.objects["Kitt"] for k in shapes)
    assert set(scene["tripo_textures"]) == {"albedo", "normal", "expression", "eyes"}
    for name in scene["tripo_textures"].values():
        assert bpy.data.images[name].packed_file
    print(f"Checked {sum(len(o.data.polygons) for o in parts)} quads, {len(parts)} closed layers, "
          f"{len(used)} weighted joints, {len(shapes)} controls")
    return parts


def check_eyes(meshes):
    # The eye rims are embedded in the head. Test the visible front of the
    # globe instead of treating all intersections with the face as faults.
    face = meshes["KittFace"]
    basis = read(face.vertices, "co")
    triangles = read(face.loop_triangles, "vertices", 3, np.int32)
    delta = {k.name: read(k.data, "co") - basis for k in face.shape_keys.key_blocks[1:]}
    smile = basis + delta["Laugh"] + delta["JawOpen"] + delta["LiftL"] + delta["LiftR"]
    poses = {"rest": basis, "smile": smile, "blink": smile + delta["LidSweepL"] + delta["LidSweepR"]}
    for gaze in ("AimXPos", "AimXNeg", "AimZPos", "AimZNeg"):
        poses[gaze] = smile + .6 * delta[gaze]
    heads = {name: BVHTree.FromPolygons(v, triangles, all_triangles=True) for name, v in poses.items()}

    for side in "LR":
        eye = meshes["KittEye" + side]
        vertices = read(eye.vertices, "co")
        eye_tris = read(eye.loop_triangles, "vertices", 3, np.int32)
        globe = BVHTree.FromPolygons(vertices, eye_tris, all_triangles=True)
        center = (vertices.min(axis=0) + vertices.max(axis=0)) / 2
        radius = np.ptp(vertices, axis=0) * .5
        # Sample the central 90% of each radius on a regular disc.
        for i in range(-6, 7):
            for j in range(-6, 7):
                if i * i + j * j > 36:
                    continue
                start = (center[0] + .15 * i * radius[0], -.4, center[2] + .15 * j * radius[2])
                iris, *_ = globe.ray_cast(start, (0, 1, 0))
                assert iris is not None, (side, start, "missing eye")
                for name, head in heads.items():
                    skin, *_ = head.ray_cast(start, (0, 1, 0))
                    assert skin is not None and skin.y > iris.y, (name, side, start, "skin through eye")
        # At full closure the entire eye must sit behind the relaxed or smiling lid.
        for key, head in (("Blink" + side, basis), ("SmileLid" + side, smile)):
            lid = BVHTree.FromPolygons(head + delta[key], triangles, all_triangles=True)
            hidden = read(eye.shape_keys.key_blocks[key].data, "co")
            closed = BVHTree.FromPolygons(hidden, eye_tris, all_triangles=True)
            assert not lid.overlap(closed), (key, "eye intersects closed lid")
            x, y, z = hidden.mean(axis=0)
            skin, *_ = lid.ray_cast((x, -.4, z), (0, 1, 0))
            assert skin is not None and skin.y < y, (key, "eyeball outside lid")


def check_headgear(meshes):
    required = ["KittFace", "KittScalp", "KittCurls", "KittCap", "KittVisor"]
    trees = {
        name: BVHTree.FromPolygons(read(meshes[name].vertices, "co"),
                                   read(meshes[name].loop_triangles, "vertices", 3, np.int32),
                                   all_triangles=True)
        for name in required
    }
    for x in (-.16, .0, .16):
        for y in (-.11, .02, .125):
            skin, *_ = trees["KittFace"].ray_cast((x, y, 1.6), (0, 0, -1))
            hair, *_ = trees["KittScalp"].ray_cast((x, y, 1.6), (0, 0, -1))
            assert hair is not None and (skin is None or hair.z > skin.z + .003), (x, y, "cap-off scalp")
    for name in ("KittScalp", "KittCurls"):
        assert not trees["KittVisor"].overlap(trees[name]), ("visor clearance", name)
        for cap_tri, _ in trees["KittCap"].overlap(trees[name]):
            assert meshes["KittCap"].loop_triangles[cap_tri].center.y >= -.10, ("cap through front hair", name)


def sleeve_lining(rig, obj, side):
    # Arm and sleeve can meet inside the rolled hem. On the outer surface
    # the normal points away from the arm bone, even for a raised arm.
    name = "mixamorig:" + ("Right" if side == "L" else "Left")
    start, end = [rig.matrix_world @ rig.data.bones[name + key].head_local
                  for key in ("Arm", "ForeArm")]
    axis = (end - start).normalized()
    return {t.index for t in obj.data.loop_triangles
            if t.normal.dot((t.center - start).project(axis) - (t.center - start)) > 0}


def check_outfit(parts, graph, frame, lining):
    # Test the actual triangles of the turned-in lining. Checking height
    # alone can miss a calf or thigh cutting through the outside of a fold.
    trees = {}
    for name, obj in parts.items():
        mesh = obj.evaluated_get(graph).data
        triangles = read(mesh.loop_triangles, "vertices", 3, np.int32)
        tree = BVHTree.FromPolygons(read(mesh.vertices, "co"), triangles, all_triangles=True)
        trees[name] = tree
        # A closed shell can still fold through itself at a joint or between laces.
        if name.startswith(("Courier", "KittShorts", "KittArm", "KittLeg", "KittLaces")):
            for i, j in tree.overlap(tree):
                assert not set(triangles[i]).isdisjoint(triangles[j]), (frame, name, "self-intersection", i, j)
    assert not trees["KittArmL"].overlap(trees["KittArmR"]), (frame, "hands crossed")
    for side in "LR":
        arm = trees["KittArm" + side]
        sleeve = trees["KittSleeve" + side]
        assert sleeve.overlap(trees["Courier"]), (frame, side, "detached shoulder")
        hits = sleeve.overlap(arm)
        assert hits, (frame, side, "gap inside sleeve")
        assert all(i in lining[side] for i, _ in hits), (frame, side, "arm outside sleeve")
        for item in ("KittFace", "KittCurls", "KittVisor"):
            assert not arm.overlap(trees[item]), (frame, side, "arm", item)
            assert not sleeve.overlap(trees[item]), (frame, side, "sleeve", item)
        leg = trees["KittLeg" + side]
        shorts = trees["KittShorts"]
        hits = shorts.overlap(leg)
        assert hits, (frame, side, "gap under shorts")
        for i, j in hits:
            assert i in lining["shorts"], (frame, side, "skin through outer denim")
            assert parts["KittLeg" + side].data.loop_triangles[j].center.z > .315, (frame, side, "calf")
        for item in ("KittArm", "KittShoe", "KittSole", "KittLaces", "KittSock"):
            assert not shorts.overlap(trees[item + side]), (frame, side, item)
        assert not arm.overlap(leg), (frame, side, "hand and knee")
        shoe = trees["KittShoe" + side]
        assert shoe.overlap(trees["KittSole" + side]), (frame, side, "detached sole")
        assert shoe.overlap(trees["KittLaces" + side]), (frame, side, "detached laces")
        assert shoe.overlap(trees["KittSock" + side]), (frame, side, "detached shoe")
        assert not shoe.overlap(leg), (frame, side, "shoe through calf")
        cuff = trees["KittSock" + side].overlap(leg)
        assert cuff, (frame, side, "gap above sock")
        for i, _ in cuff:
            assert parts["KittSock" + side].data.loop_triangles[i].center.z > .195, (frame, side, "sock")
        for i, _ in trees["Courier"].overlap(arm):
            assert parts["Courier"].data.loop_triangles[i].center.z > .603, (frame, side, "shirt")


def check_motion(scene, parts):
    rig = scene.objects["Kitt"]
    graph = bpy.context.evaluated_depsgraph_get()
    limits = {key: 0. for key in rig.keys() if key.startswith(("Blink", "Grip", "Jaw"))}
    peak = {}
    outfit = {o["landside_node"]: o for o in parts if o["landside_node"].startswith(
        ("KittShorts", "KittSock", "KittShoe", "KittSole", "KittLaces", "KittArm", "KittLeg",
         "KittSleeve", "Courier", "KittFace", "KittCurls", "KittVisor"))}
    lining = {s: sleeve_lining(rig, outfit["KittSleeve" + s], s) for s in "LR"}
    shorts = outfit["KittShorts"].data
    inner = shorts.attributes["Cuff lining"].data
    lining["shorts"] = {t.index for t in shorts.loop_triangles if all(inner[i].value for i in t.vertices)}
    for sign in (-1, 1):
        wall = [t for t in shorts.loop_triangles if t.index in lining["shorts"]
                and sign * t.center.x > .01 and abs(t.normal.z) < .5]
        assert wall and max(t.center.z for t in wall) - min(t.center.z for t in wall) > .022
    markers = sorted(scene.timeline_markers, key=lambda marker: marker.frame)
    studies = {
        "Idle", "Blink", "Wink", "Asymmetric", "Look", "Smile", "Wave", "Joy", "Thinking", "Sleepy",
        "Walk", "Run", "Pickup", "Place", "Tap", "Phone", "Inspect Wrist", "Build", "Hang", "Message",
        "Fall", "Carry", "Carry Walk", "Carry Run", "Sit Down", "Sit", "Stand Up", "Work", "Stow",
        "Move", "Greet", "Phone Sit", "Wave Sit", "Joy Sit", "Thinking Sit", "Sleepy Sit",
    }
    assert {m.name for m in markers[1:]} == studies
    assert all(a.frame < b.frame <= scene.frame_end for a, b in zip(markers, markers[1:]))
    for frame in range(scene.frame_start, scene.frame_end + 1):
        scene.frame_set(frame)
        check_outfit(outfit, graph, frame, lining)
        for key in limits:
            limits[key] = max(limits[key], rig[key])
        for bone in rig.pose.bones:
            if bone.parent:
                # Child translations and scales must stay at their imported rest values.
                assert bone.location.length < 1.e-5, (frame, bone.name)
                assert max(abs(x - 1) for x in bone.scale) < 1.e-5, (frame, bone.name)
            peak[bone.name] = max(peak.get(bone.name, 0), abs(bone.rotation_quaternion.angle))
        for obj in parts:
            mesh = obj.evaluated_get(graph).data
            positions = read(mesh.vertices, "co")
            assert np.isfinite(positions).all() and abs(positions).max() < 3., (frame, obj.name)
    for side in ("Left", "Right"):
        for name in ("Arm", "ForeArm", "Hand", "HandIndex1", "UpLeg", "Leg", "Foot"):
            assert peak["mixamorig:" + side + name] > .05, (side, name)
    assert min(limits.values()) > .5, limits
    print(f"Verified clearance, bone lengths, deformed layers and controls in {len(studies)} studies "
          f"over {scene.frame_end} frames")
    travel = bpy.data.actions["GoThere"]
    rig.animation_data.action = travel
    first, last = map(round, travel.frame_range)
    assert first == 1 and last == 73
    for frame in range(first, last + 1):
        scene.frame_set(frame)
        check_outfit(outfit, graph, frame, lining)
    print(f"Verified flight and landing clearance over {last} GoThere frames")


if __name__ == "__main__":
    master = Path(__file__).resolve().parents[2] / "assets/characters/Kitt.blend"
    check_reference(master.parent / "sources" / master.name)
    bpy.ops.wm.open_mainfile(filepath=str(master), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    check_motion(scene, check_bind(scene))
