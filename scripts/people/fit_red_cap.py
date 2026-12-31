"""Build Kitt's shipped skin and travel take from the two self-contained GLBs.

Run with Python 3.11+, NumPy and SciPy. The controller nodes are also the
binding surface for installed rigid characters. Do not scale those targets.
"""
from pathlib import Path
import argparse
import copy
import json
import struct

import numpy as np
from scipy.spatial.transform import Rotation

from drag import bow_legs, curve, scramble
from expressions import add_expressions, smooth

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ROOT / "assets/characters/sources"
OUTPUT = ROOT / "game/world/people/kitt_portal.glb"
HEIGHT = 1.41  # controller metres, before Courier.WORLD_SCALE
WORLD_SCALE = 1.26  # the vortex gate is placed in world metres
PARTS = ["Limbs", "Neckline", "Socks", "Stripes", "Courier", "Shorts", "TrainerL", "TrainerR", "KittFace"]


class GLB:
    def __init__(self, path):
        data = path.read_bytes()
        magic, version, size, n, tag = struct.unpack_from("<4sIII4s", data)
        assert (magic, version, size, tag) == (b"glTF", 2, len(data), b"JSON")
        self.doc = json.loads(data[20:20+n])
        self.binary = bytearray(data[28+n:])

    def field(self, index):
        item = self.doc["accessors"][index]
        assert item["componentType"] == 5126
        view = self.doc["bufferViews"][item["bufferView"]]
        assert "byteStride" not in view
        offset = view.get("byteOffset", 0) + item.get("byteOffset", 0)
        n = item["count"]
        size = {"VEC3": 3, "VEC4": 4, "MAT4": 16, "SCALAR": 1}[item["type"]]
        return np.frombuffer(self.binary, "<f4", size*n, offset).reshape(n, size)

    def add(self, values, kind, limits=False):
        values = np.asarray(values, dtype="<f4")
        view = dict(buffer=0, byteOffset=len(self.binary), byteLength=values.nbytes)
        item = dict(bufferView=len(self.doc["bufferViews"]), componentType=5126,
                    type=kind, count=len(values))
        if limits:
            item.update(min=values.min(0).tolist(), max=values.max(0).tolist())
        self.binary.extend(values.tobytes())
        self.doc["bufferViews"].append(view)
        self.doc["accessors"].append(item)
        return len(self.doc["accessors"]) - 1

    def morph(self, offsets, limits=False):
        """Omit the many stationary vertices on the combined head mesh."""
        offsets = np.asarray(offsets, dtype="<f4")
        indices = np.flatnonzero(np.any(offsets != 0., axis=1))
        assert len(offsets) < 65536 and len(indices)

        def store(data):
            views = self.doc["bufferViews"]
            views.append(dict(buffer=0, byteOffset=len(self.binary), byteLength=data.nbytes))
            self.binary.extend(data.tobytes())
            self.binary.extend(bytes(-len(self.binary) % 4))
            return len(views) - 1

        sparse = dict(count=len(indices),
                      indices=dict(componentType=5123, bufferView=store(indices.astype("<u2"))),
                      values=dict(bufferView=store(offsets[indices])))
        item = dict(componentType=5126, count=len(offsets), type="VEC3", sparse=sparse)
        if limits:
            item.update(min=offsets.min(0).tolist(), max=offsets.max(0).tolist())
        self.doc["accessors"].append(item)
        return len(self.doc["accessors"]) - 1

    def resize(self, index):
        item = self.doc["accessors"][index]
        if "bufferView" in item:
            self.field(index)[:] *= HEIGHT
        if "sparse" in item:
            sparse = item["sparse"]
            values = sparse["values"]
            view = self.doc["bufferViews"][values["bufferView"]]
            offset = view.get("byteOffset", 0) + values.get("byteOffset", 0)
            np.frombuffer(self.binary, "<f4", 3*sparse["count"], offset)[:] *= HEIGHT
        for bound in ["min", "max"]:
            if bound in item:
                item[bound] = (np.array(item[bound], dtype="<f4") * HEIGHT).tolist()

    def save(self, path):
        # Keep only buffers referenced by the runtime skin, textures and clips.
        out = bytearray()
        views, accessors, remap, table = [], [], {}, {}

        def view(item):
            index = item["bufferView"]
            if index not in remap:
                remap[index] = len(views)
                v = self.doc["bufferViews"][index].copy()
                start = v.get("byteOffset", 0)
                v["byteOffset"] = len(out)
                out.extend(self.binary[start:start + v["byteLength"]])
                out.extend(bytes(-len(out) % 4))
                views.append(v)
            item["bufferView"] = remap[index]

        def update(item, key):
            index = item[key]
            if index not in table:
                table[index] = len(accessors)
                a = self.doc["accessors"][index]
                if "bufferView" in a:
                    view(a)
                if "sparse" in a:
                    for k in ["indices", "values"]:
                        view(a["sparse"][k])
                accessors.append(a)
            item[key] = table[index]

        for skin in self.doc["skins"]:
            update(skin, "inverseBindMatrices")
        for mesh in self.doc["meshes"]:
            for p in mesh["primitives"]:
                update(p, "indices")
                for attrs in [p["attributes"], *p.get("targets", [])]:
                    for key in attrs:
                        update(attrs, key)
        for image in self.doc["images"]:
            view(image)
        for clip in self.doc["animations"]:
            for sample in clip["samplers"]:
                for key in ["input", "output"]:
                    update(sample, key)
        self.doc.update(accessors=accessors, bufferViews=views, buffers=[dict(byteLength=len(out))])
        data = json.dumps(self.doc, separators=(",", ":"), allow_nan=False).encode()
        data += b" " * (-len(data) % 4)
        path.write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 28+len(data)+len(out), len(data), b"JSON")
                         + data + struct.pack("<I4s", len(out), b"BIN\0") + out)


