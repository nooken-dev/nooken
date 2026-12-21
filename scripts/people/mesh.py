"""Puffin Bay character modelling toolkit. Geometry is authored in Y-up metres.

The second UV set stores one palette coordinate and a soft ambient-bake value.
The same colours are written into glTF's vertex colours for ordinary viewers.
Only rigidly animated surfaces share a node. No runtime skeleton is required.
"""

import bpy
import json
import math
from pathlib import Path
from math import pi, sin, cos, sqrt
from mathutils import Vector, Euler
from mathutils.bvhtree import BVHTree

TAU = 2 * pi
OUT = Path(__file__).resolve().parents[2] / "game/world/people"

# Palette slots are shared across outfits and materials.
COLORS = {
    "lapis": "255157",
    "sea": "17a692",
    "mint": "82ded0",
    "butter": "fff2ce",
    "apricot": "ff623e",
    "rust": "bb4837",
    "melon": "f94e38",
    "citrus": "ffbb37",
    "hair": "703925",
    "hairdark": "482739",
    "hairglint": "b45c36",
    "skin": "ffa378",
    "rouge": "fd695a",
    "peach": "fb8957",
    "skinred": "e56e44",
    "chocolate": "422333",
    "iris": "562c32",
    "ink": "271c2c",
    "sugar": "fffaf0",
    "saddle": "b75c25",
    "leather": "743b27",
    "gold": "ffbd4f",
    "heel": "713746",
    "jeans": "374459",
    "denim": "4c697d",
    "leaf": "56be61",
    "fir": "19685a",
    "linen": "f4d68b",
    "oat": "d59757",
    "bark": "744029",
    "cocoa": "9c542e",
    "caramel": "c67b45",
    "biscuit": "ffd491",
    "cloud": "ffecce",
    "vanilla": "fff6d9",
    "navy": "25374e",
    "atlantic": "284c69",
    "haze": "59879b",
    "sunny": "ffac23",
    "tangelo": "f46b32",
    "lemon": "fed865",
    "silk": "fce2a1",
    "raspberry": "da3a46",
    "sorbet": "fd7c69",
    "teal": "148983",
    "duckegg": "73d5b2",
    "aqua": "91eee0",
    "deepsea": "204857",
    "lilac": "9d7397",
    "violet": "563966",
    "lip": "a84442",
    "tongue": "ff9486",
    "straw": "f2ba6a",
    "strawedge": "ffdd96",
    "beak": "ec5238",
    "berry": "a12532",
    "cinnamon": "9b432e",
    "honey": "e49746",
    "spark": "fffef2",
    "pine": "598949",
    "fern": "88be4a",
    "rose": "ed7971",
    "marsh": "849e69",
    "clay": "ce7337",
}
STYLE_OVERRIDES = [
    {},
    {
        "lapis": "3b3957",
        "sea": "7064ab",
        "mint": "f8a282",
        "butter": "fff0d6",
        "apricot": "db7193",
        "rust": "953f67",
        "melon": "b84770",
        "citrus": "ffad60",
        "hair": "412d44",
        "hairdark": "291e33",
        "hairglint": "7f455c",
        "skin": "f8bf99",
        "rouge": "ff7a79",
        "peach": "f29c7e",
        "skinred": "ce655c",
        "denim": "807692",
        "saddle": "9d5544",
        "leather": "643336",
        "jeans": "403053",
        "heel": "472a46",
    },
    {
        "lapis": "7a4725",
        "sea": "f6972a",
        "mint": "ffcf54",
        "butter": "fff7d5",
        "apricot": "76be55",
        "rust": "27694c",
        "melon": "138a73",
        "citrus": "ffb340",
        "hair": "522c25",
        "hairdark": "33212e",
        "hairglint": "814128",
        "skin": "bc653f",
        "rouge": "dc4c41",
        "peach": "b95431",
        "skinred": "85362a",
        "denim": "427471",
        "saddle": "148977",
        "leather": "2f5147",
        "jeans": "244856",
        "heel": "442937",
    },
    {
        "lapis": "75343a",
        "sea": "e85343",
        "mint": "f5724b",
        "butter": "fff2c9",
        "apricot": "288bb3",
        "rust": "28476f",
        "melon": "2b729a",
        "citrus": "ffd152",
        "hair": "b25c31",
        "hairdark": "703733",
        "hairglint": "d68a41",
        "skin": "ed9a67",
        "rouge": "f65d52",
        "peach": "e6794f",
        "skinred": "b8482c",
        "denim": "6398a5",
        "saddle": "ac5423",
        "leather": "66402c",
        "jeans": "2a6080",
        "heel": "4b2f38",
    },
]
slots = {c: i for i, c in enumerate(COLORS)}
# These pigments belong to the character. Cuffs and hems use the regular
# outfit slots, so a second window can change trim without changing species.
COATS = {
    "fox": {"teal": "217fee", "deepsea": "223c85", "cloud": "cadffa",
            "duckegg": "62cef8", "sugar": "fff9ef", "bark": "2a4369"},
    "red_panda": {"teal": "262638", "deepsea": "161626", "tangelo": "ea5423",
                  "cocoa": "a03222", "bark": "512837", "duckegg": "fbb04c"},
    "rabbit": {"teal": "933cbe", "deepsea": "512578", "lilac": "e7bcff",
               "rose": "fa78a6", "bark": "673369", "duckegg": "ff83bf"},
    "axolotl": {"cloud": "ffc8cb", "rose": "ff8e9b", "raspberry": "e93b68",
                "tongue": "ff7485", "teal": "177c93", "deepsea": "203e59", "duckegg": "ffac34"},
}


