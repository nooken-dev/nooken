"""Bake the meeting collection from the repository root with Blender 5.2.

blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/plugins/meetings/bake.py --

Append model IDs after -- to rebuild individual pieces. Coordinates are in
metres, Y up, +Z facing the room. All fittings share the body's draw surface.
"""
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE.parents[1] / "objects"))
import clay
from clay import (
    ACCENT, BRASS, FABRIC, HONEY, INK, MAIN, OAK, POP, SEA, SHADE,
    SHELL, WEAVE, add, at, bezier, box, coin, cyl, loop,
    paint, pi, rod, rounded, ry, rz, seed, shop, slab, small, tube,
)

clay.OUT = HERE.parents[2] / "island" / "plugins" / "meetings"
clay.OUT.mkdir(parents=True, exist_ok=True)
UPRIGHT = paint("oak", "grain_up")
SOLE = paint("shade", "rubber")
WALNUT = paint("bark", "wood")
STEEL = paint("354558", "metal")
GLASS = paint("182438", "ceramic")


def whiteboard():
    shop.reset("whiteboard", (2.52, .60, 2.22))
    # Swivel castors under bent enamel skids. The bright axle ends are
    # visible from either side of the board.
    for side in (-1, 1):
        with at((side * 1.046, 0, 0)):
            for end in (-1, 1):
                with at((0, 0, end * .222), ry(side * end * .30)):
                    cyl((0, .056, 0), .056, .068, INK, rz(pi / 2), .008, 16)
                    cyl((0, .056, 0), .033, .076, MAIN, rz(pi / 2), .004, 14, steps=1)
                    cyl((0, .056, 0), .014, .081, BRASS, rz(pi / 2), .003, 10, steps=1)
                    cyl((0, .119, 0), .033, .049, STEEL, n=12, steps=1)
            slab((0, .159, 0), (.144, .064, .60), SHADE, .070, .018, n=5)
            slab((0, .18, 0), (.14, .051, .596), MAIN, .069, .018, n=5)
            box((0, .487, 0), (.106, .607, .094), UPRIGHT, .019, .016)
            for y in (.225, .703):
                slab((0, y, 0), (.132, .066, .134), SHADE, .037, .009)
                slab((0, y + .026, 0), (.135, .016, .137), BRASS, .037, .004)
            for end in (-1, 1):
                rod((0, .196, end * .179), (0, .391, end * .027), .021, MAIN, n=10)
    box((0, .461, -.018), (2.09, .073, .056), SHADE, .024, .011)
    # Ash surround, mint reveal and porcelain writing surface. Keep the
    # marker rail, magnets and fasteners outside the 16:9 drawing area.
    box((0, 1.48, 0), (2.52, 1.48, .114), HONEY, .129, .024, n=7)
    box((0, 1.48, -.054), (2.378, 1.35, .021), SHADE, .073, .009, n=5)
    # Brass-ended rear handles and a pressed maker's mark.
    with at((0, 1.48, -.065), ry(pi)):
        coin((0, 0, 0), .136, .012, MAIN, n=28)
        coin((0, 0, .007), .121, .012, SHADE, n=28)
        seed(0, 0, .015, .184)
        for side in (-1, 1):
            x = 1.046 * side
            for y in (-.193, .193):
                coin((x, y, .026), .038, .068, BRASS, n=14)
            box((x, 0, .057), (.058, .446, .053), UPRIGHT, .029, .015)
            box((x, -.646, 0), (.147, .182, .034), MAIN, .028, .008)
            coin((x, -.603, .018), .017, .015, BRASS, n=12)
    box((0, 1.48, .05), (2.441, 1.421, .032), MAIN, .094, .012, n=6)
    box((0, 1.48, .058), (2.381, 1.36, .023), "fbfbef", .053, .008, n=5)
    loop((0, 1.48, .064), 2.39, 1.371, .061, .006, SHADE, n=5, k=6)
    for side in (-1, 1):
        for end in (-1, 1):
            coin((side * 1.188, 1.48 + end * .673, .067), .017, .012, BRASS, n=12)
    for j, cap in enumerate((ACCENT, POP, SHADE)):
        x = -.981 + j * .066
        coin((x, 2.17, .072), .028, .019, INK, n=14)
        coin((x, 2.171, .082), .026, .018, cap, n=16, bevel=.006, steps=2)
    slab((0, .74, .128), (1.797, .064, .238), OAK, .073, .014, n=5)
    slab((0, .773, .151), (1.716, .009, .153), SOLE, .063, .002)
    box((0, .759, .236), (1.695, .068, .036), MAIN, .033, .01)
    for side in (-1, 1):
        slab((side * .819, .778, .15), (.063, .039, .197), BRASS, .03, .009)
    for j, ink in enumerate(("2164bc", "db3949", "179783", "363348")):
        x = -.617 + j * .274
        color = paint(ink, "plastic")
        with at((x, .799, .143 + (j % 2) * .032), ry((j - 1.5) * .119)):
            rod((-.116, 0, 0), (.078, 0, 0), .021, SHELL, n=12, bevel=.004)
            rod((-.124, 0, 0), (-.10, 0, 0), .021, color, n=12, bevel=.004)
            rod((.057, 0, 0), (.125, 0, 0), .024, color, n=12, bevel=.005)
            small((.082, .022, 0), (.074, .009, .015), color)
    with at((.606, .78, .153), ry(-.16)):
        slab((0, .011, 0), (.239, .029, .122), paint("3d4754", "felt"), .034, .006)
        slab((0, .03, 0), (.242, .022, .124), HONEY, .031, .007)
        slab((0, .047, 0), (.169, .031, .086), MAIN, .042, .013)


