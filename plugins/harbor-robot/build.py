"""Bake Harbor Robot's GLB and installable ZIP using Python's standard library."""

import json
import math
import struct
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

source = Path(__file__).resolve().parent
binary = bytearray()
accessors, views, nodes, meshes = [], [], [], []


def node(name, at=(0, 0, 0), parent=None, mesh=None):
    index = len(nodes)
    item = {"name": name, "translation": at}
    if mesh is not None:
        item["mesh"] = mesh
    nodes.append(item)
    if parent is not None:
        nodes[parent].setdefault("children", []).append(index)
    return index


def accessor(data, code, component, dimensions, kind, bounds=False):
    values = list(data)
    offset = len(binary)
    flat = [part for value in values for part in value]
    binary.extend(struct.pack("<" + code * len(flat), *flat))
    size = len(binary) - offset
    binary.extend(bytes((-size) % 4))
    accessors.append({"bufferView": len(views), "componentType": component, "type": kind, "count": len(values)})
    views.append({"buffer": 0, "byteOffset": offset, "byteLength": size})
    if bounds:
        accessors[-1].update(min=[min(a[i] for a in values) for i in range(dimensions)],
                             max=[max(a[i] for a in values) for i in range(dimensions)])
    return len(accessors) - 1


palette = ["e9a345", "f6ddaa", "36474c", "203235", "b6f5ef", "d16b43"]


def shape(name, parent, at, dimensions, color, rounding=.43, vertex_offset=(0, 0, 0)):
    extent = [size * .5 for size in dimensions]
    positions, normals, indices = [], [], []
    rows, sides = 8, 16
    for y in range(rows + 1):
        lat = math.pi * (y / rows - .5)
        for x in range(sides):
            angle = math.tau * (x + .5) / sides
            unit = (math.cos(lat) * math.sin(angle), math.sin(lat), math.cos(lat) * math.cos(angle))
            positions.append(tuple(math.copysign(abs(v) ** rounding * s, v) + shift
                                   for v, s, shift in zip(unit, extent, vertex_offset)))
            normal = [math.copysign(abs(v) ** (2 - rounding) / s, v) for v, s in zip(unit, extent)]
            length = math.sqrt(sum(v * v for v in normal))
            normals.append(tuple(v / length for v in normal))
    for y in range(rows):
        for x in range(sides):
            a, b = y * sides + x, y * sides + (x + 1) % sides
            indices += [(a,), (b,), (b + sides,), (a,), (b + sides,), (a + sides,)]
    primitive = {"attributes": {"POSITION": accessor(positions, "f", 5126, 3, "VEC3", True),
                                "NORMAL": accessor(normals, "f", 5126, 3, "VEC3")},
                 "indices": accessor(indices, "H", 5123, 1, "SCALAR"), "material": color}
    meshes.append({"primitives": [primitive]})
    return node(name, at, parent, len(meshes) - 1)


