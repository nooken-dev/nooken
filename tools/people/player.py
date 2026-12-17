"""Kitt, Puffin Bay's courier."""

import math
from itertools import pairwise
from math import cos, exp, pi, sin

from mesh import (
    TAU,
    V,
    circle,
    clamp,
    curve,
    line,
    loft,
    orb,
    part,
    reset,
    spow,
    strand,
    surface,
    vertex,
)

HEAD = 1.203
C = (0, HEAD, 0)
R = (0.368, 0.333, 0.351)
SIDES = ((-1, "L"), (1, "R"))


def panel(points, dye, depth=0.009, normal=(0, 0, 1)):
    """A folded or cut piece with a small rolled edge. Points trace its front face."""
    points = [V(p) for p in points]
    center = sum(points, V((0, 0, 0))) / len(points)
    front = V(normal).normalized()
    if (points[0] - center).cross(points[1] - center).dot(front) < 0:
        points.reverse()
    rings = []
    for scale, offset in [(0.92, -1), (1, -0.8), (1, -0.3), (0.96, -0.03), (0.82, 0)]:
        ring = []
        for i, p in enumerate(points):
            pos = center.lerp(p, scale) + front * (offset * depth)
            ring.append(vertex(pos, dye, 1.0 + 0.12 * offset, (i / len(points), 1 + offset)))
        rings.append(ring)
    surface(rings)


def legs(socks="butter", shoe="lapis", shorts="jeans", cuff="denim", fur="skin"):
    for s, k in SIDES:
        x = s * 0.098
        part("Thigh" + k, (x, 0.437, 0), "Root")
        loft(
            [
                (0.281, 0.068, 0.079, x, 0.006),
                (0.289, 0.081, 0.083, x, 0.004),
                (0.327, 0.089, 0.093, x),
                (0.417, 0.092, 0.104, x),
                (0.461, 0.085, 0.089, x),
                (0.478, 0.071, 0.081, x),
            ],
            shorts,
            18,
            2,
            ex=0.835,
        )
        loft(
            [
                (0.279, 0.071, 0.075, x, 0.006),
                (0.285, 0.083, 0.084, x, 0.006),
                (0.314, 0.084, 0.089, x, 0.004),
                (0.321, 0.081, 0.09, x, 0.004),
            ],
            cuff,
            18,
            2,
            ex=0.81,
        )
        orb((x, 0.272, 0.003), (0.069, 0.066, 0.068), fur, 14, 8)
        part("Calf" + k, (x, 0.260, 0.006), "Thigh" + k)
        orb((x, 0.229, 0), (0.067, 0.102, 0.067), fur, 14, 9)
        loft(
            [
                (0.081, 0.056, 0.057, x),
                (0.129, 0.061, 0.062, x),
                (0.201, 0.065, 0.068, x, 0.002),
                (0.211, 0.064, 0.067, x, 0.002),
            ],
            socks,
            16,
            2,
        )
        loft(
            [
                (0.196, 0.064, 0.067, x, 0.002),
                (0.201, 0.071, 0.073, x, 0.002),
                (0.22, 0.071, 0.074, x, 0.004),
                (0.225, 0.067, 0.07, x, 0.004),
            ],
            "butter",
            16,
            2,
        )
        circle((x, 0.211, 0.004), (0.071, 0.074), 0.005, "mint", n=16, plane="xz")
        part("Foot" + k, (x, 0.104, 0), "Calf" + k)
        # The gait samples the welt for ground contact. Build up from
        # those same sole profiles to a high, padded ankle and heel guard.
        loft(
            [
                (0.0, 0.078, 0.106, x, 0.026),
                (0.008, 0.087, 0.118, x, 0.028),
                (0.03, 0.087, 0.119, x, 0.028),
                (0.042, 0.083, 0.115, x, 0.025),
            ],
            "heel",
            18,
            2,
            ex=0.733,
        )
        loft(
            [
                (0.021, 0.086, 0.116, x, 0.028),
                (0.028, 0.09, 0.124, x, 0.028),
                (0.052, 0.091, 0.121, x, 0.025),
                (0.061, 0.086, 0.118, x, 0.024),
            ],
            "butter",
            18,
            2,
            ex=0.74,
        )
        loft(
            [
                (0.049, 0.087, 0.114, x, 0.024),
                (0.078, 0.09, 0.118, x, 0.025),
                (0.113, 0.086, 0.104, x, 0.015),
                (0.144, 0.079, 0.085, x, 0.002),
                (0.173, 0.077, 0.078, x),
            ],
            shoe,
            18,
            2,
            ex=0.77,
        )
        loft(
            [
                (0.155, 0.078, 0.081, x),
                (0.162, 0.085, 0.088, x),
                (0.18, 0.085, 0.086, x),
                (0.19, 0.079, 0.081, x),
            ],
            "apricot",
            16,
            2,
            ex=0.86,
        )
        orb((x, 0.082, 0.104), (0.083, 0.035, 0.05), "butter", 16, 8, e=0.73, rot=(0.18, 0, 0))
        orb((x, 0.094, -0.065), (0.079, 0.05, 0.034), "apricot", 14, 8, e=0.63, rot=(-0.15, 0, 0))
        orb((x, 0.159, -0.084), (0.015, 0.041, 0.01), "gold", 10, 7, e=0.51)
        orb((x, 0.143, 0.079), (0.044, 0.051, 0.023), "rust", 12, 8, e=0.58, rot=(0.51, 0, 0))
        for i in range(2):
            line(
                [
                    (
                        x + a,
                        0.13 + 0.024 * i - 0.004 * abs(a / 0.04),
                        0.128 - 0.014 * i - 0.02 * (a / 0.04) ** 2,
                    )
                    for a in [-0.046, 0, 0.046]
                ],
                0.008,
                "butter",
                n=7,
                sub=2,
            )
        orb((x + s * 0.085, 0.114, 0.009), (0.009, 0.022, 0.022), "gold", 10, 7)


