"""Fit the Tripo Rabbit body, sweater, trousers and shoes to a shared skin."""

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from rabbit_reduction import RabbitReduction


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
        scale = np.array((.720, .414 / (hi[1] - lo[1]), .770))
        points, normals = stretch(points, normals, scale, (0., .474 - lo[1] * scale[1], -.022))
        # The separate sweater reference tips its collar back slightly.
        points[:, 2] += .054 * binder.smooth(.739, .864, points[:, 1])
        return points, normals
    if part == "trousers":
        scale = np.array((.502, .430, .445)) / (hi - lo)
        shift = (-.005 - center[0] * scale[0], .145 - lo[1] * scale[1], -.037 - center[2] * scale[2])
        points, normals = stretch(points, normals, scale, shift)
        lower = 1. - binder.smooth(.222, .310, points[:, 1])
        points[:, 0] -= .023 * np.sign(points[:, 0]) * lower
        return points, normals
    scale = np.array((.237, .146, .301)) / (hi - lo)
    shift = (-center[0] * scale[0], -lo[1] * scale[1], .012 - center[2] * scale[2])
    return stretch(points, normals, scale, shift)


def fit_clearance(binder, tree, points, normals, faces, margin, fixed=None):
    """Ease cloth away from the intact scan while keeping the original seams."""
    welded, take, neighbors = binder.surface_paths(points, faces)
    protected = np.zeros(len(welded), dtype=bool)
    if fixed is not None:
        np.logical_or.at(protected, take, fixed)
    fitted = welded.copy()
    face_ids = take[faces]
    for _ in range(5):
        push = np.zeros_like(fitted)
        for i, point in enumerate(fitted):
            if protected[i]:
                continue
            hit, normal, _, _ = tree.find_nearest(Vector(point))
            outward = np.array(normal)
            shortage = margin - (point - np.array(hit)) @ outward
            push[i] = outward * np.clip(shortage, 0., .020)
        spread = np.array([push[[index for index, _ in ring]].mean(axis=0) if ring else push[i]
                           for i, ring in enumerate(neighbors)])
        fitted += np.where(protected[:, None], 0., .74 * push + .33 * spread)
    return fitted[take], fitted_normals(welded, fitted, face_ids, take, normals)


def fitted_normals(welded, fitted, face_ids, take, normals):
    # Apply the same adjustment on both sides of the UV seams.
    normal_change = np.zeros_like(welded)
    for sign, vertices in ((-1., welded), (1., fitted)):
        a, b, c = np.moveaxis(vertices[face_ids], 1, 0)
        corners = np.cross(b - a, c - a)
        corners /= np.maximum(1e-12, np.linalg.norm(corners, axis=1, keepdims=True))
        for i in range(3):
            np.add.at(normal_change, face_ids[:, i], sign * corners)
    counts = np.bincount(face_ids.ravel(), minlength=len(fitted))
    normals = normals + normal_change[take] / np.maximum(1, counts[take, None])
    return normals / np.maximum(1e-12, np.linalg.norm(normals, axis=1, keepdims=True))


def arm_chain(binder, points, pivots, side):
    shoulder, elbow, wrist = (pivots[name + side] for name in ("Arm", "Forearm", "Hand"))
    upper = (elbow - shoulder) / np.linalg.norm(elbow - shoulder)
    lower = (wrist - elbow) / np.linalg.norm(wrist - elbow)
    elbow_axis = (upper + lower) / np.linalg.norm(upper + lower)
    cuff = binder.smooth(-.058, .042, (points - elbow) @ elbow_axis)
    paw = binder.smooth(-.045, .034, (points - wrist) @ lower)
    return np.column_stack((1. - cuff, cuff * (1. - paw), cuff * paw))


def arm_skin(binder, points, faces, pivots, weights):
    # A geodesic band follows each arm across its shoulder. Distal vertices
    # use the same elbow and wrist cross sections, including both paw sides.
    x, y, _ = points.T
    for side, sign, distance in zip(("L", "R"), (-1., 1.),
                                     binder.arm_distances(points, faces, (.409, .485, .0))):
        first = binder.JOINTS.index("Arm" + side)
        band = slice(first, first + 3)
        original = weights[:, band].sum(axis=1)
        amount = (1. - binder.smooth(.312, .397, distance)) * (x * sign > 0.)
        amount *= binder.smooth(.163, .218, abs(x)) * (1. - binder.smooth(.826, .888, y))
        nearby = 1. - binder.smooth(.226, .319, distance)
        amount *= nearby + (1. - nearby) * binder.smooth(.12, .73, original)
        elbow, wrist = (pivots[name + side] for name in ("Forearm", "Hand"))
        forearm = (wrist - elbow) / np.linalg.norm(wrist - elbow)
        free = binder.smooth(.011, .053, (points - elbow) @ forearm)
        free *= (1. - binder.smooth(.196, .244, distance)) * (x * sign > 0.)
        amount = np.maximum(amount, free)
        weights[:, 0] += original
        weights[:, band] = 0.
        weights *= 1. - amount[:, None]
        weights[:, band] += arm_chain(binder, points, pivots, side) * amount[:, None]


