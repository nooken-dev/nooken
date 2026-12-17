"""Orchard, conifers, verge flowers and sea stones."""

import math
from math import cos, pi, sin, sqrt

from craft import (
    BLOOM,
    FRUIT,
    LEAF,
    PLAIN,
    ROCK,
    STEM,
    WOOD_Y,
    T,
    V,
    X,
    Y,
    bake,
    choose,
    lathe,
    lerp,
    orb,
    path,
    place,
    point_leaf,
    rand,
    reset,
    rot,
    solid,
    tint,
)
from mathutils import Matrix
from trees import trunk, wind


def almond(start, end, normal, width, c, flex, detailed=False):
    """Curved pairs of orchard leaves, convex along the vein, tips drooping."""
    d = end - start
    side = d.cross(normal).normalized()
    up = side.cross(d).normalized()
    verts = []
    colors = []
    faces = []
    verts.append(start)
    colors.append(tint(c, 0.57))
    # Offset across the blade, lift from the vein and tint. Keep the same
    # leaf bases and tips at both levels so the pairs move together.
    rings = (0.28, 0.57, 0.838)
    n = 4
    if detailed:
        section = [
            (1, 0, 0.07), (0.61, 0.235, 0.21), (0, 0.39, 0.36), (-0.61, 0.235, 0.17),
            (-1, 0, 0.013), (-0.66, -0.156, -0.12), (0, -0.22, -0.2), (0.66, -0.156, -0.09),
        ]
        rings = (0.16, 0.35, 0.55, 0.74, 0.89)
        n = len(section)
    for t in rings:
        arc = math.sin(t * pi)
        off = start + d * t + up * (0.12 * d.length * arc)
        across = width * arc**0.79
        if detailed:
            for x, y, k in section:
                verts.append(off + x * across * side + up * (width * y))
                colors.append(tint(c, 0.72 + t * 0.33 + k))
        else:
            verts.extend((off + across * side, off + up * (width * 0.39), off - across * side, off - up * width * 0.22))
            colors.extend(tint(c, 0.72 + t * 0.33 + k) for k in (0.07, 0.34, 0.013, -0.2))
    verts.append(end)
    colors.append(tint(c, 1.06))
    tip = len(verts) - 1
    for i in range(n):
        j = (i + 1) % n
        faces.extend(([0, 1 + i, 1 + j], [tip - n + i, tip, tip - n + j]))
        for k in range(1, tip - n, n):
            faces.append([k + i, k + j, k + n + j, k + n + i])
    solid(verts, faces, colors, LEAF, smooth=True, motion=flex)


def puff(center, size, shade, light, tier, leaf_count=34, neighbor=(), n=15, m=10, flex=0.75, detailed=False):
    span = V(size)
    center = V(center)
    v = []
    f = []
    c = []
    motion = []
    shift = rand(-pi, pi)
    for i in range(m + 1):
        h = (i / m - 0.5) * pi * 0.997
        for j in range(n):
            a = T * j / n
            fac = 0.051 * cos(a * 4.0 + shift + sin(h)) + 0.025 * sin(a * 7.0 - shift - 0.8 * cos(h))
            d = V((cos(h) * cos(a) * (1 + fac), sin(h) * (1.0 + 0.43 * fac), cos(h) * sin(a) * (1 + fac)))
            v.append(center + span * d)
            amount = min(1.0, max(0.0, 0.45 + 0.47 * sin(h) + 0.1 * fac + 0.06 * cos(a * 3 + shift)))
            c.append(lerp(shade, light, amount))
            motion.append(flex)
            if i < m:
                k = (j + 1) % n
                f.append([n * i + j, n * i + k, n * (i + 1) + k, n * (i + 1) + j])
    f.extend([list(range(n)), list(range(n * m, n * (m + 1)))])
    solid(v, f, c, LEAF, smooth=True, motion=motion)
    for k in range(leaf_count):
        t = k * 2.399 + shift
        y = rand(-0.62, 0.879)
        z = math.sqrt(max(0, 1 - y * y))
        d = V((cos(t) * z, y, sin(t) * z))
        origin = center + span * d * 0.975
        if any(((origin - V(p)) / max(s)).length < 0.81 for p, s in neighbor):
            continue
        lateral = d.cross(Y).normalized()
        upright = lateral.cross(d).normalized()
        choice = rand()
        for j in range(-1, 2, 2) if choice > 0.21 else [1]:
            tip = origin + d * rand(0.038, 0.083) + lateral * rand(0.101, 0.204) * j + upright * rand(-0.201, -0.023)
            leaf_tone = rand(0.35, 0.99)
            c = lerp(shade, light, leaf_tone) * rand(0.89, 1.19)
            almond(origin - d * 0.013, tip, d, rand(0.049, 0.079), c, flex, detailed)