def arms(coat="sea", rim="mint", hand="skin", fingertip="peach", paws=False):
    for s, k in SIDES:
        x = s * 0.215
        part("Arm" + k, (x, 0.71, 0), "Body")
        orb(
            (x, 0.653, 0),
            (0.093, 0.126, 0.101),
            coat,
            16,
            11,
            e=0.79,
            ink=None if paws else lambda p, a, t: 0.66,
        )
        loft(
            [
                (0.536, 0.076, 0.083, x),
                (0.547, 0.09, 0.099, x),
                (0.582, 0.097, 0.104, x),
                (0.593, 0.096, 0.103, x),
            ],
            rim,
            16,
            2,
        )
        loft(
            [(0.589, 0.095, 0.104, x), (0.595, 0.095, 0.104, x), (0.609, 0.094, 0.104, x)], "butter", 16
        )
        part("Forearm" + k, (x, 0.547, 0.005), "Arm" + k)
        orb((x, 0.503, 0), (0.065, 0.114, 0.068), hand, 16, 10)
        if s < 0 and not paws:
            loft(
                [
                    (0.432, 0.067, 0.069, x),
                    (0.44, 0.071, 0.073, x),
                    (0.466, 0.071, 0.072, x),
                    (0.471, 0.067, 0.069, x),
                ],
                "lapis",
                16,
            )
            orb((x - 0.067, 0.453, 0), (0.014, 0.027, 0.028), "gold", 14, 8)
            orb((x - 0.076, 0.453, 0), (0.012, 0.021, 0.022), "navy", 14, 8)
        part("Hand" + k, (x, 0.43, 0), "Forearm" + k)
        orb((x, 0.394, 0.004), (0.067, 0.075, 0.076), fingertip if paws else hand, 18, 12, e=0.89)
        orb(
            (x - s * 0.025, 0.409, 0.059), (0.036, 0.043, 0.036), hand, 12, 8, rot=(-0.385, 0, -s * 0.25)
        )


def jacket():
    part("Body", (0, 0.437, 0), "Root")
    orb((0, 0.447, 0), (0.187, 0.112, 0.134), "jeans", 18, 10, e=0.78)
    orb((0, 0.79, 0), (0.096, 0.119, 0.095), "skin", 16, 9)

    def vents(p, a, v):
        lift = 0.042 * abs(sin(a)) ** 12 + 0.023 * max(0, cos(a)) ** 18
        return (p[0], p[1] + lift * (1 - v) ** 4, p[2]), 0.57 + 0.14 * v

    loft(
        [
            (0.427, 0.191, 0.154),
            (0.434, 0.211, 0.17),
            (0.469, 0.21, 0.164),
            (0.576, 0.192, 0.15),
            (0.684, 0.209, 0.164),
            (0.749, 0.211, 0.146),
            (0.781, 0.163, 0.119),
            (0.801, 0.069, 0.08),
        ],
        "sea",
        n=28,
        sub=2,
        ex=0.86,
        warp=vents,
    )
    loft(
        [(0.421, 0.185, 0.151), (0.429, 0.211, 0.17), (0.449, 0.212, 0.169), (0.455, 0.207, 0.164)],
        "lapis",
        n=28,
        sub=2,
        ex=0.86,
        warp=lambda p, a, v: (vents(p, a, 0.12 * v)[0], 1),
    )
    # Raised lapels and a contrasting centre placket.
    for s, _ in SIDES:
        panel(
            [
                (s * 0.069, 0.79, 0.139),
                (s * 0.157, 0.747, 0.123),
                (s * 0.117, 0.69, 0.154),
                (s * 0.141, 0.675, 0.138),
                (s * 0.018, 0.578, 0.167),
            ],
            "lapis",
            0.022,
        )
    panel(
        [(-0.039, 0.693, 0.168), (0.039, 0.693, 0.168), (0.023, 0.45, 0.174), (-0.023, 0.45, 0.174)],
        "lapis",
        0.023,
    )
    for y in (0.481, 0.536):
        orb((0, y, 0.174), (0.014, 0.014, 0.008), "gold", 10, 6)
    # The sling returns around the far hip, under the right arm.
    strap = [
        (-0.122, 0.627, -0.183),
        (-0.154, 0.737, -0.117),
        (-0.151, 0.786, -0.033),
        (-0.145, 0.778, 0.089),
        (-0.106, 0.712, 0.158),
        (-0.026, 0.64, 0.177),
        (0.072, 0.569, 0.163),
        (0.164, 0.52, 0.115),
        (0.201, 0.514, 0.031),
        (0.188, 0.511, -0.077),
        (0.153, 0.521, -0.172),
    ]
    for width, depth, dye in [(0.033, 0.014, "leather"), (0.024, 0.017, "saddle")]:
        strand([(*p, width, depth) for p in strap], dye, n=10, sub=3, center=(0, 0.627, 0), fade=0.14)
    for w, z, dye in [(0.033, 0.178, "gold"), (0.021, 0.184, "leather")]:
        orb((0.053, 0.582, z), (w, w + 0.006, 0.01), dye, 12, 7, e=0.36, rot=(-0.18, 0.29, -0.603))


