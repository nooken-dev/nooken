#!/usr/bin/env python3
"""Generate the portable Meridian armillary, including all painted geometry.

Run `python3 -B make.py` from any directory. The five named mesh groups
map to one solid batch and four independently animated components.
"""
from math import cos, pi, sin, tau
from pathlib import Path
from random import Random

from meshkit import Frame, Mesh, ORIGIN, V, X, Y, Z, color, mix, ring_uv, save_glb

OUTPUT = Path(__file__).resolve().parents[2] / 'game' / 'observatory'
rng = Random(1407)
BASE = .45
PILLAR = 2.39
PIVOT = 12.85
A = Frame()
O = Frame(Y * PIVOT)
warm_stone = [color(code) for code in ['e9cc9e', 'ecdbb4', 'd5bc8d', 'dbd3ad', 'e1cca5']]
stone, ivory, biscuit, silt, flint = warm_stone
marl = color('b5a47a')
edge = color('f4e8bf')
shade = color('92896c')
dark = color('142b33')
charcoal = color('253d44')
patina = color('387d77')
copper = color('ac572e')
brass = color('d08c3b')
peach = color('eb9946')
glint = color('ffe6a2')
gold = color('ffc455')
enamel = color('67baaa')
ocher = color('e55826')
leaf = color('629754')
SOLID = Mesh('Belvedere')
EQUATOR = Mesh('Equator', O.o)
ECLIPTIC = Mesh('Ecliptic', O.o)
ORBIT = Mesh('Orbit', O.o)
SILK = Mesh('Streamers')


def cast(mesh, f, r, h, paint, kind=.5, n=24):
    z = h * .5
    mesh.band(f, [(0, z), (r, z), (r, -z), (0, -z)], paint, kind, n)


def terrace(mesh, f, size, depth, paint, chamfer=.15, kind=0):
    mesh.bar(f.floor(), size, size, depth, paint, kind, chamfer)


def lozenge(mesh, f, length, width, thickness, paint, kind=.5):
    mesh.slab(f, [(0, -length/2), (width/2, 0), (0, length/2), (-width/2, 0)],
              thickness, paint, kind)


def pavers():
    # The floor is an orrery in its own right. The wide face of every block
    # shades into the foot of the next step, so the stairs read without AO.
    floor = A.floor()
    SOLID.band(floor, [(0, .437), (5.12, .437), (5.12, .29), (5.52, .29),
                        (5.52, .14), (5.92, .14), (5.92, -.65)], shade, n=72)
    for step in range(3):
        h = .15 * (step + 1)
        r = 5.96 - step * .4
        sectors = 24
        for i in range(sectors):
            a = (i + step * .5) * tau / sectors
            b = tau / sectors - .0028
            tint = rng.choice(warm_stone)
            SOLID.band(floor, [(r-.43, h), (r-.03, h), (r, h-.033), (r, h-.15)],
                       tint, n=4, start=a, sweep=b)
    for i in range(16):
        SOLID.band(floor, [(1.55, BASE), (4.73, BASE)], rng.choice([silt, ivory, flint]),
                   n=6, start=i * tau / 16, sweep=tau/16-.002)
    SOLID.band(floor, [(0, .452), (1.57, .452)], charcoal, n=72)
    for r, width, tone in [(1.53, .089, brass), (1.41, .017, gold), (.87, .026, copper),
                           (.34, .051, brass), (4.56, .095, patina), (4.67, .033, brass)]:
        SOLID.band(floor, [(r-width, .454), (r, .454)], tone, .5, n=96)
    for i in range(24):
        ray = floor.turn(i * tau / 24)
        size = 1.1 if i % 6 == 0 else .64 if i % 3 == 0 else .30
        y = 1.36
        for side, tone in ((-1, patina), (1, brass)):
            SOLID.face([ray(0, y, .46), ray(0, y-size, .46), ray(side*size*.132, y-size*.78, .46)],
                       tone, .5, ray.w)
    SOLID.band(floor, [(0, .456), (.19, .456)], glint, .89, n=24)


