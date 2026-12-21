"""Soft upholstered seating and miniature cabinetry with operating drawers."""

from math import copysign, cos, pi, sin

from craft import (
    T,
    V,
    Y,
    box,
    choose,
    hoop,
    lathe,
    motion_group,
    orb,
    path,
    place,
    prism,
    rand,
    rod,
    rot,
    solid,
    tint,
)
from finish import (
    ACCENT,
    BARK_X,
    BRASS,
    CREAM,
    CUSHION,
    GLASS,
    HONEY_X,
    HONEY_Y,
    INK,
    MILK,
    OAK_X,
    OAK_Y,
    OAK_Z,
    PAINT,
    PAPER,
    PLAIN,
    ROPE,
    SEAM,
    TRIM,
    VELVET,
    WHITE,
    bezel,
    button,
    gull,
    sprout,
    stacked_book,
    standing_book,
)


def _signed(value, power):
    return copysign(abs(value) ** power, value)


def _swivel():
    # Five curved cast arms with paired wheels, brass hubs and welted tyres.
    for j in range(5):
        with place((0.0, 0.0, -0.026), T * j / 5.0 + 0.184):
            path(
                [(0.0, 0.217, 0.0), (0.0, 0.201, 0.119), (0.0, 0.163, 0.213), (0.0, 0.129, 0.311), (0.0, 0.118, 0.353)],
                [0.051, 0.044, 0.036, 0.032, 0.034],
                WHITE,
                TRIM,
                n=9,
            )
            path(
                [(0.0, 0.243, 0.081), (0.0, 0.196, 0.201), (0.0, 0.155, 0.314), (0.0, 0.132, 0.351)],
                [0.009, 0.006, 0.005, 0.004],
                WHITE,
                BRASS,
                n=6,
            )
            rod((0.0, 0.061, 0.358), (0.0, 0.124, 0.358), 0.026, WHITE, BRASS, n=8)
            with place((0.0, 0.059, 0.36), -0.31):
                for s in [-1.0, 1.0]:
                    rod((0.009 * s, 0.0, 0.0), (0.042 * s, 0.0, 0.0), 0.059, WHITE, INK, n=13, rounding=0.012)
                    rod((0.038 * s, 0.0, 0.0), (0.046 * s, 0.0, 0.0), 0.034, WHITE, TRIM, n=12, rounding=0.003)
                    rod((0.042 * s, 0.0, 0.0), (0.049 * s, 0.0, 0.0), 0.014, WHITE, BRASS, n=11, rounding=0.003)
    lathe(
        (0.0, 0.0, -0.026),
        [(0.159, 0.051), (0.19, 0.092), (0.251, 0.084), (0.26, 0.058), (0.323, 0.053), (0.335, 0.127), (0.36, 0.133)],
        WHITE,
        TRIM,
        n=16,
    )
    for y, r in [(0.178, 0.078), (0.252, 0.072), (0.314, 0.065)]:
        rod((0.0, y - 0.011, -0.026), (0.0, y + 0.011, -0.026), r, WHITE, BRASS, n=15, rounding=0.006)


