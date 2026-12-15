"""Island landforms, tree silhouettes and shore foam. Y up, metres."""

from math import cos, pi, sin, tau

from craft import (
    LEAF,
    PLAIN,
    ROCK,
    WOOD_Y,
    V,
    Y,
    Z,
    choose,
    lerp,
    orb,
    path,
    place,
    rand,
    rod,
    rot,
    save_glb,
    solid,
    tint,
)
from garden import puff, stone
from harbor import sea_stack

SANDSTONE = ["deae80", "efc691", "ecc093", "efccab"]
GRANITE = ["78909a", "6d808e", "98a3a8", "7e8a9c"]
BASALT = ["546178", "51637b", "596a83", "677587"]
OCHRE = ["a87d68", "a99686", "9a705e", "907974"]
LEAVES = [("b84523", "ffad18"), ("a93d2d", "fa6628"), ("b56822", "ffd132"), ("9a261e", "e94a24"), ("c06b14", "ffaf27")]


def stack(x, z, rx, rz, top, palette, grass=True, n=15):
    sea_stack(
        (x, -1.45, z),
        (rx, rz),
        top + 1.45,
        choose(palette),
        grass,
        n=n,
        edge=rand(0.53, 0.832),
        drift=rand(-0.087, 0.075),
    )


def shelf(x, z, size, palette):
    r = size
    stone((x, -0.851, z), (r * 1.22, r * 0.75, r), choose(palette), n=11, sides=6, roundness=0.68)
    for i in range(3):
        stone(
            (x + (i - 1) * r * 0.789, -0.907, z + rand(0.49, 0.93) * r),
            (r * 0.37, r * 0.391, r * 0.423),
            choose(palette),
            n=9,
            sides=4,
        )


def spruce(pos, size, style=0, snow=False):
    """Overlapping boughs with scalloped, drooping edges and uneven snow caps."""
    with place(pos, rand(0, tau), size):
        rod((0, -0.059, 0), (0.021, 1.02, 0), 0.108, "774532", WOOD_Y, top=0.079, n=7)
        shades = [("1f5045", "478869"), ("1d4851", "46867b"), ("235951", "549353")]
        lo, hi = shades[style % len(shades)]
        n = 20
        for j in range(4):
            r = 0.754 - 0.118 * j
            y = 0.287 + j * 0.435
            tone = lerp(lo, hi, rand(0.19, 0.357) + j * 0.193)
            phase = rand(0, tau)

            def tier(cap, j=j, phase=phase, r=r, y=y, tone=tone):
                rows = (
                    [
                        (0.19, 0.763, 0.739),
                        (0.225, 0.949, 0.865),
                        (0.318, 0.872, 0.934),
                        (0.69, 0.435, 1.0),
                        (0.998 if j == 3 else 1.092, 0.064, 1.089),
                    ]
                    if cap
                    else [
                        (0.0, 0.371, 0.54),
                        (0.069, 0.963, 0.724),
                        (0.145, 1.0, 0.932),
                        (0.227, 0.939, 1.0),
                        (0.634, 0.496, 1.183),
                        (0.952 if j == 3 else 1.067, 0.059, 1.347),
                    ]
                )
                vs = []
                colors = []
                faces = []
                for k, (h, spread, bright) in enumerate(rows):
                    for i in range(n):
                        a = i * tau / n
                        base = cos(a * 5 + phase) + 0.443 * cos(a * 3.0 + phase * 2.0)
                        droop = base * 0.061 * (max(0.0, 1.0 - h)) ** 1.66
                        radius = r * spread * (1.0 - 0.089 * base)
                        x = cos(a) * radius + 0.047 * h
                        z = sin(a) * radius + 0.03 * h
                        vs.append((x, h + y + droop, z))
                        colors.append(tint("ebf8ff" if cap else tone, bright * (0.991 + 0.071 * base)))
                        if k:
                            left = k * n + i
                            right = k * n + (i + 1) % n
                            faces.append((left - n, right - n, right, left))
                faces.extend([list(range(n)), list(range(len(vs) - n, len(vs)))])
                solid(vs, faces, colors, PLAIN if cap else LEAF, smooth=True, motion=0.117 + 0.056 * j)

            tier(False)
            if snow:
                tier(True)


