"""Physical file formats and the tabletop radio for Puffin Bay."""
from clay import *


def usb():
    # Enamel flash drive. The brushed plug has two keyways and an inset tongue.
    slab((-.067,.06,0),(.226,.12,.173),MAIN,.062,.022,n=6,steps=3)
    slab((-.064,.038,0),(.222,.032,.179),SHADE,.062,.01,n=5)
    slab((-.067,.084,0),(.219,.057,.175),MAIN,.059,.015,n=5)
    box((.034,.06,0),(.036,.113,.177),BRASS,.013,.011,n=4)
    box((.055,.06,0),(.021,.084,.143),INK,.011,.007,n=4)
    box((.116,.06,0),(.128,.071,.127),SILVER,.006,.004,n=3)
    with at((.177,.06,0),RIGHT):
        small((0,0,.003),(.113,.059,.004),INK,.005,.001)
        small((0,-.015,.005),(.103,.017,.002),POP,.004,.0008)
    for side in [-1,1]:
        for end in [-1,1]:
            slab((.127,.06+side*.0356,end*.031),(.024,.002,.022),INK,.002,.0005,n=1,steps=1)
    # A trident, moulded flush into the top. Around the rim is a status light.
    with at((-.063,.1199,0),F):
        rod((-.047,0,0),(.041,0,0),.0039,SHELL,n=7)
        coin((-.046,0,0),.012,.003,SHELL,n=16,bevel=0)
        for s in [-1,1]:
            off=-.009*s
            rod((-.019+off,0,0),(.002+off,.029*s,0),.0034,SHELL,n=7)
            rod((.002+off,.029*s,0),(.023+off,.029*s,0),.0034,SHELL,n=7)
            if s==1:coin((.022+off,.029*s,0),.008,.003,SHELL,n=12,bevel=0)
            else:small((.022+off,.029*s,0),(.015,.015,.003),SHELL,.002,.001)
        badge((.041,0,.0008),[(-.004,-.014),(-.004,.014),(.018,0)],.002,SHELL)
    small((-.073,.081,.087),(.098,.022,.006),SHADE,.009,.001)
    small((-.07,.081,.090),(.063,.007,.004),SEA,.003,.0008)
    for i in range(3):
        small((-.13+i*.007,.081,.082+.001*i),(.003,.014,.008),SHELL,.002,.0009)
    seed(-.171,.067,0,.044,BRASS,LEFT)


def tape():
    # VHS body with two recessed tape reels, a lintel, fluted grips and
    # contrasting handwritten strip. Twin supports keep the tape upright.
    housing=paint('454057','plastic')
    light=paint('675f75','plastic')
    dark=paint('252437','rubber')
    box((0,.148,.0),(.51,.26,.075),housing,.024,.009,n=5)
    box((0,.158,.03),(.49,.211,.025),dark,.019,.007,n=4)
    box((0,.269,0),(.495,.042,.085),dark,.012,.005)
    box((0,.268,.04),(.476,.027,.008),light,.007,.003)
    small((0,.269,.044),(.406,.016,.004),SHELL,.005,.001)
    for j,c in enumerate([POP,ACCENT,MAIN]):
        small((.151+j*.019,.269,.046),(.014,.015,.0015),c,.002,.0004)
    for s in [-1,1]:
        x=.152*s
        slab((x,.018,0),(.112,.036,.16),dark,.017,.007,n=3)
        box((x,.15,.042),(.132,.137,.01),light,.021,.004,n=3)
        coin((x,.15,.046),.061,.009,dark,n=32)
        coin((x,.15,.05),.044,.008,'fff1cc',n=32)
        coin((x,.15,.054),.035,.004,BRASS,n=20)
        ring((x,.15,.057),.012,.031,.003,SHELL,n=20)
        coin((x,.15,.058),.012,.003,dark,n=12)
        for k in range(6):
            a=k*TAU/6
            coin((x+cos(a)*.025,.15+sin(a)*.025,.059),.006,.002,dark,n=7,bevel=0)
        for y in [.051,.229]:
            coin((.232*s,y,.043),.007,.004,SILVER,n=9)
            small((.232*s,y,.045),(.009,.002,.001),dark,.0005,.0003,rz(.63))
        for k in range(8):
            small((.234*s,.097+k*.015,.043),(.018,.006,.003),light,.002,.001)
        # Rear spindle engagement.
        coin((x,.149,-.036),.049,.009,dark,n=22)
        ring((x,.149,-.041),.019,.035,.004,SHELL,n=18)
    box((0,.149,.043),(.151,.142,.013),SHELL,.011,.004)
    small((0,.174,.049),(.137,.075,.004),ACCENT,.004,.001)
    badge((.004,.17,.052),[(-.021,-.027),(-.021,.027),(.023,0)],.003,SHELL)
    label((0,.106,.051),'VHS',.033,dark,.116,weight=.021)
    small((0,.045,.039),(.139,.018,.008),dark,.006,.003)
    for i,c in enumerate([ACCENT,POP,MAIN]):
        small((-.041+i*.041,.044,.043),(.032,.008,.002),c,.002,.0006)
    seed(0,.149,-.038,.081,BRASS,ry(pi))


