"""Bake three original, one-draw-call frames for Puffin Bay textile designs.

Examples (Blender 5.2): blender -b --factory-startup --disable-autoexec
    --python scripts/patterns/bake.py -- --scratch studio_sign
The art panels and the garden standard's moving cloth live in patterns/kit.gd.
"""

import sys
from math import cos, pi, sin
from pathlib import Path

here = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path[:0] = [str(here.parent / "scenery"), str(here.parent / "interiors")]

import craft
from craft import (
    box,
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
)
from finish import (
    ACCENT,
    BARK_X,
    BARK_Y,
    BRASS,
    CREAM,
    HONEY_X,
    INK,
    MILK,
    OAK_X,
    OAK_Y,
    PAINT,
    ROPE,
    TRIM,
    VELVET,
    WHITE,
    button,
)

TAU = pi * 2


def rounded(half, radius, n=5):
    for i in range(4):
        cx = (half - radius) * (1 if i in [0, 3] else -1)
        cz = (half - radius) * (1 if i in [0, 1] else -1)
        for j in range(n + 1):
            a = (i + j / n) * TAU * 0.25
            yield cx + cos(a) * radius, cz + sin(a) * radius


def rug():
    # Low wool pile with two bound hems and combed knots. The square inlay
    # covers the central seam, even at near-grazing camera angles.
    with place((0, 0, 0), rotation=rot("X", pi / 2)):
        prism(list(rounded(0.89, 0.068)), -0.017, 0.034, MILK, VELVET, 0.009)
        prism(list(rounded(0.826, 0.014)), -0.034, 0.007, "FFFCF2", TRIM, 0.002)
    for s, r, t in [(0.876, 0.053, ROPE), (0.832, 0.024, TRIM)]:
        path(
            [(x, 0.034, z) for x, z in rounded(s, r)], 0.006, WHITE, t, n=6, close=True
        )
    for turn in range(4):
        with place((0, 0, 0), turn * pi / 2):
            for i in range(-16, 17):
                x = i * 0.050
                # Golden and cream stitches, inlaid at 45 degrees.
                k = 0.013 if i % 4 == 0 else 0.009
                solid(
                    [
                        (x + dx, 0.0348, 0.854 + dz)
                        for dx, dz in [(-k, 0), (0, k), (k, 0), (0, -k)]
                    ],
                    [(0, 1, 2, 3)],
                    WHITE,
                    BRASS if i % 4 == 0 else ROPE,
                )
            if turn % 2:
                continue
            for i in range(-16, 17):
                x = i * 0.050
                shade = ACCENT if abs(i) in [11, 15] else ROPE
                a = x + rand(-0.009, 0.009)
                h = rand(0.942, 0.959)
                # A fan of yarn binds into each overhand knot.
                lathe(
                    (x, 0.023, 0.879),
                    [
                        (0, 0.013, 0.009),
                        (0.022, 0.013, 0.009),
                        (h - 0.884, 0.021, 0.009, a - x, 0.002),
                        (h - 0.879, 0.019, 0.006, a - x, 0.003),
                    ],
                    MILK,
                    shade,
                    n=6,
                    rotate=rot("X", pi / 2),
                )
                orb((x, 0.024, 0.897), (0.017, 0.013, 0.012), WHITE, shade, n=7, m=4)


def finial():
    # Brass ferrules, a turned pear-wood bead and porcelain knob.
    lathe(
        (0, 0, 0),
        [(1.95, 0.039), (1.98, 0.051), (1.999, 0.051), (2.01, 0.033)],
        WHITE,
        BRASS,
    )
    orb((0, 2.048, 0), (0.069, 0.067, 0.069), WHITE, PAINT, n=16, m=9)
    hoop((0, 2.046, 0), 0.068, 0.006, WHITE, BRASS, plane="y")
    lathe(
        (0, 0, 0),
        [(2.104, 0.016), (2.108, 0.033), (2.117, 0.033), (2.136, 0.009)],
        WHITE,
        BRASS,
    )