def travel(game, motion, targets, offset):
    """Transport local rotations via each armature's model-space rest basis."""
    take, = motion.doc["animations"]
    assert take["name"] == "GoThere"
    animation = dict(name="travel", channels=[], samplers=[])
    source, dest = motion.doc["nodes"], game.doc["nodes"]
    times = {}

    def rotations(nodes):
        bases = {}
        for i, node in enumerate(nodes):
            parent = next((p for p, n in enumerate(nodes) if i in n.get("children", [])), None)
            local = Rotation.from_quat(node.get("rotation", [0, 0, 0, 1]))
            bases[i] = bases.get(parent, Rotation.identity()) * local
        return bases

    old, new = rotations(source), rotations(dest)
    names = {"Hips": "Hips", "Head": "Head", "Neck": "Neck"}
    for side, suffix in [("Left", "L"), ("Right", "R")]:
        for a, b in zip(["Shoulder", "Arm", "ForeArm", "Hand", "UpLeg", "Leg", "Foot"],
                        ["Clavicle", "Upper_arm", "Forearm", "Hand", "Thigh", "Shin", "Foot"], strict=True):
            names[side+a] = b+"_"+suffix
    mapping = {"mixamorig_"+k: next(i for i, node in enumerate(dest) if node["name"] == "Red_"+v)
               for k, v in names.items()}
    for channel in take["channels"]:
        src, key = (channel["target"][k] for k in ("node", "path"))
        sample = take["samplers"][channel["sampler"]]
        stamp = sample["input"]
        if stamp not in times:
            times[stamp] = game.add(motion.field(stamp), "SCALAR", True)
        vals = motion.field(sample["output"]).copy()
        if src in targets:
            node = offset + targets.index(src)
        else:
            node = mapping[source[src]["name"]]
            if key == "translation":
                vals += np.subtract(dest[node]["translation"], source[src]["translation"])
            else:
                assert key == "rotation"
                frame = old[src].inv() * new[node]
                delta = Rotation.from_quat(source[src]["rotation"]).inv() * Rotation.from_quat(vals)
                local = Rotation.from_quat(dest[node]["rotation"]) * frame.inv() * delta * frame
                vals = local.as_quat()
                signs = np.sign((vals[1:] * vals[:-1]).sum(1))
                vals[1:] *= np.cumprod(np.where(signs < 0, -1, 1))[:, None]
        animation["channels"].append(dict(sampler=len(animation["samplers"]), target=dict(node=node, path=key)))
        animation["samplers"].append(dict(input=times[stamp], output=game.add(vals, "VEC4" if key == "rotation" else "VEC3"),
                                          interpolation="LINEAR"))
    vortex(game, animation, new)
    return animation


