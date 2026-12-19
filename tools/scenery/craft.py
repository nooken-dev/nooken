"""Puffin Bay miniature meshing toolkit for Blender.

Coordinates are Y-up metres in the game's convention. Beveling, weighted normals,
AO ray casts and triangulation are baked using Blender. A small binary glTF writer
preserves the per-vertex material index and motion mask in TEXCOORD_0 so each
asset can share one draw surface with the rest of its palette.
"""

import json
import math
import random
import struct
import time
from functools import lru_cache
from math import cos, pi, sin
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

V = Vector
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
T = 2 * pi
out = Path(__file__).resolve().parents[2] / "island/scenery"
out.mkdir(exist_ok=True, parents=True)
if bpy.app.background:
    bpy.ops.wm.read_factory_settings(use_empty=True)
elif bpy.data.filepath or bpy.context.scene.objects:
    raise RuntimeError("Start a fresh background Blender process or an empty unsaved scene.")
batches = {}
stack = [Matrix.Identity(4)]
rng = random.Random()


def rand(a=0.0, b=1.0):
    return rng.uniform(a, b)


choose = rng.choice
# Material tags, see form.gdshader
(
    PLAIN,
    WOOD_X,
    WOOD_Y,
    WOOD_Z,
    TILE,
    WALL,
    PAINT,
    BRASS,
    GLASS,
    LAMP,
    DARK,
    STONE,
    LEAF,
    FRUIT,
    BLOOM,
    STEM,
    CLOTH,
    ROCK,
    SEA,
    LIGHT,
    CLOUD,
    HALO,
    TRIM,
) = range(23)


def rot(axis, angle):
    return Matrix.Rotation(angle, 3, axis)


def yf(angle):
    return rot("Y", angle)


class place:
    """Compose small shaped assemblies in member space."""

    def __init__(self, pos, turn=0.0, scale=1.0, rotation=None):
        m = (yf(turn) if rotation is None else rotation).to_4x4()
        self.mat = Matrix.Translation(pos) @ m @ Matrix.Scale(scale, 4)

    def __enter__(self):
        stack.append(stack[-1] @ self.mat)

    def __exit__(self, *args):
        stack.pop()


@lru_cache(None)
def rgb(hex_string):
    out = []
    for k in (0, 2, 4):
        c = int(hex_string[k : k + 2], 16) / 255.0
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return V(out)


def col(c):
    return rgb(c) if isinstance(c, str) else V(c)


def tint(c, t):
    return col(c) * t


def lerp(a, b, t):
    return col(a).lerp(col(b), t)


def reset(name):
    rng.seed("Kittiwake " + name)
    batches.clear()
    del stack[1:]


class motion_group:
    """Mark a compound articulated part without splitting its draw surface."""

    def __init__(self, value):
        self.value = value

    def __enter__(self):
        self.prior = {key: len(data[4]) for key, data in batches.items()}

    def __exit__(self, *args):
        for key, data in batches.items():
            mask = data[4]
            start = self.prior.get(key, 0)
            mask[start:] = [self.value] * (len(mask) - start)


def solid(verts, faces, color, category=PLAIN, bevel=0.0, smooth=False, motion=0.0, segments=2):
    key = (bevel, segments, smooth)
    pos, fs, colors, tags, mask = batches.setdefault(key, ([], [], [], [], []))
    base = len(pos)
    pos.extend(stack[-1] @ V(v) for v in verts)
    fs.extend([[i + base for i in f] for f in faces])
    if isinstance(color, list):
        colors.extend([col(c) for c in color])
    else:
        colors.extend([col(color)] * len(verts))
    tags.extend([category] * len(verts))
    mask.extend(motion if isinstance(motion, list) else [motion] * len(verts))


def box(pos, sz, c, category=PLAIN, b=0.016, rotate=None, segments=2):
    center = V(pos)
    p = [V((x * sz[0] / 2, y * sz[1] / 2, z * sz[2] / 2)) for z in (-1, 1) for y in (-1, 1) for x in (-1, 1)]
    if rotate is not None:
        p = [rotate @ v for v in p]
    solid(
        [center + v for v in p],
        [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (1, 3, 7, 5), (0, 4, 6, 2)],
        c,
        category,
        min(b, min(sz) * 0.476),
        segments=segments,
    )


