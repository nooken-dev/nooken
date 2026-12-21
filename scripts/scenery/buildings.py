"""Fisherfolk's cottage, island provisions shop, and village street furniture.
The buildings share dimensions and wall fixtures to work on the same plots.
"""

import math
from math import cos, pi, sin, sqrt

from craft import (
    BRASS,
    DARK,
    FRUIT,
    GLASS,
    HALO,
    LAMP,
    LEAF,
    PAINT,
    PLAIN,
    STONE,
    TILE,
    TRIM,
    WALL,
    WOOD_X,
    WOOD_Y,
    WOOD_Z,
    V,
    bake,
    box,
    choose,
    hoop,
    lathe,
    motion_group,
    orb,
    path,
    place,
    prism,
    rand,
    reset,
    rod,
    rot,
    solid,
    tint,
)
from garden import almond, daisy

ivory = "FFF2CE"
cream = "F2DCAD"
cedar = "A65C33"
oak = "C67C43"
honey = "EAA055"
walnut = "673B2D"
bark = "77432C"
bronze = "BB7035"
gold = "FFBD52"
iron = "2C4853"
steel = "3C6974"
glass = "75BDCA"
lampglass = "FFB952"
white = "FFFFFF"


def disk(x, y, z, r, h, c, category=PLAIN, n=18, rounding=0.008):
    rod((x, y, z - h * 0.5), (x, y, z + h * 0.5), r, c, category, n=n, rounding=rounding)


def arch_shape(radius, base, center, n=16):
    return [(-radius, base), (radius, base)] + [
        (radius * cos(i * pi / n), center + radius * sin(i * pi / n)) for i in range(n + 1)
    ]


def arch_path(radius, base, center, z, n=16):
    return (
        [(radius, base, z)]
        + [(radius * cos(i * pi / n), center + radius * sin(i * pi / n), z) for i in range(n + 1)]
        + [(-radius, base, z)]
    )


def arch_lintel(radius, base, center, z, r, c, category=WOOD_Y):
    path(arch_path(radius, base, center, z), r, c, category, n=10)


def lantern(center, scale=1.0, pole=True):
    with place(center, 0, scale):
        lathe(
            (0, 0, 0),
            [
                (-0.4, 0.067),
                (-0.355, 0.093),
                (-0.337, 0.088),
                (-0.29, 0.101),
                (-0.279, 0.158),
                (-0.253, 0.18),
                (-0.212, 0.178),
                (-0.186, 0.15),
            ],
            iron,
            n=12,
        )
        lathe((0, 0, 0), [(-0.209, 0.148), (-0.12, 0.171), (0.113, 0.203), (0.163, 0.197)], lampglass, LAMP, n=8)
        hoop((0, -0.165, 0), 0.16, 0.016, bronze, BRASS, n=12, sides=5, plane="y")
        for i in range(0, 8, 2):
            with place((0, 0, 0), i * pi / 4 + 0.39):
                rod((0.148, -0.208, 0), (0.207, 0.163, 0), 0.024, iron, n=6)
        lathe(
            (0, 0, 0),
            [
                (0.122, 0.221),
                (0.145, 0.248),
                (0.17, 0.261),
                (0.188, 0.255),
                (0.221, 0.177),
                (0.295, 0.090),
                (0.341, 0.071),
            ],
            iron,
            n=12,
        )
        hoop((0, 0.171, 0), 0.252, 0.014, bronze, BRASS, n=12, sides=5, plane="y")
        if pole:
            orb((0, 0.373, 0), 0.066, gold, BRASS, n=12, m=6)
        else:
            hoop((0, 0.402, 0), 0.07, 0.019, iron, n=12, sides=5)


def street_lamp():
    name = "lamp"
    reset(name)
    lathe(
        (0, 0, 0),
        [
            (0.001, 0.202),
            (0.03, 0.211),
            (0.057, 0.213),
            (0.085, 0.201),
            (0.109, 0.172),
            (0.18, 0.159),
            (0.29, 0.115),
            (0.518, 0.104),
            (0.562, 0.124),
            (0.59, 0.131),
            (0.62, 0.117),
            (0.683, 0.076),
            (0.81, 0.067),
            (1.46, 0.057),
            (1.567, 0.081),
            (1.61, 0.095),
            (1.63, 0.081),
            (1.76, 0.067),
            (1.82, 0.096),
        ],
        iron,
        n=16,
    )
    for y, r in [(0.12, 0.17), (0.572, 0.119), (0.723, 0.069), (1.609, 0.091)]:
        hoop((0, y, 0), r, 0.017, gold, BRASS, n=16, sides=5, plane="y")
    for i in range(8):
        with place((0, 0, 0), i * pi / 4):
            path([(0.12, 0.267, 0), (0.11, 0.381, 0), (0.1, 0.529, 0)], [0.018, 0.013, 0.016], steel, n=5)
    lantern((0, 2.056, 0))
    bake(name, 8, 0.153, 0.46)


