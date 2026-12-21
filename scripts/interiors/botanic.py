"""Indoor plants. Each blade is two-sided, creased and shaded at the midrib."""

from math import cos, pi, sin

from craft import (
    T,
    V,
    X,
    Y,
    choose,
    hoop,
    lathe,
    lerp,
    orb,
    path,
    place,
    rand,
    rod,
    solid,
    tint,
)
from finish import (
    ACCENT,
    BARK_X,
    BRASS,
    BUTTER,
    CREAM,
    GLAZE,
    HONEY_X,
    LEAF,
    MILK,
    OAK_Y,
    POT,
    ROPE,
    WHITE,
    button,
)


def shell(positions, tints, rows, cols, normal, thickness, sway):
    """Trace the folded edge both ways to give every leaf a real underside."""
    count = len(positions)
    vs = positions + [p - normal * thickness for p in positions]
    colors = tints + [tint(c, 0.786) for c in tints]
    motion = sway + sway
    fs = []
    for i in range(1, rows):
        for j in range(1, cols):
            k = i * cols + j
            face = [k, k - 1, k - 1 - cols, k - cols]
            fs.extend([face, [a + count for a in reversed(face)]])
    outline = list(range(cols)) + [i * cols - 1 for i in range(2, rows + 1)]
    outline += list(range(rows * cols - 2, (rows - 1) * cols - 1, -1)) + [i * cols for i in range(rows - 2, 0, -1)]
    for j, k in enumerate(outline):
        p = outline[j - 1]
        fs.append([p, k, k + count, p + count])
    solid(vs, fs, colors, LEAF, smooth=True, motion=motion)


def pothos(at, angle, length, w, base_tone, tip_tone, flex):
    """Heart-shaped juvenile leaves with asymmetrical variegation."""
    n = 8
    normal = V((0.081 * sin(angle), 0.162, 1.0)).normalized()
    along = V((sin(angle), -cos(angle), 0.0))
    across = V((cos(angle), sin(angle), 0.0))
    vs, cs, sway = [], [], []
    lit = rand(-1.0, 1.0)
    basis = [-1.0, -0.55, -0.057, 0.057, 0.55, 1.0]
    for i in range(n + 1):
        s = i / n
        radius = (0.037 + sin(s * pi) ** 0.666) * (1.137 - 0.51 * s)
        for side in basis:
            root = sin(pi * min(1.0, abs(side) * 1.14))
            h = length * (s - 0.119 * root * (1.0 - s) ** 6)
            curl = (0.172 * sin(s * pi) + 0.067 * (1.0 - abs(side)) + 0.052 * s) * length
            p = at + along * h + across * (w * side * radius) + normal * curl
            p.z = min(0.231, max(-0.042, p.z))
            vs.append(p)
            c = lerp(base_tone, tip_tone, (0.76 * s + 0.18))
            if 0.32 < s < 0.85 and lit * side > 0.24 and abs(side) < 0.7:
                c = lerp(c, "C7D661", rand(0.22, 0.62))
            t = 0.887 + 0.107 * side + 0.19 * (1.0 - abs(side))
            if abs(side) < 0.07:
                c = lerp(c, "BFD36C", 0.22)
            cs.append(tint(c, t))
            sway.append(flex * (0.923 + s * 0.149))
    shell(vs, cs, n + 1, len(basis), normal, 0.0033, sway)


