"""Tactile file types for reports, sheets, mail and printable geometry."""
from details import *


def pdf(format_label="PDF", band=RED):
    # A leather tape binding with a weighted spine, five cream signatures
    # and a dog-ear cut through the full stack of leaves.
    page=[(-.175,-.244),(.191,-.244),(.191,.158),(.111,.244),(-.175,.244)]
    box((.007,.26,-.069),(.401,.52,.022),DARK_RED,.018,.007,n=4)
    for i,c in enumerate([MANILA,PAPER,MANILA,CREAM,PAPER]):
        badge((.007,.26,-.048+i*.022),page,.021,c)
    badge((.007,.26,.057),page,.015,CREAM)
    # The rolled binding stands proud of the printed sheet.
    box((-.161,.26,.001),(.093,.52,.168),DARK_RED,.022,.014,n=4)
    box((-.157,.26,.075),(.081,.509,.019),band,.018,.007,n=3)
    for sign in [-1,1]:
        for i in range(17):
            print_bar(-.157+.032*sign,.028+i*.029,.0848,.0025,.013,PAPER)
    for y in [.052,.258,.464]:
        coin((-.157,y,.083),.019,.006,GILT,n=16)
        coin((-.157,y,.087),.011,.004,BRASS,n=12)
    # The broad spine also carries a brass title and ribs.
    with at((-.206,.26,0),LEFT):
        for y in [-.198,-.165,.165,.198]:
            small((0,y,.001),(.14,.011,.007),BRASS,.004,.002)
        label((0,0,.003),format_label,.036,PAPER,.126,rz(pi/2))
    badge((.007,.26,.067),[(.112,.244),(.191,.158),(.108,.156)],.009,MANILA)
    badge((.007,.26,.071),[(.111,.244),(.19,.159),(.112,.16)],.005,paint('ffce78','felt'))
    # An enameled report band, abstract landscape graphic and typesetting.
    box((.029,.345,.068),(.265,.119,.009),band,.018,.003,n=4)
    label((.029,.345,.0735),format_label,.067,WHITE,.201,weight=.021)
    print_bar(-.018,.446,.066,.146,.014,SHADE)
    print_bar(-.049,.472,.066,.084,.006,BRASS)
    print_bar(.04,.247,.066,.254,.012,'96634e')
    for i,w in enumerate([.119,.102,.135,.077]):
        print_bar(-.087+w*.5,.214-.026*i,.066,w,.008,'c2986a')
    small((.115,.163,.067),(.12,.114,.006),paint(MAIN,'felt'),.009,.002)
    coin((.14,.189,.071),.017,.001,POP,n=18)
    badge((.115,.163,.072),[(-.06,-.05),(-.017,.016),(.036,-.05)],.002,PAPER)
    badge((.115,.163,.074),[(-.022,-.05),(.024,-.012),(.059,-.05)],.002,SHADE)
    print_bar(.04,.079,.066,.255,.003,MANILA)
    for i in range(3):coin((-.078+i*.015,.052,.066),.0045,.0015,[MAIN,ACCENT,POP][i],n=8)
    label((.136,.054,.067),"01",.017,'b77458')
    with at((.047,.26,-.081),ry(pi)):
        seed(0,0,.002,.141,BRASS)
        loop((0,0,.001),.261,.432,.018,.002,BRASS,n=3,k=5)


def sheet():
    # A striped ledger on a pocket-sized clipboard, with an actual pencil
    # held in the loops along its edge.
    box((-.022,.239,-.025),(.419,.478,.125),paint(MAIN,'textile'),.028,.012,n=4)
    box((-.02,.241,-.015),(.392,.444,.119),PINE,.016,.007,n=3)
    for i,c in enumerate([MANILA,'f1c889',PAPER,CREAM]):
        box((-.018,.235,.048+.007*i),(.367,.414,.009),paint(c,'felt'),.012,.003,n=3,steps=1)
    # Punched side tabs and a polished spring clip.
    for i,c in enumerate([RED,BRIGHT,MAIN]):
        small((-.211,.139+i*.085,.044),(.051,.068,.009),c,.009,.002)
    box((-.021,.461,.018),(.175,.083,.123),BLACK,.021,.011,n=4)
    box((-.021,.467,.034),(.155,.078,.097),BRASS,.023,.009,n=4)
    ring((-.021,.476,.082),.013,.024,.008,BLACK,n=20)
    box((-.021,.433,.08),(.205,.036,.018),GILT,.009,.004,n=3)
    for x in [-.088,.046]:screw((x,.434,.09),.008)
    # Real column markers, highlighted rows and an asymmetric little histogram.
    small((-.02,.364,.075),(.33,.067,.004),TEAL,.009,.001)
    for i in range(3):
        label((-.126+.106*i,.365,.078),"ABC"[i],.033,WHITE,.04,weight=.016)
    for x in [-.073,.033]:print_bar(x,.363,.078,.003,.055,'8edaba')
    for j in range(3):
        for i in range(3):
            c=([['c8e4cb','d5efda','c8e4cb'],['c2dfbc','ffdb7e','c2dfbc'],['d6ebd5','c6e7dd','d6ebd5']])[j][i]
            x=-.126+i*.106;y=.297-j*.049
            small((x,y,.075),(.099,.043,.004),c,.004,.001)
            print_bar(x,y,.0777,[.052,.068,.039][(i+j)%3],.007,PINE)
    for i,h in enumerate([.039,.072,.055,.094,.081,.104]):
        small((-.148+i*.051,.055+h*.5,.075),(.037,h,.004),[TEAL,MAIN,ACCENT,BRIGHT,TEAL,LAGOON][i],.005,.001)
    print_bar(-.021,.052,.077,.319,.005,PINE)
    pencil((.213,.031,.025),rz(.01),r=.021,h=.404,c=BRIGHT)
    for y in [.144,.299]:
        slab((.192,y,.027),(.092,.036,.071),paint(SHADE,'textile'),.027,.007,n=4)
        small((.212,y,.065),(.023,.012,.004),BRASS,.005,.001)
    with at((-.021,.24,-.089),ry(pi)):
        loop((0,0,0),.361,.419,.025,.0026,PINE,n=4,k=6)
        seed(0,0,.001,.112,BRASS)