def leg_skin(binder, points):
    x, y, _ = points.T
    weights = np.zeros((len(points), 18))
    foot = 1. - binder.smooth(.112, .170, y)
    thigh = binder.smooth(.211, .298, y)
    hips = binder.smooth(.307, .443, y)
    cross = .027 * binder.smooth(.203, .283, y) + .001
    right = binder.smooth(-cross, cross, x)
    weights[:, 0] = hips
    for side, amount in (("L", 1. - right), ("R", right)):
        first = binder.JOINTS.index("Thigh" + side)
        weights[:, first:first + 3] = np.column_stack((thigh, 1. - thigh - foot, foot)) * (
            amount * (1. - hips))[:, None]
    return weights


def clip_panel(polygon, plane, limit, sign=1.):
    clipped = []
    for a, b in zip(polygon, polygon[1:] + polygon[:1]):
        da, db = sign * (a[plane] - limit), sign * (b[plane] - limit)
        if da >= 0.:
            clipped.append(a)
        if (da < 0. < db) or (db < 0. < da):
            clipped.append(a + (b - a) * (da / (da - db)))
    return clipped


def knit_uv(points, bounds, band):
    """Use the main knit, violet rib and pink collar from the Tripo atlas."""
    x, y, z = points.T
    u = .711 + .23 * (x + .25 * z)
    v = .330 + .35 * (y - .637)
    rib = (band >= 1) & (band < 4)
    u[rib] = .548 + .21 * (x[rib] + .33 * z[rib])
    v[rib] = .365 + .036 * np.clip(bounds[rib, band[rib]] / .029, .0, 1.)
    collar = band == 0
    u[collar] = .384 + .24 * (x[collar] + .21 * z[collar])
    v[collar] = .294 + .056 * np.clip(bounds[collar, 0] / .038, .0, 1.)
    return np.column_stack((u, v))


def shape_cuffs(binder, points, bounds, outer, inner, skin, pivots):
    """Fit each rim in the forearm's plane and carry the rim as one ring."""
    for column, side in ((2, "L"), (3, "R")):
        elbow, wrist = (pivots[name + side] for name in ("Forearm", "Hand"))
        axis = (wrist - elbow) / np.linalg.norm(wrist - elbow)
        cross = np.cross(axis, (0., 0., 1.))
        cross /= np.linalg.norm(cross)
        frame = np.column_stack((cross, np.cross(axis, cross)))
        plane = elbow + .066 * axis
        edge = bounds[:, column]
        rim = np.abs(edge) < .000002
        sleeve = (edge <= bounds.min(axis=1) + .000002) & (points[:, 0] * elbow[0] > 0.)
        fit = (1. - binder.smooth(.009, .065, edge)) * sleeve
        profile = (points - plane) @ frame
        lo, hi = profile[rim].min(axis=0), profile[rim].max(axis=0)
        center = (lo + hi) / 2.
        extent = (hi - lo) / 2.
        radial = (profile - center) / extent
        radius = np.linalg.norm(radial, axis=1)
        direction = radial / np.maximum(.001, radius[:, None])
        extent *= max(1., np.quantile(radius[rim], .97))
        rim_center = plane - edge[:, None] * axis + center @ frame.T
        for garment, clearance in ((outer, .023), (inner, .008)):
            rounded = rim_center + (direction * (extent + clearance)) @ frame.T
            garment += (rounded - garment) * fit[:, None]
        skin *= 1. - fit[:, None]
        skin[:, binder.JOINTS.index("Forearm" + side)] += fit


