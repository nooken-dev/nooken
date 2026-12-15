"""Joinery and soft goods for the seaside garden."""

from math import cos, pi, sin

from craft import (
    BRASS,
    CLOTH,
    GLASS,
    PAINT,
    PLAIN,
    STONE,
    TILE,
    WOOD_X,
    WOOD_Y,
    WOOD_Z,
    T,
    V,
    X,
    Y,
    box,
    choose,
    hoop,
    lathe,
    motion_group,
    orb,
    path,
    place,
    point_leaf,
    prism,
    rand,
    rod,
    rot,
    solid,
    tint,
)

OAK = "D98D4E"
PINE = "ECA459"
WOOD = "7E492D"
TEA = "603828"
CREAM = "FFF1D1"
WHITE = "FFFAEE"
BRONZE = "E7A444"
COAL = "375264"
GINGHAM = 30


def garden_bench():
    # A dished seat, arched back rail and cast iron scroll arms.
    for s in [-1.0, 1.0]:
        with place((s * 0.777, 0.0, 0.0)):
            for direction in [-1.0, 1.0]:
                z = 0.19 if direction > 0 else -0.304
                box((0.0, 0.028, z), (0.147, 0.056, 0.122), "746766", PAINT, 0.021)
                path(
                    [
                        (0.0, 0.027, z),
                        (0.0, 0.11, z * 0.952),
                        (0.0, 0.304, z * 0.61),
                        (0.0, 0.399, z * 0.771),
                        (0.0, 0.414, z),
                    ],
                    [0.046, 0.044, 0.036, 0.047, 0.043],
                    "7C7467",
                    PAINT,
                    n=9,
                )
            for direction in [-1.0, 1.0]:
                path(
                    [
                        (0.0, 0.181, 0.164 if direction > 0 else -0.252),
                        (0.0, 0.143, direction * 0.098),
                        (0.0, 0.153, direction * 0.034),
                        (0.0, 0.197, 0.0),
                    ],
                    0.015,
                    "838680",
                    PAINT,
                    n=7,
                )
            box((0.0, 0.398, -0.071), (0.12, 0.079, 0.555), "A89F90", PAINT, 0.019)
            path(
                [(0.0, 0.4, -0.291), (0.0, 0.499, -0.314), (0.0, 0.708, -0.362), (0.0, 0.976, -0.344)],
                0.036,
                "9E998D",
                PAINT,
                n=8,
            )
            with place((s * 0.092, 0.0, 0.0)):
                path(
                    [
                        (-s * 0.074, 0.412, 0.156),
                        (0.0, 0.573, 0.181),
                        (0.0, 0.644, 0.172),
                        (0.0, 0.704, 0.119),
                        (0.0, 0.711, 0.011),
                        (0.0, 0.698, -0.178),
                        (-s * 0.061, 0.716, -0.306),
                    ],
                    [0.036, 0.031, 0.031, 0.034, 0.046, 0.037, 0.036],
                    "AA9C92",
                    PAINT,
                    n=10,
                )
                path(
                    [
                        (0.0, 0.665, 0.155),
                        (0.0, 0.588, 0.108),
                        (0.0, 0.576, 0.046),
                        (0.0, 0.604, 0.024),
                        (0.0, 0.633, 0.049),
                    ],
                    0.019,
                    "A0917D",
                    PAINT,
                    n=8,
                )
                orb((0.0, 0.637, 0.046), 0.024, BRONZE, BRASS, n=8, m=4)
                box((0.0, 0.738, -0.068), (0.147, 0.061, 0.435), PINE, WOOD_Z, 0.025)
                for z in [-0.215, 0.081]:
                    orb((0.0, 0.765, z), (0.016, 0.008, 0.016), BRONZE, BRASS, n=7, m=3)
    for j in range(5):
        z = -0.236 + 0.081 * j
        h = 0.459 + 0.0013 * (j - 2) ** 2
        box((0.0, h, z), (1.709, 0.081, 0.077), WHITE, TILE, 0.019)
        for s in [-1.0, 1.0]:
            orb((s * 0.771, h + 0.038, z), (0.017, 0.007, 0.017), BRONZE, BRASS, n=7, m=3)
    for j in range(3):
        y = 0.61 + j * 0.149
        z = -0.327 - j * 0.0175
        box((0.0, y, z), (1.748, 0.127, 0.068), WHITE, TILE, 0.021, rotate=rot("X", -0.117))
        for s in [-1.0, 1.0]:
            orb((s * 0.769, y, z + 0.036), (0.017, 0.017, 0.008), BRONZE, BRASS, n=7, m=3)
    arc = [(x * 0.088, 1.048 - 0.13 * (x * 0.1) ** 2, -0.351) for x in range(-10, 11)]
    path(arc, 0.039, PINE, WOOD_X, n=12)
    for s in [-1.0, 1.0]:
        orb(arc[0 if s < 0 else -1], 0.053, "AA7551", WOOD_X, n=9, m=5)
        path(
            [
                (0.151 * s, 0.784, -0.313),
                (0.219 * s, 0.829, -0.307),
                (0.286 * s, 0.831, -0.31),
                (0.342 * s, 0.793, -0.314),
            ],
            [0.017, 0.017, 0.013, 0.009],
            CREAM,
            n=7,
        )
    rod((0.0, 0.865, -0.339), (0.0, 0.865, -0.314), 0.152, BRONZE, BRASS, n=28, rounding=0.017)
    rod((0.0, 0.865, -0.318), (0.0, 0.865, -0.307), 0.125, "2C5A5C", n=27, rounding=0.005)
    for s in [-1.0, 1.0]:
        path(
            [(0.0, 0.824, -0.303), (0.031 * s, 0.874, -0.301), (0.067 * s, 0.9, -0.301), (0.102 * s, 0.894, -0.3)],
            [0.011, 0.011, 0.01, 0.007],
            CREAM,
            n=7,
        )
    orb((0.0, 0.824, -0.303), (0.01, 0.011, 0.009), CREAM, n=8, m=4)


