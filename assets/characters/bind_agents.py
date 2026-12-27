"""Bind the textured Tripo references in the Blender masters to the crew rig."""

import argparse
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
          "ThighL", "CalfL", "FootL", "ThighR", "CalfR", "FootR")
# Normalized scan heights for the neck and waist, then fitted top height,
# maximum head half-width, and normalized eye and mouth centers.
FITS = {
    "rabbit": (.44, .25, 1.94, .46, (.109, .635), .543),
    "puffin": (.53, .25, 1.60, .48, (.111, .756), .647),
    "fox": (.47, .26, 1.73, .50, (.105, .661), .557),
    "owl": (.53, .25, 1.56, .47, (.107, .748), .647),
    "axolotl": (.56, .26, 1.55, .71, (.107, .750), .677),
    "red_panda": (.55, .26, 1.64, .48, (.105, .755), .674),
    "otter": (.55, .26, 1.64, .44, (.103, .792), .704),
    "hermes": (.52, .27, 1.485, .51, (.107, .704), .636),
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
        assert accessor["componentType"] == 5126 and "byteStride" not in view
        return np.frombuffer(self.data, dtype="<f4", offset=offset,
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
    neck, waist, top, width, _, _ = profile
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


def vertex_bindings(kind, pts):
    x, y, z = pts.T
    az = np.abs(x)
    left = x < 0.
    hermes = kind == "hermes"
    neck_height = .68 if hermes else .86
    arm = smooth(.162, .285, az) * smooth(.29, .44, y)
    arm *= 1. - smooth(neck_height - .144, neck_height - .029, y)
    elbow = 1. - smooth(.47 if hermes else .496, .54 if hermes else .585, y)
    palm = 1. - smooth(.33 if hermes else .370, .425 if hermes else .466, y)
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
    below = (1. - head) * (1. - arm) * (1. - tail)
    weights = [below * (1. - leg), head_rigid, (1. - head) * (1. - arm) * tail,
               head * ear * left, head * ear * ~left, head * (1. - ear) * bill]
    for side in (left, ~left):
        weights.extend((arm * side * (1. - elbow),
                        arm * side * elbow * (1. - palm), arm * side * elbow * palm))
    for side in (left, ~left):
        weights.extend((below * leg * side * (1. - knee),
                        below * leg * side * knee * (1. - ankle), below * leg * side * knee * ankle))
    full = np.column_stack(weights)
    joints = np.argsort(-full, axis=1)[:, :4]
    weights = np.take_along_axis(full, joints, axis=1)
    weights /= weights.sum(axis=1, keepdims=True)
    coat = smooth(.382, .481, y) * (1. - smooth(neck_height - .021, neck_height + .035, y))
    coat *= (1. - arm * palm) * (1. - tail)
    return joints.astype("<u2"), weights.astype("<f4"), coat


def expressions(name, raw, pts, profile):
    _, _, top, _, (eye_x, eye_y), mouth_y = profile
    x, y, z = np.asarray(raw[:, [2, 1, 0]], dtype=float).T
    x = -x
    face = smooth(.065, .195, z)
    if name == "puffin":
        face = smooth(.047, .165, z)
    for center in (-eye_x, eye_x):
        dx = (x - center) / .087
        dy = (y - eye_y) / .107
        blend = np.exp(-(dx * dx * 1.35 + dy * dy * 1.5)) * face
        delta = np.zeros_like(pts)
        delta[:, 1] = (eye_y - y) * blend * top * 1.48
        yield delta.astype("<f4")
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
    joints, weights, coat = vertex_bindings(name, pts)
    normals = file.coords(attrs["NORMAL"], 3)[:, [2, 1, 0]].astype(float)
    normals[:, 0] *= -1.
    normals[:, 0] /= scales[0]
    normals[:, 1] /= scales[1]
    normals[:, 2] /= scales[2]
    normals /= np.maximum(1e-9, np.linalg.norm(normals, axis=1, keepdims=True))
    pigment = np.ones((len(raw), 4), dtype="<f4")
    pigment[:, 0] = coat
    file.replace(attrs["POSITION"], pts.astype("<f4"), bounds=True)
    file.replace(attrs["NORMAL"], normals.astype("<f4"))
    attrs.update(COLOR_0=file.add(pigment, "VEC4"),
                 JOINTS_0=file.add(joints, "VEC4", 5123),
                 WEIGHTS_0=file.add(weights, "VEC4"))
    primitive["targets"] = [{"POSITION": file.add(delta, "VEC3", bounds=True)}
                            for delta in expressions(name, raw, pts, profile)]
    mesh["weights"] = [0., 0., 0., 0.]
    mesh["extras"] = {"targetNames": ["BlinkL", "BlinkR", "Smile", "Jaw"]}
    mesh["name"] = "Tripo companion"
    doc["nodes"] = ([{"name": "Regenerated", "mesh": 0, "skin": 0},
                     {"name": "Bind", "children": list(range(2, 2 + len(JOINTS)))}]
                    + [{"name": name} for name in JOINTS])
    doc["scenes"] = [{"nodes": [0, 1]}]
    doc["skins"] = [{"name": "Crew", "skeleton": 1, "joints": doc["nodes"][1]["children"]}]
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
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    stale = []
    with TemporaryDirectory() as temp:
        for name in FITS:
            relative = (f"game/world/people/agents/{name}.glb" if name != "hermes"
                        else "plugins/hermes/godot/character/hermes_tripo.glb")
            source = Path(temp) / f"{name}.glb"
            export_scan(name, source)
            output = args.out / relative
            generated = Path(temp) / relative if args.check else output
            build(name, source, generated)
            if args.check and (not output.exists() or output.read_bytes() != generated.read_bytes()):
                stale.append(relative)
            else:
                print("OK", relative)
    if stale:
        raise RuntimeError(f"Stale agent surfaces {stale}")


if __name__ == "__main__":
    main()
