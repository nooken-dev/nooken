"""Barn owl on lighthouse watch, in the island field-kit rest pose."""

from math import cos, pi, sin

from mesh import circle, curve, line, loft, orb, part, reset, strand, surface, vertex
from neighbors import field_book, pencil
from player import SIDES, arms, phone


def face_depth(x, y):
    # Same superellipsoid as the skull. The disc follows it around the temples.
    return .344 * (1 - abs(x / .426)**2.2 - abs((y - 1.196) / .354)**2.2)**(1 / 2.2)


def facial_disc():
    # Mirror a half-heart, then roll the biscuit rim into the ivory facial disc.
    half = [(0, 1.347), (.053, 1.406), (.13, 1.446), (.214, 1.443),
            (.293, 1.393), (.344, 1.305), (.351, 1.211), (.316, 1.12),
            (.24, 1.037), (.125, .965), (.042, .928), (0, .92)]
    outline = [(-x, y) for x, y in half] + half[-2:0:-1]
    border = curve(outline[-1:] + outline + outline[:2], 3)[3:-4]
    rings = []
    for scale, lift, color in [(1.02, -.016, "cocoa"), (1.015, .005, "cocoa"),
                               (.985, .017, "honey"), (.93, .019, "biscuit"),
                               (.91, .021, "vanilla"), (.82, .024, "vanilla"),
                               (.7, .026, "sugar"), (.55, .026, "sugar"),
                               (.4, .026, "sugar"), (.25, .026, "sugar"),
                               (.1, .026, "sugar"), (.012, .026, "sugar")]:
        ring = []
        for x, y in border:
            x, y = x * scale, 1.196 + (y - 1.196) * scale
            ring.append(vertex((x, y, face_depth(x, y) + lift), color,
                               1 + (y - 1.196) * .28, (.5 + x, y - .7)))
        rings.append(ring)
    surface(rings, cap=False)
    part("Head").faces.append(tuple(rings[-1]))


def eyes():
    for s, k in SIDES:
        x, y, z = s * .158, 1.219, .352
        angle = (0, s * .29, 0)
        part("Eye" + k, (x, y, z), "Head")
        orb((x, y, z - .006), (.09, .094, .034), "chocolate", 24, 14, rot=angle)
        orb((x, y - .004, z + .004), (.08, .083, .029), "honey", 24, 14, rot=angle)
        orb((x, y + .006, z + .016), (.068, .07, .026), "ink", 24, 14, rot=angle)
        orb((x - .023, y + .037, z + .038 + s*.007), (.021, .022, .008), "spark", 14, 8, rot=angle)
        orb((x + .027, y - .027, z + .035 - s*.008), (.01, .01, .005), "biscuit", 10, 6)
        part("Lash" + k, (x, y, z), "Head")
        line([(x + dx, y + .016 - 7*dx*dx, z + .01 - s*.29*dx)
              for dx in (-.07, -.035, 0, .035, .07)], .011, "chocolate", 8)
        part("Brow" + k, (x, 1.341, .329), "Head")
        strand([(x + s*dx, h, face_depth(x + s*dx, h) + .024, r, .012)
                for dx, h, r in [(-.054, 1.336, .005), (-.019, 1.356, .017),
                                 (.025, 1.356, .018), (.064, 1.333, .003)]], "cocoa", 10, 3)


def plumage():
    # Project teardrop markings onto the same rounded crown from every side.
    # Staggering the rows leaves a clear border around the heart and headset.
    def feather(angle, height, width, length, color, lift=0):
        def project(p, a, t):
            x = sin(angle) + p.x * (1 + .48*p.y/length) * cos(angle)
            y = height + p.y
            z = cos(angle) - p.x * (1 + .48*p.y/length) * sin(angle)
            r = ((1 - abs(y)**2.2) / (abs(x)**2.2 + abs(z)**2.2))**(1/2.2)
            return (.426*x*r + (p.z + lift)*sin(angle), .354*y, .344*z*r + (p.z + lift)*cos(angle))

        orb((0, 1.196, 0), (width, length, .009), color, 10, 8, shape=project)

    for i in range(-2, 3):
        feather(i*.42, .89 - abs(i)*.016, .121, .067, "honey" if i%2 else "biscuit")
    for i in range(-4, 5):
        feather(pi+i*.44, .6, .115, .149, "cocoa")
        feather(pi+i*.44, .59, .055, .076, "biscuit", .007)
    for i in range(-5, 5):
        feather(pi+(i+.5)*.39, .23, .085, .122, "oat")
    for i in range(-4, 5):
        feather(pi+i*.415, -.127, .082, .104, "cocoa")
        feather(pi+i*.415, -.133, .039, .054, "cloud", .007)


def head():
    part("Head", (0, .859, .01), "Body")
    orb((0, 1.196, 0), (.426, .354, .344), "caramel", 48, 28, e=2/2.2)
    plumage()
    facial_disc()
    for s, k in SIDES:
        orb((s*.232, 1.103, .312), (.049, .022, .012), "sorbet", 16, 8, rot=(.25, s*.48, 0))
        for j in range(2):
            x, y = .163 + j*.041, 1.055 + j*.019
            orb((s*x, y, face_depth(x, y)+.023), (.009, .013, .005),
                "honey", 10, 6, rot=(.38, s*.42, -s*.3))
    # A small hooked bill. The lower mandible swaps with the island smile.
    loft([(1.103, .005, .006, 0, .421), (1.137, .034, .033, 0, .404),
          (1.177, .058, .051, 0, .388), (1.201, .039, .036, 0, .373),
          (1.21, .011, .01, 0, .368)], "sunny", 20, 3)
    part("Smile", (0, 1.139, .376), "Head")
    orb((0, 1.139, .381), (.044, .035, .028), "clay")
    part("Joy", (0, 1.12, .376), "Head")
    orb((0, 1.118, .378), (.053, .051, .025), "chocolate", 18, 10)
    orb((0, 1.092, .397), (.03, .015, .009), "tongue", 12, 8)
    orb((0, 1.077, .381), (.044, .02, .026), "honey")
    eyes()


