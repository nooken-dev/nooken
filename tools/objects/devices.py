"""Switchboard range: monitor, keyboard and living-room media."""
from clay import *


def feet(xs,zs,rad,h,top=None,col=INK):
    for x in xs:
        for z in zs:cyl((x,h*.5,z),rad,h,col,n=12,top=top)


def computer():
    # A rounded CRT-inspired LCD monitor. The ribbon and grille curve around
    # the back so the machine looks finished from the front or behind a desk.
    x=-.127
    slab((x,.029,.047),(.481,.058,.426),SHADE,.118,.012,n=6)
    slab((x,.053,.052),(.465,.042,.404),MAIN,.119,.014,n=6,taper=.964)
    slab((x,.075,.117),(.175,.006,.081),paint('shade','plastic',.66),.036,.002,n=4)
    seed(x,.079,.117,.047,BRASS,F)
    slab((x,.213,-.061),(.159,.30,.105),TRIM,.032,.012)
    slab((x,.21,-.064),(.13,.27,.132),SHELL,.035,.015)
    slab((x,.083,-.058),(.211,.045,.17),BRASS,.071,.009)
    cyl((x,.365,-.084),.058,.332,SHADE,rz(pi/2),n=20)
    # Back panel and cable gland.
    box((x,.555,-.065),(.703,.477,.125),MAIN,.087,.041,n=6,steps=3)
    box((x,.561,-.129),(.409,.32,.022),SHADE,.081,.009,n=4)
    box((x,.561,-.141),(.384,.301,.021),MAIN,.067,.009,n=4)
    seed(x,.57,-.153,.126,BRASS,ry(pi))
    for side in [-1,1]:
        for i in range(5):
            small((x+side*.253,.494+i*.032,-.128),(.053,.012,.009),SHADE,.005,.002)
    # Main shell, thick moulded face, and inset glass.
    box((x,.556,.001),(.766,.548,.099),SHELL,.073,.021,n=7,steps=3)
    box((x,.557,.037),(.757,.537,.047),MAIN,.065,.016,n=6,steps=3)
    box((x,.574,.062),(.717,.463,.024),INK,.041,.009,n=6)
    box((x,.574,.074),(.692,.438,.009),paint('2b4454','plastic'),.025,.003,n=6)
    seed(x,.318,.061,.038,BRASS)
    coin((x+.316,.32,.063),.012,.009,SEA,n=16)
    for i in range(6):
        coin((x-.322+.018*i,.32,.063),.004,.004,SHADE,bevel=0,n=7)
    # Tower with a separate power button, SD slot, ports and a metal grille.
    tx=.39
    feet([tx-.07,tx+.07],[-.182,.151],.027,.046)
    box((tx,.307,-.016),(.238,.54,.47),SHELL,.054,.025,n=5,steps=3)
    box((tx,.31,-.047),(.24,.543,.338),MAIN,.057,.012,n=5)
    box((tx,.308,.216),(.23,.52,.035),SHADE,.044,.011,n=6)
    box((tx,.31,.227),(.215,.507,.029),SHELL,.044,.012,n=6)
    for i in range(7):
        small((tx,.118+i*.019,.241),(.144,.009,.007),INK,.004,.0015)
    small((tx,.28,.241),(.157,.024,.009),SHADE,.01,.003)
    small((tx,.28,.246),(.119,.007,.003),INK,.003,.001)
    for i in range(2):
        small((tx+(i-.5)*.078,.327,.242),(.058,.024,.009),INK,.005,.0015)
        small((tx+(i-.5)*.078,.33,.247),(.041,.006,.003),ACCENT,.002,.0006)
    coin((tx,.441,.244),.068,.008,MAIN,n=32)
    coin((tx,.441,.249),.056,.008,BRASS,n=32)
    coin((tx,.441,.253),.043,.004,SHELL,n=28)
    seed(tx,.44,.256,.053,MAIN)
    coin((tx,.526,.243),.008,.006,SEA,n=12)
    small((tx,.369,-.252),(.143,.221,.012),SHADE,.018,.002)
    for i in range(5):small((tx,.305+i*.032,-.258),(.087,.012,.004),INK)
    # A tucked power cable loops from the back to the tower.
    tube(bezier((x,.421,-.145),(x,.026,-.243),(.268,.039,-.217),(.313,.292,-.232)),.011,INK)

