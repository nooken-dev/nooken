"""Fit the Tripo Rabbit body, sweater, trousers and shoes to a shared skin."""

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree


PARTS = ("body", "sweater", "trousers", "shoes")
SOURCE_HEIGHTS = (0., .05664, .14648, .25195, .44336, 1.)
ISLAND_HEIGHTS = (.007, .104, .260, .444, .864, 1.94)
FACE = ((211, 209, 32, 28, -.19), (300, 209, 33, 28, .16), "a774ab", "bb8ab0", .06)


def crew_point(point):
    return np.array((point.y, point.z, point.x))


def load_scan(file_type, root, temp, part):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(root / (part + ".glb")))
    bpy.ops.object.select_all(action="DESELECT")
    mesh, = [obj for obj in bpy.context.scene.objects if obj.type == "MESH" and len(obj.data.vertices) > 80]
    mesh.select_set(True)
    rig = mesh.find_armature()
    joints = {}
    if rig:
        rig.select_set(True)
        rig.data.pose_position = "REST"
        for bone in rig.data.bones:
            joints[bone.name.split(":")[-1]] = crew_point(rig.matrix_world @ bone.head_local)
    plain = temp / (part + ".glb")
    bpy.ops.export_scene.gltf(filepath=str(plain), export_format="GLB", use_selection=True,
                              export_animations=False)
    return file_type(plain), joints


def shape(file):
    primitive, = file.doc["meshes"][0]["primitives"]
    attrs = primitive["attributes"]
    points = file.coords(attrs["POSITION"], 3)[:, [2, 1, 0]].astype(float)
    normals = file.coords(attrs["NORMAL"], 3)[:, [2, 1, 0]].astype(float)
    points[:, 0] *= -1
    normals[:, 0] *= -1
    uv = file.coords(attrs["TEXCOORD_0"], 2)
    faces = file.coords(primitive["indices"], 1).reshape(-1, 3)
    return points, normals, uv, faces


def fit_body(points, center):
    fitted = points.copy()
    fitted[:, 0] = (points[:, 0] - center) * 2.13
    fitted[:, 1] = np.interp(points[:, 1], SOURCE_HEIGHTS, ISLAND_HEIGHTS)
    fitted[:, 2] = points[:, 2] * 1.94 - .014
    return fitted


def body_normals(normals, source):
    slopes = np.diff(ISLAND_HEIGHTS) / np.diff(SOURCE_HEIGHTS)
    scale = np.interp(source[:, 1], np.convolve(SOURCE_HEIGHTS, [.5, .5], mode="valid"), slopes)
    normals /= np.column_stack((np.full(len(source), 2.13), scale, np.full(len(source), 1.94)))
    return normals / np.linalg.norm(normals, axis=1, keepdims=True)


def source_skin(binder, file, points):
    doc = file.doc
    skin, = doc["skins"]
    attrs = doc["meshes"][0]["primitives"][0]["attributes"]
    indices = file.coords(attrs["JOINTS_0"], 4)
    weights = file.coords(attrs["WEIGHTS_0"], 4)
    names = [doc["nodes"][i]["name"].split(":")[-1] for i in skin["joints"]]
    hips = binder.JOINTS.index("Body")
    head = binder.JOINTS.index("Head")
    native = np.zeros((len(points), 18))
    for i, name in enumerate(names):
        target = "Body"
        if name.startswith(("Neck", "Head")):
            target = "Head"
        for source_side, side in (("Left", "R"), ("Right", "L")):
            if not name.startswith(source_side):
                continue
            joint = name[len(source_side):]
            for prefix, driver in (("ForeArm", "Forearm"), ("Arm", "Arm"), ("Hand", "Hand"),
                                   ("UpLeg", "Thigh"), ("Leg", "Calf"), ("Foot", "Foot"), ("Toe", "Foot")):
                if joint.startswith(prefix):
                    target = driver + side
                    break
        native[:, binder.JOINTS.index(target)] += (weights * (indices == i)).sum(axis=1)
    y = points[:, 1]
    rigid = binder.smooth(.870, .949, y)
    native *= (1. - rigid)[:, None]
    ears = binder.smooth(1.445, 1.66, y) * binder.smooth(.06, .14, abs(points[:, 0]))
    native[:, head] += rigid * (1. - ears)
    native[:, binder.JOINTS.index("EarL")] += rigid * ears * (points[:, 0] < 0.)
    native[:, binder.JOINTS.index("EarR")] += rigid * ears * (points[:, 0] >= 0.)
    native[native.sum(axis=1) < .01, hips] = 1.
    return native