def disc():
    # A prismatic audio CD, pressed in annular layers. The hub really is open.
    for x in [-.095,.095]:
        slab((x,.025,0),(.081,.05,.13),SHADE,.017,.009,n=3)
        small((x,.057,.029),(.074,.053,.035),MAIN,.016,.006)
        coin((x,.062,.047),.011,.005,BRASS,n=12)
    part('Record',(0,.195,0))
    with at((0,.195,0)):
        ring((0,0,0),.017,.195,.014,paint('d7e5ed','spectrum'),n=60,b=.002)
        ring((0,0,.007),.184,.189,.0019,SILVER,n=56)
        ring((0,0,.007),.111,.125,.002,paint('6da3bc','spectrum'),n=48)
        ring((0,0,.008),.035,.094,.004,MAIN,n=40)
        ring((0,0,.01),.088,.091,.002,BRASS,n=40)
        ring((0,0,.009),.018,.034,.003,SHELL,n=28)
        ring((0,0,.009),.028,.034,.004,BRASS,n=28)
        ring((0,0,-.007),.018,.058,.003,INK,n=32)
        ring((0,0,-.01),.019,.048,.003,SHELL,n=32)
        # Quavers on the sleeve. A pair of orbital glimmers is stamped in gold.
        with at((0,.058,.011),rz(.1)):
            for side in [-1,1]:
                x=.018*side
                small((x,0,0),(.006,.032,.002),SHELL,.001,.0005)
                blob((x-.007,-.014,.001),(.011,.007,.002),SHELL,rz(.26),10,5)
            small((0,.012,0),(.042,.009,.002),SHELL,.003,.0007)
        for s in [-1,1]:
            for j in range(3):
                coin((s*(.05+j*.012),0,.011),.003,.002,BRASS,n=8,bevel=0)
        label((0,-.06,.011),'AUDIO',.017,SHELL,.097,weight=.01)
    part('Craft')


