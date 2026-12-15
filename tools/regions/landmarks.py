"""Hand-built offshore landmarks, each a single Blender-baked draw surface."""

from math import atan2, cos, pi, sin, tau

from buildings import disk
from craft import (
    BRASS,
    GLASS,
    LAMP,
    PLAIN,
    STONE,
    WOOD_X,
    WOOD_Y,
    WOOD_Z,
    V,
    Y,
    Z,
    box,
    choose,
    hoop,
    lathe,
    orb,
    path,
    place,
    prism,
    rand,
    rod,
    rot,
    solid,
    tint,
)
from terrain import (
    BASALT,
    GRANITE,
    OCHRE,
    SANDSTONE,
    liana,
    limestone_arch,
    maple,
    palm,
    reef_fan,
    shelf,
    spruce,
    stack,
)

TIMBER = "905435"
LARCH = "c37a43"
DARK = "513744"
RED = "d64529"
BRASS_TONE = "e3a24d"
DEEP = "24535c"
IVORY = "fff0c8"


def lantern_ball(at, size, color="ffac41"):
    with place(at, 0, size):
        orb((0, 0, 0), (0.159, 0.217, 0.159), color, LAMP, 14, 9)
        for side in [-1, 1]:
            rod((0, side * 0.184, 0), (0, side * 0.229, 0), 0.097, DARK, n=10, rounding=0.014)
        for i in range(8):
            a = tau * i / 8
            r = V((cos(a), 0, sin(a)))
            path(
                [
                    Y * 0.191 + r * 0.075,
                    Y * 0.126 + r * 0.131,
                    r * 0.157,
                    -Y * 0.126 + r * 0.131,
                    -Y * 0.191 + r * 0.075,
                ],
                0.0071,
                "c45324",
                n=4,
            )


def deck(width, depth, slats=True):
    box((0, -0.143, 0), (width, 0.251, depth), TIMBER, WOOD_X, b=0.044)
    if slats:
        count = round(width / 0.31)
        for j in range(count):
            w = width / count
            box(
                ((j + 0.5) * w - width * 0.5, 0, 0),
                (w - 0.011, 0.079, depth),
                tint(LARCH, rand(0.84, 1.16)),
                WOOD_Z,
                b=0.013,
            )
    for s in [-1, 1]:
        box((0, -0.115, s * depth * 0.49), (width + 0.079, 0.204, 0.121), LARCH, WOOD_X, b=0.025)


def bunting(left, right, slack, count, theme):
    a = V(left)
    b = V(right)

    def at(t):
        return a.lerp(b, t) - Y * slack * 4 * t * (1.0 - t)

    path([at(i / 23) for i in range(24)], 0.018, "855330", WOOD_X, n=6)
    for i in range(count):
        v = (i + 0.5) / count
        half = 0.327 / count
        p0 = at(v - half)
        p1 = at(v + half)
        p2 = at(v) - Y * rand(0.253, 0.43) + Z * 0.077
        ps = [p0 - Z * 0.011, p1 - Z * 0.011, p2 - Z * 0.011, p0 + Z * 0.011, p1 + Z * 0.011, p2 + Z * 0.011]
        faces = [(0, 1, 2), (5, 4, 3), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)]
        solid(ps, faces, theme[i % len(theme)], motion=[0.136, 0.136, 0.736, 0.136, 0.136, 0.736])


