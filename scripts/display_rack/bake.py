"""Bake the Puffin Bay display rack using Blender 5.2 and the Glaze library.

blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python scripts/display_rack/bake.py -- target/godot/display_rack/island/objects/meshes

Omit the trailing -- destination to regenerate the checked-in GLB directly.
The dimensions are metres, Y up and Z towards the front of the rack.
"""
from math import cos, pi, sin, sqrt
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "objects"))
import clay
from clay import (
    ACCENT, BRASS, F, HONEY, INK, MAIN, OAK, SHELL, V, add, at,
    coin, lathe, paint, rounded, ry, shop, slab,
)

TOPS = (.30, 1.02, 1.74)
WIDTH, DEPTH = 2.24, .64
END = 1.055
RIM = .008
LIGHT = paint("honey", "wood", .95)
DARK = paint("bark", "wood")
LACQUER = paint("shade", "enamel")


def edge():
    """The board outline includes intermediate samples to localize soft AO."""
    outline = list(rounded(WIDTH, DEPTH, .068, 5))
    for i, (x, y, nx, ny) in enumerate(outline):
        yield x, y, nx, ny
        u, v = outline[(i + 1) % len(outline)][:2]
        if abs(x - u) > 1.:
            across = (-.975, -.84, -.64, -.32, 0., .32, .64, .84, .975)
            for sample in across if x < u else reversed(across):
                yield sample, y, nx, ny
        elif abs(y - v) > .4:
            for sample in (-.16, 0., .16):
                yield x, sample if y < v else -sample, nx, ny


def flat_face(path, h, cut, sign, material):
    pts, faces = [], []
    count = len(path)
    for row, scale in enumerate((1., .87, .55)):
        for i, (x, y, nx, ny) in enumerate(path):
            pts.append(((x-cut*nx)*scale, (y-cut*ny)*scale, h))
            if row:
                a = (row-1)*count + i
                b = (row-1)*count + (i+1) % count
                f = (a, b, b+count, a+count)
                faces.append(f if sign > 0 else f[::-1])
    center = len(pts)
    pts.append((0., 0., h))
    for i in range(count):
        f = (center, i+2*count, (i+1) % count + 2*count)
        faces.append(f if sign > 0 else f[::-1])
    add(pts, [(0., 0., sign)]*len(pts), faces, material)


def board():
    # A continuous eight-centimetre sandwich with a recessed enamel stripe,
    # brass stringing and a rounded grain-matched edge. No rails on either face.
    path = list(edge())
    count = len(path)
    profile = [
        (-.080, .009, -pi/2, None),
        (-.078, .005, -pi/4, DARK),
        (-.074, .003, 0., DARK),
        (-.065, .003, 0., DARK),
        (-.060, .003, 0., BRASS),
        (-.041, .003, 0., MAIN),
        (-.038, .003, 0., LACQUER),
        (-.035, .000, 0., OAK),
        (-.022, .000, 0., OAK),
        (-RIM, .000, 0., LIGHT),
        (-RIM*.293, RIM*.293, pi/4, HONEY),
        (.000, RIM, pi/2, HONEY),
    ]
    previous = []
    for h, cut, angle, finish in profile:
        row = [((x-cut*nx, y-cut*ny, h), (cos(angle)*nx, cos(angle)*ny, sin(angle)))
               for x, y, nx, ny in path]
        if previous:
            faces = []
            for i in range(count):
                k = (i+1) % count
                faces.append((i, k, k+count, i+count))
            pts, normals = zip(*(previous+row))
            add(pts, normals, faces, finish)
        previous = row
    flat_face(path, -.080, .009, -1, DARK)
    flat_face(path, 0., RIM, 1, HONEY)


def outer(y):
    # A slight waist in each leg catches a highlight as the camera passes by.
    a = pi*y/.598
    change = .021*pi/.598*sin(2*a)
    d = sqrt(1. + change**2)
    return (.280-.021*sin(a)**2, y, 1./d, change/d)