def paper():
    # A folded cream page, tipped in gold and held by a low leather mail rail.
    sheet=[(-.19,-.214),(.19,-.214),(.19,.105),(.079,.214),(-.19,.214)]
    for i,c in enumerate(['dfac7a','efd2a1','f9e2b6','fff4db']):
        badge((0,.256+i*.0031,-.016+i*.011),sheet,.012,paint(c,'felt'))
    badge((.08,.37,.025),[(0,.109),(.11,0),(0,0)],.005,paint('805543','felt'))
    badge((.077,.374,.029),[(0,.106),(.111,0),(0,0)],.007,paint('ffd588','felt'))
    small((-.054,.401,.024),(.175,.027,.004),SHADE,.008,.001)
    for i,w in enumerate([.288,.228,.256,.282,.188]):
        small((-.142+w*.5,.339-i*.038,.024),(w,.012,.004),'ba8c67',.005,.001)
    for i in range(2):
        small((-.086,.125-i*.022,.024),(.116-i*.052,.005,.002),'bc8a68',.002,.0007)
    # A scalloped wax stamp.
    for i in range(10):
        a=i*TAU/10
        coin((.111+.042*cos(a),.125+.041*sin(a),.033),.019,.014,ACCENT,n=9)
    coin((.111,.125,.038),.054,.023,ACCENT,n=24)
    coin((.111,.125,.051),.039,.006,paint('accent','enamel',.68),n=22)
    seed(.111,.125,.055,.06,BRASS)
    slab((0,.025,0),(.339,.05,.15),BARK,.025,.009,n=4)
    small((0,.053,.043),(.346,.049,.053),OAK,.014,.005)
    small((0,.057,.069),(.192,.008,.003),BRASS,.003,.001)


def code():
    # A developer cartridge with a sliding metal guard, registration notch,
    # contact pins and a tiny embossed terminal badge.
    box((0,.21,0),(.42,.42,.141),SHADE,.037,.014,n=5)
    box((0,.214,.009),(.41,.399,.136),MAIN,.032,.011,n=5)
    box((0,.318,0),(.273,.2,.152),INK,.015,.006,n=3)
    box((.027,.329,.001),(.213,.18,.157),SILVER,.009,.004,n=3)
    small((.076,.326,.079),(.052,.122,.002),INK,.005,.0007)
    small((.076,.327,.0804),(.043,.114,.002),paint('4b4350','metal'),.004,.0003)
    seed(-.023,.326,.08,.082,SLATE)
    box((0,.128,.075),(.32,.193,.008),SHELL,.016,.003,n=3)
    box((0,.13,.078),(.302,.168,.004),paint('313144','rubber'),.011,.001,n=3)
    # Coloured IDE dots and a large readable </> mark.
    for j,c in enumerate([ACCENT,POP,SEA]):
        coin((-.124+j*.021,.195,.08),.006,.001,c,n=9,bevel=0)
    for s in [-1,1]:
        for m in [-1,1]:
            rod((s*.107,.122,.081),(s*.059,.122+m*.041,.081),.009,SEA,n=7)
        coin((s*.107,.122,.081),.009,.001,SEA,n=8,bevel=0)
        small((.181*s,.059,.076),(.018,.029,.004),INK,.004,.001)
    rod((-.017,.069,.081),(.016,.173,.081),.0095,ACCENT,n=8)
    small((0,.092,-.07),(.316,.131,.01),INK,.012,.004)
    for j in range(10):small(((j-4.5)*.03,.09,-.076),(.021,.103,.008),BRASS,.005,.002)


