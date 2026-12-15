"""Cherry blossoms, climbing roses, flowering beds and a clipped tea hedge."""

from math import cos, pi, sin, sqrt

from craft import (
    BLOOM,
    BRASS,
    LEAF,
    PAINT,
    STEM,
    TILE,
    WOOD_Y,
    T,
    V,
    X,
    Y,
    Z,
    axis,
    box,
    choose,
    lathe,
    lerp,
    orb,
    path,
    place,
    point_leaf,
    rand,
    rod,
    rot,
    solid,
    tint,
    yf,
)
from garden import almond

# See garden.gdshader. The UV.x tag and UV.y flex are preserved by the baker.
PETAL, CHERRY, SUNFLOWER, LIGHT_BLOOM = 26, 27, 28, 31
DARK_WOOD = "8A482F"
HONEY = "E3A254"
SKY = "FFF9E9"


def petal(angle, radius, width, height, c, material=BLOOM, sway=0.5, split=False):
    """A softly cupped petal, shaped around the midrib with a tiny cleft."""
    ca, sa = cos(angle), sin(angle)
    radial, across = V((ca, 0, sa)), V((-sa, 0, ca))
    k = radius
    points = []
    colors = []
    for u, v, h, bright in (
        (0.11, 0.0, 0.0, 0.57),
        (0.41, 0.62, 0.27, 0.84),
        (0.787, 0.93, 0.75, 1.06),
        (0.986, 0.411 if split else 0.344, 0.968, 1.24),
        (0.896 if split else 1.03, 0.0, 0.918, 1.023),
        (0.986, -0.411 if split else -0.344, 0.968, 1.12),
        (0.787, -0.93, 0.75, 1.12),
        (0.41, -0.62, 0.27, 0.86),
        (0.571, 0.0, 0.817, 1.0),
        (0.57, 0.0, 0.029, 0.74),
    ):
        points.append(
            radial * (k * u) + across * (width * v) + Y * (height * h + (0.068 * k if len(points) == 8 else 0.0))
        )
        colors.append(tint(c, bright))
    fs = []
    for j in range(8):
        i = (j + 1) % 8
        fs.extend([(8, i, j), (9, j, i)])
    solid(points, fs, colors, material, smooth=True, motion=sway)


def blossom(center, normal, size, tone, tag=BLOOM, motion=0.54, count=5, detailed=True):
    """All petals share the motion of their stem so the flower stays intact."""
    with place(center, rotation=axis((0, 0, 0), normal) @ yf(rand(0, T)), scale=size):
        for j in range(count):
            petal(j * T / count, rand(0.915, 1.05), 0.46, rand(0.24, 0.4), tone, tag, motion, True)
        orb((0, 0.19, 0), (0.33, 0.177, 0.33), "FFBC47", n=7, m=3, motion=motion)
        if detailed:
            for i in range(4):
                a = T * i / 4
                orb((0.172 * cos(a), 0.358, 0.172 * sin(a)), (0.063, 0.073, 0.063), "FFFAAF", n=4, m=2, motion=motion)


