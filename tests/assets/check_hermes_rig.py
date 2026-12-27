"""Check the editable visitor, its playback and the data sent to the ZIP."""
import json
from pathlib import Path
import runpy
import zlib

import bmesh
import bpy
import numpy as np


PROJECT = Path(__file__).resolve().parents[2]
SOURCES = PROJECT / "assets/characters"
STUDIES = {
    "Idle", "Walk", "Run", "Sprint", "Slope", "Look", "Think", "Tool", "Reply",
    "Wave", "Question", "Question Front", "Question Left", "Question Right",
    "Question High", "Done", "Sit", "Stand",
    "Reply to Tool", "Tool to Reply", "Tool to Think", "Think to Tool", "Reply to Idle",
    "Question to Tool", "Tool to Idle", "Tool to Question", "Think to Reply",
}


def normals(points, triangles):
    a, b, c = points[triangles].transpose(1, 0, 2)
    return np.cross(b - a, c - a)


def check_timeline(scene, meshes):
    """Compare deformed face normals with the rotation of their weighted joints."""
    rig = scene.objects["Visitor"]
    bones = list(rig.pose.bones)
    inverse = [b.bone.matrix_local.inverted() for b in bones]
    indices = {b.name: i for i, b in enumerate(bones)}
    data = {}
    for obj in meshes:
        cage = bmesh.new()
        cage.from_mesh(obj.data)
        assert all(e.is_manifold and e.is_contiguous for e in cage.edges), obj.name
        assert all(v.is_manifold for v in cage.verts), obj.name
        cage.free()
        if obj.find_armature() != rig:
            continue
        mesh = obj.data
        vertices = np.empty((len(mesh.vertices), 3), np.float32)
        mesh.vertices.foreach_get("co", vertices.ravel())
        faces = np.empty((len(mesh.polygons), 3), np.int32)
        mesh.loops.foreach_get("vertex_index", faces.ravel())
        groups = {g.index: indices[g.name] for g in obj.vertex_groups if g.name in indices}
        weights = np.zeros((len(vertices), len(bones)), np.float32)
        for v in mesh.vertices:
            for g in v.groups:
                if g.group in groups:
                    weights[v.index, groups[g.group]] = g.weight
        assert np.allclose(weights.sum(axis=1), 1., atol=1e-6), obj.name
        assert np.count_nonzero(weights, axis=1).max() <= 4, obj.name
        rest = normals(vertices, faces)
        data[obj] = vertices, faces, rest, weights[faces].mean(axis=1)
    assert len(data) == 9
    assert {m.name for m in scene.timeline_markers} == STUDIES | {"Turnaround", "Bind"}
    assert scene.render.fps == 30
    graph = bpy.context.evaluated_depsgraph_get()
    for frame in range(scene.frame_start, scene.frame_end + 1):
        scene.frame_set(frame)
        rotations = np.array([(b.matrix @ m).to_3x3() for b, m in zip(bones, inverse)], np.float32)
        for obj, (vertices, faces, rest, weights) in data.items():
            obj.evaluated_get(graph).data.vertices.foreach_get("co", vertices.ravel())
            current = normals(vertices, faces)
            expected = (weights @ rotations.reshape(len(bones), 9)).reshape(-1, 3, 3)
            dot = np.einsum("fi,fij,fj->f", current, expected, rest)
            assert np.all(dot > 0.), (frame, obj.name, "reversed face", dot.argmin())
            assert np.all(np.linalg.norm(current, axis=1) > 1e-10), (frame, obj.name, "collapse")
        assert scene.objects["BlinkL"].hide_render == scene.objects["BlinkR"].hide_render
    for marker, prop in [("Tool", "Terminal"), ("Reply", "Notebook"), ("Reply", "Pencil")]:
        scene.frame_set(scene.timeline_markers[marker].frame + 55)
        assert not scene.objects[prop].hide_render, (marker, prop)
    print(f"Checked {len(data)} skinned meshes through {scene.frame_end} frames")


def check_export(scene, path, layout, buffers):
    build = runpy.run_path(str(SOURCES / "export.py"))["build"]
    original = (PROJECT / path).read_bytes()
    assert build(scene, path, layout, buffers) == original
    # A weight paint edit must reach the GLB, even while viewing a posed frame.
    obj = scene.objects["ReachL"]
    top = obj.vertex_groups["ArmL"]
    lower = obj.vertex_groups["ForearmL"]
    index = next(v.index for v in obj.data.vertices
                 if any(g.group == top.index and g.weight == 1. for g in v.groups))
    top.add([index], .75, "REPLACE")
    try:
        build(scene, path, layout, buffers)
    except ValueError as error:
        assert "Normalize" in str(error)
    else:
        raise AssertionError("Exporter accepted an unnormalized weight")
    lower.add([index], .25, "REPLACE")
    assert build(scene, path, layout, buffers) != original


def main():
    bpy.ops.wm.open_mainfile(filepath=str(SOURCES / "Hermes.blend"), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    (path, (layout, buffers)), = json.loads(zlib.decompress(scene["export_bindings"])).items()
    assert path == "tests/game/fixtures/messenger_art/hermes_weighted.glb" and "animations" not in layout
    meshes = [obj for obj in scene.objects if obj.get("export_file") == path]
    check_timeline(scene, meshes)
    check_export(scene, path, layout, buffers)
    print("Hermes topology, motion and weight export passed")


if __name__ == "__main__":
    main()
