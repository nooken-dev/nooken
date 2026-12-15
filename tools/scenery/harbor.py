"""Coastal fixtures and the headland beyond the village."""

import math
from math import cos, pi, sin, sqrt

from buildings import (
    bark,
    bronze,
    cedar,
    cream,
    disk,
    gold,
    honey,
    iron,
    ivory,
    lantern,
    oak,
    walnut,
)
from craft import (
    BLOOM,
    BRASS,
    CLOUD,
    FRUIT,
    GLASS,
    LAMP,
    LEAF,
    PLAIN,
    ROCK,
    STEM,
    STONE,
    TRIM,
    WOOD_X,
    WOOD_Y,
    WOOD_Z,
    T,
    V,
    X,
    Y,
    Z,
    bake,
    box,
    choose,
    hoop,
    lathe,
    lerp,
    orb,
    path,
    place,
    prism,
    rand,
    reset,
    rod,
    rot,
    save_glb,
    solid,
    tint,
    yf,
)
from garden import almond, puff, stone


def bollard(pos):
    with place(pos):
        lathe((0, 0, 0), [(-1.232, 0.133), (0.307, 0.128), (0.388, 0.139), (0.414, 0.112)], cedar, WOOD_Y, n=12)
        lathe((0, 0, 0), [(0.392, 0.151), (0.437, 0.147), (0.465, 0.119)], honey, WOOD_Y, n=12)
        for y in (0.181, 0.214, 0.247):
            hoop((0, y, 0), 0.132, 0.021, cream, TRIM, n=14, sides=5, plane="y")
        hoop((0, 0.116, 0), 0.128, 0.018, iron, n=12, sides=6, plane="y")
        for s in (0.079, 0.045):
            hoop((0, 0.463, 0), s, 0.005, cedar, WOOD_X, n=11, sides=4, plane="y")


def pier():
    name = "pier"
    reset(name)
    # Y=0 is the walkable level. Coordinates match bay.gd exactly.
    for start, end, size, count in [(19.8, 26.22, 1.33, 25), (26.22, 29.0, 2.28, 11)]:
        for x in (-size + 0.157, size - 0.157):
            box((x, -0.194, (start + end) * 0.5), (0.144, 0.201, end - start), bark, WOOD_Z, 0.024)
        for i in range(count):
            step = (end - start) / count
            z = start + step * (i + 0.5)
            tone = tint("C7814E", rand(0.81, 1.17))
            box(
                (rand(-0.015, 0.015), -0.059, z),
                (2 * size + rand(-0.05, 0.05), 0.118, step - 0.009),
                tone,
                WOOD_X,
                0.024,
            )
            for side in [-1, 1]:
                x = (size - 0.157) * side
                rod((x, -0.006, z), (x, 0.004, z), 0.022, iron, n=7)
                if rand() < 0.37:
                    u = x * rand(0.064, 0.817)
                    pts = [(u + 0.081 * cos(a), 0.0, z + 0.027 * sin(a)) for a in [t * T / 11 for t in range(11)]]
                    path(pts, 0.006, tint(tone, 0.592), WOOD_X, n=4, close=True)
    for side in [-1, 1]:
        zvals = (20.523, 22.539, 24.336, 26.082)
        for z in zvals:
            bollard((side * 1.34, 0.0, z))
        for z in (26.344, 28.84):
            bollard((side * 2.252, 0.0, z))
        for i in range(len(zvals) - 1):
            a, b = zvals[i : i + 2]
            path(
                [(side * 1.341, 0.327 - 0.185 * sin(t * pi), a + (b - a) * t) for t in (j / 10 for j in range(11))],
                0.032,
                "E3BD80",
                TRIM,
                n=7,
            )
        x = side * 2.252
        path(
            [(x, 0.329 - 0.216 * sin(t * pi), 26.344 + 2.496 * t) for t in (j / 12 for j in range(13))],
            0.032,
            "E3BD80",
            TRIM,
            n=7,
        )
    for z in (20.523, 22.539, 24.336, 26.082, 28.84):
        box((0, -0.274, z), (2.76 if z < 26.22 else 4.58, 0.172, 0.178), walnut, WOOD_X, 0.021)
    # A pair of ringed fenders and a single fisher's lantern.
    for z in (26.949, 28.281):
        with place((2.26, -0.217, z), pi / 2):
            hoop((0, 0, 0), 0.213, 0.073, iron, n=16, sides=7)
            path([(0, 0.163, 0), (0, 0.231, -0.015), (0, 0.231, -0.176)], 0.016, cream, TRIM, n=6)
    lantern((-2.252, 0.723, 28.84), 0.69)
    bake(name, 6, 0.202, 0.479)


