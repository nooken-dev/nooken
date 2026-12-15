"""A stone-edged koi pool, a low garden path and a mossy tea light."""

from math import cos, pi, sin

from craft import (
    BLOOM,
    LAMP,
    LEAF,
    ROCK,
    STEM,
    STONE,
    TILE,
    WALL,
    WOOD_Y,
    T,
    V,
    X,
    Y,
    Z,
    box,
    choose,
    lathe,
    orb,
    place,
    point_leaf,
    rand,
    rod,
    solid,
    tint,
)
from garden import stone
from nursery import blossom, petal

WATER, CASCADE, SPRAY = 23, 24, 25
STONE_COLORS = ["9DA0A1", "7B8998", "AFAFA8", "B3A89C", "8E95A1", "A9ABA8"]
SAGE = ["61933F", "8BB444", "9ACB5A", "BED456"]
LEVEL = 0.229


def flagstone(center, extents, h, kind=ROCK, tone=None, moss=False, n=12):
    base = V(center)
    rx, rz = extents
    vs, cs, fs = [], [], []
    d = [rand(0.903, 1.063) for i in range(n)]
    slope = rand(-0.066, 0.045)
    color = tone or choose(STONE_COLORS)
    for i, (r, y, shade) in enumerate(
        [
            (0.768, 0.0, 0.518),
            (0.908, 0.071, 0.718),
            (1.0, 0.334, 0.922),
            (0.95, 0.738, 1.021),
            (0.814, 0.944, 1.072),
            (0.612, 1.0, 1.18),
        ]
    ):
        for j in range(n):
            a = T * j / n
            radius = r * (d[j] + rand(-0.024, 0.027))
            delta = slope * cos(a) * y
            vs.append(base + V((radius * rx * cos(a), h * (y + delta), radius * rz * sin(a))))
            cs.append(tint(color, shade * rand(0.945, 1.046)))
            if i:
                v = (i - 1) * n + j
                w = (i - 1) * n + (j + 1) % n
                fs.append([v, w, w + n, v + n])
    fs.extend([list(range(n)), list(range(5 * n, 6 * n))])
    solid(vs, fs, cs, kind, smooth=True)
    if moss:
        for j in range(4):
            px = rand(-0.427, 0.419)
            pz = rand(-0.36, 0.23)
            p = base + V((px * rx, h * (0.989 + slope * px), pz * rz))
            stone(p, (0.329 * rx, 0.067 * h, 0.263 * rz), choose(SAGE[0:2]), n=8, sides=4, tag=LEAF)


def tuft(origin, size, direction=0.0):
    with place(origin, direction, size):
        for i in range(9):
            angle = i * 2.4
            d = V((cos(angle), 0.0, sin(angle)))
            tip = d * rand(0.117, 0.226) + Y * rand(0.099, 0.331)
            tangent = Y.cross(d)
            point_leaf(
                (0, 0, 0), tip, rand(0.024, 0.055), choose(SAGE), LEAF, 0.41, tangent=tangent, motion=0.13, norm=Y
            )


def _rim(a):
    d = 1.0 + 0.064 * cos(a * 3.0 + 0.47) + 0.037 * sin(a * 5.0) - 0.104 * max(0.0, cos(a - 0.71)) ** 7
    return V((1.346 * d * cos(a), 0.0, 1.023 * d * sin(a) + 0.061))


def _pool():
    n = 84
    vs = []
    fs = []
    for i, (r, y) in enumerate([(0.916, 0.0), (1.054, 0.065), (1.047, 0.186), (1.0, LEVEL - 0.009)]):
        for j in range(n):
            vs.append(_rim(j * T / n) * r + Y * y)
            if i:
                v = (i - 1) * n + j
                w = (i - 1) * n + (j + 1) % n
                fs.append([v, w, w + n, v + n])
    fs.extend([list(range(n)), list(range(n * 3, n * 4))])
    solid(vs, fs, "556E6D", STONE, smooth=True)
    vs = [_rim(i * T / n) + Y * LEVEL for i in range(n)]
    vs.append(Y * LEVEL)
    fs = [[n, i, (i + 1) % n] for i in range(n)]
    solid(vs, fs, "88FFC9", WATER, smooth=True)


