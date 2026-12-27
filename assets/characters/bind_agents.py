"""Bind the textured Tripo references in the Blender masters to the crew rig."""

import argparse
import heapq
import json
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory

import bpy
import numpy as np


ROOT = Path(__file__).resolve().parents[2]
JOINTS = ("Body", "Head", "Tail", "EarL", "EarR", "Beak",
          "ArmL", "ForearmL", "HandL", "ArmR", "ForearmR", "HandR",
          "ThighL", "CalfL", "FootL", "ThighR", "CalfR", "FootR",
          "ShoulderBlendL", "ElbowBlendL", "WristBlendL",
          "ShoulderBlendR", "ElbowBlendR", "WristBlendR")
ARM_JOINTS = tuple((0, arm, arm + 1, arm + 2) for arm in (6, 9))
# Normalized scan heights for the neck and waist, then fitted top height,
# maximum head half-width, and normalized mouth center.
FITS = {
    "rabbit": (.44, .25, 1.94, .46, .543),
    "puffin": (.53, .25, 1.60, .48, .647),
    "fox": (.47, .26, 1.73, .50, .557),
    "owl": (.53, .25, 1.56, .47, .647),
    "axolotl": (.56, .26, 1.55, .71, .677),
    "red_panda": (.55, .26, 1.64, .48, .674),
    "otter": (.55, .26, 1.64, .44, .704),
    "hermes": (.52, .27, 1.485, .51, .636),
}
# Hand seed, shoulder reach along the surface, and the elbow and wrist
# centers measured in the fitted scan. Reflect the points for the left arm.
ARMS = {
    "rabbit": ((.388, .504, .015), .300, (.282, .553, -.011), (.329, .489, .001)),
    "puffin": ((.395, .548, .074), .264, (.264, .605, .028), (.322, .526, .031)),
    "fox": ((.382, .504, .029), .307, (.263, .565, .023), (.306, .504, .019)),
    "owl": ((.425, .519, .024), .313, (.286, .580, .019), (.355, .513, .025)),
    "axolotl": ((.388, .540, .027), .290, (.278, .600, .030), (.324, .543, .027)),
    "red_panda": ((.390, .528, .035), .292, (.265, .593, .034), (.320, .514, .036)),
    "otter": ((.392, .572, .033), .270, (.290, .628, .022), (.333, .564, .029)),
    "hermes": ((.351, .517, .098), .235, (.247, .558, .087), (.278, .509, .095)),
}
# Eye bounds in the 512px front orthographic fit (250 px per model unit).
# Each eye has its own center, radii and tilt. The swatches match the face
# directly above and below each eye in the baked artwork.
EYES = {
    "rabbit": ((200, 206, 36, 28, -.16), (313, 206, 37, 28, .16), "c18bbd", "dbadba", .045),
    "puffin": ((193, 199, 33, 34, -.19), (320, 200, 32, 34, .19), "f6dcb9", "f1d0ab", .035),
    "fox": ((208, 214, 34, 29, -.08), (305, 214, 34, 29, .08), "f8ede4", "f4e6d9", .055),
    "owl": ((207, 220, 38, 34, .23), (306, 221, 38, 33, -.20), "ffd9aa", "ffd5a5", .100),
    "axolotl": ((198, 216, 28, 27, -.24), (317, 216, 28, 27, .24), "ffb8bd", "ffaeb6", .045),
    "red_panda": ((216, 215, 24, 21, -.04), (298, 215, 24, 21, .04), "a44419", "a1431d", .125),
    "otter": ((205, 187, 29, 27, -.10), (310, 187, 27, 27, .10), "9c552a", "c28856", .070),
    "hermes": ((211, 258, 35, 24, -.10), (303, 257, 35, 24, .10), "ffcea8", "ffc297", .115),
}


def smooth(a, b, value):
    t = np.clip((value - a) / (b - a), 0., 1.)
    return t * t * (3. - 2. * t)