def _shade_panel(a, span, tag, tone):
    """Twin curved skins plus valance. The edge droops between stitched ribs."""
    v, c, f = [], [], []
    m = 7
    profile = [
        (0.046, 2.704),
        (0.17, 2.691),
        (0.375, 2.645),
        (0.6, 2.558),
        (0.796, 2.455),
        (0.967, 2.328),
        (1.0, 2.293),
        (1.0, 2.199),
        (0.995, 2.172),
        (0.988, 2.183),
        (0.988, 2.281),
        (0.953, 2.311),
        (0.781, 2.436),
        (0.593, 2.539),
        (0.362, 2.63),
        (0.16, 2.674),
        (0.046, 2.688),
    ]

    def point(j, i):
        r, h = profile[i]
        t = j / m
        convex = sin(t * pi)
        r *= 1.312 - 0.043 * convex
        angle = a + span * t
        y = h - 0.107 * convex * (1 if i in [7, 8, 9] else 0.19 * r)
        return V((r * cos(angle), y, r * sin(angle)))

    for i in range(len(profile)):
        for j in range(m + 1):
            v.append(point(j, i))
            c.append(tint(tone, 1.0 if i < 7 else (0.837 if i < 10 else 0.727)))
            if i and j:
                k = i * (m + 1) + j
                f.append([k, k - 1, k - m - 2, k - m - 1])
    for j in [0, m]:
        f.append([i * (m + 1) + j for i in range(len(profile))])
    for i in range(m):
        k = (len(profile) - 1) * (m + 1)
        f.append([i, i + 1, i + k + 1, i + k])
    solid(v, f, c, tag, smooth=True)
    path([point(j, 8) for j in range(m + 1)], 0.013, CREAM, n=6)
    path([point(0, i) for i in range(7)], 0.009, "F8DD9A", n=5)
    path([point(0, i) for i in range(10, len(profile))], 0.019, "AB6D3A", WOOD_X, n=7)
    p = point(0, 8)
    orb(p, 0.024, BRONZE, BRASS, n=7, m=4)


def parasol():
    lathe(
        (0.0, 0.0, 0.0),
        [(0.0, 0.269), (0.019, 0.286), (0.077, 0.291), (0.122, 0.252), (0.148, 0.139), (0.195, 0.131)],
        "B2ADA3",
        STONE,
        n=19,
    )
    rod((0.0, 0.17, 0.0), (0.0, 2.656, 0.0), 0.049, PINE, WOOD_Y, n=13, top=0.037)
    for y, r in [(0.185, 0.103), (0.24, 0.068), (2.113, 0.073), (2.227, 0.081), (2.597, 0.091)]:
        rod((0.0, y - 0.049, 0.0), (0.0, y + 0.049, 0.0), r, BRONZE, BRASS, n=14, rounding=0.013)
    for i in range(10):
        a = i * T / 10
        _shade_panel(a, T / 10, CLOTH if i % 2 else PLAIN, WHITE if i % 2 else CREAM)
        rod((0.0, 2.119, 0.0), (0.887 * cos(a), 2.484, 0.887 * sin(a)), 0.016, WOOD, WOOD_X, n=7)
    lathe(
        (0.0, 0.0, 0.0),
        [(2.659, 0.105), (2.69, 0.128), (2.728, 0.101), (2.732, 0.063), (2.798, 0.059), (2.819, 0.043)],
        BRONZE,
        BRASS,
        n=15,
    )