root = node("HarborRobot")
shape("Chassis", root, (0, .608, 0), (.394, .397, .313), 0)
shape("ChestPlate", root, (0, .637, .147), (.264, .20, .047), 1)
shape("SignalLamp", root, (0, .648, .172), (.066, .067, .032), 5, 1)
shape("Neck", root, (0, .821, 0), (.111, .12, .126), 2)
head = node("Head", (0, .861, .010), root)
# Use a skinned shell alongside the rigid pieces so the example covers both.
helmet = shape("Helmet", root, (0, 0, 0), (.507, .434, .377), 0, vertex_offset=(0, 1.082, .010))
nodes[helmet]["skin"] = 0
attributes = meshes[nodes[helmet]["mesh"]]["primitives"][0]["attributes"]
vertex_count = accessors[attributes["POSITION"]]["count"]
attributes["JOINTS_0"] = accessor([(0, 0, 0, 0)] * vertex_count, "B", 5121, 4, "VEC4")
attributes["WEIGHTS_0"] = accessor([(255, 0, 0, 0)] * vertex_count, "B", 5121, 4, "VEC4")
accessors[attributes["WEIGHTS_0"]]["normalized"] = True
bind = accessor([(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, -.861, -.010, 1)], "f", 5126, 16, "MAT4")
shape("Visor", head, (0, .247, .154), (.426, .251, .124), 3)
shape("Antenna", head, (0, .443, 0), (.047, .159, .047), 2, .7)
shape("Beacon", head, (0, .528, 0), (.093, .071, .093), 5, 1)
for sign, side in ((-1, "L"), (1, "R")):
    shape("Light" + side, head, (sign * .090, .256, .214), (.050, .068, .028), 4, .85)
    arm = node("Arm" + side, (sign * .166, .731, 0), root)
    shape("Shoulder" + side, arm, (sign * .048, -.058, 0), (.144, .192, .172), 1)
    forearm = node("Forearm" + side, (0, -.163, .005), arm)
    shape("Gauntlet" + side, forearm, (sign * .048, -.042, .004), (.130, .171, .157), 0)
    hand = node("Hand" + side, (0, -.117, -.005), forearm)
    shape("Gripper" + side, hand, (sign * .041, -.059, .005), (.106, .130, .113), 2)
    thigh = node("Thigh" + side, (sign * .098, .437, 0), root)
    shape("Hip" + side, thigh, (0, -.072, 0), (.146, .226, .163), 2)
    calf = node("Calf" + side, (0, -.177, .006), thigh)
    shape("Shin" + side, calf, (0, -.071, 0), (.154, .207, .164), 0)
    foot = node("Foot" + side, (0, -.156, -.006), calf)
    shape("Boot" + side, foot, (0, -.048, .024), (.169, .113, .274), 1)
    shape("Sole" + side, foot, (0, -.090, .025), (.167, .028, .267), 2)

node("HeadSocket", (0, .028, .01), head)
node("BodySocket", (0, .437, 0), root)
node("CarrySocket", (0, .60, .39), root)
phone_socket = node("PhoneSocket", (0, .70, .30), root)
for side, name in (("L", "LeftWristSocket"), ("R", "RightWristSocket")):
    forearm = next(i for i, part in enumerate(nodes) if part["name"] == "Forearm" + side)
    node(name, (0, 0, 0), forearm)


def rotations(**parts):
    return {name: (value, 0, 0) if isinstance(value, (int, float)) else value for name, value in parts.items()}


def mix(first, second, amount):
    return tuple(a + (b - a) * amount for a, b in zip(first, second))