def columns():
    for ix in (-1, 1):
        for iz in (-1, 1):
            f = A.moved(x=PILLAR * ix, z=PILLAR * iz)
            terrace(SOLID, f.moved(y=.605), 1.60, .31, marl, .19)
            terrace(SOLID, f.moved(y=.769), 1.58, .09, ivory, .19)
            terrace(SOLID, f.moved(y=.877), 1.43, .135, shade, .18)
            terrace(SOLID, f.moved(y=.954), 1.405, .08, brass, .17, .5)
            terrace(SOLID, f.moved(y=2.022), 1.08, 2.24, shade, .13)
            for j in range(5):
                terrace(SOLID, f.moved(y=1.191 + j*.421), 1.24-j*.027, .419,
                        rng.choice(warm_stone) * (.849 + .035 * j), .15)
            terrace(SOLID, f.moved(y=3.15), 1.34, .15, charcoal, .17, .5)
            terrace(SOLID, f.moved(y=3.238), 1.38, .034, brass, .19, .5)
            terrace(SOLID, f.moved(y=3.32), 1.425, .130, ivory, .19)
            # Tapered glaze inlays on the two outward-facing sides.
            for axis in (Z * iz, X * ix):
                panel = Frame(f.o + .622 * axis, Y.cross(axis), Y, axis)
                SOLID.bar(panel.moved(y=2.02), .31, 2.06, .038, dark, .5, .099)
                SOLID.bar(panel.moved(y=2.12, z=.026), .203, 1.813, .02, patina, .5)
                lozenge(SOLID, panel.moved(y=1.99, z=.041), .49, .17, .042, gold)
                lozenge(SOLID, panel.moved(y=2.55, z=.041), .128, .07, .042, brass)


def arcade(f):
    """A voussoir arch segmented along the load path, mirrored on four sides."""
    hub = f.moved(y=3.385)
    span, inner, outer, top = PILLAR, 1.78, 2.216, 2.38
    # Rear backing under the very small mortar joints.
    SOLID.band(hub, [(1.802, .471), (2.202, .471), (2.202, -.47), (1.802, -.47)],
               shade, n=30, sweep=pi, loop=True)
    for i in range(15):
        a = i * pi / 15
        key = i == 7
        r = inner - .102 if key else inner
        z = .653 if key else .601
        tint = edge if key else rng.choice(warm_stone)
        SOLID.band(hub, [(r, -z), (r, z-.038), (r+.038, z), (outer-.046, z),
                         (outer, z-.045), (outer, -z)], tint,
                   n=2, start=a+.002, sweep=pi/15-.004, loop=True)
    SOLID.band(hub, [(1.876, .623), (1.938, .623)], brass, .5, n=36, sweep=pi)
    SOLID.ring(hub.moved(z=.614), 2.139, .081, .054, charcoal, .5, n=36, sweep=pi)
    SOLID.band(hub, [(2.135, .648), (2.159, .648)], glint, .5, n=36, sweep=pi)
    for i in range(12):
        angle = i * pi / 12
        a = (outer + .01) * ring_uv(angle)
        b = (outer + .01) * ring_uv(angle + pi / 12)
        SOLID.slab(hub, [(b[0], b[1]), (a[0], a[1]), (a[0], top), (b[0], top)],
                   .94, rng.choice(warm_stone))
    for side in (-1, 1):
        SOLID.bar(hub.moved(x=side*(outer+span+.57)*.5, y=top*.5),
                  span+.57-outer, top, 1.02, stone)
        # Tall corner pilasters extend the lines of the structure upward.
        SOLID.bar(hub.moved(x=side*span, y=top*.5, z=.484), .65, top, .14, flint, .0, .02)
    lozenge(SOLID, hub.moved(y=1.993, z=.697), .487, .347, .128, dark)
    lozenge(SOLID, hub.moved(y=1.993, z=.783), .338, .233, .073, gold)