def hanging_vines():
    # Woven hanging pot, small oak spindle, brass beads and knotted cords.
    for side in [-1.0, 1.0]:
        x = side * 0.122
        button(x, 1.363, -0.042, 0.049, 0.076, OAK_Y, n=16)
        button(x, 1.363, 0.013, 0.021, 0.053, BRASS, n=12)
    rod((-0.227, 1.363, 0.042), (0.227, 1.363, 0.042), 0.024, WHITE, HONEY_X, n=11, rounding=0.014)
    for side in (-1.0, 1.0):
        orb((0.213 * side, 1.363, 0.042), (0.032, 0.037, 0.037), WHITE, BRASS, n=9, m=5)
        x = side * 0.151
        for k in range(3):
            with place((x + side * 0.011 * k, 1.364, 0.043), turn=pi * 0.5):
                hoop((0.0, 0.0, 0.0), 0.028, 0.0062, BUTTER, ROPE, n=14, sides=5)
        for direction in [-1.0, 1.0]:
            z = 0.089 + 0.086 * direction
            path(
                [
                    (x, 1.341, 0.045),
                    (x, 1.282, 0.066),
                    (side * 0.214, 1.001, z),
                    (side * 0.211, 0.838, z),
                    (side * 0.169, 0.714, z * 0.779),
                    (side * 0.078, 0.68, 0.054),
                ],
                0.009,
                MILK,
                ROPE,
                n=6,
            )
        orb((x, 1.275, 0.064), (0.024, 0.034, 0.024), WHITE, ACCENT, n=9, m=6)
        orb((x * 1.035, 1.232, 0.073), (0.017, 0.022, 0.021), WHITE, BRASS, n=8, m=5)
    lathe(
        (0.0, 0.0, 0.083),
        [
            (0.674, 0.104, 0.071),
            (0.716, 0.173, 0.099),
            (0.853, 0.219, 0.129),
            (0.877, 0.211, 0.123),
            (0.892, 0.196, 0.113),
            (0.899, 0.174, 0.102),
            (0.852, 0.173, 0.093),
        ],
        WHITE,
        POT,
        n=24,
    )
    for y, rx, rz in [(0.708, 0.168, 0.1), (0.741, 0.189, 0.109), (0.837, 0.216, 0.131), (0.871, 0.221, 0.128)]:
        path(
            [(rx * cos(j * T / 32), y, 0.083 + rz * sin(j * T / 32)) for j in range(32)],
            0.009,
            MILK,
            ROPE,
            n=6,
            close=True,
        )
    for i in range(10):
        a = i * T / 10.0
        for side in [-1.0, 1.0]:
            b = a + side * T / 20.0
            path(
                [(0.185 * cos(a), 0.741, 0.083 + 0.11 * sin(a)), (0.211 * cos(b), 0.837, 0.083 + 0.132 * sin(b))],
                0.006,
                WHITE,
                ROPE,
                n=6,
            )
    orb((0.0, 0.873, 0.084), (0.186, 0.019, 0.117), "754C33", n=19, m=4)
    for i in range(3):
        a = i * T / 3.0
        end = (cos(a) * 0.044, 0.569 + rand(-0.04, 0.03), 0.075 + sin(a) * 0.046)
        path([(0.0, 0.706, 0.082), (0.0, 0.646, 0.086), end], [0.017, 0.013, 0.019], WHITE, ROPE, n=7)
        orb(end, (0.018, 0.028, 0.021), WHITE, BRASS, n=7, m=4)
    for j in range(9):
        a = j * T / 9
        root = V((0.071 * cos(a), 0.87, 0.067 + 0.037 * sin(a)))
        neck = root + V((0.163 * cos(a), rand(0.138, 0.239), 0.034 * sin(a)))
        path([root, root.lerp(neck, 0.57) + Y * 0.037, neck], 0.006, "628435", LEAF, n=5, motion=[0.0, 0.07, 0.14])
        pothos(
            neck,
            cos(a) * 1.414,
            rand(0.115, 0.181),
            0.087,
            choose(("356D43", "427745", "4F8948")),
            choose(("699831", "8BB33D", "85BD5A")),
            0.149,
        )
    palette = [
        ("367745", "6EA53C"),
        ("3C713C", "9BC950"),
        ("235433", "509147"),
        ("418347", "ADB93E"),
        ("3C7243", "9CC949"),
    ]
    # Four long trailers and two new shoots. Their tips drift most in the breeze.
    for strand, (x0, x1, y1, z, steps) in enumerate(
        [
            (-0.132, -0.261, 0.165, 0.139, 9),
            (0.158, 0.271, 0.281, 0.133, 8),
            (-0.047, -0.171, 0.443, 0.186, 6),
            (0.094, 0.128, 0.49, 0.176, 6),
            (-0.091, -0.304, 0.612, 0.063, 5),
            (0.104, 0.301, 0.596, 0.068, 5),
        ]
    ):
        start = V((x0, 0.862, 0.091))
        mid = V((x1 * 0.73, 0.944, z))
        pts = [start, start.lerp(mid, 0.571) + Y * 0.06, mid]
        flexes = [0.0, 0.041, 0.081]
        for k in range(steps):
            t = (k + 1) / steps
            p = V((x1 + 0.027 * sin(k * 1.486 + strand), 0.919 + (y1 - 0.919) * t, z + 0.018 * cos(k * 0.936 + strand)))
            anchor = mid.lerp(p, min(1.0, t * 4.0))
            flex = 0.058 + 0.432 * t
            pts.append(anchor)
            flexes.append(flex)
            sign = -1.0 if (k + strand) % 2 else 1.0
            theta = sign * rand(0.486, 1.114)
            length = rand(0.121, 0.19) * (1.0 - 0.197 * t)
            if k == steps - 1:
                theta = sign * 0.159
                length = 0.163 if strand == 0 else 0.143
            start = anchor + V((sin(theta) * 0.024, -0.009, 0.007))
            rod(anchor, start, 0.005, "4C7033", LEAF, n=5, motion=flex)
            tone = palette[(strand * 3 + k) % len(palette)]
            pothos(start, theta, length, length * 0.486, *tone, flex)
        path(pts, 0.006, "41723C", LEAF, n=6, motion=flexes)