def _root():
    stages = [
        (0.001, 0.405, 0.368, 0.0, 0.0, 0.708),
        (0.048, 0.365, 0.302, 0.0, 0.0, 0.777),
        (0.167, 0.271, 0.246, 0.01, 0.0, 0.83),
        (0.416, 0.209, 0.21, -0.024, 0.011, 0.96),
        (0.815, 0.179, 0.19, -0.043, -0.042, 1.03),
        (1.147, 0.172, 0.163, -0.08, -0.022, 0.931),
        (1.421, 0.167, 0.147, 0.01, 0.005, 0.812),
        (1.795, 0.132, 0.138, 0.039, -0.031, 0.72),
        (2.23, 0.071, 0.073, 0.228, 0.0, 0.578),
    ]
    flex = [0.0, 0.0, 0.0, 0.0, 0.02, 0.075, 0.11, 0.186, 0.39]
    lathe((0.0, 0.0, 0.0), stages, DARK_WOOD, WOOD_Y, n=17, motion=flex)
    for i in range(7):
        with place((0, 0, 0), T * i / 7.0 + 0.201):
            path(
                [
                    (0.119, 0.365, 0.0),
                    (0.193, 0.191, 0.012),
                    (0.275, 0.084, 0.029),
                    (0.389, 0.038, 0.041),
                    (0.497, 0.008, 0.058),
                ],
                [0.094, 0.108, 0.114, 0.076, 0.02],
                ["92543A", "894C34", "783F2B", "6C3E30", "7C5030"],
                WOOD_Y,
                n=8,
            )
            if i % 3:
                path(
                    [(0.201, 0.05, 0.0), (0.247, 0.056, 0.17), (0.354, 0.031, 0.206), (0.421, 0.008, 0.169)],
                    [0.073, 0.073, 0.033, 0.008],
                    "7D482B",
                    WOOD_Y,
                    n=6,
                )
    for i in range(5):
        a = i * T / 5.0 + 0.46
        with place((0.0, 0.0, 0.0), a):
            y = 1.709 + rand(-0.027, 0.121)
            lean = rand(0.061, 0.213)
            path(
                [
                    (-0.02, 1.332, -0.01),
                    (0.117, y, 0.0),
                    (0.317, y + 0.248, lean * 0.72),
                    (0.731, y + 0.382, lean),
                    (0.945, y + 0.594, lean * 0.013),
                ],
                [0.131, 0.127, 0.126, 0.099, 0.059],
                DARK_WOOD,
                WOOD_Y,
                n=10,
                motion=[0.04, 0.093, 0.105, 0.188, 0.34],
            )
            path(
                [(0.408, y + 0.26, lean), (0.563, y + 0.477, -0.051), (0.663, y + 0.722, -0.23)],
                [0.069, 0.08, 0.053],
                "83422C",
                WOOD_Y,
                n=8,
                motion=0.205,
            )
    # Trace lenticels across the tapered, winding bark, segment by segment.
    for k in range(4):
        for j in range(5):
            y = 0.44 + j * 0.157 + rand(-0.041, 0.027)
            middle = T * k / 4 + 0.34 + rand(-0.47, 0.42)
            length = rand(0.206, 0.53)
            points = []
            wind = []
            for t in (-1.0, -0.68, -0.31, 0.0, 0.33, 0.64, 1.0):
                height = y + 0.009 * t * t + 0.003 * sin(5 * t)
                i = next(i for i in range(1, len(stages)) if stages[i][0] > height)
                lo, hi = stages[i - 1], stages[i]
                q = (height - lo[0]) / (hi[0] - lo[0])
                _, rx, rz, dx, dz, _ = [a + (b - a) * q for a, b in zip(lo, hi)]
                theta = middle + t * length
                radius = 0.995 * cos(pi / 17) / cos(theta % (T / 17) - pi / 17)
                points.append((dx + radius * rx * cos(theta), height, dz + radius * rz * sin(theta)))
                wind.append(flex[i - 1] + q * (flex[i] - flex[i - 1]))
            path(
                points,
                [0.001, 0.004, 0.007, 0.008, 0.006, 0.004, 0.001],
                choose(("AB623D", "C97C49", "C27141")),
                WOOD_Y,
                n=5,
                motion=wind,
            )


def _cloud(at, extent, tone, shift, n=19, m=11):
    """Scalloped, irregular bloom masses. Surface samples follow the lobes."""
    center = V(at)
    size = V(extent)

    def location(a, y):
        z = sqrt(max(0.0, 1.0 - y * y))
        lobe = 1.0 + 0.073 * cos(5 * a + shift - y) * z + 0.035 * sin(9 * a + shift + 1.53 * y) * z
        wobble = y * (1.0 + 0.082 * cos(6 * a + shift + y * 2.19) * z + 0.037 * sin(5.0 * y + shift))
        d = V((cos(a) * z * lobe, wobble, sin(a) * z * lobe))
        return center + size * d, d.normalized()

    vs, fs, colors = [], [], []
    for i in range(m + 1):
        y = sin((-pi * 0.5 + i * pi / m) * 0.997)
        for j in range(n):
            a = j * T / n
            p, d = location(a, y)
            vs.append(p)
            s = max(0.03, min(0.98, 0.5 + d.y * 0.45 + 0.072 * cos(a * 3.0 + shift) + 0.06 * sin(a * 7.0)))
            colors.append(tint(lerp("AA536B", "FFFFFA", s), tone))
            if i:
                v = (i - 1) * n + j
                w = (i - 1) * n + (j + 1) % n
                fs.append([v, w, w + n, v + n])
    fs.extend([list(range(n)), list(range(n * m, n * (m + 1)))])
    solid(vs, fs, colors, CHERRY, smooth=True, motion=0.676)
    return location


