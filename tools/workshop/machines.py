"""An articulated post office, a photo printer and a four-bay music server."""
from details import *


def feet(x0,x1,z0,z1):
    for x in [x0,x1]:
        for z in [z0,z1]:
            cyl((x,.026,z),.048,.052,INK,n=16)
            cyl((x,.037,z),.052,.017,BRASS,n=16)


def display(x,y,z,w,h):
    # Small reveal in front of the two-piece recessed screen surround.
    box((x,y,z-.024),(w+.064,h+.063,.036),INK,.031,.009,n=5)
    box((x,y,z-.007),(w+.027,h+.027,.011),BLACK,.014,.003,n=4)


def power(x,y,z,r=.036):
    coin((x,y,z-.005),r*1.28,.022,INK,n=22,steps=2)
    coin((x,y,z+.006),r*1.04,.013,BRASS,n=22,steps=2)
    part("Indicator",(x,y,z+.014))
    blob((x,y,z+.014),(r*.763,r*.763,.011),GLOW,n=18,steps=7)
    part("Craft")


def tray(x,y,z,w,d):
    slab((x,y-.032,z),(w+.128,.034,d),SHADE,.031,.01,n=5)
    slab((x,y-.013,z),(w+.078,.017,d-.023),paint('516271','metal'),.021,.005,n=4)
    for s in [-1,1]:
        slab((x+s*(w*.5+.024),y-.004,z),(.039,.054,d-.031),MAIN,.019,.009,n=3)
        slab((x+s*(w*.5+.024),y+.022,z),(.011,.004,d*.68),BRASS,.005,.001,n=3,steps=1)
    small((x,y-.005,z+d*.5-.012),(w+.033,.047,.024),SHELL,.011,.006)
    small((x,y+.013,z+d*.5-.01),(.111,.022,.025),TRIM,.01,.004)


def envelope(w,h,c,mark,stitch=False):
    # Form a paper envelope in the XY plane, centered on the paper pivot.
    box((0,0,0),(w,h,.007),c,.009,.002,n=3,steps=1)
    a=w*.485;b=h*.47
    badge((0,0,.004),[(-a,b),(-a,b*.86),(0,-.029),(a,b*.86),(a,b)],.001,MANILA)
    badge((0,.007,.005),[(-a,b-.008),(-a,b*.86-.007),(0,-.021),(a,b*.86-.007),(a,b-.008)],.0013,CREAM)
    coin((0,-.014,.006),.026,.003,mark,n=16)
    coin((0,-.014,.008),.016,.002,BRASS,n=14)
    if stitch:
        for i in range(12):
            print_bar((i-5.5)*w*.074,h*.413,.0064,.008,.019,mark if i%2==0 else SHADE,rz(-.59))


def rear(x,y,z,w):
    with at((x,y,z),ry(pi)):
        box((0,0,0),(w,.188,.024),SHADE,.023,.007,n=4)
        for j in range(5):
            small((-w*.146,-.053+j*.026,.013),(w*.59,.013,.006),INK,.005,.002)
        for i in [0,1]:
            small((w*.312,i*.059-.032,.013),(w*.2,.043,.009),INK,.006,.003)
            small((w*.312,i*.059-.033,.017),(w*.143,.016,.004),BRASS if i else SLATE,.004,.001)
        for s in [-1,1]:
            for t in [-1,1]:screw((s*(w*.5-.023),t*.068,.013),.007)