def mail():
    name = "mailbox"
    reset(name)
    box((0, 0.471, -0.011), (0.149, 0.93, 0.154), oak, WOOD_Y, 0.025)
    box((0, 0.12, -0.011), (0.19, 0.234, 0.19), cedar, WOOD_Y, 0.026)
    box((0, 0.803, -0.01), (0.294, 0.081, 0.399), cedar, WOOD_Z, 0.021)
    box((0, 0.864, 0), (0.451, 0.083, 0.514), walnut, WOOD_Z, 0.024)
    prism(arch_shape(0.213, 0.887, 1.103), -0.011, 0.491, "F7CAAF", PAINT, 0.022)
    prism(arch_shape(0.193, 0.908, 1.101), 0.235, 0.034, "AC805A", WOOD_Y, 0.012)
    prism(arch_shape(0.172, 0.928, 1.101), 0.251, 0.022, "F0533B", PLAIN, 0.012)
    arch_lintel(0.2, 0.889, 1.101, 0.241, 0.014, honey, BRASS)
    for y in [1.047, 1.129]:
        box((0, y, 0.265), (0.241, 0.017, 0.017), cream, PLAIN, 0.007)
    for x in [-0.116, 0.116]:
        box((x, 1.088, 0.265), (0.014, 0.083, 0.017), cream, PLAIN, 0.006)
    path([(-0.113, 1.128, 0.263), (0, 1.072, 0.269), (0.113, 1.128, 0.263)], 0.009, cream, n=6)
    box((0, 1.24, 0.263), (0.117, 0.036, 0.041), gold, BRASS, 0.011)
    for x in [-0.11, 0.11]:
        box((x, 0.93, 0.26), (0.067, 0.043, 0.035), gold, BRASS, 0.008)
    # A raised signal flag on the side.
    rod((0.196, 1.04, 0.02), (0.26, 1.04, 0.02), 0.039, bronze, BRASS, n=10)
    rod((0.24, 1.034, 0.02), (0.24, 1.471, 0.02), 0.018, gold, BRASS, n=8)
    box((0.241, 1.416, 0.094), (0.036, 0.112, 0.156), "F64431", PLAIN, 0.013)
    bake(name, 9, 0.082, 0.52)


def railing():
    name = "fence"
    reset(name)
    for y in (0.221, 0.615):
        box((0, y, -0.036), (1.996, 0.113, 0.078), cedar, WOOD_X, 0.018)
    for i in range(8):
        x = (i - 3.5) * 0.25
        h = 0.787 + 0.145 * (x / 0.9) ** 2
        w = 0.082
        base = 0.001 if i in (0, 7) else 0.057
        prism(
            [
                (x - w, base),
                (x + w, base),
                (x + w, h - 0.092),
                (x + 0.053, h - 0.034),
                (x + 0.013, h),
                (x - 0.013, h),
                (x - 0.053, h - 0.034),
                (x - w, h - 0.092),
            ],
            0.033,
            0.09,
            tint(oak, rand(0.89, 1.09)),
            WOOD_Y,
            0.017,
        )
        for y in (0.222, 0.616):
            orb((x, y, 0.077), (0.019, 0.019, 0.009), bronze, BRASS, n=6, m=3)
    bake(name, 8, 0.13, 0.39)