class Gltf:
    def __init__(self, path):
        contents = path.read_bytes()
        size, = struct.unpack_from("<I", contents, 12)
        self.doc = json.loads(contents[20:20 + size])
        self.data = bytearray(contents[28 + size:])

    def coords(self, slot, width):
        accessor = self.doc["accessors"][slot]
        view = self.doc["bufferViews"][accessor["bufferView"]]
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        dtype = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[accessor["componentType"]]
        assert "byteStride" not in view
        return np.frombuffer(self.data, dtype=dtype, offset=offset,
                             count=accessor["count"] * width).reshape(-1, width).copy()

    def add(self, values, shape, component=5126, bounds=False):
        while len(self.data) % 4:
            self.data.append(0)
        view = {"buffer": 0, "byteOffset": len(self.data), "byteLength": values.nbytes}
        index = len(self.doc["accessors"])
        accessor = {"bufferView": len(self.doc["bufferViews"]), "componentType": component,
                    "count": len(values), "type": shape}
        if bounds:
            accessor.update(min=values.min(axis=0).tolist(), max=values.max(axis=0).tolist())
        self.doc["bufferViews"].append(view)
        self.doc["accessors"].append(accessor)
        self.data.extend(values.tobytes())
        return index

    def replace(self, slot, values, bounds=False):
        accessor = self.doc["accessors"][slot]
        view = self.doc["bufferViews"][accessor["bufferView"]]
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        self.data[offset:offset + values.nbytes] = values.tobytes()
        if bounds:
            accessor.update(min=values.min(axis=0).tolist(), max=values.max(axis=0).tolist())

    def write(self, path):
        while len(self.data) % 4:
            self.data.append(0)
        self.doc["buffers"][0]["byteLength"] = len(self.data)
        data = json.dumps(self.doc, separators=(",", ":")).encode()
        data += b" " * (-len(data) % 4)
        header = struct.pack("<4sII", b"glTF", 2, 28 + len(data) + len(self.data))
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(header + struct.pack("<I4s", len(data), b"JSON") + data
                         + struct.pack("<I4s", len(self.data), b"BIN\0") + self.data)


def fit_surface(raw, profile, hermes):
    neck, waist, top, width, _ = profile
    pts = np.array(raw[:, [2, 1, 0]], dtype=np.float64)
    pts[:, 0] *= -1.
    x, y, z = pts.T
    head = y > neck + .045
    upper = (y > neck + .07) & (y < neck + .25)
    feet = y < .08
    z -= .5 * (np.quantile(z[upper], .04) + np.quantile(z[upper], .96))
    x -= .5 * (np.quantile(x[feet], .04) + np.quantile(x[feet], .96))
    sx = width / np.quantile(np.abs(x[head]), .997)
    sy = .68 if hermes else .864
    hip = .405 if hermes else .440
    x *= sx
    z *= top * .94
    yy = np.interp(y, (0., waist, neck, 1.), (0., hip, sy, top))
    dydy = np.interp(y, (0., waist, neck, 1.),
                     (hip / waist, (sy - hip) / (neck - waist),
                      (top - sy) / (1. - neck), (top - sy) / (1. - neck)))
    # Pull the A-pose inward below its sleeves. The lifted hands then follow
    # the same palms that already hold tools and touch keyboards.
    rest = smooth(.175, .32, np.abs(x)) * (1. - smooth(sy - .10, sy - .018, yy))
    rest *= smooth(.28 if hermes else .32, .44, yy)
    x *= 1. - .23 * rest
    return np.column_stack((x, yy, z)), (sx, dydy, top * .94)


def surface_paths(pts, triangles):
    # UV seams duplicate vertices. Weld them for the distance calculation.
    _, first, remap = np.unique(np.round(pts, 5), axis=0,
                                return_index=True, return_inverse=True)
    welded = pts[first]
    triangles = remap[triangles]
    edges = np.concatenate((triangles[:, [0, 1]], triangles[:, [1, 2]], triangles[:, [2, 0]]))
    edges = np.unique(np.sort(edges, axis=1), axis=0)
    lengths = np.linalg.norm(welded[edges[:, 0]] - welded[edges[:, 1]], axis=1)
    neighbors = [[] for _ in welded]
    for (a, b), distance in zip(edges, lengths):
        neighbors[a].append((b, distance))
        neighbors[b].append((a, distance))
    return welded, remap, neighbors


