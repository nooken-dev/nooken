"""Puffin Bay miniatures. Millimetres, Y up, facing +Z.

The same two UV labels as the shorebird select paint and moving parts in
insects.gdshader. The pale undercoat takes the individual's shell colour.
"""

from math import cos, pi, sin

from craft import V, lathe, motion_group, orb, path, rot, solid, yf

PLAIN, SHELL, EYE, GLINT = range(4)
BODY, TRIPOD_A, TRIPOD_B, FEELER, WING, THIGH, LEAF, SHIN, FRONT = range(9)
SIDES = (-1, 1)
INK = "261c32"
CREAM = "fff0b8"
COAT = "fff8ed"


def eyes(x, y, z, radius, angle, rim=CREAM):
    """Raised eyelids and two fixed reflections, like the island residents."""
    for side in SIDES:
        turn = yf(angle * side) @ rot("X", -0.25)
        center = V((side * x, y, z))

        for offset, size, color, tag, n, m in [
            ((0, 0, -0.17), (1.22, 1.36, 0.85), rim, PLAIN, 16, 8),
            ((0, 0, 0.12), (1.0, 1.12, 0.80), INK, EYE, 16, 9),
            ((-0.28, 0.38, 0.83), (0.31, 0.34, 0.15), "fffef7", GLINT, 9, 5),
            ((0.34, -0.31, 0.84), (0.14, 0.14, 0.10), "ffcf8d", GLINT, 7, 4),
        ]:
            orb(center + turn @ (V(offset) * radius), V(size) * radius, color, tag, n, m, turn)


def feelers(points, width, bulb, tip):
    for side in SIDES:
        with motion_group(FEELER):
            arc = [(x * side, y, z) for x, y, z in points]
            path(arc, width, INK, n=6)
            orb(arc[-1], bulb, tip, n=8, m=5)


def legs(rows, color, width, walking=True):
    # Front and rear legs step together with the opposite middle leg.
    for index, (hip, knee, ankle) in enumerate(rows):
        for side in SIDES:
            tripod = TRIPOD_A if (side < 0) != (index == 1) else TRIPOD_B
            with motion_group(tripod if walking else FRONT):
                a, b, c = [V((x * side, y, z)) for x, y, z in (hip, knee, ankle)]
                toe = c + V((side * width * 0.7, 0, width * 1.4))
                path([a, b, c, toe], [width, width * 0.96, width * 0.64, width * 0.44], color, n=6)
                orb(c.lerp(toe, 0.56), (width, width * 0.76, width * 1.45), INK, n=7, m=4)


def ant():
    # A pear-shaped gaster, pinched waist and copper collar.
    lathe(
        (0, 33, 0),
        [
            (-80, 3),
            (-77, 13),
            (-69, 23),
            (-57, 29),
            (-44, 30),
            (-33, 26),
            (-25, 19),
            (-18, 10),
        ],
        "492335",
        n=14,
        rotate=rot("X", pi / 2),
    )
    lathe((0, 33, 0), [(-50, 30.3), (-44, 30.8), (-39, 29.0)], COAT, SHELL, 14, rot("X", pi / 2))
    orb((0, 30, -18), (12, 12, 15), "7b3240")
    orb((0, 31, 3), (20, 19, 23), COAT, SHELL, 12, 7, shade=0.25)
    orb((0, 35, 15), (20, 19, 7), "ffb43f")
    orb((0, 43, 44), (36, 32, 31), COAT, SHELL, 16, 10, shade=0.14, exponent=0.93)
    eyes(22, 49, 66, 10, 0.61, "ffcca0")
    for s in SIDES:
        orb((25 * s, 35, 66), (7, 4, 3), "ff8463", n=8, m=4, rotate=yf(0.68 * s))
    path([(-6, 39, 75), (-3, 37, 75), (0, 36, 75), (3, 37, 75), (6, 39, 75)], 1.6, INK, n=5)
    feelers([(11, 66, 50), (20, 89, 55), (26, 94, 67), (39, 90, 85)], [3.4, 3.1, 2.7, 2.3], 5.5, "492335")
    legs(
        [
            ((12, 30, 14), (33, 26, 27), (43, 3, 35)),
            ((12, 31, 3), (39, 29, 4), (52, 3, 1)),
            ((12, 29, -6), (37, 24, -20), (45, 3, -37)),
        ],
        "412134",
        4.7,
    )

    # Some foragers carry a folded leaf by its stem. Offset the blade to
    # one side so the face and the elbowed antennae stay visible.
    with motion_group(LEAF):
        a, b, c = V((0, 37, 76)), V((-32, 58, 90)), V((-97, 108, 83))
        path([a, b, c], [2.1, 2.2, 0.8], "98602d", n=5)
        edge = V((12, -11, 19))
        fold = V((3, 5, 3))
        vertices, faces, colors, vein = [], [], [], []
        for j, width in enumerate([0.07, 0.81, 1, 0.67, 0.04]):
            mid = b.lerp(c, j / 4)
            rib = mid + fold * width
            vertices.extend([mid - edge * width, rib, mid + edge * width, mid - fold * width])
            colors.extend(["208751", "cafa42", "88d72b", "128768"])
            vein.append(rib)
            if j:
                n = j * 4
                for i in range(4):
                    k = (i + 1) % 4
                    faces.append((n + i - 4, n + k - 4, n + k, n + i))
        faces.extend([(0, 1, 2, 3), (16, 17, 18, 19)])
        solid(vertices, faces, colors, smooth=True)
        path(vein, [1.9, 1.8, 1.5, 1.1, 0.5], "ffff8e", n=5)