def pear(pos, facing, scale=0.12, stem_color="714629", detailed=False):
    with place(pos, facing, scale):
        profile = [
            (-1.11, 0.216, 0.216, 0, 0, 0.61),
            (-1.01, 0.66, 0.66, 0, 0, 0.72),
            (-0.671, 0.955, 0.95, 0, 0, 0.87),
            (-0.28, 1.0, 1.0, 0, 0, 0.97),
            (0.167, 0.904, 0.887, 0, 0, 1),
            (0.595, 0.649, 0.63, 0.044, 0, 1),
            (0.985, 0.552, 0.501, 0.096, 0, 1.08),
            (1.126, 0.387, 0.376, 0.13, 0, 1.21),
            (1.093, 0.144, 0.146, 0.14, 0, 1.01),
        ]
        if detailed:
            # Catmull-Rom midpoints round the cheek and stem indentation.
            rows = [profile[0], *profile, profile[-1]]
            for i in reversed(range(len(profile) - 1)):
                mid = tuple((9 * (b + c) - a - d) / 16 for a, b, c, d in zip(*rows[i:i+4]))
                profile.insert(i + 1, mid)
        lathe((0, 0, 0), profile, "FFB439", FRUIT, n=24 if detailed else 11, motion=0.77)
        path(
            [(0.12, 1.0, 0), (0.16, 1.44, 0), (0.389, 1.67, -0.72)],
            [0.1, 0.077, 0.065],
            stem_color,
            WOOD_Y,
            n=5,
            motion=0.77,
        )
        almond(V((0.13, 1.15, 0)), V((-0.989, 1.42, 0.256)), V((0, 0.7, 0.7)), 0.351, "539638", 0.77, detailed)
        almond(V((0.15, 1.41, 0)), V((0.892, 1.91, 0.224)), V((0, 0.7, 0.7)), 0.256, "97BF32", 0.77, detailed)
        for i in range(5):
            a = i * 1.26
            orb((sin(a) * 0.91, 0.166, cos(a) * 0.91), 0.062, "FFE67F", PLAIN, n=6, m=3, motion=0.77)


def orchard(detailed=False):
    name = "pear_tree"
    reset(name)
    trunk(name)
    puffs = [((0, 1.903, 0), (1.007, 0.906, 0.92)), ((0.02, 2.803, -0.046), (0.814, 0.672, 0.794))]
    for i in range(5):
        a = T * i / 5 + 0.386
        puffs.append(((0.652 * cos(a), 1.93 + 0.095 * sin(a * 2), 0.64 * sin(a)), (0.685, 0.697, 0.696)))
    for i in range(4):
        a = T * i / 4 + 0.087
        puffs.append(((0.497 * cos(a), 2.537 + 0.028 * sin(a * 3), 0.489 * sin(a)), (0.633, 0.645, 0.656)))
    for i, (pt, span) in enumerate(puffs):
        bright, shade = ("A0C73F", "498B3C") if i == 1 or i >= 7 else ("90BE3E", "287142")
        if i == 1:
            bright = "B6D842"
        n, m = (30, 16) if detailed else (16, 10)
        puff(pt, span, shade, bright, i, 36, puffs[:i] + puffs[i + 1 :], n, m, flex=0.77, detailed=detailed)
    for i in range(5):
        t = T * i / 5 + 0.386
        for level in range(2):
            angle = t + level * 0.537
            h = 1.673 + 0.108 * sin(2 * t) if not level else 2.433 + 0.164 * cos(3 * t)
            d = V((cos(angle), 0.0, sin(angle)))
            r = 0.1
            for middle, extent in puffs:
                delta = V(middle) - Y * h
                s = (extent[0] + extent[2]) * 0.5
                v = delta.dot(d)
                discr = s * s * (1 - (delta.y / extent[1]) ** 2) - delta.x**2 - delta.z**2 + v * v
                if discr >= 0:
                    r = max(r, v + sqrt(discr))
            pear(d * (r + 0.084) + Y * h, pi * 0.5 - angle, 0.156 if not level else 0.137, detailed=detailed)
    wind()
    bake("pear_tree_near" if detailed else name, 24 if detailed else 7, 0.26, 0.42)


