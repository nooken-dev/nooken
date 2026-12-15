"""Rope shelf, working clock, calendar and a petal-shaped glass lamp."""

from math import cos, pi, sin

from craft import (
    T,
    box,
    hoop,
    lathe,
    motion_group,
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
from finish import (
    ACCENT,
    BARK_X,
    BARK_Y,
    BRASS,
    BULB,
    BUTTER,
    CREAM,
    HONEY_X,
    HONEY_Y,
    INK,
    MILK,
    OAK_X,
    OAK_Y,
    PAINT,
    PAPER,
    PLAIN,
    RED,
    ROPE,
    SEA,
    TRIM,
    WHITE,
    bezel,
    button,
    gull,
    sprout,
    standing_book,
)


def _yacht(at, scale=1.0):
    with place(at, scale=scale):
        prism([(-0.139, 0.056), (-0.089, 0.0), (0.076, 0.0), (0.126, 0.054)], 0.0, 0.053, MILK, PAINT, 0.008)
        box((-0.005, 0.054, 0.0), (0.261, 0.012, 0.057), MILK, CREAM, 0.005)
        rod((0.0, 0.048, 0.0), (0.0, 0.259, 0.0), 0.006, WHITE, HONEY_Y, n=7)
        prism([(-0.111, 0.071), (-0.014, 0.072), (-0.016, 0.216)], 0.0, 0.009, MILK, PAPER, 0.003)
        prism([(0.012, 0.074), (0.095, 0.074), (0.012, 0.187)], 0.0, 0.009, "FFCF8B", PAPER, 0.003)
        prism([(0.001, 0.257), (0.071, 0.239), (0.001, 0.228)], 0.0, 0.009, RED, PLAIN, 0.002)
        for x in [-0.062, 0.0, 0.059]:
            button(x, 0.028, 0.026, 0.009, 0.007)


def wall_shelf():
    for side in (-1.0, 1.0):
        x = side * 0.574
        button(x, 0.765, -0.042, 0.057, 0.077, OAK_Y, n=18)
        button(x, 0.765, -0.008, 0.044, 0.025, BRASS, n=16)
        button(x, 0.766, 0.021, 0.017, 0.044, INK)
        orb((x, 0.766, 0.045), 0.026, WHITE, BRASS, n=11, m=6)
        # Wound hemp loops pass around both edges of the solid shelf.
        path(
            [
                (x, 0.104, -0.024),
                (x, 0.611, 0.022),
                (x, 0.753, 0.018),
                (x, 0.781, 0.018),
                (x, 0.788, 0.029),
                (x, 0.766, 0.047),
                (x, 0.621, 0.081),
                (x, 0.114, 0.199),
            ],
            0.011,
            "E8BF82",
            ROPE,
            n=7,
        )
        for z in (-0.024, 0.199):
            rod((x, 0.028, z), (x, 0.154, z), 0.014, "DCAC6D", ROPE, n=8)
            orb((x, 0.054, z), (0.026, 0.026, 0.027), WHITE, HONEY_X, n=10, m=5)
            orb((x, 0.022, z), (0.02, 0.021, 0.02), WHITE, PAINT, n=9, m=5)
        orb((x, 0.554, 0.094), (0.019, 0.036, 0.019), WHITE, PAINT, n=9, m=5)
        orb((x, 0.511, 0.109), 0.021, WHITE, BRASS, n=9, m=5)
        for i in range(3):
            orb((x, 0.676 + i * 0.013, 0.051), (0.019, 0.009, 0.039), BUTTER, ROPE, n=8, m=4)
    box((0.0, 0.11, 0.082), (1.431, 0.074, 0.293), WHITE, OAK_X, 0.022, segments=3)
    box((0.0, 0.134, 0.083), (1.423, 0.029, 0.296), WHITE, HONEY_X, 0.012)
    for x in (-0.625, 0.625):
        box((x, 0.145, 0.083), (0.022, 0.012, 0.291), WHITE, BRASS, 0.005)
    for j, (x, w, h, c) in enumerate(
        [(-0.459, 0.062, 0.247, "DA6551"), (-0.389, 0.069, 0.29, "447B84"), (-0.312, 0.067, 0.266, "F3AE47")]
    ):
        standing_book((x, 0.15, 0.067), w, h, 0.204, c, 0.0, j != 0)
    standing_book((-0.18, 0.154, 0.063), 0.049, 0.253, 0.189, "78A074", 0.236, False)
    # A framed sunset resting behind the tiny model boat.
    with place((0.024, 0.149, -0.014), rotation=rot("X", -0.088)):
        box((0.0, 0.142, 0.0), (0.324, 0.283, 0.032), WHITE, BARK_X, 0.012)
        box((0.0, 0.143, 0.017), (0.296, 0.255, 0.01), MILK, CREAM, 0.003)
        box((0.0, 0.141, 0.023), (0.251, 0.213, 0.006), "F4A374", PLAIN, 0.002)
        button(0.037, 0.136, 0.027, 0.069, 0.004, PLAIN, "FFD562", 20)
        box((0.0, 0.093, 0.031), (0.25, 0.115, 0.006), "468D99", SEA, 0.003)
        for dx, y, w in [(0.014, 0.129, 0.055), (0.041, 0.11, 0.069), (0.019, 0.096, 0.027)]:
            box((dx, y, 0.035), (w, 0.006, 0.003), MILK, PLAIN, 0.001)
        gull((-0.061, 0.203, 0.032), 0.06, BARK_X)
    _yacht((0.041, 0.154, 0.151), 0.879)
    sprout((0.367, 0.15, 0.067), 1.255, PAINT)


def _numeral(symbol, x, y):
    lines = {
        "1": [(-0.011, 0.012), (0.0, 0.025), (0.0, -0.025)],
        "2": [
            (-0.016, 0.015),
            (-0.009, 0.024),
            (0.003, 0.026),
            (0.014, 0.02),
            (0.016, 0.01),
            (-0.016, -0.024),
            (0.016, -0.024),
        ],
        "3": [
            (-0.014, 0.023),
            (0.014, 0.023),
            (0.0, 0.004),
            (0.012, 0.001),
            (0.017, -0.008),
            (0.013, -0.019),
            (0.003, -0.025),
            (-0.012, -0.022),
            (-0.016, -0.016),
        ],
        "6": [
            (0.013, 0.024),
            (0.0, 0.02),
            (-0.012, 0.012),
            (-0.017, -0.004),
            (-0.015, -0.015),
            (-0.004, -0.023),
            (0.009, -0.022),
            (0.017, -0.013),
            (0.014, -0.003),
            (0.003, 0.002),
            (-0.011, -0.001),
            (-0.016, -0.009),
        ],
    }
    flip = -1.0 if symbol == "9" else 1.0
    pts = [(x + flip * a, y + flip * b, 0.033) for a, b in lines["6" if symbol == "9" else symbol]]
    path(pts, 0.0054, WHITE, INK, n=7)
    for p in (pts[0], pts[-1]):
        orb(p, 0.0054, WHITE, INK, n=6, m=3)


def wall_clock():
    with place((0.0, 0.39, 0.0)):
        # A ceramic marine clock with a turned rim, raised indices and gilt bezel.
        button(0.0, 0.0, -0.053, 0.313, 0.054, BARK_X, n=44)
        lathe(
            (0.0, 0.0, 0.0),
            [
                (-0.058, 0.35),
                (-0.051, 0.374),
                (-0.034, 0.386),
                (0.006, 0.387),
                (0.033, 0.382),
                (0.047, 0.359),
                (0.044, 0.331),
                (0.024, 0.318),
                (-0.021, 0.309),
            ],
            WHITE,
            PAINT,
            n=48,
            rotate=rot("X", pi * 0.5),
        )
        button(0.0, 0.0, 0.006, 0.329, 0.043, CREAM, n=48)
        hoop((0.0, 0.0, 0.04), 0.325, 0.011, WHITE, BRASS, n=52, sides=6)
        hoop((0.0, 0.0, 0.039), 0.373, 0.0047, MILK, TRIM, n=52, sides=6)
        for i in range(60):
            angle = -T * i / 60
            with place((0.0, 0.0, 0.0), rotation=rot("Z", angle)):
                if i % 5 == 0:
                    box((0.0, 0.283, 0.034), (0.019, 0.042, 0.012), WHITE, TRIM, 0.005)
                    if i % 15 == 0:
                        button(0.0, 0.351, 0.049, 0.011, 0.009, BRASS)
                else:
                    button(0.0, 0.294, 0.031, 0.0055, 0.007, INK, n=7)
        for ch, x, y in [
            ("1", -0.024, 0.219),
            ("2", 0.019, 0.219),
            ("3", 0.222, 0.0),
            ("6", 0.0, -0.219),
            ("9", -0.224, 0.0),
        ]:
            _numeral(ch, x, y)
        gull((0.0, 0.139, 0.032), 0.081, PAINT)
        for i in range(2):
            path(
                [((j - 8) * 0.009, -0.12 - i * 0.017 + 0.006 * sin(j * 0.72), 0.031) for j in range(17)],
                0.0031,
                WHITE,
                PAINT,
                n=5,
            )
        # UV.y carries the hand id. The shader rotates about (0, 0.39).
        for i, (length, width, tag, z) in enumerate([(0.171, 0.02, INK, 0.042), (0.249, 0.014, INK, 0.053)]):
            with motion_group(-1.0 - i):
                prism(
                    [
                        (-width * 0.58, -0.044),
                        (-width, 0.043),
                        (-width * 0.77, length - 0.036),
                        (0.0, length),
                        (width * 0.77, length - 0.036),
                        (width, 0.043),
                        (width * 0.58, -0.044),
                    ],
                    z,
                    0.009,
                    WHITE,
                    tag,
                    0.003,
                )
                box((0.0, length * 0.58, z + 0.005), (0.006, length * 0.483, 0.003), WHITE, BRASS, 0.001)
        with motion_group(-3.0):
            box((0.0, 0.079, 0.065), (0.006, 0.381, 0.006), RED, PLAIN, 0.002)
            button(0.0, -0.091, 0.065, 0.022, 0.007, PLAIN, RED)
            button(0.0, -0.091, 0.069, 0.012, 0.003, CREAM)
        button(0.0, 0.0, 0.063, 0.029, 0.026, BRASS, n=16)
        button(0.0, 0.0, 0.077, 0.014, 0.003, INK, n=12)


def wall_light():
    button(0.0, 0.516, -0.041, 0.114, 0.081, OAK_Y, n=24)
    button(0.0, 0.516, -0.001, 0.101, 0.018, BRASS, n=24)
    button(0.0, 0.516, 0.011, 0.083, 0.021, TRIM, n=21)
    for x in (-0.067, 0.067):
        button(x, 0.518, 0.022, 0.008, 0.008, BRASS, n=9)
    path(
        [
            (0.0, 0.518, 0.003),
            (0.0, 0.574, 0.036),
            (0.0, 0.601, 0.09),
            (0.0, 0.589, 0.126),
            (0.0, 0.538, 0.131),
            (0.0, 0.496, 0.1),
            (0.0, 0.463, 0.084),
        ],
        [0.032, 0.029, 0.029, 0.021, 0.019, 0.015, 0.011],
        WHITE,
        BRASS,
        n=11,
    )
    with place((0.0, 0.0, 0.087)):
        lathe(
            (0.0, 0.0, 0.0),
            [(0.405, 0.053), (0.426, 0.047), (0.468, 0.031), (0.474, 0.033), (0.487, 0.027)],
            WHITE,
            BRASS,
            n=16,
        )
        # Scalloped opal bell, folded around twelve curved flutes.
        pts, colors, faces = [], [], []
        n = 60
        profile = [
            (0.211, 0.019, 0.0),
            (0.215, 0.082, 0.045),
            (0.235, 0.118, 0.034),
            (0.293, 0.13, 0.012),
            (0.348, 0.125, 0.011),
            (0.393, 0.098, 0.0),
            (0.422, 0.057, 0.0),
        ]
        for i, (y, r, wave) in enumerate(profile):
            for j in range(n):
                a = T * j / n
                pleat = 0.5 + 0.5 * cos(12 * a)
                width = r * (1.0 + 0.05 * pleat)
                pts.append((width * cos(a), y + wave * (1.0 - pleat), width * sin(a)))
                colors.append(tint("FFE6AF", 0.83 + 0.16 * pleat))
                if i:
                    k = (i - 1) * n + j
                    l = (i - 1) * n + (j + 1) % n
                    faces.append([k, l, l + n, k + n])
        faces.extend([list(range(n)), list(range(len(pts) - n, len(pts)))])
        solid(pts, faces, colors, BULB, smooth=True)
        # Turned enamel cap has a curled, contrasting edge.
        lathe(
            (0.0, 0.0, 0.0),
            [(0.36, 0.158), (0.366, 0.169), (0.381, 0.163), (0.41, 0.113), (0.444, 0.077), (0.46, 0.058)],
            WHITE,
            PAINT,
            n=28,
        )
        hoop((0.0, 0.37, 0.0), 0.164, 0.0065, WHITE, BRASS, n=31, sides=6, plane="y")
        hoop((0.0, 0.447, 0.0), 0.076, 0.006, WHITE, BRASS, n=24, sides=6, plane="y")
        rod((-0.116, 0.085, 0.025), (-0.116, 0.377, 0.025), 0.0038, WHITE, BARK_Y, n=6)
        for i in range(17):
            orb((-0.116, 0.086 + 0.016 * i, 0.025), 0.0069, WHITE, BRASS, n=6, m=3)
        lathe(
            (-0.116, 0.0, 0.025),
            [(0.0, 0.009), (0.011, 0.023), (0.029, 0.031), (0.054, 0.021), (0.071, 0.012), (0.085, 0.011)],
            WHITE,
            ACCENT,
            n=11,
        )
        # Small finial echoes the pear-shaped switch.
        orb((0.0, 0.223, 0.0), (0.018, 0.024, 0.018), WHITE, BRASS, n=10, m=6)


def calendar():
    box((0.0, 0.474, -0.038), (0.836, 0.946, 0.08), WHITE, OAK_Y, 0.038, segments=4)
    box((0.0, 0.469, -0.014), (0.786, 0.889, 0.052), WHITE, PAINT, 0.024)
    bezel(0.0, 0.468, 0.012, 0.754, 0.852, 0.037, 0.0054, BRASS)
    for i in range(4):
        box((0.0, 0.46 + i * 0.004, 0.019 + 0.006 * i), (0.724, 0.807, 0.009), MILK, PAPER, 0.004)
    # A tiny relief of the bay above a real tear-off date panel.
    box((0.0, 0.735, 0.041), (0.724, 0.274, 0.015), "9FE5DE", PLAIN, 0.006)
    button(0.196, 0.779, 0.052, 0.065, 0.006, PLAIN, "FFC663", 20)
    for cx, y, w in [(-0.169, 0.799, 0.153), (0.14, 0.759, 0.081), (-0.088, 0.785, 0.067)]:
        orb((cx, y, 0.055), (w * 0.5, 0.011, 0.006), "FFF9E4", PAPER, n=11, m=4)
    prism(
        [
            (-0.362, 0.614),
            (-0.362, 0.73),
            (-0.316, 0.744),
            (-0.274, 0.697),
            (-0.228, 0.779),
            (-0.167, 0.717),
            (-0.135, 0.74),
            (-0.04, 0.66),
            (0.0, 0.614),
        ],
        0.056,
        0.007,
        "64A478",
        PLAIN,
        0.002,
    )
    prism(
        [(0.074, 0.6), (0.188, 0.697), (0.239, 0.682), (0.281, 0.732), (0.333, 0.72), (0.362, 0.741), (0.362, 0.6)],
        0.055,
        0.006,
        "3F9283",
        PLAIN,
        0.002,
    )
    box((0.0, 0.642, 0.059), (0.724, 0.092, 0.009), "388DA6", SEA, 0.003)
    for j in range(8):
        x = rand(-0.293, 0.291)
        box((x, rand(0.611, 0.675), 0.064), (rand(0.013, 0.081), 0.006, 0.003), "9EE2D5", PLAIN, 0.001)
    gull((0.005, 0.809, 0.063), 0.085, TRIM)
    gull((0.088, 0.835, 0.061), 0.044, TRIM)
    with place((0.018, 0.645, 0.066)):
        prism([(-0.089, 0.025), (-0.05, 0.0), (0.051, 0.0), (0.089, 0.025)], 0.0, 0.007, RED, b=0.002)
        prism([(-0.07, 0.038), (-0.004, 0.038), (-0.004, 0.144)], 0.0, 0.006, MILK, PAPER, 0.002)
        prism([(0.005, 0.038), (0.063, 0.038), (0.005, 0.106)], 0.0, 0.006, "FFE0A3", PAPER, 0.002)
    for side in (-1.0, 1.0):
        x = side * 0.233
        button(x, 0.859, 0.049, 0.031, 0.01, TRIM)
        with place((x, 0.905, -0.006), turn=pi * 0.5):
            hoop((0.0, 0.0, 0.0), 0.071, 0.011, WHITE, BRASS, n=24, sides=8)
        button(side * 0.302, 0.495, 0.046, 0.012, 0.005, ACCENT, n=11)
        button(side * 0.278, 0.123, 0.046, 0.012, 0.005, ACCENT, n=11)
    # The calendar letters occupy a shared surface at z .047.
    for y in [0.441, 0.181]:
        box((0.0, y, 0.044), (0.628, 0.006, 0.004), "DEB980", PLAIN, 0.001)