def sorter():
    # A small mail press. Split the fascia around an actual aperture in
    # the roller bay so the outgoing envelope clears the machine.
    feet(-.385,.342,-.281,.288)
    slab((-.02,.07,0),(1.,.078,.76),OAK,.068,.018,n=6)
    slab((-.018,.094,0),(.974,.027,.737),HONEY,.056,.009,n=5)
    box((-.044,.277,-.206),(.912,.422,.289),MAIN,.048,.028,n=5)
    box((-.044,.352,-.119),(.918,.273,.471),MAIN,.056,.031,n=6)
    for x,w in [(-.439,.127),(.285,.258)]:
        box((x,.169,-.042),(w,.171,.311),MAIN,.033,.019,n=4)
    small((-.096,.167,-.018),(.584,.154,.119),INK,.018,.006)
    tray(-.096,.151,.193,.431,.355)
    cyl((-.096,.2,.078),.032,.568,SLATE,rz(pi*.5),n=18)
    for x in [-.306,-.161,-.029,.114]:
        cyl((x,.2,.078),.036,.055,BRASS,rz(pi*.5),n=16)
    # Label strip and letter insignia on the left. The LCD sits on the right.
    box((-.248,.358,.113),(.412,.145,.018),SHADE,.036,.007,n=4)
    box((-.248,.358,.121),(.398,.131,.012),SHELL,.029,.004,n=5)
    with at((-.352,.359,.13),rz(.116)):
        small((0,0,0),(.118,.081,.005),RED,.009,.002)
        for sign in [-1,1]:
            rod((sign*.053,.033,.003),(0,-.009,.003),.005,PAPER,n=8)
    label((-.171,.369,.128),"POST",.042,SHADE,.188,weight=.015)
    print_bar(-.171,.326,.128,.173,.006,GILT)
    display(.184,.37,.1345,.267,.129)
    power(.279,.201,.118)
    for j in range(4):
        small((.346,.172+j*.019,.117),(.051,.009,.006),SHADE,.004,.001)
    for s in [-1,1]:
        screw((-.046+s*.41,.254,.115),.011)
    # Enamel top, brass edge trim, dark paper slot and a brass hopper.
    slab((-.043,.475,-.119),(.92,.038,.475),SHADE,.056,.011,n=5)
    slab((-.043,.498,-.119),(.91,.039,.466),MAIN,.052,.014,n=6)
    slab((-.094,.522,-.148),(.692,.024,.266),INK,.039,.007,n=5)
    slab((-.094,.536,-.161),(.645,.019,.198),BARK,.026,.006,n=4)
    for s in [-1,1]:
        box((-.094+s*.316,.559,-.145),(.039,.098,.252),BRASS,.015,.009,n=3)
        box((-.094+s*.316,.576,-.145),(.024,.091,.244),HONEY,.009,.006,n=3)
    for i,(angle,tint) in enumerate([(.165,paint('ffc571','felt')),(-.135,paint('df905e','felt'))]):
        with at((-.119+.047*i,.622-.013*i,-.227+.047*i),rz(angle)):
            box((0,0,0),(.488,.177,.013),tint,.009,.002,n=3)
            print_bar(-.142,.051,.007,.111,.015,BARK)
            print_bar(-.168,.024,.007,.055,.005,BARK)
    # The uppermost letter slides into the feed when the handle is pulled.
    part('Input',(-.094,.625,-.105))
    with at((-.094,.625,-.105)):
        envelope(.469,.25,PAPER,ACCENT,True)
    part('Craft')
    rod((-.4,.546,-.031),(.207,.546,-.031),.019,BRASS,n=14)
    for i in [-.312,-.208,.017,.117]:
        cyl((i,.546,-.031),.025,.052,INK,rz(pi/2),n=12)
    # A round date-stamp button, with a machined knurl.
    cyl((.309,.521,-.155),.075,.029,SHADE,n=24)
    cyl((.309,.542,-.155),.058,.024,BRASS,n=22)
    cyl((.309,.567,-.155),.048,.043,RED,bevel=.009,n=24)
    seed(.309,.588,-.155,.053,PAPER,F)
    # Genuine spoked side wheel and a wooden handle on its own crank.
    hub=V((.443,.244,.038))
    rod((.386,.244,.038),(.492,.244,.038),.043,INK,n=16)
    part("Wheel",hub)
    with at(hub,RIGHT):
        ring((0,0,0),.089,.116,.035,BRASS,n=36,b=.004)
        for i in range(7):
            a=i*TAU/7
            rod((cos(a)*.021,sin(a)*.021,0),(cos(a)*.101,sin(a)*.101,0),.009,OAK,n=8)
            coin((cos(a)*.101,sin(a)*.101,.017),.007,.006,SILVER,n=9)
        coin((0,0,.008),.049,.028,GILT,n=18)
    handle=V((.479,.244,.038))
    part("Lever",handle)
    with at(handle):
        rod((0,0,0),(0,.221,-.062),.017,BRASS,n=12)
        ring((0,0,0),.014,.039,.028,ACCENT,RIGHT,n=21)
        screw((.018,0,0),.014,RIGHT)
        blob((0,.228,-.063),(.041,.059,.041),OAK,rx(-.266),n=18,steps=10)
        cyl((0,.191,-.053),.036,.013,BRASS,rx(-.266),n=18)
    part("Paper",(-.096,.151,.126))
    with at((-.096,.151,.126),F):envelope(.431,.185,CREAM,RED)
    part("Craft")
    rear(-.044,.271,-.352,.649)