def stretch(points, normals, scale, shift):
    points = points * scale + shift
    normals = normals / scale
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    return points, normals


def garment(binder, part, points, normals):
    lo = points.min(axis=0)
    hi = points.max(axis=0)
    center = (lo + hi) / 2
    if part == "sweater":
        scale = np.array((.640, .386 / (hi[1] - lo[1]), .710))
        points, normals = stretch(points, normals, scale, (0., .487 - lo[1] * scale[1], -.013))
        # The separate sweater reference tips its collar back slightly.
        points[:, 2] += .054 * binder.smooth(.739, .864, points[:, 1])
        return points, normals
    if part == "trousers":
        scale = np.array((.455, .444, .352)) / (hi - lo)
        shift = (-center[0] * scale[0], .129 - lo[1] * scale[1], -center[2] * scale[2])
        return stretch(points, normals, scale, shift)
    scale = np.array((.200, .127, .269)) / (hi - lo)
    shift = (-center[0] * scale[0], -lo[1] * scale[1], .017 - center[2] * scale[2])
    return stretch(points, normals, scale, shift)


def garment_weights(body, faces, weights, fabric):
    tree = BVHTree.FromPolygons(body.tolist(), faces.tolist(), all_triangles=True)
    result = np.empty((len(fabric), weights.shape[1]))
    for i, point in enumerate(fabric):
        hit, _, face, _ = tree.find_nearest(Vector(point))
        ids = faces[face]
        a, b, c = body[ids]
        ab, ac = b - a, c - a
        point = np.asarray(hit) - a
        aa, ad, dd = ab @ ab, ab @ ac, ac @ ac
        det = aa * dd - ad * ad
        if det < 1e-15:
            result[i] = weights[ids].mean(axis=0)
            continue
        v = (dd * (point @ ab) - ad * (point @ ac)) / det
        w = (aa * (point @ ac) - ad * (point @ ab)) / det
        bary = np.maximum(0., [1. - v - w, v, w])
        result[i] = bary @ weights[ids] / bary.sum()
    return result


def sweater_skin(binder, points, faces, pivots):
    skin = np.zeros((len(points), 18))
    skin[:, 0] = 1.
    x, y, _ = points.T
    # Locate the actual sleeve cuffs on the sweater mesh. Keep the panels
    # below the armholes with the torso even when a paw swings past them.
    reach = binder.arm_distances(points, faces, (.315, .708, .0))
    for side, sign, distances in zip(("L", "R"), (-1., 1.), reach):
        shoulder, elbow = pivots["Arm" + side], pivots["Forearm" + side]
        axis = (elbow - shoulder) / np.linalg.norm(elbow - shoulder)
        cuff = binder.smooth(-.034, .053, (points - elbow) @ axis)
        sleeve = (1. - binder.smooth(.088, .171, distances)) * (x * sign > 0.)
        sleeve *= binder.smooth(.176, .235, abs(x)) * binder.smooth(.605, .644, y)
        skin[:, 0] -= sleeve
        skin[:, binder.JOINTS.index("Arm" + side)] = sleeve * (1. - cuff)
        skin[:, binder.JOINTS.index("Forearm" + side)] = sleeve * cuff
    return skin


def exposed_body(points, faces, pivots, weights):
    centers = points[faces].mean(axis=1)
    x, y, _ = centers.T
    head = (y > .875) | ((y > .779) & (abs(x) < .122))
    arms = np.zeros(len(faces), dtype=bool)
    for side in ("L", "R"):
        shoulder, elbow = pivots["Arm" + side], pivots["Forearm" + side]
        span = elbow - shoulder
        along = ((points - shoulder) @ span) / (span @ span)
        offset = 6 if side == "L" else 9
        inside_arm = weights[faces, offset:offset + 3].sum(axis=2).mean(axis=1) > .49
        arms |= (along[faces].min(axis=1) > .78) & inside_arm & (x * shoulder[0] > 0.)
    return faces[head | arms]


