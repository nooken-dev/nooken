#!/usr/bin/env python3
"""Build the Meridian drafting station and its cloth as two portable meshes.

Run with Python 3.10+ from any directory. The shared glTF writer is the only
project dependency. Metres, +Y up, observer on the +Z side of the table.
"""
from math import cos, pi, sin, tau
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "observatory"))
sys.dont_write_bytecode = True
from meshkit import Frame, Mesh, V, X, Y, Z, color, outline, save_glb

OUT = HERE.parents[1] / 'game' / 'atelier' / 'workbench.glb'
A = Frame()
BODY = Mesh('Cabinet')
FLAG = Mesh('Pennant')
TOP = .881
PANEL = A.moved(y=1.505, z=-.14)
POLE = A.moved(x=-.984, z=-.414)

# UV.x is the finish group used by the game. The base paint is also present
# as ordinary glTF vertex colors for previews without the runtime shader.
WOOD = .0
PAINT = .25
ALLOY = .50
BONE = .72
GLASS = .95
oak = color('a24e2b')
walnut = color('5a3025')
chestnut = color('773620')
honey = color('c7743f')
amber = color('df8a43')
midnight = color('12242f')
lacquer = color('203a42')
ocean = color('285a62')
jade = color('387e7c')
seafoam = color('62b8a7')
shell = color('ffe2a3')
ivory = color('efdaa8')
sand = color('d5a765')
copper = color('9c5631')
brass = color('d5923d')
gold = color('ffbe53')
light = color('ffebae')
vermillion = color('d84b29')


def lathe(f, profile, pigment, kind=ALLOY, n=16):
    BODY.band(f, profile, pigment, kind, n=n)


def boss(f, r, depth, pigment, kind=ALLOY, n=16):
    h = depth * .5
    lathe(f, [(0, h), (r, h), (r, -h), (0, -h)], pigment, kind, n)


def diamond(f, w, h, paint, thickness=.005, kind=ALLOY):
    BODY.slab(f, [(0, -h/2), (w/2, 0), (0, h/2), (-w/2, 0)], thickness, paint, kind)


def rod(start, end, radius, pigment=brass, n=8):
    length = end - start
    w = length.unit()
    u = (X if abs(w.dot(Y)) > .95 else Y).cross(w).unit()
    boss(Frame(.5*(start+end), u, w.cross(u), w), radius,
         length.dot(length)**.5, pigment, n=n)


def contour(f, layers, paints, kind=PAINT, n=4, cap=None):
    """Sweep a stepped moulding around a rounded rectangle. List each layer
    as half width, half height, corner radius and offset from the XY plane.
    """
    angles = [i*pi/2 + j*pi/(2*n) for i in range(4) for j in range(n+1)]
    rays = [f.u*cos(a) + f.v*sin(a) for a in angles]
    sides = [(x, y) for x, y in ((1,1),(-1,1),(-1,-1),(1,-1)) for j in range(n+1)]
    rows = []
    for width, height, radius, depth in layers:
        row = [f((width-radius)*x, (height-radius)*y, depth) + ray*radius
               for (x, y), ray in zip(sides, rays)]
        rows.append(row)
    if cap:
        BODY.face(rows[0], cap[0], kind, f.w)
        BODY.face(rows[-1], cap[1], kind, -f.w)
    for i, (rear, front) in enumerate(zip(rows, rows[1:])):
        outward = layers[i][3]-layers[i+1][3]
        axial = layers[i+1][0]-layers[i][0]
        smooth = [(outward*r + axial*f.w).unit() for r in rays]
        for j in range(len(rays)):
            n1, n2 = smooth[j-1], smooth[j]
            BODY.face([rear[j-1], front[j-1], front[j], rear[j]], paints[i], kind,
                      normals=[n1, n1, n2, n2])


def panel(f, width, height, depth, radius, paint, kind=PAINT, bevel=.004, n=3):
    x, y, z, b = width*.5, height*.5, depth*.5, bevel
    contour(f, [(x-b, y-b, radius-b, z), (x, y, radius, z-b),
                (x, y, radius, -z)], [paint*1.114, paint*.864],
            kind, n=n, cap=(paint, paint*.73))