def _hamper():
    """Alternating cane bands wrapping a little curved picnic basket."""

    def cane(a, h, gain=1.0):
        return V((cos(a) * (0.262 + 0.07 * h) * gain, h, sin(a) * (0.171 + 0.052 * h) * gain))

    lathe(
        (0.0, 0.0, 0.0),
        [
            (0.0, 0.242, 0.156),
            (0.03, 0.266, 0.172),
            (0.254, 0.28, 0.185),
            (0.286, 0.271, 0.182),
            (0.284, 0.249, 0.159),
            (0.211, 0.252, 0.164),
        ],
        "94603A",
        WOOD_Y,
        n=26,
    )
    for i in range(7):
        y = 0.036 * i + 0.033
        points = [cane(j * T / 56, y, 1.0 + 0.021 * cos(j * pi * 0.5 + pi * i)) for j in range(56)]
        path(points, 0.0163, choose(("DE9147", "EEA95A", "CE884C")), WOOD_X, n=5, close=True)
    for i in range(14):
        a = i * T / 14.0
        path([cane(a, k * 0.036 + 0.034, 1.011 - 0.027 * cos(pi * k)) for k in range(8)], 0.011, PINE, WOOD_Y, n=6)
    for y in [0.018, 0.281]:
        path([cane(j * T / 32, y) for j in range(32)], 0.023, WOOD, WOOD_X, n=7, close=True)
    for side in [-1.0, 1.0]:
        path(
            [(cos(j * pi / 20) * 0.271, 0.22 + 0.349 * sin(j * pi / 20), side * 0.057) for j in range(21)],
            0.021,
            PINE,
            WOOD_X,
            n=7,
        )
        for s in [-1.0, 1.0]:
            orb((s * 0.275, 0.218, side * 0.057), 0.029, BRONZE, BRASS, n=6, m=3)
    box((0.0, 0.572, 0.0), (0.129, 0.043, 0.154), TEA, WOOD_X, 0.019)
    for j in range(2):
        with place((0.034 + j * 0.091, 0.356, -0.036), rotation=rot("Z", -0.391 - 0.149 * j) @ rot("X", 0.093)):
            orb((0.0, 0.0, 0.0), (0.068, 0.237, 0.069), "DA8033", n=11, m=8, shade=0.111)
            for k in range(3):
                y = 0.011 + k * 0.066
                orb(
                    (0.0, y, 0.064 - 0.021 * k * k * 0.32),
                    (0.048, 0.011, 0.009),
                    "FFE292",
                    n=8,
                    m=4,
                    rotate=rot("Z", -0.367),
                )
    for i in range(4):
        p = V((rand(-0.174, 0.0), rand(0.28, 0.341), rand(-0.042, 0.096)))
        orb(p, 0.064, choose(("FC5F34", "FFB933", "9DBD36")), n=9, m=5, shade=0.137)
        point_leaf(p + Y * 0.052, p + Y * 0.099 + X * 0.081, 0.026, "589A3D")


def _tea():
    lathe(
        (0.0, 0.0, 0.0),
        [(0.0, 0.07), (0.013, 0.091), (0.041, 0.093), (0.184, 0.1), (0.204, 0.094), (0.269, 0.047), (0.312, 0.039)],
        "DF755A",
        TILE,
        n=13,
    )
    rod((0.0, 0.063, 0.0), (0.0, 0.135, 0.0), 0.101, CREAM, n=14, rounding=0.009)
    rod((0.0, 0.31, 0.0), (0.0, 0.343, 0.0), 0.05, WOOD, WOOD_Y, n=12, rounding=0.008)
    for j in range(2):
        x = 0.182 + j * 0.196
        with place((x, 0.0, 0.124 - 0.149 * j)):
            lathe(
                (0.0, 0.0, 0.0),
                [(0.0, 0.061), (0.087, 0.074), (0.104, 0.077), (0.111, 0.074), (0.109, 0.062), (0.048, 0.057)],
                CREAM,
                n=15,
            )
            rod((0.0, 0.063, 0.0), (0.0, 0.094, 0.0), 0.064, "9B5E33", n=16)
            hoop((0.073, 0.072, 0.0), 0.032, 0.011, CREAM, n=13, sides=6)


