"""Seating, work surfaces, fitted bedroom pieces and soft furnishings."""
from clay import *


def stand(x,z,top,radius,flare=.056,colour=OAK):
    """One tapered, splayed leg with a dipped foot and a brass ferrule."""
    base=V((x,.019,z))
    high=V((x-math.copysign(flare,x),top,z-math.copysign(flare,z)))
    rod(base,high,radius*.713,paint(colour,'grain_up'),radius,16,.009)
    cyl((x,.014,z),radius*.733,.028,BARK,n=16,steps=1)
    rod(base.lerp(high,.077),base.lerp(high,.119),radius*.793,BRASS,radius*.807,16,.004)


def drawer(x,y,z,w,h,c=OAK):
    box((x,y,z),(w,h,.066),c,.033,.012,n=4)
    small((x,y,z+.03),(w-.079,h-.058,.014),paint(c,factor=.93),.023,.005)
    for s in [-1,1]:
        coin((x+s*.083,y,z+.043),.027,.023,BRASS,n=14)
    rod((x-.114,y,z+.057),(x+.114,y,z+.057),.018,BRASS,n=14,bevel=.007)


def desk():
    # Solid, full-depth and completely flat, including the rear corners.
    for t in [-1,1]:
        for s in [-1,1]: stand(s*1.093,t*.347,.761,.086,.034)
        slab((1.038*t,.669,0),(.144,.126,.804),paint('oak','grain_z'),.036,.019,n=4)
    slab((0,.719,0),(2.338,.096,.914),BARK,.088,.019,n=4)
    slab((0,.777,0),(2.474,.094,.973),OAK,.103,.028,n=6)
    slab((0,.813,0),(2.52,.094,1.),HONEY,.111,.031,n=6,steps=3)
    # A lower trestle and cable tray along the back keep the legroom open.
    box((0,.578,-.311),(2.145,.245,.109),OAK,.026,.013)
    slab((0,.277,-.293),(2.116,.093,.108),BARK,.036,.012)
    for s in [-1,1]:
        slab((s*1.058,.281,.004),(.096,.091,.675),paint('bark','grain_z'),.021,.012)
        coin((s*1.037,.264,.379),.014,.011,BRASS,n=12)
    # A keyboard drawer on the left and a two-drawer bank on the right.
    slab((.786,.514,.007),(.745,.396,.761),BARK,.059,.014,n=4)
    slab((.766,.334,.003),(.741,.069,.78),OAK,.052,.019,n=4)
    drawer(.756,.604,.397,.674,.15,MAIN)
    drawer(.756,.435,.397,.674,.157,OAK)
    box((-.334,.645,.012),(1.351,.123,.794),BARK,.032,.011)
    drawer(-.333,.643,.401,1.31,.12,OAK)
    with at((1.159,.528,0),RIGHT):
        small((0,0,0),(.618,.285,.019),OAK,.028,.007)
        seed(0,0,.013,.121,BRASS)


def table():
    # A square cafe table built around a turned, fluted pedestal.
    for i in range(4):
        with at((0,0,0),ry(pi*.25+i*pi*.5)):
            slab((.339,.073,0),(.711,.109,.159),OAK,.077,.027,n=5)
            cyl((.629,.023,0),.066,.046,BARK,n=18)
            rod((.49,.066,0),(.055,.278,0),.061,paint('oak','grain_up'),.089,14,.009)
            cyl((.59,.129,0),.026,.008,BRASS,n=14,steps=1)
    lathe((0,0,0),[(.094,.23),(.126,.25),(.169,.227),(.217,.186),(.29,.154),
                    (.451,.139),(.499,.155),(.536,.191),(.567,.257),(.609,.233)],
          paint('oak','grain_up'),n=36)
    cyl((0,.209,0),.204,.056,MAIN,n=36)
    for y,r in [(.179,.219),(.241,.196),(.513,.186)]:
        torus((0,y,0),r,.013,BRASS,n=32)
    slab((0,.582,0),(1.19,.088,1.19),BARK,.188,.024,n=5)
    slab((0,.627,0),(1.371,.079,1.371),OAK,.168,.024,n=5)
    slab((0,.672,0),(1.46,.096,1.46),HONEY,.135,.031,n=6,steps=3)