def rainbow(x,col):
    # A continuous enamel stripe follows the curved front lip of the lid.
    profile=[(.5383,.000,1.,0.),(.5383,.1235,1.,0.)]
    for j in range(1,6):
        a=j*pi*.1
        profile.append((.519+.0193*cos(a),.1235+.0193*sin(a),cos(a),sin(a)))
    profile.append((.498,.1428,0.,1.))
    vertices=[];normals=[];faces=[]
    for i,(y,z,ny,nz) in enumerate(profile):
        vertices.extend([(x-.008995,y,z),(x+.008995,y,z)])
        normals.extend([(0,ny,nz)]*2)
        if i:
            a=(i-1)*2
            faces.append((a,a+2,a+3,a+1))
    add(vertices,normals,faces,col)


def plotter():
    # Wide-format instant photo printer. A dark rubber feed slot is cut
    # beneath the fascia and kept separate from the moving photo.
    feet(-.423,.423,-.311,.316)
    slab((0,.071,0),(1.08,.084,.83),SHADE,.077,.021,n=6)
    slab((0,.108,0),(1.056,.022,.806),MAIN,.073,.008,n=5)
    box((0,.264,-.224),(1.044,.425,.352),SHELL,.069,.033,n=6)
    box((0,.354,-.128),(1.052,.265,.55),SHELL,.059,.028,n=6)
    for x,w in [(-.452,.143),(.364,.315)]:
        box((x,.189,-.073),(w,.173,.435),SHELL,.036,.018,n=4)
    # Actual print slot and bearing rollers.
    box((-.089,.18,.015),(.596,.146,.154),SLATE,.022,.009,n=4)
    tray(-.089,.152,.223,.427,.368)
    part("Roller",(-.089,.195,.116))
    cyl((-.089,.195,.116),.033,.597,BLACK,rz(pi*.5),n=20)
    for x in [-.29,-.16,-.023,.113]:
        cyl((x,.195,.116),.037,.068,INK,rz(pi*.5),n=16)
        for s in [1,-1]:
            cyl((x+s*.031,.195,.116),.0378,.007,BRASS,rz(pi*.5),n=16)
    part("Craft")
    # A replaceable four-colour set with individual translucent-looking
    # enamel wells, tiny fill marks and raised calibration strips.
    box((-.218,.351,.144),(.476,.177,.025),paint('c69a72','rubber'),.023,.009,n=5)
    box((-.218,.351,.153),(.458,.161,.016),BLACK,.02,.006,n=4)
    for i,col in enumerate(["3bc5dd","f46588","ffce48","575066"]):
        x=-.382+i*.109
        box((x,.352,.163),(.091,.134,.017),INK,.016,.004,n=4)
        box((x,.354,.174),(.079,.117,.016),paint(col,"enamel"),.014,.006,n=3)
        small((x-.021,.374,.182),(.007,.061,.003),paint(col,"plastic",1.39),.003,.001)
        for j in range(4):
            print_bar(x+.026,.354+j*.013,.183,.016 if j==2 else .01,.003,PAPER)
        label((x,.326,.183),"CMYK"[i],.024,INK if i<3 else WHITE,.042,weight=.011)
    display(.204,.351,.170,.235,.1321875)
    power(.426,.353,.148,.039)
    for x in [-.452,.43]:
        for i in range(4):small((x,.168+i*.018,.145),(.071,.009,.006),paint('ad795d','rubber'),.004,.001)
    # Top clamshell, a rainbow stock marker and recessed paper supports.
    slab((0,.472,-.128),(1.05,.045,.552),MAIN,.058,.014,n=5)
    slab((0,.511,-.129),(1.03,.052,.541),SHELL,.056,.018,n=6)
    for i,c in enumerate([SHADE,MAIN,BRIGHT,ACCENT]):
        rainbow(-.146+i*.018,c)
    slab((-.084,.537,-.208),(.724,.027,.183),SHADE,.042,.009,n=5)
    slab((-.084,.546,-.208),(.686,.021,.139),INK,.033,.009,n=4)
    box((-.086,.619,-.265),(.63,.15,.016),MAIN,.021,.006,n=4)
    for s in [-1,1]:
        box((-.084+s*.314,.578,-.201),(.043,.093,.144),MAIN,.017,.007,n=4)
        small((-.084+s*.314,.588,-.129),(.034,.018,.006),BRASS,.005,.001)
    # The paper is the only thing sliding down between the guides.
    part("Input",(-.084,.593,-.196))
    with at((-.084,.593,-.196)):
        box((0,0,0),(.563,.254,.012),CREAM,.011,.003,n=3)
        for sign in [1,-1]:
            print_bar(sign*.244,.093,.0065,.037,.004,SLATE)
            print_bar(sign*.26,.076,.0065,.004,.034,SLATE)
        for i,c in enumerate(["3bc5dd","f46588","ffce48","575066"]):
            print_bar((i-1.5)*.034,.092,.007,.029,.017,c)
    part("Craft")
    # Delivery buttons sit in a shallow alcove above the power switch.
    slab((.365,.539,-.14),(.199,.01,.344),MANILA,.031,.003,n=4)
    for i,c in enumerate([MAIN,ACCENT,POP]):
        slab((.366,.552,-.04-i*.092),(.112,.026,.063),c,.02,.008,n=4)
        print_bar(.366,.566,-.04-i*.092,.047,.008,INK if i else WHITE,F)
    seed(.358,.538,.07,.071,BRASS,F)
    rear(-.031,.266,-.396,.716)
    part("Paper",(-.089,.152,.169))
    # Workshop.set_print supplies a correctly cropped physical face.
    with at((-.089,.152,.169)):
        slab((0,0,0),(.427,.006,.27),CREAM,.008,.002,n=4)
        slab((0,-.002,0),(.423,.003,.267),MANILA,.006,.001,n=3)
        for i,c in enumerate([MAIN,POP,ACCENT]):
            print_bar(.148+i*.012,.0033,.118,.008,.007,c,F)
    part("Craft")


