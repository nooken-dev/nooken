"""Blender source for the Puffin Bay ticket cabinet.

Run Blender 5.2 with --background --factory-startup --disable-autoexec
--python-exit-code 1 --python game/features/archive/art/bake.py. Y up, Z forward.
Each rigid group is encoded in UV.y. The finished piece is one surface.
"""

import sys
from math import cos, pi, sin
from pathlib import Path

sys.dont_write_bytecode = True
output = Path(__file__).resolve().parents[1]
project = next(p for p in output.parents if (p / "scripts/scenery/craft.py").is_file())
sys.path[:0] = [str(project / "scripts/scenery"), str(project / "scripts/interiors")]

import craft
from craft import box, lathe, motion_group, path, place, prism, rot, solid, tint
from finish import (
    ACCENT, BARK_X, BARK_Y, BRASS, CREAM, HONEY_X, HONEY_Y, INK, OAK_X, OAK_Y,
    OAK_Z, PAINT, PAPER, PLAIN, TRIM, WHITE, bezel, gull,
)

FACE, BURNISH, LACQUER = 23, 25, 26
IVORY, CAROB = "FFF6DD", "723E38"
PAPERS = ("E98C69", "65BEB8", "EBAF48", "82AE84", "86A9D9", "DE7867")
TOP = 1.10


def button(x, y, z, r, thickness, tag, c=WHITE, n=12):
    # Three compact rings are sufficient for the tiny bevelled escutcheons.
    half = thickness * 0.5
    lathe((x, y, z), [(-half,r*0.92), (half*0.43,r), (half,r*0.80)], c,
          tag, n=n, rotate=rot("X",pi*0.5))


def outline(w, h, r, steps=4, span=1):
    """A rounded footprint with enough interpolants for the bowed cornice."""
    pts = []
    for k, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        x, y = (w * 0.5 - r) * sx, (h * 0.5 - r) * sy
        for i in range(steps + 1):
            a = (k + i / steps) * pi * 0.5
            pts.append((x + cos(a) * r, y + sin(a) * r))
        if k in (0, 2):
            for i in range(1, span):
                pts.append((x * (1.0 - 2.0 * i / span), sy * h * 0.5))
    return pts


def crown(y, thick, w, depth, b, material):
    pts = []
    for x, z in outline(w, depth, 0.109, 5, 7):
        if z < 0.0:
            z -= 0.024 * (1.0 - (x / 0.615) ** 2)
        pts.append((x, z))
    with place((0.0, y, -0.031), rotation=rot("X", -pi * 0.5)):
        prism(pts, 0.0, thick, WHITE, material, b, segments=2)


def turned_feet():
    for x in (-0.476, 0.476):
        for z in (0.212, -0.254):
            lathe(
                (x, 0.0, z),
                [(0.0, 0.056), (0.009, 0.066), (0.024, 0.071), (0.034, 0.067),
                 (0.043, 0.052), (0.071, 0.08), (0.091, 0.086), (0.115, 0.072)],
                WHITE, OAK_Y, 14,
            )
            lathe((x, 0.0, z), [(0.028, 0.061), (0.036, 0.071), (0.044, 0.067), (0.051, 0.06)],
                  WHITE, BRASS, 14)


