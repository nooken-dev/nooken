"""Bake the original harbour architecture in Blender background mode."""
from pathlib import Path
from math import sin, cos, pi
import bpy
from mathutils import Vector, Matrix

root = Path(__file__).resolve().parents[1] / 'assets'
bpy.ops.wm.read_factory_settings(use_empty=True)
materials={}
def material(name, color, surface=None, metallic=0, roughness=.76, tile=2):
    mat=bpy.data.materials.new(name)
    mat.use_nodes=True
    nodes=mat.node_tree.nodes
    link=mat.node_tree.links.new
    shader=nodes.get('Principled BSDF')
    shader.inputs['Base Color'].default_value=(*color,1)
    shader.inputs['Roughness'].default_value=roughness
    shader.inputs['Metallic'].default_value=metallic
    if surface:
        def tex(channel):
            node=nodes.new('ShaderNodeTexImage')
            node.image=bpy.data.images.load(str(root/'surfaces'/surface/(channel+'.jpg')),check_existing=True)
            if channel!='Diffuse': node.image.colorspace_settings.name='Non-Color'
            return node.outputs['Color']
        link(tex('Diffuse'),shader.inputs['Base Color'])
        normal=nodes.new('ShaderNodeNormalMap')
        link(tex('nor_gl'),normal.inputs['Color'])
        link(normal.outputs[0],shader.inputs['Normal'])
        channels=nodes.new('ShaderNodeSeparateColor')
        link(tex('arm'),channels.inputs[0])
        link(channels.outputs[1],shader.inputs['Roughness'])
        link(channels.outputs[2],shader.inputs['Metallic'])
    materials[name]=(mat,tile)

material('paving',(1,1,1),'cobblestone_floor_08',tile=3.3)
material('oak',(1,1,1),'weathered_brown_planks',tile=2.5)
material('lime',(1,1,1),'plaster_grey_04',tile=2.6)
material('ashlar',(1,1,1),'sandstone_blocks_05',tile=2.65)
material('roof',(1,1,1),'clay_roof_tiles_02',tile=2.1)
material('trim',(.33,.216,.121),roughness=.82)
material('bronze',(.47,.241,.083),metallic=.79,roughness=.36)
material('dark',(.046,.027,.014),metallic=.39,roughness=.53)
material('glass',(.018,.047,.052),metallic=.45,roughness=.16)
material('leather',(1,1,1),'brown_leather',tile=.47)
material('parchment',(.61,.5,.32),roughness=.86)

def vec(x,y,z):return Vector((x,-z,y))

# All dimensions, including texture scale, are in metres. The game uses +Y up.
def finish(obj,key,bevel=0):
    mat,tile=materials[key]
    obj.data.materials.append(mat)
    if bevel:
        mod=obj.modifiers.new('Worn edges','BEVEL')
        mod.width=bevel
        mod.segments=3
        mod.limit_method='ANGLE'
        mod.harden_normals=True
    return obj

# Assemble primitives into indexed batches, one mesh per finish.
batches={}
def solid(points,faces,key,bevel=0):
    verts,polys=batches.setdefault((key,bevel),([],[]))
    base=len(verts)
    verts.extend(points)
    for f in faces:polys.append([base+i for i in f])
def cube(pos,dim,key,bevel=.012,rot=None):
    x,y,z=pos; w,h,d=dim
    src=vec(x,y,z)
    local=[vec(a*w,b*h,c*d)/2 for c in (-1,1) for b in (-1,1) for a in (-1,1)]
    if rot is not None:local=[rot@v for v in local]
    solid([src+v for v in local],[(0,2,3,1),(4,5,7,6),(0,1,5,4),(2,6,7,3),(1,3,7,5),(0,4,6,2)],key,bevel)
def pole(a,b,r,key,top=None,n=24):
    p=vec(*a);q=vec(*b)
    direction=(q-p).normalized()
    u=direction.orthogonal().normalized()
    w=direction.cross(u).normalized()
    pts=[c+scale*(u*cos(i*2*pi/n)+w*sin(i*2*pi/n)) for c,scale in [(p,r),(q,top or r)] for i in range(n)]
    faces=[[i,(i+1)%n,(i+1)%n+n,i+n] for i in range(n)]+[list(range(n))[::-1],list(range(n,2*n))]
    solid(pts,faces,key,.0025)
def column(x,z,h):
    cube((x,.21,z),(.84,.42,.84),'ashlar',.027)
    cube((x,.463,z),(.895,.093,.895),'trim',.015)
    cube((x,.61,z),(.69,.225,.69),'ashlar',.014)
    pole((x,.66,z),(x,h-.26,z),.335,'lime',.285,20)
    for y,r,b in [(.719,.373,.088),(.81,.346,.06),(h-.43,.327,.06),(h-.32,.36,.086),(h-.203,.422,.158)]:
        pole((x,y,z),(x,y+b,z),r,'ashlar',n=24)
    cube((x,h-.012,z),(.96,.19,.96),'ashlar',.019)
def arch(a,b,z,y):
    r=(b-a)*.5
    center=(b+a)/2
    for i in range(21):
        t0=pi*(i+.012)/21;t1=pi*(i+.988)/21
        for inside,outside,d,key in [(r-.32,r+.106,.66,'ashlar'),(r+.104,r+.178,.69,'trim'),(r-.38,r-.31,.737,'trim')]:
            points=[vec(center+rad*cos(t),y+rad*sin(t),z+side*d*.5)
                    for side in (-1,1) for t,rad in [(t0,inside),(t0,outside),(t1,outside),(t1,inside)]]
            solid(points,[(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)],key,.009)
        t0=pi*i/21;t1=pi*(i+1)/21; o=r+.16
        pts=[vec(X,Y,z+s*.262) for s in (-1,1) for X,Y in
             [(center+o*cos(t0),y+o*sin(t0)),(center+o*cos(t0),5.84),(center+o*cos(t1),5.84),(center+o*cos(t1),y+o*sin(t1))]]
        solid(pts,[(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)],'lime')
    cube((center,y+r-.075,z+.011),(.278,.588,.912),'ashlar',.014)