def sea_stack(center, radii, height, c, grass=True, n=17, edge=0.596, drift=0.074):
    # A stack of blue basalt capped with a soft lip of turf. Keep the level top
    # continuous for the lighthouse and its raised footpath.
    phase = rand(0.0, T)
    radii = V(radii)
    levels = [
        (0.0, 0.891, 0.62),
        (0.143, 1.02, 0.698),
        (0.454, 0.995, 0.857),
        (0.73, 0.963, 0.947),
        (0.879, 0.936, 1.0),
        (0.962, 0.891, 1.21),
        (0.989, 0.826, 1.18),
        (1.0, 0.751, 1.04),
    ]
    if grass:
        levels.extend([(1.005, 0.633, 1.0), (1.008, 0.398, 0.99)])

    def contour(items, shade, tag):
        verts = []
        colors = []
        fs = []
        for j, (h, r, bright) in enumerate(items):
            for i in range(n):
                a = i * T / n + phase
                dx = math.copysign(abs(cos(a)) ** edge, cos(a))
                dz = math.copysign(abs(sin(a)) ** edge, sin(a))
                twist = 0.068 * sin(a * 5 + phase) + 0.033 * cos(a * 11 + phase)
                noise = 1.0 + twist * (1.0 - 0.417 * h) + rand(-0.016, 0.016)
                hx = h + (0.0068 if h > 0.95 else 0.044) * sin(6.0 * a - h * 3.41)
                if tag == LEAF and j <= 1:
                    hx -= rand(0.0, 0.049)
                pos = V((radii.x * (dx * r * noise + drift * (1.0 - h)), height * hx, radii.y * dz * r * noise))
                verts.append(V(center) + pos)
                colors.append(tint(shade, bright * (1 + 0.106 * sin(a * 5.32) + rand(-0.036, 0.043))))
                if j:
                    k = (i + 1) % n
                    fs.append([(j - 1) * n + i, (j - 1) * n + k, j * n + k, j * n + i])
        fs.extend([list(range(n)), list(range(len(verts) - n, len(verts)))])
        solid(verts, fs, colors, tag, smooth=True)

    contour(levels, c, ROCK)
    if grass:
        top = choose(["69A246", "7DAB48", "78A449", "88AE4D"])
        contour(
            [
                (0.915, 0.877, 0.69),
                (0.932, 0.938, 0.74),
                (0.967, 0.936, 0.86),
                (0.996, 0.889, 0.947),
                (1.011, 0.821, 1.11),
                (1.018, 0.74, 1.15),
                (1.019, 0.531, 1.02),
            ],
            top,
            LEAF,
        )


def cypress(pos, scale):
    with place(pos, rand(-0.21, 0.21), scale):
        lathe((0, 0, 0), [(0, 0.12), (0.71, 0.092), (0.88, 0.063)], bark, WOOD_Y, n=7)
        for j in range(4):
            r = 0.816 - 0.124 * j
            y = 0.354 + j * 0.414
            c = lerp("2E7756", "82AD50", j * 0.139 + rand(0, 0.19))
            lathe(
                (0, y, 0),
                [
                    (0, r * 0.429, r * 0.432, 0.0, 0.0, 0.564),
                    (0.086, r * 0.997, r, 0.0, 0.0, 0.783),
                    (0.154, r, r, 0.0, 0.0, 0.938),
                    (0.291, r * 0.861, r * 0.868, 0.01, 0.023, 1.0),
                    (0.675, r * 0.426, r * 0.438, -0.06, 0.019, 1.18),
                    (1.17 if j < 3 else 0.929, 0.031, 0.026, 0.039, 0.0, 1.43),
                ],
                c,
                LEAF,
                n=12,
                motion=0.253 + j * 0.11,
            )


def canopy(pos, scale):
    with place(pos, rand(-1.0, 1.0), scale):
        lathe((0, 0, 0), [(0, 0.147), (0.677, 0.134), (1.33, 0.079)], bark, WOOD_Y, n=7)
        for p, s in [
            ((0.0, 1.292, 0.0), (0.886, 0.797, 0.827)),
            ((-0.377, 1.145, 0.26), (0.55, 0.549, 0.61)),
            ((0.4, 1.184, 0.241), (0.501, 0.621, 0.509)),
            ((0.06, 1.811, -0.034), (0.68, 0.551, 0.647)),
        ]:
            puff(p, s, "3B804E", "95BC43", 0, 0, n=10, m=7, flex=0.61)


def cliff_vines(surface, width, scale):
    with place(surface, 0, scale):
        base = V((0.0, 0.0, 0.0))
        for j in range(7):
            a = j * 2.41
            top = V((cos(a) * width * 0.73, rand(0.068, 0.201), sin(a) * width * 0.57))
            almond(base, top, V((0.0, 1.0, 0.23)), rand(0.086, 0.127), choose(["74A540", "92BC38", "A4CB38"]), 0.08)
        for i in range(3):
            x = (i - 1.5) * width * 0.406
            drop = rand(0.31, 0.88)
            start = V((x, 0.028, 0.0))
            end = V((x + 0.04, -drop, 0.106))
            path([start, V((x, -0.118, 0.119)), end], [0.021, 0.014, 0.008], "517B38", LEAF, n=5)
            for j in range(1, 6):
                a = start.lerp(end, j * 0.159) + Z * 0.066
                b = a + V(((1 if j % 2 else -1) * 0.096, -0.149, 0.032))
                almond(a, b, Z, 0.077, choose(["6F9F36", "467B3D", "87B642"]), 0.11)


