"""Sundial, Puffin Bay's portable FM tuner. Metres, Y up, front toward +Z.

Rebuild from the root of the repository with Blender in background mode.
blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python scripts/tuner/bake.py -- target/godot/tuner/island/objects/meshes

No rendering or external assets are needed. The local Glaze workshop bakes
per-vertex occlusion on the CPU. Only the GLB ships with the game.
"""

from math import cos, pi, sin, sqrt, tau
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "objects"))
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt, tessellate_polygon
import clay
from clay import (
    ACCENT, BRASS, CERAMIC, HONEY, INK, MAIN, SHADE, SHELL, SILVER,
    add, at, bezier, box, coin, cyl, label, lathe, loop, paint, part, rod,
    rounded, rx, ry, rz, shop, slab, small, tube,
)

# Front-panel colours remain readable with all six body enamels.
DIAL = paint("ffdb8e", "glow")
LETTER = paint("472d31")
POINTER = paint("ed4b38", "enamel")
GRILLE = paint("f4bc68", "metal")
CLOTH = paint("4c2a29", "textile")
STRAP = paint("b76c40", "textile")
WELT = paint("773d31", "textile")
LIGHT = (.144, .129, .119)
PANEL = .106


def panel(points, z, material):
    """Small stamps and foil ticks. Only the front face is visible."""
    p = [(x, y, z) for x, y in points]
    order = list(range(len(p)))
    if sum(x*points[(i+1) % len(p)][1] - y*points[(i+1) % len(p)][0]
           for i, (x, y) in enumerate(points)) < 0.:
        order.reverse()
    add(p, [(0., 0., 1.)]*len(p), [tuple(order)], material)


def stud(pos, r, depth, color, n=20, bevel=None):
    """Pressed caps are sunk into the panel. Leave out the hidden back face."""
    width = r*.125 if bevel is None else bevel
    width = min(width, depth*.48)
    z = depth*.5
    points = [(0., 0., z)]
    normals = [(0., 0., 1.)]
    faces = []
    for k in range(n):
        u, v = cos(tau*k/n), sin(tau*k/n)
        points.extend(((u*r, v*r, -z), (u*r, v*r, z-width),
                       (u*(r-width), v*(r-width), z)))
        normals.extend(((u, v, 0.), (u, v, 0.), (0., 0., 1.)))
        i = 1+k*3
        j = 1+((k+1) % n)*3
        faces.extend(((i, j, j+1, i+1), (i+1, j+1, j+2, i+2), (0, i+2, j+2)))
    with at(pos):
        add(points, normals, faces, color)


def casing():
    # The speaker, scale and knobs cast short contact shadows. Triangulate the
    # flat front separately so their baked shading stays near each fitting.
    batch = shop.current
    first = len(batch.faces)
    box((0., .213, .006), (.622, .374, .200), MAIN, .081, .039, n=7, steps=3)
    shell_faces = batch.faces[first:]
    batch.faces = batch.faces[:first]
    flat = set()
    for face in shell_faces:
        if all(abs(batch.pos[i].z-PANEL) < 1.e-6 for i in face):
            flat.update(face)
        else:
            batch.faces.append(face)
    grid = []
    for i in range(-8, 9):
        for j in range(-4, 5):
            x, y = .032*i, .213+.033*j
            if (x+.130)**2 + (y-.212)**2 >= .128**2:
                grid.append((x, y, PANEL))
    flat.update(range(len(batch.pos), len(batch.pos)+len(grid)))
    add(grid, [(0., 0., 1.)]*len(grid), [], MAIN)
    ids = sorted(flat)
    coords = [batch.pos[i].xy for i in ids]
    _, _, triangles, source, _, _ = delaunay_2d_cdt(coords, [], [], 0, 1.e-6)
    for tri in triangles:
        batch.faces.append(tuple(ids[source[j][0]] for j in tri))


def shell():
    # Sacrificial rubber feet, keeper strap studs, pressed rear and front shells.
    for side in (-1., 1.):
        slab((side*.192, .020, -.019), (.115, .040, .178), INK, .032, .010, n=3)
    box((0., .213, -.080), (.618, .370, .152), paint("main", "enamel", .57), .080, .040, n=5, steps=3)
    casing()
    # Narrow seam at the rear, like the heel cap of an old radio.
    loop((0., .213, -.069), .617, .369, .0785, .0039, BRASS, n=7, k=6)
    with at((0., .213, -.156), ry(pi)):
        # Hardened rear service panel. All details stay inside the depth stop.
        for i in range(6):
            y = .014 + i*.017
            w = .281 - abs(i - 2.5)*.012
            panel([(a, y+b) for a, b, _, _ in rounded(w, .0085, .004, 3)], .0008, INK)
        box((0., -.074, .0003), (.35, .093, .0058), paint("main", "plastic", .316), .021, .002, n=3)
        small((0., -.045, .0021), (.065, .017, .0037), INK, .006, .001)
        for sign in (-1, 1):
            stud((sign*.213, -.072, .003), .008, .002, BRASS, n=10)


