"""Tangible storage. Lid pivots at its actual brass hinge, not its centre."""
from clay import *


def case():
    # Travelling keepsake chest. The hollow interior, liner and inner lid are
    # physically present even when the chest is shut.
    for s in [-1,1]:
        for t in [-1,1]:
            slab((s*.405,.048,t*.186),(.144,.096,.127),BARK,.03,.01)
    slab((0,.109,0),(1.051,.104,.54),BARK,.051,.019,n=4)
    slab((0,.136,0),(.984,.04,.49),paint('weave','felt'),.048,.009)
    for s in [-1,1]:
        # Front, rear and end walls.
        box((0,.303,s*.239),(1.018,.362,.066),OAK,.041,.013,n=4)
        box((0,.319,s*.214),(.92,.292,.026),paint('fabric','textile'),.014,.006)
        for i in range(2):
            small((0,.228+i*.101,s*.272),(.98,.009,.003),BARK,.003,.001)
        box((.479*s,.305,0),(.449,.356,.063),paint('oak','grain_z'),.032,.012,ry(s*pi/2),n=4)
        box((.452*s,.314,0),(.429,.31,.029),paint('fabric','textile'),.014,.006,ry(s*pi/2))
        # The lip, binding straps, and brass corner rivets.
        slab((0,.461,s*.243),(1.039,.049,.073),HONEY,.026,.008,n=3)
        slab((.484*s,.461,0),(.072,.049,.47),paint('honey','grain_z'),.022,.008,n=3)
        for t in [-1,1]:
            box((s*.345,.293,t*.269),(.093,.391,.028),SHADE,.016,.006)
            small((s*.345,.307,t*.279),(.066,.361,.014),MAIN,.009,.003)
            for y in [.161,.419]:
                coin((s*.345,y,t*.284),.014,.006,BRASS,n=12)
        # Suspended side grips.
        with at((s*.504,.314,0),ry(s*pi/2)):
            for x in [-.104,.104]:
                coin((x,0,.009),.036,.024,BRASS,n=18)
                coin((x,0,.023),.013,.011,BARK,n=14)
            grip=bezier((-.104,0,.025),(-.134,-.111,.048),(.134,-.111,.048),(.104,0,.025),18)
            tube(grip,.014,BRASS)
            rod((-.067,-.08,.042),(.067,-.08,.042),.019,SHADE,n=12,bevel=.004)
    # Latch bottom and the fixed part of the hinge.
    box((0,.396,.279),(.17,.15,.042),BRASS,.036,.009,n=4)
    box((0,.386,.299),(.128,.103,.009),paint('a35c39','metal'),.024,.004,n=4)
    coin((0,.399,.303),.023,.006,INK,n=18)
    badge((0,.37,.304),[(-.017,-.013),(.017,-.013),(.009,.026),(-.009,.026)],.004,INK)
    for x in [-.326,.326]:
        small((x,.45,-.277),(.193,.075,.024),BRASS,.014,.006)
        rod((x-.101,.49,-.283),(x+.101,.49,-.283),.026,BRASS,n=14,bevel=.004)
    part('Lid',(0,.49,-.283))
    # Rounded oak lid with the end grain visible and a recessed inlaid panel.
    box((0,.589,0),(.554,.196,1.052),OAK,.075,.019,RIGHT,n=6,steps=3)
    for s in [-1,1]:
        with at((s*.52,.584,0),ry(s*pi/2)):
            box((0,0,.003),(.462,.128,.019),HONEY,.047,.007,n=4)
            small((0,0,.011),(.389,.069,.005),OAK,.031,.002)
        # Leather straps follow the curve of the whole lid.
        box((.345*s,.593,0),(.579,.21,.103),SHADE,.083,.008,RIGHT,n=6)
        box((.345*s,.593,0),(.584,.214,.067),MAIN,.084,.008,RIGHT,n=6)
        for t in [-1,1]:
            coin((s*.345,.54,t*.292),.014,.005,BRASS,n=12)
            cyl((s*.345,.698,t*.154),.016,.005,BRASS,n=12,steps=1)
        small((.326*s,.532,-.277),(.161,.089,.029),BRASS,.016,.006)
    slab((0,.494,0),(.887,.026,.402),BARK,.026,.007,n=4)
    slab((0,.484,0),(.84,.016,.359),paint('weave','textile'),.026,.006)
    slab((0,.476,0),(.324,.008,.159),paint('fabric','felt'),.042,.003)
    seed(0,.472,0,.126,BRASS,rx(pi/2))
    small((0,.522,.278),(.118,.136,.043),BRASS,.019,.007)
    rod((-.097,.53,.289),(.097,.53,.289),.018,paint('b06a39','brass'),n=14,bevel=.004)
    coin((0,.546,.297),.044,.017,BRASS,n=22)
    seed(0,.548,.306,.065,SHADE)
    slab((0,.687,0),(.295,.006,.149),BARK,.063,.002,n=5)
    seed(0,.692,0,.121,BRASS,F)
    part('Craft')