def liana(x, y, z, size=1.0, bright=False):
    """Root the vine well behind a cliff face and drape it down into view."""
    with place((x, y, z), rand(-0.131, 0.124), size):
        for i in range(3):
            h = rand(0.391, 0.907)
            dx = (i - 1) * 0.205
            pts = [
                (dx, 0.016, -0.472),
                (dx, 0.089, -0.215),
                (dx, 0.013, 0.0),
                (dx + 0.013, -h * 0.53, 0.094),
                (dx + 0.061, -h, 0.127),
            ]
            path(pts, [0.025, 0.026, 0.017, 0.011, 0.007], "537637", LEAF, n=6)
            for j in range(6):
                p = V((dx + (0.066 if j % 2 else -0.044), 0.021 - h * j / 6, 0.056 + 0.114 * j / 6))
                orb(
                    p,
                    (0.083, 0.113, 0.052),
                    choose(["95bc3a", "548537", "71af40"]),
                    LEAF,
                    7,
                    4,
                    rotate=rot("Z", 0.378 if j % 2 else -0.438),
                    motion=0.175,
                )
                if bright and j in [2, 5]:
                    orb(p + Z * 0.049, (0.056, 0.059, 0.043), choose(["ffc648", "ff6351", "ff846c"]), n=7, m=4)


def maple(pos, size, tone=0, detailed=True):
    with place(pos, rand(0, tau), size):
        low, high = LEAVES[tone % len(LEAVES)]
        path(
            [(0, -0.126, 0), (-0.031, 0.47, 0.055), (0.04, 0.813, 0.0), (0.033, 1.49, 0.107), (-0.11, 1.823, 0.06)],
            [0.17, 0.115, 0.096, 0.078, 0.031],
            "77402c",
            WOOD_Y,
            n=8,
        )
        for j in range(5):
            angle = j * 2.406
            r = 0.675 if j < 4 else 0.126
            top = V((cos(angle) * r, 1.201 + 0.174 * j + rand(-0.174, 0.17), sin(angle) * r))
            joint = V((0.04, 0.699 + 0.13 * j, 0.02))
            path([joint, joint.lerp(top, 0.54) - Y * 0.036, top], [0.076, 0.048, 0.023], "87472e", WOOD_Y, n=7)
            puff(
                top, (0.79, 0.536 if j < 4 else 0.677, 0.721), low, high, 0, 9 if detailed else 0, n=12, m=7, flex=0.228
            )
            if detailed:
                puff(top + V((0.18, 0.225, -0.216)), (0.561, 0.436, 0.495), low, high, 0, 3, n=10, m=5, flex=0.288)


def palm(pos, size, lean=1.0, detail=True):
    with place(pos, rand(-0.278, 0.278), size):
        # Curved ringed trunk, a petticoat of old fronds and three coconuts.
        def trunk(t):
            return V((lean * (0.786 * t - 0.319 * t * t), t * 2.462, -0.211 * t * t))

        segs = 12 if detail else 7
        path(
            [trunk(i / segs) for i in range(segs + 1)],
            [0.137 - 0.054 * (i / segs) for i in range(segs + 1)],
            "ad6e35",
            WOOD_Y,
            n=9,
        )
        for i in range(segs):
            r = 0.144 - 0.054 * i / segs
            rod(trunk((i + 0.3) / segs), trunk((i + 0.425) / segs), r, "d7974e", WOOD_Y, top=r * 0.963, n=8)
        crown = trunk(1)
        for i in range(3):
            p = crown + V((0.128 * cos(tau * i / 3), -0.109, 0.128 * sin(tau * i / 3)))
            orb(p, (0.14, 0.161, 0.128), choose(["97602b", "edb332", "d69439"]), n=9, m=5)
        for i in range(11 if detail else 8):
            angle = i * 2.4
            yellow = rand(0.12, 0.63) + 0.023 * i
            shade = lerp("168453", "b5ce2f", yellow)
            d = V((cos(angle), 0, sin(angle)))
            v = d.cross(Y).normalized()
            length = rand(1.11, 1.56) if i < 7 else rand(0.69, 1.12)
            lift = rand(0.224, 0.46) if i < 7 else rand(0.64, 1.094)

            def spine(t, d=d, length=length, lift=lift, i=i):
                return crown + d * (length * t) + Y * (lift * sin(t * 2.3) - 1.076 * t * t + 0.045 * i * t)

            # Each blade has a folded central vein, serrated drooping edges
            # and a tapered tip, joined into a closed six-sided ribbon.
            verts = []
            colors = []
            faces = []
            flex = []
            count = 14 if detail else 8
            for j in range(count + 1):
                t = j / count
                mid = spine(t)
                width = (0.024 + sin(pi * t) ** 0.721) * (0.242 if i < 7 else 0.201)
                notch = 0.737 if j % 3 == 1 else 1.0
                w = width * notch
                for lateral, h, forward, amount in [
                    (-1.0, -0.374, 0.42, 0.834),
                    (0.0, 0.119, 0.0, 1.146),
                    (1.0, -0.326, 0.38, 0.925),
                    (0.921, -0.483, 0.399, 0.828),
                    (0.0, -0.11, 0.0, 0.717),
                    (-0.921, -0.413, 0.383, 0.81),
                ]:
                    verts.append(mid + v * w * lateral + Y * width * h + d * width * forward)
                    colors.append(tint(shade, amount * (0.75 + 0.42 * t)))
                    flex.append(0.22 + 0.7 * t)
                if j:
                    for k in range(6):
                        ix = j * 6 + k
                        other = j * 6 + (k + 1) % 6
                        faces.append((ix - 6, other - 6, other, ix))
            faces.extend([list(range(6)), list(range(len(verts) - 6, len(verts)))])
            solid(verts, faces, colors, LEAF, smooth=True, motion=flex)


