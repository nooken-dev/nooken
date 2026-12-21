"""Bake the freestanding project pinboard with Blender 5.2 in background mode.
Uses the shared island craft materials and the same brush-size language as
the desk collection. The live card surface sits at (0,1.19,.0965) in game.
"""
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE.parent / "objects"))
import clay
from clay import (
    shop, paint, box, small, slab, loop, coin, seed, rod, blob, ring, at,
    rx, ry, rz, pi, OAK, HONEY, BARK, MAIN, SHADE, SHELL, BRASS, ACCENT,
    SILVER, INK, SLATE, POP, TRIM, V
)

clay.OUT = HERE.parents[1] / "game/features/board"
clay.OUT.mkdir(parents=True, exist_ok=True)
shop.reset("board", (2.10, .72, 1.95))
UPRIGHT = paint("oak", "grain_up")
SOLE = paint("shade", "rubber")
CAP = paint("main", "enamel", .86)
WOOD_END = paint("honey", "grain_z")
DARK = paint("bark", "wood")
CORK = paint("c58955", "felt")

# Low rubber skids, steam-bent cast feet and turned brass ferrules.
for side in [-1, 1]:
    x = .813 * side
    with at((x, 0, 0)):
        for z in [-.256, .256]:
            slab((0, .014, z), (.141, .028, .169), SOLE, .05, .006)
        slab((0, .057, 0), (.205, .076, .72), SHADE, .093, .020, n=6)
        slab((0, .087, 0), (.195, .072, .707), MAIN, .094, .022, n=6)
        slab((0, .121, 0), (.152, .021, .647), CAP, .074, .006, n=5)
        slab((0, .12, 0), (.177, .077, .25), BRASS, .066, .018)
        box((0, .333, 0), (.140, .440, .157), UPRIGHT, .025, .017)
        slab((0, .155, 0), (.158, .055, .181), MAIN, .041, .009)
        slab((0, .183, 0), (.149, .011, .165), BRASS, .037, .004)
        box((0, .454, 0), (.181, .155, .191), BARK, .038, .017)
        box((0, .488, .005), (.194, .108, .212), MAIN, .039, .015)
        for z in [-.248, .248]:
            rod((0, .115, z), (0, .347, 0), .026, SHADE, n=12, bevel=.005)
            rod((0, .114, z), (0, .151, z*.837), .03, BRASS, n=12, bevel=.003)
        for z in [-1, 1]:
            coin((0, .421, z*.095), .028, .015, BRASS)
            small((0, .421, z*.103), (.024, .004, .003), BARK, .0015, .0005, rz(.55*side))
box((0, .268, 0), (1.595, .079, .076), OAK, .027, .014)
for side in [-1, 1]:
    box((side*.715, .268, 0), (.065, .09, .086), BRASS, .014, .008)

# Wood frame. The centre panel is a tactile cork fallback when there are no
# notes. Its narrow lip conceals the edge of the runtime picture surface.
box((0, 1.19, -.015), (2.10, 1.426, .144), OAK, .117, .023, n=7)
box((0, 1.19, .034), (2.073, 1.398, .065), HONEY, .106, .016, n=7)
loop((0, 1.19, .064), 2.025, 1.344, .084, .010, OAK, n=6, k=7)
box((0, 1.19, .071), (1.978, 1.258, .030), BARK, .068, .009, n=6)
box((0, 1.19, .084), (1.929, 1.222, .022), CORK, .040, .007, n=6)
loop((0, 1.19, .090), 1.947, 1.231, .048, .012, paint(BRASS, factor=.88), n=6, k=7)
loop((0, 1.19, .089), 1.911, 1.202, .032, .006, DARK, n=5, k=6)
for side in [-1, 1]:
    # Teal reinforced corners and brass slotted screws.
    for top in [-1, 1]:
        y = 1.19+top*.662
        box((side*.895, y, .071), (.197, .068, .029), MAIN, .028, .009, n=4)
        box((side*1.003, 1.19+top*.54, .063), (.066, .17, .040), MAIN, .027, .010, n=4)
        for x,dy in [(.843,0), (.951,0), (1.003,-top*.142)]:
            coin((side*x, y+dy, .087), .015, .008, BRASS, n=12)
            small((side*x, y+dy, .091), (.016, .0028, .002), BARK, .001, .0006, rz(.65*side*top))
    # A wrapped adjustment knob locates the pinboard in each upright.
    coin((side*1.004, 1.19, .078), .036, .032, SHADE)
    coin((side*1.004, 1.19, .100), .028, .023, BRASS)
    coin((side*1.004, 1.19, .113), .013, .009, CAP)

# The back matters when the user walks around their room.
box((0, 1.19, -.09), (1.919, 1.252, .026), DARK, .067, .009)
for i in range(-3, 4):
    box((i*.265, 1.19, -.106), (.258, 1.19, .026), UPRIGHT, .022, .006)