def crest(y, z, size=0.225, facing=0, theme="sea"):
    with place((0, y, z), facing, size / 0.225):
        disk(0, 0, 0.012, 0.245, 0.056, walnut, WOOD_X, n=24)
        disk(0, 0, 0.044, 0.216, 0.035, steel, n=24)
        hoop((0, 0, 0.055), 0.218, 0.023, gold, BRASS, n=24)
        if theme == "sea":
            # Three gulls on the Bay's earthenware plaque.
            for u, v, k in [(-0.018, 0.03, 0.135), (-0.083, -0.061, 0.059), (0.093, -0.103, 0.054)]:
                path(
                    [
                        (u + t * k, v + (sin(abs(t) * 2.68) * 0.295 - 0.082) * k, 0.078)
                        for t in (-1.0, -0.79, -0.48, -0.26, 0, 0.26, 0.48, 0.79, 1.0)
                    ],
                    [k * s for s in [0.02, 0.069, 0.094, 0.095, 0.092, 0.095, 0.094, 0.069, 0.02]],
                    ivory,
                    n=6,
                )
            disk(0.067, 0.118, 0.072, 0.039, 0.016, gold, BRASS, n=12)
        else:
            hoop((0, 0.125, 0.076), 0.036, 0.011, ivory, n=12)
            path([(0, 0.103, 0.073), (0, -0.106, 0.073)], 0.019, ivory, n=8)
            path([(-0.073, 0.051, 0.072), (0.073, 0.051, 0.072)], 0.014, ivory, n=8)
            path(
                [
                    (-0.131, -0.024, 0.074),
                    (-0.102, -0.082, 0.074),
                    (0, -0.123, 0.074),
                    (0.102, -0.082, 0.074),
                    (0.131, -0.024, 0.074),
                ],
                [0.008, 0.023, 0.022, 0.023, 0.008],
                ivory,
                n=7,
            )
            for x in (-0.119, 0.119):
                prism([(x - 0.031, -0.055), (x, -0.013), (x + 0.031, -0.06)], 0.075, 0.032, ivory, b=0.006)


def doorway(shop=False):
    z = 1.946
    center = 1.69
    # Raised threshold and short flagged porch.
    box((0, 0.065, 1.943), (1.991, 0.129, 0.52), "C4B396", STONE, 0.043, segments=3)
    box((0, 0.144, 1.954), (1.822, 0.098, 0.407), "D7C8B0", STONE, 0.029, segments=3)
    box((0, 0.195, 1.953), (1.431, 0.057, 0.332), cedar, WOOD_X, 0.015)
    # A real arched aperture leaves room for the leaf to swing inward.
    for radius, base, offset, depth, c, tag, b in [
        (0.863, 0.136, -0.121, 0.253, "EED2A6", WALL, 0.026),
        (0.793, 0.188, -0.013, 0.108, walnut, WOOD_Y, 0.021),
    ]:
        outside = arch_shape(radius, base, center, 24)
        inside = arch_shape(0.689, base, center, 24)
        frame = [outside[0], *outside[:0:-1], *inside[1:], inside[0]]
        prism(frame, z + offset, depth, c, tag, b)
    spandrel = (
        [(-0.858, 2.514), (-0.858, center)]
        + arch_shape(0.714, 0.211, center, 24)[:1:-1]
        + [(0.858, center), (0.858, 2.514)]
    )
    prism(spandrel, 1.72, 0.126, white, WALL, 0.019)
    arch_lintel(0.774, 0.186, center, z + 0.026, 0.076, cedar)
    arch_lintel(0.704, 0.202, center, z + 0.051, 0.023, cream, TRIM)
    for x in (-0.777, 0.777):
        box((x, 0.373, z + 0.04), (0.181, 0.366, 0.176), bark, WOOD_Y, 0.026)
        box((x, 0.565, z + 0.04), (0.209, 0.058, 0.192), oak, WOOD_X, 0.017)
    for i in range(9):
        t = pi * (i + 0.5) / 9.0
        disk(0.775 * cos(t), center + 0.775 * sin(t), z + 0.095, 0.029, 0.034, gold, BRASS, n=9)
    with motion_group(-1.0):
        prism(arch_shape(0.683, 0.217, center), z + 0.036, 0.048, "7C553B", WOOD_Y, 0.012)
        span = 0.67
        for k in range(7):
            a = span * (k / 3.5 - 1) + 0.004
            b = span * ((k + 1) / 3.5 - 1) - 0.004
            outline = [(a, 0.225), (b, 0.225)]
            for t in range(5):
                x = b + (a - b) * t / 4.0
                outline.append((x, center + sqrt(max(0, span**2 - x * x))))
            prism(outline, z + 0.067, 0.057, tint(white, rand(0.84, 1.045)), PAINT, 0.007)
        for y in (0.325, 1.033):
            box((0, y, z + 0.102), (1.302, 0.088, 0.039), "C6CBCD", PAINT, 0.012)
            for x in (-0.59, 0.59):
                disk(x, y, z + 0.127, 0.021, 0.019, bronze, BRASS, n=8)
        # Round divided porthole and recessed brass mail slot.
        disk(0, 1.791, z + 0.105, 0.354, 0.06, bark, WOOD_Y, n=24)
        disk(0, 1.791, z + 0.135, 0.282, 0.047, glass, GLASS, n=24)
        hoop((0, 1.791, z + 0.159), 0.298, 0.042, gold, BRASS, n=24, sides=8)
        box((0, 1.791, z + 0.16), (0.037, 0.539, 0.035), cream, TRIM, 0.012)
        box((0, 1.791, z + 0.16), (0.536, 0.037, 0.035), cream, TRIM, 0.012)
        box((0, 1.205, z + 0.104), (0.448, 0.137, 0.055), bronze, BRASS, 0.015)
        box((0, 1.204, z + 0.135), (0.381, 0.047, 0.027), walnut, PLAIN, 0.01)
        box((0, 1.244, z + 0.141), (0.418, 0.051, 0.059), gold, BRASS, 0.012)
        for x in (-0.187, 0.187):
            disk(x, 1.174, z + 0.139, 0.012, 0.014, gold, BRASS, n=8)
        box((0.492, 1.104, z + 0.132), (0.097, 0.221, 0.038), bronze, BRASS, 0.022)
        disk(0.492, 1.144, z + 0.161, 0.069, 0.048, gold, BRASS, n=16)
        orb((0.492, 1.144, z + 0.209), (0.077, 0.077, 0.072), gold, BRASS, n=14, m=7)
        disk(0.492, 1.05, z + 0.16, 0.018, 0.017, walnut, n=9)
    for x in (-0.907, 0.907) if shop else (-0.936, 0.936):
        box((x, 2.052, 1.816), (0.119, 0.119, 0.186), iron, b=0.024)
        rod((x, 2.115, 1.849), (x, 2.115, 2.086), 0.027, iron, n=8)
        lantern((x, 1.885, 2.06), 0.465, False)