def _shell():
    # Upholstery curves forward at the shoulders and reclines around the player's
    # satchel. The centre at 1.05 m is recessed to leave room for hair and hats.
    n = 42
    m = 18

    def point(t, v, back=False):
        top = 1.137 - 0.163 * t * t - 0.012 * (1.0 - cos(t * 5.0 * pi))
        base = 0.435 + 0.083 * t * t
        swell = sin(v * pi)
        x = t * (0.304 + 0.083 * swell + 0.05 * v)
        y = base + (top - base) * v
        z = -0.321 - 0.086 * v * v + 0.087 * t * t + 0.015 * abs(sin(t * pi * 2.5)) * swell
        z += 0.013 * swell * (1.0 - t * t)
        if back:
            z -= 0.065 + 0.036 * swell
        return V((x, y, z))

    vs, cs, fs = [], [], []
    for side in range(2):
        for j in range(m + 1):
            v = j / m
            for i in range(n + 1):
                t = i * 2.0 / n - 1.0
                p = point(t, v, bool(side))
                vs.append(p)
                crease = abs(sin(t * 2.5 * pi))
                tone = (0.74 + 0.25 * crease**0.397) * (0.66 + 0.33 * v) if side == 0 else 0.691
                cs.append(tint("BFFFF9", tone))
                if i and j:
                    k = len(vs) - 1
                    fs.append([k, k - 1, k - n - 2, k - n - 1])
    offset = (m + 1) * (n + 1)
    outline = list(range(n + 1)) + [j * (n + 1) + n for j in range(1, m + 1)]
    outline += list(range(offset - 2, m * (n + 1) - 1, -1)) + [j * (n + 1) for j in range(m - 1, 0, -1)]
    for j, k in enumerate(outline):
        p = outline[j - 1]
        fs.append([p, k, k + offset, p + offset])
    solid(vs, fs, cs, VELVET, bevel=0.021, smooth=True, segments=3)
    path([(vs[i] + vs[i + offset]) * 0.5 for i in outline], 0.008, "FBE6BA", SEAM, n=7, close=True)
    for side in (-1.0, 1.0):
        for a in [0.397, 0.793]:
            samples = [point(side * a, v / 18.0) for v in range(4, 19)]
            path(samples, 0.004, "B7CAC6", TRIM, n=6)
            p = samples[0]
            button(p.x, p.y, p.z, 0.017, 0.012)
        # Twin uprights tie the padded back to the seat.
        path(
            [
                (side * 0.21, 0.366, -0.216),
                (side * 0.243, 0.369, -0.312),
                (side * 0.243, 0.42, -0.362),
                (side * 0.258, 0.591, -0.378),
                (side * 0.254, 0.74, -0.374),
            ],
            [0.027, 0.024, 0.024, 0.02, 0.024],
            WHITE,
            OAK_Y,
            n=8,
        )
    p = point(0.0, 0.529, True)
    button(p.x, p.y, p.z - 0.009, 0.071, 0.03, BRASS, n=19)
    button(p.x, p.y, p.z - 0.026, 0.059, 0.012, TRIM, n=18)
    gull((p.x, p.y, p.z - 0.033), 0.091, CREAM)


def _cushion(w, d, z, y, height, tag, tone, cord=True):
    """Matched upholstery and piping. Round the corners in both axes."""
    n = 32
    k = 10
    vs, faces, cs = [], [], []
    for i in range(k + 1):
        t = pi * (i / k - 0.5) * 0.998
        r = cos(t) ** 0.603
        h = _signed(sin(t), 0.636)
        for j in range(n):
            a = j * T / n
            vs.append((w * r * _signed(cos(a), 0.577), y + h * height, z + d * r * _signed(sin(a), 0.577)))
            cs.append(tint(tone, 0.927 + 0.142 * h))
            if i:
                a = (i - 1) * n + j
                b = (i - 1) * n + (j + 1) % n
                faces.append([a, a + n, b + n, b])
    faces.extend([list(range(n)), list(range(n * k, n * (k + 1)))])
    solid(vs, faces, cs, tag, smooth=True)
    if cord:
        path(vs[n * 5 : n * 6], 0.0064, WHITE, SEAM, n=6, close=True)


def desk_chair():
    _swivel()
    with motion_group(-6.0):
        _shell()
        _cushion(0.355, 0.202, -0.083, 0.366, 0.028, OAK_X, WHITE, False)
        _cushion(0.364, 0.215, -0.088, 0.436, 0.069, VELVET, "DFFBF1", True)
        # Splayed side arms stay outside the elbows even during a seated wave.
        for side in (-1.0, 1.0):
            x = 0.414 * side
            path(
                [
                    (0.246 * side, 0.365, -0.043),
                    (0.37 * side, 0.38, -0.041),
                    (x, 0.421, -0.051),
                    (x, 0.607, -0.065),
                    (x, 0.68, -0.073),
                ],
                [0.029, 0.03, 0.024, 0.022, 0.026],
                WHITE,
                BRASS,
                n=9,
            )
            box((x, 0.684, -0.061), (0.102, 0.044, 0.376), WHITE, OAK_Z, 0.021)
            orb((x, 0.717, -0.061), (0.057, 0.029, 0.194), "D9F4ED", CUSHION, n=16, m=6, exponent=0.59)
        path([(0.057, 0.315, 0.006), (0.218, 0.325, 0.061), (0.293, 0.322, 0.099)], 0.011, WHITE, BRASS, n=7)
        orb((0.293, 0.322, 0.099), (0.046, 0.022, 0.033), WHITE, INK, n=9, m=5)


