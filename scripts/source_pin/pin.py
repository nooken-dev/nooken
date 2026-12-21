"""Puffin Bay Source pin. Bake with Blender and the local Glaze workshop.

    blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
        --python scripts/source_pin/pin.py -- target/godot/source-pin/island/objects/meshes

Metres, Y up, front +Z. Only the final GLB is needed in the game.
"""

from math import asin, atan2, cos, pi, sin
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "objects"))
from mathutils import Vector
from mathutils.geometry import tessellate_polygon
import clay
from clay import (
    ACCENT, BRASS, CERAMIC, HONEY, INK, MAIN, SHADE, SHELL,
    add, at, box, coin, loop, paint, rx, ry, rz, seed, shop, slab,
)


def arc(x, y, r, start, stop, count, inward=False):
    """Planar perimeter with analytic outward normals for each rolled edge."""
    for i in range(count + 1):
        angle = start + (stop - start) * i / count
        u, v = cos(angle), sin(angle)
        yield x + r*u, y + r*v, -u if inward else u, -v if inward else v


def relief(contour, z, depth, edge, finish):
    """Roll a small bevel around a die-cut badge, retaining concave corners."""
    points, normals, faces = [], [], []
    count = len(contour)
    for k, (offset, h, angle) in enumerate((
        (0., 0., 0.),
        (0., depth - edge, 0.),
        (.293 * edge, depth - .293 * edge, pi/4),
        (edge, depth, pi/2),
    )):
        for i, (x, y, nx, ny) in enumerate(contour):
            points.append((x - offset*nx, y - offset*ny, z + h))
            normals.append((nx*cos(angle), ny*cos(angle), sin(angle)))
            if k > 0:
                a = (k-1)*count + i
                b = (k-1)*count + (i+1) % count
                faces.append((a, b, b+count, a+count))
    for front in (False, True):
        start = 3 * count if front else 0
        face = [Vector(p) for p in points[start:start+count]]
        base = start
        if not front:
            base = len(points)
            points.extend(face)
            normals.extend([(0., 0., -1.)]*count)
        for a, b, c in tessellate_polygon([face]):
            if (face[b]-face[a]).cross(face[c]-face[a]).z <= 0.:
                b, c = c, b
            indices = (a+base, b+base, c+base)
            faces.append(indices if front else indices[::-1])
    add(points, normals, faces, finish)


def chevron(width):
    """Continuous strokes with pill caps and a radiused inside elbow."""
    y, elbow, end = .062, -.151, -.082
    angle = atan2(y, end-elbow)
    outer, inner = pi/2 + angle, 3*pi/2 - angle
    inside = .008
    inside_x = elbow + (width + inside)/sin(angle)
    return [
        *arc(elbow, 0., width, outer, inner, 5),
        *arc(end, -y, width, inner, inner+pi, 7),
        *arc(inside_x, 0., inside, inner, outer, 4, True),
        *arc(end, y, width, outer-pi, outer, 7),
    ]


def code():
    # The slanted stroke takes the warm colour of a navigation beacon.
    for angle in (0., pi):
        with at((0., -.010, 0.), rz(angle)):
            relief(chevron(.021), .052, .0085, .0025, INK)
            relief(chevron(.0185), .057, .013, .0041, CERAMIC)
    with at((0., -.010, 0.), rz(-.328)):
        box((0., 0., .057), (.043, .204, .008), INK, .021, .0023, n=4, steps=1)
        box((0., 0., .064), (.037, .198, .015), paint("pop", "enamel"), .018, .0045, n=5)


def drop(radius, tip):
    """The locator's bulb meets the pointed end on common tangents."""
    span = .095
    angle = asin((radius-tip)/span)
    return [
        *arc(0., 0., radius, -angle, pi+angle, 22),
        *arc(0., -span, tip, pi+angle, 2*pi-angle, 5),
    ]


def locator():
    # A bright two-layer hand pin with a porcelain keyline and gold-collet eye.
    with at((.163, .163, 0.)):
        relief(drop(.064, .012), .035, .028, .005, CERAMIC)
        relief(drop(.056, .005), .061, .015, .004, ACCENT)
        coin((0., 0., .076), .028, .006, BRASS, bevel=.002, n=22)
        coin((0., 0., .079), .022, .005, SHELL, bevel=.002, n=22)


def plaque():
    # A softly rolled, vitreous perimeter frames a recessed contrasting field.
    box((0., 0., 0.), (.480, .356, .095), MAIN, .080, .020, n=6, steps=3)
    loop((0., 0., -.015), .478, .354, .079, .0037, SHADE, n=6, k=6)
    box((0., 0., .046), (.423, .288, .015), paint("shade", "enamel", .79), .054, .006, n=5)
    loop((0., 0., .051), .423, .288, .054, .0038, BRASS, n=6, k=7)
    code()
    locator()

    # The rear is a finished surface too. A small maker's mark is between
    # two screws, so a free-standing piece still reads well from the back.
    with at((0., 0., -.047), ry(pi)):
        box((0., 0., .001), (.272, .153, .014), SHADE, .057, .006, n=4)
        seed(0., 0., .010, .099, BRASS)
        for side in (-1, 1):
            coin((side*.096, 0., .008), .0095, .006, BRASS, n=10)
            box((side*.096, 0., .011), (.010, .0024, .001), INK, .001, .0003, rz(.73*side), n=1, steps=1)


def base():
    # Low turned stand, brass slot, inset enamel foot and a honey wood lip.
    slab((0., .008, 0.), (.376, .016, .214), SHADE, .074, .006, n=5)
    slab((0., .034, 0.), (.409, .048, .240), HONEY, .081, .014, n=6, steps=3)
    slab((0., .059, 0.), (.377, .017, .208), ACCENT, .072, .006, n=5)
    slab((0., .084, .009), (.285, .049, .143), BRASS, .043, .013, n=4, taper=.905)
    slab((0., .102, .009), (.242, .039, .110), SHADE, .034, .009, n=4)


def bake():
    shop.reset("code_pin", (.480, .240, .510))
    base()
    with at((0., .273, -.019), rx(-.17)):
        plaque()
    shop.fit()
    assert len(shop.batches) == 1
    shop.bake()


if __name__ == "__main__":
    if "--" in sys.argv:
        clay.OUT = Path(sys.argv[sys.argv.index("--")+1]).resolve()
    clay.OUT.mkdir(parents=True, exist_ok=True)
    bake()