def tower():
    c = "D44237"
    # Tapered white masonry with two bands of vermilion paint.
    lathe((0, 0, 0), [(-0.06, 0.911), (0.086, 0.913), (0.157, 0.838), (0.202, 0.76)], "838897", ROCK, n=20)
    for i in range(5):
        base = 0.19 + i * 0.516
        radius = 0.782 - 0.055 * i
        lathe(
            (0, 0, 0),
            [(base, radius), (base + 0.515, radius - 0.055), (base + 0.519, radius - 0.056)],
            c if i % 2 else ivory,
            STONE,
            n=24,
        )
    for y, r in [(0.181, 0.784), (2.733, 0.52), (2.792, 0.659), (2.858, 0.692)]:
        hoop((0, y, 0), r, 0.046, iron, n=22, plane="y")
    lathe((0, 0, 0), [(2.712, 0.518), (2.824, 0.708), (2.89, 0.725), (2.913, 0.671)], iron, n=20)
    for i in range(12):
        with place((0.0, 0.0, 0.0), i * pi / 6):
            rod((0.675, 2.863, 0), (0.675, 3.146, 0), 0.021, iron, n=6)
    hoop((0, 3.153, 0), 0.674, 0.027, iron, n=24, sides=6, plane="y")
    lathe((0, 0, 0), [(2.916, 0.385), (3.159, 0.39), (3.509, 0.393)], "FFCC6D", LAMP, n=12)
    for i in range(8):
        with place((0.0, 0.0, 0.0), i * pi / 4):
            rod((0.396, 2.901, 0), (0.396, 3.531, 0), 0.032, iron, n=7)
    lathe(
        (0, 0, 0),
        [(3.454, 0.49), (3.512, 0.542), (3.566, 0.541), (3.638, 0.402), (3.852, 0.092), (3.924, 0.067)],
        c,
        STONE,
        n=16,
    )
    hoop((0, 3.506, 0), 0.544, 0.022, iron, n=16, sides=6, plane="y")
    orb((0, 3.942, 0), 0.082, gold, BRASS, n=10, m=5)
    rod((0, 3.95, 0), (0, 4.386, 0), 0.021, bronze, BRASS, n=6)
    prism([(0.0, 4.345), (0.478, 4.23), (0.0, 4.156)], 0.0, 0.036, c, TRIM, b=0.009)
    for k in (-1, 1):
        with place((0, 0, 0), k * pi * 0.59):
            for y, r in [(1.441, 0.649), (2.414, 0.553)]:
                disk(0, y, r, 0.134, 0.059, "5B8AAD", GLASS, n=14)
                hoop((0, y, r + 0.029), 0.131, 0.031, iron, n=14, sides=5)
    disk(0, 2.414, 0.55, 0.158, 0.073, "70BCD6", GLASS)
    hoop((0, 2.414, 0.594), 0.159, 0.038, iron, n=16, sides=6)
    box((0, 0.582, 0.729), (0.532, 0.857, 0.101), oak, WOOD_Y, 0.034)
    box((0, 0.573, 0.789), (0.427, 0.773, 0.082), "456770", PLAIN, 0.032)
    box((0, 1.011, 0.753), (0.611, 0.099, 0.253), iron, b=0.019)
    disk(0.098, 0.516, 0.848, 0.044, 0.036, gold, BRASS, n=9)
    for i in range(2):
        box((0, 0.066 + i * 0.073, 1.006 - 0.179 * i), (0.771, 0.136, 0.284), cream, STONE, 0.035)


