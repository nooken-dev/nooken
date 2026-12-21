"""Small fittings. All measurements in metres, local +Y up and +Z front."""

from math import cos, pi, sin

from craft import (
    V,
    Y,
    box,
    choose,
    hoop,
    lathe,
    path,
    place,
    rod,
    rot,
    solid,
    tint,
)

# Shared with interiors.gdshader. Distinct values in UV.x select both the
# painted undercoat and finish. UV.y is reserved for movement.
(
    PLAIN,
    OAK_X,
    OAK_Y,
    OAK_Z,
    HONEY_X,
    HONEY_Y,
    BARK_X,
    BARK_Y,
    PAINT,
    TRIM,
    ACCENT,
    BRASS,
    VELVET,
    CREAM,
    INK,
    ROPE,
    LEAF,
    PAPER,
    SATIN,
    GLASS,
    BULB,
    POT,
    GLAZE,
    CUSHION,
    SEAM,
    SEA,
    GRAIN,
) = range(27)
WHITE = "FFFFFF"
MILK = "FFF7EA"
BUTTER = "FFEBBD"
GOLD = "FFD796"
DARK = "382938"
RED = "EF6450"
TAUPE = "E3CCB1"
GREEN = "6AA959"
BOOKS = ["D66E49", "FFB856", "47899B", "DA6863", "48816A", "ECBFB8", "FFD8A4", "84A668", "88759C", "5D7694", "ACC7C8"]


def button(x, y, z, r=0.012, thickness=0.009, tag=BRASS, c=WHITE, n=12):
    rod(
        (x, y, z - thickness * 0.5),
        (x, y, z + thickness * 0.5),
        r,
        c,
        tag,
        n=n,
        rounding=min(0.003, r * 0.32, thickness * 0.44),
    )


def gull(center, span=0.08, tag=CREAM, c=WHITE):
    with place(center, scale=span):
        for side in (-1.0, 1.0):
            path(
                [
                    (0.0, -0.084, 0.0),
                    (0.132 * side, 0.068, 0.0),
                    (0.288 * side, 0.135, 0.0),
                    (0.421 * side, 0.125, 0.0),
                    (0.5 * side, 0.081, 0.0),
                ],
                [0.043, 0.041, 0.034, 0.027, 0.009],
                c,
                tag,
                n=7,
            )


def bezel(cx, cy, z, width, height, radius, bead, tag=BRASS, tone=WHITE):
    """Rounded rectangular moulding in the local wall plane."""
    pts = []
    for i, (x, y) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)]):
        for j in range(6):
            a = (i + j / 5) * pi * 0.5
            pts.append(
                (
                    cx + x * (width * 0.5 - radius) + cos(a) * radius,
                    cy + y * (height * 0.5 - radius) + sin(a) * radius,
                    z,
                )
            )
    path(pts, bead, tone, tag, n=6, close=True)


def standing_book(foot, w, h, d, cover=None, turn=0.0, tags=True):
    """Cloth-bound tome with a round spine, raised lettering and gilded bands."""
    with place(foot, rotation=rot("Z", turn)):
        cover = cover or choose(BOOKS)
        lip = min(0.007, w * 0.126)
        box((0.0, h * 0.5, 0.0), (w - 0.011, h - 0.019, d - 0.023), "F9E1B9", PAPER, 0.004, segments=1)
        for x in (-1.0, 1.0):
            box((x * (w - lip) * 0.5, h * 0.5, 0.0), (lip, h, d), cover, SATIN, 0.003, segments=1)
        box((0.0, h * 0.5, d * 0.439), (w, h, d * 0.142), cover, SATIN, 0.012, segments=1)
        for y in (h * 0.126, h * 0.852):
            box((0.0, y, d * 0.512), (w * 0.83, 0.011, 0.005), BUTTER, PLAIN, 0.002, segments=1)
        if tags:
            box((0.0, h * 0.617, d * 0.515), (w * 0.672, h * 0.212, 0.006), MILK, PAPER, 0.002, segments=1)
            for y in (h * 0.583, h * 0.633):
                box((0.0, y, d * 0.532), (w * 0.432, 0.007, 0.003), cover, PLAIN, 0.001, segments=1)
        else:
            button(0.0, h * 0.592, d * 0.513, w * 0.237, 0.008)


def stacked_book(at, w, h, d, cover=None, angle=0.0):
    with place(at, angle):
        cover = cover or choose(BOOKS)
        box((0.0, h * 0.5, 0.0), (w - 0.022, h - 0.012, d - 0.018), "F5E9D4", PAPER, 0.004, segments=1)
        for y in [0.004, h - 0.004]:
            box((0.0, y, 0.0), (w, 0.008, d), cover, SATIN, 0.003, segments=1)
        box((0.0, h * 0.5, d * 0.437), (w, h, d * 0.141), cover, SATIN, 0.011, segments=1)
        for x in [-0.397, 0.379]:
            box((x * w, h * 0.5, d * 0.51), (0.008, h * 0.873, 0.005), GOLD, PLAIN, 0.002, segments=1)


def sprout(at, scale=1.0, glaze=ACCENT):
    """A little rosette held in a stoneware planter."""
    with place(at, scale=scale):
        lathe(
            (0.0, 0.0, 0.0),
            [(0.0, 0.064), (0.009, 0.073), (0.079, 0.094), (0.099, 0.089), (0.106, 0.073), (0.082, 0.063)],
            WHITE,
            glaze,
            n=14,
        )
        hoop((0.0, 0.027, 0.0), 0.078, 0.006, MILK, n=16, sides=6, plane="y")
        rod((0.0, 0.076, 0.0), (0.0, 0.097, 0.0), 0.074, "674534", n=13)
        for i in range(19):
            a = i * 2.39996
            k = i / 19.0
            d = V((cos(a), 0, sin(a)))
            anchor = d * 0.012 + Y * (0.103 + 0.062 * k)
            tip = d * (0.105 - 0.084 * k) + Y * (0.146 + 0.113 * k)
            width = 0.032 - 0.012 * k
            across = d.cross(Y)
            mid = (anchor + tip) * 0.5 + Y * 0.011
            lift = Y * 0.018
            base = anchor - Y * 0.019
            points = [
                base,
                tip,
                mid + across * width,
                mid - across * width,
                mid + lift,
                mid - lift,
                mid.lerp(tip, 0.59) + across * width * 0.65,
                mid.lerp(tip, 0.59) - across * width * 0.65,
            ]
            faces = [
                [0, 2, 4],
                [0, 4, 3],
                [0, 3, 5],
                [0, 5, 2],
                [2, 6, 4],
                [4, 7, 3],
                [3, 7, 5],
                [5, 6, 2],
                [6, 1, 4],
                [4, 1, 7],
                [7, 1, 5],
                [5, 1, 6],
            ]
            c = choose(("659467", "5D9B72", "93C870", "7EAF6D", "9FC783"))
            solid(
                points,
                faces,
                [tint(c, e) for e in [0.671, 1.42, 0.91, 0.866, 1.09, 0.68, 1.04, 1.06]],
                LEAF,
                smooth=True,
            )