def meeting_tv():
    shop.reset("meeting_tv", (2.34, .60, 2.14))
    # Weighted plinth with a floating timber lip and dual risers.
    for side in (-1, 1):
        for end in (-1, 1):
            slab((side * .568, .016, end * .188), (.224, .032, .128), INK, .057, .007)
    slab((0, .058, 0), (1.505, .078, .6), STEEL, .199, .024, n=7)
    slab((0, .095, 0), (1.477, .053, .58), OAK, .194, .017, n=7)
    slab((0, .123, -.08), (.847, .037, .211), STEEL, .094, .011, n=5)
    for side in (-1, 1):
        x = .264 * side
        box((x, .668, -.095), (.117, 1.095, .102), STEEL, .026, .019)
        box((x, .431, -.039), (.075, .605, .022), UPRIGHT, .023, .007)
        for y in (.158, .51):
            slab((x, y, -.084), (.132, .024, .132), BRASS, .029, .005)
    # Two rear cable runs and strain reliefs loop into the lower plinth.
    box((.245, .894, -.147), (.162, .108, .086), SHADE, .026, .012)
    for j, finish in enumerate((INK, SHADE)):
        x = .214 + .062 * j
        exit_x = -.292 + .059 * j
        small((x, .832, -.167), (.041, .064, .045), INK, .009)
        cyl((x, .806, -.167), .018, .016, BRASS, n=10, steps=1)
        path = bezier((x, .806, -.167), (x, .432, -.243),
                      (exit_x, .534, -.179), (exit_x, .118, -.157))
        tube(path, .012, finish)
        cyl((exit_x, .132, -.157), .024, .045, INK, n=12)
    # Thin dark bezel over a laminated oak back, with a coloured edge band.
    box((0, 1.352, -.011), (2.312, 1.331, .129), OAK, .097, .026, n=6)
    box((0, 1.352, .024), (2.34, 1.364, .073), SHADE, .104, .022, n=7)
    box((0, 1.352, .063), (2.333, 1.358, .065), STEEL, .098, .018, n=7)
    box((0, 1.352, .093), (2.262, 1.296, .018), GLASS, .051, .006, n=5)
    box((0, 1.262, -.109), (1.37, .776, .112), STEEL, .113, .031, n=5)
    seed(0, 1.477, -.167, .114, BRASS, ry(pi))
    for side in (-1, 1):
        for y in (1.002, 1.577):
            coin((side * .597, y, -.167), .014, .008, INK, n=12)
        for j in range(6):
            small((side * (.359 + .041 * j), 1.482, -.165), (.022, .167, .008), GLASS, .011)
    small((.919, .685, .096), (.061, .008, .008), SEA)
    # Soft-sided conferencing camera with a brass lens and privacy slider.
    small((0, 2.043, .014), (.144, .086, .064), STEEL, .023)
    box((0, 2.086, .039), (.327, .108, .103), STEEL, .054, .016, n=6)
    small((0, 2.086, .091), (.298, .084, .012), INK, .042)
    for z, r, mat in ((.095, .046, BRASS), (.103, .037, GLASS), (.111, .023, SHADE)):
        coin((0, 2.086, z), r, .016, mat, n=20)
    coin((-.008, 2.094, .12), .007, .004, "b5eeef", n=10)
    coin((.101, 2.086, .099), .008, .008, SEA, n=10)
    small((-.104, 2.086, .099), (.042, .018, .011), MAIN, .008)
    # Felt soundbar with a ribbed grille and centre pilot.
    box((0, .591, .012), (1.392, .126, .16), STEEL, .062, .029, n=6)
    box((0, .591, .089), (1.343, .101, .026), paint("50616b", "textile"), .05, .012)
    for side in (-1, 1):
        for j in range(18):
            small((side * (.105 + j * .03), .591, .102), (.012, .067, .004), INK, .006)
    small((0, .591, .102), (.134, .091, .016), SHADE, .031)
    seed(0, .591, .111, .074, BRASS)