def flight_leg(game, samples, rest, suffix, sign):
    """Rebuild an untwisted knee pole relative to the turning pelvis.

    The source spins each thigh through half a turn on exit and cancels
    the spin at the shoe. Preserve the ankle trajectory and shoe orientation
    but solve both weighted leg segments in the pelvis frame.
    """
    nodes = game.doc["nodes"]
    names = {node["name"]: i for i, node in enumerate(nodes)}
    thigh, shin, foot = [names["Red_" + key + "_" + suffix] for key in ("Thigh", "Shin", "Foot")]

    def keys(i):
        return game.field(samples[nodes[i]["name"], "rotation"]["output"])

    def unit(v):
        return v / np.linalg.norm(v, axis=-1, keepdims=True)

    def point(joint, child, direction):
        # The shortest arc preserves the roll of the bind pose.
        start = rest[joint].apply(unit(np.array(nodes[child]["translation"])))
        end = unit(direction)
        return Rotation.from_quat(np.column_stack((np.cross(start, end), 1. + end @ start))) * rest[joint]

    hip = rest[names["Red_Hips"]]
    upper = hip * Rotation.from_quat(keys(thigh))
    lower = upper * Rotation.from_quat(keys(shin))
    shoe = lower * Rotation.from_quat(keys(foot))
    a, b = (np.array(nodes[i]["translation"]) for i in (shin, foot))
    ankle = upper.apply(a) + lower.apply(b)
    axis = unit(ankle)
    pole = np.array([.14 * sign, 0., 1.])
    bend = unit(pole - (axis @ pole)[:, None] * axis)
    length = np.linalg.norm(ankle, axis=1, keepdims=True)
    along = (a @ a - b @ b + length**2) / (2. * length)
    knee = axis * along + bend * np.sqrt(np.maximum(0., a @ a - along**2))
    upper = point(thigh, shin, knee)
    lower = point(shin, foot, ankle - knee)
    keys(thigh)[:] = continuous((hip.inv() * upper).as_quat())
    keys(shin)[:] = continuous((upper.inv() * lower).as_quat())
    keys(foot)[:] = continuous((lower.inv() * shoe).as_quat())