def tassel(x, y, z, dy=0.0):
    with place((x, y, z)):
        path(
            [(0, 0.046, 0), (0.004, 0, 0.025), (0.002, -0.063 - dy, 0.023)],
            0.007,
            WHITE,
            ROPE,
        )
        orb((0, -0.078 - dy, 0.023), (0.021, 0.02, 0.021), WHITE, BRASS, n=10, m=6)
        lathe(
            (0, -0.10 - dy, 0.023),
            [
                (-0.124, 0.031),
                (-0.117, 0.037),
                (-0.04, 0.020),
                (-0.014, 0.02),
                (0.006, 0.013),
            ],
            WHITE,
            ACCENT,
            n=12,
        )
        hoop((0, -0.137 - dy, 0.023), 0.021, 0.006, WHITE, ROPE, n=12, plane="y")


def standard():
    # A freestanding crossbar banner with two silk tassels. Its panel moves
    # in the wind and stays pinned at the six upper loops.
    lathe(
        (0, 0, 0),
        [(0, 0.168), (0.015, 0.183), (0.047, 0.183), (0.055, 0.177), (0.073, 0.166)],
        MILK,
        BARK_Y,
        n=28,
    )
    lathe(
        (0, 0, 0),
        [(0.049, 0.17), (0.061, 0.176), (0.092, 0.159), (0.154, 0.123), (0.173, 0.105)],
        WHITE,
        PAINT,
        n=24,
    )
    for y, r in [(0.07, 0.172), (0.153, 0.121)]:
        hoop((0, y, 0), r, 0.008, WHITE, BRASS, n=24, plane="y")
    with place((0, 0, -0.048)):
        lathe(
            (0, 0, 0),
            [
                (0.140, 0.068),
                (0.168, 0.089),
                (0.21, 0.079),
                (0.245, 0.055),
                (0.39, 0.039),
                (1.81, 0.035),
                (1.98, 0.041),
            ],
            WHITE,
            OAK_Y,
        )
        for y, r, h in [
            (0.201, 0.085, 0.049),
            (0.34, 0.048, 0.034),
            (1.826, 0.045, 0.034),
            (1.956, 0.048, 0.026),
        ]:
            rod((0, y, 0), (0, y + h, 0), r, WHITE, BRASS, n=16, rounding=0.004)
        finial()
    rod(
        (-0.495, 1.899, 0.024),
        (0.495, 1.899, 0.024),
        0.031,
        MILK,
        HONEY_X,
        n=16,
        rounding=0.005,
    )
    for s in (-1, 1):
        orb((s * 0.495, 1.899, 0.024), (0.033, 0.044, 0.044), WHITE, BRASS, n=14, m=8)
        tassel(0.467 * s, 1.885, 0.024, 0.011 if s < 0 else 0)
    for x in [-0.391, -0.234, -0.078, 0.078, 0.234, 0.391]:
        with place((x, 1.899, 0.024)):
            box((0, -0.052, 0), (0.047, 0.079, 0.015), WHITE, VELVET, 0.004)
            rod(
                (-0.023, 0, 0),
                (0.023, 0, 0),
                0.037,
                WHITE,
                VELVET,
                n=14,
                rounding=0.003,
            )
            button(0, -0.057, 0.009, 0.009, 0.006)
    # Hand-painted wind rose on the pottery shoe.
    for i in range(16):
        with (
            place((0, 0, 0), i * pi / 8),
            place((0, 0.112, 0.148), rotation=rot("X", -0.495)),
        ):
            prism(
                [(0, 0.025), (-0.012, 0), (0, -0.025), (0.012, 0)],
                0.001,
                0.005,
                WHITE,
                CREAM,
                0.001,
            )