def arm_distances(pts, triangles, seed):
    welded, remap, neighbors = surface_paths(pts, triangles)
    for side in (-1., 1.):
        x, y, z = welded.T
        tip = ((side * x > seed[0] - .036) & (np.abs(y - seed[1]) < .122)
               & (np.abs(z - seed[2]) < .142))
        starts = np.flatnonzero(tip)
        if not len(starts):
            raise ValueError(f"No vertices near the hand at {seed}")
        distances = np.full(len(welded), 10.)
        distances[starts] = .021
        queue = [(distances[index], index) for index in starts]
        while queue:
            distance, index = heapq.heappop(queue)
            if distance > distances[index] or distance > .50:
                continue
            for neighbor, length in neighbors[index]:
                candidate = distance + length
                if candidate < distances[neighbor]:
                    distances[neighbor] = candidate
                    heapq.heappush(queue, (candidate, neighbor))
        yield distances[remap]


def shoulder_center(kind):
    fitted = {
        "hermes": (.215, .602, .093),
        "otter": (.248, .750, .014),
    }
    return np.array(fitted.get(kind, (.215, .710, .0)))


def vertex_bindings(kind, pts, triangles):
    x, y, z = pts.T
    az = np.abs(x)
    left = x < 0.
    hermes = kind == "hermes"
    neck_height = .68 if hermes else .86
    seed, reach, elbow_center, wrist_center = ARMS[kind]
    shoulder = shoulder_center(kind)
    elbow_center = np.array(elbow_center)
    wrist_center = np.array(wrist_center)
    upper_axis = elbow_center - shoulder
    upper_axis /= np.linalg.norm(upper_axis)
    lower_axis = wrist_center - elbow_center
    lower_axis /= np.linalg.norm(lower_axis)
    hinge_axis = upper_axis + lower_axis
    hinge_axis /= np.linalg.norm(hinge_axis)
    arm_points = np.column_stack((az, y, z))
    root = (arm_points - shoulder) @ upper_axis
    elbow = smooth(-.050, .050, (arm_points - elbow_center) @ hinge_axis)
    palm = smooth(-.042, .048, (arm_points - wrist_center) @ lower_axis)
    arms = []
    sleeves = np.zeros_like(x)
    hands = np.zeros_like(x)
    for side, distance in zip((left, ~left), arm_distances(pts, triangles, seed)):
        # Surface distance separates the arm from the waist. The band across
        # each hinge follows the limb axis and stays level around the cuff.
        influence = (1. - smooth(reach - .121, reach + .023, distance)) * side
        influence *= smooth(-.073, .102, root) * smooth(.130, .216, az)
        influence *= 1. - smooth(neck_height - .097, neck_height - .015, y)
        sleeves += influence
        hands += influence * palm
        arms.extend((influence * (1. - elbow), influence * elbow * (1. - palm),
                     influence * elbow * palm))
    leg = 1. - smooth(.366, .463, y)
    knee = 1. - smooth(.199, .299, y)
    ankle = 1. - smooth(.081, .146, y)
    head = smooth(neck_height - .022, neck_height + .040, y)
    tail = smooth(.155, .264, -z) * smooth(.125, .285, y) * (1. - smooth(.68, .82, y))
    ear = np.zeros_like(x)
    if kind in ("fox", "rabbit", "red_panda"):
        cutoff = {"fox": 1.35, "rabbit": 1.40, "red_panda": 1.36}[kind]
        ear = smooth(cutoff, cutoff + .20, y) * smooth(.12, .22, az)
    elif kind == "axolotl":
        ear = smooth(.34, .48, az) * head
    bill = np.zeros_like(x)
    if kind == "puffin":
        bill = smooth(.269, .453, z) * (1. - smooth(1.164, 1.286, y))
        bill *= smooth(.935, 1.035, y) * (1. - smooth(.133, .203, az))
    head_rigid = head * (1. - ear) * (1. - bill)
    below = (1. - head) * (1. - sleeves) * (1. - tail)
    weights = [below * (1. - leg), head_rigid, (1. - head) * (1. - sleeves) * tail,
               head * ear * left, head * ear * ~left, head * (1. - ear) * bill]
    weights.extend(arms)
    for side in (left, ~left):
        weights.extend((below * leg * side * (1. - knee),
                        below * leg * side * knee * (1. - ankle), below * leg * side * knee * ankle))
    joints, skin = pack_skin(np.column_stack(weights))
    coat = smooth(.382, .481, y) * (1. - smooth(neck_height - .021, neck_height + .035, y))
    coat *= (1. - hands) * (1. - tail)
    return joints, skin, coat