def punched_plate():
    """A single perforated metal sheet with a rolled mouth on each opening.

    The dark woven speaker cloth is visible through actual holes. A reserved
    central area supports the enamel bird seal.
    """
    pitch = .0237
    centers = []
    for row in range(-6, 7):
        for col in range(-6, 7):
            x = (col + .5*(row % 2))*pitch
            y = row*pitch*sqrt(.75)
            if .037**2 < x*x + y*y < .121**2:
                centers.append((x, y))

    edge = [(cos(tau*i/48)*.134, sin(tau*i/48)*.134) for i in range(48)]
    count = 8
    rings = [edge]
    # A small angular offset avoids long horizontal tessellation seams.
    unit = [(cos(.117-tau*i/count), sin(.117-tau*i/count)) for i in range(count)]
    for x, y in centers:
        rings.append([(x+u*.0088, y+v*.0088) for u, v in unit])
    vertices = [[Vector((x, y, .0)) for x, y in ring] for ring in rings]
    points = [(x, y, .126) for ring in rings for x, y in ring]
    normals = [(0., 0., 1.)]*len(points)
    faces = []
    area = 0.
    for i, j, k in tessellate_polygon(vertices):
        a, b, c = [Vector(points[index]) for index in (i, j, k)]
        signed = (b-a).cross(c-a).z
        if abs(signed) > 1.e-12:
            area += abs(signed)*.5
            faces.append((i, j, k) if signed > 0 else (k, j, i))
    area_check = 24*.134**2*sin(tau/48) - len(centers)*count*.5*.0088**2*sin(tau/count)
    assert abs(area-area_check) < 1.e-6, "Lost a speaker opening"
    for index, (x, y) in enumerate(centers):
        previous = len(edge) + index*count
        for z, radius, nz in ((.1242, .0071, .19), (.118, .0070, 0.)):
            first = len(points)
            for i, (u, v) in enumerate(unit):
                points.append((x+u*radius, y+v*radius, z))
                normals.append((-u, -v, nz))
                j = (i+1) % count
                faces.append((previous+i, first+i, first+j, previous+j))
            previous = first
    print(len(centers), "open grille perforations")
    add(points, normals, faces, GRILLE)


def speaker():
    with at((-.130, .212, 0.)):
        panel([(.146*cos(tau*i/48), .146*sin(tau*i/48)) for i in range(48)], .11645, CLOTH)
        lathe((0., 0., 0.), [
            (.102, .150, -.56), (.108, .153, 0.), (.116, .150, .80),
            (.119, .144, 1.57), (.119, .139, 1.57), (.108, .138, pi),
        ], CERAMIC, rx(pi/2), n=48, cap=False)
        lathe((0., 0., 0.), [
            (.114, .145, .0), (.120, .147, .1), (.126, .144, .89),
            (.129, .139, 1.57), (.128, .134, 2.14), (.124, .131, 2.81),
            (.116, .131, pi),
        ], BRASS, rx(pi/2), n=48, cap=False)
        punched_plate()
        stud((0., 0., .127), .033, .009, BRASS, n=28, bevel=.003)
        stud((0., 0., .131), .028, .007, SHADE, n=28, bevel=.003)
        # A gilded tern in flight, mirrored from the centre of the medallion.
        for sign in (-1., 1.):
            line = bezier((0., -.003, .135), (sign*.006, .010, .135),
                          (sign*.014, .010, .135), (sign*.020, .007, .135), 6)
            tube(line, .0024, HONEY, n=6)
            wave = bezier((0., -.010, .135), (sign*.005, -.014, .135),
                          (sign*.011, -.007, .135), (sign*.015, -.011, .135), 5)
            tube(wave, .0014, CERAMIC, n=5)


def dial_point(angle, radius):
    return sin(angle)*radius, -.067 + cos(angle)*radius


def scale_band(start, end, radius, width, z, color, segments):
    for i in range(segments):
        a = start + i*(end-start)/segments
        b = start + (i+1)*(end-start)/segments
        panel([dial_point(a, radius-width), dial_point(a, radius),
               dial_point(b, radius), dial_point(b, radius-width)], z, color)