def sign():
    # A small folding easel, angled for the camera. No legs through the cloth.
    for s in (-1, 1):
        for f in (-1, 1):
            with place(
                (s * (0.422 if f > 0 else 0.338), 0.704, f * 0.091),
                rotation=rot("X", -f * 0.13),
            ):
                box((0, 0, 0), (0.074, 1.408, 0.069), WHITE, OAK_Y, 0.017, segments=3)
                box((0, -0.656, 0), (0.077, 0.094, 0.073), MILK, BARK_Y, 0.011)
                box((0, -0.602, 0), (0.079, 0.018, 0.075), WHITE, BRASS, 0.005)
        # Back stay, brass wing nuts and hinge.
        box((s * 0.378, 0.548, 0), (0.024, 0.032, 0.324), WHITE, BARK_X, 0.006)
        rod(
            (s * 0.301, 1.367, 0),
            (s * 0.489, 1.367, 0),
            0.038,
            WHITE,
            BRASS,
            n=14,
            rounding=0.007,
        )
        orb((s * 0.495, 1.367, 0), (0.016, 0.024, 0.024), WHITE, INK, n=10, m=6)
    with place((0, 0.88, -0.068), rotation=rot("X", 0.13)):
        for h in [-0.36, 0.365]:
            box((0, h, -0.034), (0.764, 0.081, 0.046), WHITE, OAK_X, 0.012)
            for x in [-0.337, 0.337]:
                button(x, h, -0.058, 0.014, 0.008)
    with place((0, 0.876, 0.067), rotation=rot("X", -0.116)):
        # Stained oak, rounded enamel and an inset canvas.
        box((0, 0, 0.007), (1.008, 1.008, 0.063), MILK, BARK_X, 0.023, segments=3)
        box((0, 0, 0.036), (0.952, 0.952, 0.039), WHITE, CREAM, 0.015)
        box((0, 0, 0.056), (0.866, 0.866, 0.008), MILK, INK, 0.003)
        for s in [-1, 1]:
            box(
                (s * 0.47, 0, 0.052),
                (0.073, 0.952, 0.078),
                WHITE,
                PAINT,
                0.019,
                segments=3,
            )
            box(
                (0, s * 0.473, 0.052),
                (1.038, 0.079, 0.085),
                WHITE,
                PAINT,
                0.019,
                segments=3,
            )
            for x in [-0.471, 0.471]:
                button(x, 0.473 * s, 0.096, 0.022, 0.010)
                button(x, 0.473 * s, 0.102, 0.009, 0.005, BARK_X)
        # Chalk rail and sticks of pastel.
        box((0, -0.51, 0.09), (1.07, 0.041, 0.117), WHITE, HONEY_X, 0.013)
        box((0, -0.498, 0.142), (1.04, 0.021, 0.017), MILK, BARK_X, 0.006)
        for x, l, c in [
            (-0.34, 0.122, "F7F4E8"),
            (-0.199, 0.099, "FB7650"),
            (0.255, 0.148, "FBD165"),
        ]:
            rod(
                (x - l / 2, -0.476, 0.112),
                (x + l / 2, -0.476, 0.112),
                0.013,
                c,
                n=9,
                rounding=0.003,
            )
        box((0.071, -0.468, 0.111), (0.136, 0.034, 0.041), "544245", b=0.005)
        box((0.071, -0.446, 0.111), (0.145, 0.018, 0.046), WHITE, OAK_X, 0.004)
        # A carpenter's brass sun over the lintel.
        prism(
            [
                (-0.147, 0.505),
                (-0.124, 0.532),
                (-0.071, 0.542),
                (0, 0.606),
                (0.071, 0.542),
                (0.124, 0.532),
                (0.147, 0.505),
            ],
            0.02,
            0.043,
            WHITE,
            OAK_X,
            0.009,
        )
        button(0, 0.547, 0.046, 0.031, 0.016)
        for i in range(8):
            with place((0, 0.547, 0.046), rotation=rot("Z", i * pi / 4)):
                box((0, 0.044, 0), (0.006, 0.016, 0.006), WHITE, BRASS, 0.002)


names = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
base = here.parents[1]
if "--scratch" in names:
    base = base / "target" / "patterns"
    names.remove("--scratch")
craft.out = base / "game/features/patterns"
craft.out.mkdir(parents=True, exist_ok=True)
models = {"crest_rug": rug, "garden_flag": standard, "studio_sign": sign}
for name in names or models:
    craft.reset("Pattern Studio / " + name)
    models[name]()
    craft.bake(name, 8, 0.098, 0.368)