def reactions(game, clip, samples, clock, t):
    """Bake expression and cuff shapes for the visible skin."""
    indices = {n["name"]: i for i, n in enumerate(game.doc["nodes"])}
    def blink(start, peak, end):
        return smooth(start, peak, t) * (1. - smooth(peak, end, t))

    # Keep the grimace through the eye. A glance precedes the head turn,
    # and the mouth closes on effort, opens again as the grip gives way.
    alarm = smooth(.01, .063, t) * (1. - smooth(.689, .816, t))
    glance = smooth(.143, .199, t) * (1. - smooth(.284, .333, t))
    cry = curve(t, [(0., 0.), (.07, .84), (.121, .09), (.165, .53),
                    (.245, 1.), (.294, .64), (.35, .82), (.39, .52), (.43, 1.),
                    (.485, .82), (.552, .26), (.612, .79), (.682, .42),
                    (.732, .14), (.792, 0.)])
    closed = blink(.104, .124, .146) + blink(.285, .301, .318) + blink(.75, .784, .845)
    face = np.zeros((len(t), 42))
    face[:, 8:10] = (alarm * (1. - cry))[:, None]
    face[:, 12:14] = closed[:, None]
    face[:, 16:18] = (alarm * (1. - .52 * closed))[:, None] * [.99, .93]
    face[:, 18:20] = (.57 * closed)[:, None]
    face[:, 26] = .26 * (1. - glance) * alarm * (1. - smooth(.29, .368, t))
    face[:, 27] = .65 * blink(.335, .393, .45) + .49 * blink(.534, .61, .708)
    face[:, 29] = .61 * blink(.066, .14, .185) + .35 * blink(.306, .346, .412)
    face[:, 28] = .61 * blink(.349, .409, .486)
    face[:, 32:34] = (alarm * (.64 + .36 * cry) * (1. - closed))[:, None]
    face[:, 34] = cry
    face[:, 35] = glance * (1. - closed)
    # Curls lift as the wind catches the hat, then settle after impact.
    locks = curve(t, [(0., 0.), (.09, .15), (.129, -.44), (.174, .39),
                      (.23, -.2), (.328, .51), (.385, -.42), (.43, .62),
                      (.57, -.27), (.638, .55), (.72, -.14), (.8, .56),
                      (.86, -.57), (.91, .32), (.96, -.13), (1., 0.)])
    sway = .64 * blink(.15, .21, .29) - .51 * blink(.31, .38, .464) + .43 * blink(.64, .73, .86)
    for i, motion in enumerate([locks, np.interp(t - .018, t, locks), sway]):
        face[:, 36 + 2*i] = np.maximum(motion, 0.)
        face[:, 37 + 2*i] = np.maximum(-motion, 0.)
    keyframes(game, clip, clock, indices["KittFace"], "weights", face)

    # Measure the swing in the torso frame. The rotation of the entire
    # character around the vortex must never pump either cuff.
    shirt = np.zeros((len(t), 12))
    for i, side in enumerate(("L", "R")):
        orientation = Rotation.identity()
        for part in ("Red_Spine", "Red_Chest", "Red_Clavicle_" + side, "Red_Upper_arm_" + side):
            track = samples.get((part, "rotation"))
            q = game.field(track["output"]).copy() if track else game.doc["nodes"][indices[part]]["rotation"]
            orientation = orientation * Rotation.from_quat(q)
        x, y, z = orientation.apply([0., 1., 0.]).T
        x, z = abs(x), abs(z)
        lateral = smooth(-.56, -.01, y) * smooth(.54, .925, x) * (1. - smooth(.12, .39, z))
        forward = smooth(-.54, -.015, y) * smooth(.59, .745, x) * (1. - smooth(.53, .74, z)) * smooth(.14, .24, z)
        shirt[:, i] = np.maximum(lateral, forward)
        shirt[:, i+2] = shirt[:, i] * smooth(0., .31, y) * smooth(.19, .33, z)
        thigh = samples.get(("Red_Thigh_" + side, "rotation"))
        if thigh:
            shin = game.doc["nodes"][indices["Red_Shin_" + side]]
            leg = Rotation.from_quat(game.field(thigh["output"])).apply(shin["translation"])
            shirt[:, 10+i] = smooth(.84, 1.83, np.arctan2(leg[:, 2], -leg[:, 1]))
    keyframes(game, clip, clock, indices["Courier"], "weights", shirt)
    limbs = np.zeros((len(t), 4))
    limbs[:, :2] = shirt[:, :2]
    for side, delay in enumerate((.024, 0.)):
        u = t - delay
        limbs[:, 2 + side] = smooth(.13, .207, u) * (1. - smooth(.289, .374, u)) * (.79 + .21 * np.sin(39. * u))
    keyframes(game, clip, clock, indices["Limbs"], "weights", limbs)