def cherry_tree():
    _root()
    clusters = []
    for j in range(5):
        a = j * T / 5 + 0.38
        at = V((0.866 * cos(a), 2.416 + rand(-0.023, 0.057), 0.758 * sin(a)))
        size = V((rand(0.607, 0.735), 0.524, rand(0.59, 0.731)))
        clusters.append((at, size))
    clusters.extend(
        [
            (V((-0.494, 2.818, -0.096)), V((0.827, 0.636, 0.796))),
            (V((0.512, 2.733, -0.284)), V((0.754, 0.592, 0.788))),
            (V((0.151, 2.894, 0.387)), V((0.867, 0.702, 0.83))),
        ]
    )
    for i, (at, size) in enumerate(clusters):
        shift = rand(0, T)
        sample = _cloud(at, size, 0.884 if i < 5 else 1.0, shift)
        count = 56 if i > 4 else 43
        for j in range(count):
            a = j * 2.399963 + shift
            center, normal = sample(a, -0.849 + 1.827 * (j + rand(0.13, 0.91)) / count)
            if any(((center - other) / max(d)).length < 0.92 for other, d in clusters if other != at):
                continue
            if rand() < 0.36:
                leaf_axis = normal.cross(X).normalized()
                almond(
                    center - normal * 0.03,
                    center + normal * 0.04 + leaf_axis * rand(0.11, 0.19),
                    normal,
                    0.056,
                    "ADC14C",
                    0.676,
                )
            if rand() < 0.72:
                tone = choose(("FFF4F2", "FFE0DE", "FFF6F3", "FFDFD1", "FFC9BE"))
                blossom(center + normal * 0.004, normal, rand(0.079, 0.13), tone, LIGHT_BLOOM, 0.676, detailed=False)
            else:
                for k in range(3):
                    near = normal.cross(V((rand(-1, 1), rand(-1, 1), rand(-1, 1)))).normalized()
                    p = center + near * (k - 1) * 0.105 - normal * 0.029
                    orb(
                        p,
                        (0.104, 0.085, 0.115),
                        choose(("FFEAE7", "FFD6D5", "FFCCCC")),
                        CHERRY,
                        n=6,
                        m=3,
                        motion=0.676,
                        shade=0.131,
                    )
    for i in range(21):
        # A common anchor gives each petal a true tumbling centre in the shader.
        with place((0.0, 1.37, 0.0), rotation=yf(rand(0, T)) @ rot("X", rand(-0.85, 0.85)), scale=rand(0.83, 1.13)):
            petal(0.0, 0.095, 0.04, 0.019, "FFF0DB", PETAL, (i + 0.5) / 21.0, True)
    for i in range(23):
        a = rand(0, T)
        r = rand(0.28, 0.666)
        with place((cos(a) * r, 0.012, sin(a) * r), rand(0, T)):
            petal(0.0, rand(0.047, 0.093), 0.034, 0.014, "FFF6EE", CHERRY, 0.0, True)
    for i in range(10):
        n = V((cos(i * 2.369), 0.0, sin(i * 2.369)))
        start = n * rand(0.359, 0.424) + Y * 0.003
        point_leaf(
            start, start + n * rand(0.133, 0.22) + Y * rand(0.04, 0.133), 0.057, "94BD44", curve=0.29, motion=0.15
        )


def _shoot(base, head, count=3, scale=1.0):
    dx = V((rand(-0.047, 0.047), 0.0, rand(-0.046, 0.046)))
    mid = base.lerp(head, 0.413) + dx
    path([base, mid, head], 0.0098 * scale, "5D943A", STEM, n=6, motion=[0.0, 0.18, 0.53])
    spin = rand(0, T)
    for j in range(count):
        a = j * T / count + spin
        d = V((cos(a), 0, sin(a)))
        start = base.lerp(mid, 0.11 + rand(0, 0.42))
        tip = start + d * rand(0.081, 0.149) * scale + Y * rand(0.063, 0.137) * scale
        almond(
            start, tip, Y * 0.515 + d * 0.14, rand(0.023, 0.042) * scale, choose(("4B9D52", "6FBF47", "9BC344")), 0.18
        )