def ceiling():
    # A ceiling dial echoes the floor rose when seen from the archway.
    vault = Frame(Y * 5.68, X, Z, -Y)
    SOLID.band(vault, [(0, .075), (1.058, .075), (1.141, .02), (1.141, -.01)],
               charcoal, .5, n=40)
    for r, width, paint in [(1.068, .041, brass), (.967, .014, glint),
                            (.539, .042, patina), (.279, .04, gold)]:
        SOLID.band(vault, [(r - width, .081), (r, .081)], paint, .5, n=40)
    for i in range(12):
        p = vault.turn(i * tau / 12).moved(y=.658, z=.102)
        long = i % 3 == 0
        lozenge(SOLID, p, .548 if long else .245, .107, .055, gold if long else brass)
    SOLID.oval(vault.moved(z=.077), (.203, .203, .083), glint, .96, n=16, lats=6)


def gallery():
    ceiling()
    for x in (X, -Z, -X, Z):
        z = x.cross(Y)
        arcade(Frame(PILLAR * z, x, Y, z))
    for y, size, thick, tint, stone_edge in [
        (5.778, 6.10, .188, marl, True),
        (5.91, 6.36, .113, edge, True),
        (6.016, 6.48, .11, brass, False),
        (6.206, 6.38, .277, charcoal, False),
        (6.38, 6.60, .112, patina, False),
        (6.484, 6.84, .143, ivory, True),
        (6.602, 6.97, .095, edge, True),
    ]:
        terrace(SOLID, A.moved(y=y), size, thick, tint, .29, .0 if stone_edge else .5)
    for x in (X, -Z, -X, Z):
        z = x.cross(Y)
        f = Frame(3.209*z, x, Y, z)
        # Long diagonal ruler marks on the band below the deck.
        for i in range(-10, 11):
            t = f.moved(x=i*.264, y=6.209)
            if not i % 5:
                lozenge(SOLID, t, .192, .115, .036, gold)
            else:
                SOLID.face([t(-.054, -.054), t(-.022, -.054), t(.054, .054), t(.022, .054)],
                           brass, .5, z)


def frame_supports():
    # The ivory horns cradle the sky wheel below its east-west axle.
    # Their radii follow the outside of the dial as it turns in its bearings.
    for side in (-1, 1):
        angle = -1.148 if side == 1 else pi - .035
        SOLID.band(O, [(4.839, -.441), (4.839, .441), (5.468, .441), (5.468, -.441)],
                   shade, n=18, start=angle, sweep=1.183, loop=True)
        for i in range(9):
            a = angle + i*1.183/9 + .002
            SOLID.band(O, [(4.81,-.488), (4.81,.488), (4.88,.58), (5.424,.58),
                           (5.493,.49), (5.493,-.49), (5.424,-.58), (4.88,-.58)],
                       rng.choice(warm_stone), n=2, start=a, sweep=1.183/9-.004, loop=True)
        for sign in (-1, 1):
            rim = O.moved(z=sign*.585)
            SOLID.ring(rim, 5.147, .158, .036, dark, n=30, start=angle, sweep=1.183)
            SOLID.ring(rim.moved(z=sign*.025), 5.147, .055, .03, brass, n=30, start=angle, sweep=1.183)
        # Raking limestone strut from a broad foot to the tangent of the rim.
        cut = [(-.807, .0), (.693, .0), (1.31, 1.93), (.36, 1.91), (-.402, 1.35)]
        axis = Frame(V(2.164*side, 6.62, 0), side*X, Y, side*Z)
        SOLID.slab(axis, cut, 1.01, biscuit)
        SOLID.slab(axis, [(-.94,0), (.45,0), (1.14, 1.68), (.01,1.35)], 1.24, stone)
        terrace(SOLID, axis.moved(y=.097), 1.82, .202, patina, .173, .5)
        terrace(SOLID, axis.moved(y=.244), 1.608, .131, brass, .129, .5)
        for sign in (-1, 1):
            lozenge(SOLID, axis.moved(x=.115,y=.855,z=sign*.642).turn(-.386), .875, .411, .045, charcoal)
            lozenge(SOLID, axis.moved(x=.115,y=.855,z=sign*.673).turn(-.386), .481, .177, .042, gold)
        # Knurled axle, its front verdigris boss and bright caps.
        axle = Frame(O.o + X*side*4.924, Y, Z*side, X*side)
        cast(SOLID, axle, .262, 1.73, copper)
        cast(SOLID, axle.moved(z=.417), .469, .52, dark)
        cast(SOLID, axle.moved(z=.676), .391, .041, gold)
        cast(SOLID, axle.moved(z=.748), .300, .145, brass)
        SOLID.oval(axle.moved(z=.825), (.193,.193,.211), patina, .5, 16, 6)
        boss = O.moved(x=side*5.106)
        cast(SOLID, boss, .562, 1.272, charcoal)
        cast(SOLID, boss, .471, 1.382, brass)
        cast(SOLID, boss, .365, 1.421, patina)
        cast(SOLID, boss, .204, 1.493, gold)
    for y, radius, height, tone in [
        (6.701, 1.342, .17, charcoal), (6.83, 1.25, .111, brass), (7.035, 1.066, .307, patina),
        (7.227, .951, .099, brass), (7.384, .749, .242, dark), (7.569, .811, .132, gold),
        (7.902, .443, .547, copper), (8.187, .556, .158, brass), (8.31, .40, .326, dark),
    ]:
        cast(SOLID, A.moved(y=y).floor(), radius, height, tone, n=32)