for y in [.72, 1.652]:
    box((0, y, -.133), (1.965, .093, .049), HONEY, .029, .009)
    for x in [-.888, -.626, .626, .888]:
        coin((x, y, -.162), .021, .016, BRASS)
box((0, 1.19, -.138), (.271, .217, .045), MAIN, .069, .013)
seed(0, 1.19, -.170, .171, SHELL, ry(pi))

# The brass-gilt sprout emblem found on the island's filing chest.
box((0, 1.854, .069), (.438, .096, .046), SHADE, .046, .016, n=5)
box((0, 1.854, .093), (.385, .071, .012), MAIN, .035, .005, n=5)
for side in [-1,1]:
    small((side*.141, 1.854, .101), (.058, .010, .005), BRASS, .0045, .001)
coin((0, 1.859, .084), .091, .063, BRASS, n=36, bevel=.009, steps=3)
coin((0, 1.859, .115), .075, .022, SHADE, n=36, bevel=.006, steps=2)
seed(0, 1.859, .129, .120, BRASS)

# Pencil rail with a soft wool liner and brass bindings.
slab((0, .495, .165), (1.82, .067, .272), OAK, .079, .015, n=5)
slab((0, .531, .162), (1.746, .025, .192), SHADE, .062, .006)
box((0, .53, .287), (1.787, .081, .05), MAIN, .034, .010)
box((0, .548, .309), (1.727, .009, .007), paint(MAIN, factor=1.28), .004, .002)
for side in [-1,1]:
    slab((side*.836, .533, .176), (.105, .071, .256), BRASS, .046, .013)
    slab((side*.835, .568, .176), (.069, .025, .208), MAIN, .034, .007)

# Loose tacks, a felt eraser and three pencils with individually cut tips.
for i, colour in enumerate([POP, ACCENT, SHELL]):
    z = .139 + .045*i
    x = -.445 + [.036,-.018,.081][i]
    rod((x-.222,.567,z), (x+.120,.567,z), .018, colour, n=8, bevel=.001)
    rod((x+.120,.567,z), (x+.152,.567,z), .018, HONEY, .005, n=8)
    rod((x+.152,.567,z), (x+.161,.567,z), .005, INK, .001, n=8)
    rod((x-.242,.567,z), (x-.212,.567,z), .019, SILVER, n=12)
    rod((x-.274,.567,z), (x-.242,.567,z), .017, "ff8c78", n=12, bevel=.005)
slab((.587,.557,.186),(.231,.030,.122),paint("758084","felt"),.032,.005,ry(-.09))
slab((.587,.586,.186),(.230,.034,.121),HONEY,.032,.008,ry(-.09))
slab((.588,.607,.184),(.125,.027,.067),ACCENT,.027,.009,ry(-.09))
for i,col in enumerate([SHELL, MAIN, ACCENT]):
    x=.205+i*.071
    coin((x,.557,.204),.019,.047,SOLE,n=12)
    blob((x,.567,.229),(.024,.023,.017),col,n=10,steps=5)


def cork_sheet():
    """Bake the broad face once. Tiny chips, larger flecks and soft pores
    remain stable under camera motion and in the editor's two-dimensional view.
    """
    import numpy as np
    import bpy
    rng = np.random.default_rng(55182)
    h, w = 330, 528
    y, x = np.mgrid[0:h, 0:w]
    def smooth(grid, radius):
        ix, iy = x / radius, y / radius
        i, j = ix.astype(int), iy.astype(int)
        u, v = ix-i, iy-j
        u, v = u*u*(3-2*u), v*v*(3-2*v)
        return ((1-u)*(1-v)*grid[j,i] + u*(1-v)*grid[j,i+1] +
                (1-u)*v*grid[j+1,i] + u*v*grid[j+1,i+1])
    def noise(scale):
        return smooth(rng.standard_normal((int(h/scale)+2, int(w/scale)+2)), scale)
    distance = np.minimum(np.minimum(x, w-1-x), np.minimum(y, h-1-y))
    light = (noise(32)*.020 + noise(9)*.027 + noise(3)*.030 +
             rng.standard_normal((h,w))*.015 - .104*np.exp(-distance/8.2))
    for _ in range(2450):
        ix, iy = rng.integers(w-4), rng.integers(h-3)
        d = rng.uniform(-.095,.060)
        spread = rng.integers(1,4)
        light[iy,ix:ix+spread] += d
        light[iy+1,ix+1:ix+spread+1] += d*.66
    rgb = np.clip(np.array([.811,.590,.376]) + light[:,:,None], 0, 1)
    rgba = np.concatenate((rgb, np.ones((h,w,1))), axis=-1).astype(np.float32)
    cork = bpy.data.images.new("Cork", width=w, height=h, alpha=False)
    cork.colorspace_settings.name = "Non-Color"
    cork.pixels.foreach_set(rgba.reshape(-1))
    cork.filepath_raw = str(clay.OUT / "cork.png")
    cork.file_format = "PNG"
    cork.save()


cork_sheet()
shop.bake(with_ao="--fast" not in sys.argv)