def trestles():
    # The sabots extend below the datum so they catch uneven ground.
    for ix in (-1,1):
        for iz in (-1,1):
            top = V(.79*ix, .762, .307*iz)
            toe = V(.892*ix, -.301, .36*iz)
            axis = (top-toe).unit()
            side = axis.cross(Z).unit()
            leg = Frame(toe, side, axis, side.cross(axis))
            BODY.bar(leg.moved(y=.56).floor(), .121, .129, 1.12, walnut, WOOD, .018)
            for height, width, thickness, paint, kind in [
                    (.221, .149, .211, lacquer, PAINT),
                    (.342, .144, .052, copper, ALLOY),
                    (.378, .145, .021, gold, ALLOY),
                    (.825, .135, .048, brass, ALLOY),
                    (.914, .158, .137, ocean, PAINT)]:
                BODY.bar(leg.moved(y=height).floor(), width, width, thickness, paint, kind, .018)
            diamond(leg.moved(y=.916, z=iz*.081), .073, .093, gold)
            # Inside knee braces share the angle of the main leg.
            brace = Frame(V(.712*ix, .572, .322*iz), X*ix, Y, Z*ix)
            BODY.slab(brace, [(-.183, .113), (.051, -.092), (.115, -.099),
                              (.115, .131), (-.183, .131)], .074, oak, WOOD)
        BODY.bar(A.moved(x=ix*.824, y=.341), .073, .084, .663, chestnut, WOOD)
        BODY.bar(A.moved(x=ix*.824, y=.384), .084, .014, .663, copper, ALLOY)
    BODY.bar(A.moved(y=.273, z=-.337), 1.673, .113, .074, walnut, WOOD, .012)
    BODY.bar(A.moved(y=.335, z=-.337), 1.649, .018, .08, brass, ALLOY)


def cabinet():
    trestles()
    BODY.bar(A.moved(y=.708).floor(), 1.82, .795, .164, walnut, WOOD, .048)
    BODY.bar(A.moved(y=.64).floor(), 1.851, .815, .036, lacquer, PAINT, .036)
    BODY.bar(A.moved(y=.663).floor(), 1.847, .814, .015, brass, ALLOY, .035)
    for sign in (-1,1):
        drawer = A.moved(x=.448*sign,y=.718,z=.407)
        panel(drawer, .807, .098, .034, .023, oak, WOOD, n=2)
        BODY.bar(drawer.moved(z=.02), .721, .061, .012, chestnut, WOOD, .016)
        BODY.bar(drawer.moved(z=.026), .709, .052, .005, honey, WOOD, .015)
        BODY.bar(drawer.moved(z=.045), .115, .035, .045, brass, ALLOY, .009)
        BODY.bar(drawer.moved(z=.063), .119, .031, .014, gold, ALLOY, .006)
        for x in (-.321,.321):
            diamond(drawer.moved(x=x,z=.031), .042, .041, brass)
    table = A.moved(y=TOP).floor()
    contour(table, [(.984,.443,.067,-.005),(1.022,.481,.093,-.018),
                    (1.03,.489,.097,-.035),(1.03,.489,.097,-.071),
                    (1.018,.477,.087,-.081),(.997,.456,.081,-.099)],
            [honey, amber, oak, brass, chestnut], WOOD, cap=(oak, walnut))
    # Leather desktop with an inset brass binding.
    contour(table, [(.922,.391,.053,.0),(.936,.405,.059,.001),
                    (.94,.409,.061,.0),(.951,.42,.065,-.001),(.96,.429,.068,-.007)],
            [ocean, sand, lacquer, walnut], PAINT, n=3, cap=(ocean, walnut))
    for side in (-1, 1):
        for end in (-1, 1):
            diamond(table.moved(x=side*.878, y=end*.353, z=.003), .038, .055, brass)