def veranda_hut():
    deck(3.0, 2.21)
    for s in [-1, 1]:
        for z in [-0.798, 0.78]:
            rod((s * 1.116, -0.151, z), (s * 1.116, 1.492, z), 0.086, TIMBER, WOOD_Y, n=9)
            rod((s * 1.116, 1.01, z), (s * 0.71, 1.48, z), 0.061, LARCH, WOOD_X, n=7)
    box((0, 0.821, -0.279), (2.383, 1.562, 1.282), "69b8ab", b=0.057)
    for i in range(-5, 6):
        box((i * 0.211, 0.766, 0.371), (0.188, 1.441, 0.036), tint("409fa8", rand(0.82, 1.19)), b=0.015)
    for x in (-0.673, 0.673):
        box((x, 0.936, 0.396), (0.676, 0.638, 0.093), IVORY, b=0.041)
        box((x, 0.934, 0.447), (0.512, 0.484, 0.045), "46c8d4", GLASS, b=0.018)
        box((x, 0.934, 0.477), (0.041, 0.522, 0.04), IVORY, b=0.011)
        for s in [-1, 1]:
            box((x + s * 0.378, 0.934, 0.419), (0.146, 0.674, 0.043), "ed6440", b=0.013)
    box((0, 0.624, 0.425), (0.469, 1.19, 0.129), TIMBER, WOOD_Y, b=0.029)
    disk(0, 0.931, 0.512, 0.116, 0.033, "70cbcf", GLASS, n=13)
    hoop((0, 0.931, 0.532), 0.125, 0.025, IVORY, n=16, sides=5)
    orb((-0.155, 0.529, 0.493), 0.036, BRASS_TONE, BRASS, 8, 5)
    # Thick thatch skirts and uneven overlapping sheaves.
    for layer in range(3):
        r = 1.918 - layer * 0.482
        y = 1.364 + layer * 0.32
        lathe(
            (0, y, 0),
            [
                (0, r * 0.914, r * 0.761),
                (0.067, r, r * 0.841),
                (0.175, r * 0.992, r * 0.82),
                (0.529, r * 0.611, r * 0.51),
            ],
            ["c46a26", "e79730", "ffbd4b"][layer],
            PLAIN,
            n=23,
        )
        for i in range(29 - layer * 6):
            a = i * tau / (29 - layer * 6)
            p = V((r * cos(a), y + rand(0.016, 0.09), r * 0.827 * sin(a)))
            q = V((r * 0.64 * cos(a), y + 0.491, r * 0.538 * sin(a)))
            rod(p, q, 0.124, tint("ed9c32", rand(0.73, 1.16)), top=0.111, n=7, rounding=0.039)
    lathe(
        (0, 2.269, 0),
        [(0, 0.705, 0.55), (0.172, 0.592, 0.49), (0.49, 0.132, 0.094), (0.514, 0.055, 0.033)],
        "ed9a34",
        n=20,
    )
    rod((0, 2.56, 0), (0, 3.218, 0), 0.051, TIMBER, WOOD_Y, n=9)
    orb((0, 3.219, 0), 0.081, BRASS_TONE, BRASS, 10, 6)
    bunting((-0.981, 1.515, 1.032), (0.981, 1.515, 1.032), 0.112, 6, ["ff6542", "fff4be", "197d87"])


def coral():
    limestone_arch()
    for side in (-1, 1):
        x = side * 3.647
        stack(x, -0.246, 1.739, 2.134, 1.236, SANDSTONE)
        stack(x * 1.017, 1.156, 1.355, 1.416, 0.527, SANDSTONE)
        stack(x * 1.29, 0.954, 1.18, 0.841, 1.113, SANDSTONE)
        shelf(x * 0.733, 1.474, 0.761, SANDSTONE)
        shelf(x * 1.095, 2.597, 0.659, SANDSTONE)
        reef_fan((x * 0.672, -0.684, 2.489), 0.856, 0 if side == 1 else 2)
        reef_fan((x * 0.778, -0.756, 2.796), 0.624, 1)
        liana(x, 0.57, 2.632, 0.941, True)
    stack(-6.041, -0.928, 2.65, 2.254, 0.927, SANDSTONE)
    stack(-7.732, 0.219, 1.55, 1.624, 0.266, SANDSTONE)
    stack(-5.943, 0.879, 1.24, 1.235, 0.137, SANDSTONE)
    palm((-7.329, 0.963, -1.562), 1.316, -1.2)
    with place((-5.873, 0.986, -0.389), 0.192, 0.913):
        veranda_hut()
    # Lanterns and hand-painted pennants beside the sea shelter.
    for x in (-7.313, -5.812, -4.561):
        rod((x, 0.128, 1.457), (x, 1.524, 1.457), 0.049, LARCH, WOOD_Y, n=8)
        orb((x, 1.521, 1.457), 0.068, BRASS_TONE, BRASS, 8, 5)
    for x in (-7.313, -5.812):
        bunting(
            (x, 1.481, 1.457),
            (-5.812 if x < -6 else -4.561, 1.481, 1.457),
            0.083,
            4,
            ["ff603e", "ffbe4b", "fff7df", "11ae9a"],
        )
    liana(-7.496, 0.273, 1.976, 0.842, True)
    liana(-5.799, 0.186, 2.164, 0.917, True)
    liana(6.084, 0.489, 2.489, 1.045, True)
    liana(7.534, 0.167, 2.591, 0.734, True)
    palm((-1.827, 2.744, -0.132), 1.131, -1.013)
    palm((1.348, 3.263, -0.211), 0.845, 0.735)
    for i in range(5):
        x = (i - 2) * 0.655
        z = 1.498 + 0.168 * cos(x * 0.81)
        liana(x, 3.562 - 0.143 * abs(x), z, 0.806 + 0.161 * cos(i), True)
    stack(6.284, -0.572, 2.266, 1.984, 1.582, SANDSTONE)
    stack(7.48, 1.36, 1.176, 1.212, 0.166, SANDSTONE)
    stack(5.818, 1.152, 1.464, 1.381, 0.463, SANDSTONE)
    palm((6.321, 1.581, -0.386), 1.421, 1.337)
    palm((5.332, 1.602, -0.93), 0.968, -1.217)
    palm((7.467, 0.186, 1.198), 0.722, -1.151)
    for i in range(4):
        reef_fan((5.5 + i * 0.372, -0.734, 2.561 + 0.175 * cos(2.375 * i)), rand(0.703, 1.118), i)
    for x in (-8.69, -7.14, -6.18, -4.67, 4.55, 7.911, 8.713):
        shelf(x, rand(1.938, 2.646), rand(0.33, 0.853), SANDSTONE)