def arch_stations():
    """Corresponding samples across a curved end: jamb, arch and crown."""
    for i in range(8):
        f = i/7
        a = f*pi/2
        change = .015*pi/.64*sin(2*a)
        d = sqrt(1. + change**2)
        yield outer(.014+.584*f), (.154+.015*sin(a)**2, .014+.32*f, -1./d, change/d)
    for i in range(1, 11):
        a = (i/10)*pi/2
        x, y = .169*cos(a), .334+.153*sin(a)
        theta = min(i/3, 1.)*pi/2
        shoulder = (.238*min(1., (10-i)/7)+.042*cos(theta), .598+.042*sin(theta),
                    cos(theta), sin(theta))
        d = sqrt((.153*cos(a))**2 + (.169*sin(a))**2)
        yield shoulder, (x, y, -.153*cos(a)/d, -.169*sin(a)/d)


def mirror(pt):
    return -pt[0], pt[1], -pt[2], pt[3]


def arch():
    # Form a single bent stile. Sweep a rolled section up one post and
    # across the crown to the opposite foot, leaving a true open archway.
    half, b = .053, .015
    half_path = list(arch_stations())
    path = half_path + [(mirror(a), mirror(i)) for a, i in half_path[-2::-1]]
    # Edge, inset, depth, normal angle, finish of the preceding strip.
    cross = [
        (0, b, -half, -pi/2, MAIN),
        (0, b*.293, -half+.293*b, -pi/4, MAIN),
        (0, 0., -half+b, 0., MAIN),
        (0, 0., half-b, 0., MAIN),
        (0, .293*b, half-.293*b, pi/4, MAIN),
        (0, b, half, pi/2, MAIN),
        (1, .031, half, pi/2, MAIN),
        (1, .026, half, pi/2, BRASS),
        (1, b, half, pi/2, MAIN),
        (1, b*.293, half-.293*b, pi/4, MAIN),
        (1, 0., half-b, 0., MAIN),
        (1, 0., -half+b, 0., LACQUER),
        (1, b*.293, -half+.293*b, -pi/4, MAIN),
        (1, b, -half, -pi/2, MAIN),
    ]
    grid = []
    for station in path:
        row = []
        for side, inset, z, a, _ in cross:
            x, y, nx, ny = station[side]
            row.append(((x-inset*nx, y-inset*ny, z), (nx*cos(a), ny*cos(a), sin(a))))
        grid.append(row)
    for j, (_, _, _, _, finish) in enumerate(cross):
        pts, norms = zip(*(element for row in grid for element in (row[j-1], row[j])))
        faces = [(i, i+2, i+3, i+1) for i in range(0, len(pts)-2, 2)]
        add(pts, norms, faces, finish)
    for side in (0, -1):
        cap = [p for p, _ in grid[side]]
        center = sum((V(p) for p in cap), V())/len(cap)
        faces = []
        for i in range(len(cap)):
            f = (len(cap), i, (i+1) % len(cap))
            faces.append(f[::-1] if side else f)
        add(cap+[center], [(0., -1., 0.)]*(len(cap)+1), faces, MAIN)


def star(z, radius):
    # Soft, four-point compass rose stamped into the side medallion.
    outline = []
    for i in range(24):
        a = i*pi/12
        r = radius*(1. - .54*abs(sin(2*a))**1.6)
        outline.append((cos(a)*r, sin(a)*r, z))
    for height, sign in ((z, 1), (z-.0023, -1)):
        face = [(x, y, height) for x, y, _ in outline]
        if sign < 0:
            face.reverse()
        add(face+[(0., 0., height)], [(0., 0., sign)]*25,
            [(24, i, (i+1) % 24) for i in range(24)], SHELL)
    for i, (x, y, _) in enumerate(outline):
        u, v, _ = outline[(i+1) % len(outline)]
        add([(x,y,z-.0023), (u,v,z-.0023), (u,v,z), (x,y,z)],
            [(v-y,x-u,0.)]*4, [(0,1,2,3)], SHELL)