def _spillway():
    # A broad lip starts the stream. Side jets continue down smaller ledges.
    for x, z, w, d, h in [
        (-0.83, -0.864, 0.389, 0.286, 0.766),
        (-0.376, -1.095, 0.471, 0.288, 0.949),
        (0.091, -0.937, 0.39, 0.391, 0.774),
        (0.43, -0.842, 0.236, 0.267, 0.627),
        (-0.891, -0.598, 0.273, 0.279, 0.544),
        (0.17, -0.666, 0.254, 0.199, 0.574),
    ]:
        flagstone((x, 0.0, z), (w, d), h, moss=True)
    flagstone((-0.323, 0.448, -0.869), (0.453, 0.298), 0.248, tone="657886")
    flagstone((-0.316, 0.64, -0.874), (0.366, 0.207), 0.181, tone="8B9592")
    orb((-0.317, 0.859, -0.798), (0.251, 0.037, 0.124), "7ACCEB", CASCADE, n=17, m=7)
    for x, z, start, depth, width in [
        (-0.323, -0.773, 0.892, 0.468, 0.435),
        (-0.594, -0.692, 0.693, 0.302, 0.106),
        (0.003, -0.688, 0.582, 0.317, 0.078),
    ]:
        vs, cs, fs = [], [], []
        m = 13
        for i in range(m):
            k = i / (m - 1)
            y = start - (start - LEVEL + 0.027) * k * k
            center = V((x, y, z + k * depth))
            for j, (u, v) in enumerate(
                [
                    (-0.5, 0.0),
                    (-0.37, 0.5),
                    (-0.19, 0.33),
                    (0.046, 0.4),
                    (0.366, 0.29),
                    (0.539, 0.0),
                    (0.401, -0.321),
                    (0.0, -0.414),
                    (-0.449, -0.261),
                ]
            ):
                offset = (Y * (1.0 - k) + Z * k).normalized()
                vs.append(
                    center + X * (width * (u + 0.03 * sin(i * 0.9 + j)) * (1.0 + 0.174 * k)) + offset * (0.064 * v)
                )
                cs.append(tint("7DEDFC", 0.86 + 0.281 * k))
                if i:
                    a = (i - 1) * 9 + j
                    b = (i - 1) * 9 + (j + 1) % 9
                    fs.append([a, b, b + 9, a + 9])
        fs.extend([list(range(9)), list(range(9 * (m - 1), 9 * m))])
        solid(vs, fs, cs, CASCADE, smooth=True)
    for j in range(21):
        a = T * j / 21.0
        p = V((-0.323 + 0.262 * cos(a), LEVEL + 0.009, -0.313 + 0.086 * sin(a)))
        r = rand(0.019, 0.064)
        orb(p, (r * 1.25, r * 0.916, r), "F4FFFC", CASCADE, n=7, m=4)
    for i in range(27):
        r = rand(0.009, 0.023)
        orb((-0.323, LEVEL, -0.313), (r, r * 1.27, r), "D9FDFF", SPRAY, n=7, m=4, motion=(i + 0.5) / 27.0)


def _pad(at, radius, angle, flower=False):
    with place(at, angle, radius):
        arc = [0.248 + (0.968 * T - 0.496) * i / 21 for i in range(22)]
        vs = [(0.0, 0.071, 0.0)] + [(cos(a), 0.019 + 0.037 * sin(a * 3.0), sin(a)) for a in arc]
        mid = len(vs)
        vs += [(x, -0.04, z) for x, _y, z in vs]
        fs = []
        for i in range(1, mid - 1):
            fs.extend([[0, i, i + 1], [mid, mid + i + 1, mid + i], [i, i + 1, mid + i + 1, mid + i]])
        fs.extend([[0, 1, mid + 1, mid], [0, mid, 2 * mid - 1, mid - 1]])
        solid(vs, fs, choose(["83BE45", "64B744", "90CA50"]), LEAF, smooth=True)
        if flower:
            with place((-0.176, 0.113, -0.04), scale=0.78):
                for i in range(8):
                    petal(i * T / 8.0, 0.823, 0.271, 0.374, "FFFDE7", BLOOM, 0.0)
                for i in range(7):
                    petal(i * T / 7.0 + 0.21, 0.591, 0.203, 0.619, "FFCFEC", BLOOM, 0.0)
                orb((0.0, 0.399, 0.0), (0.29, 0.232, 0.29), "FFD35A", n=8, m=5)