def _pull(x, y, z, span=0.128, drop=0.026):
    """Cast handle. Back plates and rivets stay attached to the drawer face."""
    for s in [-1.0, 1.0]:
        button(x + span * 0.5 * s, y, z + 0.003, 0.018, 0.011, BRASS, n=11)
    path(
        [
            (x - span * 0.5, y, z),
            (x - span * 0.5, y - drop * 0.25, z + 0.026),
            (x - span * 0.37, y - drop, z + 0.031),
            (x + span * 0.37, y - drop, z + 0.031),
            (x + span * 0.5, y - drop * 0.25, z + 0.026),
            (x + span * 0.5, y, z + 0.0),
        ],
        0.0092,
        WHITE,
        BRASS,
        n=8,
    )


def _file_box(at, w, h, d, style=PAINT, slide=0.0, cane=False):
    # The face, case and handle slide together inside a stationary frame.
    # A separate set of motion ids lets us reveal the tabs individually.
    with place(at), motion_group(slide):
        box((0.0, h * 0.5, d * 0.5 - 0.014), (w, h, 0.036), WHITE, style, 0.014, segments=3)
        box((0.0, 0.021, -0.011), (w - 0.025, 0.036, d - 0.032), WHITE, OAK_X, 0.007)
        for side in [-1.0, 1.0]:
            box(((w * 0.5 - 0.021) * side, h * 0.44, -0.009), (0.023, h * 0.84, d - 0.041), WHITE, HONEY_Y, 0.007)
        box((0.0, h * 0.416, -d * 0.5 + 0.014), (w - 0.041, h * 0.792, 0.018), WHITE, OAK_X, 0.007)
        if cane:
            box((0.0, h * 0.5, d * 0.5 + 0.003), (w - 0.043, h - 0.036, 0.017), "F3D5AD", ROPE, 0.007)
            bezel(0.0, h * 0.5, d * 0.5 + 0.012, w - 0.047, h - 0.039, 0.019, 0.007, HONEY_X)
            _pull(0.0, h * 0.568, d * 0.5 + 0.013, 0.164, 0.031)
        else:
            box((0.0, h * 0.5, d * 0.5 + 0.009), (w - 0.044, h - 0.037, 0.017), WHITE, style, 0.007)
            _pull(0.0, h * 0.539, d * 0.5 + 0.013, min(w * 0.33, 0.17), 0.016)
    if slide:
        # A maximum of five coloured tabs, one for each of the first actual
        # items inside this cabinet. The empty drawer has no tabs.
        for j in range(5):
            z = d * 0.5 - 0.051 - 0.014 * j
            c = choose(("D67456", "6AA1A0", "CE9245", "EBBB4E", "6690A5"))
            with place(at), motion_group((-7.0 if slide == -4.0 else -12.0) - j):
                box((0.0, h * 0.537, z), (w - 0.101, h * 0.654, 0.009), MILK, PAPER, 0.003, segments=1)
                box((0.0, h * 0.536, z + 0.006), (w - 0.084, h * 0.727, 0.003), c, PAPER, 0.001, segments=1)
                box(
                    ((j - 2) * w * 0.15, h * 0.908, z + 0.006),
                    (min(0.104, w * 0.135), 0.019, 0.003),
                    c,
                    PAPER,
                    0.001,
                    segments=1,
                )


def _feet(width, depth, height, style=OAK_Y):
    """Tapered splayed legs with brass ferrules."""
    for x in (-1.0, 1.0):
        for z in (-1.0, 1.0):
            a = V((x * width * 0.5, 0.009, z * depth * 0.5))
            b = V((x * (width * 0.5 - 0.043), height, z * (depth * 0.5 - 0.052)))
            rod(a, b, 0.043, WHITE, style, top=0.067, n=10, rounding=0.009)
            lathe(a, [(0.0, 0.041), (0.007, 0.046), (0.019, 0.045), (0.026, 0.038)], WHITE, BRASS, n=11)
            rod(a - Y * 0.009, a + Y * 0.012, 0.047, WHITE, BARK_X, n=12, rounding=0.007)