def prism(points, z, width, c, category=PLAIN, b=0.008, smooth=False, segments=2):
    # Extrude a planar list of (x, y) points by a thickness along Z.
    n = len(points)
    pos = [(x, y, z + s * width * 0.5) for s in (-1, 1) for x, y in points]
    fs = [[i, (i + 1) % n, n + (i + 1) % n, n + i] for i in range(n)]
    fs.extend([list(range(n)), list(range(n, 2 * n))])
    solid(pos, fs, c, category, min(b, width * 0.45), smooth, segments=segments)


def lathe(pos, sections, c, category=PLAIN, n=16, rotate=None, motion=0, smooth=True):
    # Section tuple (height, radial x, radial z, x offset, z offset, shade).
    p = []
    colors = []
    masks = []
    center = V(pos)
    for k, row in enumerate(sections):
        y, rx = row[:2]
        rz = row[2] if len(row) > 2 else rx
        dx, dz = row[3:5] if len(row) > 4 else (0, 0)
        shade = row[5] if len(row) > 5 else 1.0
        for i in range(n):
            a = T * i / n
            v = V((dx + rx * cos(a), y, dz + rz * sin(a)))
            if rotate is not None:
                v = rotate @ v
            p.append(center + v)
            colors.append(tint(c, shade))
            masks.append(motion[k] if isinstance(motion, list) else motion)
    fs = [
        [j * n + i, j * n + (i + 1) % n, (j + 1) * n + (i + 1) % n, (j + 1) * n + i]
        for j in range(len(sections) - 1)
        for i in range(n)
    ]
    fs.extend([list(range(n)), list(range(len(p) - n, len(p)))])
    solid(p, fs, colors, category, smooth=smooth, motion=masks)


def orb(pos, radii, c, category=PLAIN, n=10, m=6, rotate=None, motion=0.0, shade=0.0, exponent=1.0):
    if isinstance(radii, (int, float)):
        radii = (radii,) * 3
    sections = []
    for i in range(m + 1):
        t = pi * (i / m - 0.5) * 0.997
        y = math.copysign(abs(sin(t)) ** exponent, sin(t))
        r = cos(t) ** exponent
        sections.append((radii[1] * y, radii[0] * r, radii[2] * r, 0, 0, 1 + y * shade))
    lathe(pos, sections, c, category, n, rotate, motion)


def axis(a, b):
    w = (V(b) - V(a)).normalized()
    return Y.rotation_difference(w).to_matrix()


def rod(a, b, r, c, category=PLAIN, top=None, n=10, rounding=0.0, motion=0.0):
    a, b = V(a), V(b)
    d = b - a
    h = d.length
    if h < 0.0001:
        return
    s = top if top is not None else r
    rot = axis(a, b)
    if rounding:
        w = min(rounding, h * 0.3, r * 0.56, s * 0.56)
        lathe(
            a,
            [(0, r - w), (0.3 * w, r - 0.3 * w), (w, r), (h - w, s), (h - 0.3 * w, s - 0.3 * w), (h, s - w)],
            c,
            category,
            n,
            rot,
            motion,
        )
    else:
        # Ends need a seam more than a subtly tapered profile.
        lathe(a, [(0, r * 0.975), (0.008 * h, r), (0.992 * h, s), (h, s * 0.975)], c, category, n, rot, motion)


def path(points, r, c, category=PLAIN, n=8, close=False, motion=0.0, smooth=True):
    pts = list(map(V, points))
    count = len(pts)
    vs = []
    fs = []
    motions = []
    colors = []
    u = None
    for i, a in enumerate(pts):
        p = pts[i - 1] if close or i else a
        q = pts[(i + 1) % count] if close or i < count - 1 else a
        d = (q - p).normalized()
        u = d.orthogonal().normalized() if u is None else (u - d * u.dot(d)).normalized()
        v = d.cross(u)
        rr = r[i] if isinstance(r, list) else r
        for j in range(n):
            t = T * j / n
            vs.append(a + (u * cos(t) + v * sin(t)) * rr)
            motions.append(motion[i] if isinstance(motion, list) else motion)
            colors.append(c[i] if isinstance(c, list) else c)
            if close or i < count - 1:
                k = (i + 1) % count
                fs.append([i * n + j, i * n + (j + 1) % n, k * n + (j + 1) % n, k * n + j])
    if not close:
        fs.extend([list(range(n)), list(range(len(vs) - n, len(vs)))])
    solid(vs, fs, colors, category, smooth=smooth, motion=motions)