def pack_skin(full):
    midpoints = []
    for chain in ARM_JOINTS:
        for a, b in zip(chain, chain[1:]):
            # Place the shared portion on a halfway-rotated joint. This
            # keeps the sleeve round under flexion with standard GLTF skinning.
            shared = np.minimum(full[:, a], full[:, b])
            full[:, a] -= shared
            full[:, b] -= shared
            midpoints.append(shared * 2.)
    full = np.column_stack((full, *midpoints))
    joints = np.argsort(-full, axis=1)[:, :4]
    weights = np.take_along_axis(full, joints, axis=1)
    weights /= weights.sum(axis=1, keepdims=True)
    return joints.astype("<u2"), weights.astype("<f4")


def skin_joints(file, kind):
    _, _, elbow, wrist = ARMS[kind]
    shoulder = shoulder_center(kind)
    pivots = {}
    for side, sign in (("L", -1.), ("R", 1.)):
        pivots["Arm" + side] = (shoulder[0] * sign, *shoulder[1:])
        pivots["Forearm" + side] = (elbow[0] * sign, *elbow[1:])
        pivots["Hand" + side] = (wrist[0] * sign, *wrist[1:])
        pivots["ShoulderBlend" + side] = pivots["Arm" + side]
        pivots["ElbowBlend" + side] = pivots["Forearm" + side]
        pivots["WristBlend" + side] = pivots["Hand" + side]
    return skin_at(file, pivots)


def skin_at(file, pivots):
    inverse = np.repeat(np.eye(4, dtype="<f4").reshape(1, 16), len(JOINTS), axis=0)
    nodes = []
    for i, name in enumerate(JOINTS):
        node = {"name": name}
        if name in pivots:
            pivot = pivots[name]
            node["translation"] = list(pivot)
            inverse[i, 12:15] = -np.array(pivot)
        nodes.append(node)
    return nodes, file.add(inverse, "MAT4")


def linear_color(hex_color):
    srgb = np.array([int(hex_color[i:i + 2], 16) / 255. for i in (0, 2, 4)])
    return np.where(srgb <= .04045, srgb / 12.92, ((srgb + .055) / 1.055) ** 2.4)


def lid_surface(u, v, z, sample, rx, ry, tilt):
    # Match the shallow curve of the face surrounding the embossed eye.
    terms = np.column_stack((np.ones_like(u), u, v, u * u, u * v, v * v))
    a, b, c, d, e, f = np.linalg.lstsq(terms[sample], z[sample], rcond=None)[0]
    depth = a + b * u + c * v + d * u * u + e * u * v + f * v * v
    dv = c + e * u + 2. * f * v
    dx = (b + 2. * d * u + e * v - tilt * dv) * (250. / rx)
    dy = dv * (250. / ry)
    normal = np.column_stack((-dx, -dy, np.ones_like(u)))
    normal /= np.linalg.norm(normal, axis=1, keepdims=True)
    return depth, normal