def window(front=False, shop=False):
    width = 0.543 if not shop else 0.655
    radius = width - 0.09
    base = 0.839 if front else 0.788
    top = 1.556 if not shop else 1.501
    prism(arch_shape(width, base, top), 0.036, 0.138, bark, WOOD_Y, 0.022)
    prism(arch_shape(radius, base + 0.093, top), 0.109, 0.034, glass, GLASS, 0.013)
    arch_lintel(radius + 0.039, base + 0.023, top, 0.117, 0.055, oak)
    arch_lintel(radius - 0.009, base + 0.101, top, 0.143, 0.026, ivory, TRIM)
    box((0, top, 0.144), (radius * 2, 0.049, 0.044), ivory, TRIM, 0.011)
    box(
        (0, (base + top + radius + 0.075) * 0.5, 0.147), (0.044, top + radius - base - 0.075, 0.044), ivory, TRIM, 0.011
    )
    if front:
        # Divided panes above a pair of little tied curtains.
        for k in [-1, 1]:
            x = radius * k
            prism(
                [
                    (x, base + 0.114),
                    (x * 0.65, base + 0.114),
                    (x * 0.859, base + 0.309),
                    (x * 0.373, top - 0.03),
                    (x, top - 0.03),
                ],
                0.133,
                0.022,
                "FFF1BF",
                TRIM,
                0.005,
            )
            box((x * 0.89, base + 0.323, 0.151), (0.15, 0.044, 0.043), gold, BRASS, 0.01)
            rod((0, top, 0.149), (0.696 * x, top + 0.691 * radius, 0.149), 0.018, cream, TRIM, n=6)
            if not shop:
                sx = k * (width + 0.101)
                box((sx, 1.284, 0.078), (0.199, 0.878, 0.076), "A9ACA6", PAINT, 0.016)
                for j in range(6):
                    box(
                        (sx, 1.003 + j * 0.109, 0.137),
                        (0.180, 0.079, 0.058),
                        "FAF7E1",
                        PAINT,
                        0.012,
                        rotate=rot("X", -0.21),
                        segments=1,
                    )
                for y in (1.009, 1.597):
                    disk(sx, y, 0.168, 0.017, 0.017, bronze, BRASS, n=7)
    box((0, base, 0.096), ((width + 0.097) * 2, 0.102, 0.264), cream, TRIM, 0.021)
    if front and not shop:
        box((0, base - 0.097, 0.199), (1.169, 0.216, 0.272), cedar, WOOD_X, 0.032)
        box((0, base - 0.025, 0.216), (1.222, 0.068, 0.299), honey, WOOD_X, 0.021)
        for k in (-1, 1):
            box((k * 0.431, base - 0.226, 0.131), (0.088, 0.207, 0.211), bark, WOOD_Y, 0.016, rotate=rot("X", 0.26))
            box((k * 0.452, base - 0.105, 0.333), (0.059, 0.208, 0.055), bronze, BRASS, 0.011)
            disk(k * 0.452, base - 0.131, 0.368, 0.022, 0.021, gold, BRASS, n=9)
        for i in range(7):
            x = (i - 3) * 0.15
            y = base + 0.027
            p = V((x, y, 0.236))
            orb(p, (0.146, 0.116, 0.104), choose(["458038", "6C9E36", "5A9935"]), LEAF, n=7, m=5, shade=0.29)
            for j in [-1, 1]:
                tip = p + V((rand(-0.118, 0.118), rand(0.049, 0.213), rand(0.115, 0.163)))
                almond(p, tip, V((-0.31, 0.24, 0.815)), rand(0.051, 0.069), choose(["81AD39", "458D42"]), 0.11)
            if i % 2:
                daisy(p + V((0.0, 0.082, 0.073)), 0.087, "FF8A56")
            else:
                center = p + V((0.015, 0.065, 0.088))
                orb(center, 0.076, "FA673E", FRUIT, n=9, m=5)
                orb(center + V((0, 0.028, 0.053)), 0.034, "FFCE51", BRASS, n=7, m=4)