def hoop(center, r, tube, c, category=PLAIN, n=18, sides=6, plane="z"):
    x, y, z = center
    pts = [
        (x + r * cos(a), y + r * sin(a), z) if plane == "z" else (x + r * cos(a), y, z + r * sin(a))
        for a in (T * i / n for i in range(n))
    ]
    path(pts, tube, c, category, n=sides, close=True)


def point_leaf(start, tip, w, c, category=LEAF, curve=0.16, tangent=None, motion=0.0, norm=Y):
    """Convex folded leaf with a bright midrib, tapered tip and shaded edge."""
    a, b = V(start), V(tip)
    d = b - a
    u = d.cross(norm).normalized() if tangent is None else V(tangent).normalized()
    if u.length < 0.02:
        u = d.orthogonal().normalized()
    axis = u.cross(d).normalized()
    if axis.dot(norm) < 0:
        axis = -axis
    mid = a.lerp(b, 0.50) + axis * d.length * curve
    up = mid + axis * w * 0.30
    low = mid - axis * w * 0.28
    p = [a, mid + u * w, up, mid - u * w, b, low]
    fs = [[0, 1, 2], [0, 2, 3], [2, 1, 4], [2, 4, 3], [1, 0, 5], [0, 3, 5], [1, 5, 4], [5, 3, 4]]
    colors = [tint(c, f) for f in [0.62, 0.91, 1.18, 1.0, 1.09, 0.74]]
    solid(p, fs, colors, category, smooth=True, motion=motion)


def align(bytes_):
    return (-len(bytes_)) % 4


def save_glb(name, positions, normals, colors, uv, indices):
    blob = bytearray()
    views = []
    accessors = []

    def attribute(data, fmt, kind, target=34962, bounds=None, normalized=False):
        k, v = fmt
        count = len(data) // k
        size = len(blob)
        blob.extend(struct.pack("<" + str(len(data)) + v, *data))
        view = {"buffer": 0, "byteOffset": size, "byteLength": len(blob) - size, "target": target}
        a = {
            "bufferView": len(views),
            "componentType": kind,
            "count": count,
            "type": ["SCALAR", "VEC2", "VEC3", "VEC4"][k - 1],
        }
        if bounds:
            a["min"], a["max"] = bounds
        if normalized:
            a["normalized"] = True
        views.append(view)
        accessors.append(a)
        blob.extend(bytes(align(blob)))
        return len(accessors) - 1

    bounds = ([min(positions[k::3]) for k in range(3)], [max(positions[k::3]) for k in range(3)])
    attrs = {
        "POSITION": attribute(positions, (3, "f"), 5126, bounds=bounds),
        "NORMAL": attribute(normals, (3, "f"), 5126),
        "COLOR_0": attribute(colors, (4, "B"), 5121, normalized=True),
        "TEXCOORD_0": attribute(uv, (2, "f"), 5126),
    }
    index = attribute(indices, (1, "I"), 5125, target=34963)
    spec = {
        "asset": {"version": "2.0", "generator": "Puffin Bay / Blender 5.2"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"name": name, "primitives": [{"attributes": attrs, "indices": index, "material": 0}]}],
        "materials": [{"name": "BayPigment", "pbrMetallicRoughness": {"metallicFactor": 0.0, "roughnessFactor": 0.77}}],
        "buffers": [{"byteLength": len(blob)}],
        "bufferViews": views,
        "accessors": accessors,
    }
    heading = json.dumps(spec, separators=(",", ":")).encode("utf-8")
    heading += b" " * align(heading)
    length = 28 + len(heading) + len(blob)
    blob = (
        struct.pack("<4sIII4s", b"glTF", 2, length, len(heading), b"JSON")
        + heading
        + struct.pack("<I4s", len(blob), b"BIN\x00")
        + blob
    )
    asset = out / (name + ".glb")
    if not asset.exists() or asset.read_bytes() != blob:
        asset.write_bytes(blob)
    print(
        f"{name}: {len(indices) // 3} tris, {len(positions) // 3} verts. {len(blob) // 1024} KiB. Bounds {[[round(x, 3) for x in r] for r in bounds]}",
        flush=True,
    )