def alpine_house():
    deck(4.647, 3.297)
    box((0, 0.82, 0.0), (3.491, 1.668, 2.456), TIMBER, WOOD_X, b=0.047)
    for i in range(10):
        y = 0.137 + i * 0.163
        box((0, y, 1.207), (3.635, 0.149, 0.193), tint(LARCH, rand(0.694, 0.951)), WOOD_X, b=0.031)
        for s in [-1, 1]:
            box((s * 1.693, y, 0.0), (0.172, 0.154, 2.83), tint(TIMBER, rand(0.86, 1.08)), WOOD_Z, b=0.023)
    prism([(-1.847, 1.53), (0.0, 2.948), (1.847, 1.53)], 0.0, 2.468, "edca85", PLAIN, 0.037)
    for x in (-1.128, 1.128):
        box((x, 0.874, 1.31), (0.848, 0.934, 0.116), DARK, b=0.023)
        box((x, 0.899, 1.387), (0.676, 0.799, 0.053), "ffd993", GLASS, b=0.027)
        box((x, 0.909, 1.434), (0.063, 0.782, 0.032), IVORY, b=0.011)
        box((x, 1.0, 1.432), (0.667, 0.063, 0.034), IVORY, b=0.009)
        for side in (-1, 1):
            box((x + side * 0.517, 0.88, 1.365), (0.198, 1.001, 0.053), "286761", b=0.018)
        box((x, 0.413, 1.436), (0.945, 0.172, 0.236), "e7512d", b=0.026)
    box((0, 0.705, 1.342), (0.852, 1.379, 0.135), DARK, b=0.041)
    box((0, 0.677, 1.436), (0.648, 1.306, 0.088), "236b67", b=0.025)
    box((0, 1.036, 1.482), (0.397, 0.357, 0.045), "ffd37e", GLASS, b=0.019)
    orb((-0.199, 0.568, 1.52), 0.046, BRASS_TONE, BRASS, 9, 5)
    for side in (-1, 1):
        a = side * 0.639
        center = V((1.075 * side, 2.165, 0))
        box(center, (2.873, 0.215, 3.319), "b83c2f", PLAIN, 0.048, rot("Z", -a))
        box(center + V((0.043 * side, 0.119, 0.0)), (2.951, 0.162, 3.385), "fffcf0", PLAIN, 0.067, rot("Z", -a), 3)
        box(center + Z * 1.673, (2.903, 0.204, 0.166), RED, PLAIN, 0.027, rot("Z", -a))
        for k in range(8):
            rod(
                (0.017 * side, 2.992, -1.37 + 0.382 * k),
                (2.169 * side, 1.387, -1.37 + 0.382 * k),
                0.045,
                "cf402d",
                WOOD_X,
                n=7,
            )
        box((side * 1.694, 0.865, 1.342), (0.128, 1.69, 0.181), DARK, WOOD_Y, b=0.023)
    for x in [-1.0, -0.677, 0.677, 1.0]:
        box((x, 1.732, 1.252), (0.075, 0.984 - abs(x) * 0.537, 0.113), DARK, WOOD_Y, b=0.013)
    disk(0.0, 2.123, 1.328, 0.373, 0.121, TIMBER, WOOD_Z, n=19)
    disk(0.0, 2.123, 1.413, 0.282, 0.053, "ffcb86", GLASS, n=21)
    hoop((0.0, 2.123, 1.446), 0.315, 0.043, IVORY, n=20, sides=6)
    for s in (-1, 1):
        box((s * 1.57, 0.74, 1.394), (0.113, 1.473, 0.111), DARK, WOOD_Y, b=0.011)
    box((0.926, 2.818, -0.424), (0.563, 1.742, 0.467), "a94b3c", STONE, b=0.054)
    box((0.926, 3.654, -0.424), (0.682, 0.179, 0.554), "716470", STONE, b=0.046)
    box((0.926, 3.747, -0.424), (0.659, 0.109, 0.548), "fff9ee", b=0.039)
    rod((0, 3.027, -1.717), (0, 3.027, 1.779), 0.136, "e24d39", WOOD_Z, n=10, rounding=0.067)


