"""Pack the fitted Tripo parts into Kitt's existing island and travel draw calls."""
from collections import defaultdict

import bpy
import numpy as np
from mathutils import Quaternion, Vector


def _read(data, field, width, dtype=np.float32):
    values = np.empty((len(data), width), dtype)
    data.foreach_get(field, values.ravel())
    return values


def _unit(vectors):
    return vectors / np.maximum(np.linalg.norm(vectors, axis=1, keepdims=True), 1e-20)


def _normals(points, triangles):
    a, b, c = points[triangles].transpose(1, 0, 2)
    faces = _unit(np.cross(b - a, c - a))
    normals = np.zeros_like(points)
    for column in triangles.T:
        np.add.at(normals, column, faces)
    return _unit(normals), faces


def _weights(obj, bones):
    ids = np.zeros((len(obj.data.vertices), 4), np.uint8)
    values = np.zeros(ids.shape, np.float32)
    for i, vertex in enumerate(obj.data.vertices):
        groups = [entry for entry in vertex.groups if entry.weight > 0]
        if not 1 <= len(groups) <= 4:
            raise ValueError(f"{obj.name} vertex {i} needs 1 to 4 influences")
        for j, entry in enumerate(groups):
            ids[i, j] = bones[obj.vertex_groups[entry.group].name.replace(":", "_")]
            values[i, j] = entry.weight
    return ids, values / values.sum(axis=1, keepdims=True)


def _part(obj, origin, bones, targets):
    mesh = obj.data
    loops = _read(mesh.loops, "vertex_index", 1, np.int32).ravel()
    corners = _read(mesh.loop_triangles, "loops", 3, np.int32)
    faces = loops[corners]
    # Preserve which edge is a triangulation diagonal in the Gym. Use loop
    # numbers here, before UV seams and hard normals duplicate vertices.
    diagonals = []
    for tri, ring in zip(mesh.loop_triangles, corners):
        size = mesh.polygons[tri.polygon_index].loop_total
        if size not in (3, 4):
            raise ValueError(f"Unexpected {size}-gon on {obj.name}")
        opposite = 0 if size == 3 else next(k + 1 for k in range(3) if abs(ring[k-1] - ring[k-2]) == 2)
        diagonals.append(str(opposite))

    def coords(data):
        v = _read(data, "co", 3)[:, [0, 2, 1]]
        v[:, 2] *= -1
        return v - origin

    keys = mesh.shape_keys
    points = coords(keys.reference_key.data if keys else mesh.vertices)
    normals, face_normals = _normals(points, faces)
    original = _read(mesh.corner_normals, "vector", 3)[:, [0, 2, 1]]
    original[:, 2] *= -1
    original = _unit(original)
    # Split at texture seams and at the few sharply folded corners where
    # interpolating through the opposite face would give a backwards normal.
    uv = _read(mesh.uv_layers["Surface"].data, "uv", 2)[corners.ravel()]
    uv[:, 1] = 1 - uv[:, 1]
    dot = np.einsum("ijk,ik->ij", original[corners], face_normals)
    hard = np.where(dot <= .001, np.arange(len(faces))[:, None], -1).ravel()
    _, first, indices = np.unique(np.column_stack((faces.ravel(), uv, hard)), axis=0,
                                  return_index=True, return_inverse=True)
    vertices = faces.ravel()[first]
    sharp = hard[first] >= 0

    def split(n, fn):
        result = n[vertices]
        result[sharp] = fn[hard[first][sharp]]
        return result

    base_normals = original[corners.ravel()[first]]
    base_normals[sharp] = face_normals[hard[first][sharp]]
    attributes = dict(POSITION=points[vertices], NORMAL=base_normals, TEXCOORD_0=uv[first])
    if "Portrait" in mesh.uv_layers:
        portrait = _read(mesh.uv_layers["Portrait"].data, "uv", 2)[corners.ravel()]
        portrait[:, 1] = 1 - portrait[:, 1]
        attributes["TEXCOORD_1"] = portrait[first]
    if bones:
        ids, weights = _weights(obj, bones)
        attributes.update(JOINTS_0=ids[vertices], WEIGHTS_0=weights[vertices])
    for name in targets:
        if keys and name in keys.key_blocks:
            key = keys.key_blocks[name]
            if key.relative_key != keys.reference_key or key.vertex_group:
                raise ValueError(f"Use an unmasked Basis-relative target on {obj.name} / {name}")
            posed = coords(key.data)
            attributes[name, "POSITION"] = posed[vertices] - attributes["POSITION"]
            attributes[name, "NORMAL"] = split(*_normals(posed, faces)) - split(normals, face_normals)
        else:
            for semantic in ("POSITION", "NORMAL"):
                attributes[name, semantic] = np.zeros_like(attributes["POSITION"])
    return attributes, indices.ravel(), "".join(diagonals)


