"""Hand-shaped shorebirds and meadow insects for Puffin Bay.

Run under Blender --background --factory-startup --disable-autoexec. Motion
groups in TEXCOORD_0.y let one indexed surface hold every moving part.
"""

import sys
from pathlib import Path

here = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path[:0] = [str(here), str(here.parent / "scenery")]

import craft
import insects
from craft import V, lathe, motion_group, orb, path, rod, rot, solid, tint, yf

craft.out = here.parents[1] / "game/world/ecology"
craft.out.mkdir(parents=True, exist_ok=True)

# UV.x pigment channels
PLAIN, MANTLE, FLIGHT, BREAST, EYES, FEET, GLINT, INK, CITRUS, SKY = range(10)
# UV.y deformation groups
TORSO, HEAD, BLINK, LEFT_WING, RIGHT_WING, LEFT_FOOT, RIGHT_FOOT, TAIL, BILL = range(9)


def sanderling():
    # Tail fan and a continuous, round cream breast. The legs stay put while
    # the body pivots down over its ankles for a rapid peck.
    with motion_group(TAIL):
        for i in range(-2, 3):
            turn = yf(i * 0.134) @ rot("X", 0.18)
            ctr = V((0, 0.195, -0.103)) + turn @ V((0, 0, -0.066))
            orb(ctr, (0.029, 0.014, 0.083 - abs(i) * 0.009), "fff2d5", n=8, m=5, rotate=turn)
            orb(ctr + V((0, 0.004, 0.007)), (0.029, 0.013, 0.079 - abs(i) * 0.009), "f9f6ea", FLIGHT, 8, 5, turn)
    with motion_group(TORSO):
        lathe(
            (0, 0, 0),
            [
                (0.072, 0.026, 0.053, 0, 0.013, 0.84),
                (0.079, 0.056, 0.095, 0, 0.005, 0.92),
                (0.094, 0.085, 0.129, 0, -0.009, 0.97),
                (0.125, 0.103, 0.153, 0, -0.018, 0.99),
                (0.164, 0.111, 0.177, 0, -0.027, 1.0),
                (0.205, 0.105, 0.154, 0, -0.014, 1.0),
                (0.236, 0.095, 0.119, 0, 0.003, 1.0),
                (0.252, 0.081, 0.093, 0, 0.017, 0.92),
                (0.27, 0.049, 0.053, 0, 0.029, 0.93),
            ],
            "ffefca",
            PLAIN,
            n=22,
        )
        orb((0, 0.197, -0.046), (0.101, 0.071, 0.149), "fff8f4", MANTLE, 16, 9, rotate=rot("X", -0.044), shade=0.071)
        orb((0, 0.189, 0.085), (0.104, 0.073, 0.072), "fff3e6", BREAST, 16, 8, shade=0.033)
        for side in (-1, 1):
            # Cream scalloped bib. Three little warm feather marks.
            for j in range(3):
                x = side * (0.019 + j * 0.021)
                z = 0.155 - j * 0.006
                orb(
                    (x, 0.162 + j * 0.005, z),
                    (0.008, 0.014, 0.0031),
                    "fff3db",
                    n=8,
                    m=5,
                    rotate=yf(side * 0.18 * j) @ rot("Z", 0.55 * side),
                )
    with motion_group(HEAD):
        orb((0, 0.281, 0.079), (0.105, 0.101, 0.106), "fff6e0", PLAIN, 20, 13, shade=0.049)
        orb((0, 0.308, 0.068), (0.107, 0.08, 0.109), "fff8e6", MANTLE, 20, 11, shade=0.049)
        # Raised feather tuft. Short outer feathers echo the folded primaries.
        for side, length in [(-1, 0.043), (1, 0.052)]:
            orb(
                (side * 0.014, 0.38, 0.031),
                (0.017, 0.012, length),
                "fff8e2",
                MANTLE,
                11,
                6,
                rotate=yf(-side * 0.35) @ rot("X", 0.36),
            )
        for side in (-1, 1):
            turn = yf(side * 0.838)
            # Dark eye stripe and a thin cream supercilium.
            orb(
                (side * 0.093, 0.293, 0.092),
                (0.019, 0.021, 0.072),
                "f0f1f6",
                FLIGHT,
                12,
                7,
                rotate=yf(-side * 0.235) @ rot("X", 0.034),
            )
            orb((side * 0.08, 0.304, 0.135), (0.044, 0.031, 0.015), "fff6df", PLAIN, 14, 7, rotate=turn)
            orb((side * 0.075, 0.268, 0.145), (0.023, 0.012, 0.008), "ffaf82", PLAIN, 10, 6, rotate=turn)
        # A gently tapered and curved bill, with a small lower mandible.
        path(
            [
                (0, 0.279, 0.169),
                (0, 0.273, 0.192),
                (0, 0.266, 0.217),
                (0, 0.258, 0.248),
                (0, 0.249, 0.278),
                (0, 0.245, 0.287),
            ],
            [0.019, 0.015, 0.0115, 0.009, 0.0064, 0.0025],
            ["ed873b", "754132", "49302f", "3f3137", "423439", "8c6850"],
            PLAIN,
            10,
        )
    with motion_group(BILL):
        rod((0, 0.26, 0.171), (0, 0.245, 0.281), 0.011, "844537", top=0.0031, n=9, rounding=0.002)
    with motion_group(BLINK):
        for side in (-1, 1):
            turn = yf(side * 0.838)
            eye = V((side * 0.08, 0.297, 0.149))
            orb(eye, (0.0224, 0.0245, 0.013), "673c2c", EYES, 14, 8, turn)
            orb(eye + turn @ V((0, 0.001, 0.004)), (0.0204, 0.0221, 0.013), "251d29", EYES, 14, 8, turn)
            orb(eye + turn @ V((-0.005, 0.009, 0.015)), (0.0063, 0.0069, 0.0032), "fffffb", GLINT, 9, 6, turn)
            orb(eye + turn @ V((0.007, -0.006, 0.014)), (0.0032, 0.0035, 0.0024), "ffdfa5", GLINT, 7, 5, turn)
    for side in (-1, 1):
        with motion_group(LEFT_WING if side < 0 else RIGHT_WING):
            # Feather layers unfold about the shoulder. The long axis of the
            # primaries becomes the span in flight.
            for i, tone in enumerate(["f7f5e4", "e6e7e7", "faf7f0", "ece9df", "fff6e9"]):
                p = (side * (0.086 + 0.006 * i), 0.214 - 0.015 * i, -0.102 + 0.0125 * i)
                turn = yf(side * 0.073) @ rot("X", 0.243 - 0.115 * i)
                orb(p, (0.015, 0.023, 0.133 - 0.009 * i), tone, FLIGHT, 10, 6, turn, shade=0.081)
                bar = V(p) + turn @ V((side * 0.007, 0.001, -0.068 + 0.0058 * i))
                orb(bar, (0.011, 0.019, 0.019), "ffebbf", PLAIN, 9, 5, turn)
            orb((side * 0.106, 0.182, -0.027), (0.025, 0.059, 0.115), "ffeedc", MANTLE, 14, 8, rot("X", 0.061))
            for i in range(3):
                orb(
                    (side * 0.127, 0.202 - 0.017 * i, -0.05 + 0.018 * i),
                    (0.005, 0.009, 0.017),
                    "fff3d1",
                    PLAIN,
                    8,
                    5,
                    rot("X", -0.225),
                )
        with motion_group(LEFT_FOOT if side < 0 else RIGHT_FOOT):
            hip = (side * 0.038, 0.11, 0.005)
            ankle = (side * 0.043, 0.052, -0.012)
            foot = V((side * 0.047, 0.009, 0.017))
            path([hip, ankle, foot], [0.0081, 0.0067, 0.0059], ["ba5d22", "e2731a", "fb8f22"], FEET, 8)
            orb(ankle, 0.0082, "e17825", FEET, 8, 5)
            for toe in (-1, 0, 1):
                end = foot + V((toe * 0.023, -0.004, 0.045 - 0.013 * abs(toe)))
                path([foot, foot.lerp(end, 0.64) + V((0, 0.001, 0)), end], [0.0063, 0.0054, 0.0029], "f88a21", FEET, 7)
            rod(foot, foot + V((0.0, -0.003, -0.023)), 0.005, "ce5c26", FEET, top=0.002, n=7)