def top_band(outer, inner, color):
    """Connect two rounded profiles around the cable well. Each profile
    gives width, depth, corner radius, elevation, horizontal and up normals.
    """
    points, normals, faces = [], [], []
    for width, depth, radius, y, out, up in (outer, inner):
        for x, z, nx, nz in rounded(width, depth, radius, 9):
            points.append((x, y, -z))
            normals.append((nx * out, up, -nz * out))
    n = len(points) // 2
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, j, j + n, i + n))
    add(points, normals, faces, color)


def conference_table():
    shop.reset("conference_table", (3.6, 1.44, .78))
    # Twin trestles leave room for chairs at the ends. A timber stretcher
    # carries the cable duct between the two pairs of splayed legs.
    box((0, .426, 0), (2.312, .11, .099), WALNUT, .028, .023)
    box((0, .635, 0), (2.403, .108, .229), SHADE, .028, .024)
    for side in (-1, 1):
        x = 1.14 * side
        slab((x, .625, 0), (.219, .091, 1.129), WALNUT, .087, .02)
        slab((x, .359, 0), (.121, .089, .759), SHADE, .046, .014)
        box((x, .408, 0), (.159, .144, .175), MAIN, .035, .016)
        coin((x + side * .083, .403, 0), .047, .022, BRASS, ry(pi / 2), n=16)
        for end in (-1, 1):
            foot = (1.252 * side, .063, .501 * end)
            top = (1.104 * side, .636, .239 * end)
            rod(foot, top, .069, UPRIGHT, .103, n=16, bevel=.011)
            cyl((foot[0], .012, foot[2]), .072, .024, INK, n=16)
            cyl((foot[0], .053, foot[2]), .083, .079, SHADE, n=16)
            cyl((foot[0], .093, foot[2]), .084, .018, BRASS, n=16)
            coin((x, .627, end * .56), .025, .012, BRASS, n=12)
    # A bullnose profile, recessed brass stringing and a continuous oak
    # surface surround the tray. No overlays protrude through placed items.
    slab((0, .669, 0), (3.425, .067, 1.29), WALNUT, .327, .021, n=8)
    slab((0, .699, 0), (3.561, .05, 1.401), SHADE, .381, .016, n=8)
    slab((0, .709, 0), (3.60, .046, 1.44), OAK, .4, .013, n=9)
    profile = [
        (3.60, 1.44, .40, .719, 1, 0),
        (3.6, 1.44, .4, .752, 1, 0),
        (3.584, 1.424, .392, .772, .707, .707),
        (3.544, 1.384, .372, .78, 0, 1),
        (3.452, 1.292, .326, .78, 0, 1),
        (3.433, 1.273, .3165, .78, 0, 1),
        (.952, .198, .099, .78, 0, 1),
        (.925, .171, .0855, .78, 0, 1),
        (.91, .156, .078, .773, -1, 0),
        (.91, .156, .078, .729, -1, 0),
    ]
    for i, mat in enumerate([OAK, HONEY, HONEY, HONEY, BRASS, HONEY, BRASS, SHADE, SHADE]):
        top_band(profile[i], profile[i + 1], mat)
    slab((0, .735, 0), (.924, .016, .17), INK, .084, .005, n=8)
    slab((0, .759, 0), (.766, .039, .142), SHADE, .055, .009, n=6)
    slab((0, .775, 0), (.704, .009, .102), MAIN, .047, .003)
    for side in (-1, 1):
        for j in range(3):
            slab((side * (.289 - j * .022), .778, 0), (.009, .004, .056), BRASS, .004, .001, n=2)