def _travel(scene, doc, buffers):
    """Keep the portal and expression cues, and sample the fitted rig's own action."""
    animation, = doc["animations"]
    action = bpy.data.actions[animation["name"]]
    bag, = action.layers[0].strips[0].channelbags
    curves = {(c.data_path, c.array_index): c for c in bag.fcurves}
    scale = scene.objects["Kitt"].matrix_world.to_scale().x
    fps = scene.render.fps / scene.render.fps_base
    for channel in animation["channels"]:
        target = channel["target"]
        node = doc["nodes"][target["node"]]
        if not node["name"].startswith("mixamorig_"):
            continue
        sampler = animation["samplers"][channel["sampler"]]
        times = doc["accessors"][sampler["input"]]
        out = doc["accessors"][sampler["output"]]
        frames = 1 + fps * np.frombuffer(buffers[times["bufferView"]], "<f4")
        bone = node["name"].replace("mixamorig_", "mixamorig:")
        path = target["path"]
        if path == "rotation":
            prop, width = "rotation_quaternion", 4
        elif path == "translation" and bone == "mixamorig:Hips":
            prop, width = "location", 3
        else:
            raise ValueError(f"Unexpected portal channel {bone} / {path}")
        key = f'pose.bones["{bone}"].{prop}'
        tracks = [curves[key, i] for i in range(width)]
        x, y, z, w = node["rotation"]
        rest = Quaternion((w, x, y, z))
        values = []
        for frame in frames:
            pose = [c.evaluate(float(frame)) for c in tracks]
            if path == "rotation":
                # Convert Blender's rest-relative WXYZ to glTF local XYZW.
                q = rest @ Quaternion(pose)
                if q.magnitude < 1e-6:
                    raise ValueError(f"Zero travel rotation on {bone} at frame {frame}")
                q.normalize()
                values.append((q.x, q.y, q.z, q.w))
            else:
                values.append(Vector(node["translation"]) + rest @ Vector(pose) * scale)
        data = np.array(values, dtype="<f4")
        if data.shape != (out["count"], width) or not np.isfinite(data).all():
            raise ValueError(f"Invalid travel animation on {bone}")
        buffers[out["bufferView"]] = data.tobytes()
        if "min" in out:
            out.update(min=data.min(axis=0).tolist(), max=data.max(axis=0).tolist())


def encode_parts(scene, path, doc, buffers, write_morph):
    _travel(scene, doc, buffers)
    # Bindings keep the original contact hulls and hidden accessories.
    groups = defaultdict(list)
    for obj in scene.objects:
        if obj.get("landside_file") == path:
            groups[obj["landside_node"]].append(obj)
    nodes = doc["nodes"]
    origins = {}
    for i, node in enumerate(nodes):
        for child in node.get("children", ()):
            origins[child] = i

    def origin(i):
        value = np.array(nodes[i].get("translation", [0, 0, 0]), np.float32)
        return value + origin(origins[i]) if i in origins else value

    for i, node in enumerate(nodes):
        parts = groups.pop(node["name"], [])
        if not parts:
            continue
        mesh = doc["meshes"][node["mesh"]]
        primitive, = mesh["primitives"]
        targets = mesh.get("extras", {}).get("targetNames", [])
        names = {key.name for obj in parts if obj.data.shape_keys
                 for key in obj.data.shape_keys.key_blocks[1:]}
        if names != set(targets):
            raise ValueError(f"Rebind the named shape keys on {mesh['name']}")
        bones = {}
        if "skin" in node:
            bones = {nodes[joint]["name"]: j for j, joint in enumerate(doc["skins"][node["skin"]]["joints"])}
        channels = defaultdict(list)
        count = 0
        for obj in sorted(parts, key=lambda part: part.name):
            attrs, indices, diagonal = _part(obj, origin(i), bones, targets)
            channels["diagonal"].append(diagonal)
            channels["indices"].append(indices + count)
            for name, values in attrs.items():
                channels[name].append(values)
            count += len(attrs["POSITION"])
        primitive.setdefault("extras", {})["diagonal"] = "".join(channels["diagonal"])
        if count > 65535:
            raise ValueError(f"{mesh['name']} exceeds the 16-bit vertex budget")
        for key, index in dict(primitive["attributes"], indices=primitive["indices"]).items():
            info = doc["accessors"][index]
            values = np.concatenate(channels[key])
            if not np.isfinite(values).all():
                raise ValueError(f"Invalid {key} on {mesh['name']}")
            info["count"] = len(values)
            if key == "POSITION":
                info.update(min=values.min(axis=0).tolist(), max=values.max(axis=0).tolist())
            dtype = {5121: "u1", 5123: "<u2", 5126: "<f4"}[info["componentType"]]
            buffers[info["bufferView"]] = values.astype(dtype).tobytes()
        for name, target in zip(targets, primitive.get("targets", ())):
            for key, index in target.items():
                doc["accessors"][index]["count"] = count
                write_morph(doc, buffers, index, np.concatenate(channels[name, key]), bounds=key == "POSITION")
    if groups:
        raise ValueError(f"Unknown Kitt parts {list(groups)}")