def fan(side, contour, mid, color, tag, lift):
    # Slightly cupped, two-sided wing membrane with a shallow ridge.
    def curve(p, dy=0.0):
        x, z = p
        return side * x, lift + 0.38 * (x - 0.034) ** 2 - 0.032 * z + dy, z

    count = len(contour)
    underside = -0.00283 if tag in (CITRUS, SKY) else -0.00063
    points = [curve(p, d) for d in (underside, 0.00063) for p in contour]
    points.extend([curve(mid, underside - 0.00058), curve(mid, 0.0023)])
    faces = []
    for i in range(count):
        j = (i + 1) % count
        faces.extend([(i, j, j + count, i + count), (i, j, 2 * count), (i + count, j + count, 2 * count + 1)])
    shell = [tint(color, 0.88 + 0.143 * p[0] / 0.107) for p in contour]
    solid(
        points,
        faces,
        [tint(c, 0.834) for c in shell] + shell + [tint(color, 0.76), tint(color, 1.17)],
        tag,
        smooth=True,
    )


def fritillary():
    for side in (-1, 1):
        with motion_group(LEFT_WING if side < 0 else RIGHT_WING):
            for contour, middle, height, pigment in [
                (
                    [
                        (0.003, 0.004),
                        (0.021, 0.031),
                        (0.053, 0.061),
                        (0.075, 0.072),
                        (0.091, 0.073),
                        (0.1, 0.068),
                        (0.101, 0.06),
                        (0.095, 0.048),
                        (0.091, 0.039),
                        (0.092, 0.029),
                        (0.085, 0.019),
                        (0.079, 0.008),
                        (0.064, -0.003),
                        (0.036, -0.009),
                        (0.011, -0.008),
                    ],
                    (0.052, 0.028),
                    0.002,
                    CITRUS,
                ),
                (
                    [
                        (0.004, 0.0),
                        (0.036, 0.012),
                        (0.06, 0.005),
                        (0.078, -0.008),
                        (0.077, -0.019),
                        (0.069, -0.026),
                        (0.072, -0.034),
                        (0.063, -0.041),
                        (0.06, -0.048),
                        (0.052, -0.046),
                        (0.047, -0.053),
                        (0.041, -0.071),
                        (0.036, -0.074),
                        (0.034, -0.056),
                        (0.023, -0.054),
                        (0.013, -0.041),
                        (0.008, -0.017),
                    ],
                    (0.036, -0.019),
                    -0.0021,
                    SKY,
                ),
            ]:
                fan(side, contour, middle, "31273c", INK, height)
                center = V(middle)
                inner = [tuple(center.lerp(V(p), 0.762 if i > 3 else 0.826)) for i, p in enumerate(contour)]
                fan(side, inner, middle, "fff2df", pigment, height + 0.00122)
                for i in [3, 5, 7, 9, 11] if pigment == CITRUS else [3, 5, 7, 9]:
                    u, v = center.lerp(V(contour[i]), 0.864)
                    orb(
                        (side * u, height + 0.00226 + 0.38 * (u - 0.034) ** 2 - 0.032 * v, v),
                        (0.0031, 0.001, 0.00206),
                        "fff8e5",
                        GLINT,
                        7,
                        4,
                    )
            for x, z in [(0.081, 0.054), (0.069, 0.031), (0.06, 0.012)]:
                path(
                    [(side * 0.008, 0.0044, 0.003), (side * x * 0.67, 0.005, z * 0.81), (side * x, 0.006, z)],
                    [0.0014, 0.0009, 0.00051],
                    "4d2726",
                    INK,
                    5,
                )
            orb((side * 0.043, 0.002, -0.033), (0.011, 0.0014, 0.0094), "28233c", INK, 10, 5)
            orb((side * 0.043, 0.003, -0.033), (0.0061, 0.001, 0.0054), "ffebb2", GLINT, 8, 5)
    orb((0, 0, -0.003), (0.0056, 0.0057, 0.035), "392532", INK, 10, 7)
    orb((0, 0.001, 0.021), 0.0067, "292037", INK, 9, 5)
    for side in (-1, 1):
        path(
            [(side * 0.002, 0.004, 0.021), (side * 0.004, 0.007, 0.031), (side * 0.014, 0.011, 0.044)],
            [0.0013, 0.00087, 0.00068],
            "2f2336",
            INK,
            5,
        )
        orb((side * 0.014, 0.011, 0.044), 0.00143, "f8c572", PLAIN, 6, 4)


if __name__ == "__main__":
    builders = {"sanderling": sanderling, "fritillary": fritillary, **insects.BUILDERS}
    selected = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    for name in selected or builders:
        craft.reset(name)
        if name in insects.BUILDERS:
            with craft.place((0, 0, 0), scale=0.001):
                builders[name]()
            craft.bake(name, 12, 0.019, 0.42)
        else:
            builders[name]()
            craft.bake(name, 10, 0.047, 0.317)
