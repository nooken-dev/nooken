"""Miniature network appliances for the home and workshop."""
from clay import *


def airfoil(pos,angle):
    # Rounded, swept blade with real camber and a thicker leading edge.
    n,k=17,10
    pts,faces,norms=[],[],[]
    for i in range(n):
        t=(i+.0001)/(n-1+.0002)
        w=(.063+.032*t)*sin(pi*t)**.562
        r=.017+t*.232
        curve=.722*(t-.517)*r
        for j in range(k):
            a=j*TAU/k
            y=w*cos(a)
            z=.006*sin(a)+.279*y+.008*sin(pi*t)*sin(a)
            pts.append(V((r,curve+y,z)))
            if i:
                lo=(i-1)*k+j;hi=(i-1)*k+(j+1)%k
                faces.append((lo,hi,hi+k,lo+k))
    for i in range(n):
        for j in range(k):
            side=pts[i*k+(j+1)%k]-pts[i*k+(j-1)%k]
            along=pts[min(i+1,n-1)*k+j]-pts[max(0,i-1)*k+j]
            norms.append(side.cross(along).normalized())
    with at(pos,rz(angle)):add(pts,norms,faces,MAIN)


def fan():
    # Dipped oval foot with four selector keys, and a cast metal yoke.
    slab((0,.036,0),(.514,.072,.42),SHADE,.168,.023,n=6)
    slab((0,.063,.002),(.496,.064,.404),MAIN,.166,.018,n=6,taper=.925)
    slab((0,.084,.095),(.304,.029,.119),SHELL,.045,.011,n=4)
    for i in range(4):
        x=(i-1.5)*.064
        slab((x,.104,.093),(.051,.027,.073),ACCENT if i==0 else HONEY,.012,.007,n=3)
    small((0,.046,-.209),(.077,.024,.002),INK,.009,.0009)
    slab((0,.136,-.089),(.15,.118,.136),SHADE,.043,.021,n=5)
    for s in [-1,1]:
        with at((s*.312,.418,-.016),ry(s*pi/2)):
            coin((0,0,0),.041,.03,BRASS,n=20)
            coin((0,0,.014),.026,.008,MAIN,n=16)
        points=bezier((0,.127,-.091),(s*.34,.119,-.088),(s*.306,.265,-.043),(s*.309,.419,-.016),19)
        tube(points,.018,BRASS,n=9)
    # Rear motor end cap and slotted intake.
    coin((0,.418,-.114),.111,.179,MAIN,n=32,steps=3)
    coin((0,.418,-.194),.095,.029,SHADE,n=28)
    for i in range(9):
        a=i*TAU/9
        small((.061*cos(a),.418+.061*sin(a),-.208),(.036,.011,.004),INK,.004,.001,rz(a+pi/2))
    coin((0,.418,-.204),.031,.011,BRASS,n=18)
    torus((0,.418,-.172),.11,.005,BRASS,rx(pi/2),36,6)
    # Rear spider, rim and swept front guard. Everything is clear of Rotor.
    pivot=(0,.418,.025)
    with at(pivot):
        for r,z,t,c in [(.288,-.038,.008,SHADE),(.291,0,.011,MAIN),(.288,.042,.008,BRASS),
                         (.221,.078,.0044,SHELL),(.152,.092,.0044,SHELL)]:
            torus((0,0,z),r,t,c,rx(pi/2),n=52,k=7)
        for i in range(18):
            a=i*TAU/18
            with at((0,0,0),rz(a)):
                path=bezier((.051,0,.104),(.149,.014,.096),(.276,.03,.089),(.288,0,.041),10)
                tube(path,.0042,SHELL,6)
                if i%2==0:
                    path=bezier((.079,0,-.11),(.149,0,-.091),(.263,0,-.078),(.288,0,-.036),8)
                    tube(path,.005,SHADE,6)
            if i%3==0:
                x=.29*cos(a); y=.29*sin(a)
                rod((x,y,-.04),(x,y,.043),.008,MAIN,n=8)
        coin((0,0,.104),.073,.031,BRASS,n=28)
        coin((0,0,.119),.063,.016,MAIN,n=26)
        seed(0,0,.128,.089,SHELL)
        part('Rotor',pivot)
        for i in range(4):
            airfoil((0,0,0),TAU*i/4)
        coin((0,0,0),.058,.093,SHADE,n=24)
        coin((0,0,.043),.041,.029,BRASS,n=20)
        part('Craft')


def hub():
    # Short rounded switching console with a directional aerial pair and
    # a physical link lamp. Buttons and ports are moulded into the shell.
    for s in [-1,1]:
        for t in [-1,1]:
            cyl((s*.298,.021,t*.149),.043,.042,INK,n=16)
        cyl((s*.302,.398,-.151),.045,.083,SHADE,n=20)
        cyl((s*.302,.428,-.151),.036,.02,BRASS,n=18)
        tip=(s*.349,.551,-.167)
        rod((s*.302,.423,-.151),tip,.029,MAIN,.028,14,.006)
        blob(tip,(.029,.029,.029),MAIN,n=16,steps=8)
    box((0,.217,-.011),(.81,.375,.451),MAIN,.079,.041,n=6,steps=3)
    box((0,.206,.173),(.785,.345,.094),SHADE,.066,.017,n=5)
    box((0,.217,.195),(.776,.344,.06),SHELL,.061,.016,n=6)
    # Inset, 16:9 display.
    box((-.124,.222,.225),(.459,.287,.035),INK,.043,.012,n=5)
    box((-.124,.222,.239),(.431,.259,.016),paint('344657','plastic'),.027,.006,n=4)
    # The indicator is a dedicated mesh so automation can change only its light.
    coin((.23,.269,.223),.077,.026,BRASS,n=28)
    coin((.23,.269,.237),.06,.018,SHADE,n=26)
    part('Indicator',(.23,.269,.247))
    coin((.23,.269,.247),.035,.016,SEA,n=24,steps=2)
    part('Craft')
    for i in range(5):
        small((.157+i*.037,.13,.225),(.019,.068,.008),INK,.008,.003)
    # Heat slots and a small embossed crest on top.
    for i in range(9):
        slab(((i-4)*.042,.403,-.079),(.019,.007,.165),SHADE,.009,.002,n=2,steps=1)
    seed(0,.405,.11,.097,BRASS,F)
    # Back face: four LAN ports, a colour-coded uplink, and barrel jack.
    with at((0,.203,-.2255),ry(pi)):
        box((0,0,.008),(.696,.243,.02),SHADE,.034,.006,n=4)
        for i in range(5):
            x=-.25+i*.103
            small((x,0,.018),(.093,.097,.009),POP if i==0 else SHELL,.009,.002)
            small((x,0,.022),(.078,.07,.005),INK,.005,.001)
            for j in range(4):
                small((x+(j-1.5)*.015,-.018,.024),(.006,.018,.003),BRASS,.001,.0006)
        coin((.257,0,.018),.046,.013,BRASS,n=20)
        coin((.257,0,.025),.032,.006,INK,n=16)
        coin((.257,0,.027),.009,.005,SILVER,n=12)
        label((-.05,-.085,.019),'LAN',.024,SHELL,.146)


RECIPES={'fan':(fan,(.66,.42,.72)), 'hub':(hub,(.81,.51,.58))}