def boss():
    with at((0., .563, 0.)):
        coin((0., 0., .053), .058, .008, LACQUER, bevel=.0025, n=22)
        coin((0., 0., .057), .052, .007, BRASS, bevel=.002, n=22)
        coin((0., 0., .060), .042, .006, ACCENT, bevel=.002, n=22)
        star(.064, .034)


def shoes_and_studs():
    for sign in (-1, 1):
        with at((.218*sign, 0., 0.)):
            slab((0., .021, 0.), (.146, .042, .123), LACQUER, .035, .008, n=3, steps=1)
            slab((0., .047, 0.), (.138, .014, .117), BRASS, .027, .004, n=3, steps=1)
        with at((sign*.267, .540, 0.), ry(sign*pi/2)):
            coin((0., 0., .006), .041, .023, LACQUER, bevel=.006, n=16)
            coin((0., 0., .017), .032, .014, BRASS, bevel=.005, n=16)
            coin((0., 0., .025), .018, .008, ACCENT, bevel=.003, n=12)


def foot():
    # Turned hardwood with a non-marking sole and a polished brass ferrule.
    lathe((0., 0., 0.), [(0., .034), (.004, .039), (.013, .040)], INK, n=16)
    lathe((0., 0., 0.), [(.011, .039, -pi/2), (.015, .043, 0.), (.042, .045, 0.),
                        (.045, .042, pi/2)], BRASS, n=16)
    lathe((0., 0., 0.), [(.044, .041), (.135, .047), (.164, .052), (.174, .058),
                        (.184, .058), (.190, .054)], paint("oak", "grain_up"), n=16)
    lathe((0., 0., 0.), [(.187, .052, -pi/2), (.194, .061, 0.), (.213, .061, 0.),
                        (.220, .056, pi/2)], LACQUER, n=16)


def join_strips(batch):
    # Consecutive pieces of the cove-and-bead edge often share normals.
    # Join these seams, retaining deliberate material and hard-normal splits.
    lookup, indices, samples = {}, [], []
    for i, (p, n, uv, tint) in enumerate(zip(batch.pos, batch.normal, batch.uv, batch.col)):
        key = (tuple(p), tuple(n), uv, tint)
        if key not in lookup:
            lookup[key] = len(samples)
            samples.append(i)
        indices.append(lookup[key])
    batch.faces = [tuple(indices[i] for i in face) for face in batch.faces]
    for channel in (batch.pos, batch.normal, batch.uv, batch.col):
        channel[:] = [channel[i] for i in samples]


def bake():
    shop.reset("display_rack", (WIDTH, DEPTH, TOPS[-1]))
    for top in TOPS:
        with at((0., top, 0.), F):
            board()
    limit = len(shop.current.pos)
    for end in (-1, 1):
        with at((end*END, 0., 0.), ry(end*pi/2)):
            for y in TOPS[:-1]:
                with at((0., y, 0.)):
                    arch()
                    shoes_and_studs()
                    boss()
            for x in (-.218, .218):
                with at((x, 0., 0.)):
                    foot()
    assert len(shop.batches) == 1
    assert all(.990 <= abs(p.x) <= 1.12001 for p in shop.current.pos[limit:])
    assert all(-1.e-6 <= p.y <= TOPS[-1]+1.e-6 and abs(p.z) < .32001 for p in shop.current.pos)
    join_strips(shop.current)
    assert sum(len(f)-2 for f in shop.current.faces) < 20000
    shop.bake()


if __name__ == "__main__":
    if "--" in sys.argv:
        clay.OUT = Path(sys.argv[sys.argv.index("--")+1]).resolve()
    clay.OUT.mkdir(parents=True, exist_ok=True)
    bake()