def shelf():
    # Two display bays. Each is intentionally empty to receive real objects.
    for s in [-1,1]:
        for t in [-1,1]: stand(s*.631,t*.181,.164,.069,.014)
    slab((0,.153,0),(1.5,.127,.506),BARK,.067,.023,n=4)
    box((0,.978,-.217),(1.403,1.661,.059),paint('honey','grain_up',.92),.04,.011)
    for j in range(8):
        small((.168*(j-3.5),1.119,-.192),(.009,1.318,.012),paint('oak','grain_up'),.004,.003)
    for s in [-1,1]:
        box((s*.716,1.01,0),(.091,1.613,.479),paint('oak','grain_up'),.036,.016,n=4)
        box((s*.722,.984,.223),(.088,1.628,.058),paint('honey','grain_up'),.021,.009)
        for y in [.316,.719,1.569]:
            coin((s*.717,y,.251),.015,.008,BRASS,n=12)
        # Lap the trim into the side board, with the visible face outside it.
        with at((s*.7625,1.081,-.007),ry(s*pi/2)):
            box((0,0,0),(.399,1.346,.023),paint('honey','grain_up'),.041,.009,n=4)
            box((0,.001,.013),(.284,1.212,.019),paint('oak','grain_up'),.038,.006,n=4)
    for y in [.48,1.145]:
        slab((0,y-.047,0),(1.412,.087,.489),BARK,.036,.014,n=4)
        slab((0,y-.026,.006),(1.423,.052,.505),HONEY,.037,.012,n=4)
    # Pair of brass pulls and a quiet scalloped crown.
    box((0,.304,0),(1.303,.238,.395),BARK,.037,.014,n=4)
    for x in [-.329,.329]:drawer(x,.303,.195,.639,.192,MAIN)
    slab((0,1.766,0),(1.516,.085,.492),OAK,.078,.021,n=4)
    slab((0,1.832,0),(1.58,.096,.55),HONEY,.079,.024,n=5)
    small((0,1.764,.243),(.331,.073,.039),OAK,.047,.009)
    seed(0,1.764,.262,.074,BRASS)


def cushion(pos,size,cloth,cord,rot=I,soft=.437,n=32,piping=.007):
    # Hand-puffed superellipsoid. The sewn cord follows the actual surface,
    # including the rounded corners. XY is the large, upholstered face.
    x,y,z=(d*.5 for d in size)
    def signed(v):return math.copysign(abs(v)**soft,v)
    with at(pos,rot):
        blob((0,0,0),(x,y,z),cloth,n=n,steps=18,soft=soft)
        if piping>0:
            path=[]
            for i in range(n*2):
                a=TAU*i/(n*2)
                path.append((x*signed(cos(a)),y*signed(sin(a)),0))
            tube(path,piping,cord,n=6,close=True)


def chair():
    for s in [-1,1]:
        for t in [-1,1]: stand(s*.332,t*.309,.4,.061,.023)
        rod((s*.313,.182,-.303),(s*.313,.182,.303),.027,paint('bark','grain_z'),n=12)
        # Back uprights curve away from the sitting position.
        path=bezier((s*.312,.32,-.285),(s*.316,.661,-.285),(s*.342,.786,-.366),(s*.36,.98,-.342),14)
        tube(path,.041,paint('oak','grain_up'),n=14)
    rod((-.309,.174,0),(.309,.174,0),.027,BARK,n=12)
    slab((0,.362,.018),(.84,.118,.762),OAK,.131,.026,n=6)
    slab((0,.407,.016),(.795,.064,.743),HONEY,.132,.017,n=5)
    cushion((0,.465,.055),(.744,.66,.09),FABRIC,WEAVE,F,.467,32,.006)
    for i in range(5):
        x=(i-2)*.104
        tube(bezier((x,.421,-.296),(x,.695,-.287),(x*1.064,.743,-.318),(x*1.083,.925,-.328),9),.019,BARK,10)
    box((0,.946,-.324),(.837,.188,.146),OAK,.086,.023,n=6)
    box((0,.947,-.264),(.694,.134,.041),HONEY,.062,.012,n=5)
    for s in [-1,1]:
        coin((s*.319,.946,-.243),.013,.006,BRASS,n=12)
    seed(0,.944,-.242,.107,MAIN)


