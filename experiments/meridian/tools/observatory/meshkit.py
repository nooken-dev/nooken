"""Small, deterministic colored mesh writer for the Meridian instrument.

All authoring takes place in metres, in right handed Y-up coordinates.
There are no third-party libraries, editor data files or export plug-ins.
"""
import json
from math import cos, pi, sin, sqrt, tau
from struct import pack


class V(tuple):
    def __new__(cls, x, y, z):
        return tuple.__new__(cls, (x, y, z))

    def __add__(a, b):
        return V(a[0] + b[0], a[1] + b[1], a[2] + b[2])

    def __sub__(a, b):
        return V(a[0] - b[0], a[1] - b[1], a[2] - b[2])

    def __neg__(a):
        return V(-a[0], -a[1], -a[2])

    def __mul__(a, b):
        return V(a[0] * b, a[1] * b, a[2] * b)

    __rmul__ = __mul__

    def dot(a, b):
        return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

    def cross(a, b):
        return V(a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])

    def unit(a):
        return a * (1.0 / sqrt(a.dot(a)))


X, Y, Z = V(1, 0, 0), V(0, 1, 0), V(0, 0, 1)
ORIGIN = V(0, 0, 0)


def ring_uv(a):
    return cos(a) * X + sin(a) * Y


def color(value):
    # Store linear coverage in glTF, including in the shader-free preview.
    return V(*(int(value[i:i + 2], 16) / 255.0 for i in (0, 2, 4)))


def linear(value):
    return max(0, min(255, round(255 * pow((value + .055) / 1.055, 2.4))))


def mix(a, b, factor):
    return a + (b - a) * factor


class Frame:
    def __init__(self, origin=ORIGIN, u=X, v=Y, w=Z):
        self.o, self.u, self.v, self.w = origin, u, v, w

    def vector(self, p):
        return self.u * p[0] + self.v * p[1] + self.w * p[2]

    def __call__(self, x, y, z=0.0):
        return self.o + self.vector((x, y, z))

    def moved(self, x=0.0, y=0.0, z=0.0):
        return Frame(self(x, y, z), self.u, self.v, self.w)

    def turn(self, a):
        return Frame(self.o, cos(a) * self.u + sin(a) * self.v,
                     -sin(a) * self.u + cos(a) * self.v, self.w)

    def floor(self):
        return Frame(self.o, self.u, -self.w, self.v)


class Mesh:
    def __init__(self, name, origin=ORIGIN):
        self.name = name
        self.origin = origin
        self.vertices = {}
        self.indices = []

    def face(self, points, paint, kind=0, normal=None, normals=None, uv=None):
        """A convex surface with optional per-vertex vectors, colors and UVs."""
        e = (points[1] - points[0]).cross(points[2] - points[0])
        if e.dot(e) < 1e-15:
            raise ValueError(f"Degenerate face in {self.name}")
        if normal is None:
            normal = e.unit() if not normals else normals[0]
        ids = []
        for i, p in enumerate(points):
            n = normals[i] if normals else normal
            shade = paint[i] if isinstance(paint, list) else paint
            attr = uv[i] if uv else (kind, .5)
            key = p, n, shade, attr
            ids.append(self.vertices.setdefault(key, len(self.vertices)))
        if e.dot(normal) < 0:
            ids.reverse()
        for i in range(2, len(ids)):
            self.indices.extend((ids[0], ids[i - 1], ids[i]))

    def bar(self, f, width, height, depth, paint, kind=0, bevel=0):
        """Box or chamfered block. Front plane is local +Z."""
        x, y = width * .5, height * .5
        pts = outline(x, y, bevel)
        self.slab(f, pts, depth, paint, kind)

    def slab(self, f, shape, depth, paint, kind=0, back=True):
        # shape is a counterclockwise polygon in the frame's XY plane.
        front = [f(x, y, depth * .5) for x, y in shape]
        rear = [f(x, y, -depth * .5) for x, y in shape]
        self.face(front, paint, kind, f.w)
        if back:
            self.face(rear, paint, kind, -f.w)
        for i in range(len(shape)):
            self.face([front[i-1], rear[i-1], rear[i], front[i]], paint, kind)

    def band(self, f, profile, paint, kind=0, n=48, start=0, sweep=tau, caps=False, loop=False):
        """Spin (radius, offset) along the local XY plane, around local +Z.
        Walk profile from the inner edge up the face, outwards, then down.
        """
        if loop:
            profile = profile + [profile[0]]
        points = []
        for i in range(n + 1):
            a = start + sweep * (i / n)
            ray = cos(a) * f.u + sin(a) * f.v
            row = [f.o + r * ray + h * f.w for r, h in profile]
            if i == 0:
                if caps:
                    self.face(row, paint, kind, f.turn(a).v * -1)
            else:
                for j in range(1, len(profile)):
                    r0, h0 = profile[j-1]
                    r1, h1 = profile[j]
                    radial, axial = h0 - h1, r1 - r0
                    left = (radial * before + axial * f.w).unit()
                    right = (radial * ray + axial * f.w).unit()
                    pts = [points[j-1], points[j], row[j], row[j-1]]
                    norms = [left, left, right, right]
                    if r0 == 0:
                        del pts[-1], norms[-1]
                    elif r1 == 0:
                        del pts[2], norms[2]
                    self.face(pts, paint, kind, normals=norms)
            points, before = row, ray
        if caps:
            self.face(row, paint, kind, f.turn(a).v)

    def ring(self, f, radius, width, depth, paint, kind=0, **opts):
        a, b = radius - .5 * width, radius + .5 * width
        z = depth * .5
        self.band(f, [(a, -z), (a, z), (b, z), (b, -z)], paint, kind, loop=True, **opts)

    def oval(self, f, dims, paint, kind=0, n=24, lats=12):
        columns = []
        for j in range(lats + 1):
            b = pi * (j / lats - .5)
            row = []
            for i in range(n):
                a = tau * (i / n)
                d = (cos(a) * cos(b), sin(a) * cos(b), sin(b))
                p = f(*(d[c] * dims[c] for c in range(3)))
                norm = f.vector(tuple(d[c] / dims[c] for c in range(3))).unit()
                row.append((p, norm))
            if j > 0:
                prev = columns[-1]
                for i in range(n):
                    data = [prev[i-1], prev[i], row[i], row[i-1]]
                    if j == 1:
                        del data[0]
                    if j == lats:
                        del data[2]
                    pts, normals = zip(*data)
                    self.face(pts, paint, kind, normals=normals)
            columns.append(row)


