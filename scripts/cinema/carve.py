"""Mouldings for Puffin Bay's panorama wall cinema. Y up; front is +Z."""

from pathlib import Path
from math import cos, sin, pi
import sys

sys.dont_write_bytecode = True
project = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(project / "scripts/scenery"), str(project / "scripts/interiors")]
import craft
from craft import box, lathe, path, place, point_leaf, rot, solid, tint
from finish import gull

# Slots in frame.gdshader. The finish changes, not the size or picking box.
WOOD, PAINT, METAL, MAT, INK, GRILLE, JADE, INLAY = range(8)
WHITE = "FFFFFF"


def moulding(sections, tag, steps=7):
    """Cut a continuous profile around rounded top and bottom corners.

    Each section gives width, bottom, top, corner radius, depth and relative
    tint. The raised opening leaves a deeper lower rail for the speakers.
    """
    vertices, faces, colors = [], [], []
    stride = (steps + 1) * 4
    for j, (width, bottom, top, radius, z, shade) in enumerate(sections):
        for k, sign in enumerate((1, -1, -1, 1)):
            cx = sign * (0.5 * width - radius)
            cy = top - radius if k < 2 else bottom + radius
            for p in range(steps+1):
                a = (k + p/steps) * pi / 2.0
                vertices.append((cx+radius*cos(a), cy+radius*sin(a), z))
                colors.append(tint(WHITE,shade))
        i = j * stride
        u = ((j+1) % len(sections)) * stride
        for x in range(stride):
            y = (x+1) % stride
            faces.append((i+x,i+y,u+y,u+x))
    solid(vertices,faces,colors,tag,smooth=True)


def body():
    # Sculpted oak ogee, a shadow groove, two brass fillets and a vellum
    # passe-partout. The video aperture is a separate, flat Godot quad.
    moulding([
        (1.672,.034,1.066,.059,-.034,.48),
        (1.711,.015,1.085,.084,-.033,.73),
        (1.731,.005,1.095,.095,-.024,.88),
        (1.739,.001,1.099,.099,-.013,.99),
        (1.740,.000,1.100,.100, .009,1.0),
        (1.736,.002,1.098,.098, .023,1.0),
        (1.724,.008,1.092,.092, .034,1.0),
        (1.711,.014,1.086,.086, .040,1.0),
        (1.699,.020,1.080,.080, .042,1.0),
        (1.685,.027,1.073,.073, .042,.99),
        (1.672,.066,1.067,.067, .042,.98),
        (1.661,.076,1.061,.061, .038,.88),
        (1.655,.080,1.058,.058, .033,.70),
        (1.645,.085,1.054,.054, .029,.41),
        (1.626,.094,1.046,.047, .023,.34),
        (1.625,.094,1.046,.047,-.027,.49),
    ], WOOD)
    moulding([
        (1.669,.069,1.064,.063,.0371,.62),
        (1.662,.075,1.061,.061,.0406,1.0),
        (1.652,.081,1.058,.057,.0402,1.0),
        (1.643,.086,1.054,.052,.0357,.99),
        (1.634,.089,1.050,.048,.0311,.72),
        (1.633,.090,1.050,.048,.0230,.4),
    ], PAINT)
    moulding([
        (1.648,.0825,1.056,.055,.033,.40),
        (1.644,.0855,1.055,.054,.039,.86),
        (1.639,.088,1.053,.052,.041,1.0),
        (1.631,.092,1.049,.048,.041,1.0),
        (1.625,.095,1.046,.045,.037,.89),
        (1.622,.098,1.044,.043,.024,.49),
    ], METAL)
    box((0.,.574,.020),(1.648,.964,.026),WHITE,MAT,.012,segments=4)
    box((0.,.574,.034),(1.582,.896,.009),WHITE,INK,.0041,segments=3)


def pin(x,y,z,r,tag=METAL):
    lathe((x,y,z),[(0,r*.88),(.002,r),(.004,r*.82),(.005,r*.49)],
          WHITE,tag,n=12,rotate=rot("X",pi/2.))


def carving():
    # The brass gull and a pair of inlaid wavelets are our cabinetmaker's mark.
    gull((0.,.046,.042),.107,METAL)
    for s in (-1,1):
        path([(s*.019,.032,.042), (s*.042,.034,.042), (s*.057,.039,.042),
              (s*.068,.039,.042), (s*.083,.036,.042)],
             [.0005,.0018,.002,.0016,.0003], WHITE, METAL,n=6)
        # Tiny brass corner sprigs follow the curved shoulders of the frame.
        for base, direction in ((0.,1.),(1.1,-1.)):
            x, y = s*.817, base + direction*.049
            pin(x,y,.041,.009)
            point_leaf((x-s*.004,y-direction*.008,.042),
                       (x-s*.051,y-direction*.019,.042),
                       .0058,WHITE,INLAY,.029,norm=craft.Z)
            point_leaf((x+s*.009,y+direction*.002,.042),
                       (x+s*.017,y+direction*.044,.042),
                       .0055,WHITE,INLAY,.03,norm=craft.Z)


def electronics():
    # Two small cloth grilles, a jade pilot light, a three-key brass control.
    for s in (-1,1):
        box((s*.38,.046,.041),(.426,.026,.006),WHITE,INK,.0028)
        box((s*.38,.046,.044),(.418,.018,.004),WHITE,GRILLE,.0018)
    for i in range(3):
        box((-.725+i*.037,.046,.0445),(.025,.009,.007),WHITE,METAL,.0032)
    pin(.706,.046,.041,.012)
    pin(.706,.046,.043,.008,JADE)
    # Keyhole brackets and the rear housing matter on detached previews.
    box((0.,.55,-.013),(1.644,1.009,.052),WHITE,INK,.025,segments=4)
    box((0.,.54,-.038),(.501,.186,.011),WHITE,PAINT,.005)
    box((0.,.584,-.043),(.298,.023,.004),WHITE,GRILLE,.0019)
    for s in (-1.,1.):
        box((s*.483,.55,-.0405),(.075,.54,.010),WHITE,INK,.0048)
        box((s*.483,.55,-.0445),(.051,.518,.004),WHITE,PAINT,.0019)
        for t in (-1.,1.):
            y=.55+.211*t
            lathe((s*.483,y,-.044),[(0,.013),(.004,.014)],WHITE,INK,n=12,rotate=rot("X",-pi/2))
            box((s*.483,y+.014,-.0456),(.012,.031,.004),WHITE,INK,.002)
        for y in (.212,.885):
            box((.376*s,y,-.040),(.465,.033,.005),WHITE,GRILLE,.002)
    with place((0,.52,-.0435),turn=pi):
        gull((0.,0.,.0),.089,METAL)


if __name__ == "__main__":
    output = Path(sys.argv[sys.argv.index("--")+1]) if "--" in sys.argv else project / "game/cinema"
    output.mkdir(parents=True, exist_ok=True)
    craft.out = output
    craft.reset("Soundings")
    body()
    carving()
    electronics()
    craft.bake("frame", ao=16, radius=.061, depth=.47)

