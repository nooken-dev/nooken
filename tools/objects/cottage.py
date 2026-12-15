"""Two-metre cottage wall modules. All reveals and details are double-sided."""
from clay import *

PLASTER = paint('shell','stucco')
POST = paint('oak','grain_up')
TIDE = paint('main','grain_up')
TEAL = paint('shade','grain_up')
OPEN = .698
SPRING = 2.12


def ribbon(lower,upper,depth,c):
    """A solid arched course between two left-to-right lines in the XY plane."""
    count=len(lower)
    pts,norms,faces=[],[],[]
    for s in [-1,1]:
        base=len(pts)
        for j,(lo,hi) in enumerate(zip(lower,upper)):
            for x,y in [lo,hi]:
                pts.append((x,y,s*depth*.5));norms.append((0,0,s))
            if j:
                k=base+j*2
                q=(k-2,k,k+1,k-1)
                faces.append(q if s>0 else q[::-1])
    for line,s in [(lower,1),(upper,-1)]:
        base=len(pts)
        for j,(x,y) in enumerate(line):
            dx,dy=V(line[min(j+1,count-1)])-V(line[max(j-1,0)])
            for z in [-depth*.5,depth*.5]:
                pts.append((x,y,z));norms.append((dy*s,-dx*s,0))
            if j:
                k=base+j*2
                q=(k-2,k,k+1,k-1)
                faces.append(q if s>0 else q[::-1])
    for j,s in [(0,-1),(-1,1)]:
        base=len(pts)
        for x,y,z in [(*lower[j],-depth*.5), (*upper[j],-depth*.5),(*upper[j],depth*.5),(*lower[j],depth*.5)]:
            pts.append((x,y,z));norms.append((s,0,0))
        q=tuple(range(base,base+4))
        faces.append(q if s>0 else q[::-1])
    add(pts,norms,faces,c)


def arch_line(y,half,rise):
    return [(-half*cos(pi*i/28),y+rise*sin(pi*i/28)) for i in range(29)]


def arch_course(half,rise,spring,fanlight=False):
    inner=arch_line(spring,half,rise)
    outer=arch_line(spring,half+.099,rise+.092)
    crown=[(x,2.551) for x,_y in outer]
    ribbon(outer,crown,.109,PLASTER)
    ribbon(inner,outer,.141,OAK)
    for s in [-1,1]:
        z=s*.071
        path=[(x,y,z) for x,y in arch_line(spring,half+.035,rise+.037)]
        tube(path,.008,HONEY,n=7)
        # Tapered centre keystone.
        with at((0,spring+rise,z),ry(pi if s<0 else 0)):
            badge((0,.035,.002),[(-.053,-.039),(.053,-.039),(.072,.072),(-.072,.072)],.009,HONEY)
            seed(0,.045,.006,.079,BRASS)
    if fanlight:
        # Open transom with four radiating muntins and a small raised sun.
        box((0,spring+.02,0),(half*2+.021,.061,.125),OAK,.016,.008,n=3)
        for i in [1,2,3,4]:
            a=pi*i/5.
            rod((0,spring+.026,0),(half*cos(a),spring+rise*sin(a)+.012,0),.019,HONEY,n=10)
        coin((0,spring+.063,0),.071,.126,BRASS,n=20)
        for s in [-1,1]:coin((0,spring+.063,s*.063),.046,.014,MAIN,n=16)


def ends(pocket=False):
    # Narrow, rounded corner posts stay within the grid seam. A pocket needs
    # extra interior width for folded-away leaves on both sides.
    w=.034 if pocket else .099
    for s in [-1,1]:
        x=s*(1.-w*.5)
        box((x,1.32,0),(w,2.64,.16),POST,w*.486,.012,n=4)
        if not pocket:
            for f in [-1,1]:
                for y in [.782,2.207]:
                    coin((x,y,f*.079),.014,.002,BRASS,n=12)
    box((0,2.566,0),(1.925 if pocket else 1.84,.148,.152),OAK,.024,.009,n=4)
    box((0,2.496,0),(1.928 if pocket else 1.839,.056,.159),HONEY,.017,.006,n=3)


def wainscot():
    box((0,.261,0),(1.841,.522,.126),TEAL,.011,.006,n=2)
    for i in range(9):
        box(((i-4)*.201,.308,0),(.195,.409,.141),paint(TIDE,factor=1.-.043*(i%3)),.014,.004,n=2)
    box((0,.063,0),(1.841,.126,.154),BARK,.021,.011,n=3)
    box((0,.119,0),(1.837,.049,.156),HONEY,.017,.006,n=3)
    box((0,.536,0),(1.84,.096,.154),OAK,.016,.009,n=3)
    box((0,.552,0),(1.836,.023,.16),HONEY,.009,.004,n=3)


def wall():
    ends()
    box((0,1.521,0),(1.857,2.053,.111),PLASTER,.015,.007,n=3)
    wainscot()


def arch():
    ends()
    arch_course(OPEN,.284,SPRING)
    for s in [-1,1]:
        box((s*.852,1.286,0),(.145,2.545,.102),PLASTER,.012,.006,n=3)
        x=s*(OPEN+.05)
        box((x,1.064,0),(.1,2.127,.145),POST,.012,.006,n=3)
        box((s*(OPEN+.036),1.087,0),(.021,2.06,.159),paint('honey','grain_up'),.01,.003)
        for y in [.133,2.078]:
            box((s*.797,y,0),(.198,.104,.156),OAK,.018,.009,n=3)
            box((s*.786,y+.031,0),(.173,.031,.16),HONEY,.009,.004,n=3)
        box((s*.817,.053,0),(.232,.106,.148),BARK,.013,.006,n=3)
        for f in [-1,1]:
            coin((x,1.081,f*.079),.017,.003,BRASS,n=14)