def _slab(width, depth, height, binding=PAINT):
    box((0.0, height - 0.062, 0.0), (width - 0.013, 0.066, depth - 0.013), WHITE, OAK_X, 0.025, segments=3)
    box((0.0, height - 0.042, 0.0), (width - 0.005, 0.019, depth - 0.005), WHITE, binding, 0.009)
    box((0.0, height - 0.022, 0.0), (width, 0.044, depth), WHITE, HONEY_X, 0.022, segments=4)
    # A line of inlaid wood laid flush with the top.
    with place((0.0, height - 0.003, 0.0), rotation=rot("X", -pi * 0.5)):
        bezel(0.0, 0.0, 0.0, width - 0.088, depth - 0.091, 0.045, 0.0038, OAK_X)


def workbench():
    _slab(2.694, 1.073, 0.859)
    # A recessed cable trough keeps the whole work surface available.
    box((0.0, 0.496, -0.452), (1.82, 0.453, 0.058), WHITE, OAK_X, 0.026)
    for j in range(11):
        box(((j - 5) * 0.116, 0.507, -0.416), (0.099, 0.396, 0.025), WHITE, OAK_Y, 0.009)
    box((0.0, 0.42, -0.375), (1.414, 0.164, 0.041), WHITE, BARK_X, 0.018)
    box((0.0, 0.49, -0.358), (1.371, 0.021, 0.122), WHITE, HONEY_X, 0.01)
    # A curved cable gland visible from the back of the desk.
    with place((0.0, 0.668, -0.485), pi):
        box((0.0, 0.0, 0.0), (0.363, 0.094, 0.024), WHITE, BARK_X, 0.011)
        bezel(0.0, 0.0, 0.012, 0.324, 0.075, 0.034, 0.008, BRASS)
        for i in (-1.0, 0.0, 1.0):
            button(i * 0.082, 0.0, 0.013, 0.023, 0.008, INK, n=12)
    for sign in [-1.0, 1.0]:
        with place((sign * 0.979, 0.0, -0.012)):
            _feet(0.427, 0.76, 0.183)
            box((0.0, 0.146, 0.0), (0.607, 0.088, 0.954), WHITE, OAK_X, 0.024)
            box((0.0, 0.197, 0.0), (0.569, 0.026, 0.906), WHITE, TRIM, 0.012)
            box((0.0, 0.481, -0.424), (0.574, 0.596, 0.034), WHITE, OAK_Y, 0.013)
            for side in (-1.0, 1.0):
                x = 0.266 * side
                box((x, 0.479, 0.0), (0.047, 0.601, 0.906), WHITE, OAK_Y, 0.018)
                box((x, 0.498, 0.446), (0.051, 0.602, 0.036), WHITE, HONEY_Y, 0.014)
                for y in (0.247, 0.717):
                    button(x, y, 0.467, 0.009, 0.009)
                if side == sign:
                    for k in range(7):
                        z = -0.33 + 0.108 * k
                        box((x + 0.023 * side, 0.483, z), (0.018, 0.489, 0.087), WHITE, HONEY_Y, 0.009)
            box((0.0, 0.758, 0.02), (0.572, 0.061, 0.896), WHITE, OAK_X, 0.014)
            if sign < 0.0:
                for k in range(3):
                    _file_box(
                        (0.0, 0.221 + 0.168 * k, 0.01),
                        0.465,
                        0.156,
                        0.838,
                        PAINT if k == 2 else HONEY_X,
                        -4.0 if k == 2 else 0.0,
                    )
            else:
                _file_box((0.0, 0.221, 0.01), 0.465, 0.238, 0.838, OAK_X, 0.0, True)
                box((0.0, 0.475, 0.0), (0.509, 0.035, 0.891), WHITE, OAK_X, 0.013)
                for j in range(3):
                    x = (j - 1) * 0.144
                    box((x, 0.59, 0.214), (0.136, 0.192, 0.368), WHITE, TRIM if j % 2 else ACCENT, 0.012)
                    box((x, 0.617, 0.398), (0.098, 0.055, 0.009), MILK, PAPER, 0.004)
                    button(x, 0.54, 0.402, 0.019, 0.008, BRASS, n=9)
                    button(x, 0.54, 0.407, 0.011, 0.005, INK, n=9)
                    box((x, 0.617, 0.404), (0.061, 0.008, 0.004), WHITE, BARK_X, 0.001)
            box((0.0, 0.738, 0.0), (0.595, 0.022, 0.946), WHITE, BRASS, 0.009)
    # Shallow central pencil drawer above the knee opening.
    box((0.0, 0.752, 0.208), (1.35, 0.077, 0.495), WHITE, OAK_X, 0.018)
    box((0.0, 0.751, 0.46), (1.239, 0.058, 0.026), WHITE, HONEY_X, 0.01)
    _pull(0.0, 0.763, 0.476, 0.223, 0.018)