def sofa():
    for x in [-.842,.842]:
        for z in [-.324,.333]:stand(x,z,.195,.079,.037)
    slab((0,.165,-.007),(2.024,.135,.855),OAK,.148,.029,n=6)
    slab((0,.264,.019),(2.068,.174,.843),paint('fabric','textile',.742),.143,.041,n=6,steps=3)
    box((0,.6835,-.383),(2.077,.933,.186),paint('fabric','textile',.8),.148,.055,n=7,steps=3)
    for s in [-1,1]:
        # Piped armrests and a generous seat with clear space for two.
        cushion((s*.939,.51,.016),(.25,.525,.912),FABRIC,WEAVE,I,.47,32,.006)
        cushion((s*.416,.39,.093),(.819,.754,.16),FABRIC,WEAVE,F,.422,32,.006)
        cushion((s*.426,.792,-.296),(.856,.672,.25),WEAVE,FABRIC,rx(-.128),.491,32,.006)
        for i in [-1,1]:
            x=.426*s+.159*i
            coin((x,.796,-.171),.029,.018,FABRIC,rx(-.128),n=16)
            coin((x,.796,-.162),.012,.004,BRASS,rx(-.128),n=10)
        with at((.941*s,.491,.468),I):
            coin((0,0,0),.042,.013,paint('fabric','textile',.64),n=20)
            seed(0,0,.006,.061,WEAVE)
    # A curved runner across the back keeps the sofa finished from all sides.
    box((0,.323,-.445),(1.982,.116,.065),OAK,.049,.019,n=5)
    for s in [-1,1]:
        coin((.903*s,.323,-.477),.019,.006,BRASS,n=12)


def bed():
    for s in [-1,1]:
        for t in [-1,1]:
            stand(.7*s,1.028*t,.305,.073,.011)
        slab((s*.746,.263,.036),(.104,.185,2.125),paint('oak','grain_z'),.042,.023,n=4)
        slab((s*.728,.333,.036),(.107,.071,2.11),paint('honey','grain_z'),.039,.019,n=4)
    # Headboard is at -Z, foot of the bed at +Z.
    box((0,.771,-1.087),(1.61,1.118,.176),OAK,.167,.034,n=6,steps=3)
    box((0,.878,-1.017),(1.493,.789,.079),HONEY,.143,.023,n=6)
    box((0,.885,-.987),(1.392,.673,.074),FABRIC,.113,.029,n=6,steps=3)
    loop((0,.88,-.952),1.32,.592,.111,.009,WEAVE,n=6)
    for i in range(5):
        coin(((i-2)*.242,1.073,-.947),.025,.014,WEAVE,n=16)
    slab((0,.237,.046),(1.62,.145,2.183),BARK,.102,.023,n=5)
    box((0,.281,1.088),(1.597,.201,.174),OAK,.053,.026,n=5)
    box((0,.279,1.149),(1.408,.123,.048),HONEY,.038,.015)
    seed(0,.277,1.171,.094,BRASS)
    slab((0,.389,.061),(1.526,.194,2.134),paint('fff3d8','textile'),.125,.045,n=6,steps=3)
    # Layered quilt with a rolled hem. Its upper plane is the sitting surface.
    slab((0,.478,.324),(1.59,.164,1.622),paint('fabric','quilt'),.129,.056,n=7,steps=3)
    loop((0,.435,.324),1.583,1.613,.124,.011,WEAVE,F,n=6)
    slab((0,.538,-.398),(1.604,.094,.216),WEAVE,.084,.029,n=5)
    loop((0,.528,-.397),1.598,.216,.083,.008,FABRIC,F,n=5)
    for s in [-1,1]:
        rot=rx(-.19)@ry(.094*s)@F
        cushion((.363*s,.58,-.724),(.653,.451,.21),WEAVE,FABRIC,rot,.555,32,.007)
        coin((.672*s,.279,1.171),.015,.007,BRASS,n=12)