def cricket():
    # Two folded leaf-like forewings over a long, tapering abdomen.
    lathe(
        (0, 47, 0),
        [
            (-118, 4),
            (-102, 18),
            (-76, 27),
            (-42, 34),
            (-11, 36),
            (21, 26),
        ],
        "164346",
        n=14,
        rotate=rot("X", pi / 2),
    )
    orb((0, 58, 14), (47, 42, 42), COAT, SHELL, 16, 9, shade=0.19)
    for s in SIDES:
        wing = yf(-0.085 * s) @ rot("X", -0.21)
        orb((15 * s, 64, -53), (24, 24, 73), COAT, SHELL, 12, 8, wing, shade=0.23)
        path(
            [(s * 7, 95, 1), (s * 12, 91, -32), (s * 15, 85, -68), (s * 18, 66, -106)],
            [4.5, 4.1, 3.2, 1.4],
            "ffdf65",
            n=6,
        )
        for i in range(3):
            orb(
                (s * 29, 84 - 3 * i, -23 - 16 * i),
                (5, 4, 9),
                "a8ec85",
                n=7,
                m=4,
                rotate=yf(-s * 0.49) @ rot("X", -0.24),
            )
        path([(s * 5, 49, -96), (s * 21, 45, -132)], [4.0, 1.0], "133641", n=6)
    # Bold saddle, face mask and a pair of long, swept feelers.
    orb((0, 65, 29), (48, 43, 21), "ffcb45", n=14, m=8)
    orb((0, 77, 61), (56, 52, 49), COAT, SHELL, 18, 11, shade=0.16)
    orb((0, 62, 85), (47, 31, 27), "ffe399", n=14, m=8)
    eyes(37, 89, 93, 16, 0.77)
    for s in SIDES:
        orb((32 * s, 66, 103), (11, 5.5, 4), "ff9666", n=9, m=5, rotate=yf(0.6 * s))
    path([(-9, 69, 111), (-5, 66, 112), (0, 65, 112), (5, 66, 112), (9, 69, 111)], 1.9, INK, n=5)
    feelers(
        [
            (17, 112, 78),
            (21, 130, 85),
            (25, 143, 94),
            (31, 155, 105),
            (38, 165, 116),
            (46, 171, 128),
            (54, 174, 140),
            (61, 174, 150),
            (68, 170, 159),
        ],
        [4.6, 4.3, 4, 3.7, 3.4, 3.1, 2.9, 2.5, 2.2],
        5.2,
        "ffa933",
    )
    legs(
        [
            ((23, 55, 44), (54, 36, 64), (60, 4, 80)),
            ((29, 51, 12), (58, 34, 17), (70, 4, 27)),
        ],
        "224444",
        6.5,
        walking=False,
    )
    # Fleshy striped thighs rise above the back. Narrow shins fold down
    # past the knees and kick out behind the body during a jump.
    for s in SIDES:
        with motion_group(THIGH):
            hip = V((s * 29, 49, -15))
            knee = V((s * 67, 113, -62))
            heel = V((s * 88, 7, -92))
            path([hip, hip.lerp(knee, 0.34), hip.lerp(knee, 0.65), knee], [14, 21, 18, 9], COAT, SHELL, 10)
            path([(s * 51, 54, -24), (s * 65, 71, -36), (s * 76, 99, -56)], [4.6, 4.7, 2.2], "ffe37e", n=6)
            orb(knee, 10, "ffac34", n=9, m=5)
        with motion_group(SHIN):
            path([knee, knee.lerp(heel, 0.64), heel], [8.5, 5.4, 4.4], "203741", n=8)
            orb((s * 87, 5, -78), (8, 5.5, 20), "233141", n=8, m=5)


