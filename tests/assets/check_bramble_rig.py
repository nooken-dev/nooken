"""Check the skinned Bramble coat in bind space and through its authored takes."""

from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils.bvhtree import BVHTree


SOURCE = Path(__file__).resolve().parents[2] / "assets/characters/Bramble.blend"
TAKES = ("Idle", "Walk", "Wave")
SHAPES = ("Basis", "Plant", "SeatFold", "BoundFold")


def check_bind(coat, rig):
    mesh = coat.data
    assert coat.find_armature() == rig
    assert list(mesh.uv_layers.keys()) == ["Surface", "Lids"]
    assert tuple(mesh.shape_keys.key_blocks.keys()) == SHAPES
    assert all(mesh.shape_keys.key_blocks[name].value == 0 for name in SHAPES[1:])
    bones = rig.data.bones
    for index in range(2, 29):
        joint = bones[f"Tail{index:02d}"]
        assert joint.parent == bones[f"Tail{index - 1:02d}"], joint.name
        assert (joint.head_local - joint.parent.tail_local).length < 1e-6, joint.name
    names = [group.name for group in coat.vertex_groups]
    for vertex in mesh.vertices:
        weights = [group.weight for group in vertex.groups]
        assert 1 <= len(weights) <= 4 and min(weights) > 0, vertex.index
        assert abs(sum(weights) - 1.0) < 1e-6, vertex.index
        assert all(names[group.group] in bones for group in vertex.groups), vertex.index

    topology = bmesh.new()
    topology.from_mesh(mesh)
    try:
        assert all(edge.is_manifold and edge.is_contiguous for edge in topology.edges)
        assert all(vertex.is_manifold for vertex in topology.verts)
        assert topology.calc_volume(signed=True) > 0
        visited = set()
        pending = [next(iter(topology.verts))]
        while pending:
            vertex = pending.pop()
            if vertex not in visited:
                visited.add(vertex)
                pending.extend(edge.other_vert(vertex) for edge in vertex.link_edges)
        assert len(visited) == len(topology.verts), "the coat should form one closed surface"
    finally:
        topology.free()
    print(f"Closed coat with {len(mesh.vertices)} vertices and up to four normalized weights each")


def check_poses(scene, coat, rig):
    coat.data.calc_loop_triangles()
    triangles = [tuple(triangle.vertices) for triangle in coat.data.loop_triangles]
    corners = np.array(triangles)
    adjacent = [set(triangle) for triangle in triangles]
    edges = {}
    for index, (a, b, c) in enumerate(triangles):
        for edge in ((a, b), (b, c), (c, a)):
            edges.setdefault(tuple(sorted(edge)), []).append(index)
    left_faces, right_faces = np.array(list(edges.values())).T
    smooth_edges = None
    depsgraph = bpy.context.evaluated_depsgraph_get()
    animation = rig.animation_data
    animation.use_nla = False
    assert set(bpy.data.actions.keys()) == set(TAKES)

    def sample(frame, label):
        scene.frame_set(int(frame), subframe=frame % 1)
        vertices = coat.evaluated_get(depsgraph).data.vertices
        points = np.empty((len(vertices), 3), np.float32)
        vertices.foreach_get("co", points.ravel())
        assert np.isfinite(points).all(), (label, frame)
        a, b, c = points[corners].transpose(1, 0, 2)
        normals = np.cross(b - a, c - a)
        doubled_areas = np.linalg.norm(normals, axis=1)
        assert doubled_areas.min() > 1e-10, (label, frame, "collapsed triangle")
        normals /= doubled_areas[:, None]
        cosines = np.einsum("ij,ij->i", normals[left_faces], normals[right_faces])
        if smooth_edges is not None:
            assert not np.any(cosines[smooth_edges] < -.92), (label, frame, "inverted fold")
        tree = BVHTree.FromPolygons(points, triangles, all_triangles=True)
        for left, right in tree.overlap(tree):
            if left < right and adjacent[left].isdisjoint(adjacent[right]):
                raise AssertionError(f"{label} at frame {frame:g} intersects triangles {left} and {right}")
        return points, cosines

    animation.action = None
    for bone in rig.pose.bones:
        bone.matrix_basis.identity()
    _, bind_edges = sample(0, "Bind")
    for name in SHAPES[1:]:
        shape = coat.data.shape_keys.key_blocks[name]
        for value in (.5, 1.0):
            shape.value = value
            sample(0, f"{name} at {value:g}")
        shape.value = 0.0

    # Treat an edge as a deformation fold when a gently joined pair in bind
    # space turns through more than 157 degrees while the character moves.
    smooth_edges = bind_edges > .5
    for name in TAKES:
        action = bpy.data.actions[name]
        animation.action = action
        animation.action_slot = action.slots[0]
        start, end = action.frame_range
        assert end > start, name
        first, _ = sample(start, name)
        steps = round((end - start) * 2)
        assert steps > 0, name
        for step in range(1, steps + 1):
            last, _ = sample(start + step * (end - start) / steps, name)
        seam = np.linalg.norm(first - last, axis=1).max()
        assert seam < .0001, (name, "visible jump between last and first pose", seam)
        print(f"{name} passed {steps + 1} poses at half-frame spacing")


bpy.ops.wm.open_mainfile(filepath=str(SOURCE), load_ui=False, use_scripts=False)
scene = bpy.context.scene
coat = scene.objects["Coat"]
rig = scene.objects["Bramble"]
check_bind(coat, rig)
check_poses(scene, coat, rig)