def rug():
    # Rounded, bound flat-weave rug. Fringe is slightly irregular hand-knotting.
    slab((0,.008,0),(2.633,.016,1.9),paint('fabric','rug'),.311,.005,n=9)
    for width,depth,r,t,c in [(2.592,1.857,.292,.008,WEAVE),(2.407,1.674,.231,.009,WEAVE)]:
        loop((0,.011,0),width,depth,r,t,c,F,n=7,k=6)
    for side in [-1,1]:
        for i in range(19):
            z=(i-9)*.069
            slab((side*1.344,.008,z),(.112,.012,.036),WEAVE,.016,.004,ry(SEED.uniform(-.133,.133)),n=2,steps=1)
            slab((side*1.329,.012,z),(.042,.013,.041),paint('weave','textile',.78),.014,.004,n=2,steps=1)


def lamp():
    # Goose-neck reading lamp with a turned base and roll-edged enamel shade.
    lathe((-.064,0,-.055),[(0,.12),(.012,.141),(.025,.15),(.044,.149),(.059,.14),(.079,.112),(.09,.073)],
          MAIN,n=36)
    cyl((-.064,.016,-.055),.146,.019,SHADE,n=36)
    torus((-.064,.061,-.055),.136,.005,BRASS,n=36)
    cyl((-.076,.093,-.077),.048,.074,SHADE,n=24)
    cyl((-.076,.125,-.077),.037,.024,BRASS,n=20)
    neck=bezier((-.076,.128,-.077),(-.119,.546,-.217),(-.048,.683,-.129),(.074,.62,-.021),24)
    tube(neck,.017,BRASS,n=10)
    cyl((-.024,.088,.052),.026,.017,INK,n=16)
    cyl((-.024,.099,.052),.019,.015,ACCENT,n=16,steps=1)
    with at((.048,.529,.014),rx(-.432)@rz(-.169)):
        # The lower shell is open. A warm bulb sits under a ceramic reflector.
        lathe((0,0,0),[(-.083,.164),(-.074,.173),(-.052,.172),(-.019,.16),
                         (.026,.139),(.061,.112),(.083,.083),(.094,.039)],
              MAIN,n=36,cap=False)
        lathe((0,0,0),[(.078,.025),(.068,.073),(.027,.115),(-.039,.151),(-.078,.163)],
              CERAMIC,n=36,cap=False)
        torus((0,-.08,0),.167,.006,BRASS,n=36)
        cyl((0,.092,0),.047,.045,SHADE,n=20)
        cyl((0,.109,0),.034,.026,BRASS,n=20)
        bulb=paint('ffe6a0','glow')
        blob((0,-.064,0),(.087,.069,.087),bulb,n=22,steps=11)
        for i in range(8):
            a=i*TAU/8
            cyl((.072*cos(a),.085,-.072*sin(a)),.009,.005,SHADE,n=8,steps=1)


def blade(start,end,bow,width,colour,twist):
    """Tapered, cupped leaf with a raised midrib and a darker underside."""
    root,tip,control=V(start),V(end),V(bow)
    side=V((tip.z-root.z,0,root.x-tip.x)).normalized()
    pts,norms,faces=[],[],[]
    curve=[]
    m=7
    for j in range(13):
        t=j/12.
        middle=(1.-t)**2*root+2*(1.-t)*t*control+t*t*tip
        tangent=(control-root)*(1-t)+(tip-control)*t
        up=side.cross(tangent).normalized()
        if up.y<0:up=-up
        w=width*max(.008,sin(pi*t)**.718)*(.846+.322*t)
        curve.append(middle+up*.0018)
        for i in range(m):
            a=i/3.-1.
            rise=(a*twist*t+.272*abs(a)**1.4+.09*sin(t*TAU*1.4)*a*a)
            pts.append(middle+side*a*w+up*rise*w)
            if i and j:
                n=j*m+i
                faces.append((n-m-1,n-m,n,n-1))
    for j in range(13):
        for i in range(m):
            dx=pts[j*m+min(i+1,m-1)]-pts[j*m+max(i-1,0)]
            dy=pts[min(j+1,12)*m+i]-pts[max(j-1,0)*m+i]
            norms.append(dx.cross(dy).normalized())
    if norms[33].y<0:
        faces=[tuple(reversed(f)) for f in faces]
        norms=[-n for n in norms]
    add(pts,norms,faces,colour)
    add(pts,[-n for n in norms],[tuple(reversed(f)) for f in faces],paint(colour,factor=.716))
    tube(curve[1:-2],.0024,paint('b2ce67','matte'),5)