def eyelids(kind, pts, normals, profile=None):
    left, right, upper, lower, face_z = profile or EYES[kind]
    x, y, z = pts.T
    front = smooth(face_z - .018, face_z + .026, z)
    coords = np.empty((len(pts), 2), dtype="<f4")
    pigment = np.empty((len(pts), 3), dtype="<f4")
    morphs = []
    for i, (cx, cy, rx, ry, tilt) in enumerate((left, right)):
        side = (x < 0.) if i == 0 else (x >= 0.)
        u = (256. + 250. * x - cx) / rx
        v = (250. * y - (512. - cy)) / ry - tilt * u
        radial = np.hypot(u, v)
        # The scan has eye relief even under a fully painted lid. Relax only
        # that relief towards the surrounding face, with no vertical squeeze.
        sample = side & (front > .9) & (normals[:, 2] > .19)
        sample &= (radial > .96) & (radial < 1.33)
        if np.count_nonzero(sample) < 12:
            raise ValueError(f"Insufficient eyelid samples for {kind}, eye {i}")
        depth, normal = lid_surface(u, v, z, sample, rx, ry, tilt)
        if kind == "hermes":
            # Keep the patches off the fringe and the bob at her temples.
            outside = -u if i == 0 else u
            u = u * (1. + .29 * smooth(.40, 1., outside))
            v = v + .23 * smooth(.30, .86, v)
        footprint = np.hypot(u, v)
        fade = side * front * (1. - smooth(.79, 1.11, footprint))
        delta = np.zeros_like(pts, dtype="<f4")
        delta[:, 2] = np.clip(depth - z, -.029, .021) * fade
        normal_delta = (normal - normals) * fade[:, None]
        morphs.append({"POSITION": delta, "NORMAL": normal_delta.astype("<f4")})
        # Keep the back of the head outside the material's eye patch.
        v = np.where(front > .001, v, np.where(v >= 0., 2., -2.))
        coords[side, 0] = .25 + .5 * i + .11 * np.clip(u[side], -2., 2.)
        coords[side, 1] = .5 + .23 * np.clip(v[side], -2., 2.)
        mix = smooth(-.65, .25, v[side])[:, None]
        pigment[side] = linear_color(lower) * (1. - mix) + linear_color(upper) * mix
    return coords, pigment, morphs


def mouth_expressions(name, raw, pts, profile):
    *_, mouth_y = profile
    x, y, z = np.asarray(raw[:, [2, 1, 0]], dtype=float).T
    x = -x
    face = smooth(.065, .195, z)
    if name == "puffin":
        face = smooth(.047, .165, z)
    delta = np.zeros_like(pts)
    smile = np.exp(-((x / .107)**2 + ((y - mouth_y) / .071)**2)) * face
    delta[:, 1] = .043 * (np.abs(x) / .092 - .30) * smile
    delta[:, 2] = .011 * smile
    yield delta.astype("<f4")
    delta = np.zeros_like(pts)
    jaw = np.exp(-((x / .079)**2 + ((y - mouth_y) / .046)**2)) * face
    delta[:, 1] = -.031 * jaw * (1. - smooth(mouth_y, mouth_y + .024, y))
    yield delta.astype("<f4")