def lens():
    """A bowed face for the existing transparent glass material.

    Tangents come from the crown of the lens so the sky reflection moves
    smoothly when a player turns the receiver in their hands.
    """
    a, b = .112, .0525
    crown = .0055
    outline = list(rounded(a*2., b*2., .024, 4))
    edge = []
    for k, (x, y, _, _) in enumerate(outline):
        u, v = outline[(k+1) % len(outline)][:2]
        steps = 7 if abs(u-x) > .1 else 3 if abs(v-y) > .04 else 1
        for i in range(steps):
            edge.append((x+(u-x)*i/steps, y+(v-y)*i/steps))
    points = [(0., 0., .126+crown)]
    normals = [(0., 0., 1.)]
    faces = []
    count = len(edge)
    for k, scale in enumerate((.28, .58, .81, 1.)):
        for i, (u, v) in enumerate(edge):
            x, y = u*scale, v*scale
            fx, fy = 1.-(x/a)**2, 1.-(y/b)**2
            points.append((x, y, .126+crown*fx*fy))
            normals.append((2.*x*crown*fy/a**2, 2.*y*crown*fx/b**2, 1.))
            left = 1 + k*count + i
            right = 1 + k*count + (i+1) % count
            if k:
                faces.append((left-count, left, right, right-count))
            else:
                faces.append((0, left, right))
    add(points, normals, faces, SHELL)