def display():
    # A clear rectangular opening surrounds the emissive 1.400 x 0.875 m
    # surface. Everything here stays behind the glass input plane at z=-.14.
    f = PANEL
    panel(f.moved(z=-.077), 1.547, 1.025, .141, .083, lacquer, bevel=.019, n=5)
    contour(f, [(.701, .4385, .001, -.002), (.716,.4535,.016,-.002),
                (.72,.4575,.020,-.003),(.731,.4685,.031,-.004),
                (.746,.4835,.046,-.015),(.765,.5025,.065,-.015),
                (.778,.5155,.078,-.024),(.778,.5155,.078,-.102),
                (.772,.5095,.072,-.113)],
            [midnight, brass, ocean, jade, lacquer, gold, copper, brass], ALLOY, n=5)
    contour(f, [(.775,.5125,.074,-.061),(.78,.5175,.079,-.065),
                (.78,.5175,.079,-.079),(.775,.5125,.074,-.083)],
            [gold, lacquer, brass], ALLOY)
    for sign in (-1,1):
        # Feet and trunnions are visible in silhouette.
        post = A.moved(x=.618*sign,y=TOP,z=-.224)
        panel(post.moved(y=.018).floor(), .205, .271, .035, .042, brass, ALLOY)
        stem = post.moved(y=.080)
        BODY.slab(stem, [(-.078,-.053),(-.039,.079),(.039,.079),(.078,-.053)][::-1],
                  .102, lacquer, PAINT)
        diamond(stem.moved(z=.055), .047, .075, gold)
        wheel = Frame(f(.784*sign, -.202, -.069), Y, Z*sign, X*sign)
        boss(wheel, .083, .065, lacquer, PAINT, n=20)
        boss(wheel.moved(z=.034), .075, .025, gold, n=20)
        boss(wheel.moved(z=.048), .058, .018, jade, n=20)
        boss(wheel.moved(z=.061), .025, .01, brass, n=12)
        for y in (.407,-.407):
            diamond(f.moved(x=.748*sign,y=y,z=-.007), .021,.041,gold)
        # Etched ticks run along the upper rail.
        for i in range(9):
            x = sign*(.078+i*.068)
            diamond(f.moved(x=x,y=.48,z=-.004),.014 if i%3 else .021,.015,brass)
    diamond(f.moved(y=.481,z=-.001), .115, .059, gold, .009)
    diamond(f.moved(y=.481,z=.004), .054, .031, jade)
    for i in range(3):
        boss(f.moved(x=.575+i*.038,y=-.478,z=-.005),.008,.008,
             [jade, brass, light][i], GLASS if i==2 else ALLOY, n=8)
    # The back is a finished side of the furniture as well.
    back = Frame(f(0, 0, -.154), -X, Y, -Z)
    panel(back, 1.433,.909,.057,.066,ocean,bevel=.015,n=5)
    for side in (-1,1):
        for i in range(8):
            BODY.bar(back.moved(x=.504*side,y=i*.046-.169,z=.033),
                     .212,.019,.014, midnight, PAINT, .007)
    sight = back.moved(z=.041)
    BODY.ring(sight,.242,.018,.027,brass,ALLOY,n=40)
    BODY.ring(sight,.179,.014,.026,lacquer,PAINT,n=36)
    for j in range(8):
        diamond(sight.turn(j*tau/8).moved(y=.184,z=.021), .084, .292 if j%2==0 else .131, gold)
    boss(sight,.086,.031,brass)
    BODY.oval(sight.moved(z=.027),(.056,.056,.031),seafoam,GLASS,12,6)