def archive():
    # A kraft parcel fastened with ribbon. Hand-formed bow loops leave a
    # hollow centre. On the front is a stitched label with a tiny zip.
    paper=paint('e7ab62','felt')
    shade=paint('b87144','felt')
    ribbon=paint('accent','textile')
    slab((0,.133,0),(.38,.266,.30),paper,.032,.015,n=4)
    slab((0,.201,0),(.394,.034,.311),shade,.035,.008,n=4)
    slab((0,.242,0),(.4,.065,.32),paint('ffd18a','felt'),.036,.013,n=5)
    slab((0,.267,0),(.399,.023,.058),ribbon,.01,.005)
    slab((0,.266,0),(.056,.021,.32),ribbon,.011,.006)
    for s in [-1,1]:
        small((.192*s,.118,0),(.012,.229,.058),ribbon,.006,.004)
        small((0,.114,.151*s),(.056,.221,.013),ribbon,.005,.004)
        small((0,.242,.157*s),(.056,.067,.011),ribbon,.004,.002)
        small((.197*s,.242,0),(.011,.068,.058),ribbon,.003,.001)
        # Two satin loops and their drooping tails.
        path=bezier((0,.292,0),(.066*s,.375,.006),(.124*s,.35,.024),(.104*s,.315,.036),10)
        path+=bezier(path[-1],(.085*s,.282,.043),(.023*s,.302,.044),(0,.29,0),10)[1:]
        tube(path,.013,ribbon,8)
        tail=bezier((0,.292,0),(.049*s,.297,-.037),(.086*s,.275,-.068),(.124*s,.283,-.108),10)
        tube(tail,.011,ribbon,7)
    blob((0,.308,.014),(.033,.029,.037),BRASS,soft=.68,n=14,steps=7)
    small((-.091,.113,.152),(.121,.083,.009),SHELL,.009,.002)
    label((-.091,.116,.157),'ZIP',.041,SLATE,.092,weight=.021)
    small((.102,.109,.15),(.088,.111,.006),shade,.012,.003)
    for i in range(8):
        small((.1+(-1 if i%2 else 1)*.006,.067+i*.012,.154),(.028,.008,.003),BRASS,.003,.001)
    small((.103,.135,.156),(.033,.047,.008),SHELL,.011,.003,rz(-.16))
    coin((.102,.128,.16),.007,.002,shade,n=10,bevel=0)


def land(longitude,latitude,outline,radius,c):
    # A small spherical patch, warped through latitude and longitude. Rings
    # interpolate to the centre so every triangle rests above the ocean.
    def on_earth(x,y):
        x+=longitude; y+=latitude
        return V((sin(x)*cos(y),sin(y),cos(x)*cos(y)))
    n=len(outline)
    norms=[on_earth(0,0)]
    faces=[]
    for j in range(1,6):
        base=len(norms)
        for i,(x,y) in enumerate(outline):
            norms.append(on_earth(x*j/5,y*j/5))
            a=base+i;b=base+(i+1)%n
            if j==1:faces.append((0,a,b))
            else:faces.append((a-n,a,b,b-n))
    pts=[p*radius for p in norms]
    add(pts,norms,faces,c)


def link():
    # A bookmark globe. The little archipelagos are original hand-drawn
    # shapes laid onto a spherical shell, with brass inlaid lines.
    slab((0,.028,.001),(.338,.056,.262),BARK,.103,.013,n=6)
    slab((0,.049,.001),(.313,.048,.236),OAK,.094,.013,n=5,taper=.91)
    cyl((0,.093,0),.062,.059,BRASS,n=24,top=.028)
    with at((0,.313,0),rz(-.321)):
        rod((0,-.204,0),(0,.211,0),.011,BRASS,n=12)
        for s in [-1,1]:
            blob((0,.198*s,0),(.019,.018,.018),BRASS,n=12,steps=6)
        torus((0,0,0),.196,.009,BRASS,rx(pi/2),48,8)
        blob((0,0,0),(.175,.175,.175),paint('279dc1','ceramic'),n=44,steps=24)
        torus((0,0,0),.176,.0012,'bfe8d1',n=44,k=5)
        for latitude in [-.52,.52]:
            torus((0,.176*sin(latitude),0),.176*cos(latitude),.0011,'a9dfd0',n=40,k=5)
        for i in range(4):
            torus((0,0,0),.176,.0011,'a4dace',ry(i*pi/4+.091)@rx(pi/2),44,5)
        a=[(.49,0),(.4,.1),(.51,.27),(.32,.32),(.07,.354),(-.04,.55),
           (-.25,.448),(-.33,.151),(-.47,.05),(-.34,-.17),(-.11,-.196),
           (.008,-.42),(.178,-.347),(.153,-.12),(.31,-.099)]
        b=[(.21,.02),(.22,.186),(.03,.33),(-.18,.206),(-.312,.124),
           (-.252,-.13),(-.086,-.169),(.045,-.405),(.144,-.175)]
        for j in range(2):
            lng=j*pi*1.018
            land(lng-.63,.43,a,.1793,'88c674')
            land(lng+.46,-.164,b,.1797,'a6cf63')
            land(lng+.828,.407,a,.1801,'82cb75')
            land(lng-.267,-.294,b,.1795,'b5d370')
            for x,y in [(-.93,-.551),(-.88,-.661),(.091,.581),(.028,.441),(.246,.51),(.843,-.42)]:
                k=.035+SEED.random()*.048
                land(lng+x,y,[(k*cos(i*TAU/7),k*sin(i*TAU/7)) for i in range(7)],.18,'c4df78')
    # Tiny linked ovals on the foot.
    for s in [-1,1]:
        loop((s*.021,.039,.134),.063,.029,.014,.0046,BRASS,rz(.368),3,6)