def window():
    half=.655
    spring=2.013
    rise=.321
    ends()
    box((0,.675,0),(1.853,.409,.111),PLASTER,.014,.006,n=3)
    wainscot()
    arch_course(half,rise,spring,True)
    for s in [-1,1]:
        box((s*.843,1.675,0),(.187,1.724,.103),PLASTER,.008,.005,n=3)
        box((s*(half+.051),1.444,0),(.102,1.153,.141),POST,.013,.006,n=4)
        box((s*(half+.034),1.456,0),(.021,1.139,.157),paint('honey','grain_up'),.01,.003,n=3)
    box((0,.87,0),(1.617,.112,.152),OAK,.033,.009,n=4)
    box((0,.908,0),(1.649,.052,.16),HONEY,.022,.006,n=4)
    for x in [-.338,.338]:
        box((x,1.477,0),(.039,1.112,.082),SHELL,.014,.006,n=2)
    box((0,1.467,0),(.063,1.12,.106),HONEY,.014,.006,n=2)
    box((0,1.508,0),(1.33,.045,.096),SHELL,.014,.006,n=2)
    for f in [-1,1]:
        coin((0,1.489,.054*f),.039,.014,BRASS,n=18)
    part('Glass')
    box((0,1.647,0),(1.333,1.468,.006),paint('addadc','glass'),.009,.002,n=2)
    part('Craft')


def pocket(gate):
    h=.874 if gate else SPRING
    for s in [-1,1]:
        if gate:
            box((s*.979,h*.5,0),(.042,h,.153),POST,.013,.006,n=4)
            box((s*.849,.882,0),(.298,.093,.155),OAK,.028,.009,n=4)
            box((s*.841,.933,0),(.276,.074,.16),HONEY,.035,.011,n=4)
        for f in [-1,1]:
            with at((s*.837,0,f*.063),ry(pi if f<0 else 0)):
                box((0,h*.5,0),(.278,h,.015),POST,.015,.004,n=3)
                box((0,h*.512,.007),(.179,h*.713,.009),HONEY,.031,.002,n=4)
                box((0,h*.512,.01),(.127,h*.653,.004),paint('oak','grain_up'),.027,.002,n=3)
                for y in [.104,h-.096]:
                    small((0,y,.009),(.276,.087,.013),BARK,.011,.004)
                    for x in [-.087,.087]:
                        coin((x,y,.016),.014,.002,BRASS,n=12)
                seed(0,h*.55,.013,.057,BRASS)
    if not gate:
        ends(True)
        for s in [-1,1]:
            box((s*.88,2.332,0),(.171,.425,.116),PLASTER,.009,.005,n=3)
        arch_course(OPEN,.284,SPRING+.011,True)


def door(gate=False):
    pocket(gate)
    for side in [-1,1]:
        for i in range(3):
            x=side*(i+.5)*(OPEN/3.)
            z=(i-1)*.036
            name=('Left' if side==-1 else 'Right')+str(i)
            part(name,(x,0,z))
            with at((x,0,z)):
                if gate:gate_leaf(i)
                else:door_leaf(i,side)
    part('Craft')


def door_leaf(i,toward):
    # Each panel is under 33 mm deep including the relief, against a 36 mm
    # track pitch. Tall handles slide into the same cavity as their boards.
    # The rebated edges overlap the next leaf in projection, preventing
    # daylight from showing through a closed door at oblique camera angles.
    extra=.018 if i==0 else .030
    centre=toward*(.009 if i==0 else .003)
    box((centre,1.063,0),(.2322+extra,2.108,.018),TEAL,.007,.003,n=3)
    for side in [-1,1]:
        with at((0,0,side*.009),ry(pi if side<0 else 0)):
            for y,h in [(.574,.896),(1.562,.911)]:
                box((0,y,.0004),(.22,h,.006),TIDE,.017,.002,n=3)
                box((0,y,.0031),(.16,h-.101,.003),paint('main','grain_up',.799),.028,.001,n=4)
                box((0,y,.0045),(.118,h-.145,.002),TIDE,.024,.0008,n=3)
            for y in [.073,1.064,2.066]:
                box((0,y,.001),(.231,.064,.007),paint('main','wood',.871),.009,.002,n=2)
                for x in [-.077,.077]:
                    coin((x,y,.005),.012,.002,BRASS,n=10)
            if i==0:
                box((0,1.065,.004),(.096,.221,.004),BRASS,.043,.001,n=4)
                small((0,1.065,.006),(.038,.162,.003),BARK,.018,.001)
            if i==1:seed(0,1.613,.004,.069,SHELL)


def gate_leaf(i):
    top=[.863,.787,.741][i]
    # Round-topped enamel pickets are joined by an oak rail and ferrules.
    box((0,(top+.071)*.5,0),(.178,top-.071,.019),TIDE,.086,.006,n=5)
    for y in [.192,.572]:
        box((0,y,0),(.232,.113,.027),HONEY,.009,.003,n=3)
        for side in [-1,1]:
            coin((0,y,side*.014),.018,.003,BRASS,n=12)
    for side in [-1,1]:
        if i==0:seed(0,.74,side*.01,.102,SHELL,ry(pi if side<0 else 0))


RECIPES={
    'wall':(wall,(2.,.16,2.64)),
    'door':(door,(2.,.16,2.64)),
    'window':(window,(2.,.16,2.64)),
    'arch':(arch,(2.,.16,2.64)),
    'gate':(lambda:door(True),(2.,.16,.97)),
}