def keyboard():
    # 67 individually sculpted caps. Wide keys, right-hand arrows, a knurled
    # encoder and a full-width contrasting space bar use the same colour slots.
    slab((0,.020,0),(.84,.04,.29),SHADE,.032,.009,n=5)
    slab((0,.034,0),(.839,.023,.287),MAIN,.031,.008,n=5)
    slab((0,.044,.002),(.812,.012,.266),INK,.022,.004,n=4)
    rows=[
        [('Esc',1.12,2)]+[(c,1,0) for c in '1234567890-=']+[('Back',1.85,1),('Dial',1.03,3)],
        [('Tab',1.52,1)]+[(c,1,0) for c in 'QWERTYUIOP[]']+[('/',1.48,0),('Pg',1,1)],
        [('Caps',1.76,1)]+[(c,1,0) for c in "ASDFGHJKL;'"]+[('Enter',2.24,2),('End',1,1)],
        [('Shift',2.28,1)]+[(c,1,0) for c in 'ZXCVBNM,./']+[('Shift',1.72,1),('up',1,2),('Del',1,1)],
        [('Ctrl',1.24,1),('sun',1.24,2),('Alt',1.24,1),('seed',6.28,0),('Alt',1,1),('Fn',1,1),('Ctrl',1,1),('lt',1,2),('dn',1,2),('rt',1,2)],
    ]
    gap=.04995
    for j,row in enumerate(rows):
        left=-gap*sum(units for _,units,_ in row)*.5
        z=(j-2)*.0501+.001
        for glyph,units,k in row:
            w=gap*units
            x=left+w*.5
            left+=w
            if glyph=='Dial':
                cyl((x,.064,z),.022,.038,BRASS,n=24,steps=1)
                cyl((x,.083,z),.017,.004,paint('key3','plastic'),n=20,steps=1)
                small((x+.003,.0844,z-.009),(.003,.001,.01),'legend3',.0005,.0002,ry(-.31))
                continue
            role=['key1','key2','key3'][k]
            ink=['legend1','legend2','legend3'][k]
            tall=.026+(4-j)*.00175
            slab((x,.05+tall*.5,z),(w-.0038,tall,.0466),paint(role,'plastic'),.008,.00265,
                n=2,steps=1,taper=.84 if units<1.9 else .957 if units<4 else .99)
            y=.05+tall+.00045
            if glyph in ['up','lt','rt','dn']:
                r=ry({'up':0,'lt':pi/2,'rt':-pi/2,'dn':pi}[glyph])
                with at((x,y,z),r):
                    for s in [-1,1]:
                        rod((0,0,-.005),(.007*s,0,.0035),.00148,ink,n=5)
            elif glyph=='seed':
                seed(x,y+.0004,z,.018,ink,F)
                for s in [-1,1]:
                    small((x+s*.031,y,z),(.024,.0007,.0017),ink,.00032,.0002)
            elif glyph=='sun': 
                torus((x,y,z),.006,.00135,ink,I,12,4)
            else:
                height = {'-':.002, '=':.0076, '.':.0039, ',':.0065, "'":.0054}.get(glyph)
                label((x,y,z),glyph,height or (.0146 if len(glyph)==1 else .0096),ink,w*.705,F,.008)
            if glyph in ['J','F']:
                small((x,y,z+.013),(.014,.00165,.00279),paint(role,'plastic',.69),.0004,.00024)
    seed(.374,.023,.143,.025,BRASS)
    for i,c in enumerate([SEA,GLOW,'f48c66']):
        small((-.366+i*.021,.024,.144),(.012,.004,.0014),c,.0015,.0005)