def mail():
    # Heavy deckled paper folded over a gusset with a scalloped wax impression.
    box((0,.175,-.005),(.49,.35,.115),paint('f9d7a3','felt'),.018,.011,n=4)
    for i in range(2):
        small((0,.177,-.042+i*.064),(.484,.344,.022),MANILA,.012,.005)
    for s in [1,-1]:
        badge((0,.174,.052),[(0.,-.011),(.238*s,-.159),(.239*s,.161)],.006,PAPER)
    badge((0,.174,.057),[(-.234,-.166),(-.234,-.143),(-.014,.031),(.014,.031),(.234,-.143),(.234,-.166)],.005,CREAM)
    badge((0,.176,.061),[(-.237,.159),(-.237,.124),(-.01,-.059),(.01,-.059),(.237,.124),(.237,.159)],.008,MANILA)
    badge((0,.18,.065),[(-.237,.159),(-.237,.132),(-.01,-.04),(.01,-.04),(.237,.132),(.237,.159)],.008,CREAM)
    for i in range(16):
        c=RED if i%2==0 else SHADE
        for y in [.026,.321]:print_bar(-.21+i*.028,y,.070,.008,.017,c,rz(-.57))
    seal((0,.158,.070),.061)
    for s in [1,-1]:
        badge((s*.034,.107,.068),[(-.012,-.044),(-.001,-.028),(.014,-.044),(.015,.036),(-.012,.036)],.004,ACCENT,rz(s*.29))
    with at((0,.175,-.064),ry(pi)):
        small((.158,.093,.002),(.097,.088,.004),TEAL,.008,.001)
        small((.158,.093,.005),(.078,.072,.004),PAPER,.004,.001)
        seed(.157,.092,.007,.061,ACCENT)
        ring((.129,.057,.008),.061,.064,.001,INK,n=21,b=.0002)
        for i,w in enumerate([.18,.266,.241]):print_bar(-.177+w/2,-.02-.033*i,.002,w,.011,INK)
        for i in range(5):
            print_bar(.037+i*.034,-.125,.002,.023,.019,SHADE)



def hull(rows,c,n=34):
    """Loft swept waterlines around the canoe stern and raised bow. The
    radii change with height, making the deck overhang the waterline."""
    layers=[]
    for y,stem,span,beam,sheer in rows:
        loop_vertices=[]
        for j in range(n):
            a=j*TAU/n
            co=cos(a);si=sin(a)
            width=math.copysign(abs(si)**.685,si)
            x=stem+co*span
            h=y+sheer*max(0,co)**2
            z=-beam*width*(1.-.22*co)
            loop_vertices.append(V((x,h,z)))
        layers.append(loop_vertices)
    pts=[];normals=[];faces=[]
    for i,waterline in enumerate(layers):
        for j,p in enumerate(waterline):
            pts.append(p)
            tangent=waterline[(j+1)%n]-waterline[(j-1)%n]
            vertical=layers[min(i+1,len(layers)-1)][j]-layers[max(i-1,0)][j]
            normals.append(tangent.cross(vertical).normalized())
            if i:
                a=(i-1)*n+j;b=(i-1)*n+(j+1)%n
                faces.append((a,b,b+n,a+n))
    for end in [0,-1]:
        base=len(pts)
        x=rows[end][1]
        y=rows[end][0]
        pts.append((x,y,0))
        pts.extend(layers[end])
        normals.extend([(0,1 if end else -1,0)]*(n+1))
        for i in range(n):
            a=base+1+i;b=base+1+(i+1)%n
            faces.append((base,a,b) if end else (base,b,a))
    add(pts,normals,faces,c)


