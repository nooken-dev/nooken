"""Bake Puffin Bay's wedge-shaped desk keypad with Blender 5.2.

Run in background with --factory-startup --disable-autoexec. A single
detached switch is the source for nine live coloured MultiMesh instances.
Coordinates are in metres, Y up, +Z towards the operator.
"""
from pathlib import Path
from math import tan
import sys

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE.parent / "objects"))
import clay
from clay import (
    shop, slab, small, box, cyl, loop, seed, paint, at, rx, ry, F,
    BRASS, SHADE, INK, SLATE, ACCENT, MAIN, SHELL, SEA, GLOW, SILVER, V
)

clay.OUT = HERE.parents[1] / "game/features/keypad"
clay.OUT.mkdir(parents=True, exist_ok=True)
shop.reset("keypad", (.414, .390, .145))
TILT = .15
TOP = .082
FOOT = paint("202634", "rubber")
LINER = paint("17222e", "plastic")

# Silicone feet under a contrasting lip and the full-depth metal chassis.
for x in [-.158, .158]:
    for z in [-.153, .153]:
        slab((x, .0065, z), (.064, .013, .053), FOOT, .023, .004, n=3, steps=1)
slab((0, .019, 0), (.401, .023, .377), SHADE, .052, .008, n=6)
slab((0, .029, 0), (.408, .008, .384), BRASS, .054, .003, n=6, steps=1)

# Molded wedge. Apply the tilt progressively, preserving a thin rounded
# horizontal lower seam. Transform normals by the local inverse transpose.
first = len(shop.current.pos)
slab((0, .0555, 0), (.414, .053, .390), MAIN, .054, .015, n=7, steps=3)
for i in range(first, len(shop.current.pos)):
    p, normal = shop.current.pos[i], shop.current.normal[i]
    slope = tan(TILT)
    ratio = (p.y - .029) / .053
    p.y -= p.z * slope * ratio
    ny = normal.y / (1. - p.z*slope/.053)
    shop.current.normal[i] = V((normal.x, ny, normal.z + slope*ratio*ny)).normalized()

# Recessed switch well, brass trim and compound top-face details.
with at((0, TOP, 0), rx(TILT)):
    slab((0, .0002, .009), (.375, .009, .334), SHADE, .042, .004, n=6)
    slab((0, .004, .009), (.354, .006, .320), LINER, .038, .0027, n=5)
    loop((0, .003, .009), .360, .324, .038, .0019, BRASS, F, n=6, k=6)
    # Tiny illuminated status dashes in an inlaid brass and ink capsule.
    slab((-.108, .001, -.172), (.080, .007, .018), SHADE, .0088, .003, steps=1)
    for x, light in [(-.132, SEA), (-.108, GLOW), (-.084, ACCENT)]:
        slab((x, .005, -.172), (.015, .0037, .007), light, .0034, .0016, n=3, steps=1)
    seed(0, .003, -.1715, .023, BRASS, F)
    for x in [.079, .098, .117, .136]:
        slab((x, .001, -.172), (.009, .004, .014), SHADE, .004, .0018, ry(-.33), n=3, steps=1)
    for x in [-.189, .189]:
        for z in [-.136, .144]:
            cyl((x, .0009, z), .0055, .0045, BRASS, n=12, bevel=.0011, steps=1)
            small((x, .0032, z), (.006, .001, .0014), INK, .0004, .0002, ry(.5))
    # Mechanical switch guides remain fixed when a cap moves.
    for i in range(9):
        x, z = .116 * (i % 3 - 1), .104 * (i // 3 - 1) + .009
        slab((x, .011, z), (.089, .012, .082), SLATE, .016, .004, n=2, steps=1)

# Inset USB-C power input and rubber pairing switch on the rear.
box((-.079, .060, -.193), (.063, .026, .004), SHADE, .011, .0019)
box((-.079, .060, -.194), (.045, .017, .0025), SILVER, .008, .0012)
box((-.079, .060, -.195), (.038, .012, .002), INK, .005, .0008)
small((-.079, .060, -.196), (.025, .003, .001), SHELL, .0014, .00045)
box((.073, .060, -.193), (.048, .020, .004), INK, .010, .0018)
box((.084, .060, -.195), (.020, .016, .003), ACCENT, .0075, .0014)

# Ivory keycap, enamelled lip and stem. Godot instantiates, tints and stamps
# it with custom vector art. The object's local origin is the top centre.
shop.part("Switch", (0, .145, 0))
with at((0, .145, 0)):
    slab((0, -.034, 0), (.091, .015, .079), paint("5e5662"), .018, .003, n=2, steps=1)
    slab((0, -.023, 0), (.107, .020, .096), paint("d7d6cc"), .022, .004, n=4, steps=2, taper=.945)
    slab((0, -.011, 0), (.104, .022, .093), paint("ffffff"), .023, .007, n=5, steps=3, taper=.966)
shop.bake()
