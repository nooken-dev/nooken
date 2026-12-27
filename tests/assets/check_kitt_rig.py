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
        visited = set()
        todo = [next(iter(bm.verts))]
        while todo:
            v = todo.pop()
            if v not in visited:
                visited.add(v)
                todo.extend(e.other_vert(v) for e in v.link_edges)
        assert separate_cords or len(visited) == len(bm.verts)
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
    check_headgear({obj["landside_node"]: obj.data for obj in parts})
    assert len(shapes) == 19 and all(k in scene.objects["Kitt"] for k in shapes)
    assert len(scene.timeline_markers) >= 22
    assert set(scene["tripo_textures"]) == {"albedo", "normal", "expression", "eyes"}
    for name in scene["tripo_textures"].values():
        assert bpy.data.images[name].packed_file
    print(f"Checked {sum(len(o.data.polygons) for o in parts)} quads, {len(parts)} closed layers, "
          f"{len(used)} weighted joints, {len(shapes)} controls")
    return parts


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


def check_outfit(parts, graph, frame, lining, stride):
    # Test the actual triangles of the turned-in lining. Checking height
    # alone can miss a calf or thigh cutting through the outside of a fold.
    trees = {}
    for name, obj in parts.items():
        if not stride and not name.startswith(("Courier", "KittSleeve", "KittArm")):
            continue
        mesh = obj.evaluated_get(graph).data
        triangles = read(mesh.loop_triangles, "vertices", 3, np.int32)
        trees[name] = BVHTree.FromPolygons(read(mesh.vertices, "co"), triangles, all_triangles=True)
    for side in "LR":
        arm = trees["KittArm" + side]
        sleeve = trees["KittSleeve" + side]
        assert sleeve.overlap(trees["Courier"]), (frame, side, "detached shoulder")
        hits = sleeve.overlap(arm)
        assert hits, (frame, side, "gap inside sleeve")
        assert all(i in lining[side] for i, _ in hits), (frame, side, "arm outside sleeve")
        if not stride:
            continue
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
        ("KittShorts", "KittSock", "KittShoe", "KittSole", "KittLaces", "KittArm", "KittLeg", "KittSleeve", "Courier"))}
    lining = {s: sleeve_lining(rig, outfit["KittSleeve" + s], s) for s in "LR"}
    shorts = outfit["KittShorts"].data
    inner = shorts.attributes["Cuff lining"].data
    lining["shorts"] = {t.index for t in shorts.loop_triangles if all(inner[i].value for i in t.vertices)}
    for sign in (-1, 1):
        wall = [t for t in shorts.loop_triangles if t.index in lining["shorts"]
                and sign * t.center.x > .01 and abs(t.normal.z) < .5]
        assert wall and max(t.center.z for t in wall) - min(t.center.z for t in wall) > .022
    markers = sorted(scene.timeline_markers, key=lambda marker: marker.frame)
    strides = {f for a, b in zip(markers, markers[1:]) if a.name in ("Walk", "Run")
               for f in range(a.frame, b.frame - 4)}
    assert len(strides) >= 118
    for frame in range(scene.frame_start, scene.frame_end + 1):
        scene.frame_set(frame)
        check_outfit(outfit, graph, frame, lining, frame in strides)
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
    print(f"Verified sleeve clearance, bone lengths, deformed layers and controls over {scene.frame_end} frames")
    print(f"Checked cuff, sock, sleeve and hand clearance in {len(strides)} walk/run poses")


if __name__ == "__main__":
    master = Path(__file__).resolve().parents[2] / "assets/characters/Kitt.blend"
    check_reference(master.parent / "sources" / master.name)
    bpy.ops.wm.open_mainfile(filepath=str(master), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    check_motion(scene, check_bind(scene))