def _frond(base, head, radial, normal, width, color, scale):
    across = (head - base).cross(normal).normalized()
    axis = across.cross(head - base).normalized()
    if axis.dot(normal) < 0.0:
        axis = -axis
    a = base.lerp(head, 0.397) + axis * (0.087 * scale)
    b = base.lerp(head, 0.824) + axis * (0.064 * scale)

    def spine(t):
        u = 1.0 - t
        return base * u**3 + a * 3.0 * u * u * t + b * 3.0 * u * t * t + head * t**3

    vs, cs, masks = [], [], []
    n = 15
    cols = [-1.0, -0.727, -0.39, -0.031, 0.031, 0.39, 0.727, 1.0]
    cut1 = rand(0.27, 0.67)
    cut2 = rand(0.53, 0.86)
    for i in range(n + 1):
        t = i / n
        for side in cols:
            extent = abs(side)
            idx = t + extent * sin(t * pi) * 0.063
            mid = spine(idx)
            fold = (0.04 + sin(pi * idx) ** 0.546) * (0.953 + 0.102 * idx)
            notch = abs(idx - (cut1 if side < 0.0 else cut2))
            if extent > 0.7 and notch < 0.032:
                fold *= 0.53
            width_vec = across * side * width * fold
            wave = sin(7.0 * idx + side * 0.942) * 0.033
            curve = (
                wave * side * extent
                + 0.031 * (1.0 - extent) * sin(t * pi)
                + 0.016 * extent * extent * cos(27.0 * t + side)
            )
            point = mid + width_vec + curve * axis * scale
            vs.append(point)
            shade = 0.68 + 0.422 * idx + 0.181 * (1.0 - extent) + 0.049 * sin(32.0 * idx + side * 0.5)
            c = tint(color, shade)
            if abs(side) < 0.04:
                c = lerp(c, "B7D56A", 0.538 * (1.0 - 0.354 * t))
            cs.append(c)
            masks.append(0.113 + 0.722 * t)
    shell(vs, cs, n + 1, len(cols), axis, 0.0042, masks)


def _flower(root, head, turn):
    path(
        [root, head.lerp(root, 0.429) - X * 0.036, head],
        [0.019, 0.014, 0.012],
        "599047",
        LEAF,
        n=8,
        motion=[0.0, 0.17, 0.313],
    )
    with place(head, turn):
        path(
            [(-0.017, 0.0, 0.0), (0.049, 0.027, 0.0), (0.142, 0.063, 0.0), (0.204, 0.115, 0.0)],
            [0.012, 0.036, 0.021, 0.003],
            ["4F7D3E", "799A38", "6C5F54", "CD5142"],
            LEAF,
            n=8,
            motion=0.313,
        )
        for i in range(5):
            q = i / 5.0
            base = V((0.041 + 0.017 * i, 0.035 + 0.006 * i, 0.0))
            end = V((-0.072 + 0.226 * q, 0.164 + 0.09 * sin(q * pi), 0.021 * sin(q * 4.9)))
            path(
                [base, base.lerp(end, 0.32) + Y * 0.014, base.lerp(end, 0.712), end],
                [0.013, 0.023, 0.014, 0.002],
                ["DF5827", "E97219", "EE8F23", "FFB84B"],
                LEAF,
                n=7,
                motion=0.313,
            )
        for i in range(3):
            tip = V((0.12 + 0.045 * i, 0.143 + 0.019 * i, 0.024))
            path(
                [(0.086, 0.067, 0.012), (0.101, 0.089, 0.032), tip],
                [0.018, 0.013, 0.002],
                "6D599B",
                LEAF,
                n=7,
                motion=0.313,
            )