def reef_fan(pos, size, tone=0):
    with place(pos, rand(-0.7, 0.7), size):
        pigment = ["ff674e", "ef9638", "da6388", "e59bde"][tone % 4]
        path(
            [(0, -0.048, 0), (0.0, 0.276, 0.031), (-0.052, 0.51, 0.023), (0.047, 0.79, -0.021)],
            [0.087, 0.074, 0.059, 0.041],
            pigment,
            PLAIN,
            n=7,
        )
        for s in (-1, 1):
            for j in range(2):
                x = s * (0.39 - 0.147 * j)
                y = 0.125 + 0.343 * j
                pts = [(0.0, y, 0), (x * 0.42, y + 0.049, 0.021), (x, y + 0.275, 0), (x * 0.941, y + 0.464, 0.046)]
                path(pts, [0.059, 0.066, 0.049, 0.042], pigment, PLAIN, n=7)
                orb(pts[-1], 0.043, tint(pigment, 1.141), n=7, m=4)
                path(
                    [pts[2], (x + s * 0.147, y + 0.329, 0.013), (x + s * 0.193, y + 0.477, 0.0)],
                    [0.052, 0.047, 0.027],
                    pigment,
                    n=7,
                )
                orb((x + s * 0.193, y + 0.477, 0.0), 0.028, tint(pigment, 1.232), n=6, m=4)


def limestone_arch():
    verts = []
    colors = []
    faces = []
    steps = 39
    around = 18
    jitter = [rand(-0.107, 0.107) for _ in range(steps + 1)]
    for j in range(steps + 1):
        t = -0.343 + (pi + 0.686) * j / steps
        normal = V((cos(t), sin(t), 0))
        center = normal * 3.328 + V((0.0, -0.356 + 0.215 * sin(t * 3.0), -0.247 * cos(t * 2.0)))
        for i in range(around):
            a = tau * i / around
            r = (
                1.057
                + 0.118 * cos(6 * t)
                + 0.106 * sin(t * 3.21 - a)
                + 0.058 * cos(a * 5 + t)
                + 0.047 * sin(7 * t)
                + jitter[j]
            )
            p = center + normal * (cos(a) * r) + Z * (1.657 * sin(a) * r)
            verts.append(p)
            strata = 0.937 + 0.106 * cos(p.y * 4.371) + rand(-0.036, 0.036)
            colors.append(tint(lerp("a86e58", "ffd79f", 0.52 + 0.419 * cos(a)), strata))
            if j:
                x = j * around + i
                y = j * around + (i + 1) % around
                faces.append((x - around, y - around, y, x))
    faces.extend([list(range(around)), list(range(len(verts) - around, len(verts)))])
    solid(verts, faces, colors, ROCK, smooth=True)