def build(name, source, out):
    file = Gltf(source)
    doc = file.doc
    mesh, = doc["meshes"]
    primitive, = mesh["primitives"]
    attrs = primitive["attributes"]
    raw = file.coords(attrs["POSITION"], 3)
    profile = FITS[name]
    pts, scales = fit_surface(raw, profile, name == "hermes")
    triangles = file.coords(primitive["indices"], 1).reshape(-1, 3)
    joints, weights, coat = vertex_bindings(name, pts, triangles)
    normals = file.coords(attrs["NORMAL"], 3)[:, [2, 1, 0]].astype(float)
    normals[:, 0] *= -1.
    normals[:, 0] /= scales[0]
    normals[:, 1] /= scales[1]
    normals[:, 2] /= scales[2]
    normals /= np.maximum(1e-9, np.linalg.norm(normals, axis=1, keepdims=True))
    eye_uv, lid_color, blinks = eyelids(name, pts, normals)
    pigment = np.column_stack((lid_color, coat)).astype("<f4")
    file.replace(attrs["POSITION"], pts.astype("<f4"), bounds=True)
    file.replace(attrs["NORMAL"], normals.astype("<f4"))
    attrs.update(COLOR_0=file.add(pigment, "VEC4"),
                 TEXCOORD_1=file.add(eye_uv, "VEC2"),
                 JOINTS_0=file.add(joints, "VEC4", 5123),
                 WEIGHTS_0=file.add(weights, "VEC4"))
    primitive["targets"] = [{key: file.add(delta, "VEC3", bounds=key == "POSITION")
                             for key, delta in morph.items()} for morph in blinks]
    flat = file.add(np.zeros_like(normals, dtype="<f4"), "VEC3")
    for delta in mouth_expressions(name, raw, pts, profile):
        primitive["targets"].append({"POSITION": file.add(delta, "VEC3", bounds=True),
                                     "NORMAL": flat})
    mesh["weights"] = [0., 0., 0., 0.]
    mesh["extras"] = {"targetNames": ["BlinkL", "BlinkR", "Smile", "Jaw"]}
    mesh["name"] = "Tripo companion"
    nodes, inverse = skin_joints(file, name)
    doc["nodes"] = ([{"name": "Regenerated", "mesh": 0, "skin": 0},
                     {"name": "Bind", "children": list(range(2, 2 + len(JOINTS)))}]
                    + nodes)
    doc["scenes"] = [{"nodes": [0, 1]}]
    doc["skins"] = [{"name": "Crew", "skeleton": 1, "joints": doc["nodes"][1]["children"],
                     "inverseBindMatrices": inverse}]
    file.write(out)


def export_scan(name, path):
    master = ROOT / "assets/characters" / (("messenger" if name == "hermes" else name) + ".blend")
    bpy.ops.wm.open_mainfile(filepath=str(master), load_ui=False, use_scripts=False)
    collection = bpy.data.collections["Reference · Tripo multiview"]
    collection.hide_viewport = False
    bpy.ops.object.select_all(action="DESELECT")
    reference, = tuple(collection.objects)
    reference.hide_set(False)
    reference.rotation_euler.z = 0.
    reference.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--character", choices=FITS, action="append")
    parser.add_argument("--refresh-rabbit-mesh", action="store_true",
                        help="rebake Rabbit's low-poly triangle selection")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    if args.check and args.refresh_rabbit_mesh:
        parser.error("--check reads the baked mesh selection without overwriting it")
    stale = []
    with TemporaryDirectory() as temp:
        for name in args.character or FITS:
            relative = (f"game/world/people/agents/{name}.glb" if name != "hermes"
                        else "plugins/hermes/godot/character/hermes_tripo.glb")
            output = args.out / relative
            generated = Path(temp) / relative if args.check else output
            if name == "rabbit":
                sys.path.insert(0, str(Path(__file__).resolve().parent))
                import rabbit_layers
                rabbit_layers.build(sys.modules[__name__], ROOT / "assets/characters/sources/rabbit",
                                    Path(temp), generated, args.refresh_rabbit_mesh)
                if args.check:
                    for motion in ("rabbit_wave.tres", "rabbit_walk.tres"):
                        existing = output.with_name(motion)
                        if not existing.exists() or existing.read_bytes() != generated.with_name(motion).read_bytes():
                            stale.append(str(existing.relative_to(args.out)))
            else:
                source = Path(temp) / f"{name}.glb"
                export_scan(name, source)
                build(name, source, generated)
            if args.check and (not output.exists() or output.read_bytes() != generated.read_bytes()):
                stale.append(relative)
            else:
                print("OK", relative)
    if stale:
        raise RuntimeError(f"Stale agent surfaces {stale}")


if __name__ == "__main__":
    main()