def meridian():
    # A solid outer ring, with a dark face to catch the scale at a distance.
    SOLID.band(O, [(4.239,-.203), (4.239,.203), (4.278,.243), (4.607,.243),
                   (4.66,.191), (4.66,-.191), (4.607,-.243), (4.278,-.243)],
               brass, .5, n=96, loop=True)
    SOLID.ring(O, 4.433, .217, .516, dark, .5, n=84)
    for side in (1, -1):
        face = Frame(O.o, side*X, Y, side*Z)
        SOLID.band(face, [(4.242, .266), (4.29, .266)], gold, .5, n=96)
        SOLID.band(face, [(4.561, .266), (4.605, .266)], gold, .5, n=96)
        # The turquoise ring turns in a pair of fixed vertical bearings.
        post = O.moved(y=side*4.112).floor()
        cast(SOLID, post, .095, .344, brass, n=12)
        cast(SOLID, post, .151, .098, dark, n=12)
    for i in range(96):
        a = O.turn(i * tau / 96)
        if i % 12 == 0:
            lozenge(SOLID, a.moved(y=4.434), .579, .416, .617, copper)
            lozenge(SOLID, a.moved(y=4.434), .457, .323, .665, gold)
            lozenge(SOLID, a.moved(y=4.434), .255, .18, .685, patina)
        else:
            h, w = (.195, .068) if i % 4 == 0 else (.094, .032)
            for side in (-1, 1):
                m = a.moved(y=4.36+.5*h, z=side*.268)
                SOLID.face([m(-w, -h*.5), m(0, -h*.5), m(0, h*.5), m(-w, h*.5)],
                           glint, .5, m.w * side)
    # A hollow diamond sight with a polished plumb bead.
    pole = O.moved(y=4.493)
    cast(SOLID, pole.floor().moved(z=.25), .135, .684, dark)
    cast(SOLID, pole.floor().moved(z=.415), .286, .118, copper)
    cast(SOLID, pole.floor().moved(z=.495), .207, .076, gold)
    for turn in (0, 1):
        frame = pole if turn == 0 else Frame(pole.o, -Z, Y, X)
        for sign in (1, -1):
            for i, (y1, y2) in enumerate(((.535, 1.163), (1.163, 2.156))):
                x1 = sign*.467 if i else 0
                x2 = 0 if i else sign*.467
                a = frame(x1,y1)
                b = frame(x2,y2)
                direction = b-a
                axis = direction.unit()
                SOLID.bar(Frame((a+b)*.5, axis.cross(frame.w), axis, frame.w),
                          .083, (direction.dot(direction))**.5+.04, .078, gold if turn == 0 else copper, .5)
    SOLID.oval(pole.moved(y=1.204), (.197,.233,.197), glint, .96, 16, 8)