def dial(x,y,z,r,c=BRASS):
    coin((x,y,z),r*1.15,r*.274,INK,n=28)
    coin((x,y,z+.18*r),r,r*.38,c,n=28,steps=2)
    coin((x,y,z+.389*r),r*.744,r*.068,SHELL,n=24)
    small((x+r*.167,y+r*.411,z+.428*r),(r*.125,r*.485,r*.061),SHADE,r*.05,r*.019,rz(-.35))

def tv():
    # Media console on slightly splayed feet with an integrated tape slot.
    for s in [-1,1]:
        for t in [-1,1]:
            x,z=.716*s,.205*t
            rod((x,.013,z),(x-s*.061,.252,z*.86),.045,BARK,.067,16,.008)
            cyl((x,.014,z),.046,.028,BRASS,n=16,steps=1)
    slab((0,.178,-.025),(1.61,.114,.525),BARK,.093,.022,n=5)
    box((0,.754,-.012),(1.86,1.112,.61),OAK,.131,.048,n=7,steps=3)
    box((0,.759,.265),(1.82,1.069,.087),HONEY,.113,.023,n=7)
    # Vented back panel.
    box((0,.758,-.315),(1.62,.936,.035),BARK,.071,.013,n=4)
    for side in [-1,1]:
        for i in range(11):
            small((side*.495,.486+.054*i,-.332),(.38,.021,.006),INK,.009,.003)
    label((0,.762,-.333),"PUFFIN",.068,HONEY,.365,ry(pi))
    # Main display. A layered rim leaves a real visible border around live video.
    box((-.151,.797,.29),(1.486,.886,.052),INK,.074,.014,n=7)
    box((-.151,.797,.311),(1.446,.844,.027),SHELL,.053,.009,n=6)
    box((-.151,.797,.323),(1.413,.807,.017),SLATE,.042,.007,n=6)
    # Right side controls and textured fabric grille.
    box((.74,.791,.3),(.262,.882,.028),BARK,.064,.014,n=4)
    box((.74,.791,.311),(.24,.858,.016),paint('6a5445','textile'),.052,.008,n=4)
    for i in range(7):
        small((.74,.436+.043*i,.325),(.175,.017,.015),OAK,.008,.004)
    for y in [.849,1.071]:
        dial(.74,y,.302,.071)
        for i in range(11):
            a=i*pi*.148-.72
            coin((.74+.096*cos(a),y+.096*sin(a),.327),.0045,.003,'f7d198',n=7,bevel=0)
    # Receiver fascia: illuminated status and white transport keys right of slot.
    box((-.174,.293,.303),(1.236,.109,.037),SHADE,.041,.009,n=4)
    box((-.369,.293,.322),(.706,.068,.012),INK,.018,.005,n=4)
    small((-.369,.293,.328),(.629,.015,.003),'211e2a',.006,.001)
    label((-.369,.311,.329),'PLAY',.011,SHELL)
    for i in range(5):
        small((.067+i*.067,.293,.324),(.059,.048,.018),ACCENT if i==0 else SHELL,.009,.004)
    # Embossed tape transport legends.
    for idx,mark in enumerate(['>', 'II', '<<', '>>', 'o']):
        label((.067+idx*.067,.293,.334),mark,.018,INK,.037,weight=.023)
    coin((.403,.293,.324),.012,.009,SEA,n=14)
    seed(.719,.293,.309,.076,SHELL)
    for x in [-.46,.46]:
        for i in range(6):
            slab((x+(i-2.5)*.056,1.3075,-.133),(.027,.005,.177),BARK,.012,.0015,n=2,steps=1)