def pose_sample(clip, phase):
    seated = clip.endswith("_sit") or clip in {"sit", "sit_down", "stand_up", "work"}
    action = clip.removesuffix("_sit")
    swing = math.sin(phase * math.tau)
    pulse = math.sin(phase * math.pi) ** 2
    if action == "sit_down":
        sit = phase
    elif action == "stand_up":
        sit = 1 - phase
    else:
        sit = float(seated)
    rise = .007 * math.cos(phase * math.tau) * (1 - sit)
    parts = rotations(ArmL=(.04, 0, -.18), ArmR=(.04, 0, .18),
                      ForearmL=-.12, ForearmR=-.12, Head=(.02, .08 * swing, 0),
                      ThighL=-1.39 * sit, ThighR=-1.39 * sit,
                      CalfL=1.41 * sit, CalfR=1.41 * sit)
    if action in {"walk", "run", "carry_walk", "carry_run"}:
        running = action.endswith("run")
        stride = (.83 if running else .55) * swing
        parts.update(rotations(ThighL=-stride, ThighR=stride, CalfL=max(0, -stride),
                               CalfR=max(0, stride), ArmL=(stride * .8, 0, -.20),
                               ArmR=(-stride * .8, 0, .20)))
        rise = (.049 if running else .02) * (1 - abs(swing))
    if action.startswith("carry"):
        parts.update(rotations(ArmL=(-.87, 0, -.22), ArmR=(-.87, 0, .22), ForearmL=-.75, ForearmR=-.75))
    if action == "work":
        parts.update(rotations(ArmL=-.86 - .08 * swing, ArmR=-.86 + .08 * swing,
                               ForearmL=-.83, ForearmR=-.83, Head=.20))
    elif action == "phone":
        parts.update(rotations(ArmL=(-.78, 0, -.19), ArmR=(-.85, 0, .16),
                               ForearmL=-1.03 + .07 * swing, ForearmR=-.90, Head=.25))
    elif action == "inspect_wrist":
        parts.update(rotations(ArmL=(-.65, -.38, -.04), ForearmL=-1.22, Head=(.24, -.22, -.09)))
    elif action in {"wave", "greet"}:
        cue = pulse if action == "greet" else 1.
        parts["ArmR"] = mix(parts["ArmR"], (-.12, 0, 1.25), cue)
        parts["ForearmR"] = (-.22 * cue, 0, (.85 + .26 * swing) * cue)
        parts["Head"] = (.02, .09, -.15 * cue)
    elif action == "joy":
        rise += .076 * pulse * (1 - sit)
        parts.update(rotations(ArmL=(0, 0, -1.85 - .19 * swing),
                               ArmR=(0, 0, 1.85 + .19 * swing),
                               ForearmL=-.46, ForearmR=-.46, Head=-.18))
    elif action == "thinking":
        parts.update(rotations(ArmR=(-.30, .08, .29), ForearmR=-1.79, Head=(-.10, .12 * swing, .14)))
    elif action == "sleepy":
        parts.update(rotations(ArmL=-.27, ForearmL=-.92, Head=(.23 + .06 * swing, 0, -.22)))
    elif action == "pickup":
        rise -= .13 * pulse
        parts.update(rotations(ThighL=-.64 * pulse, ThighR=-.64 * pulse, CalfL=1.12 * pulse,
                               CalfR=1.12 * pulse, ArmL=-.72 * pulse, ArmR=-.72 * pulse, Head=.36 * pulse))
    elif action == "stow":
        parts.update(rotations(ArmR=(.49 * pulse, -.27 * pulse, .28), ForearmR=-1.41 * pulse, Head=(.08, -.19 * pulse, 0)))
    elif action in {"tap", "place", "move", "hang", "build"}:
        reach = {"tap": -.85, "place": -.92, "move": -1.05, "hang": -1.75, "build": -1.12}[action]
        contact = abs(math.sin(phase * 2 * math.pi)) * pulse if action == "build" else pulse
        parts.update(rotations(ArmR=(reach * contact, -.15 * pulse, .22),
                               ForearmR=-.72 * pulse, Head=(.15 * pulse, .13 * pulse, 0)))
        if action in {"place", "move", "build"}:
            parts.update(rotations(ArmL=(reach * contact, .15 * pulse, -.20), ForearmL=-.70 * pulse))
    elif action == "message":
        parts["Head"] = (-.28 * pulse + .10 * swing, .50 * pulse, -.18 * pulse)
    elif action == "travel":
        rise = 1.23 * pulse
        parts.update(rotations(ArmL=(.19 * pulse, 0, -.23 - 1.24 * pulse),
                               ArmR=(.19 * pulse, 0, .23 + 1.24 * pulse),
                               ThighL=-.57 * pulse, ThighR=-.20 * pulse,
                               CalfL=.56 * pulse, CalfR=.34 * pulse, Head=(-.22 * pulse, .13 * swing, 0)))
    return parts, (0, rise, 0)


def quaternion(euler):
    """Compose local XYZ Euler rotations as a glTF XYZW quaternion."""
    x, y, z = (angle / 2 for angle in euler)
    sx, sy, sz = math.sin(x), math.sin(y), math.sin(z)
    cx, cy, cz = math.cos(x), math.cos(y), math.cos(z)
    return (sx * cy * cz + cx * sy * sz, cx * sy * cz - sx * cy * sz,
            cx * cy * sz + sx * sy * cz, cx * cy * cz - sx * sy * sz)