def V(v):
    return Vector(v)


def blender(v):
    return Vector((v[0], -v[2], v[1]))


def clamp(f, lo=0.0, hi=1.0):
    return max(lo, min(hi, f))


def spow(v, e):
    return math.copysign(abs(v) ** e, v)


def hermite(a, b, c, d, t):
    return b + 0.5 * t * ((c - a) + t * ((2 * a - 5 * b + 4 * c - d) + t * (3 * (b - c) + d - a)))


def curve(rows, sub):
    if sub <= 1:
        return rows
    seq = []
    for i in range(len(rows) - 1):
        a, b, c, d = rows[max(0, i - 1)], rows[i], rows[i + 1], rows[min(len(rows) - 1, i + 2)]
        for j in range(sub):
            seq.append(tuple(hermite(A, B, C, D, j / sub) for A, B, C, D in zip(a, b, c, d)))
    seq.append(rows[-1])
    return seq


def reset():
    global parts, current
    bpy.ops.wm.read_factory_settings(use_empty=True)
    parts = {}
    current = None


class Part:
    def __init__(self, name, pivot, parent):
        self.name = name
        self.pivot = V(pivot)
        self.parent = parent
        self.verts = []
        self.faces = []
        self.uv = []
        self.tint = []
        self.mesh = None
        self.obj = None


def part(name, pivot=(0, 0, 0), parent=None):
    global current
    if name not in parts:
        parts[name] = Part(name, pivot, parent)
    current = parts[name]
    return current


def vertex(p, color, shade, uv):
    i = len(current.verts)
    current.verts.append(blender(p))
    current.uv.append(uv)
    current.tint.append((slots[color], shade))
    return i


def surface(rings, cap=True, flip=False):
    n = len(rings[0])
    for lo, hi in zip(rings, rings[1:]):
        for j in range(n):
            k = (j + 1) % n
            f = (lo[j], lo[k], hi[k], hi[j])
            current.faces.append(f[::-1] if flip else f)
    if cap:
        current.faces.append(tuple(rings[0] if flip else reversed(rings[0])))
        current.faces.append(tuple(reversed(rings[-1]) if flip else rings[-1]))


def loft(rows, c, n=24, sub=1, ex=1.0, warp=None, light=0.18, cap=True):
    """Profile rows = (y, radius_x, radius_z, centre_x=0, centre_z=0)."""
    rows = curve([tuple(r) + (0,) * (5 - len(r)) for r in rows], sub)
    rings = []
    for k, (y, rx, rz, x, z) in enumerate(rows):
        row = []
        v = k / (len(rows) - 1)
        for j in range(n):
            a = TAU * j / n
            pos = (x + max(rx, 0.00008) * spow(sin(a), ex), y, z + max(rz, 0.00008) * spow(cos(a), ex))
            shade = 1 + light * (v - 0.5)
            if warp:
                pos, amp = warp(pos, a, v)
                shade *= amp
            row.append(vertex(pos, c, shade, (j / n, v)))
        rings.append(row)
    surface(rings, cap)