def frame(w,h,d,wall=False,photo=False):
    # Three independently-sized mounts. A thin stepped fillet prevents the
    # displayed picture from visually merging with the oak outer moulding.
    if photo:
        z=.027
        slab((0,.037,0),(.354,.074,.18),BARK,.023,.011,n=4)
        small((0,.071,.034),(.353,.033,.086),OAK,.015,.01)
        box((0,.294,z),(w,.472,.015),paint('fff5df','felt'),.017,.003,n=4)
        small((0,.316,z+.008),(.425,.379,.004),paint('d1b592','felt'),.009,.001)
        seed(.163,.094,z+.008,.034,ACCENT)
        for i in range(2):
            small((-.087,.09+i*.012,z+.008),(.163-i*.056,.0025,.0015),'ba9e83',.0009,.0004)
        return
    y=.52 if wall else .459
    thick=.068 if wall else .074
    height=h if wall else .742
    z=-.006 if wall else .076
    if not wall:
        slab((0,.04,0),(.788,.08,d),BARK,.055,.021,n=4)
        slab((0,.083,.001),(.827,.056,d-.016),OAK,.037,.014,n=4)
        small((0,.133,.072),(.622,.081,.125),HONEY,.032,.01)
        box((0,.211,-.028),(.132,.356,.033),OAK,.013,.008,rx(.624))
    box((0,y,z),(w,height,thick),OAK,.043,.011,n=5)
    box((0,y,z+.015),(w-.067,height-.067,thick*.7),BARK,.038,.008,n=4)
    box((0,y,z+.028),(w-.103,height-.105,thick*.421),BRASS,.03,.007,n=4)
    box((0,y,z+.031),(w-.123,height-.124,thick*.39),'fff1d7',.023,.006,n=4)
    for side in [-1,1]:
        for corner in [-1,1]:
            coin((side*(w*.5-.024),y+corner*(height*.5-.024),z+thick*.5),.007,.002,BRASS,n=12)
    if not wall:seed(0,.044,.1605,.039,BRASS)
    else:small((0,y,-.037),(.45,.125,.006),BARK,.02,.002)