def koi_pond():
    _pool()
    for j in range(23):
        a = j * T / 23
        p = _rim(a)
        p += p.normalized() * 0.062
        with place(p, -a):
            h = rand(0.277, 0.418)
            flagstone((0.0, 0.0, 0.0), (rand(0.168, 0.242), rand(0.201, 0.262)), h, moss=rand() < 0.311)
    _spillway()
    for i, (x, z, h) in enumerate(
        [
            (0.711, -1.1, 0.913),
            (0.802, -0.951, 0.769),
            (-1.31, -0.285, 0.683),
            (-1.301, -0.13, 0.542),
            (0.512, -1.089, 0.842),
        ]
    ):
        a = rand(0.0, T)
        foot = V((x, 0.071, z))
        end = V((x + cos(a) * 0.061, h, z + sin(a) * 0.072))
        tuft(foot, 1.32)
        rod(foot, end, 0.014, "5D8F34", STEM, n=7, motion=0.193)
        orb(end, (0.041, 0.126, 0.039), "BD6A32", n=9, m=5, shade=0.331, motion=0.184)
    for x, y, z, r in [
        (1.26, 0.157, 0.45, 0.96),
        (-1.111, 0.179, 0.861, 1.03),
        (0.291, 0.036, 0.994, 0.77),
        (-0.811, 0.657, -0.79, 0.826),
        (0.145, 0.651, -0.951, 0.71),
        (0.513, 0.421, -0.867, 0.72),
        (-1.493, 0.026, -0.163, 0.624),
    ]:
        tuft((x, y, z), r)
    for x, y, z in [(0.134, 0.817, -0.99), (-0.819, 0.863, -0.843), (-1.114, 0.425, 0.91), (1.23, 0.29, 0.48)]:
        for j in range(3):
            p = V((x + rand(-0.073, 0.072), y + rand(-0.059, 0.069), z + rand(-0.063, 0.073)))
            blossom(p, Y + Z * rand(0.3, 1.47), rand(0.044, 0.068), "FFEFDF", BLOOM, 0.146, detailed=False)
    for x, z, r, a, flower in [
        (-0.964, 0.08, 0.18, 0.12, True),
        (-0.885, 0.38, 0.143, 1.13, False),
        (-0.644, 0.58, 0.157, 2.265, False),
        (0.801, -0.33, 0.187, 0.64, True),
        (0.579, -0.552, 0.142, -0.67, False),
        (0.904, -0.051, 0.128, -1.49, False),
    ]:
        _pad((x, LEVEL + 0.008, z), r, a, flower)


def stepping_stones():
    for i, (x, z) in enumerate([(-0.138, -0.801), (0.122, -0.396), (0.06, 0.0), (-0.107, 0.403), (0.121, 0.798)]):
        flagstone(
            (x, 0.0, z),
            (0.263 if i in [0, 4] else 0.294, 0.188),
            0.031,
            WALL,
            choose(("FFEEDB", "F9F1E4", "D6D8D6")),
            n=10,
        )
        side = -1 if x > 0 else 1
        for j in range(2):
            flagstone(
                (side * rand(0.23, 0.382), 0.0, z + rand(-0.111, 0.132)), (0.067, 0.046), 0.019, WALL, "C7C6C0", n=7
            )
        if i % 2 == 0:
            for j in range(5):
                a = j * T / 5.0
                p = V((side * 0.292, 0.0, z - 0.061))
                point_leaf(p, p + V((cos(a) * 0.067, 0.018, sin(a) * 0.067)), 0.022, "9AC445", LEAF, 0.069)