def picnic():
    box((0.0, 0.011, 0.0), (2.18, 0.022, 1.582), WHITE, GINGHAM, 0.009)
    for s in [-1.0, 1.0]:
        for z in [0.749, 0.701]:
            box((0.0, 0.022, z * s), (2.18, 0.007, 0.021), CREAM, PLAIN, 0.003)
        for x in [1.05, 1.006]:
            box((x * s, 0.024, 0.0), (0.018, 0.009, 1.57), CREAM, PLAIN, 0.003)
        for j in range(29):
            z = (j - 14) * 0.054
            path(
                [(1.077 * s, 0.012, z), (1.105 * s, 0.01, z + 0.007), (1.119 * s, 0.008, z + 0.001)],
                [0.009, 0.016, 0.005],
                CREAM,
                n=5,
            )
    with place((-0.513, 0.024, -0.233), -0.372, 1.118):
        _hamper()
    with place((0.309, 0.025, -0.485), 0.166):
        _tea()
    with place((0.307, 0.024, 0.202), 0.191):
        box((0.0, 0.02, 0.0), (0.811, 0.041, 0.462), PINE, WOOD_X, 0.018)
        box((-0.41, 0.021, 0.0), (0.099, 0.034, 0.146), OAK, WOOD_X, 0.014)
        for i in range(3):
            with place((-0.211 + i * 0.218, 0.046, -0.058), 0.002 - i * 0.033):
                for layer in range(4):
                    tone = ["EEE2BB", "65A633", "EB5845", "FFE4AE"][layer]
                    with place((0.0, 0.019 + 0.029 * layer, 0.0), rotation=rot("X", -pi * 0.5)):
                        prism([(-0.112, -0.081), (0.091, -0.081), (0.019, 0.13)], 0.0, 0.029, tone, b=0.011)
                    if layer in [0, 3]:
                        path(
                            [(-0.094, 0.016 + 0.029 * layer, 0.077), (0.082, 0.016 + 0.029 * layer, 0.077)],
                            0.013,
                            "D58531",
                            n=6,
                        )
        for i in range(6):
            x = (i - 3) * 0.069 + 0.047
            orb((x, 0.074, 0.144), (0.038, 0.038, 0.033), "CD3221" if i % 2 else "FFB228", n=9, m=5, shade=0.184)
    for x, z in [(-0.64, 0.311), (0.884, -0.074)]:
        with place((x, 0.028, z), rand(0.0, T)):
            lathe((0, 0, 0), [(0.0, 0.108), (0.021, 0.177), (0.038, 0.18), (0.044, 0.173), (0.026, 0.117)], CREAM, n=21)
            for k in range(4):
                a = T * k / 4.0
                p = V((0.084 * cos(a), 0.026, 0.084 * sin(a)))
                rod(p, p + Y * 0.024, 0.062, "ECB36B", n=11, rounding=0.007)
                for j in range(4):
                    orb(p + V((rand(-0.029, 0.029), 0.024, rand(-0.029, 0.029))), (0.008, 0.005, 0.007), TEA, n=6, m=3)
    with place((-0.218, 0.101, 0.409), -0.516):
        for i, (x, y, z) in enumerate([(-0.071, 0.0, 0.0), (0.069, 0.0, 0.013), (-0.014, 0.064, 0.108)]):
            orb((x, y, z), (0.077, 0.076, 0.077), "F35634" if i != 1 else "F69D1C", n=11, m=7, shade=0.177)
            rod((x, 0.06 + y, z), (x + 0.011, 0.101 + y, z), 0.006, TEA, n=6)
            point_leaf((x, 0.075 + y, z), (x + 0.073, 0.107 + y, z), 0.031, "71A739")