def sweater_fit(binder, reference, body, body_faces, body_normals, body_skin, pivots):
    """Build a single double-walled garment with physical neck, cuff and hem rims."""
    _, first, sewn = np.unique(body.round(6), axis=0, return_index=True, return_inverse=True)
    body = body[first]
    body_faces = sewn[body_faces]
    body_faces = body_faces[(body_faces[:, 0] != body_faces[:, 1]) &
                            (body_faces[:, 1] != body_faces[:, 2]) & (body_faces[:, 2] != body_faces[:, 0])]
    body_normals, body_skin = body_normals[first], body_skin[first]
    _, y, z = body.T
    cuffs = []
    for side, distance in zip(("L", "R"), binder.arm_distances(body, body_faces, (.409, .485, .0))):
        elbow, wrist = (pivots[name + side] for name in ("Forearm", "Hand"))
        axis = (wrist - elbow) / np.linalg.norm(wrist - elbow)
        limit = .066 - (body - elbow) @ axis
        torso = binder.smooth(.236, .337, distance)
        cuffs.append(limit * (1. - torso) + .18 * torso)
    bounds = np.column_stack((.866 - .085 * z - y, y - .477, *cuffs))
    verts = np.column_stack((body, body_normals, body_skin, bounds))
    bands = (.034, .023, .028, .028)
    samples, triangles = [], []
    planes = range(-len(bands), 0)
    for face in body_faces[(bounds[body_faces].max(axis=1) > 0.).all(axis=1)]:
        panel = list(verts[face])
        for plane in planes:
            panel = clip_panel(panel, plane, 0.)
        regions = [(panel, len(bands))]
        for band, plane in enumerate(planes):
            split = []
            for polygon, prior in regions:
                inside = clip_panel(polygon, plane, bands[band], -1.)
                outside = clip_panel(polygon, plane, bands[band])
                if len(inside) >= 3:
                    split.append((inside, min(prior, band)))
                if len(outside) >= 3:
                    split.append((outside, prior))
            regions = split
        for polygon, band in regions:
            start = len(samples)
            samples.extend([np.append(point, band) for point in polygon])
            triangles.extend((start, start + i, start + i + 1) for i in range(1, len(polygon) - 1))
    data, ids = np.unique(np.array(samples).round(6), axis=0, return_inverse=True)
    faces = ids[triangles]
    points, normals, skin = data[:, :3], data[:, 3:6], data[:, 6:-5].copy()
    torso = 1. - binder.smooth(.554, .592, points[:, 1])
    skin *= 1. - torso[:, None]
    skin[:, 0] += torso
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    edge = data[:, -5:-1].min(axis=1)
    rib = .008 * np.exp(-((edge - .018) / .014) ** 2)
    loft = np.array([reference.find_nearest(Vector(p), .11)[3] or .031 for p in points])
    around_arm = binder.smooth(.094, .196, abs(points[:, 0])) * binder.smooth(.515, .609, points[:, 1])
    around_arm *= 1. - binder.smooth(.763, .848, points[:, 1])
    allowance = (.31 * np.minimum(.055, loft) + .031 * around_arm) * binder.smooth(.004, .049, edge)
    outer = points + normals * (.024 + allowance + rib)[:, None]
    inner = points + normals * .010
    shape_cuffs(binder, points, data[:, -5:-1], outer, inner, skin, pivots)
    uv = knit_uv(points, data[:, -5:-1], data[:, -1].astype(int))
    coat = (data[:, -1] != 0.).astype(float)
    return seal_knit(outer, inner, normals, uv, faces, skin, coat)


def seal_knit(outer, inner, normals, uv, faces, skin, coat):
    """Join both walls at the real openings, across UV seams."""
    _, welded = np.unique(outer.round(6), axis=0, return_inverse=True)
    corners = welded[faces]
    keep = (corners[:, 0] != corners[:, 1]) & (corners[:, 1] != corners[:, 2]) & (corners[:, 2] != corners[:, 0])
    faces = faces[keep]
    edges = np.vstack((faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]))
    _, first, counts = np.unique(np.sort(welded[edges], axis=1), axis=0, return_index=True, return_counts=True)
    rim = edges[first[counts == 1]]
    a, b = rim.T
    count = len(outer)
    wall = np.vstack((np.column_stack((b, a, a + count)), np.column_stack((b, a + count, b + count))))
    faces = np.vstack((faces, faces[:, ::-1] + count, wall))
    return (np.vstack((outer, inner)), np.vstack((normals, -normals)), np.vstack((uv, uv)),
            faces, np.vstack((skin, skin)), np.tile(coat, 2))


def texture(reduction, file, source, part, name):
    doc = source.doc
    info = doc["materials"][0]["pbrMetallicRoughness"]["baseColorTexture"]
    original = doc["images"][doc["textures"][info["index"]]["source"]]
    view = doc["bufferViews"][original["bufferView"]]
    start = view.get("byteOffset", 0)
    atlas = reduction.atlas(part, source.data[start:start + view["byteLength"]], original["mimeType"])
    while len(file.data) % 4:
        file.data.append(0)
    file.doc["bufferViews"].append({"buffer": 0, "byteOffset": len(file.data),
                                    "byteLength": len(atlas)})
    file.data.extend(atlas)
    file.doc["images"].append({"mimeType": "image/jpeg",
                               "bufferView": len(file.doc["bufferViews"]) - 1})
    file.doc["textures"].append({"source": len(file.doc["images"]) - 1})
    file.doc["materials"].append({"name": name,
        "pbrMetallicRoughness": {"baseColorTexture": {"index": len(file.doc["textures"]) - 1},
                                 "roughnessFactor": .74, "metallicFactor": 0.}})
    return len(file.doc["materials"]) - 1


