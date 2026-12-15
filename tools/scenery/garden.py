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


def bark():
    stages = [
        (0.002, 0.41, 0.39, 0.0, 0.01, 0.72),
        (0.09, 0.304, 0.29, 0.01, 0, 0.82),
        (0.22, 0.237, 0.222, 0.008, 0, 0.94),
        (0.53, 0.207, 0.197, -0.011, 0.009, 1),
        (0.88, 0.191, 0.182, 0.026, -0.008, 1.0),
        (1.21, 0.161, 0.152, 0.029, -0.038, 0.84),
        (1.71, 0.113, 0.132, -0.083, -0.037, 0.71),
    ]
    lathe((0, 0, 0), stages, "A76332", WOOD_Y, n=15, motion=[0.0, 0.0, 0.0, 0.03, 0.13, 0.28, 0.51])
    for i in range(6):
        a = T * i / 6
        with place((0, 0, 0), a):
            path(
                [(0.15, 0.22, 0), (0.222, 0.119, 0.019), (0.393, 0.036, -0.012), (0.472, 0.013, -0.038)],
                [0.107, 0.13, 0.058, 0.018],
                ["B66F34", "A36030", "8A4B2B", "8E4B27"],
                WOOD_Y,
                n=7,
            )
    for i in range(3):
        with place((0, 0, 0), i * 2.09 + 0.37):
            path(
                [(0.015, 0.81, 0), (0.212, 1.15, 0.014), (0.433, 1.302, 0), (0.52, 1.59, -0.035)],
                [0.076, 0.128, 0.126, 0.084],
                "9B562F",
                WOOD_Y,
                n=8,
                motion=[0.1, 0.29, 0.44, 0.65],
            )
    for i in range(4):
        with (
            place((0, 0, 0), i * pi * 0.5 + 0.32),
            place((0, 0.481 + 0.093 * cos(i * 2.3), 0.173), 0.0, 1.0, rot("Z", 0.24)),
        ):
            orb((0, 0, 0), (0.06, 0.101, 0.025), "87431D", WOOD_Y, n=9, m=4)
            orb((0, 0.012, 0.018), (0.026, 0.044, 0.014), "B9783C", WOOD_Y, n=9, m=4)
            for j in range(2):
                coords = [
                    (r * cos(w), r * 1.4 * sin(w), 0.019 + (r - 0.092) * 0.09)
                    for w in (k * 0.29 for k in range(11))
                    for r in [0.088 + j * 0.021]
                ]
                path(coords, 0.006, "D39151", WOOD_Y, n=4)


def almond(start, end, normal, width, c, flex):
    """Curved pairs of orchard leaves, convex along the vein, tips drooping."""
    d = end - start
    side = d.cross(normal).normalized()
    up = side.cross(d).normalized()
    verts = []
    colors = []
    faces = []
    verts.append(start)
    colors.append(tint(c, 0.57))
    for t in (0.28, 0.57, 0.838):
        arc = math.sin(t * pi)
        off = start + d * t + up * (0.12 * d.length * arc)
        across = width * arc**0.79
        verts.extend((off + across * side, off + up * (width * 0.39), off - across * side, off - up * width * 0.22))
        colors.extend(tint(c, 0.72 + t * 0.33 + k) for k in (0.07, 0.34, 0.013, -0.2))
    verts.append(end)
    colors.append(tint(c, 1.06))
    for i in range(4):
        j = (i + 1) % 4
        faces.extend(([0, 1 + i, 1 + j], [9 + i, 13, 9 + j]))
        for k in (1, 5):
            faces.append([k + i, k + j, k + 4 + j, k + 4 + i])
    solid(verts, faces, colors, LEAF, smooth=True, motion=flex)


def puff(center, size, shade, light, tier, leaf_count=34, neighbor=(), n=15, m=10, flex=0.75):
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
            almond(origin - d * 0.013, tip, d, rand(0.049, 0.079), c, flex)