def compass():
    # Brass compass in a recessed leather case on a V-shaped lanyard.
    for s, k in SIDES:
        line([(s*.135, .79, .116), (s*.13, .73, .154), (s*.092, .668, .193),
              (s*.033, .59, .218)], .014, "leather", 8, 3)
    orb((0, .538, .217), (.093, .093, .027), "bark", 24, 12)
    circle((0, .538, .238), (.074, .074), .012, "gold", 28)
    orb((0, .538, .235), (.07, .07, .014), "navy", 24, 10)
    for s, color in [(1, "sorbet"), (-1, "sugar")]:
        strand([(0, .538, .25, .023, .005), (s*.03, .538+s*.051, .247, .002, .003)], color, 8)
    orb((0, .538, .255), (.011, .011, .006), "gold", 10, 6)


def jacket():
    part("Body", (0, .437, 0), "Root")
    orb((0, .454, 0), (.225, .212, .189), "vanilla", 20, 12, e=.89)
    loft([(.37, .224, .19), (.397, .249, .214), (.53, .251, .218),
          (.69, .234, .20), (.778, .18, .158), (.829, .11, .12)], "teal", 28, 2)
    loft([(.374, .228, .196), (.384, .244, .212), (.412, .254, .218)], "deepsea", 28)
    loft([(.409, .254, .219), (.424, .254, .219)], "mint", 28)
    orb((0, .791, 0), (.224, .082, .202), "deepsea", 24, 10, e=.78)
    orb((0, .842, 0), (.147, .083, .15), "vanilla", 20, 10)
    for s, k in SIDES:
        angle = (0, s*.56, 0)
        orb((s*.141, .524, .174), (.058, .073, .022), "deepsea", 14, 8, e=.48, rot=angle)
        orb((s*.144, .578, .179), (.062, .022, .022), "mint", 14, 8, e=.55, rot=angle)
        orb((s*.154, .568, .198), (.011, .011, .006), "butter", 10, 6, rot=angle)
    compass()
    # Beacon and sweeping beams embroidered across the back.
    loft([(.47, .059, .013, 0, -.214), (.615, .032, .01, 0, -.212)], "sugar", 12)
    orb((0, .635, -.21), (.037, .029, .013), "gold", 12, 8, e=.56)
    loft([(.655, .054, .014, 0, -.206), (.687, .005, .005, 0, -.203)], "sorbet", 12)
    for s, k in SIDES:
        strand([(s*.055, .635, -.205, .008, .007), (s*.106, .635, -.19, .021, .008),
                (s*.152, .635, -.164, .036, .009)], "butter", 8, 2)


def wings():
    arms("teal", "mint", "caramel", "bark", True)
    for s, k in SIDES:
        # Flight feathers fan backwards along the upper arm, clear of the grasp.
        part("Arm" + k)
        for i, color in enumerate(("bark", "cocoa", "caramel")):
            z = -.125 + i*.067
            strand([(s*.248, .701, -.021, .038, .032),
                    (s*.3, .616, z*.55, .067, .044),
                    (s*.328, .517 + i*.018, z-.015, .064, .039),
                    (s*.334, .413 + i*.033, z-.091, .041, .028),
                    (s*.323, .381 + i*.038, z-.139, .006, .007)],
                   color, 14, 3, out=(s, 0, 0))
        orb((s*.305, .631, -.038), (.059, .111, .114), "oat", 18, 12, rot=(.33, 0, s*.26))
        for j in range(3):
            orb((s*(.361 if j == 1 else .352), .607 + .023*(j%2), -.084 + j*.043),
                (.01, .025, .014), "cloud", 10, 6, rot=(.49, 0, s*.24))
    part("Tail", (0, .41, -.128), "Body")
    for i in (-1, 1, 0):
        strand([(0, .43, -.131, .063, .046), (i*.073, .398, -.24, .075, .046),
                (i*.121, .355, -.328, .061, .037), (i*.13, .342, -.365, .008, .005)],
               "cocoa" if i else "caramel", 14, 3, out=(0, 1, 0))


def feet():
    for s, k in SIDES:
        x = s * .098
        part("Thigh" + k, (x, .437, 0), "Root")
        orb((x, .35, .003), (.093, .148, .11), "vanilla", 16, 10, e=.89)
        part("Calf" + k, (x, .26, .006), "Thigh" + k)
        orb((x, .203, 0), (.068, .136, .074), "vanilla", 16, 10)
        part("Foot" + k, (x, .104, 0), "Calf" + k)
        loft([(0, .066, .088, x, .034), (.012, .082, .097, x, .035),
              (.061, .089, .099, x, .035), (.096, .084, .094, x, .025),
              (.12, .073, .076, x, .01), (.157, .063, .065, x)], "honey", 18, 2, ex=.84)
        for i in (-1, 0, 1):
            orb((x + i*.048, .046, .106 - abs(i)*.012), (.039, .043, .064), "gold", 14, 8)


def make():
    reset()
    part("Root")
    jacket()
    wings()
    feet()
    head()
    pencil()
    phone()
    field_book()