def keyboard():
    a = .129
    keys = Frame(V(-.034, TOP+.034, .171), X, Y*sin(a)-Z*cos(a), Y*cos(a)+Z*sin(a))
    panel(keys, .662, .251, .037, .039, walnut, WOOD, bevel=.008)
    panel(keys.moved(z=.018), .648, .243, .014, .032, brass, ALLOY)
    panel(keys.moved(z=.027), .631, .229, .01, .025, lacquer)
    # Stagger the keycaps. Wider return, shift, modifier and space keys are
    # placed like an actual keyboard and share its slight tilt.
    rows = [[1]*13+[2], [1.5]+[1]*12+[1.5], [1.75]+[1]*11+[2.25],
            [2.25]+[1]*10+[2.75], [1.25]*3+[6.25]+[1.25]*4]
    for j, widths in enumerate(rows):
        pitch = .0404
        left = -sum(widths)*pitch*.5
        for i, units in enumerate(widths):
            x = left + pitch*units*.5
            left += units*pitch
            pigment = ivory if units==1 else jade
            if j==i==0:
                pigment = vermillion
            if j==4 and units>3.0:
                pigment = sand
            if j==2 and i==len(widths)-1:
                pigment = gold
            f = keys.moved(x=x,y=.041*(2-j),z=.041)
            # A tapered, open-backed key mould. Exclude hidden bottoms from
            # the batch so many stations can share the same matrix of keys.
            w = pitch*units*.5
            base = [f(u,v,-.011) for u,v in outline(w-.001,.019,.004)]
            head = [f(u,v,.009) for u,v in outline(w-.004,.016,.003)]
            BODY.face(head, pigment, BONE, f.w)
            for k in range(8):
                BODY.face([base[k-1],base[k],head[k],head[k-1]],pigment*.71,BONE)
            if units==1 and (i+j)%3:
                # Tiny engraved strokes stay legible without fake letters.
                BODY.face([f(-.01,.006,.0096),f(-.004,.006,.0096),
                           f(-.004,.009,.0096),f(-.01,.009,.0096)],sand,BONE,f.w)
    # A stone trackball with a double knurled thumb wheel.
    at = A.moved(x=.433,y=TOP,z=.209).floor()
    panel(at.moved(z=.026), .163,.211,.053,.070,lacquer, bevel=.013,n=4)
    pad = at.moved(y=.012,z=.049)
    boss(pad,.065,.022,brass,n=24)
    BODY.oval(pad.moved(z=.009),(.054,.054,.045),jade,ALLOY,n=20,lats=8)
    for sign in (-1, 1):
        BODY.bar(at.moved(x=sign*.031,y=-.065,z=.051),.045,.024,.009,gold,ALLOY,.005)


def planetarium():
    # Brass tabletop meridian on a graduated enamel base. Its tilted hoops
    # recall the distant tower without covering the active screen.
    base = A.moved(x=-.856,y=TOP,z=.08)
    f = base.floor()
    lathe(f,[(0,.025),(.115,.025),(.126,.015),(.126,0)],copper,n=24)
    boss(f.moved(z=.031), .106,.017,gold,n=24)
    boss(f.moved(z=.051), .067,.031,lacquer,PAINT)
    boss(f.moved(z=.073), .037,.023,brass)
    c = base.moved(y=.212)
    BODY.ring(c,.138,.012,.019,brass,ALLOY,n=32)
    a = .921
    e = Frame(c.o,V(cos(a),0,-sin(a)),Y,V(sin(a),0,cos(a)))
    BODY.ring(e,.112,.014,.019,gold,ALLOY,n=28)
    c = c.turn(.343)
    BODY.ring(c.floor(),.131,.013,.019,jade,ALLOY,n=32)
    rod(c(0,-.149),c(0,.149),.006,copper)
    for s in (-1,1):
        boss(c.moved(y=.139*s), .017,.037,gold,n=8)
    BODY.oval(c,(.063,.063,.063),light,GLASS,16,8)