def cable_y(x):
    return 4.519 + 1.017 * (x / 6.724) ** 2


def gondola():
    # Pivot exactly on the suspension cable.
    for x in (-0.156, 0.156):
        rod((x, -0.011, -0.043), (x, -0.011, 0.043), 0.067, DARK, PLAIN, n=10)
    rod((-0.209, -0.057, 0), (0.209, -0.057, 0), 0.027, DARK, n=7)
    path([(0, -0.074, 0), (0.073, -0.197, 0), (0.034, -0.337, 0.0), (0, -0.398, 0)], 0.039, DARK, n=8)
    box((0, -0.805, 0), (1.211, 0.874, 0.848), "be3431", PLAIN, 0.172, None, 4)
    box((0, -0.695, 0), (1.218, 0.507, 0.867), "5e9eb6", GLASS, 0.132, None, 4)
    for x in (-0.425, 0, 0.425):
        for side in [-1, 1]:
            box((x, -0.699, side * 0.432), (0.051, 0.52, 0.05), "ffecba", b=0.016)
    for y in [-0.468, -0.935]:
        box((0, y, 0), (1.247, 0.064, 0.896), "ffecc8", b=0.028)
    box((0, -0.418, 0), (1.218, 0.171, 0.891), "e4552a", b=0.069)
    box((0, -1.185, 0.0), (1.192, 0.128, 0.843), "ff6224", b=0.044)
    disk(0, -1.063, 0.445, 0.088, 0.029, "ffdb89", BRASS, n=11)


def alpine():
    stack(-0.28, -0.951, 4.79, 2.889, 0.82, GRANITE)
    stack(-0.736, 1.583, 2.467, 1.114, 0.014, GRANITE)
    with place((-0.692, 0.859, -1.119), 0.13, 1.011):
        alpine_house()
    for s in (-1, 1):
        stack(s * 5.476, -1.973, 2.909, 2.483, 1.756, GRANITE)
        stack(s * 7.717, -1.219, 1.487, 1.773, 1.153, GRANITE)
        stack(s * 4.72, 0.651, 1.519, 1.598, 0.237, GRANITE)
        stack(s * 6.792, 1.67, 1.321, 1.683, 0.83, GRANITE)
        for i in range(6):
            x = 3.91 + i * 0.812
            spruce(
                (x * s, 1.725 if i < 5 else 1.111, -2.335 + rand(-0.744, 0.81)), rand(1.036, 1.637), i, i in (1, 3, 5)
            )
        spruce((s * 4.331, 0.263, 0.69), 0.826, 0)
        spruce((s * 5.151, 0.238, 0.537), 0.696, 2)
        for i in range(4):
            shelf((1.503 + i * 1.96) * s, rand(1.958, 2.718), rand(0.556, 1.0), GRANITE)
        for off in (-0.457, 0.457):
            rod(
                (s * 6.724 + off, 0.678, 1.789),
                (s * 6.724 + off * 0.238, 5.38, 1.789),
                0.148,
                "5a4650",
                WOOD_Y,
                n=10,
                rounding=0.027,
            )
        box((s * 6.724, 5.326, 1.946), (0.354, 0.256, 1.758), RED, b=0.046)
        for z in [1.442, 2.447]:
            rod((s * 6.724, 5.528, z - 0.073), (s * 6.724, 5.528, z + 0.074), 0.196, DARK, n=10)
        for y in [1.827, 3.016, 4.063]:
            box((s * 6.724, y, 1.789), (0.93 - y * 0.129, 0.116, 0.136), RED, b=0.024)
    for z in [1.442, 2.447]:
        path([(6.724 * (i / 16 - 1), cable_y(6.724 * (i / 16 - 1)), z) for i in range(33)], 0.022, DARK, n=6)
    for x in [-2.513, 2.478]:
        spruce((x, 0.889, -0.543), 1.106, 1)
    for j in range(6):
        box((-0.467, 0.826 - j * 0.139, 1.6 + j * 0.216), (1.562, 0.163, 0.298), LARCH, WOOD_X, b=0.032)
    for x in [-1.287, 0.355]:
        for z, y in [(1.589, 0.811), (2.688, 0.123)]:
            rod((x, y - 0.16, z), (x, y + 0.514, z), 0.055, TIMBER, WOOD_Y, n=8)
            orb((x, y + 0.52, z), 0.074, BRASS_TONE, BRASS, n=9, m=5)
        rod((x, 1.274, 1.578), (x, 0.581, 2.7), 0.046, RED, n=8)
    for x, z in [(-4.6, 2.108), (4.561, 2.116)]:
        liana(x, 0.276, z, 0.761)
    for i in range(11):
        x = -2.391 + i * 0.347
        if -1.332 < x < 0.366:
            continue
        orb((x, 0.896, 1.418), (0.241, 0.189, 0.25), "57833f", n=8, m=5)
        for j in range(3):
            orb(
                (x + rand(-0.164, 0.142), 1.07, 1.554 + rand(-0.087, 0.087)),
                0.061,
                choose(["f57e36", "ffbd21", "fff2c4"]),
                n=7,
                m=5,
            )


