"""Small-cupped wildflowers, clover, violet spires and a waterside lily."""

from math import cos, sin

from craft import (
    BLOOM,
    LEAF,
    STEM,
    T,
    V,
    Y,
    axis,
    choose,
    lathe,
    lerp,
    path,
    place,
    point_leaf,
    rand,
    solid,
    tint,
    yf,
)

GREENS = ["599331", "73B747", "B6D857", "92B543"]
LOTS = [
    (-0.231, -0.188),
    (0.21, 0.17),
    (0.26, -0.221),
    (-0.167, 0.219),
    (0.023, -0.029),
]


def lobe(a, length, width, lift, colour, flex=0.5, shape=BLOOM):
    side = V((-sin(a), 0, cos(a)))
    out = V((cos(a), 0, sin(a)))
    points = [
        out * length * x + side * width * y + Y * lift * z
        for x, y, z in (
            (0.04, 0.0, 0.0),
            (0.45, 0.74, 0.32),
            (0.83, 1.0, 0.77),
            (1.0, 0.37, 1.0),
            (1.0, -0.37, 1.0),
            (0.83, -1.0, 0.77),
            (0.45, -0.74, 0.32),
            (0.57, 0.0, 0.68),
            (0.57, 0.0, 0.17),
        )
    ]
    colours = [
        tint(colour, shade)
        for shade in [0.61, 0.89, 1.0, 1.09, 1.06, 0.94, 0.88, 1.2, 0.64]
    ]
    faces = []
    for i in range(7):
        j = (i + 1) % 7
        faces.extend([(7, i, j), (8, j, i)])
    solid(points, faces, colours, shape, smooth=True, motion=flex)


def leaves(origin, size, palette=GREENS, count=5):
    with place(origin, rand(0.0, T), size):
        for j in range(count):
            a = j * T / count
            bend = rand(0.58, 1.0)
            point_leaf(
                (0.0, 0.0, 0.0),
                (bend * cos(a), rand(0.37, 1.037), bend * sin(a)),
                rand(0.134, 0.263),
                choose(palette),
                LEAF,
                0.207,
                motion=0.127,
            )


def moss():
    for x, z in LOTS:
        leaves((x, 0.006, z), rand(0.059, 0.091), ["B9CE50", "8ABA4A", "B2C22F"], 6)
        for _ in range(2):
            a = rand(0.0, T)
            tip = V((x + 0.031 * cos(a), rand(0.043, 0.077), z + 0.031 * sin(a)))
            path([(x, 0.0, z), tip], 0.003, "6E8A30", STEM, n=3, motion=[0.0, 0.13])
            lathe(
                tip,
                [(0.0, 0.004), (0.009, 0.009), (0.017, 0.003)],
                "E2D665",
                BLOOM,
                n=5,
                motion=0.13,
            )


def clover():
    for x, z in LOTS:
        for _ in range(3):
            a = rand(0.0, T)
            tip = V((x + 0.067 * cos(a), rand(0.038, 0.076), z + 0.067 * sin(a)))
            path([(x, 0.0, z), tip], 0.003, "608E30", STEM, n=3, motion=[0.0, 0.216])
            shade = choose(["6EB73A", "A1C73E", "69AA53", "98DA60"])
            with place(tip, rand(0.0, T)):
                for k in range(3):
                    lobe(k * T / 3.0, 0.057, 0.032, 0.014, shade, 0.216, LEAF)


def blossom(top, normal, size, petals, width, lift, colour, heart, flex=0.5):
    with place(
        top, scale=size, rotation=axis((0.0, 0.0, 0.0), normal) @ yf(rand(0, T))
    ):
        for j in range(petals):
            lobe(j * T / petals, rand(0.918, 1.037), width, lift, colour, flex)
        lathe(
            (0.0, 0.0, 0.0),
            [(0.0, 0.22), (0.181, 0.343), (0.288, 0.194)],
            heart,
            BLOOM,
            n=7,
            motion=flex,
        )


def wildflowers(name):
    count, radius, width, lift, tones, heart = {
        "daisies": (8, 0.061, 0.204, 0.316, ["FFFFF8", "FFEDCF"], "F6AB2F"),
        "buttercups": (5, 0.058, 0.444, 0.53, ["FFDC41", "FFD052", "FFA833"], "FF8E22"),
        "poppies": (5, 0.074, 0.567, 0.491, ["F04536", "FF7151", "DC343B"], "482C41"),
    }[name]
    for i, (x, z) in enumerate(LOTS):
        leaves((x, 0.004, z), rand(0.078, 0.146), count=7)
        if i == 3:
            continue
        top = V((x + rand(-0.058, 0.039), rand(0.143, 0.233), z + rand(-0.041, 0.05)))
        normal = V((rand(-0.47, 0.47), 1.0, rand(-0.35, 0.43)))
        path([(x, 0.0, z), top], 0.0044, "6CA135", STEM, n=5, motion=[0.0, 0.5])
        blossom(
            top,
            normal,
            radius * rand(0.88, 1.25),
            count,
            width,
            lift,
            choose(tones),
            heart,
        )


def lavender():
    for i, (x, z) in enumerate(LOTS):
        leaves((x, 0.003, z), rand(0.117, 0.16), ["739D67", "4F915C", "92B693"], 9)
        for j in range(2):
            a = (j + 0.35) * T / 2.0 + 0.73 * i
            p = V((x + cos(a) * 0.042, rand(0.099, 0.176), z + sin(a) * 0.042))
            path(
                [(x, 0.0, z), p, p + Y * 0.082],
                0.004,
                "65924C",
                STEM,
                n=4,
                motion=[0.0, 0.45, 0.51],
            )
            for k in range(4):
                rad = 0.026 - 0.003 * k
                tone = lerp("7652C4", "D7B5FB", k / 4.0)
                lathe(
                    p + Y * k * 0.023,
                    [(0.0, rad * 0.554), (0.017, rad), (0.032, rad * 0.459)],
                    tone,
                    BLOOM,
                    n=5,
                    motion=0.45 + 0.02 * k,
                )


def lotus():
    for i, (x, z, r) in enumerate(
        [(-0.072, -0.063, 0.086), (0.089, -0.041, 0.057), (0.052, 0.064, 0.099)]
    ):
        with place((x, 0.015 + 0.002 * i, z), rand(0.0, T), r):
            # Lobed disc with an opening directly back to the midrib.
            vs = [(0.0, 0.012, 0.0), (0.0, -0.024, 0.0)]
            fs = []
            for k in range(13):
                a = T * (0.042 + 0.91 * k / 12.0)
                vs.extend(
                    [
                        (cos(a), rand(-0.002, 0.025), sin(a)),
                        (0.995 * cos(a), -0.056, 0.995 * sin(a)),
                    ]
                )
                if k:
                    s = 2 * k
                    fs.extend(
                        [(0, s, s + 2), (1, s + 3, s + 1), (s, s + 1, s + 3, s + 2)]
                    )
            fs.extend([(0, 1, 3, 2), (0, 1, 27, 26)])
            solid(vs, fs, choose(["5FAA44", "3C9445", "9DC74F"]), LEAF, smooth=True)
    blossom(V((0.051, 0.021, 0.076)), Y, 0.061, 8, 0.31, 0.739, "FFD1E5", "FFBE39", 0.0)
    blossom(V((0.051, 0.041, 0.076)), Y, 0.038, 5, 0.42, 0.876, "FF83AE", "FFD652", 0.0)