def animate(name, seconds):
    frames = round(seconds * 24)
    poses = [pose_sample(name, frame / frames) for frame in range(frames + 1)]
    track_names = poses[0][0]
    node_ids = {part["name"]: index for index, part in enumerate(nodes)}
    times = accessor(((seconds * frame / frames,) for frame in range(frames + 1)), "f", 5126, 1, "SCALAR", True)
    clip = {"name": name, "samplers": [], "channels": []}
    for target in track_names:
        values = [quaternion(parts[target]) for parts, _ in poses]
        if all(value == (0., 0., 0., 1.) for value in values):
            continue
        add_track(clip, node_ids[target], "rotation", times, accessor(values, "f", 5126, 4, "VEC4"))
    add_track(clip, root, "translation", times, accessor((at for _, at in poses), "f", 5126, 3, "VEC3"))
    if name in {"phone", "phone_sit"}:
        at = nodes[phone_socket]["translation"]
        tilt = quaternion((.38, .04, -.06))
        offsets = [(at[0], at[1] + .009 * math.sin(frame / frames * math.tau), at[2]) for frame in range(frames + 1)]
        add_track(clip, phone_socket, "translation", times, accessor(offsets, "f", 5126, 3, "VEC3"))
        add_track(clip, phone_socket, "rotation", times, accessor([tilt] * (frames + 1), "f", 5126, 4, "VEC4"))
    return clip


def add_track(clip, target, path, input_index, output_index):
    clip["channels"].append({"sampler": len(clip["samplers"]), "target": {"node": target, "path": path}})
    clip["samplers"].append({"input": input_index, "output": output_index, "interpolation": "LINEAR"})


clip_seconds = {
    "idle": 2.4, "walk": .90, "run": .67, "carry": 1.8, "carry_walk": .90, "carry_run": .67,
    "sit": 2.5, "sit_down": .56, "stand_up": .50, "work": 1.3, "phone": 1.4, "inspect_wrist": 1.6,
    "pickup": .53, "stow": .46, "tap": .36, "place": .65, "move": .70, "hang": .88, "build": .86,
    "message": .94, "greet": 1.02, "wave": 1.08, "joy": 1.42, "thinking": 2.1, "sleepy": 2.6,
    "travel": 2.4, "phone_sit": 1.4, "wave_sit": 1.08, "joy_sit": 1.42, "thinking_sit": 2.1, "sleepy_sit": 2.6,
}
animations = [animate(name, length) for name, length in clip_seconds.items()]


def linear(channel):
    value = int(channel, 16) / 255
    return value / 12.92 if value <= .04045 else ((value + .055) / 1.055) ** 2.4


materials = [{"pbrMetallicRoughness": {"baseColorFactor": [linear(value[i:i+2]) for i in (0, 2, 4)] + [1],
                                     "metallicFactor": .0, "roughnessFactor": .55}} for value in palette]
materials[4]["emissiveFactor"] = [.21, .58, .54]
data = {"asset": {"version": "2.0", "generator": "Puffin Bay Harbor Robot"},
        "scene": 0, "scenes": [{"nodes": [root]}],
        "nodes": nodes, "materials": materials, "meshes": meshes, "accessors": accessors,
        "animations": animations, "skins": [{"joints": [head], "inverseBindMatrices": bind}],
        "bufferViews": views, "buffers": [{"byteLength": len(binary)}]}
header = json.dumps(data, separators=(",", ":")).encode("utf8")
header += b" " * (-len(header) % 4)
payload = (struct.pack("<III", 0x46546C67, 2, 28 + len(header) + len(binary))
           + struct.pack("<II", len(header), 0x4E4F534A) + header
           + struct.pack("<II", len(binary), 0x004E4942) + binary)
(source / "harbor-robot.glb").write_bytes(payload)
package = source.parents[1] / "game/assets/art/samples/addons/harbor-robot.zip"
with ZipFile(package, "w") as archive:
    for name in ("plugin.json", "harbor-robot.glb"):
        entry = ZipInfo(name)
        entry.external_attr = 0o100644 << 16
        archive.writestr(entry, (source / name).read_bytes(), compress_type=ZIP_DEFLATED)
print(len(nodes), len(meshes), len(payload), package)