def _boughs(tier, base, radius, count):
    """A softly rolled skirt. Each low point is the end of a sweeping bough."""
    crown = tier == 4
    # Height above the skirt, spread, influence of the pendant tips, light.
    profile = [
        (0.085, 0.28, 0.00, 0.05),
        (0.050, 0.76, 0.59, 0.20),
        (0.074, 0.94, 0.92, 0.36),
        (0.147, 0.99, 1.00, 0.58),
        (0.262, 0.95, 0.84, 0.76),
        (0.408, 0.82, 0.51, 0.83),
        (0.588, 0.64, 0.27, 0.62),
        (0.788, 0.41, 0.08, 0.50),
    ]
    if crown:
        profile += [(0.953, 0.288, 0.07, 0.88), (1.135, 0.159, 0.04, 0.99), (1.223, 0.083, 0., 1.0)]
    turn = tier * 2.39
    shade = lerp("0E4847", "145847", tier / 4)
    light = lerp("448F57", "6CB356", tier / 4)
    verts, faces, colors = [], [], []
    n = count * 8
    for j, (height, spread, influence, value) in enumerate(profile):
        for i in range(n):
            t = T * i / n
            a = t + turn + 0.069 * sin(3 * t + tier) + height * 0.164
            lobe = (0.5 + 0.5 * cos(t * count)) ** 0.79
            fall = lobe * (0.122 + 0.032 * sin(t * 4 + turn) + 0.021 * cos(t * 3))
            stagger = 0.042 * sin(t * 2 + turn) + 0.021 * sin(t * 5)
            y = base + height + influence * (stagger - fall)
            r = radius * (spread + influence * (lobe * 0.134 - 0.073 - stagger * 0.57))
            # A curved leader replaces a straight spike on the highest tier.
            x = 0.046 * sin(base * 3.9) + (0.054 * height**4 if crown else 0.)
            verts.append(V((x + r * cos(a), y, r * sin(a))))
            bright = value + 0.24 * (lobe - 0.53) + 0.069 * sin(t * 3 + tier)
            if crown:
                bright += height * 0.14
            colors.append(lerp(shade, light, min(1., max(0., bright))))
            if j:
                k = j * n + i
                nxt = j * n + (i + 1) % n
                faces.append([k - n, nxt - n, nxt, k])
    for j in (0, len(profile) - 1):
        cap = len(verts)
        center = sum(verts[j * n : (j + 1) * n], V()) / n
        verts.append(center + (V((0.019, 0.027, 0)) if j and crown else V()))
        colors.append(light if j else shade)
        for i in range(n):
            faces.append([j * n + i, j * n + (i + 1) % n, cap])
    solid(verts, faces, colors, LEAF, smooth=True)

    # Grown-in sprays catch the light near the tips. Alternate their handedness
    # and leave some boughs plain so the silhouette reads from the high camera.
    for i in range(0, n, 8):
        if rand() < 0.18:
            continue
        middle = verts[3 * n + i]
        d = V((middle.x, 0, middle.z)).normalized()
        side = d.cross(Y) * (1 if rand() < 0.5 else -1)
        scale = (0.39 + 0.47 * radius) * (1. + 0.11 * sin(i + tier))
        start = verts[5 * n + i] - d * 0.068 + side * 0.041
        tip = middle + d * 0.038 - Y * rand(0.014, 0.081)
        hue = lerp("296E49", "6CB458", rand(0.15, 0.53) + tier * 0.085)
        almond(start, tip, d + Y * 0.85, scale * 0.101, hue, 1.)
        edge = tip + (side * 0.147 - d * 0.069 + Y * 0.082) * scale
        almond(start + side * 0.036, edge, d + Y * 0.8, scale * 0.079, tint(hue, 0.87), 1.)
        if i % 3 == 0:
            edge = tip - (side * 0.146 + d * 0.041 - Y * 0.129) * scale
            almond(start - side * 0.092, edge, d + Y * 0.7, scale * 0.072, tint(hue, 1.08), 1.)
        if crown and i % 3 != 0:
            bud = verts[8 * n + i] - d * 0.038
            almond(bud, verts[6 * n + i] + d * 0.041, d + Y * 0.53, 0.068, tint(hue, 1.12), 1.)


def pine():
    name = "fir"
    reset(name)
    trunk(name)
    for i, radius in enumerate((1.197, 1.048, 0.882, 0.695, 0.494)):
        _boughs(i, 0.874 + i * 0.441, radius, 11 - i)
    wind()
    bake(name, 7, 0.282, 0.38)