def orb(p, r, c, n=16, m=10, e=1.0, rot=None, ink=None, light=0.19, shape=None):
    """Ellipsoid or softened cube. e is the inverse superellipsoid exponent."""
    x, y, z = p
    rx, ry, rz = r
    ex, ey = e if isinstance(e, tuple) else (e, e)
    M = Euler(rot, "XYZ").to_matrix() if rot else None
    rings = []
    for k in range(m + 1):
        v = k / m
        u = (v - 0.5) * (pi - 0.012)
        row = []
        for j in range(n):
            a = TAU * j / n
            local = V(
                (
                    rx * spow(sin(a), ex) * spow(cos(u), ey),
                    ry * spow(sin(u), ey),
                    rz * spow(cos(a), ex) * spow(cos(u), ey),
                )
            )
            if shape:
                local = V(shape(local, a, u))
            pt = (M @ local if M else local) + V(p)
            shade = 1 + light * 0.5 * sin(u)
            if ink:
                shade *= ink(pt, a, u)
            row.append(vertex(pt, c, shade, (j / n, v)))
        rings.append(row)
    surface(rings)


def strand(
    rows, c, n=10, sub=2, out=(0, 0, 1), center=None, fade=0.0, cap=True, start=1.0, tip=1.0, warp=None
):
    """Sweep a variable elliptic section along a spatial Catmull-Rom guide."""
    seq = curve([tuple(row) if len(row) == 5 else (*row, row[-1]) for row in rows], sub)
    rings = []
    previous = None
    for k, row in enumerate(seq):
        p = V(row[:3])
        w, d = map(lambda v: max(0.00008, v), row[3:])
        t = (V(seq[min(k + 1, len(seq) - 1)][:3]) - V(seq[max(k - 1, 0)][:3])).normalized()
        front = p - V(center) if center is not None else V(out)
        across = t.cross(front)
        if across.length < 0.001:
            across = previous or t.orthogonal()
        across.normalize()
        if previous is not None and across.dot(previous) < 0:
            across = -across
        previous = across
        front = across.cross(t).normalized()
        row = []
        v = k / (len(seq) - 1)
        dye = c[k] if isinstance(c, list) else c
        for j in range(n):
            a = TAU * j / n
            q = p + across * (sin(a) * w) + front * (cos(a) * d)
            shade = (start + (tip - start) * v) * (1 + fade * cos(a))
            if warp:
                q, amp = warp(q, a, v)
                shade *= amp
            row.append(vertex(q, dye, shade, (j / n, v)))
        rings.append(row)
    surface(rings, cap)


def line(ps, r, c, n=7, sub=2, taper=0.72, out=(0, 0, 1)):
    strand(
        [
            (*p, (r if isinstance(r, (float, int)) else r[i]) * (taper if i in (0, len(ps) - 1) else 1.0))
            for i, p in enumerate(ps)
        ],
        c,
        n,
        sub,
        out=out,
    )


def circle(p, rad, r, c, n=20, plane="xy", warp=None):
    vs = []
    for i in range(n + 1):
        a = i * TAU / n
        x = rad[0] * cos(a)
        y = rad[1] * sin(a)
        q = V(p) + V((x, y, 0) if plane == "xy" else ((x, 0, y) if plane == "xz" else (0, x, y)))
        if warp:
            q = V(warp(q, a))
        vs.append(q)
    line(
        vs,
        r,
        c,
        n=6,
        sub=1,
        taper=1.0,
        out=(0, 1, 0) if plane == "xz" else ((1, 0, 0) if plane == "yz" else (0, 0, 1)),
    )


def stitches(ps, r, c, step=0.022, ratio=0.5):
    if len(ps) < 2:
        return
    dense = [V(p) for p in curve(ps, 5)]
    lens = [0.0]
    for a, b in zip(dense, dense[1:]):
        lens.append(lens[-1] + (b - a).length)

    def at(d):
        for j, L in enumerate(lens[1:]):
            if d <= L:
                return dense[j].lerp(dense[j + 1], (d - lens[j]) / max(0.00001, L - lens[j]))
        return dense[-1]

    count = max(1, round(lens[-1] / step))
    step = lens[-1] / count
    for i in range(count):
        p = at(step * (i + 0.5 - 0.5 * ratio))
        q = at(step * (i + 0.5 + 0.5 * ratio))
        line([p, q], r, c, n=5, sub=1, taper=1.0, out=(0, 0.81, 0.59))