def headland():
    name = "headland"
    reset(name)
    sea_stack((0, -1.313, -2.721), (8.571, 2.904), 3.492, "617186", False, n=42, edge=0.47, drift=0.02)
    # Deep stone wall hidden just behind the waterfall.
    sea_stack((0.0, -1.296, -1.449), (1.849, 1.352), 3.657, "607789", False, n=19, edge=0.49, drift=0.028)
    # Level turf and weathered columns flank a cold spring.
    small = []
    grasses = []
    for side in (-1, 1):
        sea_stack((side * 4.88, -1.42, -2.427), (3.798, 2.72), 4.018, "728591", True, n=24, drift=0.033)
        for j in range(6):
            x = side * (1.862 + j * 1.23)
            z = 0.134 + 0.523 * cos(0.953 * j + 0.514 * side)
            y = rand(2.323, 2.819)
            if j == 0:
                y = 2.612
            r = rand(0.767, 1.146) if j else 0.822
            depth = rand(0.684, 0.961)
            sea_stack(
                (x, -1.309, z),
                (r, depth),
                y + 1.309,
                choose(["768698", "7A8294", "79828E", "748396"]),
                True,
                n=12,
                edge=0.653,
            )
            if j % 2 == side % 2:
                cliff_vines((x, y + 0.034, z + depth * 0.809), 0.718, rand(0.76, 1.144))
            for k in range(2):
                x2 = x + rand(-0.354, 0.234)
                z2 = z + rand(0.58, 1.58)
                height = rand(0.976, 2.193)
                if j >= 2 and j <= 4 and k == 1:
                    height = rand(1.747, 2.569)
                rx, rz = rand(0.592, 1.117), rand(0.619, 1.051)
                if (j + 2 * k) % 3 == 2:
                    stone(
                        (x2, -0.849, z2),
                        (rx, height * 0.593, rz),
                        choose(["718399", "8094A2", "767F93"]),
                        n=11,
                        sides=7,
                        irregular=0.144,
                        roundness=0.687,
                    )
                else:
                    sea_stack(
                        (x2, -1.305, z2),
                        (rx, rz),
                        height,
                        choose(["61768B", "75869C", "848C94"]),
                        height > 1.641,
                        n=13,
                        edge=0.701,
                        drift=rand(-0.218, 0.194),
                    )
                    if height > 1.641 and k:
                        grasses.append(((x2, height - 1.292, z2), rx))
                small.append((x2, z2 + 0.796))
        planted = []
        for attempt in range(49):
            x = side * rand(2.146, 7.562)
            z = rand(-3.97, -1.243)
            size = rand(0.611, 1.068)
            if side < 0 and (x + 4.938) ** 2 + (z + 1.608) ** 2 < (1.064 + size * 0.86) ** 2:
                continue
            if any((x - px) ** 2 + (z - pz) ** 2 < (0.876 * (size + ps)) ** 2 for px, pz, ps in planted):
                continue
            planted.append((x, z, size))
            (canopy if len(planted) % 3 == 2 else cypress)((x, 2.31, z), size)
            if len(planted) >= 6:
                break
        for j in range(22):
            x = side * rand(1.675, 7.716)
            z = rand(-0.613, 0.243)
            if side < 0 and abs(x + 4.938) < 0.867:
                continue
            stone(
                (x, 2.564, z),
                (0.385, rand(0.201, 0.566), 0.36),
                choose(["5E993E", "91B94A", "7BA73B"]),
                n=8,
                sides=5,
                tag=LEAF,
            )
    for at, size in grasses:
        tuft(at, size * 1.534, True)
        if rand() < 0.69:
            cliff_vines(V(at) + Z * 0.575, 0.499, 0.781)
    for x, z in small:
        if rand() < 0.61:
            w = rand(0.218, 0.529)
            stone(
                (x, -0.858, z), (w, rand(0.157, 0.563), w * 0.861), choose(["708798", "8093A2", "B8AF9C"]), n=9, sides=5
            )
    with place((-4.938, 2.659, -1.608), 0.243):
        tower()
    # Fenced path up to the keeper's cottage.
    for a, b in [(-6.911, -5.552), (-3.713, -2.333), (2.114, 5.587)]:
        steps = round((b - a) / 0.603)
        for j in range(steps + 1):
            x = a + (b - a) * j / steps
            rod((x, 2.432, -0.082), (x, 3.132, -0.082), 0.068, cedar, WOOD_Y, n=8, rounding=0.034)
        for y in (2.793, 3.032):
            rod((a, y, -0.027), (b, y, -0.027), 0.047, oak, WOOD_X, n=8)
    bvh = bake(name, 7, 0.479, 0.56)
    waterline(bvh)


def waterline(bvh):
    """Cast along the tide plane. Foam follows the actual baked rocks."""
    shore = []
    for i in range(181):
        x = -9.15 + i * 0.103
        hit = bvh.ray_cast(V((x, -0.83, 6.0)), V((0.0, 0.0, -1.0)), 10.0)[0]
        if hit is not None:
            shore.append((x, hit.z))
    positions = []
    normals = []
    colors = []
    uv = []
    indices = []
    for j, (x, z) in enumerate(shore):
        extent = (z * 2.0 + shore[max(0, j - 1)][1] + shore[min(len(shore) - 1, j + 1)][1]) * 0.25
        for i in range(9):
            t = i / 8.0
            positions.extend((x, 0.0, extent - 0.816 + t * 2.199))
            normals.extend((0.0, 1.0, 0.0))
            colors.extend((255, 255, 255, 255))
            uv.extend((j / float(len(shore) - 1), t))
            if j and i:
                k = j * 9 + i
                indices.extend((k, k - 1, k - 10, k, k - 10, k - 9))
    save_glb("waterline", positions, normals, colors, uv, indices)


def horizon():
    name = "islet"
    reset(name)
    sea_stack((0.0, -1.346, 0.0), (5.727, 3.126), 2.889, "627C90", True, n=23, edge=0.857)
    for i in range(9):
        a = i * T / 9
        x = cos(a) * 4.716
        z = sin(a) * 2.619
        h = rand(1.1, 2.394)
        sea_stack((x, -1.24, z), (rand(1.09, 1.957), rand(1.18, 1.319)), h, "68889A", h > 1.739, n=10, edge=0.751)
    planted = []
    for i in range(65):
        x = rand(-3.69, 3.716)
        z = rand(-1.539, 1.464)
        size = rand(0.568, 1.176)
        if any((x - px) ** 2 + (z - pz) ** 2 < (0.906 * (size + ps)) ** 2 for px, pz, ps in planted):
            continue
        planted.append((x, z, size))
        (canopy if len(planted) % 3 == 2 else cypress)((x, 1.412, z), size)
        if len(planted) >= 9:
            break
    bake(name, 3, 0.481, 0.33)


