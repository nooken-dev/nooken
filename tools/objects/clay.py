"""Smooth-profile, colour-batched mesh construction for the Puffin Bay collection.

Everything is authored in metres, Y up and Z toward the camera. Vertices are stored
relative to their moving part's pivot. The runtime needs one opaque draw per part.
Blender handles custom-normal meshes, triangulation, and compressed corner colours.
"""
import math
from math import pi, sin, cos, radians, sqrt, atan2
from collections import defaultdict
from contextlib import contextmanager
from pathlib import Path
import random
import bpy
from mathutils import Vector as V, Matrix as M
from mathutils.bvhtree import BVHTree


OUT = Path(__file__).resolve().parents[2] / 'island' / 'objects' / 'meshes'
OUT.mkdir(parents=True, exist_ok=True)
TAU = 2*pi
I = M.Identity(3)
F = M.Rotation(-pi/2, 3, 'X')
RIGHT = M.Rotation(pi/2, 3, 'Y')
LEFT = M.Rotation(-pi/2, 3, 'Y')
EMPTY = V((0.,0.,0.))
SEED = random.Random(37)
def rx(a): return M.Rotation(a,3,'X')
def ry(a): return M.Rotation(a,3,'Y')
def rz(a): return M.Rotation(a,3,'Z')
def blu(v): return (v.x, -v.z, v.y)
def clamp(f,a=0.,b=1.): return min(b,max(a,f))

# Dye slots become uniforms so switching palettes does not load or modify meshes.
PALETTE = 'fixed oak honey bark shell main shade accent pop porcelain ink fabric weave brass trim key1 key2 key3 legend1 legend2 legend3'.split()
FINISH = 'matte wood grain_up textile brass plastic glow ceramic metal rubber glass enamel grain_z felt spectrum quilt rug stucco shingle pei filament'.split()
def paint(col, finish=None, factor=1.):
    if isinstance(col,tuple):
        key,k,mult=col
        return key, (finish or k), factor*mult
    return col,(finish or 'matte'),factor

def rgb(col):
    if col in PALETTE:
        return (1.,1.,1.),PALETTE.index(col)
    value=col.lstrip('#')
    if len(value)==3: value=''.join(letter*2 for letter in value)
    def linear(hex2):
        c=int(hex2,16)/255.
        return c/12.92 if c<=.04045 else ((c+.055)/1.055)**2.4
    return tuple(linear(value[i:i+2]) for i in (0,2,4)), 0

OAK=paint('oak','wood')
HONEY=paint('honey','wood')
BARK=paint('bark','grain_up')
BRASS=paint('brass','brass')
SHELL=paint('shell','plastic')
MAIN=paint('main','enamel')
SHADE=paint('shade','plastic')
ACCENT=paint('accent','enamel')
POP=paint('pop','plastic')
TRIM=paint('trim','enamel')
INK=paint('ink','rubber')
CERAMIC=paint('porcelain','ceramic')
FABRIC=paint('fabric','textile')
WEAVE=paint('weave','textile')
GLOW=paint('f5bb5b','glow')
SEA=paint('71e8c1','glow')
SLATE=paint('343342','rubber')
SILVER=paint('b5bbbc','metal')
WHITE='fff2d6'

class Batch:
    def __init__(self, name, pivot):
        self.name=name
        self.pivot=V(pivot)
        self.pos,self.normal,self.col,self.uv,self.faces=[],[],[],[],[]
    def add(self,pts,norms,faces,colour):
        key,finish,factor=paint(colour)
        colour,slot=rgb(key)
        shade=tuple(clamp(c*factor) for c in colour)
        uv=(slot+.25, .75-FINISH.index(finish))
        count=len(self.pos)
        self.pos.extend(pts)
        self.normal.extend(norms)
        self.faces.extend(tuple(k+count for k in f) for f in faces)
        self.col.extend([shade]*len(pts))
        self.uv.extend([uv]*len(pts))