def side(sign):
    # Vertical reeding on a raised panel, framed by painted corner staves.
    x = 0.53 * sign
    box((x, 0.597, -0.036), (0.067, 0.853, 0.596), WHITE, BARK_Y, 0.023)
    with place((x, 0.593, -0.04), turn=sign * pi * 0.5):
        box((0.0, 0.0, 0.032), (0.51, 0.786, 0.022), WHITE, TRIM, 0.009, segments=1)
        for i in range(-3, 4):
            box((i * 0.065, 0.0, 0.044), (0.064, 0.708, 0.016),
                tint(WHITE, 0.92 if i % 2 else 1.0), OAK_Y, 0.007, segments=1)
        bezel(0.0, 0.0, 0.056, 0.462, 0.716, 0.041, 0.012, HONEY_Y)
        # Scalloped brass drop-handle on two stepped rosettes.
        for u in (-0.123, 0.123):
            button(u, 0.127, 0.055, 0.042, 0.015, BURNISH, n=12)
            button(u, 0.127, 0.065, 0.029, 0.019, BRASS, n=11)
        path(
            [(-0.123, 0.127, 0.064), (-0.127, 0.079, 0.068), (-0.104, 0.033, 0.069),
             (-0.067, 0.016, 0.07), (0.067, 0.016, 0.07), (0.104, 0.033, 0.069),
             (0.127, 0.079, 0.068), (0.123, 0.127, 0.064)],
            0.013, WHITE, BRASS, n=7,
        )
    for z in (-0.292, 0.222):
        box((x, 0.597, z), (0.091, 0.854, 0.106), WHITE, PAINT, 0.037, segments=4)
        for y in (0.23, 0.962):
            box((x, y, z), (0.096, 0.022, 0.113), WHITE, BRASS, 0.01)
    box((x, 0.596, 0.27), (0.029, 0.636, 0.018), WHITE, TRIM, 0.009, segments=1)
    for y in (0.269, 0.921):
        button(x, y, 0.276, 0.013, 0.01, BRASS, n=9)


def chest():
    turned_feet()
    crown(0.119, 0.061, 1.184, 0.674, 0.018, OAK_X)
    crown(0.155, 0.04, 1.202, 0.674, 0.019, PAINT)
    crown(0.178, 0.025, 1.168, 0.655, 0.011, BURNISH)
    # The back and the actual partitions remain visible when a tray is out.
    box((0.0, 0.597, -0.308), (1.034, 0.834, 0.05), WHITE, BARK_X, 0.018)
    for j in range(-4, 5):
        box((j * 0.109, 0.61, -0.335), (0.107, 0.806, 0.02), WHITE, OAK_Y, 0.009, segments=1)
    for y in (0.237, 0.959):
        box((0.0, y, -0.345), (0.996, 0.057, 0.026), WHITE, PAINT, 0.012, segments=1)
    for sign in (-1, 1):
        side(sign)
    for y in (0.187, 0.456, 0.73, 1.003):
        box((0.0, y, -0.043), (1.008, 0.021, 0.553), WHITE, BARK_X, 0.008, segments=1)
    box((0.0, 0.595, -0.043), (0.021, 0.816, 0.565), WHITE, BARK_Y, 0.009, segments=1)
    # Rolled moulding, brass stripe and a polished inlaid writing surface.
    crown(1.019, 0.057, 1.189, 0.661, 0.022, PAINT)
    crown(1.044, 0.023, 1.199, 0.667, 0.01, BRASS)
    crown(1.067, 0.066, 1.23, 0.698, 0.023, HONEY_X)
    with place((0.0, TOP - 0.001, -0.022), rotation=rot("X", -pi * 0.5)):
        bezel(0.0, 0.0, 0.0, 1.137, 0.612, 0.078, 0.0031, OAK_X)
        bezel(0.0, 0.0, 0.0, 1.113, 0.588, 0.067, 0.0027, BRASS)