cube((0,-.108,.11),(21.45,.205,18.19),'paving',.017)
cube((0,-1.08,.11),(21.22,1.95,18.04),'ashlar',.035)
for i in range(31):
    cube((0,-.091,8.98+i*.252),(5.65,.166,.244),'oak',.012)
for s in [-1,1]:
    for i in range(6):
        z=9.09+i*1.49
        pole((s*2.76,-2.12,z),(s*2.76,.68,z),.118,'oak')
        pole((s*2.76,.55,z),(s*2.76,.65,z),.126,'bronze')
        if i==5:continue
        for j in range(10):
            def point(t):return (s*2.76,.49-.185*sin(pi*t),z+t*1.49)
            pole(point(j/10),point((j+1)/10),.027,'trim',n=9)
columns=[-10,-6,-2,2,6,10]
for x in columns:column(x,-8.24,3.16)
for a,b in zip(columns,columns[1:]):
    arch(a,b,-8.24,3.16)
    cube(((a+b)/2,.317,-8.52),(b-a,.64,.54),'ashlar')
    cube(((a+b)/2,.684,-8.52),(b-a,.115,.61),'trim')
    for j in range(11):
        x=a+.81+.24*j
        pole((x,.74,-8.52),(x,1.053,-8.52),.014,'dark',n=10)
    pole((a,1.05,-8.52),(b,1.05,-8.52),.023,'bronze')
cube((0,5.77,-8.22),(21.05,.29,1.08),'ashlar',.03)
cube((0,5.996,-8.24),(21.27,.186,1.23),'roof',.023)
for s in [-1,1]:
    x=10.29*s
    cube((x,2.45,-3.21),(.43,4.9,10.13),'ashlar',.03)
    cube((x,4.94,-3.21),(.58,.18,10.22),'trim')
    cube((x,.43,5.61),(.52,.86,7.16),'ashlar')
    cube((x,.9,5.61),(.67,.114,7.16),'trim')
    cube((s*6.59,.35,9.024),(7.3,.74,.48),'ashlar')
    cube((s*6.59,.768,9.024),(7.42,.116,.64),'trim')
    for z in [-6.3,-2.85,.65]:
        column(s*8.09,z,3.73)
        cube((s*8.15,4.07,z),(4.54,.31,.277),'oak',.029)
    for x0 in [6.09,7.41,8.73,10.04]:
        cube((s*x0,4.37,-3.71),(.238,.248,9.56),'oak',.022)
    for j in range(17):
        cube((s*8.16,4.57,-7.98+j*.56),(4.38,.167,.553),'oak',.011)
    cube((s*8.16,4.762,-3.52),(4.48,.18,9.91),'roof')
    for z in [-6.66,-3.56,-.46]:
        for x0 in [6.28,9.77]:
            pole((s*x0,4.49,z),(s*x0,3.43,z),.013,'dark',n=9)
    for i in range(2):
        cube((s*(5.8+1.23*i),.024,-3.49),(1.75,.052,4.3),'oak',.012)
# Precision telescope on a tripod, linked to the browser.
x=-4.4;z=-3.3
for i in range(3):
    a=i*2*pi/3+.43
    end=(x+.59*cos(a),0,z+.59*sin(a))
    pole(end,(x,1.281,z),.042,'oak',.071,12)
    pole(end,(x+.54*cos(a),.113,z+.54*sin(a)),.054,'bronze')
pole((x,1.22,z),(x,1.51,z),.109,'bronze')
def scope(t):return (x+.61*t,1.52+.235*t,z-.755*t)
for a,b,r,key in [(-.82,-.57,.054,'dark'),(-.61,-.21,.077,'bronze'),(-.24,.71,.102,'leather'),
                    (.67,.89,.125,'bronze'),(.884,.912,.133,'dark'),(.91,.915,.116,'glass')]:
    pole(scope(a),scope(b),r,key,n=42)
for t in [-.589,-.33,-.234,.03,.52,.69]:
    pole(scope(t),scope(t+.036),.111,'bronze',n=42)
for (key,b), (verts,faces) in batches.items():
    me=bpy.data.meshes.new(key)
    me.from_pydata(verts,[],faces)
    me.update()
    ob=bpy.data.objects.new(key,me)
    bpy.context.scene.collection.objects.link(ob)
    finish(ob,key,b)
    ob.modifiers.new('Stable tangents','TRIANGULATE')
    uv=me.uv_layers.new(name='Surface')
    for poly in me.polygons:
        normal=poly.normal
        axis=max(range(3),key=lambda a:abs(normal[a]))
        axes=[(1,2),(0,2),(0,1)][axis]
        for corner in poly.loop_indices:
            v=me.vertices[me.loops[corner].vertex_index].co
            uv.data[corner].uv=(v[axes[0]]/materials[key][1],v[axes[1]]/materials[key][1])
bpy.ops.export_scene.gltf(filepath=str(root/'gallery.glb'),export_format='GLB',export_apply=True,export_animations=False,export_yup=True,export_tangents=True)
print('Gallery', (root/'gallery.glb').stat().st_size)