def tea_house():
    deck(2.776, 2.174)
    for s in [-1, 1]:
        for w in [-1, 1]:
            x, z = s * 1.181, w * 0.844
            box((x, 0.773, z), (0.143, 1.591, 0.144), RED, WOOD_Y, b=0.019)
            box((x, 0.144, z), (0.209, 0.217, 0.221), DARK, b=0.038)
            box((x, 1.382, z), (0.349, 0.127, 0.278), BRASS_TONE, BRASS, b=0.015)
            box((x, 1.436, z), (0.483, 0.119, 0.338), RED, b=0.019)
    for z in [-0.788, 0.807]:
        box((0.0, 1.594, z), (2.852, 0.187, 0.181), RED, b=0.025)
    box((0, 0.776, -0.82), (2.191, 1.406, 0.061), "ffd27b", GLASS, b=0.014)
    for j in range(-5, 6):
        box((j * 0.194, 0.798, -0.762), (0.046, 1.421, 0.053), TIMBER, WOOD_Y, b=0.011)
    for h in (0.266, 0.672, 1.234):
        box((0, h, -0.754), (2.212, 0.052, 0.061), TIMBER, WOOD_X, b=0.01)
    for s in (-1, 1):
        box((s * 1.175, 0.291, 0), (0.092, 0.39, 1.794), "e59954", WOOD_Z, b=0.018)
        box((s * 1.175, 0.541, 0), (0.147, 0.101, 1.86), RED, b=0.02)
        lantern_ball((s * 0.868, 1.227, 0.825), 0.947)
        rod((s * 0.868, 1.435, 0.825), (s * 0.868, 1.579, 0.825), 0.014, DARK, n=6)

    # Hipped tile roof with slightly lifted corners, a warm painted edge and
    # concentric ridges along the four slopes.
    def point(side, t, r):
        return V((side.x * r * 1.732, 1.67 + 1.093 * (1 - r) ** 1.614 + 0.22 * r * abs(t) ** 2.45, side.y * r * 1.398))

    corners = [V((1, 1)), V((-1, 1)), V((-1, -1)), V((1, -1))]
    for i, a in enumerate(corners):
        b = corners[(i + 1) % 4]
        for j in range(13):
            w = j / 12
            direction = a.lerp(b, w)
            ps = [point(direction, w * 2 - 1, k / 10) for k in range(11)]
            path(ps, 0.046, "42717a", n=6)
            if j < 12:
                nxt = (j + 1) / 12
                qs = [point(a.lerp(b, nxt), nxt * 2 - 1, k / 10) for k in range(11)]
                vs = ps + qs + [p - Y * 0.079 for p in ps + qs]
                faces = []
                for k in range(10):
                    faces.extend(
                        [
                            (k, k + 11, k + 12, k + 1),
                            (k + 22, k + 23, k + 34, k + 33),
                            (k, k + 1, k + 23, k + 22),
                            (k + 11, k + 33, k + 34, k + 12),
                        ]
                    )
                faces.extend([(0, 11, 33, 22), (10, 32, 43, 21)])
                solid(vs, faces, tint("275265", rand(0.78, 1.11)), PLAIN, smooth=True)
        trim = [point(a.lerp(b, k / 20), k / 10 - 1, 1.0) for k in range(21)]
        path(trim, 0.094, "293f51", n=8)
        path([p - Y * 0.1 for p in trim], 0.052, "e59844", n=7)
    lathe(
        (0, 2.713, 0),
        [(0, 0.236), (0.089, 0.246), (0.128, 0.117), (0.299, 0.079), (0.466, 0.018)],
        BRASS_TONE,
        BRASS,
        n=13,
    )
    orb((0, 3.026, 0), 0.108, BRASS_TONE, BRASS, 10, 6)


