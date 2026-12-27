"""Exercise Kitt's expression, grip and flight controls in a disposable Blender session."""
import json
from pathlib import Path
import runpy
import shutil
import struct
from tempfile import TemporaryDirectory
import zlib

import bpy
import numpy as np


SOURCES = Path(__file__).resolve().parents[2] / "assets/characters"


def unpack(payload):
    length = struct.unpack_from("<I", payload, 12)[0]
    doc = json.loads(payload[20:20 + length])
    blob = payload[28 + length:]
    views = []
    for view in doc["bufferViews"]:
        start = view.get("byteOffset", 0)
        views.append(blob[start:start + view["byteLength"]])
    return doc["accessors"], views


def channel(accessor, views):
    sparse = accessor.get("sparse")
    if not sparse:
        return np.frombuffer(views[accessor["bufferView"]], "<f4").reshape(-1, 3)
    indices = sparse["indices"]
    dtype = {5121: "u1", 5123: "<u2", 5125: "<u4"}[indices["componentType"]]
    rows = np.frombuffer(views[indices["bufferView"]], dtype)
    assert len(rows) == sparse["count"] and np.all(rows[1:] > rows[:-1])
    data = np.zeros((accessor["count"], 3), "<f4")
    data[rows] = np.frombuffer(views[sparse["values"]["bufferView"]], "<f4").reshape(-1, 3)
    return data


def check_shape(build, scene, part, name):
    obj = scene.objects[part]
    path = obj["landside_file"]
    doc, streams = json.loads(zlib.decompress(scene["landside_bindings"]))[path]
    mesh = doc["meshes"][next(n["mesh"] for n in doc["nodes"] if n["name"] == obj["landside_node"])]
    slot = mesh["extras"]["targetNames"].index(name)
    target = mesh["primitives"][0]["targets"][slot]
    position, normal = target["POSITION"], target["NORMAL"]
    baseline = build(scene, path, doc, streams)
    accessors, views = unpack(baseline)
    editable = set()
    for index in (position, normal):
        desc = accessors[index]
        if "sparse" in desc:
            editable.update(desc["sparse"][k]["bufferView"] for k in ("indices", "values"))
        else:
            editable.add(desc["bufferView"])

    offsets = channel(accessors[position], views)
    key = obj.data.shape_keys.key_blocks[name]
    # Edit an active vertex and then grow the sparse stream by moving a resting one.
    basis = key.relative_key.data
    lengths = [(point.co - ref.co).length for point, ref in zip(key.data, basis)]
    active = np.argmax(lengths)
    resting = lengths.index(0.)
    # A single cage vertex can occur in several texture islands. Locate every
    # exported copy by its bind-space position in the assembled mesh.
    attr = mesh["primitives"][0]["attributes"]["POSITION"]
    positions = channel(accessors[attr], views)
    for row in (int(active), int(resting)):
        point = key.data[row]
        original = point.co.copy()
        x, y, z = basis[row].co
        copies = np.linalg.norm(positions - [x, z, -y], axis=1) < 1e-6
        assert copies.any()
        try:
            point.co.z += 0.00002
            changed, data = unpack(build(scene, path, doc, streams))
            assert len(views) == len(data)
            assert all(a == b for i, (a, b) in enumerate(zip(views, data)) if i not in editable)
            expected = offsets.copy()
            expected[copies, 1] += point.co.z - original.z
            assert np.array_equal(channel(changed[position], data), expected)
            assert changed[position]["min"] == expected.min(axis=0).tolist()
            assert changed[position]["max"] == expected.max(axis=0).tolist()
            assert not np.array_equal(channel(changed[normal], data), channel(accessors[normal], views))
        finally:
            point.co = original
        assert build(scene, path, doc, streams) == baseline

    mesh["extras"]["targetNames"][slot] = "Unbound"
    try:
        build(scene, path, doc, streams)
    except ValueError as error:
        assert "Rebind" in str(error)
    else:
        raise AssertionError("A stale shape binding was accepted")
    print(f"Verified edits and byte-exact rollback on {part} / {name}")


def check_flight(build, scene):
    path = scene.objects["Head"]["landside_file"]
    doc, streams = json.loads(zlib.decompress(scene["landside_bindings"]))[path]
    take, = doc["animations"]
    curves = bpy.data.actions[take["name"]].layers[0].strips[0].channelbags[0].fcurves
    baseline = build(scene, path, doc, streams)
    _, views = unpack(baseline)
    for bone, prop, kind in (("Hips", "location", "translation"), ("Head", "rotation_quaternion", "rotation")):
        node = next(i for i, n in enumerate(doc["nodes"]) if n["name"] == "mixamorig_" + bone)
        track = next(c for c in take["channels"] if c["target"] == {"node": node, "path": kind})
        output = take["samplers"][track["sampler"]]["output"]
        view = doc["accessors"][output]["bufferView"]
        curve = curves.find(f'pose.bones["mixamorig:{bone}"].{prop}', index=1)
        key = curve.keyframe_points[len(curve.keyframe_points) // 3]
        value = key.co.y
        try:
            key.co.y += .03
            _, changed = unpack(build(scene, path, doc, streams))
            # A pose edit must leave the camera, expression cues and other limbs intact.
            assert [i for i, data in enumerate(changed) if data != views[i]] == [view]
            if kind == "rotation":
                quaternions = np.frombuffer(changed[view], "<f4").reshape(-1, 4)
                assert np.allclose(np.linalg.norm(quaternions, axis=1), 1.)
        finally:
            key.co.y = value
        assert build(scene, path, doc, streams) == baseline
    print("Verified independent GoThere edits and byte-exact rollback on Hips and Head")


if __name__ == "__main__":
    build = runpy.run_path(str(SOURCES / "export.py"))["build"]
    with TemporaryDirectory() as folder:
        copy = shutil.copyfile(SOURCES / "Kitt.blend", Path(folder) / "Kitt.blend")
        bpy.ops.wm.open_mainfile(filepath=str(copy), load_ui=False, use_scripts=False)
        check_shape(build, bpy.context.scene, "Head", "Laugh")
        check_shape(build, bpy.context.scene, "Arm and hand • L", "GripL")
        check_flight(build, bpy.context.scene)