def wall(width, front=False, shop=False):
    # The ground and first floor are continuous; the bevelled blocks break the
    # silhouette at the base, where the plaster meets a salt-weathered plinth.
    count = round(width / 0.502)
    for j in range(count):
        dx = width / count
        x = dx * (0.5 + j) - width * 0.5
        cut = max(0.0, 0.741 - (abs(x) - dx * 0.5)) if front else 0.0
        height = rand(0.248, 0.28)
        c = tint("A49784", rand(0.86, 1.17))
        if cut < dx - 0.016:
            box((x + math.copysign(cut * 0.5, x), 0.139, 0.006), (dx - cut - 0.006, height, 0.174), c, STONE, 0.041)
    rails = (
        [(0.0, width)]
        if not front
        else [(-width * 0.25 - 0.363, width * 0.5 - 0.726), (width * 0.25 + 0.363, width * 0.5 - 0.726)]
    )
    for x, length in rails:
        box((x, 0.322, 0.035), (length, 0.098, 0.175), honey, WOOD_X, 0.021)
        box((x, 0.459, 0.0), (length, 0.183, 0.129), cedar, WOOD_X, 0.019)
        box((x, 0.573, 0.04), (length, 0.068, 0.161), oak, WOOD_X, 0.014)
        box((x, 2.368, 0.047), (length, 0.187, 0.198), cedar, WOOD_X, 0.031)
    for k in (-1, 1):
        x = (width / 2 - 0.052) * k
        box((x, 1.29, 0.034), (0.124, 2.079, 0.144), oak, WOOD_Y, 0.022)
        for y in (0.298, 0.587, 2.184):
            box((x, y, 0.051), (0.194, 0.109, 0.178), bark, WOOD_X, 0.017)
            disk(x, y, 0.147, 0.023, 0.022, gold, BRASS, n=7)
    if front:
        for side in (-1, 1):
            with place((1.716 * side, 0.0, 0.0)):
                window(True, shop)
    elif width > 4.0:
        for side in (-1, 1):
            with place((1.296 * side, 0.0, 0.0)):
                window()
    else:
        window()
        for side in (-1, 1):
            x0 = (0.961 if shop else 1.059) * side
            box((x0, 1.418, 0.054), (0.096, 1.76, 0.103), honey, WOOD_Y, 0.013)


def shell(shop):
    x, z = 2.552, 1.72
    box((0, 0.084, 0.0), (x * 2 + 0.059, 0.173, z * 2 + 0.058), "9A8E7D", STONE, 0.041, segments=3)
    footprint = [(-x, -z), (x, -z), (x, z), (0.761, z), (0.761, 0.36), (-0.761, 0.36), (-0.761, z), (-x, z)]
    with place((0, 1.339, 0), rotation=rot("X", pi * 0.5)):
        prism(footprint, 0.0, 2.391, white, WALL, 0.072, segments=4)
    box((0, 2.468, 1.033), (1.607, 0.139, 1.391), cream, WALL, 0.026)
    box((0, 1.341, 0.393), (1.516, 2.298, 0.087), "2B1A21", HALO, 0.02)
    for i in range(8):
        box(
            (0.0, 0.174, 0.458 + i * 0.17),
            (1.538, 0.087, 0.169),
            tint(oak, 0.52 + 0.047 * i),
            WOOD_X,
            0.006,
            segments=1,
        )
    for side in (-1.0, 1.0):
        box((0.744 * side, 1.364, 1.052), (0.054, 2.32, 1.397), bark, WOOD_Z, 0.014)
        box((0.711 * side, 0.426, 1.052), (0.059, 0.477, 1.423), cedar, WOOD_Y, 0.018)
    for i in range(4):
        with place([(0, 0, z), (x, 0, 0), (0, 0, -z), (-x, 0, 0)][i], i * pi / 2):
            wall(2 * (z if i % 2 else x), front=i == 0, shop=shop)
    doorway(shop)