def meeting_banner():
    shop.reset("meeting_banner", (1.0, .44, 2.1))
    # A telescoping mast and weighted foot support a stretched linen panel.
    for side in (-1, 1):
        slab((side * .278, .014, 0), (.092, .028, .336), INK, .042, .007)
    slab((0, .054, 0), (.813, .078, .44), SHADE, .192, .025, n=7)
    slab((0, .09, 0), (.749, .041, .38), MAIN, .176, .015, n=6)
    cyl((0, .137, -.059), .098, .081, BRASS, n=20)
    cyl((0, .656, -.059), .051, 1.04, UPRIGHT)
    cyl((0, 1.594, -.059), .037, .948, BRASS, n=16)
    cyl((0, 1.16, -.059), .057, .081, SHADE, n=16)
    for y in (.171, 2.044):
        small((0, y, -.034), (.169, .086, .145), SHADE, .034)
        rod((-.48, y, .018), (.48, y, .018), .044, HONEY, n=16, bevel=.009)
        for side in (-1, 1):
            rod((side * .457, y, .018), (side * .5, y, .018), .056, BRASS, n=16, bevel=.008)
    box((0, 1.112, .019), (.925, 1.822, .022), FABRIC, .017, .005)
    for side in (-1, 1):
        small((side * .452, 1.112, .03), (.011, 1.777, .005), WEAVE, .005)
        for y in (.171, 2.044):
            box((.325 * side, y, .018), (.076, .093, .107), FABRIC, .012, .011)
            coin((.325 * side, y, .072), .017, .007, BRASS, n=12)


def handout():
    shop.reset("handout", (.34, .25, .025))
    # A cloth spine covers the folds of three uneven signatures. The front
    # cover has a paper margin around the replaceable 4:3 illustration.
    slab((0, .002, 0), (.34, .004, .25), SHADE, .009, .001)
    for j, paper in enumerate(("efcf9d", "fff5d9", "ecd5af")):
        slab((0, .0065 + j * .005, 0), (.334 - .00085 * j, .005, .244 + j * .001),
             paper, .007, .0009, n=2)
    slab((0, .0205, 0), (.34, .003, .25), FABRIC, .009, .001)
    slab((.007, .022, 0), (.314, .002, .238), "fff6d6", .005, .0007)
    box((-.161, .012, 0), (.018, .024, .249), SHADE, .007, .004)
    for z in (-.082, .082):
        box((-.161, .0125, z), (.018, .025, .007), BRASS, .007, .001)


def slide_deck():
    # Office documents use the report footprint. Give slide exports a
    # distinct orange binding and an accurate format on the spine and cover.
    sys.path.insert(0, str(HERE.parent / "workshop"))
    import documents
    shop.reset("slide_deck", (.42, .17, .52))
    documents.pdf("PPTX", paint("dc591d", "felt"))
    shop.fit()


MODELS = (whiteboard, meeting_tv, conference_table, meeting_banner, handout, slide_deck)
selected = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
for model in MODELS:
    if not selected or model.__name__ in selected:
        model()
        shop.bake()