def tulips():
    layout = [
        (-0.21, 0.317, -0.09),
        (0.021, 0.423, -0.148),
        (0.202, 0.33, -0.043),
        (-0.115, 0.269, 0.128),
        (0.122, 0.297, 0.16),
    ]
    for i, head in enumerate(layout):
        x, _y, z = head
        base = V((x * 0.824, 0.0, z * 0.81))
        _shoot(base, V(head), 4)
        with place(head, rotation=yf(rand(0, T)) @ rot("X", rand(-0.32, 0.171)) @ rot("Z", rand(-0.18, 0.16))):
            for k in range(6):
                angle = k * T / 6
                size = 0.06 if k % 2 else 0.072
                tilt = 0.314 if k % 2 else 0.256
                xoff = 0.034 if k % 2 else 0.038
                tone = choose(["FFB679", "FFAE8C", "FFEBA3"]) if i in [0, 3] else choose(["FFF2C9", "FFE894", "FFECA7"])
                with place((0.0, 0.0, 0.0), angle):
                    orb(
                        (xoff, size * 0.79, 0.0),
                        (0.023, size, 0.047),
                        tone,
                        BLOOM,
                        n=7,
                        m=5,
                        rotate=rot("Z", -tilt),
                        motion=0.54,
                        shade=0.245,
                    )
            orb((0.0, 0.046, 0.0), (0.049, 0.067, 0.049), "FBD183", BLOOM, n=8, m=5, motion=0.54)
            for j in range(3):
                a = j * T / 3
                orb((cos(a) * 0.014, 0.114, sin(a) * 0.014), 0.008, "F68B27", n=5, m=2, motion=0.54)
    for j in range(8):
        a = j * T / 8
        d = V((cos(a), 0.0, sin(a)))
        almond(d * 0.163, d * 0.308 + Y * rand(0.056, 0.162), Y, 0.04, "91BA45", 0.267)


def sunflowers():
    for i, (x, y, z) in enumerate([(-0.225, 0.591, 0.062), (0.0, 0.88, -0.137), (0.226, 0.542, 0.092)]):
        k = 0.194 if i == 1 else 0.165
        head = V((x, y, z))
        base = V((x * 0.704, 0.0, z * 0.731))
        _shoot(base, head, 5, 1.54)
        aim = V((x * 1.48, 0.528, 1.0))
        with place(head, rotation=axis((0.0, 0.0, 0.0), aim) @ yf(rand(0.0, T)), scale=k):
            for j in range(17):
                a = j * T / 17
                petal(
                    a,
                    rand(0.884, 1.07),
                    0.171,
                    0.098 if j % 2 else 0.207,
                    choose(("FFF3CF", "FFDF99")),
                    SUNFLOWER,
                    0.53,
                )
            orb((0.0, 0.088, 0.0), (0.516, 0.221, 0.516), "764023", n=13, m=6, shade=0.19, motion=0.53)
            for j in range(31):
                a = j * 2.399
                r = 0.429 * sqrt(j / 31)
                h = 0.088 + 0.221 * sqrt(1.0 - (r / 0.516) ** 2)
                orb(
                    (cos(a) * r, h, sin(a) * r),
                    (0.047, 0.026, 0.047),
                    choose(("A4552B", "B9622C", "C77C32", "794525")),
                    n=5,
                    m=2,
                    motion=0.53,
                )


def _hedge_form():
    def signed(t, k):
        return (-1.0 if t < 0 else 1.0) * abs(t) ** k

    vs, fs, cs, motion = [], [], [], []
    n = 27
    for i in range(12):
        b = (-pi / 2 + pi * i / 11) * 0.996
        h = signed(sin(b), 0.378)
        shrink = signed(cos(b), 0.39)
        for j in range(n):
            a = j * T / n
            x = signed(cos(a), 0.39) * shrink * 0.984
            z = signed(sin(a), 0.47) * shrink * 0.24
            y = 0.463 + h * 0.413 + rand(-0.023, 0.023)
            vs.append((x, y, z))
            cs.append(tint(lerp("277A47", "A8D747", 0.5 + h * 0.453), rand(0.89, 1.12)))
            motion.append(y * 0.19)
            if i:
                v = (i - 1) * n + j
                w = (i - 1) * n + (j + 1) % n
                fs.append([v, w, w + n, v + n])
    fs.extend([list(range(n)), list(range(n * 11, n * 12))])
    solid(vs, fs, cs, LEAF, smooth=True, motion=motion)


def hedge():
    for x in (-0.691, -0.177, 0.427, 0.803):
        rod((x, 0.0, 0.0), (x, 0.251, 0.0), 0.084, "996139", WOOD_Y, n=7)
    _hedge_form()
    for s in [-1, 1]:
        normal = V((0.0, 0.27, float(s))).normalized()
        for i in range(71):
            center = V((rand(-0.89, 0.89), rand(0.18, 0.77), s * 0.21))
            for j in (-1, 1):
                tip = center + V((j * rand(0.04, 0.101), rand(-0.117, 0.011), s * 0.057))
                almond(center, tip, normal, 0.042, choose(("5DA238", "86B93E", "9FC840", "569A44")), 0.137)
            if i % 6 == 0:
                blossom(center + normal * 0.046, normal, rand(0.047, 0.075), SKY, BLOOM, 0.15, detailed=False)
    for j in range(57):
        a = rand(0.0, T)
        p = V((rand(-0.878, 0.878), 0.865, rand(-0.164, 0.164)))
        for side in [-1.0, 1.0]:
            tip = p + V((cos(a) * 0.091 * side, rand(0.058, 0.094), sin(a) * 0.09 * side))
            almond(p, tip, Y, 0.047, choose(("A6D547", "70BB44", "B5DA53")), 0.14)