def tile(center, start, end, w, roof_y, c, scale=1.0, tag=TILE):
    # Rolled glazed tiles. Smooth continuous shoulder above the rounded lip.
    pts = []
    faces = []
    colors = []
    across = [-1.0, -0.893, -0.546, 0.0, 0.546, 0.893, 1.0]
    sections = [
        (start, -0.039, 0.67),
        (start, 0.009, 0.88),
        (end - 0.084 * scale, 0.058, 1.0),
        (end - 0.019 * scale, 0.059, 1.042),
        (end, 0.038, 1.0),
        (end, -0.007, 0.76),
        (end - 0.025 * scale, -0.043, 0.64),
    ]
    n = len(across)
    for j, (z, h, shade) in enumerate(sections):
        for i, u in enumerate(across):
            curve = (0.027 - 0.041 * u * u) * scale
            offset = (1.0 - u * u) * 0.043 * scale if j >= 2 else 0.0
            height = roof_y(z + offset) + h * scale + curve
            pts.append((center + u * w * 0.5, height, z + offset))
            colors.append(tint(c, (1 - 0.092 * u * u) * shade))
            if i + 1 < n:
                a = j * n + i
                b = ((j + 1) % len(sections)) * n + i
                faces.append([a, a + 1, b + 1, b])
    faces.extend([[j * n + i for j in range(len(sections))] for i in (0, n - 1)])
    solid(pts, faces, colors, tag, smooth=True)


def roof(width, run, eave, peak, main=True, shop=False):
    def roof_y(z):
        s = abs(z) / run
        bend = 0.38 if not shop else 0.137
        return peak - (peak - eave) * ((1.0 + bend) * s - bend * s * s)

    scale = 1.0 if main else 0.778
    thick = 0.181 * scale
    profile = [(run * k / 9.0, roof_y(run * k / 9.0)) for k in range(-9, 10)]
    with place((0, 0, 0), pi / 2):
        prism(profile + [(x, y - thick) for x, y in profile[::-1]], 0, width - 0.052, walnut, WOOD_Z, 0.014)
        side_span = (width - 0.71) if main else width - 0.403
        inside = [(x, y - 0.026) for x, y in profile if abs(x) < run * 0.93]
        inside = [(x, y) for x, y in inside if y > eave + 0.019]
        prism(
            [(inside[0][0], eave - 0.197)] + inside + [(inside[-1][0], eave - 0.197)],
            0.0,
            side_span,
            white,
            WALL,
            0.019,
        )
    cols, rows = (13, 7) if main else (6, 4)
    for side in (-1, 1):
        with place((0, 0, 0), 0.0 if side > 0 else pi):
            beams = (
                [(0, width)]
                if side < 0 or not main or shop
                else [(-width * 0.25 - 0.507, width * 0.5 - 1.014), (width * 0.25 + 0.507, width * 0.5 - 1.014)]
            )
            for x, length in beams:
                box((x, eave - thick * 0.68, run - 0.057), (length - 0.021, thick * 0.956, 0.133), oak, WOOD_X, 0.031)
                box(
                    (x, eave - thick * 1.095, run - 0.127),
                    (length - 0.065, 0.086 * scale, 0.178 * scale),
                    cream,
                    TRIM,
                    0.021,
                )
            step = (width - 0.045) / cols
            for j in range(rows):
                offset = 0.5 if j % 2 else 0.0
                start = max(0.0, (j - 0.091) * run / rows)
                end = (j + 1) * run / rows + 0.019
                for i in range(cols + (j % 2)):
                    a = max(0.0, i - offset)
                    b = min(cols, i + 1 - offset)
                    x = ((a + b - cols) * 0.5) * step
                    if main and not shop and side == 1 and abs(x) < 0.79 and start > 1.41:
                        continue
                    tile(x, start, end, (b - a) * step - 0.009, roof_y, tint(white, rand(0.811, 1.113)), scale)
    for side in (-1, 1):
        x = side * (width * 0.5 - 0.041)
        path([(x, y - 0.082 * scale, z) for z, y in profile], 0.084 * scale, cream, TRIM, n=9)
        path([(x, y - 0.147 * scale, z) for z, y in profile], 0.061 * scale, honey, WOOD_Z, n=9)
    # Stacked ceramic ridge caps.
    for i in range(cols - 1):
        dx = (width - 0.037) / (cols - 1)
        a = -0.5 * width + 0.018 + i * dx
        rod(
            (a, peak + 0.049, 0.0),
            (a + dx - 0.004, peak + 0.049, 0.0),
            0.141 * scale,
            tint(white, rand(0.891, 1.102)),
            TILE,
            n=12,
            rounding=0.018,
        )
    for side in (-1, 1):
        x = side * (width * 0.5 - 0.015)
        rod(
            (x - 0.041, peak + 0.049, 0.0),
            (x + 0.041, peak + 0.049, 0.0),
            0.145 * scale,
            honey,
            BRASS,
            n=16,
            rounding=0.018,
        )
        orb((x + side * 0.047, peak + 0.049, 0.0), (0.036, 0.085 * scale, 0.085 * scale), bark, WOOD_X, n=12, m=6)
    return roof_y