def tea_table():
    _slab(1.716, 0.974, 0.489, BARK_X)
    _feet(1.423, 0.722, 0.416)
    # Rounded, open sides carry the low cane magazine rack.
    box((0.0, 0.139, 0.0), (1.328, 0.044, 0.651), WHITE, OAK_X, 0.022)
    box((0.0, 0.161, 0.0), (1.231, 0.027, 0.609), "EFC985", ROPE, 0.012)
    for z in [-0.318, 0.318]:
        box((0.0, 0.173, z), (1.316, 0.039, 0.032), WHITE, HONEY_X, 0.014)
    for side in (-1.0, 1.0):
        x = 0.591 * side
        box((x, 0.317, 0.0), (0.045, 0.173, 0.776), WHITE, OAK_Z, 0.013)
    box((0.0, 0.315, -0.427), (1.207, 0.148, 0.029), WHITE, OAK_X, 0.013)
    # The tray glides below the top, with a woven front and curved brass handles.
    box((0.0, 0.237, 0.0), (1.186, 0.027, 0.886), WHITE, BARK_X, 0.01)
    _file_box((0.0, 0.259, 0.019), 1.11, 0.12, 0.837, PAINT, -5.0, True)
    with motion_group(-5.0):
        for x in [-0.417, 0.425]:
            button(x, 0.322, 0.454, 0.012, 0.01)
    for x in [-0.632, 0.632]:
        for z in [-0.366, 0.366]:
            rod((x, 0.203, z), (x, 0.412, z), 0.021, WHITE, HONEY_Y, n=9)


def _globe(center):
    with place(center):
        lathe(
            (0.0, 0.0, 0.0),
            [(0.0, 0.109), (0.019, 0.114), (0.035, 0.109), (0.047, 0.054), (0.105, 0.021)],
            WHITE,
            OAK_Y,
            n=12,
        )
        with place((0.0, 0.227, 0.0), rotation=rot("Z", -0.312)):
            hoop((0.0, 0.0, 0.0), 0.161, 0.009, WHITE, BRASS, n=27, sides=7)
            rod((0.0, -0.168, 0.0), (0.0, 0.169, 0.0), 0.009, WHITE, BRASS, n=9)
            orb((0.0, 0.0, 0.0), 0.143, "70BDCB", GLASS, n=18, m=11)
            for j in range(4):
                with place((0.0, 0.0, 0.0), j * pi * 0.5):
                    for k in range(5):
                        with place(
                            (0.0, 0.0, 0.0), rotation=rot("X", rand(-0.81, 0.608)) @ rot("Y", rand(-0.42, 0.427))
                        ):
                            orb(
                                (0.0, 0.0, 0.141),
                                (rand(0.028, 0.054), rand(0.021, 0.046), 0.011),
                                choose(("A0C362", "8EB749", "AAC762")),
                                n=7,
                                m=4,
                            )
            hoop((0.0, 0.0, 0.0), 0.146, 0.004, MILK, PLAIN, n=24, sides=5, plane="y")


def _book_run(x, y, count, depth=0.298):
    for i in range(count):
        w = rand(0.063, 0.091)
        h = rand(0.225, 0.312)
        standing_book((x + w * 0.5, y, rand(-0.018, 0.041)), w, h, depth, tags=i % 3 != 1)
        x += w + 0.004
    return x