def mountains():
    name = "ridge"
    reset(name)
    sea_stack((0.0, -3.0, 0.0), (13.012, 7.682), 5.841, "649A91", True, n=32, edge=0.927)
    for i in range(7):
        x = (i - 3) * 3.716
        z = rand(-4.0, 3.0)
        h = rand(9.0, 16.0) - abs(x) * 0.399
        w = rand(3.24, 5.343)
        lathe(
            (x, -2.0, z),
            [
                (0.0, w),
                (h * 0.401, w * 0.991, w * 0.884, 0.0, 0.6, 0.87),
                (h * 0.618, w * 0.817, w * 0.734, 0.414, -0.2, 0.97),
                (h * 0.818, w * 0.522, w * 0.483, 0.969, -0.4, 1.14),
                (h * 0.993, w * 0.214, w * 0.257, 1.249, -0.163, 1.273),
                (h * 1.017, w * 0.114, w * 0.129, 1.39, -0.063, 1.361),
            ],
            "557F9B",
            ROCK,
            n=12,
        )
    bake(name, 0)


def shoals():
    name = "shoal"
    reset(name)
    stone((0, -0.227, 0.0), (1.25, 1.242, 0.963), "687C8D", n=12, sides=7, roundness=0.618)
    stone((1.0, -0.118, 0.143), (0.757, 0.708, 0.652), "73878D", n=10, sides=6)
    stone((-0.842, -0.235, 0.553), (0.423, 0.524, 0.715), "829196", n=9, sides=5)
    for j in range(7):
        stone((rand(-0.651, 0.47), 0.909, rand(-0.454, 0.324)), (0.417, 0.117, 0.307), "6DA445", n=8, sides=4, tag=LEAF)
    bake(name, 6, 0.16, 0.44)


def tuft(pos, scale, flowers=False):
    with place(pos, rand(0, T), scale):
        for i in range(15):
            a = i * 2.411
            d = V((cos(a), 0.0, sin(a)))
            p = d * rand(0.0, 0.149) - Y * 0.013
            q = p + d * rand(0.086, 0.174) + Y * rand(0.063, 0.237)
            almond(
                p,
                q,
                V((cos(a) * 0.214, 0.97, sin(a) * 0.22)),
                rand(0.026, 0.049),
                choose(["7CAC39", "A2C444", "5A963D", "8DBD3D"]),
                0.224,
            )
        if flowers:
            for i in range(3):
                a = i * 2.334
                p = V((cos(a) * 0.151, 0.0, sin(a) * 0.079))
                q = p + Y * rand(0.131, 0.218)
                path(
                    [p, p.lerp(q, 0.51) + X * 0.018, q],
                    [0.011, 0.009, 0.008],
                    "628926",
                    STEM,
                    n=4,
                    motion=[0.0, 0.04, 0.14],
                )
                for j in range(5):
                    t = j * T / 5 + 0.261
                    orb(
                        q + V((0.039 * cos(t), 0.009, 0.039 * sin(t))),
                        (0.029, 0.019, 0.028),
                        "FFF9D9",
                        BLOOM,
                        n=5,
                        m=3,
                        motion=0.14,
                    )
                orb(q + Y * 0.021, (0.031, 0.019, 0.031), "FFB048", FRUIT, n=5, m=3, motion=0.14)


def verge():
    name = "verge"
    reset(name)
    tuft((0.0, 0.0, 0.0), 0.986, True)
    tuft((0.26, 0.0, -0.058), 0.592)
    bake(name, 4, 0.114, 0.33)


def shell(at, radius, color):
    with place(at, rand(0.0, T), radius):
        # Radiating ribs, fluted rim and a domed shell back.
        pts = []
        faces = []
        colors = []
        n = 25
        for j in range(7):
            u = j / 6
            f = 0.182 + 0.876 * u
            for k in range(n):
                a = (k / (n - 1) - 0.5) * 2.169
                corr = sin(k * pi * 0.75)
                p = V(
                    (sin(a) * f, 0.291 * math.sin((u + 0.09) * pi) * cos(a * 0.843) + 0.026 * corr, cos(a) * f - 0.614)
                )
                p.x *= 1.0 + 0.024 * corr * u
                pts.append(p)
                colors.append(lerp("F5D991", color, u) * (0.97 + 0.156 * corr))
                if k and j:
                    idx = j * n + k
                    faces.append([idx, idx - 1, idx - 1 - n, idx - n])
        # Under-surface recessed into the ground, closed along the scallop.
        boundary = [i for i in range(n)] + [i * n + n - 1 for i in range(1, 7)]
        boundary += [6 * n + i for i in range(n - 2, -1, -1)] + [i * n for i in range(5, 0, -1)]
        low_index = len(pts)
        pts.append(V((0, -0.17, -0.079)))
        colors.append(tint(color, 0.631))
        for j, p in enumerate(boundary):
            faces.append([p, boundary[(j + 1) % len(boundary)], low_index])
        solid(pts, faces, colors, STONE, smooth=True)
        orb((0.0, 0.038, -0.431), (0.269, 0.111, 0.173), color, STONE, n=7, m=4)


