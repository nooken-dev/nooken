"""A portable artisan's caddy for the worktable."""
from details import *


def brush(point,angle,length,colour,dye):
    with at(point,rz(angle)):
        cyl((0,length*.44,0),.01,length*.84,colour,n=12,top=.014)
        with at((0,length*.84,0)):
            cyl((0,.013,0),.016,.063,BRASS,n=14,top=.021)
            for y,r in [(-.008,.018),(.016,.02),(.036,.023)]:
                cyl((0,y,0),r,.005,GILT,n=14)
            lathe((0,0,0),[(.041,.018),(.056,.024),(.083,.025),(.098,.015),(.113,.005)],paint("b07146","textile"),n=16)
            lathe((0,0,0),[(.076,.026),(.086,.024),(.1,.016),(.113,.007),(.117,.003)],dye,n=16)


def roll(pos,angle,h,r,tint):
    with at(pos,rz(angle)):
        ring((0,h*.5,0),r*.65,r,h,tint,F,n=22,b=.002)
        for i in range(2):
            ring((0,h,0),r*(.64+.16*i),r*(.71+.16*i),.003,PAPER,F,n=18)
        small((-.008,h*.5,r*.94),(.039,h-.006,.004),tint,.002,.001)
        print_bar(.009,h-.073,r*.967,.005,.114,CREAM)
        cyl((0,h-.099,0),r+.002,.016,BRASS,n=20)


def pigment(x,z,tone,h):
    with at((x,.066,z)):
        cyl((0,h*.5,0),.058,h,SHELL,n=18,bevel=.009)
        cyl((0,h*.574,0),.059,h*.55,tone,n=18,bevel=.002)
        cyl((0,h,0),.062,.027,BRASS,n=20)
        cyl((0,h+.013,0),.048,.005,tone,n=18)
        seed(0,h+.016,0,.052,SHELL,F)


def toolbox():
    # Hardwood base, mitred lower rim and a tray with four real pockets.
    slab((0,.034,0),(.712,.068,.434),BARK,.039,.014,n=4)
    slab((0,.056,0),(.702,.027,.441),HONEY,.031,.008,n=4)
    slab((0,.088,0),(.677,.041,.396),OAK,.036,.008,n=4)
    for s in [-1,1]:
        box((0,.154,s*.199),(.68,.188,.039),MAIN,.019,.011,n=4)
        box((0,.241,s*.199),(.688,.027,.044),HONEY,.009,.006,n=3)
        with at((s*.323,.238,0),ry(s*pi*.5)):
            badge((0,0,0),[(-.211,-.171),(.211,-.171),(.211,-.015),
                    (.063,.174),(.041,.19),(-.041,.19),(-.063,.174),(-.211,-.015)],.052,paint('oak','grain_up'))
            for t in [-1,1]:
                small((t*.156,-.121,.028),(.066,.083,.007),BARK,.013,.003)
                screw((t*.156,-.121,.033),.012)
            coin((0,.143,.03),.039,.013,BRASS,n=18)
            screw((0,.143,.041),.012)
    box((0,.179,0),(.629,.18,.023),OAK,.008,.003)
    for x in [-.128,.138]:
        box((x,.173,0),(.018,.176,.366),HONEY,.008,.003)
    # The handle is a turned dowel wrapped in a leather grip.
    rod((-.329,.381,0),(.329,.381,0),.022,HONEY,n=20)
    rod((-.149,.381,0),(.149,.381,0),.034,paint(SHADE,'textile'),n=20,bevel=.008)
    for s in [-1,1]:
        cyl((s*.145,.381,0),.033,.016,BRASS,rz(pi*.5),n=16)
        for j in range(3):
            cyl((s*(.087+.018*j),.381,0),.035,.004,paint(BARK,'textile'),rz(pi*.5),n=16)
    for s in [-1,1]:
        for x in [-.26,.26]:
            with at((x,.157,.217*s),ry(0 if s>0 else pi)):
                box((0,0,0),(.044,.19,.012),paint(SHADE,'textile'),.009,.003,n=3)
                for t in [-1,1]:coin((0,.061*t,.009),.011,.006,BRASS,n=13)
    # Small leather label and hand stitches on its name plate.
    box((0,.155,.218),(.284,.107,.012),BARK,.016,.004,n=4)
    box((0,.155,.224),(.268,.093,.006),paint('d8904f','textile'),.013,.002,n=3)
    for s in [-1,1]:
        for j in range(10):
            print_bar(-.104+.023*j,.155+s*.037,.228,.012,.002,PAPER)
    seed(-.082,.155,.229,.059,BRASS)
    label((.027,.156,.23),"MAKE",.041,PAPER,.154,weight=.02)
    # Front left corner holds the little measuring stick and colour pencils.
    with at((-.217,.1,.093),rz(.145)):
        box((0,.211,0),(.067,.422,.019),BRIGHT,.009,.003,n=3)
        ring((0,.393,.01),.007,.012,.005,BARK,n=12)
        for i in range(17):
            w=.028 if i%4==0 else .014
            print_bar(-.031+w*.5,.158+i*.013,.01,w,.0032,BARK)
    pencil((-.228,.099,.139),rz(-.115),r=.014,h=.431,c=RED)
    pencil((-.177,.094,.122),rz(-.035),r=.014,h=.36,c=MAIN)
    # At the back sit rolled drawing paper, canvas and a coloured brush set.
    roll((-.198,.1,-.094),.141,.461,.048,paint('417bab','felt'))
    roll((-.067,.1,-.085),-.012,.369,.043,PAPER)
    brush((.208,.103,-.083),-.151,.437,OAK,ACCENT)
    brush((.196,.101,-.141),.107,.414,MAIN,BRIGHT)
    brush((.238,.102,-.149),-.171,.367,HONEY,TEAL)
    pigment(-.061,.092,RED,.224)
    pigment(.065,.092,TEAL,.207)
    # Rolled spool of masking tape with a paper core.
    with at((.221,.228,.093),rz(-.043)):
        ring((0,0,0),.036,.064,.102,BRIGHT,F,n=24,b=.004)
        ring((0,0,0),.029,.038,.104,PAPER,F,n=20,b=.002)
        for j in range(4):torus((0,.052,0),.04+.006*j,.0018,GILT,n=20,k=5)