def front(w, h, z, thickness, edge, finish, tone=WHITE):
    """Routed drawer face, bent like the bow of a dinghy."""
    verts, faces = [], []
    for i, (t, rounding) in enumerate([
        (-1.0, 0.94), (-0.987, 0.34), (-0.95, 0.04), (-0.82, 0.0),
        (-0.55, 0.0), (-0.28, 0.0), (0.0, 0.0), (0.28, 0.0), (0.55, 0.0),
        (0.82, 0.0), (0.95, 0.04), (0.987, 0.34), (1.0, 0.94),
    ]):
        x = t * w * 0.5
        high = h * 0.5 - rounding * edge
        lip = z - 0.021 * (x / 0.234) ** 2 - rounding * edge
        back = z - thickness - 0.015 * (x / 0.234) ** 2 + rounding * edge * 0.32
        r = edge * (1.0 - 0.58 * rounding)
        for y, depth in [
            (-high + r, lip), (high - r, lip), (high - r * 0.29, lip - r * 0.29),
            (high, lip - r), (high, back + r * 0.5), (high - r * 0.5, back),
            (-high + r * 0.5, back), (-high, back + r * 0.5), (-high, lip - r),
            (-high + r * 0.29, lip - r * 0.29),
        ]:
            verts.append((x, y, depth))
        if i:
            offset = i * 10
            for k in range(10):
                j, l = offset + k, offset + (k + 1) % 10
                faces.append((j, l, l - 10, j - 10))
    faces.extend([list(range(10)), list(range(len(verts) - 10, len(verts)))])
    solid(verts, faces, tone, finish, smooth=True)


def label(index):
    # A coloured paper marker, a ruled entry and brass nails under the card rails.
    box((0.0, 0.042, 0.287), (0.264, 0.097, 0.018), WHITE, BURNISH, 0.008, segments=1)
    box((0.0, 0.044, 0.297), (0.239, 0.07, 0.009), IVORY, PAPER, 0.0)
    for sign in (-1.0, 1.0):
        box((0.0, 0.042 + sign * 0.039, 0.298), (0.272, 0.014, 0.016), WHITE, BRASS, 0.006, segments=1)
        button(sign * 0.137, 0.042, 0.288, 0.011, 0.015, BRASS, n=8)
    box((-0.089, 0.049, 0.302), (0.031, 0.048, 0.003), PAPERS[index-1], PAPER, 0.0)
    for y, w in ((0.054, 0.127), (0.03, 0.066 + 0.015 * (index % 3))):
        box((w * 0.5 - 0.052, y, 0.302), (w, 0.008, 0.002), CAROB, PAPER, 0.0)
    for x in (-0.104, 0.104):
        button(x, -0.037, 0.285, 0.028, 0.018, BURNISH, n=11)
        button(x, -0.037, 0.30, 0.019, 0.029, BRASS, n=10)


def pull():
    path(
        [(-0.104, -0.037, 0.302), (-0.104, -0.055, 0.322),
         (-0.097, -0.071, 0.344), (-0.081, -0.076, 0.359),
         (-0.066, -0.077, 0.362), (0.066, -0.077, 0.362),
         (0.081, -0.076, 0.359), (0.097, -0.071, 0.344), (0.104, -0.055, 0.322),
         (0.104, -0.037, 0.302)],
        0.012, WHITE, BRASS, n=9,
    )
    lathe(
        (0.0, -0.077, 0.361),
        [(-0.071,0.012), (-0.066,0.019), (-0.061,0.019), (-0.057,0.015),
         (-0.051,0.018), (0.051,0.018), (0.057,0.015), (0.061,0.019),
         (0.066,0.019), (0.071,0.012)],
        WHITE, BRASS, n=12, rotate=rot("Z", -pi*0.5),
    )


def tray():
    box((0.0, -0.103, -0.024), (0.437, 0.017, 0.503), WHITE, BARK_X, 0.)
    box((0.0, -0.019, -0.261), (0.436, 0.171, 0.027), WHITE, OAK_X, 0.)
    for side in (-1, 1):
        x = side * 0.209
        box((x, -0.024, -0.021), (0.023, 0.157, 0.493), WHITE, HONEY_Y, 0.006, segments=1)
        box((x + side * 0.009, -0.063, -0.025), (0.011, 0.027, 0.471), WHITE, OAK_Z, 0.)
        with place((side*0.219, 0.0, 0.182), side*pi/2):
            for i in range(3):
                y = 0.031 - i * 0.041
                prism([(-0.028,y+0.007),(0.011,y+0.012),(0.011,y-0.012),(-0.028,y-0.007)],
                      0.001, 0.004, WHITE, OAK_Z, 0.0)
    # Compact bundles of filed papers stand behind the loose index cards.
    for z, c in [(-0.139, "E8CCA0"), (-0.029, "EBD6B4")]:
        box((0.0, -0.014, z), (0.352, 0.154, 0.102), c, PAPER, 0.)