def stone_lantern():
    # A flared hand-cut stone cap held above four latticed lamp windows.
    flagstone((0.0, 0.0, 0.0), (0.331, 0.314), 0.118, moss=True, n=13)
    lathe(
        (0.0, 0.0, 0.0),
        [
            (0.046, 0.267),
            (0.122, 0.296),
            (0.161, 0.269),
            (0.199, 0.197),
            (0.246, 0.134),
            (0.591, 0.117),
            (0.641, 0.184),
            (0.668, 0.238),
        ],
        "A7A99F",
        WALL,
        n=10,
    )
    for y, r in [(0.237, 0.153), (0.593, 0.149), (0.662, 0.281)]:
        rod((0.0, y - 0.023, 0.0), (0.0, y + 0.023, 0.0), r, "849094", WALL, n=12, rounding=0.02)
    box((0.0, 0.725, 0.0), (0.536, 0.108, 0.536), "AAB0B0", WALL, 0.026)
    box((0.0, 0.922, 0.0), (0.344, 0.321, 0.344), "FFD478", LAMP, 0.018)
    for j in range(4):
        with place((0.0, 0.0, 0.0), j * pi / 2.0):
            box((0.194, 0.926, 0.194), (0.083, 0.329, 0.083), "8A949C", WALL, 0.013)
            box((0.0, 0.921, 0.192), (0.342, 0.017, 0.023), "744637", WOOD_Y, 0.007)
            box((0.0, 0.926, 0.192), (0.019, 0.33, 0.023), "744637", WOOD_Y, 0.006)
            box((0.0, 0.813, 0.214), (0.334, 0.078, 0.047), "B0A59F", TILE, 0.007)
    # The scalloped corners turn up toward the sky.
    v, c, f = [], [], []
    n = 28
    for i, (r, h, lip, brightness) in enumerate(
        [
            (0.175, 1.073, 0.0, 0.421),
            (0.276, 1.052, 0.038, 0.672),
            (0.371, 0.981, 0.084, 0.895),
            (0.392, 0.997, 0.087, 0.937),
            (0.392, 1.031, 0.091, 1.04),
            (0.29, 1.072, 0.035, 1.168),
            (0.161, 1.191, 0.0, 1.142),
            (0.077, 1.231, 0.0, 1.0),
        ]
    ):
        for j in range(n):
            a = T * j / n
            p = r / max(abs(cos(a)), abs(sin(a))) ** 0.791
            v.append((p * cos(a), h + lip * abs(sin(2 * a)) ** 3, p * sin(a)))
            c.append(tint("D0CFC6", brightness))
            if i:
                k = (i - 1) * n + j
                l = (i - 1) * n + (j + 1) % n
                f.append([k, l, l + n, k + n])
    f.extend([list(range(n)), list(range(n * 7, n * 8))])
    solid(v, f, c, WALL, smooth=True)
    lathe(
        (0.0, 0.0, 0.0),
        [
            (1.203, 0.061),
            (1.231, 0.124),
            (1.263, 0.111),
            (1.284, 0.056),
            (1.325, 0.087),
            (1.379, 0.068),
            (1.434, 0.014),
        ],
        "B1B7AF",
        WALL,
        n=12,
    )
    for x, z in [(-0.128, 0.212), (0.245, -0.118)]:
        stone((x, 1.093, z), (0.084, 0.026, 0.058), "89AA42", tag=LEAF, n=9, sides=4)
    for x, z in [(-0.19, 0.179), (0.197, 0.138), (-0.117, -0.179)]:
        tuft((x, 0.04, z), 0.624)
    for i in range(4):
        blossom(
            (0.216 + rand(-0.101, 0.109), 0.186 + rand(0.0, 0.063), 0.145 + rand(0.0, 0.073)),
            Y + Z,
            0.044,
            "FFF5E7",
            BLOOM,
            0.109,
            detailed=False,
        )