def hedge():
    name = "bush"
    reset(name)
    for i, (pos, size) in enumerate(
        [
            ((-0.267, 0.297, 0), (0.265, 0.27, 0.364)),
            ((0.247, 0.29, -0.037), (0.281, 0.268, 0.335)),
            ((-0.016, 0.355, 0.053), (0.39, 0.334, 0.342)),
        ]
    ):
        puff(V(pos) - Y * 0.049, size, "3C8735", "93BF34", i, 22, n=13, m=9, flex=0.199)
    for i in range(8):
        a = i * 2.399
        p = V((cos(a) * 0.334, rand(0.327, 0.536), sin(a) * 0.33))
        for d in (0, 1):
            orb(p + V((0.04 * d, 0.065 * d, 0.03 * d)), 0.054, "FE6D41", FRUIT, n=7, m=5, motion=0.199)
    bake(name, 6, 0.15, 0.42)


def daisy(center, r, base="FFF5BF", k=0):
    center = V(center)
    axis = V((rand(-0.51, 0.51), 0.77, rand(-0.3, 0.71))).normalized()
    u = axis.orthogonal().normalized()
    for i in range(7):
        a = i * T / 7
        orientation = rot(axis, a) @ u
        q = center + orientation * r * 0.66
        z = orientation.cross(axis)
        frame = Matrix([orientation, axis, z]).transposed()
        orb(q, (0.608 * r, 0.223 * r, 0.342 * r), base, BLOOM, n=6, m=4, rotate=frame, motion=0.197)
    orb(center + axis * r * 0.148, 0.441 * r, "F9A110", FRUIT, n=7, m=4, motion=0.197)


def flowers():
    name = "flowers"
    reset(name)
    for i in range(13):
        a = i * 2.4
        p = V((cos(a) * 0.181, 0.007, sin(a) * 0.133))
        angle = a + rand(-0.79, 0.79)
        for k in range(3):
            angle += rand(1.1, 2.53)
            q = p + V((cos(angle) * 0.167, rand(0.101, 0.235), sin(angle) * 0.141))
            point_leaf(
                p, q, rand(0.043, 0.054), choose(["92B441", "65AA3A", "57943A"]), STEM, curve=0.258, motion=0.088
            )
    for i in range(6):
        a = i * 2.399
        p = V((0.234 * cos(a), 0.0, 0.203 * sin(a))) if i else V((0.0, 0.0, 0.0))
        q = p + V((0.04, rand(0.187, 0.317) if i else 0.376, -0.036))
        path([p, p.lerp(q, 0.46) - 0.024 * X, q], [0.016, 0.013, 0.012], "67A430", STEM, n=5, motion=[0, 0.1, 0.197])
        daisy(q, rand(0.076, 0.102), choose(["FFFED7", "FFF4C8"]), i)
    bake(name, 5, 0.075, 0.32)


def stone(center, size, color, n=13, sides=6, irregular=0.16, tag=ROCK, roundness=0.77):
    verts = []
    faces = []
    colors = []
    mask = [rand(1.0 - irregular, 1.0 + irregular) for i in range(n)]
    for i in range(sides + 1):
        t = (i / sides - 0.5) * pi * 0.926
        h = math.copysign(abs(sin(t)) ** roundness, sin(t))
        r = cos(t) ** roundness
        for j in range(n):
            a = T * j / n + 0.12 * t
            d = r * (mask[j] + rand(-0.32, 0.32) * irregular)
            v = V((d * cos(a), h + rand(-0.059, 0.059) * r, d * sin(a)))
            verts.append(V(center) + V(size) * v)
            colors.append(tint(color, 0.96 + 0.217 * h + rand(-0.046, 0.046)))
            if i:
                k = (j + 1) % n
                faces.append([(i - 1) * n + j, (i - 1) * n + k, i * n + k, i * n + j])
    faces.extend([list(range(n)), list(range(len(verts) - n, len(verts)))])
    solid(verts, faces, colors, tag, smooth=True)


def pebble():
    name = "rock"
    reset(name)
    stone((-0.068, 0.164, -0.053), (0.561, 0.473, 0.401), "8E97A3")
    stone((0.343, 0.113, 0.174), (0.272, 0.212, 0.272), "A0A6AB", n=9, sides=5)
    stone((-0.274, 0.061, 0.311), (0.161, 0.125, 0.126), "C2BAB0", n=9, sides=5)
    for i in range(3):
        stone(
            (rand(-0.201, -0.037), 0.583, rand(-0.145, 0.036)), (0.128, 0.041, 0.131), "829E49", n=8, sides=4, tag=LEAF
        )
    for i in range(7):
        d = V((cos(2.4 * i), 0, sin(2.4 * i)))
        p = V((0.303, 0.063, -0.221))
        almond(
            p, p + d * 0.174 + Y * rand(0.11, 0.249), d + Y * 0.76, 0.049, choose(["698F3A", "A2AB32", "87AC3C"]), 0.111
        )
    bake(name, 9, 0.22, 0.5)