def vortex(game, clip, rest):
    """Keep the wind on the visible skin, pivoted around the flying pelvis."""
    nodes = game.doc["nodes"]
    samples = {(nodes[c["target"]["node"]]["name"], c["target"]["path"]): clip["samplers"][c["sampler"]]
               for c in clip["channels"]}
    hips = samples["Red_Hips", "translation"]
    clock = hips["input"]
    times = game.field(clock).copy().ravel()
    t = times / times[-1]

    def ramp(start, end):
        u = np.clip((t - start) / (end - start), 0., 1.)
        return u*u*(3. - 2.*u)

    def pulse(start, peak, end):
        return ramp(start, peak) * (1. - ramp(peak, end))

    flight = ramp(.075, .225) * (1. - ramp(.625, .779))
    # Propagate the pull up the skeleton. All these curves describe
    # lengths in the body frame. Divide out the parent stretch so the
    # cap and shoulders do not inherit the first tug on the shoes.
    indices = {n["name"]: i for i, n in enumerate(nodes)}

    def lengthen(name, amount, parent=1.):
        factor = amount / parent
        scale = np.column_stack((factor**-.42, factor, factor**-.42))
        keyframes(game, clip, clock, indices["Red_" + name], "scale", scale)

    for suffix, lead in (("L", -.009), ("R", .009)):
        ankle = 1. + .37 * pulse(.086 + lead, .186 + lead, .385)
        thigh = 1. + .45 * pulse(.113 + lead, .256 + lead, .4)
        ankle += .83 * pulse(.507, .573 + lead, .665)
        thigh += .56 * pulse(.529, .596 + lead, .684)
        lengthen("Thigh_" + suffix, thigh)
        lengthen("Shin_" + suffix, ankle, thigh)
    # Keep the anticipation and the recoil anchored at the floor. Only
    # the passage through the eye shrinks the whole character uniformly.
    transit = ramp(.372, .485) * (1. - ramp(.515, .623))
    impact = pulse(.751, .808, .85)
    bounce = pulse(.82, .865, .916)
    height = 1. - .24 * impact + .105 * bounce - .054 * pulse(.884, .913, .966)
    scale = np.column_stack((height**-.5, height, height**-.5))
    scale *= (1. - .997 * transit[:, None])
    center = game.field(hips["output"]).copy()
    center[:, 1] -= .00265 * ramp(.718, .78)
    center[:, 1] += .011 * pulse(.761, .789, .817)
    # The island gate is fixed in world metres. Keep the pelvis moving
    # toward the eye even as the knees catch up with the leading shoes.
    leaving = t < .5
    center[leaving] = curve(t[leaving], [
        (0., [0., .45, 0.]), (.046, [-.036, .43, 0.]), (.091, [-.079, .318, 0.]),
        (.13, [-.09, .252, 0.]), (.164, [-.065, .293, 0.]), (.192, [-.037, .261, 0.]),
        (.219, [.013, .314, 0.]), (.247, [.079, .315, 0.]), (.279, [.19, .405, 0.]),
        (.309, [.316, .51, 0.]), (.345, [.594, .775, 0.]), (.387, [1.04, 1.29, 0.]),
        (.421, [1.302, 1.535, 0.]), (.484, [1.82 / WORLD_SCALE, 2.03 / WORLD_SCALE, 0.])])
    exit_gate = (t > .5) * (1. - ramp(.605, .743))
    center *= 1. - (1. - 1. / WORLD_SCALE) * exit_gate[:, None]
    game.field(hips["output"])[:] = center
    root = game.doc["skins"][0]["joints"][0]
    pivot = center * (1. - scale)
    # Squash into the ground instead of lifting the soles off it.
    pivot[:, 1] += center[:, 1] * (height - 1.)
    keyframes(game, clip, clock, root, "translation", pivot)
    keyframes(game, clip, clock, root, "scale", scale)

    # Keep the original takeoff and touchdown. The longer fingers
    # and wider cap need a wider arc while the arms stream behind the body.
    for name in ("Red_Neck", "Red_Head"):
        values = game.field(samples[name, "rotation"]["output"])
        bind = Rotation.from_quat(next(n for n in nodes if n["name"] == name)["rotation"])
        arc = (bind.inv() * Rotation.from_quat(values)).as_rotvec()
        lag = .066 * pulse(.13, .21, .31) + .094 * impact - .085 * bounce
        nod = Rotation.from_euler("x", lag[:, None])
        values[:] = continuous((bind * Rotation.from_rotvec(.42 * arc) * nod).as_quat())
    del values

    for suffix, sign in (("L", 1.), ("R", -1.)):
        flutter = np.sin(8. * np.pi * t + sign * .81)
        def swing(part, axis, angle, amount):
            name = "Red_" + part + "_" + suffix
            sample = samples[name, "rotation"]
            values = game.field(sample["output"])
            index = next(i for i, n in enumerate(nodes) if n["name"] == name)
            bind = Rotation.from_quat(nodes[index]["rotation"])
            delta = Rotation.from_euler(axis, angle[:, None])
            local = bind * rest[index].inv() * delta * rest[index]
            original = Rotation.from_quat(values)
            arc = (original.inv() * local).as_rotvec()
            values[:] = continuous((original * Rotation.from_rotvec(arc * amount[:, None])).as_quat())

        sweep = np.ones_like(t)
        lift = ramp(0., .13) * (1. - ramp(.81, 1.))
        swing("Clavicle", "z", sign * (.04 + .035 * flight), sweep)
        swing("Upper_arm", "z", sign * (.06 + .29 * lift + .154 * flight + .083 * flutter * lift), sweep)
        swing("Forearm", "x", -.12 - .24 * lift - .21 * flutter * lift, sweep)
        swing("Hand", "x", .22 * flutter * lift + .19 * (impact - bounce), sweep)
        swing("Thigh", "z", sign * (.075 + .039 * flutter), flight)
        swing("Shin", "x", .16 + .11 * flutter, flight)
        swing("Foot", "x", .10 + .07 * flutter, flight)
        flight_leg(game, samples, rest, suffix, sign)
    scramble(game, clip, rest, clock, t, center, ramp, pulse, keyframes, continuous)
    reactions(game, clip, samples, clock, t)