def bake(name, ao_samples=12):
    palette = [
        tuple(((int(v[j : j + 2], 16) / 255 + 0.055) / 1.055) ** 2.4 for j in (0, 2, 4))
        for v in (COLORS | COATS.get(name, {})).values()
    ]
    keys = tuple(parts)
    mat = bpy.data.materials.new(name + "_pigment")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    shader = nodes.get("Principled BSDF")
    if shader is None:
        mat.use_nodes = True
        nodes = mat.node_tree.nodes
        shader = nodes.get("Principled BSDF")
    node = nodes.new("ShaderNodeVertexColor")
    node.layer_name = "Dye"
    mat.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = 0.66
    all_v = []
    all_f = []
    for key in keys:
        a = parts[key]
        if not a.verts:
            continue
        if key == "LocksFree":
            continue
        if key.startswith(("Hat", "Joy", "Phone", "Puff", "Bun", "Lash", "Surprise")):
            continue
        base = len(all_v)
        all_v.extend(a.verts)
        all_f.extend(tuple(base + i for i in f) for f in a.faces)
    bvh = BVHTree.FromPolygons(all_v, all_f, epsilon=0.000005) if ao_samples > 0 else None
    rays = []
    for i in range(ao_samples):
        a = i * 2.39996323
        t = sqrt((i + 0.5) / ao_samples)
        rays.append((cos(a) * t, sin(a) * t, sqrt(1 - t * t)))
    total_v = 0
    total_f = 0
    for key in keys:
        a = parts[key]
        mesh = None
        if a.verts:
            total_v += len(a.verts)
            total_f += sum(len(face) - 2 for face in a.faces)
            mesh = bpy.data.meshes.new(key)
            offset = blender(a.pivot)
            mesh.from_pydata([v - offset for v in a.verts], [], a.faces)
            mesh.polygons.foreach_set("use_smooth", [True] * len(a.faces))
            mesh.update()
            mesh.materials.append(mat)
            attrs = mesh.color_attributes.new("Dye", "FLOAT_COLOR", "POINT")
            colors = []
            uv2 = []
            for i, v in enumerate(a.verts):
                slot, shade = a.tint[i]
                if bvh:
                    normal = mesh.vertices[i].normal.copy()
                    across = normal.orthogonal().normalized()
                    right = across.cross(normal)
                    base = v + normal * 0.00095
                    dark = 0
                    for x, y, z in rays:
                        hit, _, _, dist = bvh.ray_cast(base, normal * z + right * x + across * y, 0.095)
                        if hit is not None:
                            dark += (max(0, 1 - dist / 0.095)) ** 1.65
                    shade *= 1 - 0.56 * dark / len(rays)
                shade = clamp(shade, 0.31, 1.49)
                colors.extend((*(min(1.0, ch * shade) for ch in palette[slot]), 1.0))
                uv2.append(((slot + 0.5) / 64.0, 1.0 - shade / 1.5))
            attrs.data.foreach_set("color", colors)
            mesh.color_attributes.active_color = attrs
            uv1 = mesh.uv_layers.new(name="Pattern")
            uv1.data.foreach_set("uv", [x for L in mesh.loops for x in a.uv[L.vertex_index]])
            paint = mesh.uv_layers.new(name="Palette")
            paint.data.foreach_set("uv", [x for L in mesh.loops for x in uv2[L.vertex_index]])
            mesh.uv_layers.active_index = 0
        obj = bpy.data.objects.new(key, mesh)
        a.obj = obj
        bpy.context.scene.collection.objects.link(obj)
        if a.parent:
            parent = parts[a.parent]
            obj.parent = parent.obj
            obj.location = blender(a.pivot - parent.pivot)
        else:
            obj.location = blender(a.pivot)
    path = OUT / (name + ".glb")
    bpy.ops.export_scene.gltf(
        filepath=str(path),
        export_format="GLB",
        export_yup=True,
        export_animations=False,
        export_vertex_color="MATERIAL",
        export_normals=True,
        export_tangents=False,
        export_texcoords=True,
        export_attributes=False,
    )
    print(
        f"{name}: {len(parts)} parts, {total_v} vertices, {total_f} triangles. {path.stat().st_size // 1024} kB"
    )
    with (OUT / "palettes.gd").open("w", newline="\n") as f:
        f.write("# Generated by scripts/people/craft.py. One row per outfit.\n")
        f.write("const SWATCHES = [\n")
        for style in STYLE_OVERRIDES:
            values = [style.get(k, v) for k, v in COLORS.items()]
            f.write("\t[\n")
            for i in range(0, len(values), 8):
                f.write("\t\t" + json.dumps(values[i : i + 8])[1:-1] + ",\n")
            f.write("\t],\n")
        f.write("]\n")
        f.write("const COATS = {\n")
        for species, dyes in COATS.items():
            values = ", ".join(f'{slots[k]}: "{v}"' for k, v in dyes.items())
            f.write(f'\t"{species}": {{{values}}},\n')
        f.write("}\n")