def compass():
    field = A.moved(x=.733,y=TOP,z=.179).floor().turn(-.34)
    lathe(field,[(0,.051),(.141,.051),(.152,.04),(.152,.013),(.146,0)], copper, n=32)
    boss(field.moved(z=.051), .141,.011, gold, n=32)
    boss(field.moved(z=.059), .124,.011, midnight, PAINT, n=32)
    BODY.band(field, [(.091,.066),(.095,.066)], brass, ALLOY, n=32)
    for i in range(16):
        g = field.turn(tau*i/16)
        length = .068 if i%4==0 else .03 if i%2==0 else .018
        BODY.face([g(-.006,.114,.068),g(0,.114-length,.068),g(.006,.114,.068)],shell,BONE,g.w)
    compass_needle = field.turn(-.243)
    for half in (0,1):
        g = compass_needle.turn(pi*half)
        BODY.face([g(-.02,0,.078),g(0,.096,.078),g(.02,0,.078)],
                  vermillion if not half else light, BONE,g.w)
    boss(field.moved(z=.08), .016,.015, gold, n=10)
    BODY.ring(field.moved(y=.162,z=.031), .031,.008,.011, gold, ALLOY, n=16)


def charts():
    f = A.moved(x=-.525,y=TOP,z=.174).floor().turn(-.127)
    BODY.bar(f.moved(z=.004), .271,.261,.007, ivory,BONE)
    # Both chart edges are curled around split brass cylinders.
    for side in (-1,1):
        shaft = Frame(f(side*.129, .0, .024), f.u, -f.w, f.v)
        boss(shaft, .022,.278,sand, BONE, n=10)
        for end in (-1,1):
            boss(shaft.moved(z=end*.139), .017,.014, gold, n=8)
    BODY.band(f, [(.072,.008),(.076,.008)], copper, ALLOY, n=24)
    for i in range(8):
        t = f.turn(i*pi/4)
        BODY.face([t(-.014,0,.009),t(0,.089 if i%2==0 else .046,.009),t(.014,0,.009)],
                  jade if i%2 else copper, PAINT,t.w)
    rod(f(-.101,-.098,.016),f(.088,.112,.016),.007,walnut, n=6)
    rod(f(-.101,-.098,.016),f(-.084,-.08,.016),.008,gold, n=6)


def pennant():
    shaft = POLE.floor()
    for y1,y2,r,paint in [(.703,.982,.053,brass),(.978,1.267,.044,lacquer),
                          (1.24,2.77,.034,walnut),(2.737,4.066,.026,oak)]:
        boss(shaft.moved(z=(y1+y2)*.5),r,y2-y1,paint,n=12)
    for y in (1.018, 1.258, 2.716, 2.77, 3.117, 3.991, 4.071):
        boss(shaft.moved(z=y),.048,.045,gold,n=12)
    finial = POLE.moved(y=4.185)
    BODY.ring(finial,.081,.015,.031,brass, ALLOY, n=24)
    BODY.oval(finial,(.049,.049,.049),light,GLASS,12,6)
    diamond(finial.moved(y=.103),.062,.148,gold,.026)
    diamond(finial.moved(y=-.103),.05,.091,gold,.026)

    # A split sail cut from a single cloth. Normalized distance from the pole
    # remains continuous at the fork. Only the free edge moves in the wind.
    n,m = 24,12
    rows = []
    for j in range(m+1):
        row = []
        s = j/m
        for i in range(n+1):
            t = i/n * (1.-.29*(1.-2.*abs(s-.5)))
            y = 3.956-.796*s-.148*t+.087*sin(t*5.2)
            z = .126*sin(6.91*t+1.18*s) * (1.-(1.-t)**3)
            p = POLE(1.784*t+.014,y,z)
            row.append((p,(t,s)))
        rows.append(row)
    previous = []
    for j in range(m+1):
        row = []
        for i in range(n+1):
            down = rows[min(j+1,m)][i][0]-rows[max(j-1,0)][i][0]
            across = rows[j][min(i+1,n)][0]-rows[j][max(i-1,0)][0]
            row.append((*rows[j][i],down.cross(across).unit()))
            if j and i:
                p,uv,norm = zip(previous[i-1],row[i-1],row[i],previous[i])
                FLAG.face(p,jade,normals=norm,uv=uv)
        previous = row


def station():
    cabinet()
    display()
    keyboard()
    planetarium()
    compass()
    charts()
    pennant()
    save_glb(OUT, [BODY, FLAG])


if __name__ == '__main__':
    station()
