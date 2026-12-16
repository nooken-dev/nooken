"""Build the two original zelkova silhouettes and their pigment masks.

Run with Python 3.10+ from any working directory. Geometry is Y up, in metres.
The three surfaces are a trunk, curved leafy sprays, and a shadow-only hull.
"""
from math import pi, tau, sin, cos, sqrt, exp, floor, ceil
from pathlib import Path
from random import Random
import json
import struct
import zlib

OUT = Path(__file__).resolve().parents[2] / "game/canopy"
UP, EAST, SUN = (0,1,0), (1,0,0), (-.63,.71,.32)


def clamp(x):
    return min(1.,max(0.,x))


def blend(a,b,u):
    return a+(b-a)*u


def ramp(a,b,t):
    x=clamp((t-a)/(b-a))
    return x*x*(3.-2.*x)


def add(a,b):
    return (a[0]+b[0], a[1]+b[1], a[2]+b[2])


def sub(a,b):
    return (a[0]-b[0], a[1]-b[1], a[2]-b[2])


def scale(a,t):
    return (a[0]*t,a[1]*t,a[2]*t)


def lerp(a,b,t):
    return add(a,scale(sub(b,a),t))


def dot(a,b):
    return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]


def cross(a,b):
    return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])


def unit(a):
    return scale(a,1./max(1.e-10,sqrt(dot(a,a))))


def radial(angle,y=0.):
    return (cos(angle),y,sin(angle))


def byte(x):
    return round(clamp(x)*255)