def chimney(left=False):
    with place((-1.681 if left else 1.681, 0.0, -0.596)):
        box((0, 3.91, 0), (0.562, 0.961, 0.507), cream, WALL, 0.051)
        box((0, 3.884, 0), (0.687, 0.153, 0.636), walnut, WOOD_X, 0.043)
        for i in range(4):
            y = 3.989 + i * 0.122
            with place((0, y, 0.0), i * pi / 2.0):
                for sign in [-1, 1]:
                    box((sign * 0.136, 0, 0.0), (0.268, 0.113, 0.535), tint("BE6741", rand(0.9, 1.19)), STONE, 0.019)
        box((0, 4.456, 0.0), (0.668, 0.143, 0.656), cedar, STONE, 0.033)
        box((0, 4.521, 0.0), (0.722, 0.084, 0.717), oak, STONE, 0.024)
        box((0, 4.565, 0.0), (0.534, 0.024, 0.538), "4C3D3D", DARK, 0.009)


def cross_gable():
    # A shorter ridge running out from the main roof forms a sheltered entry.
    box((0, 2.489, 1.777), (2.026, 0.197, 0.343), cream, TRIM, 0.017)
    box((0, 2.608, 2.08), (2.09, 0.147, 0.138), honey, WOOD_X, 0.024)
    box((0, 2.526, 2.079), (2.07, 0.053, 0.136), cedar, WOOD_X, 0.015)
    box((0, 3.157, 1.951), (0.117, 0.813, 0.136), honey, WOOD_Y, 0.016)
    with place((0.0, 0.0, 1.188), pi * 0.5):
        roof_y = roof(1.865, 1.159, 2.693, 3.776, main=False)
    for k in (-1, 1):
        path([(k * x, roof_y(x) - 0.189, 1.95) for x in (0.0, 0.2, 0.4, 0.6, 0.8, 0.953)], 0.055, oak, WOOD_Y, n=9)
    crest(3.069, 2.0, 0.241)


def cottage():
    name = "house"
    reset(name)
    shell(False)
    roof(5.652, 2.078, 2.648, 4.114)
    chimney()
    cross_gable()
    for side in (-1, 1):
        with place((side * 2.548, 0, 0.0), side * pi * 0.5):
            disk(0, 3.025, 0.042, 0.316, 0.116, oak, WOOD_X, n=24)
            disk(0, 3.025, 0.107, 0.234, 0.026, glass, GLASS, n=24)
            hoop((0, 3.025, 0.135), 0.241, 0.039, cream, TRIM, n=24)
            for angle in (0.0, pi * 0.5):
                box((0, 3.025, 0.137), (0.034, 0.44, 0.036), cream, TRIM, 0.011, rotate=rot("Z", angle))
    bake(name, 10, 0.271, 0.59)