def dial():
    with at((.149, .277, 0.)):
        box((0., 0., .108), (.242, .126, .020), SHADE, .033, .007, n=5)
        box((0., 0., .117), (.229, .111, .007), DIAL, .0265, .003, n=5)
        loop((0., 0., .122), .230, .112, .0265, .0054, BRASS, n=5, k=7)

        # Imprinted FM scale, hand and hub all sit beneath a separate lens.
        a = 1.074
        scale_band(-a, a, .112, .0013, .1210, LETTER, 30)
        scale_band(-a, a, .064, .0022, .1210, paint("49887c"), 25)
        for i in range(31):
            angle = (i / 15. - 1.) * a
            length = .014 if i % 6 == 0 else .011 if i % 3 == 0 else .007
            width = .034 if i % 6 == 0 else .020
            scale_band(angle-width*.5, angle+width*.5, .1115, length, .12115, LETTER, 1)
            if i % 6 == 0:
                x, y = dial_point(angle, .0845)
                label((x, y, .1213), str(88 + (i//6)*4), .0115, LETTER, .021, weight=.010)
        label((-.061, -.040, .1212), "FM", .0084, LETTER, weight=.006)
        label((.061, -.040, .1212), "MHz", .0084, LETTER, weight=.006)
        panel([(-.0038, -.052), (.0038, -.052), (.046, .039), (.043, .040)], .1224, POINTER)
        stud((0., -.050, .122), .0102, .0025, LETTER, n=16)
        stud((0., -.050, .123), .0055, .0023, BRASS, n=14)
        part("Glass")
        lens()
        part("Craft")


def knob(x, r, angle, finish):
    """Lobed grip with a pale index and a lip above a registration arc."""
    with at((x, .129, 0.)):
        stud((0., 0., .108), r+.006, .014, SHADE, n=28, bevel=.004)
        stud((0., 0., .115), r+.001, .011, BRASS, n=28, bevel=.003)
        teeth = 16
        count = teeth*3
        rings = []
        for i in range(count):
            a = tau*i/count
            radial = r * (.982+.038*cos(a*teeth))
            rings.append((cos(a), sin(a), radial))

        points, normals, faces = [], [], []
        profile = [(.117, .92, .0), (.122, 1., .16), (.143, .97, .26),
                   (.149, .90, .86), (.151, .78, pi/2)]
        for j, (z, factor, normal) in enumerate(profile):
            for i, (u, v, radius) in enumerate(rings):
                points.append((u*radius*factor, v*radius*factor, z))
                slope = .37*sin(tau*i/3) if j in (1, 2) else 0.
                normals.append(((u-v*slope)*cos(normal), (v+u*slope)*cos(normal), sin(normal)))
                if j > 0:
                    lo = (j-1)*count + i
                    hi = (j-1)*count + (i+1) % count
                    faces.append((lo, hi, hi+count, lo+count))
        add(points, normals, faces, finish)
        stud((0., 0., .151), r*.875, .011, finish, n=26, bevel=.004)
        stud((0., 0., .155), r*.672, .006, CERAMIC, n=24, bevel=.002)
        with at((0., 0., 0.), rz(angle)):
            small((0., r*.47, .158), (r*.133, r*.495, .004), POINTER, .002, .001)

        # Printed dots clear the edge of the grip even at an oblique angle.
        for i in range(-5, 6):
            a = i*.369
            u, v = sin(a)*(r+.012), cos(a)*(r+.012)
            width = .0024 if i % 5 == 0 else .0014
            panel([(u + width*cos(tau*j/7), v + width*sin(tau*j/7)) for j in range(7)],
                  .1065, CERAMIC if i % 5 else LETTER)


def controls():
    knob(.076, .041, -.635, ACCENT)
    knob(.220, .052, .468, BRASS)
    # The stock kit recognises Indicator and preserves an animated override.
    x, y, z = LIGHT
    stud((x, y, .108), .017, .015, SHADE, n=18, bevel=.005)
    stud((x, y, .115), .0145, .008, BRASS, n=18, bevel=.0025)
    part("Indicator", LIGHT)
    coin(LIGHT, .0107, .009, paint("67fac1", "glow"), n=20, bevel=.004, steps=2)
    part("Craft")


def handle():
    # A bent leather belt with contrasting piping along the grip.
    z = -.030
    half = bezier((.314, .329, z), (.313, .490, z), (.225, .540, z), (0., .540, z), 15)
    path = [Vector((-v.x, v.y, z)) for v in half[:-1]] + half[::-1]
    profile = list(rounded(.020, .059, .0065, 2))
    count = len(profile)
    points, normals, faces = [], [], []
    axes = []
    for i, pos in enumerate(path):
        along = (path[min(i+1, len(path)-1)]-path[max(0, i-1)]).normalized()
        across = Vector((-along.y, along.x, 0.))
        axes.append(across)
        for j, (x, y, u, v) in enumerate(profile):
            points.append(pos + x*across + Vector((0., 0., y)))
            normals.append(u*across + Vector((0., 0., v)))
            if i > 0:
                lo = (i-1)*count + j
                hi = (i-1)*count + (j+1) % count
                faces.append((lo, hi, hi+count, lo+count))
    add(points, normals, faces, STRAP)
    for side in (-1, 1):
        welt = [p + q*.005 + Vector((0., 0., side*.029)) for p, q in zip(path, axes)]
        tube(welt, .0022, WELT, n=5)
        # Recessed seam and a row of short saddle stitches.
        for k in range(3, 27):
            p = path[k] + Vector((0., 0., side*.0299))
            q = path[k+1] + Vector((0., 0., side*.0299))
            a, b = p.lerp(q, .22), p.lerp(q, .78)
            edge = axes[k]*.00086
            indices = (0, 1, 2, 3) if side == 1 else (3, 2, 1, 0)
            add([a-edge, b-edge, b+edge, a+edge], [(0.,0.,side)]*4, [indices], HONEY)
        with at((side*.311, .329, z), ry(side*pi/2)):
            stud((0., 0., .004), .038, .018, BRASS, bevel=.003, n=22)
            stud((0., 0., .014), .030, .010, SHADE, bevel=.003, n=22)
            stud((0., 0., .017), .017, .004, BRASS, bevel=.0016, n=16)


def hardware():
    # A short folded telescopic aerial tucked behind the strap.
    with at((0., .401, -.098)):
        box((.207, -.005, 0.), (.058, .035, .046), SHADE, .013, .006, n=3)
        box((-.175, -.006, 0.), (.022, .032, .031), SHADE, .008, .005, n=2)
        a, b, c, d = [Vector((x, .013, 0.)) for x in (.21, .032, -.118, -.227)]
        rod(a, b, .0092, SILVER, n=12)
        rod(b, c, .0072, SILVER, n=12)
        rod(c, d, .0053, SILVER, n=12)
        for pos, radius in [(a, .015), (b, .010), (c, .008), (d, .009)]:
            cyl(pos, radius, .016, BRASS, rz(pi/2), bevel=.002, n=12, steps=1)
    # A chunky slide switch. Its shallow cradle sits on the enamel top.
    slab((.161, .400, .028), (.141, .012, .052), SHADE, .020, .004, n=3)
    slab((.161, .406, .028), (.114, .006, .014), INK, .006, .002, n=3)
    slab((.192, .413, .028), (.052, .024, .037), CERAMIC, .009, .006, n=3)
    for i in (-1, 0, 1):
        slab((.192+i*.009, .425, .028), (.003, .0018, .022), HONEY, .001, .0005, n=1, steps=1)


def bake():
    shop.reset("tuner", (.660, .320, .550))
    shell()
    speaker()
    dial()
    controls()
    handle()
    hardware()
    assert tuple(shop.batches) == ("Craft", "Glass", "Indicator")
    shop.bake()


if __name__ == "__main__":
    if "--" in sys.argv:
        clay.OUT = Path(sys.argv[sys.argv.index("--")+1]).resolve()
    clay.OUT.mkdir(parents=True, exist_ok=True)
    bake()