def raised_hem(game, mesh):
    """Bunch the front of the shirt above a raised knee, preserving the hem."""
    part, = mesh["primitives"]
    attrs = part["attributes"]
    vertices = game.field(attrs["POSITION"]).copy()
    normals = game.field(attrs["NORMAL"]).copy()

    def fold(points, side):
        x, y, z = points.T
        corner = smooth(-.052, .052, side*x) * smooth(-.009, .086, z)
        lift = corner * (1. - smooth(.506, .69, y))
        return lift[:, None] * np.array([.004 * side, .067, -.029])

    for name, side in [("L", 1), ("R", -1)]:
        # Inverse transpose of the local deformation keeps the soft roll lit.
        delta = fold(vertices, side)
        jacobian = np.eye(3) + np.stack([(fold(vertices + h, side) - delta) * 10000.
                                         for h in np.eye(3) * .0001], axis=2)
        bent = np.einsum("vji,vj->vi", np.linalg.inv(jacobian), normals)
        bent /= np.linalg.norm(bent, axis=1, keepdims=True)
        bent[~np.any(delta, axis=1)] = normals[~np.any(delta, axis=1)]
        part["targets"].append(dict(POSITION=game.morph(delta, True), NORMAL=game.morph(bent - normals)))
        mesh["weights"].append(0.)
        mesh["extras"]["targetNames"].append("Hem." + name)


def fit_clothes(game, mesh):
    """Keep the shirt and shorts seated on the same belt through hip flexion."""
    part, = mesh["primitives"]
    attrs = part["attributes"]
    pos = game.field(attrs["POSITION"])
    x, y, z = pos.T
    binding = game.doc["accessors"][attrs["JOINTS_0"]]
    view = game.doc["bufferViews"][binding["bufferView"]]
    assert binding["componentType"] == 5121 and "byteStride" not in view
    joints = np.frombuffer(game.binary, np.uint8, len(pos) * 4,
                           view.get("byteOffset", 0) + binding.get("byteOffset", 0)).reshape(-1, 4)
    if mesh["name"] == "Limbs":
        # The two hidden rings above the turn-up used to poke through the
        # cloth when the knee came up. Keep the visible thigh unchanged.
        inside = np.isin(joints, [34, 38]).any(axis=1) & (y > .349)
        tuck = smooth(.349, .426, y) * inside
        x -= .48 * tuck * (x - np.sign(x) * .073)
        z -= .58 * tuck * (z - .006)
        y -= .026 * tuck
        return

    if mesh["name"] == "Shorts":
        # Bring the waistband out to meet the inner wall of the jersey.
        band = smooth(.459, .498, y)
        z += .018 * band * np.tanh((z - .01) / .05)
        x *= 1. + .062 * band
        pin = smooth(.422, .486, y)
        y -= .012 * smooth(.03, .10, z) * (1. - smooth(.373, .435, y))
    else:
        pin = 1. - smooth(.509, .563, y)
        # Carry the hem a little farther over the waistband.
        y -= .012 * pin

    # Do this per rest position, including the split vertices at UV seams.
    # Avoid transferring any of the front of the belt to the advancing leg.
    weights = game.field(attrs["WEIGHTS_0"])
    hips = joints == 1
    assert hips[pin > 0].any(axis=1).all()
    weights[:] = weights * (1. - pin[:, None]) + hips * pin[:, None]
    joints[weights == 0.] = 0
    accessor = game.doc["accessors"][attrs["POSITION"]]
    accessor.update(min=pos.min(0).tolist(), max=pos.max(0).tolist())