def awning(side):
    with place((1.718 * side, 0.0, 1.72)):
        box((0, 2.139, 0.113), (1.618, 0.107, 0.146), cedar, WOOD_X, 0.019)
        for x in (-0.646, 0.646):
            rod((x, 1.817, 0.066), (x, 2.018, 0.422), 0.033, bronze, BRASS, n=8)
        # Shaped canvas, turned edge and alternating embroidered scallops.
        for i in range(7):
            x = (i - 3) * 0.196
            base, tag = (ivory, TRIM) if i % 2 else ("FAD9BF", TILE)
            with place((x, 0, 0), pi / 2):
                profile = [(-0.442, 2.023), (-0.382, 2.114), (-0.28, 2.19), (-0.16, 2.232), (-0.011, 2.249)]
                prism(profile + [(u, v - 0.046) for u, v in profile[::-1]], 0.0, 0.195, base, tag, 0.013)
            outline = [(x + 0.097 * cos(t), 2.009 - 0.113 * sin(t)) for t in (pi * j / 9 for j in range(10))]
            outline += [(x - 0.097, 2.047), (x + 0.097, 2.047)]
            prism(outline, 0.431, 0.055, base, tag, 0.011)
            path([(u, v + 0.016, 0.46) for u, v in outline[:-2]], 0.009, cream, TRIM, n=5)
        # A packing ledge, brackets and parcels waiting to go.
        box((0, 0.633, 0.18), (1.451, 0.177, 0.396), cedar, WOOD_X, 0.023)
        box((0, 0.735, 0.196), (1.548, 0.081, 0.437), oak, WOOD_X, 0.021)
        for x in (-0.571, 0.571):
            box((x, 0.508, 0.131), (0.126, 0.324, 0.195), bark, WOOD_Y, 0.021)
            disk(x, 0.527, 0.23, 0.033, 0.027, gold, BRASS, n=9)
        for i in range(3):
            x = (i - 1) * 0.408
            with place((x, 0.782, 0.229), rand(-0.17, 0.17)):
                w, h, d = rand(0.29, 0.372), rand(0.179, 0.404), rand(0.189, 0.257)
                paper = choose(["E6B56C", "E0AC75", "E7C98F", "E0B380"])
                ribbon = choose(["B1432A", "F0DFC0", "C14F36", "447C76"])
                box((0, h / 2, 0), (w, h, d), paper, PLAIN, 0.018)
                box((0, h / 2, 0), (0.035, h + 0.015, d + 0.016), ribbon, PLAIN, 0.005, segments=1)
                box((0, h / 2, 0), (w + 0.008, 0.032, d + 0.014), ribbon, PLAIN, 0.006, segments=1)
                disk(0, h / 2, d * 0.5 + 0.019, 0.029, 0.021, "AE4131", BRASS, n=8)
                box(
                    (-0.07, h * 0.76, d * 0.5 + 0.003),
                    (0.086, 0.053, 0.016),
                    cream,
                    TRIM,
                    0.008,
                    rotate=rot("Z", -0.18),
                    segments=1,
                )


def cupola():
    # Brass harbor bell under a blue-green cap with a little floating ball finial.
    lathe((0, 0, 0), [(3.394, 0.585), (3.778, 0.585), (3.842, 0.673), (3.887, 0.66)], oak, WOOD_Y, n=8, smooth=False)
    hoop((0, 3.827, 0), 0.671, 0.041, cream, TRIM, n=8, sides=7, plane="y")
    for i in range(8):
        a = i * pi / 4.0
        rod((0.524 * cos(a), 3.835, 0.524 * sin(a)), (0.524 * cos(a), 4.287, 0.524 * sin(a)), 0.052, ivory, TRIM, n=8)
    lathe(
        (0, 0, 0), [(4.256, 0.678), (4.301, 0.713), (4.361, 0.578), (4.603, 0.147), (4.663, 0.076)], white, PAINT, n=16
    )
    hoop((0, 4.272, 0), 0.694, 0.029, gold, BRASS, n=16, sides=6, plane="y")
    orb((0, 4.68, 0), 0.101, gold, BRASS, n=12, m=6)
    lathe(
        (0, 0, 0),
        [
            (3.925, 0.214),
            (3.941, 0.256),
            (3.991, 0.231),
            (4.073, 0.191),
            (4.173, 0.174),
            (4.22, 0.12),
            (4.24, 0.063),
            (4.316, 0.041),
        ],
        gold,
        BRASS,
        n=16,
    )
    orb((0, 3.912, 0), 0.067, bronze, BRASS, n=9, m=6)


def store():
    name = "shop"
    reset(name)
    shell(True)
    roof(5.652, 2.079, 2.727, 3.719, shop=True)
    cupola()
    for side in (-1, 1):
        awning(side)
        with place((2.563 * side, 0.0, 0.0), side * pi / 2):
            crest(2.917, 0.011, 0.25, theme="anchor")
    # The shopkeeper's enamel sign.
    box((0, 2.563, 2.085), (1.991, 0.156, 0.134), cedar, WOOD_X, 0.021)
    crest(2.717, 2.089, 0.35, theme="anchor")
    bake(name, 10, 0.272, 0.58)