def floor_plant():
    # White ceramic over a warm stoneware base with a relief wave pattern.
    lathe(
        (0.0, 0.0, 0.0),
        [
            (0.0, 0.216),
            (0.024, 0.237),
            (0.084, 0.241),
            (0.362, 0.294),
            (0.438, 0.299),
            (0.476, 0.307),
            (0.493, 0.288),
            (0.491, 0.264),
            (0.431, 0.257),
        ],
        WHITE,
        GLAZE,
        n=29,
    )
    lathe((0.0, 0.0, 0.0), [(0.054, 0.233), (0.071, 0.246), (0.193, 0.267), (0.223, 0.271)], WHITE, POT, n=29)
    for height, r in [(0.041, 0.242), (0.223, 0.271), (0.446, 0.304)]:
        hoop((0.0, height, 0.0), r, 0.009, WHITE, BRASS, n=34, sides=6, plane="y")
    for j in range(13):
        a = j * T / 13.0
        pts = []
        for k in range(9):
            q = k * pi / 8
            v = a + 0.209 * cos(q)
            y = 0.102 + 0.068 * sin(q)
            r = 0.238 + 0.149 * y
            pts.append((r * cos(v), y, r * sin(v)))
        path(pts, 0.008, MILK, CREAM, n=6)
    rod((0.0, 0.429, 0.0), (0.0, 0.462, 0.0), 0.257, "6D4933", BARK_X, n=23)
    for i in range(27):
        radius = rand(0.064, 0.241)
        a = i * 2.39996
        orb(
            (radius * cos(a), 0.46, radius * sin(a)),
            (rand(0.016, 0.037), 0.014, 0.024),
            choose(("A86A3B", "90633C", "C68D5C")),
            n=6,
            m=3,
        )
    colors = ["248358", "3D955C", "5C9D51", "308554", "72A33E", "377B4C", "78B64D", "438D45"]
    # Outer fans, intermediate fans and the tall centre blade.
    for i in range(14):
        a = i * 2.39996 + 0.193
        outward = V((cos(a), 0.0, sin(a)))
        along = V((-sin(a), 0.0, cos(a)))
        level = i // 6
        height = [rand(0.74, 1.047), rand(1.161, 1.577), 1.911 - 0.153 * (i - 12)][level]
        radius = rand(0.502, 0.593) if level == 0 else rand(0.332, 0.511) if level == 1 else 0.171
        root = outward * rand(0.019, 0.087) + Y * 0.452
        elbow = outward * (0.21 - 0.058 * level) + Y * (height * 0.683 + (0.116 if level == 0 else 0.0))
        head = outward * radius + Y * height
        normal = Y * (1.4 if level == 0 else 0.487) - outward * 0.58 + along * rand(-0.74, 0.72)
        normal.z += 0.674 if level > 0 else 0.145
        handle = root.lerp(elbow, 0.619) - outward * 0.036
        path(
            [root, handle, elbow],
            [0.021, 0.017, 0.011],
            choose(("5F8B43", "579336", "4D8648")),
            LEAF,
            n=9,
            motion=[0.0, 0.061, 0.113],
        )
        _frond(elbow, head, outward, normal, rand(0.096, 0.145), colors[i % len(colors)], 0.777 if level == 0 else 1.0)
    _flower((-0.08, 0.45, 0.023), V((-0.216, 1.289, 0.241)), pi - 0.121)
    _flower((0.0, 0.45, 0.074), V((0.166, 1.106, 0.363)), 0.26)