def bridge_y(x):
    return 0.881 + 0.963 * (1.0 - (x / 4.437) ** 2)


def autumn():
    for s in (-1, 1):
        stack(s * 5.925, -0.724, 2.821, 2.464, 1.016, OCHRE)
        stack(s * 7.983, -0.31, 1.452, 2.187, 0.527, OCHRE)
        stack(s * 4.312, 0.477, 1.373, 1.867, 0.812, OCHRE)
        stack(s * 5.517, 1.291, 1.184, 1.265, 0.344, OCHRE)
        stack(s * 7.418, 1.551, 1.631, 1.337, 0.129, OCHRE)
        stack(s * 3.974, -2.147, 1.41, 1.852, 1.23, OCHRE)
        for j in range(5):
            shelf(s * (3.21 + j * 1.435), rand(1.372, 2.698), rand(0.427, 0.926), OCHRE)
        liana(s * 4.211, 0.84, 2.36, 0.892)
        liana(s * 7.321, 0.173, 2.861, 0.928)
    stack(-6.134, -2.788, 2.195, 1.382, 1.228, OCHRE)
    maple((-7.227, 0.866, -1.667), 1.264, 3)
    maple((-6.23, 1.247, -2.917), 1.542, 2)
    maple((-4.142, 1.267, -2.855), 1.414, 1)
    maple((7.981, 0.601, -0.089), 1.43, 2)
    maple((5.796, 1.047, -0.746), 1.935, 1)
    maple((3.691, 1.249, -1.905), 1.32, 0)
    maple((7.134, 0.138, 1.517), 0.893, 4)
    maple((5.52, 0.369, 1.438), 0.76, 3)
    with place((-5.596, 1.082, -0.097), 0.257, 1.032):
        tea_house()
    for j in range(35):
        x = (j - 17) * 0.254
        slope = atan2(bridge_y(x + 0.106) - bridge_y(x - 0.106), 0.212)
        box(
            (x, bridge_y(x), 0.633),
            (0.266, 0.143, 1.724),
            tint("bf6436", rand(0.831, 1.13)),
            WOOD_Z,
            0.016,
            rot("Z", slope),
        )
    for z in [-0.132, 1.389]:
        for y, r, c in [(-0.207, 0.154, DARK), (-0.083, 0.114, RED), (0.417, 0.043, RED), (0.716, 0.057, RED)]:
            path([(x, bridge_y(x) + y, z) for x in [4.437 * (j / 17 - 1) for j in range(35)]], r, c, n=9)
        for j in range(13):
            x = (j - 6) * 0.724
            y = bridge_y(x)
            box((x, y + 0.308, z), (0.096, 0.981, 0.101), RED, b=0.013)
            box((x, y + 0.763, z), (0.146, 0.074, 0.146), DARK, b=0.011)
            orb((x, y + 0.843, z), 0.073, BRASS_TONE, BRASS, 8, 5)
            if j in [1, 4, 8, 11]:
                rod((x, y + 0.734, z), (x, y + 1.27, z), 0.051, TIMBER, WOOD_Y, n=7)
                lantern_ball((x, y + 1.076, z), 0.832)
                orb((x, y + 1.264, z), (0.131, 0.036, 0.131), DARK, n=9, m=5)
        for s in (-1, 1):
            x = s * 3.001
            rod((x, -1.42, z), (x, bridge_y(x) - 0.032, z), 0.151, TIMBER, WOOD_Y, n=11)
            rod((x, 0.068, z), (x - s * 1.83, 1.583, z), 0.123, RED, n=8)
            rod((x, -0.491, z), (x, -0.161, z), 0.223, "635158", STONE, n=10)
    # A curve of pale river stones beneath each bridge foot.
    for s in [-1, 1]:
        for j in range(4):
            shelf((2.827 + j * 0.393) * s, -0.911, rand(0.312, 0.569), OCHRE)