def model():
    # Burnished print bed, levelling feet, calibration lines and edge markings.
    for s in [-1,1]:
        for t in [-1,1]:
            cyl((s*.217,.015,t*.136),.03,.03,SLATE,n=12)
    slab((0,.034,0),(.54,.033,.37),BLACK,.032,.007,n=5)
    slab((0,.054,0),(.53,.011,.36),BRASS,.027,.003,n=4)
    slab((0,.06,0),(.522,.007,.351),paint('415765','metal'),.022,.002,n=4)
    for i in range(-4,5):
        print_bar(i*.055,.064,0,.0011,.314,'92b4ac',F)
    for i in range(-2,3):
        print_bar(0,.064,i*.055,.473,.0011,'92b4ac',F)
    for s in [-1,1]:
        for t in [-1,1]:
            screw((.233*s,.065,.148*t),.009,F)
    # The casting is an original little ferry with a prow, double pilot
    # window, smokestack, portholes and a full three-dimensional gunwale.
    hull([(.065,-.022,.143,.071,0.),(.07,-.021,.15,.076,.001),
          (.097,-.007,.183,.092,.006),(.131,0.,.205,.105,.013),
          (.149,.001,.214,.108,.021)],SHADE)
    hull([(.149,.001,.214,.108,.021),(.157,.002,.216,.109,.022)],BRASS)
    hull([(.157,.002,.216,.109,.022),(.176,.003,.219,.11,.023)],ACCENT)
    hull([(.176,.003,.219,.11,.023),(.181,.003,.222,.116,.023),
          (.19,.003,.22,.115,.024),(.192,.003,.217,.112,.024)],SHELL)
    hull([(.192,.003,.208,.104,.02),(.197,.003,.203,.101,.02)],OAK)
    # A thin stacked bead along the print catches its light like filament.
    for j in range(3):
        t=(j+1)/4; h=.097+.034*t
        row=(h,.007*(t-1),.184+.022*t,.093+.013*t,.006+.007*t)
        hull([row,(h+.0014,*row[1:])],paint(SHADE,factor=1.31),n=34)
    slab((-.014,.235,0),(.256,.092,.158),MAIN,.029,.01,n=4)
    slab((-.014,.279,0),(.222,.106,.151),SHELL,.028,.011,n=4)
    # Two inset windows on either side, subtle reflected streaks.
    for side in [1,-1]:
        with at((-.014,.282,.077*side),ry(0 if side>0 else pi)):
            for x in [-.044,.044]:
                small((x,0,0),(.071,.071,.01),paint('2c4d56','plastic'),.015,.003)
                small((x,0,.004),(.06,.06,.009),paint('417f92','enamel'),.011,.003)
                print_bar(x-.012,.009,.009,.012,.031,'88cdbb',rz(-.48))
            rod((-.107*side,-.063,-.021),(-.107*side,-.063,.049),.008,BRASS,n=10)
            ring((-.107*side,-.096,.054),.023,.046,.024,RED,n=24,b=.003)
            for j in range(4):
                a=j*pi/2+.32
                small((-.107*side+.034*cos(a),-.096+.034*sin(a),.054),(.024,.011,.027),SHELL,.004,.002,rz(a))
        for x in [.026,.088]:
            atz=.104 if x<.06 else .092
            with at((x,.129,atz*side),ry((0 if side>0 else pi)+(.135 if x<.06 else .264)*side)):
                coin((0,0,0),.016,.011,BRASS,n=16)
                coin((0,0,.005),.011,.006,INK,n=14)
    for s in [-1,1]:
        small((-.014+.111*s,.283,0),(.091,.067,.012),SLATE,.009,.002,ry(s*pi*.5))
        small((-.014+.115*s,.283,0),(.079,.056,.012),paint('437b8a','enamel'),.01,.002,ry(s*pi*.5))
    slab((-.012,.333,0),(.266,.032,.199),ACCENT,.034,.01,n=5)
    slab((-.012,.351,0),(.248,.014,.185),paint(ACCENT,factor=1.11),.037,.004,n=4)
    # A short flared funnel and a mast with tiny pennant.
    cyl((-.067,.382,0),.036,.063,SHADE,n=20)
    cyl((-.067,.411,0),.04,.016,SHELL,n=20)
    cyl((-.067,.42,0),.044,.01,BRASS,n=20)
    cyl((-.067,.426,0),.032,.003,SLATE,n=18)
    cyl((.053,.394,0),.004,.084,BRASS,n=8)
    blob((.053,.436,0),(.007,.007,.007),BRASS,n=10,steps=5)
    badge((.053,.41,0),[(0,.021),(.061,.012),(.008,-.017),(0,-.017)],.006,POP)
    for s in [-1,1]:
        cyl((.148,.218,.034*s),.009,.03,BRASS,n=12)
        cyl((.148,.234,.034*s),.013,.009,BRASS,n=12)