def folder(j, c):
    """One card with an integral tab, no texture atlas or extra draw."""
    x = (j % 3 - 1) * 0.112
    shape = [(-0.179, -0.078), (0.179, -0.078), (0.179, 0.065), (0.165, 0.076),
             (x + 0.053, 0.076), (x + 0.045, 0.095), (x + 0.039, 0.1),
             (x - 0.041, 0.1), (x - 0.05, 0.096), (x - 0.056, 0.076),
             (-0.168, 0.076), (-0.179, 0.067)]
    prism(shape, 0.0, 0.006, c, PAPER, 0.0)
    box((x, 0.089, 0.0035), (0.063, 0.009, 0.002), IVORY, PAPER, 0.0)


def ticket(index):
    # A lift-out certificate with a stamped port mark on the right.
    with place((0.0, 0.0, 0.172)):
        folder(index, PAPERS[index-1])
        box((0.0, -0.007, 0.004), (0.333, 0.138, 0.005), IVORY, PAPER, 0.)
        for i, width in enumerate([0.151, 0.106, 0.179, 0.143]):
            box((-0.14 + width * 0.5, 0.035 - 0.023 * i, 0.007), (width, 0.009, 0.002),
                CAROB if i == 0 else "C69E87", PAPER, 0.0)
        button(0.099, 0.011, 0.008, 0.042, 0.005, PLAIN, "EA7552", 13)
        gull((0.099, 0.01, 0.011), 0.067)


def drawer(index, x, y):
    with place((x, y, 0.0)):
        with motion_group(-index):
            tray()
            front(0.473, 0.25, 0.273, 0.062, 0.018, OAK_X)
            front(0.442, 0.215, 0.288, 0.038, 0.009, FACE, tint(WHITE, 0.94 + (index % 4) * 0.018))
            label(index)
            for i, depth in enumerate([-0.195, -0.079, 0.03, 0.077, 0.124]):
                with place((0.0, 0.004 * (i % 2), depth)):
                    folder(i + index + 2, PAPERS[(i + index) % 6])
        with motion_group(-10-index):
            ticket(index)
        with motion_group(-20-index):
            pull()


def hand_stamp():
    # A softly fluted wooden knob, narrow neck and metal ferrule, standing
    # on the ink pad. Surfaces stand above the desk rather than intersecting.
    with place((0.342, TOP, -0.047), -0.194):
        box((0.0, 0.014, 0.0), (0.31, 0.028, 0.233), WHITE, TRIM, 0.014, segments=3)
        box((0.0, 0.029, 0.0), (0.306, 0.014, 0.229), WHITE, BRASS, 0.007)
        box((0.0, 0.035, 0.0), (0.277, 0.009, 0.198), "673A4A", PLAIN, 0.004)
        box((0.0, 0.047, 0.0), (0.219, 0.027, 0.157), WHITE, BARK_X, 0.011)
        box((0.0, 0.064, 0.0), (0.231, 0.034, 0.168), WHITE, OAK_X, 0.014)
        lathe((0.0, 0.077, 0.0),
              [(0.0, 0.068), (0.009, 0.072), (0.019, 0.064), (0.028, 0.047),
               (0.043, 0.047), (0.053, 0.038)], WHITE, BRASS, n=18)
        lathe((0.0, 0.12, 0.0),
              [(0.0, 0.035), (0.024, 0.042), (0.041, 0.061),
               (0.056, 0.083), (0.072, 0.094), (0.094, 0.095),
               (0.109, 0.089), (0.123, 0.072), (0.133, 0.048),
               (0.139, 0.027), (0.14, 0.011)], WHITE, LACQUER, n=20)
        lathe((0.0, 0.192, 0.0), [(0.0, 0.093), (0.005, 0.097), (0.009, 0.095)],
              WHITE, BRASS, n=18)
        button(0.0, 0.221, 0.092, 0.011, 0.012, BRASS)
    # A sharpened hexahedral pencil. Soft metal ferrule and warm red eraser.
    with place((0.329, TOP + 0.014, 0.168), rotation=rot("Y", 0.164) @ rot("Z", pi*0.5)):
        lathe((0,0,0), [(-0.149,0.015), (0.14,0.015)], "F1B03E", PLAIN, 6, smooth=False)
        lathe((0,0,0), [(0.14,0.015), (0.176,0.005)], "FFD6A4", PLAIN, 6, smooth=False)
        lathe((0,0,0), [(0.175,0.005), (0.185,0.001)], WHITE, INK, 7)
        lathe((0,0,0), [(-0.17,0.014), (-0.166,0.016), (-0.142,0.016), (-0.139,0.014)],
              WHITE, BRASS, 10)
        lathe((0,0,0), [(-0.193,0.011), (-0.189,0.014), (-0.169,0.014)], "EF8476", PLAIN, 9)