def observatory():
    # Octagonal foundation and barrel walls with inset lit arched slits.
    lathe(
        (0, 0, 0),
        [(0, 1.817), (0.169, 1.832), (0.295, 1.741), (0.423, 1.633), (2.174, 1.579), (2.242, 1.787)],
        "b69e8a",
        STONE,
        n=20,
    )
    lathe((0, 0.339, 0), [(0, 1.688), (0.038, 1.731), (0.159, 1.725), (0.203, 1.662)], "806862", STONE, n=20)
    # Panelled entrance, lanterns, lintel and central glazed bullseye.
    door = [
        (-0.421, 0.017),
        (-0.421, 1.181),
        (-0.366, 1.364),
        (-0.217, 1.483),
        (0.0, 1.541),
        (0.217, 1.483),
        (0.366, 1.364),
        (0.421, 1.181),
        (0.421, 0.017),
    ]
    prism(door, 1.669, 0.263, DARK, b=0.023)
    prism([(x * 0.832, 0.051 + y * 0.91) for x, y in door], 1.828, 0.107, "217477", b=0.017)
    for s in (-1, 1):
        box((0.223 * s, 0.613, 1.896), (0.031, 1.137, 0.038), DEEP, b=0.008)
        lantern_ball((s * 0.653, 1.313, 1.688), 0.732)
        rod((s * 0.653, 1.462, 1.536), (s * 0.653, 1.485, 1.69), 0.027, BRASS_TONE, BRASS, n=7)
    disk(0, 1.094, 1.896, 0.163, 0.072, "6286ac", GLASS, n=17)
    hoop((0, 1.094, 1.929), 0.184, 0.038, BRASS_TONE, BRASS, n=17, sides=7)
    orb((0.246, 0.632, 1.923), 0.054, BRASS_TONE, BRASS, 9, 5)
    for i in range(1, 12):
        with place((0, 0, 0), i * tau / 12):
            prism(
                [
                    (-0.268, 0.674),
                    (-0.268, 1.514),
                    (-0.242, 1.628),
                    (-0.14, 1.744),
                    (0.0, 1.774),
                    (0.14, 1.744),
                    (0.242, 1.628),
                    (0.268, 1.514),
                    (0.268, 0.674),
                ],
                1.599,
                0.131,
                DARK,
                b=0.014,
            )
            prism(
                [
                    (-0.185, 0.771),
                    (-0.185, 1.496),
                    (-0.126, 1.622),
                    (0.0, 1.671),
                    (0.126, 1.622),
                    (0.185, 1.496),
                    (0.185, 0.771),
                ],
                1.675,
                0.045,
                "ffc271",
                GLASS,
                b=0.012,
            )
            box((0, 1.323, 1.709), (0.383, 0.048, 0.021), "524349", b=0.009)
            box((0, 1.162, 1.711), (0.033, 0.773, 0.021), "524349", b=0.009)
            box((0, 0.623, 1.634), (0.63, 0.137, 0.243), "d0b497", STONE, b=0.024)
    for y, r, c in [(1.965, 1.749, TIMBER), (2.098, 1.826, DEEP), (2.219, 1.79, BRASS_TONE)]:
        lathe((0, y, 0), [(0, r * 0.923), (0.02, r), (0.116, r), (0.148, r * 0.94)], c, n=26)
    sections = []
    for k in range(16):
        a = k * pi * 0.498 / 15
        sections.append((1.584 * sin(a), 1.738 * cos(a)))
    lathe((0, 2.236, 0), sections, "31898a", PLAIN, n=36)
    for i in range(12):
        a = tau * i / 12
        ps = []
        for k in range(14):
            t = k * pi * 0.499 / 13
            ps.append(V((1.751 * cos(t) * cos(a), 2.237 + 1.591 * sin(t), 1.751 * cos(t) * sin(a))))
        path(ps, 0.041, "eaa44c" if i % 3 == 0 else "214e5c", BRASS if i % 3 == 0 else PLAIN, n=6)
    for i in [3, 8]:
        t = i * pi * 0.5 / 14
        hoop((0, 2.239 + 1.591 * sin(t), 0), 1.743 * cos(t), 0.027, "215260", n=30, sides=6, plane="y")
    lathe(
        (0, 3.777, 0),
        [(0, 0.41), (0.06, 0.412), (0.112, 0.309), (0.234, 0.137), (0.59, 0.039)],
        BRASS_TONE,
        BRASS,
        n=16,
    )
    orb((0, 4.319, 0), 0.146, BRASS_TONE, BRASS, n=12, m=7)
    line = V((0.729, 0.519, 0.547)).normalized()
    root = V((0, 2.326, 0))
    for start, end, r, c, tag in [
        (1.43, 1.864, 0.62, DARK, PLAIN),
        (1.776, 2.306, 0.444, BRASS_TONE, BRASS),
        (2.257, 2.754, 0.329, DEEP, PLAIN),
        (2.694, 3.307, 0.397, "cb7c35", BRASS),
        (3.151, 3.389, 0.484, BRASS_TONE, BRASS),
        (3.354, 3.451, 0.394, DARK, PLAIN),
        (3.401, 3.47, 0.318, "357497", PLAIN),
    ]:
        rod(root + line * start, root + line * end, r, c, tag, n=17, rounding=0.053)
    for j in (2.353, 2.533, 2.743, 2.96):
        rod(root + line * j, root + line * (j + 0.059), 0.408, BRASS_TONE, BRASS, n=16, rounding=0.014)


