"""Snapmaker U1 mesh, authored at twice the hardware dimensions before island scaling.

Cabinet and mounted spools: https://www.snapmaker.com/snapmaker-u1/specs
Chamber and hotends: https://wiki.snapmaker.com/en/snapmaker_u1/troubleshooting/toolhead_replacement_guide
"""
from clay import *


# The published 730 mm clearance fits the island prop's existing 1.36 m envelope.
SCALE = 1.36 / 1.46
SILVER_SHELL = paint('d4d8da', 'enamel')
BRUSHED = paint('b0b7bc', 'metal')
GRAPHITE = paint('2c3035', 'plastic')
BLACK = paint('181b20', 'plastic')
STEEL = paint('606a75', 'metal')
YELLOW = paint('f4b52d', 'plastic')
PAPER_FLANGE = paint('a98b64', 'felt')
PLATE = paint('715a46', 'pei')
DOCK_X = [-.249, -.083, .083, .249]
DOCK_Z = -.365
HEAD_Y = .784
BED_Z = .074


def rim(pos, outer, opening, depth, colour, rot=I, offset=0., bevel=.003):
    """A single rolled frame with a real opening and a recessed inner edge."""
    w, h, r = outer
    iw, ih, ir = opening
    front = depth * .5
    b = bevel
    loops = [
        (w, h, r, 0., -front + b, 1., 0.),
        (w, h, r, 0., front - b, 1., 0.),
        (w-2*b, h-2*b, r-b, 0., front, 0., 1.),
        (iw+2*b, ih+2*b, ir+b, offset, front, 0., 1.),
        (iw, ih, ir, offset, front-b, -1., 0.),
        (iw, ih, ir, offset, -front+b, -1., 0.),
        (iw+2*b, ih+2*b, ir+b, offset, -front, 0., -1.),
        (w-2*b, h-2*b, r-b, 0., -front, 0., -1.),
    ]
    points, normals = [], []
    for width, height, radius, y, z, across, facing in loops:
        path = list(rounded(width, height, radius, 5))
        points.extend((x, py+y, z) for x, py, nx, ny in path)
        normals.extend((nx*across, ny*across, facing) for x, py, nx, ny in path)
    count = len(path)
    faces = []
    for level in range(len(loops)):
        following = (level+1) % len(loops)
        for i in range(count):
            j = (i+1) % count
            faces.append((level*count+i, level*count+j, following*count+j, following*count+i))
    with at(pos, rot):
        add(points, normals, faces, colour)