def folio(height, turn, tag, tone, offset):
    with place((-0.214, TOP + height, -0.005), turn):
        box((0.0, 0.018, 0.0), (0.55, 0.03, 0.362), "F4DDAD", PAPER, 0.005)
        box((0.0, 0.017, 0.0), (0.539, 0.006, 0.364), "B17A58", PAPER, 0.002, segments=1)
        for y in (0.004, 0.036):
            box((0.0, y, 0.0), (0.575, 0.008, 0.392), tone, tag, 0.004, segments=1)
        box((-0.281, 0.02, 0.0), (0.029, 0.041, 0.392), tone, tag, 0.014)
        box((offset, 0.037, -0.208), (0.164, 0.009, 0.061), tone, tag, 0.005)
        box((offset, 0.042, -0.218), (0.115, 0.002, 0.019), IVORY, PAPER, 0.0)


def mail():
    folio(0.0, 0.11, ACCENT, WHITE, -0.164)
    folio(0.04, -0.143, PAINT, WHITE, 0.121)
    with place((-0.208, TOP + 0.08, 0.012), 0.028):
        box((0.0, 0.006, 0.0), (0.439, 0.013, 0.26), "FFF2CF", PAPER, 0.006)
        with place((0.0, 0.014, 0.0), rotation=rot("X", -pi*0.5)):
            # Fold creases and a raised flap held by a gull sealing stamp.
            for side in (-1,1):
                path([(0.213*side, -0.123, 0.0), (0.063*side, 0.014, 0.)],
                     0.003, "D8AD85", PAPER, n=5)
            flap = [(-0.217,0.128), (0.217,0.128), (0.217,0.115), (0.026,-0.022),
                    (0.,-0.032), (-0.028,-0.022), (-0.217,0.115)]
            prism(flap, 0.003, 0.005, "FFE3AC", PAPER, 0.001, segments=1)
            for s in [-1,1]:
                path([(s*0.21, 0.109, 0.006), (s*0.023,-0.019,0.006)],
                     0.003, "D8A477", PAPER, n=5)
            button(0.0,-0.008,0.012,0.057,0.014,PLAIN,"AB3D33",n=15)
            button(0.0,-0.008,0.021,0.046,0.009,PLAIN,"E45A40",n=16)
            gull((0.0,-0.007,0.027), 0.068, BRASS)


if __name__ == "__main__":
    craft.out = output
    craft.reset("Nautilus archive")
    chest()
    for row in range(3):
        for side in range(2):
            drawer(1 + 2 * row + side, 0.246 * (1 - 2 * side), 0.866 - 0.273 * row)
    mail()
    hand_stamp()
    craft.bake("cabinet", ao=12, radius=0.145, depth=0.43)