def assemble():
    game = GLB(SOURCES / "RedCap.glb")
    motion = GLB(SOURCES / "IslandMotion.glb")
    doc = game.doc
    skin, = doc["skins"]
    nodes = doc["nodes"]
    assert len(skin["joints"]) == 46
    for index in skin["joints"]:
        bone = nodes[index]
        bone["name"] = "Red_" + bone["name"].replace(".", "_").replace(" ", "_")
        bone["translation"] = (np.array(bone["translation"]) * HEIGHT).tolist()
        bone.pop("extras", None)
    scaled = set()
    for node in nodes:
        if "mesh" not in node:
            continue
        mesh = doc["meshes"][node["mesh"]]
        node["name"] = mesh["name"] = PARTS[node["mesh"]]
        for p in mesh["primitives"]:
            for attrs in [p["attributes"], *p.get("targets", [])]:
                if (index := attrs["POSITION"]) not in scaled:
                    game.resize(index)
                    scaled.add(index)
        if mesh["name"] in {"Shorts", "Courier", "Limbs"}:
            fit_clothes(game, mesh)
        if mesh["name"] == "Limbs":
            bow_legs(game, mesh)
        elif mesh["name"] == "Courier":
            raised_hem(game, mesh)
        elif mesh["name"] == "KittFace":
            regions = np.fromfile(ROOT / "tests/art-gym/tracks/red-cap-regions.bin", dtype=np.uint8)
            add_expressions(game, mesh, regions)
    old, = motion.doc["skins"]
    targets = [i for i in old["joints"] if not motion.doc["nodes"][i]["name"].startswith("mixamorig_")]
    targets_rest = motion.field(old["inverseBindMatrices"])[[old["joints"].index(i) for i in targets]]
    rest = game.field(skin["inverseBindMatrices"]).copy()
    rest[:, 12:15] *= HEIGHT
    # The review GLB opens on frame one of T-pose. Its inverse binds describe
    # the actual relaxed mesh. Godot uses the node transforms for skeleton rest.
    global_rest = np.linalg.inv(rest.reshape(-1, 4, 4).transpose(0, 2, 1))
    for i, world in enumerate(global_rest):
        parent = next((p for p, n in enumerate(nodes) if i in n.get("children", [])), None)
        local = np.linalg.inv(global_rest[parent]) @ world if parent is not None else world
        nodes[i].update(translation=local[:3, 3].tolist(), scale=[1, 1, 1],
                        rotation=Rotation.from_matrix(local[:3, :3]).as_quat().tolist())
    skin["inverseBindMatrices"] = game.add(np.vstack((rest, targets_rest)), "MAT4")
    skin.pop("skeleton")
    offset = len(nodes)
    nodes.extend(copy.deepcopy(motion.doc["nodes"][i]) for i in targets)
    controls = list(range(offset, len(nodes)))
    skin["joints"].extend(controls)
    skin["name"] = "Kitt"
    # Skinned meshes must be scene roots. Only the joint roots belong under
    # Kitt. Godot will reparent the mesh instances to the imported skeleton.
    nodes.append(dict(name="Kitt", children=[skin["joints"][0], *controls]))
    meshes = [i for i, node in enumerate(nodes) if "mesh" in node]
    doc["scenes"] = [dict(name="Red Cap", nodes=[len(nodes)-1, *meshes])]
    # The review portrait uses baked lighting. Let it receive the same
    # daylight and evening shadows as the neck and arms on the island.
    face = doc["materials"][doc["meshes"][-1]["primitives"][0]["material"]]
    del face["extensions"]["KHR_materials_unlit"]
    if not face["extensions"]:
        del face["extensions"]
    doc["extensionsUsed"].remove("KHR_materials_unlit")
    face["emissiveTexture"] = face["pbrMetallicRoughness"]["baseColorTexture"].copy()
    face["emissiveFactor"] = [.12, .12, .12]
    doc["animations"] = [travel(game, motion, targets, offset)]
    return game