def chassis():
    rim((0,.053,-.004),(.831,.905,.047),(.728,.814,.037),.061,BLACK,F,bevel=.006)
    slab((0,.026,-.004),(.801,.025,.875),paint('333a44','metal'),.046,.007,n=5)
    for x in [-.351,.351]:
        for z in [-.366,.370]:
            cyl((x,.012,z),.044,.024,BLACK,n=20,top=.048)
    # The front pressing seats under the upper flange and wraps the narrower side panels.
    rim((0,.456,.439),(.840,.852,.041),(.652,.633,.018),.039,SILVER_SHELL,offset=-.080)
    rim((0,.376,.462),(.650,.629,.018),(.606,.582,.010),.014,BLACK,bevel=.002)
    small((.306,.379,.477),(.028,.127,.038),GRAPHITE,.007,.004)
    small((.309,.379,.4965),(.021,.101,.006),BLACK,.006,.0015)
    for y in [.095,.658]:
        small((-.308,y,.471),(.029,.029,.015),GRAPHITE,.004,.002)
        coin((-.309,y,.480),.005,.003,STEEL,n=10)
    # A black glass border sets back the right-hand touch display.
    small((.251,.799,.461),(.197,.132,.013),BLACK,.011,.003)
    label((-.217,.845,.461),'snapmaker',.024,BLACK,.174)
    part('Glass')
    small((0,.376,.4615),(.607,.583,.003),paint('9fb4bc','glass'),.010,.0005)
    part('Craft')
    # The upper rim is open, with the dark CoreXY hardware visible below the flange.
    rim((0,.878,-.001),(.838,.913,.041),(.727,.830,.023),.036,BLACK,F,offset=.016,bevel=.004)
    for x in [-.376,.376]:
        for z in [-.404,.397]:
            cyl((x,.897,z),.011,.004,STEEL,n=16)
            cyl((x,.900,z),.0049,.0015,BLACK,n=6,bevel=0)
    box((0,.457,-.465),(.819,.824,.033),SILVER_SHELL,.032,.009,n=6)
    small((0,.377,-.440),(.756,.622,.021),GRAPHITE,.029,.006)
    small((0,.765,-.442),(.746,.178,.014),GRAPHITE,.013,.003)
    # Rear power inlet, relief and cooling louvers.
    small((.286,.130,-.480),(.131,.090,.027),BLACK,.011,.004)
    small((.312,.130,-.495),(.060,.053,.008),GRAPHITE,.006,.002)
    small((.245,.133,-.495),(.024,.036,.007),STEEL,.003,.002)
    for row in range(7):
        small((-.058,.273+row*.021,-.482),(.337,.009,.006),BLACK,.003,.0014)
    panel_face = .417
    for side in [-1,1]:
        outward = ry(side*pi/2)
        box((side*(panel_face-.014),.460,-.013),(.902,.832,.028),SILVER_SHELL,.038,.007,outward,n=7)
        small((side*.387,.448,-.009),(.782,.757,.038),GRAPHITE,.023,.007,outward)
        # Thin oval seam and tapered perforations of the removable side covers.
        loop((side*(panel_face+.0006),.448,-.008),.437,.756,.213,.0017,STEEL,outward,n=11,k=4)
        for z, direction in [(-.120,1),(.125,-1)]:
            for row in range(9):
                for column in range(1+row//2):
                    cyl((side*(panel_face+.0004),.387+direction*row*.013,z+direction*column*.011),
                        .0035,.0032,BLACK,rot=outward@rx(pi/2),n=6,bevel=0)
        # Two side mounts and the dual filament feeder sit outside each panel.
        small((side*.442,.451,-.310),(.138,.121,.051),SILVER_SHELL,.023,.008,outward)
        small((side*.470,.453,-.312),(.113,.101,.022),GRAPHITE,.016,.005,outward)
        for i in [-1,1]:
            y = .451 + i*.027
            coin((side*.483,y,-.324),.009,.006,STEEL,outward,n=12)
            label((side*.483,y,-.291),str((1 if side < 0 else 3)+(i > 0)),.016,SILVER_SHELL,rot=outward)
        # Chamber lighting and the U1's circular extractor housing.
        small((side*.364,.489,.317),(.012,.579,.015),paint('e5edf4','glow'),.004,.002)
    inside = ry(pi/2)
    coin((-.354,.489,-.176),.111,.029,STEEL,inside,n=28)
    coin((-.335,.489,-.176),.094,.022,BLACK,inside,n=26)
    for j in range(-4,5):
        span = 2*sqrt(.089**2-(j*.016)**2)
        small((-.322,.489+j*.016,-.176),(span,.006,.004),GRAPHITE,.0025,.0013,inside)


def spool(slot):
    # Tools 1 and 2 are on the left, and tools 3 and 4 are on the right, bottom to top.
    side = -1 if slot < 2 else 1
    upper = slot % 2
    y = .232 + upper*.410
    z = .014 + upper*.054
    outward = ry(side*pi/2)
    # The spindle stays attached to the side panel when the reel is removed.
    coin((side*.424,y,z),.058,.022,GRAPHITE,outward,n=28)
    cyl((side*.494,y,z),.050,.137,STEEL,outward@rx(pi/2),n=28,top=.044)
    coin((side*.566,y,z),.049,.014,GRAPHITE,outward,n=24)
    coin((side*.577,y,z),.039,.016,BRUSHED,outward,n=28)
    ring((side*.585,y,z),.010,.021,.004,STEEL,outward,n=20)

    center = .509
    half_width = .062
    part(f'Spool{slot}', (side*center,y,z))
    for x in [.442,.576]:
        ring((side*x,y,z),.056,.193,.008,PAPER_FLANGE,outward,n=40,b=.002)
    # The white underpaint retains the baked shading when Glaze applies the reported color.
    filament = paint('ffffff', 'filament')
    profile = [(-half_width,.062,pi),(-half_width,.178,-pi/2)]
    for i in range(17):
        axial = -.061+i*.122/16
        profile.extend([(axial-.0007,.179,0),(axial+.0007,.177,0)])
    profile.extend([(half_width,.178,pi/2),(half_width,.062,pi),(-half_width,.062,pi)])
    reel = shop.current
    start = len(reel.pos)
    lathe((side*center,y,z),profile,filament,outward@rx(pi/2),36,False)
    tube(bezier((side*.473,y,.01+z-.169),(side*.472,y+.039,-.255),
                (side*.479,.422+upper*.053,-.245),(side*.478,.423+upper*.053,-.272),14),
         .0042,filament,6)
    # Use the same color bands across the winding and the strand leading to the feeder.
    for vertex in range(start,len(reel.pos)):
        across = .5 + (side*reel.pos[vertex].x-center)/(2*half_width)
        reel.uv[vertex] = (clamp(across,0.,.999),reel.uv[vertex][1])
    # Perforation marks and identification ink follow the removable reel.
    with at((side*.5825,y,z),outward):
        label((0,-.099,0),'snapmaker',.013,BLACK,.09)
        for i in range(4):
            a = (i+.5)*pi*.5
            small((.144*cos(a),.144*sin(a),-.0007),(.042,.013,.0045),
                  paint('6a5642','matte'),.006,.0015,rz(a+pi/2))
    part('Craft')


def toolhead(first):
    # The docking face carries three steel locating pads and a short row of
    # contacts. The first head's latch slides left. The others slide right.
    box((0,.021,-.023),(.146,.199,.129),GRAPHITE,.015,.008,n=4)
    small((0,.102,-.023),(.137,.040,.121),BLACK,.011,.004)
    small((0,.017,.038),(.143,.173,.020),BLACK,.009,.004)
    for x in [-.066,.066]:
        small((x,.009,.049),(.0042,.148,.004),YELLOW,.0013,.001)
    small((0,.085,.049),(.035,.022,.007),STEEL,.004,.0016)
    small((0,.085,.054),(.028,.012,.005),BLACK,.0025,.0012)
    for x in [-.009,0,.009]:
        coin((x,.086,.058),.0026,.003,YELLOW,n=10)
    for x,y in [(0,.060),(-.051,-.040),(.051,-.040)]:
        small((x,y,.049),(.023,.022,.005),BRUSHED,.0036,.0017)
        coin((x,y,.0535),.0065,.004,STEEL,n=14)
    small((-.037,-.009,.050),(.037,.013,.004),STEEL,.004,.0012)
    coin((-.049 if first else -.022,-.009,.054),.005,.005,BRUSHED,n=12)
    small((.008,-.008,.050),(.023,.019,.0045),STEEL,.003,.0015)
    small((.008,-.007,.054),(.015,.012,.004),BLACK,.002,.001)
    for y in [.031,-.069]:
        coin((-.050,y,.049),.008,.003,GRAPHITE,n=12)
    badge((.005,-.036,.0505),[(-.014,-.011),(.014,-.011),(0,.012)],.003,YELLOW)
    badge((.004,-.037,.0534),[(-.005,-.004),(.005,-.004),(.005,.001),
                               (.001,.005),(-.001,.004),(.001,.001),(-.005,.001)],.003,BLACK)
    small((-.049,.112,-.019),(.025,.014,.051),YELLOW,.005,.0025,rx(.28))
    # The rear blower, bottom air duct, silicone sock and metal nozzle move
    # with the same toolhead mesh when the carrier picks the head up.
    coin((0,.034,-.081),.043,.025,BLACK,ry(pi),n=22)
    ring((0,.034,-.095),.023,.042,.008,STEEL,ry(pi),n=22)
    for i in range(5):
        a = TAU*i/5
        small((.019*cos(a),.034+.019*sin(a),-.098),(.022,.006,.005),GRAPHITE,.0023,.0013,rz(a+.45))
    coin((0,.034,-.101),.012,.006,GRAPHITE,ry(pi),n=14)
    small((0,-.085,0),(.050,.035,.048),BLACK,.007,.004)
    cyl((0,-.105,0),.011,.022,paint('b8a587','metal'),n=10,top=.016)
    cyl((.013,.125,.009),.010,.020,GRAPHITE,n=16)
    small((-.012,.128,-.012),(.018,.022,.022),BLACK,.003,.002)


def tether_position(start, count, fraction):
    # The shader reads the fractional dye coordinate as position along the cable.
    mesh = shop.current
    for vertex in range(start, start+count):
        dye,finish = mesh.uv[vertex]
        mesh.uv[vertex] = (int(dye)+.125+.75*fraction,finish)


def docks():
    small((0,.796,-.437),(.691,.122,.050),BLACK,.019,.008)
    # Rear purge trough and four separate wipers below the parking pads.
    rim((0,.578,-.338),(.700,.152,.012),(.682,.129,.009),.097,BRUSHED,F,bevel=.003)
    slab((0,.526,-.338),(.692,.018,.146),BRUSHED,.013,.003,n=3)
    for i,x in enumerate(DOCK_X):
        small((x,.617,-.353),(.091,.104,.125),GRAPHITE,.008,.004)
        small((x,.668,-.321),(.066,.012,.054),BLACK,.004,.003)
        for tooth in range(6):
            small((x+(tooth-2.5)*.007,.673,-.311),(.004,.010,.026),STEEL,.0016,.001)
        pivot=(x,HEAD_Y,DOCK_Z)
        part(f'Dock{i}',pivot)
        with at(pivot):
            toolhead(i==0)
        # The paired milky filament tube and dark USB cable rise vertically
        # before looping over, with the two ends fixed at different sockets.
        part(f'Tube{i}',pivot)
        for dx,dz,colour,radius in [(0,0,paint('c9cbd1','plastic'),.006),
                                   (-.023,-.013,BLACK,.005)]:
            front=V((x+.013+dx,.927,DOCK_Z+.009+dz))
            back=V((x+.013+dx,.907,-.438+dz))
            peak=1.46-radius
            mid=V((front.x,peak,(front.z+back.z)*.5))
            up=bezier(front,(front.x,peak-.156,front.z),
                      (mid.x,peak,front.z-.006),mid,18)
            down=bezier(mid,(mid.x,peak,back.z+.007),
                        (back.x,peak-.156,back.z),back,18)
            path = up+down[1:]
            start = len(shop.current.pos)
            sides = 8
            tube(path,radius,colour,sides)
            for station in range(len(path)):
                tether_position(start+station*sides,sides,station/(len(path)-1))
            if dx==0:
                for station in [8,13,26,31]:
                    joint = path[station]
                    start = len(shop.current.pos)
                    small((joint.x-.011,joint.y,joint.z-.006),(.034,.014,.019),GRAPHITE,.003,.002)
                    tether_position(start,len(shop.current.pos)-start,station/(len(path)-1))
        part('Craft')
        cyl((x+.013,.899,-.438),.014,.023,GRAPHITE,n=16)
        small((x-.010,.900,-.452),(.023,.021,.025),BLACK,.004,.002)


def gantry():
    for side in [-1,1]:
        x=side*.343
        rod((x,.809,-.400),(x,.809,.396),.012,BRUSHED,n=14)
        small((side*.368,.803,-.006),(.016,.013,.734),BLACK,.004,.003)
        for z in [-.395,.393]:
            small((x,.804,z),(.076,.068,.059),GRAPHITE,.007,.003)
            cyl((x,.849,z),.021,.024,STEEL,n=18)
            cyl((x,.862,z),.014,.008,BLACK,n=14)
    gantry_z=.076
    part('Rails',(0,.801,gantry_z))
    for y in [.816,.733]:
        rod((-.344,y,gantry_z+.021),(.344,y,gantry_z+.021),.010,BRUSHED,n=16)
    for y in [.793,.758]:
        small((0,y,gantry_z+.033),(.681,.010,.009),BLACK,.004,.002)
    for side in [-1,1]:
        small((side*.343,.776,gantry_z+.008),(.070,.117,.092),GRAPHITE,.008,.005)
        cyl((side*.344,.839,gantry_z+.008),.017,.020,STEEL,n=16)
    part('Carriage',(0,HEAD_Y,gantry_z))
    with at((0,HEAD_Y,gantry_z)):
        box((0,-.006,.039),(.120,.201,.054),SILVER_SHELL,.021,.010,n=5)
        small((0,-.084,.0445),(.115,.049,.049),BRUSHED,.011,.005)
        coin((0,-.020,.066),.040,.005,STEEL,n=28)
        ring((0,-.020,.069),.032,.043,.006,BLACK,n=28)
        coin((0,-.020,.071),.030,.003,YELLOW,n=28)
        label((0,.041,.068),'snapmaker',.013,BLACK,.088)
    part('Craft')


def bed():
    # Three vertical Z lead screws support the stamped carriage beneath the
    # brushed aluminum heater and its separate, removable textured sheet.
    supports=[(-.331,.163),(.331,.163),(0.,-.292)]
    for x,z in supports:
        cyl((x,.379,z),.011,.581,STEEL,n=16)
        helix = [(x+.012*cos(TAU*i/8),.10+i*.0027,z+.012*sin(TAU*i/8)) for i in range(208)]
        tube(helix,.0024,BRUSHED,4)
        cyl((x,.099,z),.022,.041,BLACK,n=18)
        cyl((x,.675,z),.020,.037,GRAPHITE,n=18)
    part('Bed',(0,.115,BED_Z))
    with at((0,.115,BED_Z)):
        rim((0,-.048,0),(.608,.572,.023),(.436,.357,.021),.015,GRAPHITE,F,bevel=.003)
        for x,z in supports:
            local_z=z-BED_Z
            small((x*.905,-.047,local_z),(.076,.035,.071),GRAPHITE,.010,.005)
            cyl((x,-.048,local_z),.022,.041,BLACK,n=16)
        for x in [-.226,.226]:
            for z in [-.205,.205]:
                spring=[(x+.014*cos(TAU*j/10),-.042+j*.00084,z+.014*sin(TAU*j/10)) for j in range(25)]
                tube(spring,.0028,BRUSHED,6)
        slab((0,-.007,0),(.565,.025,.570),BRUSHED,.009,.003,n=5)
        # 280 mm plate with three notches at the dock side and a front pull tab.
        outline=[(-.280,.275),(-.280,-.285),(-.265,-.286)]
        for notch in [-.140,0.,.140]:
            outline.extend([(notch-.020,-.286),(notch-.005,-.270),
                            (notch+.004,-.270),(notch+.019,-.286)])
        outline.extend([(.271,-.286),(.280,-.281),(.280,.275),(.164,.275),
                        (.153,.300),(-.154,.300),(-.166,.275)])
        badge((0,.0055,0),[(x,-z) for x,z in outline],.003,PLATE,F)
        for x in [-.207,-.070,.070,.207]:
            slab((x,.0075,-.272),(.083,.0034,.005),paint('e6d8be','matte'),.002,.00045,n=3)
        label((0,.0088,.286),'PEI Coated Plate',.011,paint('ecdfc8','matte'),.190,F)
        label((0,.0088,0),'snapmaker',.033,paint('a98768','metal'),.225,F)
        label((.143,-.011,.288),'270 x 270 x 270 mm',.008,BLACK,.239)
    part('Craft')


def printer():
    chassis()
    for slot in range(4):
        spool(slot)
    docks()
    gantry()
    bed()
    for batch in shop.batches.values():
        batch.pos = [point*SCALE for point in batch.pos]
        batch.pivot *= SCALE


SIZE = (1.174*SCALE, .998*SCALE, 1.36)