def tidepool():
    name = "shingle"
    reset(name)
    for i in range(8):
        p = (rand(-0.254, 0.232), -0.004, rand(-0.171, 0.197))
        size = rand(0.027, 0.078)
        stone(
            p,
            (size, 0.59 * size, rand(0.71, 0.983) * size),
            choose(["E9D6B2", "C8A489", "AE9582", "D7C9A4", "B6AB9D"]),
            n=6,
            sides=4,
        )
    shell((-0.086, 0.013, 0.117), 0.12, "FFFAE3")
    shell((0.261, 0.004, -0.071), 0.086, "F99571")
    bake(name, 4, 0.05, 0.391)


def starfish():
    name = "starfish"
    reset(name)
    for j in range(5):
        a = T * j / 5.0
        with place((0.0, 0.0, 0.0), a):
            path(
                [(0.0, 0.023, 0.0), (0.079, 0.028, 0.009), (0.137, 0.011, -0.005), (0.186, 0.007, 0.014)],
                [0.052, 0.043, 0.023, 0.009],
                ["F69859", "F17839", "F48743", "FFAA5D"],
                n=7,
            )
            for i in range(3):
                x = 0.05 + i * 0.036
                orb((x, 0.075 - 0.009 * i - 0.007 * i * i, 0.004), 0.009, "FFF2BC", n=5, m=3)
    for i in range(3):
        stone((rand(0.201, 0.296), 0.007, rand(-0.084, 0.119)), (0.037, 0.021, 0.026), "D9B792", n=6, sides=4)
    bake(name, 4, 0.048, 0.34)


def cloud():
    name = "cloud"
    reset(name)
    # Puffy highlights above the broad, shared overshoot at the base.
    centers = [
        (-0.42, 0.64, 0.08, 1.38),
        (0.692, 0.51, 0.054, 1.09),
        (1.56, 0.30, 0.062, 0.83),
        (-1.541, 0.389, 0.12, 0.92),
        (-2.262, 0.166, -0.047, 0.608),
        (2.31, 0.144, -0.024, 0.573),
        (0.181, 0.317, 0.697, 0.946),
        (-1.014, 0.333, 0.620, 0.781),
    ]
    for x, y, z, r in centers:
        orb((x, y, z), (r * 1.157, r, r * 1.068), "E9FBFF", CLOUD, n=12, m=8, shade=0.117)
    orb((0.0, 0.044, 0.0), (2.414, 0.447, 1.224), "D1EBFC", CLOUD, n=18, m=8, shade=0.148)
    bake(name, 2, 0.51, 0.094)


def gull():
    name = "gull"
    reset(name)
    # Faces +Z. Wing motion is proportional to local distance from the body.
    orb((0.0, 0.0, 0.0), (0.086, 0.069, 0.211), "F8F2E1", n=9, m=6)
    orb((0.0, 0.049, 0.151), (0.078, 0.077, 0.107), "FDF9F1", n=9, m=6)
    path([(0.0, 0.044, 0.202), (0.0, 0.033, 0.29), (0.0, 0.01, 0.315)], [0.031, 0.02, 0.005], gold, n=6)
    for side in (-1, 1):
        orb((side * 0.061, 0.072, 0.189), 0.012, iron, n=6, m=4)
        # Fused, bowed wing taper.
        pts = []
        colors = []
        weights = []
        faces = []
        n = 6
        for i, (x, y, z, depth, t) in enumerate(
            [
                (0.04, 0.024, 0.0, 0.096, 0.0),
                (0.217, 0.123, 0.008, 0.123, 0.19),
                (0.327, 0.152, 0.001, 0.109, 0.39),
                (0.521, 0.131, -0.067, 0.081, 0.603),
                (0.652, 0.062, -0.158, 0.051, 0.817),
                (0.777, 0.009, -0.217, 0.004, 1.0),
            ]
        ):
            for k in range(n):
                a = k * T / n
                pts.append((side * x, 0.218 * depth * cos(a) + y, z + depth * sin(a)))
                weights.append(t)
                colors.append("DADCD7" if i < 3 else "8393A1" if i < 4 else "445469")
                if i:
                    p = i * n + k
                    q = i * n + (k + 1) % n
                    faces.append([p, p - n, q - n, q])
        faces.extend([list(range(n)), list(range(len(pts) - n, len(pts)))])
        solid(pts, faces, colors, smooth=True, motion=weights)
        with place((side * 0.042, 0.0, -0.192), side * -0.14):
            orb((0.0, 0.0, -0.061), (0.048, 0.022, 0.089), "F2F0E4", n=6, m=4)
    bake(name, 3, 0.09, 0.23)