def squircle(a,soft=.777):
    def power(v):return math.copysign(abs(v)**soft,v)
    return power(cos(a)),power(-sin(a))


def vessel(profile,c,n=48):
    """Sweep a closed profile around a softly squared oval."""
    pts,faces,norms=[],[],[]
    for j,(y,w,d) in enumerate(profile):
        for i in range(n):
            x,z=squircle(TAU*i/n)
            pts.append(V((x*w,y,z*d)))
            if j:
                t=(j-1)*n+i
                u=(j-1)*n+(i+1)%n
                faces.append((t,u,u+n,t+n))
    for j in range(len(profile)):
        for i in range(n):
            tangent=pts[j*n+(i+1)%n]-pts[j*n+(i-1)%n]
            side=pts[min(j+1,len(profile)-1)*n+i]-pts[max(j-1,0)*n+i]
            norms.append(tangent.cross(side).normalized())
    add(pts,norms,faces,c)


def basket():
    # Oval market hamper with a real interior. The crossing strands alternate
    # in front of one another, then disappear beneath the turned fabric cuff.
    vessel([(.0,.001,.001),(.0,.285,.251),(.01,.306,.276),(.04,.327,.292),
            (.498,.389,.348),(.518,.369,.328),(.059,.301,.267),(.052,.001,.001)],BARK)
    cane=['c57e43','df9a54','e4a455','e7ae63','ecb469','d99451']
    def radius(y):return .323+y*.147
    for j in range(9):
        y=.049+j*.052
        path=[]
        for i in range(64):
            a=TAU*i/64
            x,z=squircle(a)
            w=radius(y)+.004+.009*cos(16*a+pi*j)
            path.append((x*w,y,z*(w-.039)))
        tube(path,.027,paint(cane[(2*j+j//2)%len(cane)],'wood'),7,True)
    for i in range(32):
        x,z=squircle(TAU*i/32)
        path=[]
        for j in range(17):
            y=.022+j*.026
            w=radius(y)+.016+.023*sin((j*.5+i+1.)*pi)-clamp((y-.401)*22.)*.021
            path.append((x*w,y,z*(w-.039)))
        tube(path,.014,paint(cane[(i*5)%6],'grain_up'),6)
    vessel([(.059,.001,.001),(.062,.255,.221),(.081,.279,.241),(.488,.349,.309),
            (.544,.364,.324),(.581,.379,.339),(.593,.401,.361),
            (.589,.422,.382),(.576,.438,.398),(.55,.44,.4),
            (.447,.429,.389),(.428,.426,.386),(.421,.418,.378)][::-1],WEAVE)
    for y,r in [(.442,.427),(.551,.44)]:
        path=[]
        for i in range(56):
            x,z=squircle(TAU*i/56)
            path.append((x*r,y,z*(r-.04)))
        tube(path,.008,paint('fabric','textile'),6,True)
    for i in range(32):
        a=TAU*i/32
        x,z=squircle(a)
        with at((x*.437,.494,z*.397),ry(atan2(x,z))):
            small((0,0,0),(.021,.042,.007),paint('fabric','textile'),.007,.002,rz(.456))
    # Leather handles, riveted to opposite ends of the rim.
    for s in [-1,1]:
        x=s*.401
        path=bezier((x,.528,-.148),(x,.914,-.195),(x,.914,.195),(x,.528,.148),24)
        tube(path,.023,BARK,n=10)
        for t in [-1,1]:
            with at((x,.518,t*.148),ry(s*pi/2)):
                small((0,0,.004),(.089,.126,.048),OAK,.028,.009)
                coin((0,0,.031),.018,.012,BRASS,n=14)
    # A stitched patch on the front.
    box((0,.499,.394),(.211,.111,.021),MAIN,.032,.006,n=4)
    seed(0,.5,.405,.079,SHELL)


RECIPES = {
    'case':(case,(1.12,.62,.70)),
    'basket':(basket,(.88,.8,.84)),
}