def surface(binder, reduction, file, source, part, name, data, weights, coat, expressions=None):
    points, normals, uv, faces = data
    coords, pigment, morphs = expressions or (np.zeros_like(uv), np.zeros_like(points), [])
    joints, skin = binder.pack_skin(weights.copy())
    faces = reduction.apply(part, points, normals, uv, faces, joints, skin, morphs)
    used, first, indices = np.unique(faces, return_index=True, return_inverse=True)
    order = np.argsort(first)
    used = used[order]
    indices = np.argsort(order)[indices]
    attrs = {key: file.add(value.astype(dtype), form, component, bounds=key == "POSITION")
             for key, value, dtype, form, component in (
        ("POSITION", points[used], "<f4", "VEC3", 5126), ("NORMAL", normals[used], "<f4", "VEC3", 5126),
        ("TEXCOORD_0", uv[used], "<f4", "VEC2", 5126), ("TEXCOORD_1", coords[used], "<f4", "VEC2", 5126),
        ("COLOR_0", np.column_stack((pigment, coat))[used], "<f4", "VEC4", 5126),
        ("JOINTS_0", joints[used], "<u2", "VEC4", 5123), ("WEIGHTS_0", skin[used], "<f4", "VEC4", 5126))}
    if morphs:
        targets = [{key: file.add(delta[used].astype("<f4"), "VEC3", bounds=key == "POSITION")
                    for key, delta in morph.items()} for morph in morphs]
    else:
        empty = len(file.doc["accessors"])
        file.doc["accessors"].append({"componentType": 5126, "count": len(used), "type": "VEC3",
                                      "min": [0., 0., 0.], "max": [0., 0., 0.]})
        targets = [{"POSITION": empty, "NORMAL": empty}] * 4
    return {"attributes": attrs, "targets": targets, "material": texture(reduction, file, source, part, name),
            "indices": file.add(indices.reshape(-1).astype("<u2"), "SCALAR", 5123)}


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
            ("wave", "wave_goodbye_01", (68, 99), .92),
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
                    raw[0] = (raw[0] + Vector((.57, -.11, -.06))).normalized()
                    raw[1] = (raw[1] + Vector((.34, .36, -.08))).normalized()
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


def build(binder, root, temp, output, refresh_mesh=False):
    reduction = RabbitReduction(root / "runtime-mesh.npz", temp, refresh_mesh)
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
    legs = weights[:, 12:18].sum(axis=1)
    weights[:, 12:18] = 0.
    weights[:, 0] += legs
    below_hips = (1. - binder.smooth(.412, .448, body[:, 1])) * (
        1. - binder.smooth(.226, .303, abs(body[:, 0])))
    weights *= 1. - below_hips[:, None]
    weights += leg_skin(binder, body) * below_hips[:, None]
    arm_skin(binder, body, faces, pivots, weights)
    # A UV split on the same point has to follow exactly the same bones.
    welded, same_point = np.unique(body.round(6), axis=0, return_inverse=True)
    shared_skin = np.zeros((len(welded), weights.shape[1]))
    np.add.at(shared_skin, same_point, weights)
    weights = shared_skin[same_point] / np.bincount(same_point)[same_point, None]
    body_surface_normals = body_normals(normals, raw)
    eye_uv, lid, blink = binder.eyelids("rabbit", body, body_surface_normals, FACE)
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
    primitives = [surface(binder, reduction, file, source, "body", "Rabbit body",
                  (body, body_surface_normals, uv, faces), weights,
                  np.zeros(len(body)), (eye_uv, lid, blink + mouth))]
    body_tree = BVHTree.FromPolygons(body.tolist(), faces.tolist(), all_triangles=True)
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
            points = np.vstack((points + (.118, 0., 0.), points * reflected - (.124, 0., 0.)))
            normals = np.vstack((normals, normals * reflected))
            uv = np.vstack((uv, uv))
            coat = np.zeros(len(points))
            skin = weights_shoes
            points, normals = fit_clearance(binder, body_tree, points, normals, triangles, .008,
                                            fixed=points[:, 1] < .014)
            for shoe, sign in zip(np.split(points, 2), (1., -1.)):
                medial = sign * shoe[:, 0]
                gap = max(0., .006 - medial.min())
                shoe[:, 0] += sign * gap * (1. - binder.smooth(.020, .064, medial))
        elif part == "sweater":
            reference = BVHTree.FromPolygons(points.tolist(), triangles.tolist(), all_triangles=True)
            points, normals, uv, triangles, skin, coat = sweater_fit(
                binder, reference, body, faces, body_surface_normals, weights, pivots)
        else:
            points, normals = fit_clearance(binder, body_tree, points, normals, triangles, .023)
            skin = leg_skin(binder, points)
        primitives.append(surface(binder, reduction, file, source, part, part.title(), (points, normals, uv, triangles),
                                  skin, coat))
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
    reduction.save()