def line_body(binder, body, weights, pivots):
    points = body.copy()
    skin = weights.copy()
    y = body[:, 1]
    # Keep the skin continuous through the openings and give the hidden
    # section room under the cuff even when the two layers rotate.
    for side, offset in (("L", 6), ("R", 9)):
        shoulder, elbow = pivots["Arm" + side], pivots["Forearm" + side]
        span = elbow - shoulder
        along = ((body - shoulder) @ span) / (span @ span)
        axis = shoulder + along[:, None] * span
        arm = weights[:, offset:offset + 3].sum(axis=1)
        tuck = .88 * binder.smooth(.28, .61, arm) * (1. - binder.smooth(.89, 1.34, along))
        points -= (body - axis) * tuck[:, None]
        # Give the buried end of the arm the same hinge as the knitted
        # cuff. The scan's shoulder weights can pull that edge out sideways.
        match = (1. - binder.smooth(1.14, 1.50, along)) * (along > .72)
        match *= (body[:, 0] * shoulder[0] > 0.) * (arm > .32)
        cuff = binder.smooth(-.034, .053, (body - elbow) @ (span / np.linalg.norm(span)))
        skin *= 1. - match[:, None]
        skin[:, offset] += match * (1. - cuff)
        skin[:, offset + 1] += match * cuff
    neck = binder.smooth(.765, .82, y) * (1. - binder.smooth(.852, .914, y))
    points[:, 0] *= 1. - .24 * neck
    points[:, 2] *= 1. - .23 * neck
    under_collar = 1. - binder.smooth(.783, .829, y)
    points[:, 0] *= 1. - .25 * under_collar * (abs(body[:, 0]) < .125)
    points[:, 2] *= 1. - .45 * under_collar * (abs(body[:, 0]) < .125)
    return points, skin


def ankle_skin(binder, points):
    weights = np.zeros((len(points), 18))
    heel = 1. - binder.smooth(.108, .195, points[:, 1])
    for side, sign in (("L", -1.), ("R", 1.)):
        same = points[:, 0] * sign > 0.
        weights[:, binder.JOINTS.index("Foot" + side)] = heel * same
        weights[:, binder.JOINTS.index("Calf" + side)] = (1. - heel) * same
    return weights


def ankle_lining(points, uv, start):
    """Continue the visible skin inside the two independently moving hems."""
    count = 24
    angle = np.arange(count) * (2. * np.pi / count)
    x, z = np.cos(angle), np.sin(angle)
    levels = ((.074, .037, .047), (.108, .048, .054), (.133, .049, .053),
              (.157, .043, .046), (.190, .032, .036))
    coords, normals, mapped, faces = [], [], [], []
    for sign in (-1., 1.):
        side = len(coords) + start
        swatch = np.argmin(np.linalg.norm(points - (sign * .112, .155, .076), axis=1))
        for h, rx, rz in levels:
            coords.extend(np.column_stack((sign * .112 + rx * x, np.full(count, h), -.028 + rz * z)))
            normals.extend(np.column_stack((x, np.zeros(count), z)))
            mapped.extend([uv[swatch]] * count)
        for row in range(len(levels) - 1):
            for i in range(count):
                a = side + row * count + i
                b = side + row * count + (i + 1) % count
                faces.extend(((a, a + count, b + count), (a, b + count, b)))
    return np.array(coords), np.array(normals), np.array(mapped), np.array(faces)


def texture(file, source, name):
    doc = source.doc
    info = doc["materials"][0]["pbrMetallicRoughness"]["baseColorTexture"]
    original = doc["images"][doc["textures"][info["index"]]["source"]]
    view = doc["bufferViews"][original["bufferView"]]
    start = view.get("byteOffset", 0)
    while len(file.data) % 4:
        file.data.append(0)
    file.doc["bufferViews"].append({"buffer": 0, "byteOffset": len(file.data),
                                    "byteLength": view["byteLength"]})
    file.data.extend(source.data[start:start + view["byteLength"]])
    file.doc["images"].append({"mimeType": original["mimeType"],
                               "bufferView": len(file.doc["bufferViews"]) - 1})
    file.doc["textures"].append({"source": len(file.doc["images"]) - 1})
    file.doc["materials"].append({"name": name, "doubleSided": True,
        "pbrMetallicRoughness": {"baseColorTexture": {"index": len(file.doc["textures"]) - 1},
                                 "roughnessFactor": .74, "metallicFactor": 0.}})
    return len(file.doc["materials"]) - 1


