"""Blender bake for Mossfall. Coordinates throughout the generators are Y-up metres."""
import bpy, math, random
from math import pi, sin, cos, sqrt
from mathutils import Vector, Matrix
from pathlib import Path

random.seed(1537)
uniform=random.uniform
out=Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
batches={}
parts={}
def vec(x,y,z):return Vector((x,-z,y))
def linear(x): return ((x/255+.055)/1.055)**2.4
def rgb(c):return tuple(linear(int(c[k:k+2],16)) for k in [0,2,4])+(1.,)
def part(name,pivot=(0,0,0)):
    global name_now
    name_now=name
    parts[name]=vec(*pivot)
def solid(vertices,faces,c,bevel=0,smooth=False):
    verts,polys,colors=batches.setdefault((name_now,bevel,smooth),([],[],[]))
    base=len(verts)
    verts.extend(vertices)
    colors.extend([rgb(c)]*len(vertices))
    polys.extend([base+i for i in f] for f in faces)
def box(pos,dim,c,b=.012,angle=0):
    r=Matrix.Rotation(-angle,3,'Y')
    center=vec(*pos)
    pts=[center+r@vec(x*dim[0],y*dim[1],z*dim[2])/2 for z in (-1,1) for y in (-1,1) for x in (-1,1)]
    solid(pts,[(0,2,3,1),(4,5,7,6),(0,1,5,4),(2,6,7,3),(1,3,7,5),(0,4,6,2)],c,b)
def rod(a,b,r,c,top=None,n=12):
    p=vec(*a);q=vec(*b)
    w=(q-p).normalized()
    u=w.orthogonal().normalized()
    v=w.cross(u)
    vertices=[o+scale*(u*cos(2*pi*i/n)+v*sin(2*pi*i/n)) for o,scale in [(p,r),(q,r if top==None else top)] for i in range(n)]
    faces=[[i,(i+1)%n,n+(i+1)%n,n+i] for i in range(n)]+[list(reversed(range(n))),list(range(n,n*2))]
    solid(vertices,faces,c)
def wire(pts,r,c,n=7):
    for a,b in zip(pts,pts[1:]):rod(a,b,r,c,n=n)
def loft(rows,c,n=28,ruffle=0):
    # y, x radius, depth radius, centre x, centre z
    vs=[]
    for y,rx,rz,x,z in rows:
        for i in range(n):
            t=i*2*pi/n
            k=1+ruffle*(sin(8*t)+sin(3*t+.7*y))
            vs.append(vec(x+rx*cos(t)*k,y,z+rz*sin(t)*k))
    m=len(rows)
    fs=[[i+j*n,i+(j+1)*n,(i+1)%n+(j+1)*n,(i+1)%n+j*n] for j in range(m-1) for i in range(n)]
    fs.extend([list(range(n)),list(reversed(range(n*(m-1),n*m)))])
    solid(vs,fs,c,smooth=True)