def mist():
    stack(-1.298, -0.772, 3.262, 2.712, 1.732, BASALT, n=22)
    stack(-3.352, 0.916, 1.743, 1.611, 0.611, BASALT)
    stack(0.597, 1.438, 1.652, 1.286, 0.719, BASALT)
    stack(-1.603, 2.267, 1.242, 0.991, 0.163, BASALT)
    with place((-1.395, 1.783, -0.656), -0.131, 1.093):
        observatory()
    for x, z, rx, h in [
        (-8.49, -0.78, 1.063, 1.791),
        (-7.208, -1.523, 1.316, 3.117),
        (-5.859, -1.829, 1.413, 4.448),
        (-4.853, -0.68, 1.191, 2.89),
        (-6.377, 0.678, 1.168, 0.97),
        (-7.681, 1.364, 0.938, 0.173),
        (3.66, -1.645, 1.524, 1.38),
        (5.669, -1.894, 1.574, 3.61),
        (6.68, -1.377, 1.364, 4.547),
        (8.136, -0.859, 1.25, 2.783),
        (6.092, 0.943, 1.246, 1.21),
        (7.611, 1.169, 1.018, 0.349),
    ]:
        stack(x, z, rx, rx * 1.276, h, BASALT, True, n=12)
        if z < 0.1:
            spruce((x, h, z), rand(0.68, 1.017), 1)
        if z > 0.0:
            liana(x, h + 0.048, z + rx * 1.249, 0.914)
    for x in [-8.142, -5.117, -3.606, 0.328, 3.665, 5.361, 7.837]:
        shelf(x, rand(2.57, 3.244), rand(0.414, 0.79), BASALT)
    # Long timber skywalk leading to the observation deck.
    for j in range(22):
        x = 0.61 + j * 0.231
        y = 1.716 - 0.057 * j
        box((x, y, 0.628), (0.279, 0.124, 1.122), "9d683f", WOOD_Z, b=0.023)
    for z in (0.159, 1.095):
        for j in range(8):
            x = 0.64 + j * 0.692
            y = 1.715 - 0.17 * j
            rod((x, -1.29, z), (x, y + 0.557, z), 0.074, "825239", WOOD_Y, n=8)
            orb((x, y + 0.588, z), 0.086, BRASS_TONE, BRASS, 8, 5)
            if j in [1, 5]:
                lantern_ball((x, y + 0.801, z), 0.686)
        rod((0.609, 2.153, z), (5.496, 0.986, z), 0.051, TIMBER, WOOD_X, n=8)
    for k in range(9):
        box((-1.62, 0.287 + k * 0.178, 3.315 - 0.215 * k), (1.314, 0.197, 0.374), "a79d96", STONE, b=0.035)
    for x in [-2.295, -0.944]:
        for j in range(3):
            z = 3.235 - 0.857 * j
            y = 0.33 + 0.704 * j
            rod((x, y - 0.216, z), (x, y + 0.583, z), 0.049, "573f42", WOOD_Y, n=8)
            orb((x, y + 0.605, z), 0.068, BRASS_TONE, BRASS, 9, 5)
        rod((x, 0.877, 3.246), (x, 2.289, 1.495), 0.043, TIMBER, WOOD_X, n=8)
        lantern_ball((x, 1.108, 3.238), 0.658)
    for x, z in [(-3.249, 1.592), (-2.937, 1.687), (0.018, 1.951), (0.721, 1.733)]:
        liana(x, 1.803, z, 0.763)
    for x, y, z in [(-3.456, 0.642, 2.482), (0.774, 0.74, 2.773), (-5.834, 1.032, 1.887)]:
        liana(x, y, z, 0.814)