def printer():
    # White chassis, four cable arches, glass door, individual parked hotends
    # and a CoreXY carriage, inspired by the U1 on the user's network.
    graph=paint('30313f','plastic')
    rubber=paint('20242d','rubber')
    edge=paint('525663','metal')
    hull=paint('e9e8df','enamel')
    foot=paint('49414a','rubber')
    colours=['ff8652','42b8be','f5ce55','d77aae']
    feet([-.346,.346],[-.336,.346],.055,.043,.062,foot)
    slab((0,.091,-.01),(.916,.129,.971),hull,.078,.026,n=6)
    slab((0,.15,-.001),(.826,.057,.86),rubber,.044,.012,n=4)
    box((0,.538,-.451),(.91,.928,.119),hull,.046,.029,n=5)
    small((0,.548,-.389),(.812,.751,.023),edge,.018,.007)
    small((0,.617,-.375),(.762,.564,.017),graph,.016,.005)
    for side in [-1,1]:
        # Vertical guides, side lighting, and a reinforced corner extrusion.
        x=.406*side
        box((x,.533,.408),(.105,.914,.132),hull,.04,.022,n=5)
        box((x,.51,-.027),(.094,.861,.808),hull,.023,.018,n=4)
        box((side*.361,.51,-.024),(.014,.811,.763),graph,.006,.004,n=3)
        for z in [-.286,.277]:
            cyl((side*.344,.54,z),.010,.79,SILVER,n=12,steps=1)
            cyl((side*.344,.2,z),.017,.057,graph,n=12,steps=1)
        small((side*.35,.51,.308),(.017,.626,.018),paint('c7eeff','glow'),.006,.005)
        small((side*.358,.81,-.023),(.046,.069,.733),rubber,.021,.009)
    # Four independent, brightly wound filament spools. Each has two flanges,
    # a shallow label and radial marker so its form survives at a distance.
    for side in [-1,1]:
        rot=rz(-side*pi/2)
        for i in [0,1]:
            y=.297+i*.425;z=-.053+i*.045
            tint=colours[i+(0 if side<0 else 2)]
            cyl((side*.495,y,z),.202,.026,edge,rot,n=36)
            cyl((side*.517,y,z),.159,.111,graph,rot,n=36)
            cyl((side*.522,y,z),.186,.099,paint(tint,'plastic'),rot,n=36)
            for j in range(4):
                torus((side*(.478+.023*j),y,z),.185,.004,paint(tint,'plastic',.77),rot,32,5)
            cyl((side*.564,y,z),.202,.018,graph,rot,n=36)
            cyl((side*.574,y,z),.135,.006,paint(tint,'plastic'),rot,n=32)
            torus((side*.575,y,z),.131,.006,hull,rot,n=32)
            cyl((side*.576,y,z),.062,.018,hull,rot,n=24)
            cyl((side*.583,y,z),.044,.004,rubber,rot,n=24)
            with at((side*.579,y,z),ry(side*pi/2)):
                for j in range(6):
                    a=j*TAU/6
                    small((.17*cos(a),.17*sin(a),-.005),(.049,.014,.004),edge,.006,.001,rz(a+pi/2))
    # Top shell is open behind the control strip for viewing the tools.
    slab((0,.977,.392),(.919,.184,.205),hull,.067,.026,n=6)
    slab((0,.987,-.405),(.919,.164,.205),hull,.064,.027,n=6)
    for side in [-1,1]:
        slab((side*.415,1.,0),(.088,.138,.862),hull,.035,.016,n=4)
    # A hollow offset bezel leaves the chamber visible.
    loop((0,.526,.47),.705,.733,.027,.023,graph,n=5,k=8)
    small((.35,.532,.494),(.052,.161,.057),edge,.012,.009)
    for y in [.243,.779]:small((-.359,y,.481),(.052,.091,.033),graph,.011,.007)
    small((.35,.531,.518),(.027,.116,.014),hull,.01,.004)
    # Front display above the door and a simple product mark.
    box((.198,.975,.49),(.29,.161,.047),graph,.021,.009,n=4)
    box((.198,.975,.512),(.253,.135,.013),rubber,.017,.004,n=4)
    seed(-.338,.984,.496,.071,graph)
    label((-.207,.99,.496),'U1',.049,graph)
    label((-.183,.944,.496),'QUAD  /  PRINT',.018,edge)
    coin((-.008,.98,.494),.021,.019,graph,n=20)
    coin((-.008,.98,.505),.011,.005,SEA,n=14)
    # Rear fan grille and switch.
    small((.308,.167,-.512),(.137,.127,.019),graph,.023,.006)
    small((.308,.167,-.521),(.088,.069,.008),colours[0],.017,.004)
    for j in range(11):
        small((0,.464+j*.038,-.512),(.47,.017,.008),graph,.008,.002)
    # Spaced apertures cut a soft highlight across the rear extractor housing.
    coin((0,.498,-.352),.147,.033,edge,n=24)
    coin((0,.498,-.339),.129,.015,rubber,n=24)
    for j in range(9):
        y=(j-4)*.024
        length=2*sqrt(.128*.128-y*y)
        small((0,.498+y,-.328),(length,.012,.009),edge,.006,.002)
    # Cables bow out of the frame. Subtle alternating binders and coloured
    # sockets keep each feed distinguishable even from the rear.
    for i in range(4):
        x=(i-1.5)*.166
        col=colours[i]
        d=.017*(-1 if i%2 else 1)
        start=(x,.964,-.218)
        end=(x+d,1.031,-.422)
        curve=bezier(start,(x,.0+1.415,.117),(x+d,1.49,-.426),end,24)
        # Fit all bows to a common clear height.
        high=max(p.y for p in curve)
        for p in curve: p.y=.97+(p.y-.97)*(1.349-.97)/(high-.97)
        tube(curve,.0109,graph,8)
        tube([p+V((.0102,.0,.004)) for p in curve],.0044,paint(col,'plastic'),6)
        for j in [5,13,19]:
            rod(curve[j],curve[j+1],.0108,edge,n=7)
        cyl((x+d,1.066,-.422),.026,.066,graph,n=12,steps=1)
        cyl((x+d,1.095,-.422),.024,.016,col,n=12,steps=1)
        # The harness terminates in a spring-loaded dock with a coloured collar.
        small((x,.947,-.287),(.126,.067,.171),graph,.021,.009)
        cyl((x,.931,-.218),.034,.09,edge,n=14)
        cyl((x,.959,-.218),.041,.023,col,n=16,steps=1)
        cyl((x,.973,-.218),.027,.03,rubber,n=14,steps=1)
        # Separate named meshes let the live monitor take one out of its dock.
        part('Dock'+str(i),(x,.813,-.269))
        with at((x,.813,-.269)):
            box((0,0,0),(.149,.198,.152),graph,.023,.014)
            box((0,.011,.069),(.132,.169,.029),edge,.016,.007)
            small((0,.063,.086),(.103,.02,.012),col,.008,.004)
            coin((0,-.011,.085),.047,.013,rubber,n=18)
            coin((0,-.011,.093),.018,.008,edge,n=14)
            cyl((0,-.113,0),.024,.061,BRASS,n=10,top=.034)
        part('Craft')
    # Carriage origin is the centre of the gantry shoe. The bottom tip is
    # .116 below that pivot. The rails slide independently along Z.
    part('Rails',(0,.801,.063))
    for z in [.033,.096]:
        rod((-.349,.801,z),(.349,.801,z),.015,edge,n=10)
    part('Carriage',(0,.784,.064))
    with at((0,.784,.064)):
        box((0,.012,0),(.164,.156,.139),graph,.02,.012)
        box((0,.012,.066),(.151,.133,.033),hull,.018,.008)
        coin((0,.008,.082),.04,.014,rubber,n=18)
        coin((0,.008,.091),.014,.008,edge,n=14)
        small((0,.054,.087),(.079,.009,.004),SEA,.004,.001)
        cyl((0,-.083,0),.025,.039,graph,n=12)
        cyl((0,-.102,0),.009,.028,BRASS,n=12,top=.023)
    part('Bed',(0,.229,.025))
    with at((0,.229,.025)):
        slab((0,-.024,0),(.653,.048,.657),edge,.034,.008,n=4)
        slab((0,-.002,0),(.63,.011,.646),BRASS,.033,.004,n=4)
        slab((0,.004,0),(.614,.005,.63),paint('62585c','metal'),.032,.001,n=4)
        for j in range(7):
            for ss in [-1,1]:
                small(((j-3)*.076,.0067,.288*ss),(.002,.0009,.015),hull,.00035,.0003)
        small((0,-.022,.334),(.23,.03,.024),graph,.008,.004)
        small((0,-.024,.347),(.113,.01,.004),GLOW,.003,.001)
    part('Glass')
    small((0,.528,.468),(.683,.706,.006),paint('b9d6da','glass'),.012,.002)
    part('Craft')


RECIPES={
    'computer': (computer,(1.02,.52,.83)),
    'keyboard': (keyboard,(.84,.29,.085)),
    'tv': (tv,(1.86,.67,1.31)),
    'printer': (printer,(1.17,1.05,1.36)),
    'frame': (lambda:frame(.9,.83,.32),(.9,.32,.83)),
    'wall_frame': (lambda:frame(1.32,1.04,.08,True),(1.32,.08,1.04)),
    'photo': (lambda:frame(.47,.53,.18,False,True),(.47,.18,.53)),
}