def scarf():
    # A folded triangular kerchief. Two edges cross at the shoulder,
    # with the forked ends streaming out on the far side of the bag.
    orb((0, 0.791, -0.012), (0.176, 0.062, 0.164), "citrus", 24, 10, e=0.84)
    strand(
        [
            (-0.145, 0.824, 0.036, 0.031, 0.021),
            (-0.092, 0.791, 0.162, 0.047, 0.033),
            (0.004, 0.758, 0.18, 0.042, 0.03),
            (0.119, 0.779, 0.135, 0.029, 0.025),
            (0.156, 0.796, 0.018, 0.015, 0.009),
        ],
        "lemon",
        n=10,
        sub=3,
        center=(0, 0.78, 0),
    )
    panel(
        [(-0.126, 0.767, 0.183), (0.109, 0.787, 0.141), (0.072, 0.706, 0.187), (-0.019, 0.632, 0.22)],
        "citrus",
        0.025,
    )
    panel(
        [(-0.017, 0.634, 0.221), (0.066, 0.744, 0.197), (0.137, 0.785, 0.134), (0.092, 0.709, 0.191)],
        "gold",
        0.018,
    )
    orb((-0.148, 0.789, -0.069), (0.067, 0.057, 0.063), "gold", 14, 8, e=0.7, rot=(0.16, 0, -0.42))
    for end, dye in [
        (
            [
                (-0.188, 0.784, -0.139, 0.036, 0.021),
                (-0.249, 0.773, -0.166, 0.06, 0.018),
                (-0.294, 0.808, -0.183, 0.045, 0.014),
                (-0.335, 0.873, -0.151, 0.003, 0.003),
            ],
            "citrus",
        ),
        (
            [
                (-0.197, 0.765, -0.142, 0.027, 0.018),
                (-0.228, 0.716, -0.169, 0.046, 0.015),
                (-0.288, 0.697, -0.159, 0.036, 0.012),
                (-0.335, 0.733, -0.135, 0.002, 0.002),
            ],
            "gold",
        ),
    ]:
        strand([(-0.143, 0.793, -0.059, 0.024, 0.018)] + end, dye, n=10, sub=3, start=0.76, tip=1.1)


def satchel():
    bag = part("Bag", (0, 0.723, -0.142), "Body")
    # Build on the sling's axis before canting the bag toward the hip.
    orb((0, 0, -0.197), (0.19, 0.119, 0.074), "leather", 20, 12, e=0.38)
    orb((0, 0, -0.221), (0.182, 0.113, 0.056), "saddle", 20, 12, e=0.37)
    for s, _ in SIDES:
        orb((s * 0.168, 0.051, -0.193), (0.03, 0.053, 0.056), "leather", 12, 8, e=0.55)
        orb((s * 0.188, 0.055, -0.205), (0.017, 0.017, 0.018), "gold", 12, 7)
    # A full-width cream envelope, with the corner seams beneath the flap
    # and a dimensional wax seal catching the light from the island camera.
    orb((0, 0.005, -0.268), (0.153, 0.089, 0.018), "butter", 24, 12, e=0.27)
    back = (0, 0, -1)
    for s in [-1, 1]:
        line([(s * 0.142, -0.074, -0.285), (s * 0.042, -0.001, -0.286)], 0.0045, "oat", 7, out=back)
    flap = [(-0.149, 0.068), (-0.14, 0.089), (0.14, 0.089), (0.149, 0.068), (0, -0.028)]
    for offset, z, dye in [(-0.009, -0.289, "oat"), (0, -0.294, "vanilla")]:
        panel([(x, y + offset, z) for x, y in flap], dye, 0.011, back)
    orb((0, -0.013, -0.299), (0.039, 0.039, 0.012), "melon", 18, 9, e=0.77)
    orb((0, -0.013, -0.307), (0.028, 0.028, 0.006), "rust", 16, 8)
    panel(
        [(0, 0.008, -0.315), (0.016, -0.01, -0.315), (0, -0.035, -0.315), (-0.016, -0.01, -0.315)],
        "gold",
        normal=back,
    )
    angle = -0.129
    for v in bag.verts:
        v.x, v.z = (
            0.036 + cos(angle) * v.x - sin(angle) * v.z,
            0.567 + sin(angle) * v.x + cos(angle) * v.z,
        )
        v.y -= 0.11 * (v.z - 0.567)