def nas():
    # A compact four-bay cabinet. Oak cheeks and a pointer meter recall the
    # family hi-fi, while each disk has its own visible number and release.
    feet(-.306,.306,-.219,.225)
    box((0,.319,.0025),(.782,.57,.574),OAK,.065,.032,n=6)
    box((0,.325,.258),(.744,.53,.078),BARK,.051,.018,n=6)
    box((0,.326,.276),(.72,.509,.049),MAIN,.049,.017,n=6)
    # Coated steel ventilation channels in the timber top and sides.
    for i in range(11):
        slab((-.24+i*.048,.603,-.09),(.022,.005,.261),BARK,.01,.002,n=3,steps=1)
        slab((-.24+i*.048,.605,-.09),(.012,.002,.24),INK,.005,.0006,n=2,steps=1)
    seed(.272,.6048,.157,.083,BRASS,F)
    for side in [-1,1]:
        with at((side*.390,.321,-.026),ry(side*pi/2)):
            for i in range(7):
                small((-.161+i*.054,0,0),(.024,.259,.007),BARK,.011,.003)
                small((-.161+i*.054,0,.0035),(.013,.231,.003),SLATE,.006,.001)
    # Warm analogue needle housing. Its dynamic movement indicates a job,
    # not a fabricated disk level. Calibration strokes have no numeric scale.
    box((-.181,.474,.301),(.263,.137,.018),INK,.021,.007,n=5)
    box((-.181,.476,.308),(.244,.118,.01),paint("fbe3a1","plastic"),.014,.004,n=4)
    for i in range(11):
        a=-.967+i*.1934
        r=.101
        print_bar(-.181+sin(a)*r,.427+cos(a)*r,.3135,.004,.017 if i%2==0 else .009,RED if i>7 else SHADE,rz(-a))
    part("Needle",(-.181,.427,.315))
    with at((-.181,.427,.315),rz(.434)):
        rod((0,0,0),(0,.086,0),.0037,RED,n=7)
        coin((0,0,.001),.012,.004,BRASS,n=13)
    part("Craft")
    display(.128,.476,.318,.274,.113)
    power(.315,.477,.291,.023)
    # Cast surrounds and independent pull tabs are recessed in the front.
    box((0,.235,.303),(.642,.289,.015),INK,.022,.005,n=5)
    for i in range(4):
        x=(i-1.5)*.154
        box((x,.235,.306),(.143,.264,.013),SHADE,.018,.004,n=4)
        box((x,.24,.31),(.131,.239,.009),SHELL,.014,.003,n=3)
        for j in range(4):
            small((x,.309-j*.022,.314),(.079,.012,.004),INK,.005,.001)
        small((x,.166,.314),(.093,.067,.005),BLACK,.012,.002)
        small((x,.163,.317),(.079,.026,.006),BRASS,.009,.002)
        label((x-.034,.219,.315),str(i+1),.022,SHADE,.03,weight=.016)
        small((x+.019,.219,.315),(.033,.014,.005),[MAIN,ACCENT,BRIGHT,TEAL][i],.006,.001)
    for s in [-1,1]:
        for t in [-1,1]:
            if s==1 and t==1:continue
            screw((s*.332,.31+t*.177,.299),.008)
    # Rear exhaust with a rotor below a grille and a real rim, accompanied
    # by two LAN connectors, barrel socket and USB pair.
    with at((0,.325,-.283),ry(pi)):
        box((0,0,0),(.708,.486,.018),SHADE,.049,.007,n=5)
        coin((-.111,0,.011),.194,.015,INK,n=32)
        ring((-.111,0,.016),.172,.195,.017,BLACK,n=32,b=.005)
        for j in range(9):
            y=(j-4)*.034
            x=sqrt(.174*.174-y*y)
            small((-.111,y,.033),(2*x,.009,.008),BLACK,.004,.002)
        for j in range(2):
            for k in range(2):
                x=.152+j*.104;y=.067+k*.081
                small((x,y,.009),(.092,.068,.016),BRASS if k else SILVER,.008,.003)
                small((x,y,.017),(.07,.044,.005),SLATE,.005,.001)
                for p in range(4):small((x-.022+p*.015,y+.012,.02),(.006,.012,.002),BRASS,.002,.0005)
        coin((.165,-.103,.012),.051,.014,BLACK,n=16)
        coin((.165,-.103,.021),.031,.007,INK,n=14)
        coin((.165,-.103,.025),.012,.004,BRASS,n=12)
        for j in [0,1]:
            small((.26,-.064-j*.059,.015),(.064,.031,.013),INK,.006,.003)
            small((.26,-.062-j*.059,.021),(.044,.011,.004),MAIN,.003,.001)
    part("Fan",(.111,.325,-.306))
    with at((.111,.325,-.306),ry(pi)):
        for j in range(5):
            a=j*TAU/5
            blob((.095*cos(a),.095*sin(a),0),(.068,.041,.006),paint("537678","metal"),rz(a+.346),n=12,steps=5)
        coin((0,0,.001),.039,.013,BRASS,n=16)
    part("Craft")