def butterfly():
    name = "butterfly"
    reset(name)
    orb((0.0, 0.0, 0.0), (0.011, 0.011, 0.068), iron, n=7, m=4)
    for side in (-1, 1):
        path([(0.0, 0.006, 0.046), (0.012 * side, 0.023, 0.068), (0.027 * side, 0.036, 0.078)], 0.002, iron, n=4)
        for x, z, rx, rz in [(0.054, -0.019, 0.063, 0.049), (0.067, 0.038, 0.076, 0.042)]:
            turn = yf(side * -0.271)
            orb((side * x, 0.0, z), (rx, 0.008, rz), "4F3538", n=9, m=4, rotate=turn, motion=0.871)
            orb((side * x, 0.0, z), (rx * 0.828, 0.009, rz * 0.797), "FFB047", n=9, m=4, rotate=turn, motion=0.871)
            orb(
                (side * x * 0.72, 0.0, z),
                (rx * 0.496, 0.0094, rz * 0.671),
                "FF8434",
                n=9,
                m=4,
                rotate=turn,
                motion=0.871,
            )
        for z in (-0.029, 0.023, 0.057):
            orb((0.111 * side, 0.007, z), 0.007, "FFF2D1", n=5, m=3, motion=0.871)
    bake(name, 0)


def skiff(hull):
    def section(theta, height, radius):
        z = cos(theta)
        x = sin(theta) * (1.0 - 0.185 * z - 0.063 * cos(2.0 * theta))
        curve = 0.0 if radius == 0.829 else 0.144 * (abs(z) ** 2.69) * (0.77 + 0.297 * z)
        return (radius * 0.732 * x, height + curve, radius * 1.786 * z)

    # The same loop runs from keel to gunwale, then returns along the lining.
    profile = [
        (-0.497, 0.383, "324454"),
        (-0.36, 0.693, "3D4B54"),
        (-0.193, 0.857, hull),
        (0.106, 0.941, hull),
        (0.116, 0.952, cream),
        (0.181, 0.973, ivory),
        (0.195, 0.976, hull),
        (0.393, 0.998, hull),
        (0.41, 1.0, cedar),
        (0.448, 1.003, oak),
        (0.459, 0.982, honey),
        (0.444, 0.941, oak),
        (0.388, 0.925, cedar),
        (0.336, 0.932, oak),
        (0.225, 0.891, "B47441"),
        (0.201, 0.862, "895431"),
        (0.199, 0.829, bark),
    ]
    n = 32
    pts = []
    colors = []
    faces = []
    for j, (h, r, c) in enumerate(profile):
        for i in range(n):
            a = i * T / n
            pts.append(section(a, h, r))
            colors.append(c)
            if j:
                p = i + j * n
                q = (i + 1) % n + j * n
                faces.append([p, p - n, q - n, q])
    faces.extend([list(range(n)), list(range(len(pts) - n, len(pts)))])
    solid(pts, faces, colors, smooth=True)
    for h, r, c, w in [
        (0.407, 1.006, walnut, 0.026),
        (0.455, 0.983, honey, 0.034),
        (0.219, 0.981, bronze, 0.018),
        (0.246, 0.904, cedar, 0.023),
    ]:
        path([section(i * T / n, h, r) for i in range(n)], w, c, WOOD_Z, n=6, close=True)
    for j in range(9):
        x = (j - 4) * 0.114
        z = 1.257 * sqrt(max(0.0, 1.0 - (x / 0.576) ** 2))
        box((x, 0.215, -0.06), (0.109, 0.046, 2.0 * z), tint(oak, rand(0.84, 1.14)), WOOD_Z, 0.014, segments=1)
    for z in (-0.894, 0.32, 0.978):
        w = 1.192 if z < 0.0 else 1.299 if z < 0.9 else 0.914
        for i in range(2):
            box((0, 0.296, z + 0.149 * (i - 0.5)), (w, 0.083, 0.148), tint("D78A49", rand(0.919, 1.129)), WOOD_X, 0.018)
        for side in (-1.0, 1.0):
            x = (w / 2 - 0.149) * side
            rod((x, 0.283, z), (x, 0.347, z), 0.023, bronze, BRASS, n=8)
    for sign in (-1.0, 1.0):
        z = 1.69 * sign
        rod((0, 0.324, z), (0, 0.711, z), 0.064, cedar, WOOD_Y, top=0.043, n=10, rounding=0.014)
        hoop((0, 0.677, z), 0.05, 0.012, bronze, BRASS, n=12, plane="y")


def buoy(pos, size, turn):
    with place(pos, turn, size, rot("Y", turn) @ rot("X", 0.161)):
        hoop((0.0, 0.0, 0.0), 0.219, 0.078, "DF4F33", n=26, sides=9)
        for i in range(4):
            a = pi * 0.25 + i * pi * 0.5
            path(
                [(0.219 * cos(w), 0.219 * sin(w), 0.0) for w in [a - 0.224, a - 0.12, a, a + 0.12, a + 0.224]],
                0.081,
                ivory,
                n=10,
            )
        hoop((0.0, 0.0, 0.0), 0.319, 0.011, "D9B46C", TRIM, n=24, sides=5)