def _vane():
    # A lattice of ash battens around bright sailcloth.
    rod((0.0, 0.07, 0.0), (0.0, 1.029, 0.0), 0.022, OAK, WOOD_Y, n=8)
    corners = [(0.01, 0.305), (0.172, 0.261), (0.297, 0.937), (0.036, 1.006)]
    prism(corners, -0.009, 0.027, "FFF9E6", CLOTH, b=0.008)
    for x, y in corners:
        orb((x, y, 0.021), 0.023, BRONZE, BRASS, n=6, m=3)
    for i in range(4):
        a, b = corners[i], corners[(i + 1) % 4]
        rod((*a, 0.012), (*b, 0.012), 0.019, PINE, WOOD_Y, n=7)
    for y in [0.433, 0.627, 0.811]:
        rod((0.0, y, 0.012), (0.132 + y * 0.164, y - 0.064, 0.012), 0.014, CREAM, n=6)


def windmill():
    lathe(
        (0, 0, 0),
        [
            (0.0, 0.728),
            (0.069, 0.764),
            (0.194, 0.757),
            (0.234, 0.739),
            (0.578, 0.681),
            (1.279, 0.601),
            (2.016, 0.526),
            (2.181, 0.542),
            (2.247, 0.587),
        ],
        "FFEDCC",
        PLAIN,
        n=26,
    )
    for j in range(18):
        with place((0.0, 0.0, 0.0), j * T / 18):
            box((0.0, 0.131, 0.707), (0.246, 0.262, 0.169), choose(("B6A598", "A1968B", "C8BFB3")), STONE, 0.047)
    for y, r, h in [
        (0.282, 0.745, 0.074),
        (0.994, 0.674, 0.069),
        (1.162, 0.637, 0.049),
        (2.146, 0.62, 0.106),
        (2.236, 0.674, 0.091),
    ]:
        rod((0.0, y - h * 0.5, 0.0), (0.0, y + h * 0.5, 0.0), r, WOOD, WOOD_X, n=26, rounding=0.022)
    for j in range(8):
        with place((0.0, 0.0, 0.0), j * T / 8.0):
            rod((0.0, 0.216, 0.725), (0.0, 2.178, 0.521), 0.034, OAK, WOOD_Y, n=8)
            with place((0.0, 0.0, 0.0), pi / 8):
                for h, r in [(0.647, 0.686), (1.641, 0.581)]:
                    with place((0.0, h, r), rotation=rot("X", -0.093)):
                        box((0.0, 0.0, 0.0), (0.262, 0.361, 0.064), WOOD, WOOD_Y, 0.022)
                        box((0.0, 0.0, 0.031), (0.208, 0.323, 0.033), "6DBBD5", GLASS, 0.012)
                        box((0.0, 0.0, 0.06), (0.024, 0.326, 0.03), CREAM, b=0.007)
                        box((0.0, 0.021, 0.06), (0.211, 0.024, 0.03), CREAM, b=0.007)
                        box((0.0, -0.185, 0.036), (0.319, 0.058, 0.121), PINE, WOOD_X, 0.014)
    # A flared shingle cap with lap joints and a golden weather vane.
    for i in range(5):
        r = 0.732 - 0.113 * i
        y = 2.239 + 0.127 * i
        lathe(
            (0, 0, 0),
            [(y, r - 0.051), (y + 0.017, r), (y + 0.064, r - 0.015), (y + 0.194, r - 0.183)],
            tint("FFF8EB", 0.849 + 0.032 * i),
            TILE,
            n=21,
        )
    rod((0.0, 2.856, 0.0), (0.0, 3.04, 0.0), 0.036, BRONZE, BRASS, n=9)
    orb((0.0, 3.037, 0.0), 0.086, BRONZE, BRASS, n=12, m=6)
    with place((0.0, 2.0, 0.0)):
        rod((0.0, 0.0, 0.464), (0.0, 0.0, 0.781), 0.132, WOOD, WOOD_Z, n=17, rounding=0.022)
    with motion_group(-1.0), place((0.0, 2.0, 0.779), scale=0.945):
        for j in range(4):
            with place((0.0, 0.0, 0.0), rotation=rot("Z", j * pi / 2 + 0.597)):
                _vane()
        rod((0.0, 0.0, -0.046), (0.0, 0.0, 0.06), 0.156, PINE, WOOD_X, n=18, rounding=0.019)
        rod((0.0, 0.0, 0.046), (0.0, 0.0, 0.086), 0.097, "38565D", n=17, rounding=0.009)
        orb((0.0, 0.0, 0.091), 0.041, BRONZE, BRASS, n=12, m=5)