def image(path,n,channels,pixels):
    def chunk(name,raw):
        return struct.pack(">I",len(raw))+name+raw+struct.pack(">I",zlib.crc32(name+raw))
    header=struct.pack(">IIBBBBB",n,n,8,{1:0,4:6}[channels],0,0,0)
    data=b"".join(b"\0"+pixels[i:i+n*channels] for i in range(0,len(pixels),n*channels))
    path.write_bytes(b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",header)+chunk(b"IDAT",zlib.compress(data,9))+chunk(b"IEND",b""))


def sprays():
    """Four distinct branchlets, hand-shaped in normalized coordinates.
    Red carries the tonal pattern and green the fine veins. Alpha is cut out.
    """
    rng=Random(3018)
    w=rng.uniform
    tile=256
    n=tile*2
    image_data=bytearray(n*n*4)

    def stroke(k,p,q,width,value,stem=False):
        x,y=p
        u,v=q
        dx,dy=u-x,v-y
        length=sqrt(dx*dx+dy*dy)
        curl=w(-.28,.28)
        flank=rng.choice([-1,1])
        for row in range(max(5,floor((min(y,v)-width)*tile)),min(tile-5,ceil((max(y,v)+width)*tile))):
            for col in range(max(5,floor((min(x,u)-width)*tile)),min(tile-5,ceil((max(x,u)+width)*tile))):
                h=((col+.5)/tile-x)/length
                j=((row+.5)/tile-y)/length
                t=(h*dx+j*dy)/length
                if not 0.<t<1.:
                    continue
                d=(h*dy-j*dx)/width
                if stem:
                    if abs(d)>1.-.51*t:
                        continue
                    key=value
                    vein=.21
                else:
                    d+=curl*sin(pi*t)
                    span=sin(pi*t)**.78*(1.15-.31*t)
                    if abs(d)>span*(.91+.09*((t*10.)%1.)):
                        continue
                    key=value+.19*(t-.42)+(.078 if d*flank>0 else -.042)
                    vein=1. if abs(d)<.053 and t<.86 else .58
                    if abs(d)>span*.82:
                        key+=.105
                index=((row+k//2*tile)*n+(col+k%2*tile))*4
                image_data[index:index+4]=bytes((byte(key),byte(vein),0,255))

    for k in range(4):
        bend=w(-.083,.083)
        def stalk(t):
            return (.5+bend*sin(t*4.21+.1),.975-.769*t)
        for j in range(5):
            stroke(k,stalk(j/5.),stalk((j+1)/5.),.0095-.001*j,.18,True)
        for branch in range(8):
            side=1 if (branch+k)%2 else -1
            h=branch/8.
            start=stalk(h*.88)
            tip=(.5+side*(.295+.06*sin(pi*h)-.075*h),start[1]-.186-w(.01,.055))
            stroke(k,start,tip,.006,.19,True)
            for j in (2,0,1,3):
                t=.125+j*.21+w(-.029,.03)
                x=blend(start[0],tip[0],t)
                y=blend(start[1],tip[1],t)
                angle=[1.26,.09,1.32,.29][j]+w(-.25,.23)+h*.28
                length=w(.137,.245)
                goal=(x+side*cos(angle)*length,y-sin(angle)*length)
                stroke(k,(x,y),goal,w(.047,.079),w(.23,.74)+.18*h)
        for j in range(7):
            t=j/6.
            p=stalk(.62+.38*t)
            sign=1 if j%2 else -1
            q=(p[0]+sign*w(.02,.19),p[1]-w(.12,.20))
            stroke(k,p,q,w(.046,.086),w(.5,.85))
    image(OUT/"sprays.png",n,4,image_data)


def grain():
    """Tiling bark marks in cylindrical UVs. No per-fragment noise."""
    n=192
    pixels=bytearray(n*n*4)
    for row in range(n):
        for col in range(n):
            x=col*tau/n
            y=row*tau/n
            t=x+.045*sin(y*2.+sin(x*2.))+.022*sin(4.*y+sin(x*6.))
            key=.58+.08*sin(11.*t)+.077*cos(29.*t+y)+.055*sin(57.*t-3.*y)
            key-=.22*ramp(.64,.96,sin(23.*t+.33*sin(3.*t-y*3.)))
            key+=.17*ramp(.39,.46,sin(x*8.+y)*cos(13.*y+t*3.))
            key-=.18*ramp(.76,.97,cos(53.*y+cos(x*2.))*sin(x*15.))
            broad=.54*cos(6.*t+sin(2.*y))+.45*sin(2.*y-t*4.)*cos(14.*t+y)
            chips=.66*cos(17.*t+1.6*cos(7.*y))+.41*sin(13.*y+sin(19.*t+2.*y))
            patch=ramp(.61,.77,broad*.47+chips*.56+cos(y*37.+t)*.11)
            fleck=sin(41.*t+y)*cos(27.*y-t*2.)+.4*cos(26.*t-5.*y)
            lichen=ramp(.44,.58,broad*.72+chips*.16+fleck*.31)
            index=4*(row*n+col)
            pixels[index:index+4]=bytes((byte(key),byte(patch),byte(lichen),255))
    image(OUT/"grain.png",n,4,pixels)


class Surface:
    def __init__(self,name):
        self.name=name
        self.positions=[]
        self.normals=[]
        self.colors=[]
        self.uv=[]
        self.tris=[]

    def vertex(self,p,n,c,uv):
        i=len(self.positions)
        self.positions.append(p)
        self.normals.append(unit(n))
        self.colors.append(tuple(byte(x) for x in c)+(255,))
        self.uv.append(uv)
        return i

    def quad(self,i,j,k,l):
        self.tris.extend(((i,j,k),(k,l,i)))

    def join(self,a,b,wrap=False):
        for i in range(len(a) if wrap else len(a)-1):
            j=(i+1)%len(a)
            self.quad(a[i],a[j],b[j],b[i])


def save(file,surfaces,name="Zelkova"):
    doc={"asset":{"version":"2.0","generator":"Meridian / Canopy"},"scene":0,
         "scenes":[{"nodes":[0]}],"nodes":[{"name":name,"children":list(range(1,len(surfaces)+1))}],
         "buffers":[{}],"bufferViews":[],"accessors":[],"meshes":[]}
    blob=bytearray()
    def write(arr,kind,fmt="f",bounds=False):
        n=len(arr[0])
        element=kind=="SCALAR"
        typ={"f":5126,"B":5121,"H":5123}[fmt]
        pack=struct.Struct("<"+str(n)+fmt).pack
        data=b"".join(pack(*v) for v in arr)
        a={"bufferView":len(doc["bufferViews"]),"componentType":typ,"type":kind,
           "count":len(arr)*n if element else len(arr)}
        if bounds:
            a.update({"min":list(map(min,zip(*arr))),"max":list(map(max,zip(*arr)))})
        if fmt=="B":
            a["normalized"]=True
        doc["bufferViews"].append({"buffer":0,"byteOffset":len(blob),"byteLength":len(data),
                                   "target":34963 if element else 34962})
        doc["accessors"].append(a)
        blob.extend(data+b"\0"*(-len(data)%4))
        return len(doc["accessors"])-1
    for s in surfaces:
        doc["nodes"].append({"name":s.name,"mesh":len(doc["meshes"])})
        attrs={"POSITION":write(s.positions,"VEC3",bounds=True),
               "NORMAL":write(s.normals,"VEC3"),"COLOR_0":write(s.colors,"VEC4","B"),
               "TEXCOORD_0":write(s.uv,"VEC2")}
        doc["meshes"].append({"primitives":[{"attributes":attrs,"indices":write(s.tris,"SCALAR","H")}]})
    doc["buffers"][0]["byteLength"]=len(blob)
    header=json.dumps(doc,separators=(",",":")).encode()
    header+=b" "*(-len(header)%4)
    file.write_bytes(struct.pack("<4sIIII",b"glTF",2,28+len(header)+len(blob),len(header),0x4e4f534a)+
                     header+struct.pack("<II",len(blob),0x004e4942)+blob)
    print(file.name, [(s.name,len(s.tris)) for s in surfaces],"total",sum(len(s.tris) for s in surfaces))

def spline(points,steps):
    """Catmull-Rom interpolation of xyz and the ring radii."""
    out=[]
    for i in range(len(points)-1):
        for j in range(steps):
            t=j/steps
            ring=[]
            for a,b,c,d in zip(points[max(0,i-1)],points[i],points[i+1],points[min(len(points)-1,i+2)]):
                ring.append(.5*(2.*b+(c-a)*t+(2.*a-5.*b+4.*c-d)*t*t+(3.*b-3.*c+d-a)*t**3))
            out.append(tuple(ring))
    return out+[points[-1]]


class Zelkova:
    def __init__(self,swept):
        self.wind=swept
        self.random=Random(1901+142*swept)
        self.bark=Surface("Wood")
        self.leaves=Surface("Foliage")
        self.shade=Surface("Silhouette")
        self.buds=[]

    def shape(self,p):
        x,y,z=p
        if self.wind:
            # A sheltered foot and bowed leaders, with a second pull at the tip.
            x-=1.72*ramp(.84,4.35,y)+.32*ramp(4.48,5.65,y)
            x+=.16*sin(y*2.14)*ramp(.35,2.3,y)
            z+=.12*sin(1.62*y)
            y+=.082*x*ramp(1.4,3.9,y)
        return (x,y,z)

    def branch(self,knots,sides,steps):
        rows=[]
        cast=[]
        w=self.random.uniform
        trunk=self.bark
        rings=spline([self.shape(p[:3])+(p[3],) for p in knots],steps)
        path=[ring[:3] for ring in rings]
        run=0.
        start=w(0.,tau)
        tint=w(.86,1.13)
        random_shift=w(0.,1.)
        previous=EAST
        groove=[w(.85,1.09) for _ in range(sides)]
        for h,(x,y,z,r) in enumerate(rings):
            p=(x,y,z)
            d=unit(sub(path[min(h+1,len(path)-1)],path[max(0,h-1)]))
            side=unit(cross(d,previous))
            previous=unit(cross(side,d))
            if h:
                step=sub(p,path[h-1])
                run+=sqrt(dot(step,step))
            root=1.-ramp(-.13,.91,y)
            under=ramp(.58,3.35,y)
            row=[]
            for k in range(sides+1):
                t=tau*(k%sides)/sides+start+run*.31
                radial_dir=add(scale(previous,cos(t)),scale(side,sin(t)))
                flute=cos(5.*t-run*.9)+.45*sin(3.*t+run*.44)
                radius=max(.004,r)*(1.+(.058+.107*root)*flute)
                pos=add(p,scale(radial_dir,radius))
                n=unit(add(radial_dir,scale(d,.088+.29*root)))
                light=(.95-.23*under+.1*flute)*groove[k%sides]*tint*(.65+.35*ramp(-.2,.58,y))
                moss=root*max(0.,.33+sin(4.*t+run*.9))
                color=(.235*light,.12*light+.047*moss,.076*light+.024*moss)
                row.append(trunk.vertex(pos,n,color,(k/sides,run*.66+random_shift)))
            if sides>=5 and h%(2 if sides>5 else 3)==0:
                # One sparse opaque hull for branch and crown shadows. Fine
                # twigs and the alpha-tested branchlets never enter the pass.
                ring=[]
                count=8 if sides==16 else 5 if sides>=7 else 4
                for j in range(count):
                    t=tau*j/count
                    axis=add(scale(previous,cos(t)),scale(side,sin(t)))
                    ring.append(self.shade.vertex(add(p,scale(axis,r)),axis,(0,0,0),(0.,0.)))
                if cast:
                    self.shade.join(cast[-1],ring,True)
                cast.append(ring)
            if rows:
                trunk.join(rows[-1],row)
            rows.append(row)
        for k in range(1,sides-1):
            trunk.tris.append((rows[-1][0],rows[-1][k],rows[-1][k+1]))

    def knot(self):
        # Short weathered branch scar below the first fork.
        p=self.shape((-.257,1.215,.255))
        axis=unit((-.75,.62,.7))
        right=unit(cross(axis,UP))
        side=cross(axis,right)
        rings=[]
        for r,d,pigment in [(.117,-.156,(.201,.117,.080)),(.093,-.109,(.212,.129,.082)),
                            (.069,-.061,(.182,.083,.049)),(.063,-.023,(.22,.118,.061)),
                            (.059,.001,(.14,.063,.036)),(.051,.004,(.39,.227,.112)),
                            (.045,.002,(.48,.286,.153)),(.033,.001,(.36,.191,.084)),
                            (.027,.001,(.44,.253,.136)),(.015,.003,(.28,.134,.067))]:
            ring=[]
            for i in range(12):
                t=i*tau/12.
                n=add(scale(right,cos(t)),scale(side,sin(t)))
                h=add(p,scale(n,r*(1.+.13*sin(3.*t))))
                h=add(h,scale(axis,d+.01*sin(t*2.)*r/.08))
                ring.append(self.bark.vertex(h,axis if d>0 else n,pigment,(.17+r*cos(t),.48+r*sin(t))))
            if rings:
                self.bark.join(rings[-1],ring,True)
            rings.append(ring)
        for k in range(1,11):
            self.bark.tris.append((rings[-1][0],rings[-1][k],rings[-1][k+1]))

    def bud(self,p,size):
        self.buds.append((self.shape(p),size))

    def grow(self):
        w=self.random.uniform
        trunk=[(0,-.68,0,.43),(0,-.08,0,.384),(.009,.19,-.01,.316),
               (-.065,.72,-.012,.249),(-.084,1.16,.05,.218),(-.05,1.52,.067,.219),
               (.088,1.87,.088,.195),(.174,2.14,.039,.166),(.201,2.54,-.037,.152),
               (.142,2.87,-.003,.132),(-.076,3.28,.03,.116),(-.114,3.66,-.03,.09),
               (.026,4.19,.0,.073),(.189,4.74,.103,.047),(.08,5.24,.162,.018)]
        self.branch(trunk,16,2)
        self.knot()
        self.bud((.08,5.27,.162),.97)
        for i in range(7):
            t=i*tau/7.+w(-.13,.13)
            r=w(.62,1.12)
            h=w(.26,.54)
            self.branch([(cos(t)*.13,h,sin(t)*.13,.115),
                         (cos(t)*.31,h*.34,sin(t)*.32,.132),
                         (cos(t+.11)*.55,-.044,sin(t+.11)*.54,.114),
                         (cos(t+.22)*r,-.27,sin(t+.22)*r,.021)],7,2)
        # Fan-shaped leaders with a lower tier left open beneath the high crown.
        spread=[(5,3.28,2.51,3.44,.137),(6,.18,2.32,3.23,.125),
                (6,1.78,1.99,3.63,.102),(7,4.81,2.23,3.91,.113),
                (8,2.36,2.05,4.48,.111),(8,5.72,2.15,4.31,.097),
                (9,.91,1.96,4.48,.104),(10,3.84,1.74,4.82,.092),
                (11,2.83,1.35,5.04,.082),(11,5.33,1.39,5.18,.076),
                (12,1.42,1.09,5.19,.06),(12,.17,1.29,5.0,.058)]
        if self.wind:
            spread=[(5,3.57,2.86,3.36,.154),(5,.16,2.29,3.45,.12),
                    (6,1.84,2.14,3.64,.105),(7,4.92,2.15,3.99,.107),
                    (8,2.79,2.46,4.18,.12),(9,.76,2.02,4.35,.102),
                    (9,4.09,2.05,4.73,.093),(10,5.76,2.31,4.53,.091),
                    (11,2.17,1.85,4.98,.075),(11,3.2,1.31,5.12,.071),
                    (12,4.9,1.43,5.21,.064),(12,.53,1.68,5.12,.066)]
        for i,(index,t,rise,level,r) in enumerate(spread):
            start=trunk[index][:3]
            goal=(rise*cos(t),level,rise*sin(t))
            sign=1. if i%2 else -1.
            across=radial(t+pi*.5)
            def point(u,v,side):
                a=lerp(start,goal,u)
                return add((a[0],blend(start[1],level,v),a[2]),scale(across,side*sign))
            tangent=w(-.25,.15)
            twist=.105*sin(i*2.37+1.)
            nodes=[start,point(.17,.28+twist*.5,tangent*.65),
                   point(.42,.51+twist,tangent),point(.59,.6+twist,tangent+.122),point(.81,.72,.061),
                   point(.94,.83-twist*.5,-.092),goal]
            self.branch([p+(r*c,) for p,c in zip(nodes,[1.,.86,.73,.59,.435,.25,.088])],8,2)
            self.bud(goal,w(.76,1.01))
            for j,slot in enumerate([2,3,4]):
                base=nodes[slot]
                direction=t+sign*[1.08,-.91,.73][j]+w(-.24,.24)
                span=w(.58,1.01) if slot!=4 else w(.47,.75)
                tip=add(base,scale(radial(direction),span))
                y=blend(base[1],level,.87)+w(-.20,.44)
                end=(tip[0],min(5.35,max(base[1]+.27,y)),tip[2])
                rise=add(lerp(base,end,.41),scale(radial(direction+.58),.127))
                turn=add(lerp(base,end,.83),scale(radial(direction+1.56),w(-.13,.13)))
                width=r*[.48,.39,.26][j]
                self.branch([base+(width,),rise+(width*.65,),turn+(width*.36,),end+(.006,)],5,2)
                self.bud(end,w(.68,.91))
                if j!=2:
                    # A few exposed branch tips under the leaf line.
                    twig=add(lerp(end,rise,.42),scale(radial(direction-1.53,.38),.31))
                    self.branch([rise+(width*.47,),lerp(twig,rise,.31)+(.011,),twig+(.004,)],4,1)
                    shoot=self.shape(twig)
                    self.frond(shoot,unit(sub(shoot,self.shape(rise))),.36,.52,.42,.2)

    def frond(self,anchor,direction,length,roll,light,reach):
        w=self.random.uniform
        sheet=self.leaves
        k=self.random.randrange(4)
        across=unit(cross(UP,direction))
        side=add(scale(across,cos(roll)),scale(cross(direction,across),sin(roll)))
        curl=w(-.114,.114)
        lift=w(-.04,.12)
        n=unit(add(scale(direction,.75),scale(UP,.77)))
        base=w(.317,.488)*length
        rows=[]
        for u,span in [(0.,.69),(.51,1.),(1.,.76)]:
            row=[]
            for s in [-1.,0.,1.]:
                offset=add(scale(direction,u*length),scale(side,span*base*s+curl*sin(pi*u)))
                # A curved ridge keeps edge-on sprays from turning into slivers.
                offset=add(offset,scale(unit(cross(direction,side)),(1.-s*s)*.12*base*(1.+u)))
                offset=add(offset,(0.,lift*sin(pi*u)-.082*u*u,0.))
                p=add(anchor,offset)
                normal=unit(add(n,add(scale(direction,.4*u),scale(side,.32*s))))
                key=light+(u-.43)*.28+.052*s
                uv=((k%2+.5+.5*span*s)*.5,(k//2+1.-u)*.5)
                row.append(sheet.vertex(p,normal,(key,reach,u),uv))
            if rows:
                sheet.join(rows[-1],row)
            rows.append(row)

    def crown(self):
        w=self.random.uniform
        for center,size in self.buds:
            # Approximate light filtering from other branch tips only once,
            # before exporting. The shader modulates this with dynamic light.
            cover=0.
            for other,radius in self.buds:
                rel=sub(other,center)
                depth=dot(rel,SUN)
                if depth>.03:
                    shade=max(0.,dot(rel,rel)-depth*depth)
                    cover+=exp(-shade/(.72*radius*radius))*.37/(.77+depth)
            core=.47+.24*ramp(2.9,5.4,center[1])-min(.32,cover)+w(-.056,.056)
            phase=w(0.,tau)
            count=15
            for j in range(count):
                t=phase+2.399963*j
                y=-.67+1.61*(j+.3)/count
                direction=radial(t,y/max(.28,sqrt(1.-y*y)))
                direction=unit(add(direction,(-.26*self.wind,0.,0.)))
                extent=.83+.23*cos(3.*t+phase)+.14*sin(2.*t)
                spread=w(.62,1.06)*size*(.74+.26*extent)
                base=add(center,scale(direction,w(-.03,.23)*size))
                axis=unit((direction[0],direction[1]*.79,direction[2]))
                roll=w(-1.19,1.19)
                key=core+.221*dot(axis,SUN)+.105*axis[1]+w(-.131,.131)
                # Sprays facing a nearby bud are already covered by it.
                probe=add(base,scale(axis,.74*spread))
                if any(dot(sub(q,probe),sub(q,probe))<(.41*r)**2
                       for q,r in self.buds if q!=center):
                    continue
                self.frond(base,axis,spread,roll,key,j/(count-1))
            self.shadow(center,size,phase)

    def shadow(self,p,r,t):
        # A low-cost proxy keeps alpha cutouts out of shadow map passes.
        hull=self.shade
        bottom=hull.vertex(add(p,(0.,-.31*r,0.)),UP,(0,0,0),(0.,0.))
        top=hull.vertex(add(p,(0.,.47*r,0.)),UP,(0,0,0),(0.,0.))
        rim=[]
        for j in range(12):
            angle=t+j*tau/12.+.15*sin(3.*t+j*2.2)
            axis=radial(angle,.26*sin(t+2.74*j))
            spread=.506+.13*sin(t*2.1+j*2.7)+.14*cos(t*3.17+1.75*j)
            q=add(p,scale(axis,r*(spread+.11*cos(t+2.23*j))))
            rim.append(hull.vertex(q,axis,(0,0,0),(0.,0.)))
        for j in range(12):
            a,b=rim[j],rim[(j+1)%12]
            hull.tris.extend([(a,top,b),(b,bottom,a)])

    def export(self):
        self.grow()
        self.crown()
        surfaces=[self.bark,self.leaves,self.shade]
        if sum(len(s.tris) for s in surfaces)>18000 or len(self.shade.tris)>3400:
            raise ValueError("Canopy exceeds the near-tree geometry budget")
        if not 5.7 < max(p[1] for p in self.leaves.positions) < 6.35:
            raise ValueError("Expected a six metre canopy")
        for s in surfaces:
            if any(dot(n,n)<.99 for n in s.normals):
                raise ValueError(f"Missing normals in {s.name}")
            for i,j,k in s.tris:
                a,b,c=s.positions[i],s.positions[j],s.positions[k]
                n=cross(sub(b,a),sub(c,a))
                if dot(n,n)<1.e-18:
                    raise ValueError(f"Degenerate face in {s.name}")
        save(OUT/("windward.glb" if self.wind else "upright.glb"),surfaces)


if __name__=="__main__":
    OUT.mkdir(exist_ok=True,parents=True)
    sprays()
    grain()
    Zelkova(False).export()
    Zelkova(True).export()