class Workshop:
    def reset(self,kind,size):
        self.kind=kind
        self.size=size
        self.batches={}
        self.org=EMPTY
        self.rot=I
        self.part('Craft')
        SEED.seed(kind)
    def part(self,key,pivot=(0,0,0)):
        if key not in self.batches: self.batches[key]=Batch(key,pivot)
        self.current=self.batches[key]
    @contextmanager
    def at(self,o=(0,0,0),r=I):
        org,rot=self.org,self.rot
        self.org=org+rot@V(o)
        self.rot=rot@r
        try:yield
        finally:self.org,self.rot=org,rot
    def add(self,pts,norms,faces,c):
        self.current.add([self.org+self.rot@V(p) for p in pts],[(self.rot@V(n)).normalized() for n in norms],faces,c)
    def fit(self):
        """Trim a free-standing silhouette to its catalogue bounds. Also
        transform pivots and inverse-transpose the normals on each moving part."""
        w,d,h=self.size
        target=V((w,h,d))
        coords=[p for b in self.batches.values() for p in b.pos]
        lo=V([min(p[axis] for p in coords) for axis in range(3)])
        hi=V([max(p[axis] for p in coords) for axis in range(3)])
        scale=V([target[i]/(hi[i]-lo[i]) for i in range(3)])
        if max(abs(s-1) for s in scale)>.1:
            raise ValueError(f'{self.kind} is out of scale, required factor: {scale}')
        transform=M.Diagonal(scale)
        shift=V((-w*.5,0,-d*.5))-transform@lo
        normal=transform.inverted().transposed()
        for b in self.batches.values():
            b.pos=[transform@p+shift for p in b.pos]
            b.normal=[(normal@n).normalized() for n in b.normal]
            if b.name!='Craft':
                b.pivot=transform@b.pivot+shift

    def bake(self,with_ao=True):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        scene=bpy.context.scene
        w,d,h=self.size
        coords=[p for b in self.batches.values() for p in b.pos]
        actual=([min(p[i] for p in coords) for i in range(3)],
                [max(p[i] for p in coords) for i in range(3)])
        errors=[round(real-expected,5) for real,expected in zip(actual[0]+actual[1],[-w/2,0,-d/2,w/2,h,d/2])]
        if max(abs(x) for x in errors)>.003:
            print('BOUNDS',self.kind,errors,flush=True)
        if with_ao:
            # Bake soft occlusion on geometry in each articulated piece. Recipients
            # of lower light are darker and slightly warmer even on simpler GPUs.
            golden=pi*(3.-sqrt(5.))
            rays=[]
            for i in range(31):
                y=(i+.5)/31*2-1
                r=sqrt(1-y*y)
                rays.append(V((r*cos(i*golden),y,r*sin(i*golden))))
            max_dist=min(.28,max(w,d,h)*.205)
            offset=max(.00035,max_dist*.004)
            for batch in self.batches.values():
                if batch.name in ['Glass','Window']: continue
                tree=BVHTree.FromPolygons(batch.pos,batch.faces)
                positions=batch.pos
                for k,(p,n) in enumerate(zip(positions,batch.normal)):
                    origin=p+n*offset
                    amount,total=0.,0.
                    for ray in rays:
                        dot=n.dot(ray)
                        if dot<.025: continue
                        total+=dot
                        _hit,face,_idx,distance=tree.ray_cast(origin,ray,max_dist)
                        # Ignore rays which start inside another shell. A
                        # concealed face centre must not darken exposed corners.
                        if distance is not None and face.dot(ray)<0.:
                            amount+=dot*(1.-distance/max_dist)**2
                    ao=min(.72,amount/max(total,.01)*.94)
                    sky=.954+.046*p.y/h
                    r,g,b=batch.col[k]
                    batch.col[k]=(r*(1.-ao*.90)*sky,g*(1.-ao*.96)*sky,b*(1.-ao)*sky)
        mat=bpy.data.materials.new('Glaze')
        mat.use_nodes=True
        source=mat.node_tree.nodes.new('ShaderNodeVertexColor')
        source.layer_name='Dye'
        dest=mat.node_tree.nodes.get('Principled BSDF')
        mat.node_tree.links.new(source.outputs['Color'],dest.inputs['Base Color'])
        for batch in self.batches.values():
            mesh=bpy.data.meshes.new(batch.name+'Mesh')
            mesh.from_pydata([blu(v-batch.pivot) for v in batch.pos],[],batch.faces)
            mesh.update()
            mesh.polygons.foreach_set('use_smooth',[True]*len(batch.faces))
            mesh.normals_split_custom_set_from_vertices([blu(n) for n in batch.normal])
            uv=mesh.uv_layers.new(name='Finish')
            uv.uv.foreach_set('vector',[v for loop in mesh.loops for v in batch.uv[loop.vertex_index]])
            col=mesh.color_attributes.new('Dye','FLOAT_COLOR','POINT')
            col.data.foreach_set('color',[v for c in batch.col for v in (*c,1.)])
            mesh.color_attributes.active_color=col
            mesh.materials.append(mat)
            ob=bpy.data.objects.new(batch.name,mesh)
            scene.collection.objects.link(ob)
            ob.location=blu(batch.pivot)
        folder = OUT.parent.parent / 'plugins' / 'snapmaker' / 'assets' if self.kind == 'printer' else OUT
        folder.mkdir(parents=True, exist_ok=True)
        path = folder / (self.kind + '.glb')
        bpy.ops.export_scene.gltf(filepath=str(path),export_format='GLB',export_animations=False,
            export_vertex_color='MATERIAL',export_texcoords=True,export_normals=True,
            export_yup=True,export_apply=False)
        print('BAKED',self.kind,len(coords),'points',
              sum(sum(len(face)-2 for face in b.faces) for b in self.batches.values()),'tri',
              path.stat().st_size//1024,'KiB',flush=True)
shop=Workshop()
at=shop.at
part=shop.part
add=shop.add

def rounded(w,h,r,n):
    """Counterclockwise perimeter and unit outward normal at each point."""
    r=min(r,(w-.00002)/2,(h-.00002)/2)
    for k in range(4):
        cx=(w/2-r)*(1 if k in (0,3) else -1)
        cy=(h/2-r)*(1 if k in (0,1) else -1)
        for j in range(n+1):
            a=(k+j/n)*pi/2
            ca,sa=cos(a),sin(a)
            yield cx+ca*r,cy+sa*r,ca,sa

def box(pos,size,c,r=None,b=None,rot=I,n=3,steps=2,taper=1):
    """Cushioned rounded-rectangle prism with independent corner and edge radii.
    At rotation F the XY face is the horizontal work surface; use slab instead."""
    w,h,d=size
    if r is None:r=.14*min(w,h)
    r=min(r,.49999*min(w,h))
    if b is None:b=min(d*.21,r*.60,.015)
    b=min(b,.4999*d,r*.999)
    if min(w,h,d,r,b)<=0:raise ValueError((pos,size,c,r,b))
    path=list(rounded(w,h,r,n))
    large=min(w,h)>.31 and max(w,h)>.57
    if large:
        # Extra samples along long straight edges localise the soft contact
        # lighting around corners, instead of drawing it across entire panels.
        expanded=[]
        for i,p in enumerate(path):
            expanded.append(p)
            x,y,nx,ny=p
            u,v,_,_=path[(i+1)%len(path)]
            spans=math.ceil(math.hypot(x-u,y-v)/.217)
            for j in range(1,spans):
                t=j/spans
                expanded.append((x+(u-x)*t,y+(v-y)*t,nx,ny))
        path=expanded
    m=len(path)
    rows=[]
    for j in range(steps+1):
        angle=(j/steps-1.)*pi/2
        rows.append((-d/2+b+sin(angle)*b,b*(1.-cos(angle)),cos(angle),sin(angle)))
    for j in range(steps+1):
        angle=j/steps*pi/2
        rows.append((d/2-b+sin(angle)*b,b*(1.-cos(angle)),cos(angle),sin(angle)))
    pts,norms,faces=[],[],[]
    for j,(z,inset,cosa,sina) in enumerate(rows):
        scale=1.+(taper-1.)*(z/d+.5)
        for x,y,nx,ny in path:
            pts.append(((x-inset*nx)*scale,(y-inset*ny)*scale,z))
            norms.append((nx*cosa,ny*cosa,sina-(taper-1.)*(x*nx+y*ny)*cosa/d))
        if j>0:
            for i in range(m):
                p=(j-1)*m+i;q=(j-1)*m+(i+1)%m
                faces.append((p,q,q+m,p+m))
    # A centre vertex also gives ambient occlusion somewhere to interpolate from.
    for end in [0,1]:
        ci=len(pts)
        pts.append((0,0,d*(end-.5)));norms.append((0,0,2*end-1))
        v=end*(len(rows)-1)*m
        if large:
            for scale in [.852,.566]:
                lower=len(pts)
                for i in range(m):
                    x,y,z=pts[v+i]
                    factor=scale if scale>.8 else scale/.852
                    pts.append((x*factor,y*factor,z))
                    norms.append((0,0,end*2-1))
                    k=(i+1)%m
                    face=(v+i,v+k,lower+k,lower+i)
                    faces.append(face if end else tuple(reversed(face)))
                v=lower
        for i in range(m):
            b0=v+i
            b1=v+(i+1)%m
            faces.append((ci,b0,b1) if end else (ci,b1,b0))
    with at(pos,rot):add(pts,norms,faces,c)

def slab(pos,size,c,r=None,b=None,rot=I,n=3,steps=2,taper=1):
    """Horizontal rounded box. Dimensions and offsets in world XYZ."""
    w,h,d=size
    box(pos,(w,d,h),c,r,b,rot@F,n,steps,taper)

def small(pos,size,c,r=None,b=None,rot=I):
    box(pos,size,c,r,b,rot,2,1)

def lathe(pos,profile,c,rot=I,n=24,cap=True):
    """Profile ordered from bottom to top as (height,radius) or (height,radius,normal_angle).
    The normal angle is measured from the horizontal."""
    pts,norms,faces=[],[],[]
    for j,row in enumerate(profile):
        y,r=row[:2]
        if len(row)==3:angle=row[2]
        else:
            low=profile[max(j-1,0)]
            high=profile[min(j+1,len(profile)-1)]
            angle=atan2(low[1]-high[1],high[0]-low[0])
        for i in range(n):
            a=TAU*i/n
            pts.append((cos(a)*r,y,-sin(a)*r))
            norms.append((cos(a)*cos(angle),sin(angle),-sin(a)*cos(angle)))
        if j>0:
            for i in range(n):
                lo=(j-1)*n+i
                hi=(j-1)*n+(i+1)%n
                faces.append((lo,hi,hi+n,lo+n))
    if cap:
        for end in [0,1]:
            row=profile[end*(len(profile)-1)]
            base=len(pts)
            norm=(0,2*end-1,0)
            for i in range(n):
                a=TAU*i/n
                pts.append((cos(a)*row[1],row[0],-sin(a)*row[1]))
                norms.append(norm)
            centre=len(pts)
            pts.append((0,row[0],0));norms.append(norm)
            for i in range(n):
                lo=base+i
                hi=base+(i+1)%n
                faces.append((lo,hi,centre) if end else (hi,lo,centre))
    with at(pos,rot):add(pts,norms,faces,c)

def cyl(pos,r,h,c,rot=I,bevel=None,n=24,top=None,steps=2):
    if top is None:top=r
    b=min(h*.25,r*.125,.011) if bevel is None else min(bevel,r*.98,h*.4999,top*.98)
    rows=[]
    if b<=0:
        rows=[(-h/2,r),(h/2,top)]
    else:
        for j in range(steps+1):
            a=(j/steps-1)*pi/2
            rows.append((-h/2+b+sin(a)*b,r-b+cos(a)*b,a))
        for j in range(steps+1):
            a=j/steps*pi/2
            rows.append((h/2-b+sin(a)*b,top-b+cos(a)*b,a))
    lathe(pos,rows,c,rot,n)

def coin(pos,r,h,c,rot=I,bevel=None,n=20,steps=1):
    cyl(pos,r,h,c,rot@rx(pi/2),bevel,n,None,steps)

def rod(a,b,r,c,r2=None,n=12,bevel=0):
    u,v=V(a),V(b)
    delta=v-u
    rot=V((0,1,0)).rotation_difference(delta.normalized()).to_matrix()
    cyl((u+v)*.5,r,delta.length,c,rot,bevel,n,r2,1)

def blob(pos,radii,c,rot=I,n=20,steps=10,soft=1.):
    pts,norms,faces=[],[],[]
    def powr(x,p):return math.copysign(abs(x)**p,x)
    for j in range(steps+1):
        phi=(j/steps-.5)*(pi-.0008)
        for i in range(n):
            a=TAU*i/n
            u,v,w=cos(phi)*cos(a),sin(phi),-cos(phi)*sin(a)
            pts.append(tuple(powr(val,soft)*r for val,r in zip((u,v,w),radii)))
            norms.append(tuple(powr(val,2.-soft)/r for val,r in zip((u,v,w),radii)))
        if j:
            for i in range(n):
                a=(j-1)*n+i;b=(j-1)*n+(i+1)%n
                faces.append((a,b,b+n,a+n))
    with at(pos,rot): add(pts,norms,faces,c)

def torus(pos,r,t,c,rot=I,n=36,k=8):
    pts,norms,faces=[],[],[]
    for i in range(n):
        a=TAU*i/n;ca,sa=cos(a),sin(a)
        for j in range(k):
            b=TAU*j/k;cb,sb=cos(b),sin(b)
            pts.append(((r+t*cb)*ca,sb*t,-(r+t*cb)*sa))
            norms.append((cb*ca,sb,-cb*sa))
            a0=i*k+j;a1=((i+1)%n)*k+j
            a2=((i+1)%n)*k+(j+1)%k;a3=i*k+(j+1)%k
            faces.append((a0,a1,a2,a3))
    with at(pos,rot):add(pts,norms,faces,c)

def loop(pos,w,h,r,t,c,rot=I,n=5,k=8):
    path=list(rounded(w,h,r,n))
    pts,norms,faces=[],[],[]
    for i,(x,y,nx,ny) in enumerate(path):
        for j in range(k):
            a=j*TAU/k;ca,sa=cos(a),sin(a)
            pts.append((x+nx*t*ca,y+ny*t*ca,t*sa))
            norms.append((nx*ca,ny*ca,sa))
            f0=i*k+j;f1=((i+1)%len(path))*k+j
            faces.append((f0,f1,((i+1)%len(path))*k+(j+1)%k,i*k+(j+1)%k))
    with at(pos,rot):add(pts,norms,faces,c)

def tube(points,r,c,n=8,close=False):
    path=[V(p) for p in points]
    pts,norms,faces=[],[],[]
    tangent=None
    for i,p in enumerate(path):
        a=path[(i-1)%len(path)] if i or close else p
        b=path[(i+1)%len(path)] if close or i+1<len(path) else p
        d=(b-a).normalized()
        if tangent is None:tangent=d.orthogonal().normalized()
        else: tangent=(tangent-d*d.dot(tangent)).normalized()
        bit=d.cross(tangent).normalized()
        for j in range(n):
            delta=tangent*cos(TAU*j/n)+bit*sin(TAU*j/n)
            pts.append(p+delta*r)
            norms.append(delta)
            if i or close:
                lo=((i-1)%len(path))*n+j
                hi=((i-1)%len(path))*n+(j+1)%n
                faces.append((lo,hi,i*n+(j+1)%n,i*n+j))
    add(pts,norms,faces,c)

def bezier(a,b,c,d,steps=16):
    a,b,c,d=map(V,(a,b,c,d))
    return [a*(1.-t)**3+b*3.*t*(1.-t)**2+c*3.*t*t*(1.-t)+d*t**3 for t in (k/steps for k in range(steps+1))]

def seed(x,y,z,s,c=BRASS,rot=I):
    """Enamel sprout badge with two offset leaves."""
    with at((x,y,z),rot):
        rod((0,-s*.411,0),(0,s*.118,0),s*.054,c,n=8)
        blob((-s*.192,s*.058,0),(s*.252,s*.139,s*.064),c,rz(-.63),10,5)
        blob((s*.174,s*.233,0),(s*.265,s*.152,s*.069),c,rz(.72),10,5)
        blob((0,-s*.343,0),(s*.241,s*.069,s*.061),c,I,10,4)

GLYPHS={}
def label(pos,text,height,c,maxw=100,rot=I,weight=.002):
    """Tiny ink and foil shapes. Reuse outlines from Blender's embedded font."""
    if not text or not text.strip():return
    if text not in GLYPHS:
        data=bpy.data.curves.new('Letter','FONT')
        data.body=text;data.size=1.;data.align_x='CENTER';data.align_y='CENTER'
        data.resolution_u=3
        data.offset=weight
        ob=bpy.data.objects.new('Letter',data)
        bpy.context.scene.collection.objects.link(ob)
        dg=bpy.context.evaluated_depsgraph_get()
        em=ob.evaluated_get(dg)
        mesh=em.to_mesh()
        verts=[v.co.copy() for v in mesh.vertices]
        fs=[tuple(face.vertices) if face.normal.z>0 else tuple(reversed(face.vertices)) for face in mesh.polygons]
        em.to_mesh_clear()
        bpy.data.objects.remove(ob,do_unlink=True)
        bpy.data.curves.remove(data)
        if not verts:return
        mx,Mx=min(p.x for p in verts),max(p.x for p in verts)
        my,My=min(p.y for p in verts),max(p.y for p in verts)
        GLYPHS[text]=([((p.x-(mx+Mx)*.5),(p.y-(my+My)*.5),0) for p in verts],fs,Mx-mx,My-my)
    xy,fs,w,h=GLYPHS[text]
    factor=min(height/max(h,.001),maxw/max(w,.001))
    with at(pos,rot):
        add([(x*factor,y*factor,z) for x,y,z in xy],[(0,0,1)]*len(xy),fs,c)


def badge(pos,outline,d,c,rot=I):
    """Die-cut convex face, in XY. A small solid reveal keeps folded corners real."""
    shape=[(x,y) for x,y in outline]
    area=sum(x*shape[(i+1)%len(shape)][1]-y*shape[(i+1)%len(shape)][0]
             for i,(x,y) in enumerate(shape))
    if area<0:shape.reverse()
    pts,norms,faces=[],[],[]
    for end in [-1,1]:
        off=len(pts)
        pts.extend([(x,y,end*d*.5) for x,y in shape])
        norms.extend([(0,0,end)]*len(shape))
        face=tuple(range(off,len(pts)))
        faces.append(face if end==1 else tuple(reversed(face)))
    for i,(x,y) in enumerate(shape):
        u,v=shape[(i+1)%len(shape)]
        off=len(pts)
        pts.extend([(x,y,-d*.5),(u,v,-d*.5),(u,v,d*.5),(x,y,d*.5)])
        norms.extend([(v-y,x-u,0)]*4)
        faces.append(tuple(range(off,len(pts))))
    with at(pos,rot):add(pts,norms,faces,c)

def ring(pos,inner,outer,depth,c,rot=I,n=40,b=.0008):
    """Rounded, genuinely hollow washer with its positive face towards +Z."""
    b=min(b,depth*.489,(outer-inner)*.4)
    half=depth*.5
    profile=[(-half,inner+b,-pi/2),(-half,outer-b,-pi/2),
             (-half+b,outer,0),(half-b,outer,0),
             (half,outer-b,pi/2),(half,inner+b,pi/2),
             (half-b,inner,pi),(-half+b,inner,pi),(-half,inner+b,-pi/2)]
    lathe(pos,profile,c,rot@rx(pi/2),n,False)