def surface(binder, file, source, name, data, weights, coat, expressions=None):
    points, normals, uv, faces = data
    used, indices = np.unique(faces, return_inverse=True)
    joints, skin = binder.pack_skin(weights[used])
    coords, pigment, morphs = expressions or (np.zeros_like(uv), np.zeros_like(points), [])
    attrs = {key: file.add(value.astype(dtype), form, component, bounds=key == "POSITION")
             for key, value, dtype, form, component in (
        ("POSITION", points[used], "<f4", "VEC3", 5126), ("NORMAL", normals[used], "<f4", "VEC3", 5126),
        ("TEXCOORD_0", uv[used], "<f4", "VEC2", 5126), ("TEXCOORD_1", coords[used], "<f4", "VEC2", 5126),
        ("COLOR_0", np.column_stack((pigment, coat))[used], "<f4", "VEC4", 5126),
        ("JOINTS_0", joints, "<u2", "VEC4", 5123), ("WEIGHTS_0", skin, "<f4", "VEC4", 5126))}
    if morphs:
        targets = [{key: file.add(delta[used].astype("<f4"), "VEC3", bounds=key == "POSITION")
                    for key, delta in morph.items()} for morph in morphs]
    else:
        empty = len(file.doc["accessors"])
        file.doc["accessors"].append({"componentType": 5126, "count": len(used), "type": "VEC3",
                                      "min": [0., 0., 0.], "max": [0., 0., 0.]})
        targets = [{"POSITION": empty, "NORMAL": empty}] * 4
    return {"attributes": attrs, "targets": targets, "material": texture(file, source, name),
            "indices": file.add(indices.reshape(-1).astype("<u4"), "SCALAR", 5125)}