def outline(x, y, b):
    if not b:
        return [(-x, -y), (x, -y), (x, y), (-x, y)]
    return [(-x+b, -y), (x-b, -y), (x, -y+b), (x, y-b),
            (x-b, y), (-x+b, y), (-x, y-b), (-x, -y+b)]


def save_glb(filename, batches):
    root = {"asset": {"version": "2.0", "generator": "Meridian survey instrument"},
            "scene": 0, "scenes": [{"nodes": list(range(len(batches)))}],
            "accessors": [], "bufferViews": [], "materials": [], "nodes": [], "meshes": []}
    buf = bytearray()

    def block(values, fmt, shape, component, is_index=False, **extra):
        index = len(root["bufferViews"])
        data = b''.join(pack('<' + fmt, *v) for v in values)
        root["bufferViews"].append({"buffer": 0, "byteLength": len(data),
                                    "byteOffset": len(buf), "target": 34963 if is_index else 34962})
        buf.extend(data)
        buf.extend(b'\0' * (-len(buf) % 4))
        root["accessors"].append(dict(bufferView=index, componentType=component,
                                      count=len(values), type=shape, **extra))
        return index

    for index, mesh in enumerate(batches):
        p, n, c, uv = zip(*mesh.vertices)
        colors = [(*map(linear, rgb), 255) for rgb in c]
        xyz = block(p, '3f', 'VEC3', 5126, min=list(map(min, zip(*p))), max=list(map(max, zip(*p))))
        attributes = dict(POSITION=xyz, NORMAL=block(n, '3f', 'VEC3', 5126),
                          COLOR_0=block(colors, '4B', 'VEC4', 5121, normalized=True),
                          TEXCOORD_0=block(uv, '2f', 'VEC2', 5126))
        ids = [(i,) for i in mesh.indices]
        assert max(mesh.indices) < 65535
        primitive = dict(attributes=attributes, indices=block(ids, 'H', 'SCALAR', 5123, True), material=index)
        root["materials"].append({"name": mesh.name,
            "pbrMetallicRoughness": {"metallicFactor": .2 if index else 0, "roughnessFactor": .64},
            "doubleSided": mesh.name == "Streamers"})
        root["meshes"].append({"name": mesh.name, "primitives": [primitive]})
        root["nodes"].append({"name": mesh.name, "mesh": index, "translation": list(mesh.origin)})
        print(mesh.name, len(mesh.vertices), 'vertices', len(mesh.indices) // 3, 'triangles')
    root["buffers"] = [{"byteLength": len(buf)}]
    description = json.dumps(root, separators=(',', ':')).encode()
    description += b' ' * (-len(description) % 4)
    with filename.open('wb') as out:
        out.write(pack('<4sII', b'glTF', 2, 28 + len(description) + len(buf)))
        out.write(pack('<I4s', len(description), b'JSON'))
        out.write(description)
        out.write(pack('<I4s', len(buf), b'BIN\0'))
        out.write(buf)