def boat():
    name = "dinghy"
    reset(name)
    skiff("338E8D")
    buoy((-0.809, 0.27, -0.217), 1.0, -pi * 0.5)
    # A coil of hemp aboard and a pair of oars in their rowlocks.
    for i in range(5):
        hoop((-0.063, 0.363 + 0.009 * i, -0.898), 0.106 + 0.018 * i, 0.019, cream, TRIM, n=13, sides=5, plane="y")
    for x in (0.274, 0.443):
        with place((x, 0.368, -0.061), rand(-0.061, 0.061)):
            rod((0, 0, -1.113), (0, 0, 1.069), 0.037, "BC6F30", WOOD_Z, n=9, top=0.024, rounding=0.01)
            rod((0.0, 0.0, -0.286), (0.0, 0.0, -0.102), 0.049, bronze, BRASS, n=10, rounding=0.016)
            orb((0.0, 0.0, 0.958), (0.083, 0.024, 0.262), oak, WOOD_Z, n=8, m=6)
    box((-0.142, 0.324, -0.388), (0.413, 0.309, 0.321), "B67943", WOOD_X, 0.034)
    box((-0.142, 0.477, -0.388), (0.458, 0.053, 0.361), honey, WOOD_X, 0.018)
    box((-0.142, 0.351, -0.388), (0.069, 0.327, 0.369), "226864", PLAIN, 0.014)
    lantern((-0.184, 0.505, 0.339), 0.419)
    # Hawsers from the bow and stern meet the two pier posts.
    for a, b in [(-1.161, -1.252), (1.136, 1.238)]:
        box((-0.486, 0.499, a), (0.14, 0.066, 0.089), bronze, BRASS, 0.02)
        path([(-0.464, 0.497, a), (-0.671, 0.419, a), (-0.904, 0.433, b), (-1.131, 0.653, b)], 0.026, cream, TRIM, n=7)
    bake(name, 7, 0.246, 0.5)


def sail(left, target_color):
    r = 1.289 if left else 1.457
    h = 0.849 if left else 1.031

    def point(u, v):
        x = (0.082 + u * r * (1.0 - v * 0.971)) * (-1 if left else 1)
        billow = 0.344 * sin(pi * u) * (1 - 0.856 * v)
        y = h + v * (2.613 if left else 2.207) - u * 0.137 * (1.0 - v)
        return (x, y, billow + x * 0.214)

    # Double-sided closed membrane with a soft convex wind profile.
    for low, high, c in [
        (0.0, 0.139, target_color),
        (0.139, 0.198, cream),
        (0.198, 0.262, target_color),
        (0.262, 1.0, ivory),
    ]:
        nx = 9
        ny = 6
        pts = []
        colors = []
        faces = []
        for sign in (-1.0, 1.0):
            for j in range(ny):
                for i in range(nx):
                    f = i / (nx - 1.0)
                    v = low + (high - low) * j / (ny - 1.0)
                    pts.append(V(point(f, v)) + Z * (0.011 * sign))
                    colors.append(tint(c, 0.87 + 0.184 * sin(f * pi) + 0.051 * v))
                    if i and j:
                        k = len(pts) - 1
                        faces.append([k, k - 1, k - nx - 1, k - nx])
        loop = [i for i in range(nx)] + [i * nx + nx - 1 for i in range(1, ny)]
        loop += [(ny - 1) * nx + i for i in range(nx - 2, -1, -1)] + [i * nx for i in range(ny - 2, 0, -1)]
        for j, k in enumerate(loop):
            q = loop[(j + 1) % len(loop)]
            faces.append([k, k + nx * ny, q + nx * ny, q])
        solid(pts, faces, colors, smooth=True)
    for k in (0.0, 1.0):
        path([point(k, v / 6.0) for v in range(7)], 0.019, cream, TRIM, n=6)
    path([point(i / 10.0, 0.0) for i in range(11)], 0.028, oak, WOOD_X, n=7)
    for i in range(4):
        p = point(0.0, i / 3.0)
        rod(p, (0.0, p[1], 0.0), 0.024, cream, TRIM, n=7)


def yacht():
    name = "sloop"
    reset(name)
    with place((0.0, 0.0, 0.0), pi / 2):
        skiff("BE4E39")
    rod((0.0, 0.0, 0.0), (0.0, 3.781, 0.0), 0.061, oak, WOOD_Y, n=9, top=0.037, rounding=0.016)
    orb((0.0, 3.783, 0.0), 0.056, gold, BRASS, n=9, m=5)
    prism([(0, 3.735), (0.697, 3.621), (0.0, 3.426)], 0, 0.027, "E94335", b=0.009)
    sail(True, "DE5137")
    sail(False, "408D9E")
    box((0.67, 0.443, 0.0), (0.551, 0.416, 0.628), ivory, TRIM, 0.074)
    box((0.67, 0.657, 0.0), (0.601, 0.076, 0.718), oak, WOOD_X, 0.022)
    for k in (-1, 1):
        with place((0.674, 0.47, 0.314 * k), 0 if k > 0 else pi):
            disk(0, 0, 0.0, 0.119, 0.03, "5997B6", GLASS, n=12)
            hoop((0, 0, 0.017), 0.115, 0.022, iron, n=12)
    bake(name, 6, 0.213, 0.46)