def outfit():
    jacket()
    scarf()
    arms()
    satchel()


def phone():
    part("Phone", (0, 0, 0), "Root")
    orb((0, 0, 0), (0.073, 0.121, 0.014), "mint", 22, 14, e=0.243)
    orb((0, 0, -0.007), (0.068, 0.117, 0.011), "navy", 22, 14, e=0.258)
    orb((0, 0, -0.016), (0.062, 0.107, 0.004), "teal", 18, 10, e=0.25)
    orb((0, 0.101, -0.018), (0.025, 0.006, 0.003), "navy", 12, 7, e=0.69)
    for j, co in enumerate(["apricot", "butter", "lemon", "violet", "rose", "leaf"]):
        orb(
            ((j % 3 - 1) * 0.039, 0.058 - 0.04 * (j // 3), -0.021),
            (0.015, 0.015, 0.002),
            co,
            8,
            6,
            e=0.44,
        )
    for i in [-1, 1]:
        orb((i * 0.043, 0.091, 0.013), (0.018, 0.018, 0.005), "lapis" if i < 0 else "sugar", 12, 7)
    orb((-0.043, 0.091, 0.018), (0.009, 0.009, 0.004), "ink", 10, 6)
    orb((0, 0, 0.012), (0.028, 0.026, 0.006), "butter", 16, 9)


def cheek_scale(y):
    # A full cheek giving way to a short, tapered jaw.
    return 0.992 + 0.049 * exp(-(((y + 0.092) / 0.092) ** 2)) - 0.125 * clamp((-y - 0.135) / 0.186)


def face_z(x, y):
    return R[2] * max(
        0.001,
        1
        - (abs(x) / (R[0] * cheek_scale(y - HEAD))) ** (2 / 0.912)
        - (abs(y - HEAD) / R[1]) ** (2 / 0.912),
    ) ** (0.912 * 0.5)


def face():
    # Lay the blush and freckles against the changing slope of the cheek.
    def spot(cx, cy, width, height, z, dye):
        def fit_cheek(p, a, t):
            return p.x, p.y, p.z + face_z(cx + p.x, cy + p.y)

        orb((cx, cy, z), (width, height, 0.002), dye, 16 if width > 0.02 else 9, 6, shape=fit_cheek)

    part("Head", (0, 0.861, 0.01), "Body")
    orb(
        C,
        R,
        "skin",
        n=48,
        m=30,
        e=0.912,
        shape=lambda p, a, t: (p.x * cheek_scale(p.y), p.y, p.z),
        light=0.172,
    )
    for s, _ in SIDES:
        orb((s * 0.346, 1.116, 0.018), (0.075, 0.081, 0.058), "skin", 16, 11, rot=(0, 0, -s * 0.28))
        orb(
            (s * 0.373, 1.118, 0.059),
            (0.037, 0.046, 0.017),
            "skinred",
            14,
            9,
            rot=(0, 0.39 * s, -s * 0.24),
        )
        orb((s * 0.363, 1.098, 0.069), (0.025, 0.026, 0.019), "peach", 12, 7)
        if s > 0:
            orb((s * 0.38, 1.058, 0.057), (0.022, 0.022, 0.017), "gold", 14, 9)
        spot(s * 0.234, 1.092, 0.064, 0.035, 0.001, "peach")
        spot(s * 0.236, 1.092, 0.058, 0.029, 0.003, "rouge")
        for x, y, r in [(0.203, 1.1, 0.009), (0.23, 1.116, 0.011), (0.26, 1.101, 0.009)]:
            spot(s * x, y, r, r, 0.006, "chocolate")
    # A button nose, upturned grin and a separate open smile.
    orb((0, 1.11, 0.34), (0.033, 0.022, 0.022), "skinred", 16, 9, e=0.85)
    orb((-0.003, 1.118, 0.349), (0.023, 0.014, 0.013), "peach", 12, 8)
    orb((-0.012, 1.123, 0.36), (0.007, 0.004, 0.002), "biscuit", 8, 5)
    part("Smile", (0, 1.043, 0.318), "Head")
    grin = [
        (-0.067, 1.063),
        (-0.045, 1.048),
        (-0.01, 1.039),
        (0.026, 1.044),
        (0.057, 1.061),
        (0.07, 1.076),
    ]
    pts = [(x, y, face_z(x, y) + 0.006) for x, y in grin]
    line(pts, [0.006, 0.008, 0.009, 0.009, 0.009, 0.006], "chocolate", 8, 3)
    for p in (pts[0], pts[-1]):
        orb(p, (0.005, 0.005, 0.005), "chocolate", 7, 5)
    part("Joy", (0, 1.044, 0.316), "Head")
    orb(
        (0, 1.043, 0.316),
        (0.069, 0.041, 0.014),
        "chocolate",
        18,
        10,
        e=0.86,
        rot=(0.34, 0, 0.067),
        shape=lambda p, a, t: (p.x * (1 + p.y * 7), p.y, p.z),
    )
    orb((0, 1.03, 0.326), (0.043, 0.019, 0.009), "tongue", 14, 8, rot=(0.34, 0, 0.067))
    for s, k in SIDES:
        x = s * 0.135
        y = 1.181
        z = face_z(x, y)
        rot = (0.02, s * 0.315, -0.051 * s)
        # The animation pivots stay fixed when the cheek profile changes.
        pivot = (x, y, 0.33402074)
        part("Eye" + k, pivot, "Head")
        # Dark limbal ring and amber underlight with two travelling catchlights.
        orb((x, y, z - 0.008), (0.068, 0.081, 0.022), "sugar", 22, 12, e=0.88, rot=rot)
        orb((x, y + 0.007, z + 0.003), (0.06, 0.077, 0.02), "ink", 24, 14, e=0.89, rot=rot)
        orb(
            (x, y + 0.003, z + 0.013),
            (0.053, 0.068, 0.016),
            "cocoa",
            20,
            15,
            e=0.9,
            rot=rot,
            ink=lambda p, a, t: 0.32 + 0.86 * clamp((-sin(t) - 0.22) * 1.86),
            light=0,
        )
        orb((x, y + 0.02, z + 0.022), (0.046, 0.054, 0.014), "ink", 18, 12, rot=rot)
        orb(
            (x - 0.016, y + 0.043, z + 0.035 + s * 0.005), (0.019, 0.019, 0.005), "spark", 14, 8, rot=rot
        )
        orb((x + 0.019, y - 0.023, z + 0.031 - s * 0.006), (0.008, 0.008, 0.004), "butter", 9, 6)
        part("Lash" + k, pivot, "Head")
        pts = [
            (x + f, y + 0.004 - 0.017 * (f / 0.05) ** 2, face_z(x + f, y) + 0.006)
            for f in [-0.05, -0.026, 0, 0.026, 0.05]
        ]
        line(pts, 0.009, "chocolate", 7)
        part("Brow" + k, (x, y + 0.109, 0.32397924), "Head")
        pts = []
        for f, r in [(-0.05, 0.005), (-0.036, 0.014), (0, 0.016), (0.035, 0.012), (0.061, 0.002)]:
            xx = x + s * f
            yy = y + 0.11 + 0.016 * (1 - (f / 0.052) ** 2) - f * 0.115 - s * 0.007
            pts.append((xx, yy, face_z(xx, yy) + 0.01, r))
        strand(pts, "chocolate", 9, 3)


def hair():
    locks_node = part("Locks", (0, 1.315, 0), "Head")

    # The nape is cut high above the scarf. Broad, overlapping waves turn
    # together before the two longer tips kick out behind the ear.
    orb((0, 1.276, -0.054), (0.376, 0.267, 0.347), "hair", 32, 18, e=0.88)
    orb((0, 1.427, -0.017), (0.336, 0.164, 0.326), "hair", 28, 15)
    for j in range(7):
        angle = (j - 3) * 0.428
        rows = []
        for sweep, radius, h, width, depth in [
            (-0.36, 0.066, 1.556, 0.068, 0.049),
            (-0.32, 0.162, 1.521, 0.105, 0.063),
            (-0.21, 0.296, 1.443, 0.121, 0.076),
            (-0.14, 0.359, 1.343, 0.128, 0.085),
            (-0.04, 0.365, 1.225, 0.119, 0.077),
            (0.11, 0.353, 1.126, 0.104, 0.074),
            (0.3, 0.334, 1.051, 0.066, 0.046),
            (0.56, 0.329, 1.023, 0.003, 0.003),
        ]:
            a = angle + sweep
            rise = (0.07 * abs(angle) + 0.026 * sin(j * 3.73)) * clamp((1.22 - h) * 6)
            rows.append((sin(a) * radius, h + rise, -cos(a) * radius - 0.03, width, depth))
        strand(rows, "hair", n=11, sub=2, center=C, fade=0.41, tip=0.73)
    for s in (-1, 1):
        strand(
            [
                (s * 0.273, 1.43, 0.04, 0.069, 0.051),
                (s * 0.34, 1.317, 0.012, 0.103, 0.068),
                (s * 0.354, 1.217, -0.049, 0.072, 0.073),
                (s * 0.37, 1.158, -0.126, 0.056, 0.055),
                (s * 0.427, 1.144, -0.178, 0.024, 0.029),
                (s * 0.452, 1.157, -0.191, 0.001, 0.002),
            ],
            "hair",
            n=11,
            sub=3,
            center=C,
            fade=0.34,
            tip=0.8,
        )
        strand(
            [
                (s * 0.168, 1.472, 0.114, 0.028, 0.019),
                (s * 0.274, 1.405, 0.184, 0.11, 0.078),
                (s * 0.339, 1.295, 0.157, 0.088, 0.053),
                (s * 0.345, 1.19, 0.139, 0.051, 0.049),
                (s * 0.316, 1.114, 0.169, 0.002, 0.002),
            ],
            "hair",
            start=0.71,
            tip=0.56,
            n=11,
            sub=3,
            center=C,
            fade=0.34,
        )
        strand(
            [
                (s * 0.109, 1.495, 0.165, 0.073, 0.064),
                (s * 0.22, 1.409, 0.25, 0.116, 0.085),
                (s * 0.287, 1.305, 0.247, 0.082, 0.063),
                (s * 0.342, 1.207, 0.19, 0.065, 0.061),
                (s * 0.386, 1.174, 0.141, 0.028, 0.037),
                (s * 0.41, 1.169, 0.108, 0.002, 0.001),
            ],
            "hair",
            n=12,
            sub=3,
            center=C,
            fade=0.28,
            tip=0.77,
        )
    # A side part and the forelock rolling back up into the wind.
    for lock in [
        [
            (0.094, 1.527, 0.091, 0.057, 0.052),
            (0.171, 1.47, 0.249, 0.12, 0.08),
            (0.209, 1.372, 0.293, 0.082, 0.072),
            (0.252, 1.29, 0.287, 0.043, 0.048),
            (0.291, 1.255, 0.262, 0.002, 0.002),
        ],
        [
            (0.109, 1.528, 0.097, 0.079, 0.053),
            (0.036, 1.495, 0.216, 0.117, 0.097),
            (-0.096, 1.435, 0.28, 0.109, 0.082),
            (-0.207, 1.367, 0.294, 0.073, 0.059),
            (-0.263, 1.302, 0.295, 0.039, 0.034),
            (-0.312, 1.289, 0.252, 0.003, 0.002),
        ],
        [
            (0.084, 1.551, 0.112, 0.052, 0.052),
            (0.117, 1.491, 0.258, 0.104, 0.099),
            (0.039, 1.395, 0.334, 0.109, 0.087),
            (-0.043, 1.327, 0.371, 0.079, 0.062),
            (-0.056, 1.267, 0.388, 0.041, 0.042),
            (-0.016, 1.235, 0.396, 0.027, 0.029),
            (0.031, 1.242, 0.393, 0.016, 0.02),
            (0.051, 1.275, 0.379, 0.002, 0.002),
        ],
    ]:
        strand(lock, "hair", n=14, sub=3, out=(0, 0, 1), fade=0.45, tip=0.78)
    strand(
        [
            (0.105, 1.473, 0.349, 0.005, 0.003),
            (0.022, 1.391, 0.418, 0.021, 0.008),
            (-0.04, 1.325, 0.434, 0.014, 0.008),
            (-0.058, 1.282, 0.429, 0.003, 0.002),
        ],
        "hairglint",
        n=8,
        sub=3,
    )
    # Keep the full forelock and crown for hairstyles without a brim.
    loose = part("LocksFree", locks_node.pivot, "Head")
    loose.verts = [v.copy() for v in locks_node.verts]
    loose.faces = locks_node.faces
    loose.uv = locks_node.uv
    loose.tint = locks_node.tint
    # Blend the locks into a rounded crown. Keep both brims clear in motion.
    edge = [
        (1.164, 0.55),
        (1.221, 0.474),
        (1.268, 0.415),
        (1.309, 0.397),
        (1.379, 0.391),
        (1.435, 0.372),
        (1.489, 0.344),
        (1.532, 0.287),
        (1.568, 0.187),
        (1.587, 0.09),
        (1.595, 0.04),
        (1.611, 0.005),
    ]
    for v in locks_node.verts:
        if v.z > 1.494:
            v.z = 1.494 + 0.088 * (1.0 - exp(-(v.z - 1.494) / 0.088))
        h = v.z
        r = math.hypot(v.x, v.y)
        for (ya, ra), (yb, rb) in pairwise(edge):
            if ya <= h <= yb:
                lim = ra + (rb - ra) * (h - ya) / (yb - ya)
                if r > 0.05:
                    # Smooth minimum avoids two layers collapsing onto each other.
                    compressed = (r + lim - math.hypot(r - lim, 0.059)) * 0.5
                    ratio = max(0.12, compressed / r)
                    v.x *= ratio
                    v.y *= ratio
                break


def post_cap():
    cap = part("HatPost", (0, 1.376, 0), "Head")

    # A cloth crown cut wider than its fitted band, with a shallow hollow
    # around the top button and a fuller roll over the low side.
    def crown(p, a, v):
        x, y, z = p
        return (x, y + (0.019 * cos(a) + 0.026 * max(0, cos(a))) * (1 - v), z), 1 - 0.042 * cos(6 * a)

    profile = [
        (1.347, 0.389, 0.394, 0, -0.015),
        (1.377, 0.427, 0.422, 0.009, -0.008),
        (1.405, 0.457, 0.449, 0.017, -0.001),
        (1.455, 0.466, 0.463, 0.018, 0.003),
        (1.504, 0.449, 0.453, 0.013, 0.002),
        (1.556, 0.391, 0.401, 0, -0.003),
        (1.603, 0.28, 0.305, -0.01, -0.016),
        (1.631, 0.144, 0.16, -0.024, -0.031),
        (1.628, 0.029, 0.032, -0.03, -0.032),
    ]
    loft(profile, "apricot", n=44, sub=2, ex=0.91, warp=crown, light=0.29)
    # Sweep a pair of flight stripes over the high side of the crown. The
    # narrow panel seams meet the stripes under the top button.
    rows_on_crown = curve(profile, 2)
    for angle, width, dye in [
        (-2.046, 0.057, "gold"),
        (-2.253, 0.019, "butter"),
        (-0.917, 0.004, "rust"),
        (0.917, 0.004, "rust"),
        (2.158, 0.004, "rust"),
        (-2.974, 0.004, "rust"),
    ]:
        rows = []
        for i, (y, rx, rz, x, z) in enumerate(rows_on_crown):
            t = i / (len(rows_on_crown) - 1)
            a = angle - 0.23 * t
            p = (x + rx * spow(sin(a), 0.91), y, z + rz * spow(cos(a), 0.91))
            radius = min(width, width * rx * 2.62 + 0.002)
            rows.append((*crown(p, a, t)[0], radius, min(0.012, 0.003 + width * 0.26)))
        strand(rows, dye, n=8, sub=1, center=(0, 1.384, 0))
    orb((-0.03, 1.63, -0.032), (0.046, 0.021, 0.046), "rust", 16, 8, e=0.74)
    loft(
        [
            (1.301, 0.39, 0.399, 0, -0.009),
            (1.311, 0.409, 0.42, 0, -0.006),
            (1.358, 0.424, 0.433, 0, -0.004),
            (1.376, 0.422, 0.432, 0, -0.004),
        ],
        "lapis",
        n=40,
        sub=2,
        warp=lambda p, a, v: crown(p, a, v * 0.1),
    )
    circle(
        (0, 1.363, -0.004),
        (0.425, 0.435),
        0.0085,
        "gold",
        40,
        "xz",
        warp=lambda p, a: (p.x, p.y + 0.018 * sin(a) + 0.024 * max(0, sin(a)), p.z),
    )

    def brim(p, a, u):
        return p.x, p.y - 0.048 * (p.x / 0.35) ** 2, p.z

    for h, r, dye in [(1.383, 0.17, "lapis"), (1.397, 0.167, "rust")]:
        orb(
            (0, h, 0.33),
            (0.35, 0.02, r),
            dye,
            36,
            9,
            e=(0.78, 0.64),
            rot=(-0.102, 0, 0),
            shape=brim,
        )

    # The mark is a paper dart with the fold in sunlit gold. Project it
    # over the front panel to keep the wings clear at an elevated view.
    def applique(points, dye):
        panel([(x, y, 0.489 - 0.269 * (y - 1.48) - 1.38 * x * x) for x, y in points], dye, 0.039)

    applique([(-0.055, 1.468), (-0.05, 1.423), (0.139, 1.579)], "gold")
    applique(
        [(-0.158, 1.529), (-0.015, 1.557), (0.157, 1.591), (0.053, 1.526), (-0.056, 1.458)], "butter"
    )
    applique([(-0.016, 1.461), (0.064, 1.521), (0.157, 1.591), (0.069, 1.431)], "butter")

    # A swept gull feather pinned over the temple. Its vanes break the
    # silhouette from behind as well as from the front.
    for rows, dye in [
        (
            [
                (0.357, 1.341, 0.204, 0.016, 0.012),
                (0.409, 1.395, 0.206, 0.046, 0.023),
                (0.465, 1.48, 0.19, 0.056, 0.032),
                (0.501, 1.574, 0.161, 0.044, 0.026),
                (0.509, 1.659, 0.121, 0.027, 0.018),
                (0.497, 1.712, 0.07, 0.002, 0.002),
            ],
            "butter",
        ),
        (
            [
                (0.383, 1.354, 0.198, 0.011, 0.01),
                (0.456, 1.406, 0.176, 0.037, 0.017),
                (0.535, 1.487, 0.128, 0.038, 0.023),
                (0.582, 1.563, 0.071, 0.024, 0.015),
                (0.596, 1.63, -0.009, 0.002, 0.002),
            ],
            "butter",
        ),
        (
            [
                (0.385, 1.344, 0.198, 0.013, 0.009),
                (0.457, 1.371, 0.163, 0.026, 0.018),
                (0.542, 1.43, 0.1, 0.028, 0.018),
                (0.603, 1.511, 0.019, 0.002, 0.002),
            ],
            "gold",
        ),
    ]:
        strand(rows, dye, n=10, sub=3, out=(0.42, 0, 1), start=0.88, tip=1.17)
    orb((0.372, 1.355, 0.215), (0.057, 0.056, 0.033), "rust", 16, 9, rot=(0, 1.06, 0))
    orb((0.398, 1.355, 0.23), (0.042, 0.042, 0.019), "gold", 16, 8, rot=(0, 1.06, 0))

    # Tilt the full assembly in one piece, keeping the rim above the visor.
    for v in cap.verts:
        v.z -= 0.121 * v.x


def hats():
    post_cap()
    part("HatBow", (0, 1.46, 0.019), "Head")
    for s in [-1, 1]:
        orb((s * 0.321, 1.412, -0.216), (0.153, 0.161, 0.159), "hair", 24, 14)
        orb((s * 0.319, 1.414, -0.183), (0.147, 0.146, 0.155), "hair", 22, 14)
        for i in range(3):
            a = 2.4 * i + s * 0.6
            orb(
                (s * 0.341 + 0.062 * cos(a), 1.42 + 0.084 * sin(a), -0.218),
                (0.109, 0.099, 0.129),
                "hair",
                16,
                10,
            )
        orb((s * 0.281, 1.43, -0.151), (0.087, 0.087, 0.089), "apricot", 16, 10)
    line(
        [
            (-0.434, 1.242, 0.086),
            (-0.423, 1.365, 0.109),
            (-0.331, 1.513, 0.109),
            (-0.152, 1.611, 0.128),
            (0, 1.621, 0.131),
            (0.151, 1.601, 0.129),
            (0.321, 1.526, 0.158),
            (0.422, 1.378, 0.124),
            (0.437, 1.246, 0.108),
        ],
        0.027,
        "apricot",
        10,
    )
    for s in [-1, 1]:
        orb(
            (0.277 + s * 0.066, 1.514 - 0.037 * s, 0.304 - s * 0.033),
            (0.087, 0.063, 0.037),
            "apricot",
            16,
            10,
            e=0.64,
            rot=(-0.28, 0.456, -0.446),
        )
    orb((0.274, 1.514, 0.331), (0.039, 0.042, 0.031), "melon", 14, 8)
    part("HatSprout", (0, 1.515, -0.025), "Head")
    strand(
        [(-0.046, 1.511, -0.016, 0.031), (-0.02, 1.581, -0.025, 0.017), (0.014, 1.651, -0.031, 0.01)],
        "fir",
        n=9,
        sub=3,
    )
    for s in (-1, 1):
        strand(
            [
                (0.001, 1.619, -0.021, 0.012, 0.006),
                (0.075 * s, 1.665, -0.013, 0.067, 0.023),
                (0.151 * s, 1.672, -0.024, 0.037, 0.017),
                (0.201 * s, 1.637, -0.041, 0.004, 0.002),
            ],
            "leaf" if s == 1 else "fern",
            n=12,
            sub=3,
            out=(0, 1, 0.312),
        )
    # Pin the flower to the locks so it stays in place as the sprout bobs.
    part("Daisy", (-0.35, 1.303, 0.296), "LocksFree")
    orb((-0.338, 1.303, 0.286), (0.054, 0.052, 0.031), "fir", 12, 8, rot=(0, -0.658, 0))
    for j in range(5):
        a = j * TAU / 5
        orb(
            (-0.35 + 0.038 * cos(a), 1.303 + 0.045 * sin(a), 0.298 + 0.031 * cos(a)),
            (0.029, 0.029, 0.018),
            "butter",
            12,
            7,
            rot=(0, -0.658, 0),
        )
    orb((-0.354, 1.303, 0.308), (0.029, 0.031, 0.024), "citrus", 12, 8)
    part("HatStraw", (0, 1.34, -0.044), "Head")
    loft(
        [
            (1.327, 0.389, 0.411),
            (1.351, 0.415, 0.411),
            (1.451, 0.404, 0.407),
            (1.534, 0.343, 0.337),
            (1.579, 0.262, 0.27),
            (1.594, 0.096, 0.097),
            (1.597, 0.004, 0.004),
        ],
        "straw",
        44,
        2,
    )
    orb(
        (0, 1.355, -0.01),
        (0.50, 0.034, 0.485),
        "strawedge",
        42,
        10,
        e=(1.0, 0.64),
        shape=lambda p, a, u: (p.x, p.y + 0.049 * cos(a) * cos(u), p.z),
    )
    loft(
        [(1.375, 0.416, 0.419), (1.387, 0.42, 0.418), (1.436, 0.416, 0.419), (1.444, 0.414, 0.416)],
        "apricot",
        42,
        2,
    )
    for i in range(8):
        a = i / 8 * pi / 2
        circle(
            (0, 1.451 + 0.146 * sin(a), 0),
            (0.402 * cos(a) ** 0.62, 0.405 * cos(a) ** 0.62),
            0.004,
            "oat",
            n=32,
            plane="xz",
        )


def build():
    reset()
    part("Root", (0, 0, 0))
    outfit()
    legs()
    face()
    hair()
    hats()
    phone()