def _open_arch(offset, shelf_y):
    # A light wooden fan-shaped reveal over each of the top compartments.
    with place((offset, shelf_y, 0.0)):
        for sign in [-1.0, 1.0]:
            with place((0.0, 0.0, sign * 0.213), turn=pi if sign < 0 else 0.0):
                arch = [(-0.421 * cos(j * pi / 24), 0.134 * sin(j * pi / 24)) for j in range(25)]
                prism(arch + [(0.421, 0.167), (-0.421, 0.167)], 0.0, 0.024, WHITE, HONEY_X, 0.008)
                path([(x, y, 0.011) for x, y in arch], 0.012, WHITE, PAINT, n=8)
                button(0.0, 0.15, 0.016, 0.011, 0.009)


def book_divider():
    _feet(1.667, 0.381, 0.176)
    box((0.0, 0.129, 0.0), (1.921, 0.081, 0.482), WHITE, OAK_X, 0.028)
    box((0.0, 0.178, 0.0), (1.893, 0.026, 0.461), WHITE, BRASS, 0.011)
    for x in [-0.909, 0.0, 0.909]:
        box((x, 0.922, 0.0), (0.079, 1.55, 0.436), WHITE, OAK_Y, 0.023, segments=3)
        for side in [-1.0, 1.0]:
            box((x, 0.941, 0.219 * side), (0.059, 1.474, 0.023), WHITE, HONEY_Y, 0.011)
            for y in [0.231, 0.472, 0.879, 1.26, 1.652]:
                button(x, y, 0.23 * side, 0.011, 0.006)
    for y in [0.483, 0.874, 1.272]:
        box((0.0, y, 0.0), (1.843, 0.048, 0.422), WHITE, OAK_X, 0.016)
        for side in [-1.0, 1.0]:
            box((0.0, y, 0.211 * side), (1.818, 0.039, 0.019), WHITE, HONEY_X, 0.007)
    for side in [-1.0, 1.0]:
        _open_arch(0.454 * side, 1.536)
        _file_box((0.454 * side, 0.192, 0.0), 0.816, 0.253, 0.405, HONEY_X, -5.0 if side < 0.0 else 0.0, True)
        box((side * 0.453, 0.325, -0.216), (0.847, 0.254, 0.024), WHITE, PAINT, 0.011)
    box((0.0, 1.699, 0.0), (1.936, 0.079, 0.499), WHITE, OAK_X, 0.023, segments=3)
    box((0.0, 1.738, 0.0), (1.872, 0.042, 0.44), WHITE, HONEY_X, 0.021)
    # Reversible room divider. Both sides carry shelves and personal effects.
    edge = _book_run(-0.861, 0.511, 5)
    standing_book((edge + 0.104, 0.517, 0.02), 0.067, 0.275, 0.289, "64819D", 0.296)
    for i in range(3):
        stacked_book((0.267, 0.51 + i * 0.061, 0.024), 0.347, 0.059, 0.296, angle=rand(-0.117, 0.169))
    standing_book((0.504, 0.512, 0.0), 0.076, 0.311, 0.259, "EFB969")
    _book_run(0.56, 0.511, 3)
    _book_run(0.149, 0.899, 8)
    for i in range(2):
        stacked_book((-0.621, 0.899 + i * 0.076, 0.026), 0.377, 0.074, 0.32, angle=rand(-0.099, 0.12))
    sprout((-0.231, 0.9, 0.0), 1.17)
    _globe((-0.465, 1.299, 0.0))
    for j in range(3):
        x = 0.182 + j * 0.124
        box((x, 1.433, 0.0), (0.116, 0.271, 0.307), WHITE, TRIM if j % 2 else PAINT, 0.009)
        for side in [-1.0, 1.0]:
            button(x, 1.36, side * 0.154, 0.024, 0.012, BRASS, n=9)
            button(x, 1.36, side * 0.161, 0.014, 0.008, INK, n=9)
            box((x, 1.487, 0.154 * side), (0.079, 0.083, 0.007), MILK, PAPER, 0.003)
            for y in (1.47, 1.492):
                box((x, y, 0.159 * side), (0.047, 0.006, 0.004), WHITE, OAK_X, 0.001)
    sprout((0.676, 1.301, 0.0), 0.963, ACCENT)