def wandering_stars():
    # The two main hoops are angled in the exported mesh. Keep the hierarchy
    # shallow so the static appearance survives import by other engines.
    a = .723
    e = Frame(ORIGIN, V(cos(a), 0, -sin(a)), Y, V(sin(a), 0, cos(a)))
    EQUATOR.ring(e, 3.895, .186, .506, patina, .5, n=84)
    for z in (-.221,.221):
        EQUATOR.ring(e.moved(z=z), 3.90, .202, .094, gold, .5, n=84)
    for i in range(12):
        m = e.turn(tau * (i+.5) / 12).moved(y=3.886)
        EQUATOR.bar(m, .194, .25, .602, brass, .5, .049)
    angle = 1.155
    v = X * .813 + Y * .582
    # A wide copper band sloping across the entire mechanism.
    v = v.unit()
    u = Z.cross(v)
    band = Frame(ORIGIN, v, u*cos(angle)+Z*sin(angle), Z*cos(angle)-u*sin(angle))
    # Trunnions lie on the intersection of the two inclined ring planes.
    # Reuse this axle as ECLIPTIC_AXIS in observatory.gd.
    shaft = e.w.cross(band.w).unit()
    for i in (-1, 1):
        boss = Frame(shaft * (3.689 * i), e.w, shaft.cross(e.w), shaft)
        cast(EQUATOR, boss, .071, .338, brass, n=12)
        cast(EQUATOR, boss, .105, .094, dark, n=12)
    ECLIPTIC.ring(band, 3.475, .15, .321, copper, .5, n=80)
    for z in (-.182, .182):
        ECLIPTIC.ring(band.moved(z=z), 3.478, .198, .088, gold, .5, n=80)
    for i in range(32):
        a = band.turn(tau*(i+.25)/32)
        ECLIPTIC.bar(a.moved(y=3.489), .041, .221, .476, glint if i % 4 else patina, .5)
    # The satellite and lunar counterweight follow the long axis of one
    # continuous dark bar. Its socket spins clear of the gilded central sun.
    obliquity = 1.60
    orbital = Frame(ORIGIN, X, V(0,cos(obliquity),sin(obliquity)), V(0,-sin(obliquity),cos(obliquity)))
    ORBIT.ring(orbital, 2.592, .070, .103, dark, .5, n=68)
    ORBIT.ring(orbital.moved(z=.059), 2.592, .040, .038, gold, .5, n=68)
    for i in (-1, 1):
        m = orbital.moved(x=2.592*i)
        radius = .359 if i == 1 else .178
        ORBIT.oval(m, (radius, radius, radius), enamel if i==1 else ivory, .56, 20, 10)
        ORBIT.ring(m, radius*1.04, .043, .042, gold, .5, n=24)
    # Light floats in a bronze rose. The emissive glazing needs no lamps.
    SOLID.oval(O, (.946, .946, .946), color('ffb22f'), 1., 32, 16)
    SOLID.ring(O, 1.177, .108, .196, gold, .53, n=52)
    SOLID.ring(O, 1.02, .035, .103, copper, .5, n=52)
    for i in range(16):
        a = O.turn(i * tau / 16)
        h = .787 if not i % 4 else .514 if not i % 2 else .205
        lozenge(SOLID, a.moved(y=1.172+.454*h), h, .218 if i % 2 else .298,
                .126, gold if i % 2 else brass)