def rose(center, direction, radius):
    with place(center, rotation=axis((0.0, 0.0, 0.0), direction) @ yf(rand(0.0, T)), scale=radius):
        for i in range(9):
            a = i * 2.416
            q = i / 9
            with place((0.0, 0.0, 0.0), a):
                orb(
                    (0.576 - 0.483 * q, 0.236 + 0.305 * q, 0.0),
                    (0.283, 0.313, 0.516 - 0.237 * q),
                    "FFDFE0",
                    BLOOM,
                    n=6,
                    m=3,
                    rotate=rot("Z", -0.67 + 0.487 * q),
                    motion=0.13,
                    shade=0.279,
                )
        orb((0.0, 0.563, 0.0), (0.245, 0.234, 0.23), "FFB1A1", BLOOM, n=8, m=4, motion=0.13)


def rose_arch():
    center = 1.817

    def arch(t, height=0.0, z=0.0):
        return V(((0.849 + height) * cos(t), center + (0.782 + height) * sin(t), z))

    for s in [-1.0, 1.0]:
        x = s * 0.849
        box((x, 0.134, 0.0), (0.239, 0.268, 0.229), SKY, PAINT, 0.026)
        box((x, 0.281, 0.0), (0.258, 0.081, 0.263), "FFEFCE", TILE, 0.016)
        for z in [-0.066, 0.066]:
            box((x, 1.049, z), (0.091, 1.584, 0.078), "FFF5DD", PAINT, 0.017)
        for y in (0.366, 0.764, 1.184, 1.583, 1.813):
            box((x, y, 0.0), (0.133, 0.069, 0.226), SKY, TILE, 0.013)
            orb((x, y, 0.12), (0.021, 0.021, 0.017), HONEY, BRASS, n=7, m=3)
        for j in range(4):
            y = 0.35 + j * 0.37
            for a in [-1.0, 1.0]:
                rod((x, y, 0.081 * a), (x, y + 0.37, -0.081 * a), 0.016, "D6914B", WOOD_Y, n=7)
        for j in range(2):
            twist = rand(0.0, pi)
            vine = []
            for k in range(34):
                y = k * 0.045 + 0.33
                a = twist + y * 6.4
                root = V((x + 0.086 * cos(a), y, 0.105 * sin(a)))
                vine.append(root)
                if k % 2:
                    aim = V((cos(a), rand(0.19, 0.64), sin(a)))
                    almond(root, root + aim * 0.126, Y, 0.05, "67AD3A", 0.106)
            path(vine, 0.017, "5F8132", STEM, n=5)
        for j in range(6):
            y = 0.52 + j * 0.206 + rand(-0.057, 0.012)
            p = V((x + rand(-0.077, 0.083), y, 0.108))
            rose(p, Z + Y * 0.224, rand(0.054, 0.094))
    for z in [-0.074, 0.074]:
        path([arch(i * pi / 28, 0.0, z) for i in range(29)], 0.063, "FFF7E8", PAINT, n=9)
    for i in range(15):
        a = i * pi / 14
        rod(arch(a, 0.0, -0.089), arch(a, 0.0, 0.089), 0.026, SKY, TILE, n=7)
    for side in [-1.0, 1.0]:
        line = []
        for j in range(44):
            a = (j + 0.5) * pi / 44
            root = arch(a, 0.056 * cos(a * 14), 0.103 * side + 0.029 * sin(a * 14))
            line.append(root)
            normal = V((cos(a), sin(a), side * 0.7)).normalized()
            for t in [-1.0, 1.0]:
                tip = root + 0.117 * normal + V((-sin(a), cos(a), 0.0)) * rand(0.064, 0.12) * t
                almond(root, tip, Z * side + Y * 0.48, 0.051, choose(("64A443", "A3C343", "86BB41")), 0.139)
            if j % 3 == 1:
                rose(root + normal * 0.045, normal + Z * side, rand(0.086, 0.13))
        path(line, 0.022, "638635", STEM, n=6)