def orb(pos,dim,c,n=16):
    x,y,z=pos
    a,b,d=dim
    loft([(y+b*sin(t),a*cos(t),d*cos(t),x,z) for t in [-1.56+3.12*i/(n//2) for i in range(n//2+1)]],c,n)
def bake(name):
    layer=bpy.context.view_layer
    scene=bpy.context.scene
    bypart={}
    for (key,b,smooth),(v,f,colors) in batches.items():
        me=bpy.data.meshes.new('Loft')
        me.from_pydata([x-parts[key] for x in v],[],f)
        me.update()
        color=me.color_attributes.new('Dye','FLOAT_COLOR','POINT')
        color.data.foreach_set('color',[x for rgba in colors for x in rgba])
        me.color_attributes.active_color=color
        ob=bpy.data.objects.new('Loft',me)
        scene.collection.objects.link(ob)
        ob.location=parts[key]
        if smooth:
            me.polygons.foreach_set('use_smooth',[True]*len(f))
        if b:
            m=ob.modifiers.new('Battered edges','BEVEL')
            m.width=b;m.segments=3 if name=='rover' else 1;m.harden_normals=True
            m.limit_method='ANGLE'
            layer.objects.active=ob
            bpy.ops.object.modifier_apply(modifier=m.name)
        bypart.setdefault(key,[]).append(ob)
    for key,obs in bypart.items():
        bpy.ops.object.select_all(action='DESELECT')
        for ob in obs:ob.select_set(True)
        layer.objects.active=obs[0]
        if len(obs)>1:bpy.ops.object.join()
        ob=obs[0]
        ob.name=key
        mat=bpy.data.materials.new(key)
        mat.use_nodes=True
        nodes=mat.node_tree.nodes
        color=nodes.new('ShaderNodeVertexColor');color.layer_name='Dye'
        shader=nodes.get('Principled BSDF')
        mat.node_tree.links.new(color.outputs[0],shader.inputs['Base Color'])
        shader.inputs['Roughness'].default_value=.75
        ob.data.materials.append(mat)
    bpy.ops.export_scene.gltf(filepath=str(out/(name+'.glb')),export_format='GLB',export_apply=True,export_animations=False,export_yup=True,export_vertex_color='MATERIAL')
    print(name,(out/(name+'.glb')).stat().st_size)
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete()
    parts.clear();batches.clear()

# A stitched travelling coat, soft hood, rolled blanket and riveted satchel.
hide='693827'; dark='392332'; honey='D49345'; boot='623122'; brass='EFB356'; ink='302136'
coat='B3472B'; hood='A53621'; sea='119C9A'; mint='55E0C9'; seams='F4BB6C'; sole='311E24'
part('Body')
loft([(.40,.22,.169,0,0),(.45,.237,.18,0,0),(.64,.154,.136,0,0),(.84,.19,.167,0,0),(.91,.14,.13,0,0)],coat,32,.024)
loft([(.407,.224,.174,0,0),(.43,.236,.183,0,0)],honey,32,.024)
loft([(.55,.195,.162,0,0),(.613,.178,.148,0,0)],hide)
box((0,.575,-.162),(.085,.065,.035),brass,.009)
for i in [-1,1]:
    rod((i*.145,.58,-.09),(i*.115,.894,-.123),.028,hide)
    box((i*.137,.681,-.135),(.059,.048,.036),brass,.009)
    box((i*.186,.5,-.05),(.083,.13,.15),boot,.029)
for i in range(3):orb((0,.655+.075*i,-.154),(.014,.014,.014),brass,10)
part('Head',(0,.93,0))
loft([(.958,.22,.184,0,0),(1.007,.302,.252,0,.011),(1.11,.334,.30,0,.015),(1.294,.377,.35,-.024,.05),(1.404,.345,.34,-.063,.069),(1.50,.273,.255,-.111,.095),(1.552,.21,.16,-.158,.114),(1.56,.086,.083,-.25,.177),(1.565,.021,.028,-.34,.23)],hood,40,.009)
# Face recessed inside the hood
orb((0,1.206,-.218),(.287,.255,.127),dark,28)
orb((0,1.186,-.255),(.244,.219,.123),'CC7548',24)
for s in [-1,1]:
    orb((s*.103,1.184,-.368),(.026,.049,.017),'211729')
    orb((s*.102,1.203,-.385),(.008,.011,.004),'FFF6C5',10)
    orb((s*.153,1.126,-.35),(.04,.015,.007),'B85332')
for r,c,y in [(.035,'7E2E20',-.261),(.022,'DA7732',-.279),(.007,brass,-.302)]:
    wire([(.279*cos(a),1.21+.246*sin(a),y+.10*cos(a)**2) for a in [i*pi/24 for i in range(49)]],r,c)
for i in range(5):
    orb((.08*(i-2),1.373-.025*abs(i-2),-.313),(.057,.065+(i%2)*.035,.04),'45272C')
wire([(0,.998,.24),(-.007,1.117,.316),(-.04,1.294,.406),(-.064,1.404,.41),(-.119,1.497,.35),(-.161,1.55,.278),(-.338,1.565,.235)],.007,'752515')
for j in range(13):
    t=j/13
    y=1.065+.305*t;z=.284+.131*sin(1.52*t)
    rod((-.016-.05*t,y,z),(.013-.05*t,y+.012,z+.005),.0036,'E98C54',n=5)
part('Wrap')
for y,r,z,c in [(.863,.247,.211,'096464'),(.905,.285,.226,sea),(.95,.30,.235,'128882'),(.994,.308,.242,'26B3A2')]:
    loft([(y-.046,r-.033,z-.039,0,0),(y-.017,r,z,0,0),(y+.025,r+.006,z+.019,0,0),(y+.052,r-.021,z-.01,0,0)],c,36,.009)
orb((-.236,.92,.155),(.099,.093,.119),sea)
part('Pack',(0,.85,0))
box((0,.673,.213),(.434,.409,.25),'572F20',.065)
box((0,.668,.245),(.416,.38,.224),'99401E',.06)
box((0,.732,.333),(.414,.194,.082),'BB4822',.035)
box((0,.545,.334),(.368,.135,.073),'A7461D',.028)
box((0,.547,.372),(.276,.087,.026),'CE622B',.012)
box((0,.718,.379),(.086,.086,.02),brass,.01,pi/4)
box((0,.718,.392),(.052,.052,.01),'59332A',.005,pi/4)
for s in [-1,1]:
    x=s*.137
    box((x,.679,.383),(.038,.34,.026),hide,.008)
    box((x,.65,.398),(.056,.061,.016),brass,.007)
    box((x,.651,.407),(.032,.034,.008),hide,.002)
    for i in range(4):orb((x,.704+.019*i,.397),(.004,.004,.003),honey,8)
    rod((s*.213,.529,.21),(s*.213,.711,.21),.064,hide,n=20)
    rod((s*.213,.67,.21),(s*.213,.7,.21),.066,brass,n=20)
    rod((s*.213,.706,.21),(s*.213,.734,.21),.041,'387173',n=16)
rod((-.278,.858,.27),(.278,.858,.27),.093,'D1924D',n=28)
for s in [-1,1]:
    x=s*.278
    rod((x,.858,.27),(x*1.021,.858,.27),.081,'865031',n=28)
    wire([(x*1.027,.858+(.008+.0046*t)*cos(t),.27+(.008+.0046*t)*sin(t)) for t in [k*.36 for k in range(38)]],.006,'E6AC5E')
    rod((s*.113,.858,.27),(s*.153,.858,.27),.098,hide,n=28)
    box((s*.132,.867,.368),(.05,.053,.018),honey,.007)
for s,suffix in [(-1,'L'),(1,'R')]:
    x=s*.123
    part('Thigh'+suffix,(x,.484,0))
    loft([(.24,.076,.079,x,0),(.31,.098,.105,x,0),(.41,.106,.117,x,0),(.483,.086,.092,x,0)],'45313A',20)
    part('Shin'+suffix,(x,.278,0))
    rod((x,.087,0),(x,.302,0),.066,'52333A',.077,20)
    box((x,.054,-.035),(.184,.078,.274),sole,.031)
    box((x,.099,-.031),(.183,.116,.256),boot,.041)
    rod((x,.094,0),(x,.223,0),.082,boot,.091,20)
    for y,r,h,c in [(.139,.084,.027,'89432A'),(.204,.098,.044,'85472B'),(.235,.098,.019,'C07E41')]:
        rod((x,y,0),(x,y+h,0),r,c,n=20)
    box((x+s*.083,.154,0),(.024,.038,.052),brass,.006)
    x=s*.231
    part('Sleeve'+suffix,(x,.826,0))
    loft([(.556,.063,.067,x*1.27,0),(.644,.081,.084,x*1.2,0),(.79,.099,.097,x,0),(.859,.064,.061,x,0),(.866,.031,.031,x,0)],coat,20,.03)
    rod((x*1.24,.57,0),(x*1.16,.635,0),.083,'DD7331',n=20)
    rod((x*1.21,.583,0),(x*1.2,.604,0),.084,'FFC35C',n=20)
    part('Glove'+suffix,(x*1.22,.58,0))
    rod((x*1.3,.476,-.047),(x*1.24,.588,0),.064,hide,.074,20)
    orb((x*1.32,.455,-.061),(.063,.074,.066),'4B2721')
    orb((x*1.17,.475,-.102),(.034,.045,.037),hide)
bake('rover')

# Mill and cottages. Each course of stone, scalloped shingle and timber is individual.
wood='72402A';wood2='93512D';rim='B4723F';deep='452937';light='FFBB43'
stone=['B59B7C','AF9984','988574','ACA18D','AD8971','98847B']
rock=['6D6664','887F76','998679','837678']
def facade(x,y,z,width,height,door=False):
    r=width/2
    bottom=y-height/2
    top=y+height/2-r
    part('Masonry')
    box((x,(bottom+top)/2,z),(width+.12,top-bottom,.15),deep,.025)
    for s in [-1,1]:
        box((x+s*(r+.074),(bottom+top)/2,z+.077),(.13,top-bottom+.07,.19),wood,.022)
        if door:
            for i in range(4):box((x+s*(r+.2),bottom+(i+.5)*(top-bottom)/4,z+.06),(.26,(top-bottom)/4-.01,.25),random.choice(stone),.028)
    for i in range(11):
        t=pi*(i+.5)/11
        box((x+(r+.067)*cos(t),top+(r+.067)*sin(t),z+.071),(.17,(r+.06)*.28,.205),wood,.02,t)
        if door:box((x+(r+.239)*cos(t),top+(r+.239)*sin(t),z+.06),(.24,(r+.239)*.278,.255),random.choice(stone),.027,t)
    rod((x,top,z-.02),(x,top,z+.06),r+.055,deep,n=30)
    part('Glow')
    rod((x,top,z+.065),(x,top,z+.075),r,light,n=32)
    box((x,(bottom+top)/2,z+.077),(width,top-bottom,.022),light,.003)
    part('Masonry')
    for dx in [0,-.58,.58]:
        h=top-bottom+sqrt(1-dx**2)*r
        box((x+dx*r,bottom+h/2,z+.111),(.043,h,.078),wood,.007)
    for dy in [0,.62]:
        box((x,top-(top-bottom)*dy,z+.118),(width+.08,.063,.084),wood,.007)
    box((x,bottom,z+.085),(width+.36,.127,.34),rim,.018)
    if door:
        for i in range(7):
            box((x+width*((i+.5)/7-.5),bottom+.593,z+.13),(width/7-.008,1.26,.085),random.choice([wood,wood2,'824328']),.008)
        for h in [.11,.96,1.218]:
            box((x,bottom+h,z+.18),(width,.095,.07),wood,.01)
            for s in [-1,1]:orb((x+s*(r-.106),bottom+h,z+.234),(.025,.025,.016),brass,8)
        orb((x+.357,bottom+.847,z+.201),(.055,.055,.055),brass)
        for i in range(2):
            box((x,bottom-.105*i-.085,z+.32+.23*i),(width+.61,.165,.59),random.choice(rock),.035)
    else:
        for s in [-1,1]:
            for i in range(2):box((x+s*(r+.257+.142*i),y-.08,z-.041),(.139,height*.72,.103),wood2,.015)
            for k in [-1,1]:box((x+s*(r+.325),y-.08+k*.243,z+.035),(.35,.067,.077),wood,.009)
def lamp(x,y,z):
    part('Masonry')
    box((x,y+.454,z-.165),(.108,.116,.548),wood,.018)
    rod((x,y+.43,z),(x,y+.215,z),.024,deep)
    rod((x,y+.181,z),(x,y+.301,z),.226,deep,.057,6)
    rod((x,y-.21,z),(x,y-.166,z),.153,deep,.204,6)
    for i in range(6):
        t=i*pi/3
        rod((x+.164*cos(t),y-.19,z+.164*sin(t)),(x+.164*cos(t),y+.209,z+.164*sin(t)),.014,wood,n=6)
    part('Glow')
    rod((x,y-.17,z),(x,y+.19,z),.15,'FFD45E',n=12)
    part('Masonry')
def cottage(blueroof):
    part('Masonry')
    box((0,1.33,0),(4.95,3.12,3.96),'CBA375',.05)
    for i in range(11):
        h=5.27-abs(i-5)*.40
        box(((i-5)*.44,(h+2.59)/2,0),(.44,h-2.59,3.98),['B07845','AC7042','BB824E'][i%3],.015)
    for s in [-1,1]:
        for i in range(8):
            for j in range(8):
                x=(j-3.5)*.619
                box((x,.17+i*.34,s*1.976),(.61,.33,.17),random.choice(rock if i<2 else stone),.023)
            for j in range(6):
                box((s*2.445,.17+i*.34,(j-2.5)*.657),(.17,.331,.65),random.choice(rock if i<2 else stone),.022)
        for x in [-2.436,-.315,2.436]:
            box((x,1.378,s*2.053),(.218,2.96,.207),wood,.022)
        for x in [-2.436,2.436]:
            box((x,-.049,s*2.023),(.376,.727,.348),random.choice(rock),.024)
            box((x,2.986,s*2.31),(.244,.23,.85),wood2,.016)
            box((x*.802,2.418,s*2.127),(1.285,.157,.121),wood,.018,-.673*(1 if x>0 else -1))
        for y in [.304,2.757]:
            box((0,y,s*2.063),(5.358,.209,.203),wood,.025)
            box((s*2.509,y,0),(.183,.221,4.277),wood,.023)
        box((s*2.505,1.55,0),(.178,2.852,.235),wood,.022)
        for z in [-.968,.968]:
            part('Glow')
            box((s*2.54,1.656,z),(.072,1.041,.88),light,.014)
            part('Masonry')
            for dz in [-.46,0,.46]:
                box((s*2.618,1.65,z+dz),(.115,1.264,.096),wood,.012)
            for dy in [-.575,.015,.575]:
                box((s*2.618,1.65+dy,z),(.161,.113,1.157),wood,.012)
    facade(.817,1.256,2.103,1.172,2.256,True)
    facade(-1.266,1.602,2.102,1.012,1.31)
    facade(0,3.75,2.031,.816,1.122)
    lamp(1.992,2.103,2.591)
    lamp(-2.043,2.016,2.591)
    roof=['326070','345F69','41747B','528485','2A505F','284762'] if blueroof else ['A5472C','B25930','D97739','BA5A2C','C35328','8E3B2A']
    for s in [-1,1]:
        box((s*1.459,4.19,0),(4.238,.197,5.4),deep,.018,-s*.757)
        for i in range(11):
            x=(10-i)*.282+.097
            y=5.745-x*.935
            for j in range(14):
                z=(j-6.5)*.377+((i%2)*.039)
                box((s*x,y+uniform(-.026,.026),z),(.59,.124,.368),random.choice(roof),.034,-s*(.69+uniform(-.022,.022)))
        for z in [-2.72,2.72]:
            box((1.485*s,4.288,z),(4.35,.269,.224),wood,.025,-s*.752)
            box((1.499*s,4.357,z+.101),(4.353,.067,.096),rim,.012,-s*.752)
            for i in range(5):
                x=.297+i*.565
                rod((x*s,5.655-x*.94,z+.112),(x*s,5.655-x*.94,z+.166),.036,honey,n=9)
        box((s*2.996,2.856,0),(.23,.232,5.773),wood,.023)
    for i in range(14):
        rod((0,5.68,-2.798+i*.402),(0,5.68,-2.419+i*.402),.194,random.choice(roof),n=9)
    for i in range(10):
        x=-1.732
        box((x,4.07+.172*i,-.816),(.586,.167,.585),random.choice(stone),.023)
    box((-1.732,5.797,-.816),(.791,.196,.791),random.choice(rock),.03)
    bake('mill' if blueroof else 'lodge')
cottage(True)
cottage(False)
part('Wheel')
for s in [-1,1]:
    for i in range(20):
        t=pi*i/10
        for r,h,c in [(1.411,.231,wood),(1.535,.052,honey)]:
            box((r*cos(t),r*sin(t),s*.351),(h,r*.318,.143),c,.016,t)
        if i%2==0:
            box((.693*cos(t),.693*sin(t),s*.345),(1.39,.132,.119),wood2,.012,t)
            rod((1.422*cos(t),1.422*sin(t),s*.41),(1.422*cos(t),1.422*sin(t),s*.454),.036,'C59C62',n=8)
        if s==1:box((1.51*cos(t),1.51*sin(t),0),(.348,.068,.81),wood2,.012,t)
rod((0,0,-.898),(0,0,.513),.217,wood,n=20)
rod((0,0,.453),(0,0,.505),.246,brass,n=20)
bake('wheel')