def peak(center, height, radius, tilt):
    n = 31
    noise = [rand(-0.07, 0.067) for _ in range(n)]
    verts = []
    faces = []
    colors = []
    cut = [0.692 + 0.098 * sin(tau * i * 4 / n) + rand(-0.089, 0.046) for i in range(n)]

    def ring(i, t):
        a = tau * i / n
        d = 1.0 + noise[i] + 0.104 * cos(a * 6.0 + t * 0.947) + 0.034 * sin(11.0 * a + t)
        span = (1.0 - min(1.0, t)) ** 0.816 * d * radius + 0.053
        return V(center) + V((cos(a) * span + tilt * t * t, height * t, sin(a) * span * 0.793 + 0.38 * sin(t * 3.42)))

    for j in range(10):
        for i in range(n):
            t = [0, 0.24, 0.428, cut[i] - 0.084, cut[i] - 0.007, cut[i], cut[i] + 0.036, 0.893, 0.969, 1.0][j]
            p = ring(i, t)
            c = lerp("527d86", "7f8398", min(1.0, t * 1.62))
            if j >= 5:
                c = lerp("abcadb", "fbfffd", min(1.0, (t - 0.399) * 1.74))
                p += V((cos(tau * i / n), 0, sin(tau * i / n))) * 0.047
            colors.append(tint(c, 0.93 + 0.201 * cos(i * 1.75 + t) + rand(-0.057, 0.073)))
            verts.append(p)
            if j:
                a = j * n + i
                b = j * n + (i + 1) % n
                faces.append((a - n, b - n, b, a))
    faces.extend([list(range(n)), list(range(len(verts) - n, len(verts)))])
    solid(verts, faces, colors, PLAIN, smooth=True)


def peaks():
    for i in range(5):
        x = (i - 2) * 5.17
        height = rand(10.26, 17.42) - 0.317 * abs(x)
        z = rand(-3.14, 0.528)
        peak((x, -1.718, z), height, rand(5.29, 7.67), rand(-1.87, 1.63))
    for i in range(8):
        stack((i - 3.5) * 3.478, 4.02, rand(2.18, 3.057), rand(1.47, 2.81), rand(0.986, 3.534), GRANITE, n=11)


def cay(style):
    palette = {"coral": SANDSTONE, "alpine": GRANITE, "autumn": OCHRE, "mist": BASALT}[style]
    if style == "mist":
        for i in range(7):
            x = (i - 3) * 1.15
            top = (6.3 - 1.337 * abs(i - 3)) * rand(0.65, 1.24)
            stack(x, rand(-1.28, 1.14), rand(0.65, 1.15), rand(0.811, 1.443), top, palette, n=12)
            if i in (1, 3, 5):
                spruce((x, top, 0.0), 0.574, 1)
        return
    stack(0.0, 0.0, 3.92, 2.216, 0.446 if style == "coral" else 0.907, palette, True, 18)
    for i in range(6):
        a = tau * i / 6
        x = cos(a) * 3.417
        z = sin(a) * 1.848
        stack(x, z, rand(0.716, 1.341), rand(0.614, 1.193), rand(-0.441, 0.477), palette, i % 2 == 0, n=11)
    if style == "coral":
        palm((-1.94, 0.38, -0.03), 1.213, -1.0, False)
        palm((-0.55, 0.44, -0.55), 1.536, 1.15, False)
        palm((1.971, 0.413, 0.143), 0.934, 0.755, False)
        reef_fan((2.88, -0.6, 1.63), 0.83, 1)
    else:
        for i in range(7):
            x = (i - 3) * 0.866
            at = (x, 0.879, rand(-0.918, 0.88))
            if style == "autumn" and i % 3 != 2:
                maple(at, rand(0.72, 1.24), i, False)
            else:
                spruce(at, rand(0.612, 1.418), i, style == "alpine" and i in (1, 4))


def wash(name, bvh):
    # Trace the submerged silhouette. End each strip at water gaps so a bridge
    # or cave remains open, with a thin breaker wrapping each separate foot.
    positions = []
    normals = []
    colors = []
    uv = []
    indices = []
    group = []

    def emit():
        if len(group) < 3:
            return
        base = len(positions) // 3
        for j, (x, z) in enumerate(group):
            h = (z * 2.0 + group[max(0, j - 1)][1] + group[min(len(group) - 1, j + 1)][1]) * 0.25
            for i in range(9):
                t = i / 8.0
                positions.extend((x, 0.0, h - 0.816 + t * 2.199))
                normals.extend((0.0, 1.0, 0.0))
                colors.extend((255, 255, 255, 255))
                uv.extend((j / (len(group) - 1), t))
                if i and j:
                    k = base + j * 9 + i
                    indices.extend((k, k - 1, k - 10, k, k - 10, k - 9))

    for i in range(361):
        x = -11.2 + i * 0.062
        p = bvh.ray_cast(V((x, -0.83, 8.0)), V((0.0, 0.0, -1.0)), 16.0)[0]
        if p is None or (group and abs(p.z - group[-1][1]) > 1.49):
            emit()
            group = []
        if p is not None:
            group.append((x, p.z))
    emit()
    save_glb(name + "_foam", positions, normals, colors, uv, indices)