def bake(name, ao=0, radius=0.23, depth=0.46):
    """Batch disconnected components by bevel, then ray-bake soft crevice shade."""
    t0 = time.perf_counter()
    meshes = []
    global_vertices = []
    global_faces = []
    for (b, segs, smooth), (pts, faces, colors, tags, weights) in batches.items():
        me = bpy.data.meshes.new("Fitted")
        me.from_pydata(pts, [], faces)
        me.update(calc_edges=True)
        if me.validate(verbose=False):
            print(name, "Repaired loose faces", b, len(pts))
        mesh_color = me.color_attributes.new("Pigment", "FLOAT_COLOR", "POINT")
        mesh_color.data.foreach_set("color", [x for c in colors for x in (*c, 1.0)])
        # Labels and weights remain exact per disconnected component through beveling.
        me.attributes.new("Kind", "FLOAT", "POINT").data.foreach_set("value", tags)
        me.attributes.new("Weight", "FLOAT", "POINT").data.foreach_set("value", weights)
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(me)
        bm.free()
        ob = bpy.data.objects.new("Brewer", me)
        bpy.context.scene.collection.objects.link(ob)
        if smooth:
            me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
        if b > 0:
            m = ob.modifiers.new("Soft edges", "BEVEL")
            m.width = b
            m.segments = segs
            m.limit_method = "ANGLE"
            m.angle_limit = 0.37
            m.harden_normals = True
            bpy.context.view_layer.objects.active = ob
            bpy.ops.object.modifier_apply(modifier=m.name)
        me = ob.data
        me.calc_loop_triangles()
        me.update()
        off = len(global_vertices)
        global_vertices.extend(v.co.copy() for v in me.vertices)
        global_faces.extend(tuple(i + off for i in tri.vertices) for tri in me.loop_triangles)
        meshes.append((ob, off))
    bvh = BVHTree.FromPolygons(global_vertices, global_faces, all_triangles=True) if ao else None
    dirs = []
    for i in range(ao):
        z = (i + 0.78) / (ao + 0.36)
        u = math.sqrt(1 - z * z)
        dirs.append((u * cos(i * 2.399963), u * sin(i * 2.399963), z))
    positions = []
    normals = []
    indices = []
    colors = []
    uv = []
    lookup = {}
    for ob, off in meshes:
        me = ob.data
        cattr = me.color_attributes["Pigment"].data
        tattr = me.attributes["Kind"].data
        wattr = me.attributes["Weight"].data
        ns = me.corner_normals
        for tri in me.loop_triangles:
            if tri.area < 1e-11:
                continue
            for corner, vid in zip(tri.loops, tri.vertices):
                n = ns[corner].vector.copy()
                if n.length < 0.5:
                    n = tri.normal.copy()
                key = (off + vid, *(round(f * 1000) for f in n))
                idx = lookup.get(key)
                if idx is None:
                    idx = len(positions) // 3
                    lookup[key] = idx
                    v = global_vertices[off + vid]
                    positions.extend(v)
                    normals.extend(n.normalized())
                    base = 1.0
                    if bvh:
                        u = n.orthogonal().normalized()
                        q = n.cross(u)
                        start = v + n * 0.002
                        total = 0.0
                        for x, y, z in dirs:
                            hit = bvh.ray_cast(start, u * x + q * y + n * z, radius)[3]
                            if hit is not None:
                                total += 1.0 - (hit / radius) ** 0.715
                        base = 1.0 - depth * total / ao
                    rgba = cattr[vid].color
                    colors.extend([min(255, max(0, round(base * x * 255))) for x in rgba[:3]] + [255])
                    uv.extend([round(tattr[vid].value) / 32.0, wattr[vid].value])
                indices.append(idx)
        bpy.data.objects.remove(ob, do_unlink=True)
    save_glb(name, positions, normals, colors, uv, indices)
    print("  bake time", round(time.perf_counter() - t0, 2), "sec", flush=True)
    return bvh