def plant():
    # Glazed flowerpot and a compact indoor canopy. Each leaf cups, twists
    # and droops separately; no camera-facing cutouts are used.
    cyl((0,.021,0),.172,.042,SHADE,n=32,top=.184)
    torus((0,.037,0),.177,.009,MAIN,n=32)
    lathe((0,0,0),[(.036,.115),(.052,.134),(.223,.177),(.26,.17),(.281,.174)],
          CERAMIC,n=36)
    torus((0,.266,0),.172,.018,MAIN,n=36)
    cyl((0,.282,0),.16,.015,paint('593832','felt'),n=32)
    torus((0,.071,0),.137,.006,BRASS,n=36)
    for i in range(13):
        angle=i*TAU/13
        x,z=sin(angle),cos(angle)
        rod((x*.145,.095,z*.145),(x*.167,.217,z*.167),.008,paint('porcelain','ceramic',.91),n=7)
    for j in range(14):
        a=j*2.399+.621
        x,z=sin(a),cos(a)
        row=j//5
        y=.403+row*.133+SEED.uniform(-.027,.024)
        extent=[.313,.271,.17][row]*SEED.uniform(.945,1.02)
        root=(x*.067,y,z*.067)
        tip=(x*extent,[.37,.612,.902][row]+SEED.uniform(-.025,.06),z*extent)
        arch=(x*extent*.735,[.681,.849,.922][row],z*extent*.735)
        colour=paint(['45865c','92bf61','4a9c68','66af5a','70b964'][j%5],'matte')
        tube(bezier((x*.035,.258,z*.035),(x*.022,.336,z*.022),(x*.036,y-.026,z*.036),root,7),
             .0087,'48864a',7)
        blade(root,tip,arch,[.091,.078,.056][row],colour,SEED.uniform(-.37,.37))
    # Coral starflowers and a few polished stones in the pot.
    for j in range(11):
        a=j*TAU/11
        r=SEED.uniform(.069,.136)
        blob((r*cos(a),.293,r*sin(a)),(.026,.012,.019),SEED.choice(['986346','bb844c','604331']),
             ry(a),9,4)
    for j,(x,y,z) in enumerate([(.124,.808,.114),(-.093,.927,.071),(-.176,.711,.087)]):
        tube(bezier((0,.33,0),(x*.29,y*.66,z*.736),(x*.78,y*.823,z*.937),(x,y,z),12),.006,'64924b',7)
        with at((x,y,z),ry([.581,-.188,-.64][j])@rx(-.432)):
            for k in range(5):
                a=k*TAU/5+j*.252
                blob((.041*cos(a),.041*sin(a),0),(.037,.026,.018),ACCENT,rz(a)@ry(-.247),12,7)
            blob((0,0,.009),(.035,.035,.025),POP,n=13,steps=7)


RECIPES={
    'desk':(desk,(2.52,1.,.86)),
    'table':(table,(1.46,1.46,.72)),
    'shelf':(shelf,(1.58,.55,1.88)),
    'chair':(chair,(.84,.8,1.04)),
    'sofa':(sofa,(2.14,.96,1.15)),
    'bed':(bed,(1.62,2.35,1.33)),
    'rug':(rug,(2.8,1.9,.02)),
    'plant':(plant,(.62,.62,.97)),
    'lamp_desk':(lamp,(.44,.4,.66)),
}