def continuous(keys):
    """Choose the same quaternion hemisphere on adjacent frames."""
    v = np.array(keys, dtype=np.float64)
    v /= np.linalg.norm(v, axis=1)[:, None]
    dots = np.sum(v[1:] * v[:-1], axis=1)
    v[1:] *= np.cumprod(np.where(dots < 0, -1, 1))[:, None]
    return v


def keyframes(game, clip, time, node, path, values, loop=False):
    data = continuous(values) if path == "rotation" else np.asarray(values, dtype=float)
    if loop:
        # Distribute the small phase difference of secondary movement
        # over the take. Do not freeze the feet at a loop boundary.
        u = np.linspace(0., 1., len(data))[:, None]
        data -= (data[-1] - data[0]) * (u * u * (3. - 2. * u))
        if path == "rotation":
            data = continuous(data)
        if path == "weights":
            data = np.clip(data, 0., 1.)
        data[-1] = data[0]
    if path == "weights":
        data = data.reshape(-1, 1)
    kind = {"rotation": "VEC4", "translation": "VEC3", "weights": "SCALAR", "scale": "VEC3"}[path]
    clip["channels"].append(dict(sampler=len(clip["samplers"]), target=dict(node=node, path=path)))
    clip["samplers"].append(dict(input=time, output=game.add(data, kind), interpolation="LINEAR"))


def actions(game, captures):
    doc = game.doc
    nodes = doc["nodes"]
    for name in captures["idle"]["frames"][0]["sockets"]:
        doc["scenes"][0]["nodes"].append(len(nodes))
        nodes.append(dict(name=name))
    indices = {node["name"]: i for i, node in enumerate(nodes)}
    for name, take in captures.items():
        frames = take["frames"]
        clip = dict(name=name, channels=[], samplers=[])
        doc["animations"].append(clip)
        time = game.add(np.linspace(0, take["seconds"], len(frames))[:, None], "SCALAR", True)
        transforms = np.array([row["pose"] for row in frames])
        assert np.isfinite(transforms).all() and np.ptp(transforms, axis=0).max() > .001
        tracks = dict(zip(take["bones"], transforms.transpose(1, 0, 2), strict=True))
        for socket in frames[0]["sockets"]:
            tracks[socket] = np.array([row["sockets"][socket] for row in frames])
        for bone, poses in tracks.items():
            index = indices[bone]
            for key, values in [("translation", poses[:, :3]), ("rotation", poses[:, 3:])]:
                rest = nodes[index].get(key)
                if rest is not None and np.max(np.abs(values - rest)) < 1e-5:
                    continue
                keyframes(game, clip, time, index, key, values, take["loop"])
        for layer in frames[0]["weights"]:
            values = [row["weights"][layer] for row in frames]
            if layer == "Limbs":
                values = [v[:2] + [0., 0.] for v in values]
            mesh = doc["meshes"][nodes[indices[layer]]["mesh"]]
            assert all(len(v) == len(mesh["weights"]) for v in values), layer
            keyframes(game, clip, time, indices[layer], "weights", values, take["loop"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("takes", type=Path, help="JSON recorded by record_red_cap.gd")
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    model = assemble()
    actions(model, json.loads(args.takes.read_text(encoding="utf-8")))
    model.save(args.output)