def ladybird():
    # The spots follow the curved shell. The dark line down the back
    # separates the wing cases even from a high walking camera.
    orb((0, 28, -11), (60, 23, 65), "241d35", n=16, m=8)
    center = V((0, 37, -13))
    radius = 61
    dome = [(radius * sin(a), radius * cos(a)) for a in (-0.18, 0, 0.2, 0.4, 0.6, 0.8, 1, 1.2, 1.4, 1.56)]
    lathe(center, dome, COAT, SHELL, n=24)
    seam = [center + rot("X", 0.18 * i) @ V((0, radius, 0)) for i in range(-9, 6)]
    path(seam, 2.4, INK, n=6)
    for s in SIDES:
        for x, z, r in [(0.43, 0.45, 11), (0.76, -0.11, 13), (0.33, -0.60, 10)]:
            normal = V((s * x, (1 - x * x - z * z) ** 0.5, z))
            turn = V((0, 1, 0)).rotation_difference(normal).to_matrix()
            orb(center + normal * (radius - 1), (r, 3, r), INK, n=12, m=5, rotate=turn)
    orb((0, 38, 39), (48, 36, 33), "242039", n=16, m=8)
    for s in SIDES:
        orb((s * 32, 62, 35), (12, 6, 13), "fff3c7", n=10, m=6, rotate=rot("Z", -0.64 * s))
    eyes(25, 46, 64, 11, 0.58)
    path([(-6, 39, 72), (-3, 37, 72), (0, 36, 72), (3, 37, 72), (6, 39, 72)], 1.5, "ffad74", n=5)
    feelers([(13, 59, 54), (19, 74, 68), (31, 82, 74)], [3, 2.6, 2.3], 5, "ffb63a")
    legs(
        [
            ((20, 29, 32), (47, 22, 41), (51, 3, 52)),
            ((34, 23, 0), (63, 21, 5), (70, 3, 9)),
            ((31, 24, -32), (55, 19, -43), (60, 3, -51)),
        ],
        INK,
        4.8,
    )


def hoverfly():
    # Broad bands and a dark face make the hovering silhouette readable
    # against pale flowers. The wing rims stay opaque at a distance.
    orb((0, 0, -31), (26, 24, 37), "272035", n=14, m=9)
    for band in [[(-55, 20.5), (-49, 23.8), (-43, 25.5)], [(-32, 27), (-25, 26.7), (-19, 25.5)]]:
        lathe((0, 0, 0), [(z, r, r * 0.94) for z, r in band], COAT, SHELL, 14, rot("X", pi / 2))
    orb((0, 5, 3), (29, 28, 27), COAT, SHELL, 14, 8, shade=0.15)
    orb((0, 4, 33), (34, 29, 27), "34314a", n=14, m=8)
    eyes(23, 10, 46, 15, 0.78, "73dedd")
    feelers([(7, 26, 39), (15, 38, 51)], [2.6, 1.8], 3.6, INK)
    for s in SIDES:
        for i in range(3):
            path(
                [(s * 12, -8, 14 - 11 * i), (s * 22, -24, 14 - 15 * i), (s * 17, -35, 17 - 19 * i)],
                [3, 2.6, 1.7],
                INK,
                n=5,
            )
        with motion_group(WING):
            turn = yf(-1.14 * s)
            pivot = V((s * 14, 22, 7))
            mid = pivot + turn @ V((0, 0, -46))
            orb(mid, (25, 5, 48), "439db6", n=14, m=6, rotate=turn)
            orb(mid + V((0, 2, 0)), (21, 5, 44), "adf5ff", n=14, m=6, rotate=turn)
            orb(mid + turn @ V((s * 8, 6, -13)), (5, 2, 17), "fffffd", GLINT, 9, 5, turn)
            path([pivot, mid + V((0, 7, 0)), mid + turn @ V((-s * 10, 4, -27))], [2.4, 1.8, 0.5], "eaffff", n=5)


BUILDERS = {"ant": ant, "cricket": cricket, "ladybird": ladybird, "hoverfly": hoverfly}