def pear(pos, facing, scale=0.12, stem_color="714629"):
    with place(pos, facing, scale):
        lathe(
            (0, 0, 0),
            [
                (-1.11, 0.216, 0.216, 0, 0, 0.61),
                (-1.01, 0.66, 0.66, 0, 0, 0.72),
                (-0.671, 0.955, 0.95, 0, 0, 0.87),
                (-0.28, 1.0, 1.0, 0, 0, 0.97),
                (0.167, 0.904, 0.887, 0, 0, 1),
                (0.595, 0.649, 0.63, 0.044, 0, 1),
                (0.985, 0.552, 0.501, 0.096, 0, 1.08),
                (1.126, 0.387, 0.376, 0.13, 0, 1.21),
                (1.093, 0.144, 0.146, 0.14, 0, 1.01),
            ],
            "FFB439",
            FRUIT,
            n=11,
            motion=0.77,
        )
        path(
            [(0.12, 1.0, 0), (0.16, 1.44, 0), (0.389, 1.67, -0.72)],
            [0.1, 0.077, 0.065],
            stem_color,
            WOOD_Y,
            n=5,
            motion=0.77,
        )
        almond(V((0.13, 1.15, 0)), V((-0.989, 1.42, 0.256)), V((0, 0.7, 0.7)), 0.351, "539638", 0.77)
        almond(V((0.15, 1.41, 0)), V((0.892, 1.91, 0.224)), V((0, 0.7, 0.7)), 0.256, "97BF32", 0.77)
        for i in range(5):
            a = i * 1.26
            orb((sin(a) * 0.91, 0.166, cos(a) * 0.91), 0.062, "FFE67F", PLAIN, n=6, m=3, motion=0.77)


def orchard():
    name = "pear_tree"
    reset(name)
    bark()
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
        puff(pt, span, shade, bright, i, 42, puffs[:i] + puffs[i + 1 :], 17, 12, flex=0.77)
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
            pear(d * (r + 0.084) + Y * h, pi * 0.5 - angle, 0.156 if not level else 0.137)
    bake(name, 7, 0.26, 0.42)


def pine():
    name = "fir"
    reset(name)
    bark()
    for i in range(5):
        base = 0.695 + i * 0.476
        radius = 1.226 - 0.187 * i
        height = 1.73 - 0.113 * i
        segs = 13 - i
        n = segs * 5
        ys = [
            (0.05, 0.33, 0.05),
            (0.03, 0.79, 0.18),
            (0.10, 0.98, 0.39),
            (0.147, 1.0, 0.5),
            (0.236, 0.92, 0.63),
            (0.411, 0.73, 0.74),
            (0.72, 0.385, 0.86),
            (1.0, 0.118, 0.97),
            (1.028, 0.012, 1.0),
        ]
        v = []
        f = []
        colors = []
        weights = []
        pattern = rand(0, pi)
        for j, (h, r, bright) in enumerate(ys):
            for k in range(n):
                a = k * T / n
                scallop = cos(a * segs + pattern - 0.376 * h)
                wav = 0.12 * scallop + 0.033 * sin(3 * a + 1.34 * i)
                vert = height * (h - r * (0.058 * scallop + 0.027 * cos(3 * a)) * (1 - h))
                rad = radius * r * (1 + wav * 0.54)
                v.append((rad * cos(a), base + vert, rad * sin(a)))
                tint_factor = min(1.0, bright + 0.13 * scallop + 0.18 * i / 5)
                colors.append(lerp("17594B", "6DA545", tint_factor))
                weights.append(0.35 + 0.157 * i)
                if j > 0:
                    nxt = (k + 1) % n
                    f.append([(j - 1) * n + k, (j - 1) * n + nxt, j * n + nxt, j * n + k])
        f.extend([list(range(n)), list(range(len(v) - n, len(v)))])
        solid(v, f, colors, LEAF, smooth=True, motion=weights)
        # Individual spindles follow the droop of each branch. Soft staggered
        # needle scales break up the radial scallops, especially from above.
        for k in range(segs):
            a = (T * k - pattern + 0.13) / segs
            d = V((cos(a), 0, sin(a)))
            side = d.cross(Y)
            h = rand(0.251, 0.391)
            start = d * radius * (1.097 - h) * 0.955 + Y * (base + h * height) + side * rand(-0.053, 0.053)
            tip = d * radius * (1.046 + 0.018 * sin(a * 3 + 1.34 * i)) + Y * (
                base + height * (rand(0.067, 0.129) - 0.022 * cos(a * 3.0))
            )
            shade = lerp("32774E", "82AE4E", 0.316 + 0.047 * i + rand(-0.133, 0.147))
            almond(start, tip, d + Y * 0.41, 0.115 * (1.0 - i * 0.129), shade, 0.35 + 0.157 * i)
            for j in (-1.0, 1.0):
                q = tip * 1.0
                q += side * (0.103 * (1.0 - 0.149 * i)) * j - d * 0.041 + Y * rand(0.047, 0.167)
                almond(
                    start + Y * 0.086,
                    q,
                    d + Y * 0.29,
                    0.074 * (1.0 - i * 0.121),
                    tint(shade, rand(0.792, 1.216)),
                    0.35 + 0.157 * i,
                )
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