def motion_tracks(root, output, joints):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(root / "body.glb"))
    rig, = [obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE"]
    driver = rig.animation_data
    for track in driver.nla_tracks:
        track.mute = True
    scene = bpy.context.scene

    def pose(name, rest=False):
        bone = rig.pose.bones["mixamorig:" + name]
        point = bone.bone.head_local if rest else bone.head
        return Vector(crew_point(rig.matrix_world @ point))

    for title, action, timeline, duration in (
            ("wave", "wave_goodbye_01", (56, 112), 1.4),
            ("walk", "walk", (5, 31), 1.0)):
        driver.action = bpy.data.actions[action]
        tracks = []
        for source, side in (("Right", "L"), ("Left", "R")):
            if title == "wave" and side == "L":
                continue
            names = [source + name for name in ("Arm", "ForeArm", "Hand", "HandMiddle1")]
            rest = [Vector(joints[part + side]) for part in ("Arm", "Forearm", "Hand")]
            rest.append(rest[-1] + (pose(names[3], True) - pose(names[2], True)) * 2.)
            keys = [[], [], []]
            for i, frame in enumerate(np.linspace(*timeline, 37)):
                scene.frame_set(int(frame), subframe=float(frame % 1.))
                p = [pose(name) for name in names]
                raw = [(b - a).normalized() for a, b in zip(p, p[1:])]
                if title == "wave":
                    # Open the original gesture's plane to clear the cheek
                    # and retain its timing without the source's root motion.
                    raw[0] = (raw[0] + Vector((.44, -.22, .0))).normalized()
                    raw[1] = (raw[1] + Vector((.21, .36, -.08))).normalized()
                turns = [(b - a).normalized().rotation_difference(direction)
                         for a, b, direction in zip(rest, rest[1:], raw)]
                local = (turns[0], turns[0].inverted() @ turns[1], turns[1].inverted() @ turns[2])
                time = duration * i / 36.
                for channel, turn in zip(keys, local):
                    channel.extend((time, 1., turn.x, turn.y, turn.z, turn.w))
            path = "Body"
            for part, channel in zip(("Arm", "Forearm", "Hand"), keys):
                path += "/" + part + side
                tracks.append((path, channel))
        lines = ['[gd_resource type="Animation" format=3]', '', '[resource]',
                 f'resource_name = "Tripo Rabbit {title.title()}"', f'length = {duration}']
        for i, (path, values) in enumerate(tracks):
            lines.extend((f'tracks/{i}/type = "rotation_3d"', f'tracks/{i}/path = NodePath("{path}")',
                          f'tracks/{i}/interp = 1',
                          f'tracks/{i}/keys = PackedFloat32Array(' + ", ".join(f"{v:.7g}" for v in values) + ")"))
        (output.parent / ("rabbit_" + title + ".tres")).write_text(
            "\n".join(lines) + "\n", encoding="utf-8", newline="\n")


def build(binder, root, temp, output):
    loaded = {part: load_scan(binder.Gltf, root, temp, part) for part in PARTS}
    source, bones = loaded["body"]
    raw, normals, uv, faces = shape(source)
    center = bones["Hips"][0]
    body = fit_body(raw, center)
    weights = source_skin(binder, source, body)
    pivots = {}
    for native, side in (("Left", "R"), ("Right", "L")):
        for joint, fitted in (("Arm", "Arm"), ("ForeArm", "Forearm"), ("Hand", "Hand")):
            pivots[fitted + side], = fit_body(bones[native + joint][None], center)
        pivots["ShoulderBlend" + side] = pivots["Arm" + side]
        pivots["ElbowBlend" + side] = pivots["Forearm" + side]
        pivots["WristBlend" + side] = pivots["Hand" + side]
    normals = body_normals(normals, raw)
    eye_uv, lid, blink = binder.eyelids("rabbit", body, normals, FACE)
    raw_gltf = raw[:, [2, 1, 0]].copy()
    raw_gltf[:, 2] *= -1
    flat = np.zeros_like(body)
    mouth = [{"POSITION": delta, "NORMAL": flat}
             for delta in binder.mouth_expressions("rabbit", raw_gltf, body, (.558,))]
    file = binder.Gltf(temp / "body.glb")
    file.data.clear()
    doc = file.doc
    doc.clear()
    doc.update(asset={"version": "2.0", "generator": "Nooken layered Rabbit / Tripo"},
               accessors=[], buffers=[{}], bufferViews=[], materials=[], images=[], textures=[])
    exposed = exposed_body(body, faces, pivots, weights)
    skin_body, bare_skin = line_body(binder, body, weights, pivots)
    ankles, cuff_normals, ankle_uv, cuff_faces = ankle_lining(body, uv, len(body))
    body_shape = (np.vstack((skin_body, ankles)), np.vstack((normals, cuff_normals)),
                  np.vstack((uv, ankle_uv)), np.vstack((exposed, cuff_faces)))
    face_uv = np.vstack((eye_uv, np.zeros_like(ankle_uv)))
    pigment = np.vstack((lid, np.zeros_like(ankles)))
    morphs = [{key: np.vstack((value, np.zeros_like(ankles))) for key, value in morph.items()}
              for morph in blink + mouth]
    primitives = [surface(binder, file, source, "Rabbit body",
                  body_shape, np.vstack((bare_skin, ankle_skin(binder, ankles))),
                  np.zeros(len(skin_body) + len(ankles)), (face_uv, pigment, morphs))]
    for part in PARTS[1:]:
        source = loaded[part][0]
        points, normals, uv, triangles = shape(source)
        points, normals = garment(binder, part, points, normals)
        coat = np.zeros(len(points))
        if part == "shoes":
            weights_shoes = np.zeros((2 * len(points), len(binder.JOINTS) - 6))
            for i, side in enumerate(("R", "L")):
                weights_shoes[i * len(points):(i + 1) * len(points), binder.JOINTS.index("Foot" + side)] = 1.
            reflected = np.array((-1., 1., 1.))
            triangles = np.vstack((triangles, triangles[:, ::-1] + len(points)))
            points = np.vstack((points + (.112, 0., 0.), points * reflected - (.112, 0., 0.)))
            normals = np.vstack((normals, normals * reflected))
            uv = np.vstack((uv, uv))
            coat = np.zeros(len(points))
            skin = weights_shoes
        elif part == "sweater":
            skin = sweater_skin(binder, points, triangles, pivots)
            coat = 1. - binder.smooth(.824, .862, points[:, 1])
        else:
            skin = garment_weights(body, faces, weights, points)
            skin[:, 1:12] = 0.
            skin[skin.sum(axis=1) < .001, 0] = 1.
            skin /= skin.sum(axis=1, keepdims=True)
            cuff = (1. - binder.smooth(.153, .212, points[:, 1]))[:, None]
            skin = skin * (1. - cuff) + ankle_skin(binder, points) * cuff
        primitives.append(surface(binder, file, source, part.title(), (points, normals, uv, triangles), skin, coat))
    joints, inverse = binder.skin_at(file, pivots)
    ids = list(range(2, 2 + len(joints)))
    doc["nodes"] = [{"name": "Regenerated", "mesh": 0, "skin": 0}, {"name": "Bind", "children": ids}, *joints]
    doc["meshes"] = [{"primitives": primitives, "name": "Layered Rabbit",
                      "weights": [0.] * 4, "extras": {"targetNames": ["BlinkL", "BlinkR", "Smile", "Jaw"]}}]
    doc["scenes"] = [{"nodes": [0, 1]}]
    doc["scene"] = 0
    doc["skins"] = [{"name": "Crew / Tripo fit", "skeleton": 1, "joints": ids, "inverseBindMatrices": inverse}]
    file.write(output)
    motion_tracks(root, output, pivots)