def ribbon(start, width, drop, phase, fork):
    # Cut tapered cloth. Every station across the span can shift independently
    # but is pinned to its staff at t=0. The hem cuts upward in a split tongue.
    rod = Frame(start, Y, Z, X)
    cast(SOLID, rod, .039, width+.249, brass, n=10)
    for side in (-1, 1):
        SOLID.oval(Frame(start + ((width+.238)*.5*side) * X), (.076,.076,.076), glint, .52, 8, 4)
    n, m = 10, 23
    grid = []
    for j in range(m + 1):
        row = []
        for i in range(n + 1):
            s = i / n
            # Parameterise by physical length, so the two tongues don't
            # invert or shear under the same travelling gust as the centre.
            t = (j / m) * (1. - (fork/drop)*(1. - 2.*abs(s-.5)))
            x = width*(s-.5) + drop*.116*pow(t,1.68)
            y = -t*drop
            z = .14*sin(phase+3*t+s) + (.061+.03*t)*sin(11*s - 7*t + phase)
            p = start + V(x, y, z*min(1.,12*t))
            pigment = mix(ocher, peach, .14+.50*t)
            pigment = pigment*(.923 + .093*cos(-11*s+6*t-phase))
            row.append((p, pigment, (t,s)))
        grid.append(row)
    # Normal gradients should flow smoothly over the folds. Preserve a clean
    # hem instead of averaging across the cut or relying on a flat winding.
    prev = []
    for j in range(m + 1):
        row = []
        for i in range(n + 1):
            down = grid[min(m, j+1)][i][0] - grid[max(0, j-1)][i][0]
            right = grid[j][min(i+1, n)][0] - grid[j][max(0, i-1)][0]
            row.append((*grid[j][i], down.cross(right).unit()))
            if i and j:
                data = [prev[i-1], row[i-1], row[i], prev[i]]
                pts, colors, coords, smooth = zip(*data)
                SILK.face(pts, list(colors), normals=smooth, uv=coords)
        prev = row


def banners():
    for sign in (-1, 1):
        y = 5.559
        pin = A.moved(x=sign*2.61, y=y, z=3.43)
        cast(SOLID, pin, .083, 1.06, dark, n=16)
        cast(SOLID, pin.moved(z=.494), .123, .041, gold, n=14)
        ribbon(pin.moved(z=.53).o, .822, 2.962 if sign < 0 else 3.247,
               sign * 1.42, .55)
    # Spare flags off the elevated axle explain which way the wind is blowing.
    for sign, length in ((-1,4.795), (1,3.37)):
        hook = O.moved(x=sign*5.115, y=-.561, z=.617)
        cast(SOLID, hook, .072, .82, dark, n=12)
        ribbon(hook.moved(z=.412).o, .517, length, sign*.761, .529)


def ivy():
    # A few clusters, in the stone batch. Leave unobstructed views through
    # both archways and avoid covering the instrument's moving rings.
    greens = [leaf, color('97b846'), color('508253'), color('285d47')]
    for forward in (Z, -X, X, -Z):
        face = Frame(3.508*forward, Y.cross(forward), Y, forward)
        center = rng.choice((-1, 1)) * 2.018
        for _ in range(11):
            base = center + rng.uniform(-.954, .954)
            last = face(base, 6.64, -.096)
            for j in range(rng.randint(2, 11)):
                t = j / 11
                foot = face(base+.1*sin(j*2.09),6.612-j*.119,.09+.026*sin(j))
                spur = face.u * .016
                SOLID.face([last-spur, foot-spur, foot+spur, last+spur], greens[3], .1,
                           Y if not j else forward)
                last = foot
                reach = (.35-.182*t)*rng.uniform(.735,1.18)
                axis = (rng.uniform(-.84,.86)*face.u - Y + forward*.368).unit()
                side = axis.cross(forward).unit()
                tip = foot + reach*axis
                root = foot + reach*.314*axis
                tint = rng.choice(greens)
                for d in (-1, 1):
                    wing = root + d*.418*reach*side - forward*.045
                    SOLID.face([foot, tip, wing], tint * (.817 if d==1 else 1.), .1, forward)
                    SOLID.face([foot, tip, wing], tint * .675, .1, -forward)


def instrument():
    pavers()
    columns()
    gallery()
    frame_supports()
    meridian()
    wandering_stars()
    banners()
    ivy()
    scene = [SOLID, EQUATOR, ECLIPTIC, ORBIT, SILK]
    save_glb(OUTPUT / 'armillary.glb', scene)


if __name__ == "__main__":
    instrument()
