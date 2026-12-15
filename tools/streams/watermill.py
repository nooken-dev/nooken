"""Smooth river gravel, rushes, stepping stones and modular timber decking."""

from math import cos, sin

from craft import (
    BRASS,
    LEAF,
    ROCK,
    STEM,
    STONE,
    WOOD_X,
    WOOD_Z,
    T,
    V,
    Y,
    box,
    choose,
    lathe,
    path,
    point_leaf,
    rand,
    solid,
    tint,
)

GRAVEL = ["9DA5A7", "798D99", "D9C39F", "B4B5A4", "B58963", "958778", "E8D4AD"]


def stone(x, z, rx, rz, height, colour, walkable=False):
    sides = 11 if walkable else 7
    base = V((x, 0.0, z))
    positions, colours, faces = [], [], []
    direction = rand(0.0, T)
    wobble = [rand(0.933, 1.055) for _ in range(sides)]
    drift = V((rand(-0.097, 0.11) * rx, 0.0, rand(-0.081, 0.078) * rz))
    rings = (
        [
            (0.966, 0.0, 0.38),
            (0.994, 0.49, 0.71),
            (0.877, 0.94, 1.13),
            (0.716, 1.0, 1.16),
        ]
        if walkable
        else [(0.96, 0.0, 0.38), (1.0, 0.52, 0.83), (0.607, 0.94, 1.13)]
    )
    for i, (r, h, shade) in enumerate(rings):
        for j in range(sides):
            theta = direction + j * T / sides
            radius = wobble[j] * r
            positions.append(
                base
                + h * drift
                + V((rx * radius * cos(theta), height * h, rz * radius * sin(theta)))
            )
            colours.append(tint(colour, shade * rand(0.94, 1.05)))
            if i:
                a = (i - 1) * sides + j
                b = (i - 1) * sides + (j + 1) % sides
                faces.append((a, b, b + sides, a + sides))
    faces.append(list(range(sides)))
    centre = len(positions)
    positions.append(base + drift + Y * height)
    colours.append(tint(colour, 1.18))
    for j in range(sides):
        faces.append((centre, centre - sides + j, centre - sides + (j + 1) % sides))
    solid(positions, faces, colours, STONE if walkable else ROCK, smooth=True)


def pebbles():
    # The cluster is rotated onto a bank by the renderer. Keep a dry side at +Z.
    for x, z, r in [
        (-0.214, 0.002, 0.051),
        (-0.085, -0.008, 0.092),
        (0.054, 0.017, 0.062),
        (0.237, -0.023, 0.042),
    ]:
        stone(x, z, r, 0.824 * r, 0.73 * r, choose(GRAVEL))
    for x in [-0.178, -0.146, 0.114, 0.152, 0.19]:
        r = rand(0.016, 0.029)
        stone(x, rand(-0.038, 0.031), r, 0.731 * r, rand(0.014, 0.026), choose(GRAVEL))


def rushes():
    for i in range(11):
        a = i * T / 11
        spread = rand(0.043, 0.118)
        start = V((rand(-0.013, 0.013), 0, rand(-0.011, 0.011)))
        tip = V((spread * cos(a), rand(0.09, 0.196), spread * sin(a)))
        point_leaf(
            start,
            tip,
            rand(0.009, 0.018),
            choose(["6C942B", "85B338", "B6CE4D"]),
            LEAF,
            0.115,
            motion=0.28,
        )
    for x, z, h in [(-0.011, 0.007, 0.189), (0.017, 0.021, 0.23)]:
        start = V((x, 0, z))
        tip = V((x * 1.704, h, z * 1.43))
        path(
            [start, tip, tip + Y * 0.048],
            0.0036,
            "A2AE4E",
            STEM,
            n=4,
            motion=[0.0, 0.46, 0.46],
        )
        lathe(
            tip,
            [(0.0, 0.006), (0.008, 0.012), (0.04, 0.01), (0.048, 0.005)],
            "925432",
            STEM,
            n=6,
            motion=0.46,
        )


def steps():
    stone(0.0, 0.0, 0.191, 0.193, 0.063, "B2BBB8", True)
    for i, (x, z) in enumerate(
        [(0.337, 0.0), (0.0, 0.337), (-0.337, 0.0), (0.0, -0.337)]
    ):
        stone(
            x, z, 0.133, 0.132, 0.052, ["8D9B9F", "A6A49B", "BDB2A2", "95A7AB"][i], True
        )
    for i in range(4):
        a = i * T / 4 + 0.78
        stone(0.277 * cos(a), 0.28 * sin(a), 0.048, 0.038, 0.034, choose(GRAVEL))


def deck():
    # A low, crossable sill fits a one-metre stroke. Continuous beams end right
    # at each cell boundary and a narrow expansion joint separates the boards.
    for side in [-1, 1]:
        box(
            (0.0, 0.019, side * 0.287),
            (1.0, 0.038, 0.074),
            "8F4D2D",
            WOOD_X,
            0.005,
            segments=1,
        )
    for i, stain in enumerate(["CE8948", "DB9B5A", "C98346", "DFA566", "D08A47"]):
        x = (i - 2) * 0.2
        box(
            (x, 0.053, 0.0),
            (0.196, 0.042, rand(0.773, 0.791)),
            stain,
            WOOD_Z,
            0.009,
            segments=2,
        )
        for side in [-1, 1]:
            z = side * 0.292
            # Domed bronze pegs with an inset dark socket.
            lathe((x, 0.072, z), [(0.0, 0.024), (0.003, 0.022)], "69402B", n=7)
            lathe(
                (x, 0.074, z),
                [(0.0, 0.014), (0.003, 0.015), (0.006, 0.009)],
                "DFA548",
                BRASS,
                n=7,
            )
    for side in [-1, 1]:
        box(
            (0.0, 0.056, side * 0.396),
            (1.0, 0.036, 0.021),
            "995529",
            WOOD_X,
            0.006,
            segments=1,
        )
        for end in [-1, 1]:
            x = end * 0.352
            box(
                (x, 0.051, side * 0.401),
                (0.056, 0.046, 0.022),
                "548486",
                BRASS,
                0.005,
                segments=1,
            )