def radio():
    # A candy-colour portable stereo. The twin cones, brushed tuner indicator
    # and carry handle read even in the middle distance.
    for s in [-1,1]:
        slab((s*.218,.021,0),(.126,.042,.229),INK,.036,.008,n=3)
        small((s*.219,.417,-.04),(.042,.13,.045),BRASS,.014,.007)
        small((s*.219,.418,-.04),(.064,.032,.067),SHADE,.011,.006)
    box((0,.486,-.04),(.475,.044,.062),BARK,.022,.012,n=4)
    small((0,.486,-.04),(.363,.052,.066),OAK,.02,.012)
    box((0,.225,-.025),(.71,.389,.33),SHADE,.081,.034,n=6,steps=3)
    box((0,.23,.016),(.704,.376,.281),MAIN,.074,.023,n=6)
    box((0,.221,.147),(.68,.338,.039),SHELL,.063,.01,n=5)
    for side in [-1,1]:
        x=side*.199
        coin((x,.197,.167),.12,.019,BRASS,n=36)
        coin((x,.197,.176),.109,.015,INK,n=36)
        coin((x,.197,.181),.1,.01,paint('6b5362','textile'),n=32)
        ring((x,.197,.185),.06,.077,.004,INK,n=32)
        coin((x,.197,.186),.046,.007,SHADE,n=24)
        coin((x,.197,.188),.033,.004,BRASS,n=20)
        for j in range(8):
            a=j*pi/4
            coin((x+.091*cos(a),.197+.091*sin(a),.186),.003,.002,INK,n=6,bevel=0)
        # Faux speaker ports on the rear.
        for j in range(7):
            small((x,.155+j*.027,-.189),(.155,.011,.002),INK,.004,.0006)
    small((0,.341,.166),(.457,.049,.011),SHADE,.016,.003)
    for j in range(23):
        small((.018*(j-11),.342,.172),(.004,.021 if j%3==0 else .012,.002),SHELL,.001,.0004)
    small((.061,.343,.174),(.008,.035,.004),ACCENT,.002,.001)
    for y in [.165,.252]:
        coin((0,y,.172),.041,.018,INK,n=20)
        coin((0,y,.179),.035,.021,BRASS,n=20)
        coin((0,y,.188),.027,.004,MAIN,n=18)
        small((.005,y+.012,.19),(.004,.016,.001),SHELL,.001,.0004,rz(-.305))
    seed(0,.094,.167,.051,ACCENT)
    for i in range(5):
        slab(((i-2)*.061,.421,.065),(.054,.036,.071),ACCENT if i==0 else SHELL,.011,.006,n=2)
    label((0,.233,-.191),'FM',.065,SHELL,.113,ry(pi))


RECIPES = {
    'usb':(usb,(.36,.18,.12)),
    'tape':(tape,(.51,.16,.29)),
    'disc':(disc,(.39,.13,.39)),
    'paper':(paper,(.38,.15,.48)),
    'code':(code,(.42,.16,.42)),
    'archive':(archive,(.4,.32,.36)),
    'link':(link,(.41,.35,.52)),
    'radio':(radio,(.71,.38,.51)),
}
