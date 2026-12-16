"""Bake the Meridian surveyor into one skinned, vertex-painted glTF primitive.

Coordinates are metres, Y up, neutral figure facing -Z. No models or add-ons
are required. Run with Python 3.10+ from any directory.
"""
from math import cos, sin, sqrt, pi, tau, exp
from pathlib import Path
from functools import lru_cache
import json
import struct

HERE = Path(__file__).resolve().parent
TARGET = HERE.parents[1] / "game/surveyor/fieldworker.glb"
V, F, C, J, W = [], [], [], [], []
bones = {}
X, Y, Z = (1, 0, 0), (0, 1, 0), (0, 0, 1)


def a(u, v):
    return (u[0]+v[0], u[1]+v[1], u[2]+v[2])


def sub(u, v):
    return (u[0]-v[0], u[1]-v[1], u[2]-v[2])


def mul(u, k):
    return (u[0]*k, u[1]*k, u[2]*k)


def cross(u, v):
    return (u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0])


def unit(u):
    return mul(u, 1.0/max(1.e-14, sqrt(sum(c*c for c in u))))


def mix(u,v,t):
    return a(mul(u,1.-t),mul(v,t))


def sat(t):
    return min(max(t,0.),1.)


def ramp(t,lo,hi):
    return sat((t-lo)/(hi-lo))


def bone(name,parent,p):
    bones[name] = (len(bones), parent, p)


def blend(b1,b2,t):
    return (b1,b2,sat(t))


def joint(y,levels):
    """Joint weights interpolated between height anchors."""
    if y <= levels[0][0]:
        return levels[0][1]
    for (y0,b0),(y1,b1) in zip(levels,levels[1:]):
        if y <= y1:
            return b0 if b0 == b1 else blend(b0,b1,ramp(y,y0,y1))
    return levels[-1][1]


@lru_cache(None)
def rgb(hexcode):
    return tuple(int(hexcode[i:i+2],16) for i in range(0,6,2))


def shade(code,f=1.):
    col = rgb(code) if isinstance(code,str) else code
    return tuple(min(255,max(0,x*f)) for x in col)


def vert(p,color,j):
    if callable(j):
        j = j(p)
    if isinstance(j,str):
        j = (j,j,0.)
    one,two,amount = j
    n = len(V)
    V.append(p)
    c = shade(color)
    C.append(tuple(round(255*(x/255.)**2.2) for x in c)+(255,))
    J.append((bones[one][0],bones[two][0],0,0))
    w = round(amount*65535)
    W.append((65535-w,w,0,0))
    return n


def quad(i,j,k,l,rev=False):
    for face in [(i,j,k),(k,l,i)]:
        # Tapered rows can end in a shared vertex.
        if len(set(face)) == 3:
            F.append(face[::-1] if rev else face)


def grids(rows,wrap=True,rev=False):
    for bot,top in zip(rows,rows[1:]):
        n=len(bot)
        for i in range(n if wrap else n-1):
            j=(i+1)%n
            quad(bot[i],top[i],top[j],bot[j],rev)


def caps(rows,ends):
    for ring,seal,flip in [(rows[0],ends[0],True),(rows[-1],ends[1],False)]:
        if seal:
            for k in range(1,len(ring)-1):
                i,j=ring[k],ring[k+1]
                F.append((ring[0],i,j) if flip else (ring[0],j,i))


def squircle(t,power):
    return abs(t)**power * (-1. if t < 0 else 1.)


def loft(profile,j,col,n=12,power=1.,deform=None,ends=(True,True)):
    """Elliptical rings from bottom to top. Optionally deform each sample."""
    rows=[]
    for k,ring in enumerate(profile):
        y,rx,rz,cx,cz=ring[:5]
        light=ring[5] if len(ring)>5 else 1.
        row=[]
        for i in range(n):
            t=tau*i/n
            s=squircle(sin(t),power)
            c=-squircle(cos(t),power)
            pos=(cx+rx*s,y,cz+rz*c)
            if deform:
                pos=deform(pos,t,k)
            pigment=col(pos,t,k) if callable(col) else col
            row.append(vert(pos,shade(pigment,light),j))
        rows.append(row)
    grids(rows)
    caps(rows,ends)


def ball(p,r,j,col,n=10,m=7):
    """Smooth ellipsoid. Slightly inset end rings to avoid pole seams."""
    rings=[]
    for k in range(m+1):
        t=pi*(.016+.968*k/m)
        rings.append((p[1]-cos(t)*r[1],sin(t)*r[0],sin(t)*r[2],p[0],p[2],.86+.14*k/m))
    loft(rings,j,col,n)


def softbox(p,r,j,col,n=12):
    rings=[]
    for y,s,f in [(-1,.84,.76),(-.90,.99,.89),(-.71,1,.94),(.74,1,1.),(.93,.977,1.05),(1,.86,1.06)]:
        rings.append((p[1]+y*r[1],r[0]*s,r[2]*s,p[0],p[2],f))
    loft(rings,j,col,n,power=.48)


def curve(points,d,j,col,n=6,ratio=1.,guide=None,ends=(True,True),stripe=None):
    """Transport a circular or flattened section along the given points."""
    rows=[]
    old_guide=guide
    for i,p in enumerate(points):
        T=unit(sub(points[min(i+1,len(points)-1)],points[max(0,i-1)]))
        U=old_guide or X
        if sum(x*x for x in cross(U,T))<.0001:
            U=Y if abs(T[1])<.9 else Z
        B=unit(cross(U,T))
        U=unit(cross(T,B))
        old_guide=U
        r=d[i] if isinstance(d,(list,tuple)) else d
        row=[]
        for k in range(n):
            t=tau*k/n
            offset=sub(mul(U,r*sin(t)),mul(B,r*cos(t)*ratio))
            color=stripe(i,k) if stripe else col
            row.append(vert(a(p,offset),color,j))
        rows.append(row)
    grids(rows)
    caps(rows,ends)


def cord(p,q,d,j,col,n=6):
    curve([p,q],d,j,col,n)


def band(y,x,z,w,h,r,j,col,n=12,power=1.,deform=None):
    loft([(y-h/2,w*.992,r*.992,x,z,.8),(y-h*.40,w,r,x,z),
          (y+h*.40,w,r,x,z),(y+h/2,w*.99,r*.99,x,z,1.08)],
        j,col,n,power,deform,ends=(False,False))


def bead(p,r,j,col):
    ball(p,(r,r,r),j,col,6,4)


def mesh(path):
    # Keep a single uint16 indexed primitive. Each vertex is normalized and
    # binds to at most two of the uint8-addressable joints.
    if len(V) >= 65536 or len(bones)>256 or any(sum(row)!=65535 for row in W):
        raise ValueError("Geometry or skin weights exceed the export format")
    normals=[(0.,0.,0.) for _ in V]
    for i,j,k in F:
        normal=cross(sub(V[j],V[i]),sub(V[k],V[i]))
        if sum(x*x for x in normal)<1.e-19:
            raise ValueError(f"Degenerate face at indices {i},{j},{k}")
        for p in [i,j,k]:
            normals[p]=a(normals[p],normal)
    normals=[unit(v) if max(map(abs,v))>1.e-10 else Y for v in normals]
    doc={
        "asset":{"version":"2.0","generator":"Meridian / surveyor"},
        "scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"name":"Fieldworker","children":[1,2]},
            {"name":"Weave","mesh":0,"skin":0}],
        "materials":[{"name":"Parchment","pbrMetallicRoughness":{"metallicFactor":0,"roughnessFactor":.89},
                      "doubleSided":True}],
        "buffers":[{}],"bufferViews":[],"accessors":[],
    }
    inv=[]
    for name,(idx,parent,origin) in bones.items():
        local=sub(origin,bones[parent][2]) if parent else origin
        kids=[2+i for i,dad,_ in bones.values() if dad==name]
        node={"name":name,"translation":local}
        if kids:
            node["children"]=kids
        doc["nodes"].append(node)
        inv.append((1,0,0,0,0,1,0,0,0,0,1,0,-origin[0],-origin[1],-origin[2],1))

    blob=bytearray()
    def put(arr,kind,fmt="f",norm=False,element=False,limits=False):
        n=len(arr[0])
        st=struct.Struct("<"+str(n)+fmt)
        data=b"".join(st.pack(*row) for row in arr)
        view={"buffer":0,"byteOffset":len(blob),"byteLength":len(data)}
        if kind!="MAT4":
            view["target"]=34963 if element else 34962
        doc["bufferViews"].append(view)
        blob.extend(data+b"\0"*(-len(data)%4))
        entry={"bufferView":len(doc["bufferViews"])-1,"type":kind,
               "componentType":{"f":5126,"B":5121,"H":5123}[fmt],
               "count":len(arr)*n if element else len(arr)}
        if norm:
            entry["normalized"]=True
        if limits:
            entry["min"]=[min(c) for c in zip(*arr)]
            entry["max"]=[max(c) for c in zip(*arr)]
        doc["accessors"].append(entry)
        return len(doc["accessors"])-1

    prim={"attributes":{"POSITION":put(V,"VEC3",limits=True),"NORMAL":put(normals,"VEC3"),
                         "COLOR_0":put(C,"VEC4","B",True),"JOINTS_0":put(J,"VEC4","B"),
                         "WEIGHTS_0":put(W,"VEC4","H",True)},
          "indices":put(F,"SCALAR","H",element=True),"material":0}
    doc["meshes"]=[{"name":"Fieldweave","primitives":[prim]}]
    doc["skins"]=[{"name":"Surveyor","joints":list(range(2,2+len(inv))),
                  "skeleton":2,"inverseBindMatrices":put(inv,"MAT4")}]
    doc["buffers"][0]["byteLength"]=len(blob)
    content=json.dumps(doc,separators=(",",":")).encode()
    content+=b" "*(-len(content)%4)
    head=struct.pack("<4sIIII",b"glTF",2,28+len(content)+len(blob),len(content),0x4E4F534A)
    path.write_bytes(head+content+struct.pack("<II",len(blob),0x004E4942)+blob)
    print(f"Generated {len(V)} vertices, {len(F)} triangles, {len(bones)} joints, {path.stat().st_size} bytes")


# Pigments. Occlusion at folds, warm embroidery and directional variations
# are vertex-painted into the single material.
INK="202b3b"
DENIM="34445b"
TWILL="45596d"
COAL="1d2229"
HEMP="e7d0a0"
IVORY="fff1c2"
CLAY="b94221"
EMBER="dd5725"
APRICOT="ff9e31"
GOLD="ffbc51"
COPPER="bd7437"
OCHRE="984322"
UMBER="643321"
HIDE="442628"
BARK="352328"
BRASS="e9b453"
JADE="15777d"
MINT="74d6bf"
BLUE="143b4a"
SKIN="ca7752"
LIGHTSKIN="ec9b70"
BLUSH="e68662"
HAIR="38202b"
DARK="21192a"
LOCK="573039"
SHEEN="814137"
P="Pelvis"
S="Spine"
B="Ribcage"
H="Head"


def torso(p):
    return joint(p[1],[(1.0,P),(1.11,S),(1.192,S),(1.307,B)])


def outline(p):
    return joint(p[1],[(1.0,P),(1.11,S),(1.192,S),(1.307,B),(1.472,B),(1.553,H)])


def side(s,part):
    return part+("L" if s < 0 else "R")


def rig():
    bone(P,None,(0,.925,0))
    bone(S,P,(0,1.057,0))
    bone(B,S,(0,1.247,0))
    bone("Neck",B,(0,1.452,.006))
    bone(H,"Neck",(0,1.539,-.009))
    bone("Blink",H,(0,1.616,-.106))
    bone("Tie",H,(0,1.687,.106))
    bone("Flap",B,(0,1.382,.067))
    bone("Hem","Flap",(0,1.247,.112))
    bone("Belt",P,(.072,1.007,.105))
    for s in [-1,1]:
        A,E,G=[side(s,name) for name in ("Arm","Elbow","Glove")]
        K,Q,Ft=[side(s,name) for name in ("Thigh","Knee","Boot")]
        bone(A,B,(s*.181,1.404,.006))
        bone(E,A,(s*.238,1.116,.022))
        bone(G,E,(s*.231,.881,-.064))
        bone(side(s,"Knuckles"),G,(s*.232,.799,-.091))
        bone(side(s,"Tips"),side(s,"Knuckles"),(s*.223,.772,-.097))
        bone(K,P,(s*.093,.896,.006))
        bone(Q,K,(s*.106,.496,-.024))
        bone(Ft,Q,(s*.109,.092,.007))
    bone("Knot",B,(-.094,1.455,.062))
    for k in range(6):
        prev="Knot" if k==0 else "Sail"+str(k-1)
        bone("Sail"+str(k),prev,scarf_path(k/6.))


def leg(s):
    thigh,knee,boot=[side(s,name) for name in ("Thigh","Knee","Boot")]
    def limb(p):
        return joint(p[1],[(.06,boot),(.137,knee),(.44,knee),(.555,thigh),(.863,thigh),(.98,P)])
    def pants_color(p,t,i):
        f=.84+.12*cos(3*t+s*.4+i*.43)+.13*sin(i*1.65)
        return shade(TWILL,.76*f if abs(sin(t))>.97 else f)
    def pleats(p,t,i):
        x,y,z=p
        amount=(.001 if i>9 else .007)*sin(2*t+s*i*.81)
        return (x+sin(t)*amount,y+cos(t+i*.23)*.008,z-cos(t)*amount)
    profile=[
        (.332,.047,.054,.109,.017,.74),(.394,.053,.063,.109,.006,.79),
        (.409,.063,.064,.107,.004,.82),(.424,.068,.068,.109,.002,.97),
        (.435,.059,.064,.109,-.007,1.),(.451,.063,.067,.106,-.016,.95),
        (.476,.056,.070,.106,-.017,.97),(.514,.064,.076,.105,-.014,1.),
        (.553,.064,.071,.103,-.010,.89),(.581,.073,.077,.105,-.011,1.05),
        (.601,.068,.076,.105,-.013,.84),(.630,.075,.087,.104,-.009,.98),
        (.704,.082,.093,.102,-.006,1.05),(.766,.081,.096,.096,.002,1.02),
        (.814,.079,.094,.091,.003,.94),(.878,.079,.099,.086,.004,.75),
        (.922,.076,.091,.083,.009,.68),(.977,.055,.063,.078,.02,.65)]
    loft([(y,w,h,x*s,z,v) for y,w,h,x,z,v in profile],limb,pants_color,14,deform=pleats)
    # Bias-cut knees, with the side seams already painted on the twill.
    rows=[]
    for y,x,z,w,d in [(.445,.107,-.013,.052,.069),(.471,.106,-.017,.064,.076),
                      (.519,.106,-.016,.067,.081),(.554,.104,-.014,.052,.071)]:
        row=[]
        for k in range(9):
            t=(k/8.-.5)*2.01
            p=(x*s+w*sin(t),y-.014*abs(sin(t)),z-d*cos(t))
            row.append(vert(p,shade(DENIM,.96+.17*cos(t)),limb))
        rows.append(row)
    grids(rows,False)
    # High field boots. A continuous calf shell is soft at the ankle crease.
    x=s*.109
    loft([(.073,.035,.052,x,-.003,.6),(.103,.039,.056,x,.004,.84),
          (.124,.043,.054,x,.004,.88),(.138,.046,.058,x,.002,.62),
          (.15,.048,.065,x,.007,.91),(.185,.045,.059,x,.01,.94),
          (.25,.051,.065,x,.019,.96),(.303,.056,.07,x,.024,1.02),
          (.354,.058,.066,x,.02,1.),(.378,.058,.068,x,.013,.96),
          (.387,.059,.069,x,.008,1.04)],limb,lambda p,t,i: shade(HIDE,1.+.2*cos(t)),14)
    band(.362,x,.016,.061,.05,.073,knee,UMBER,14)
    band(.387,x,.008,.062,.009,.074,knee,BRASS,14)
    band(.339,x,.016,.061,.007,.073,knee,COPPER,14)
    band(.164,x,.006,.052,.027,.067,knee,UMBER,14)
    band(.176,x,.007,.053,.005,.068,knee,COPPER,14)
    # Front gaiter with a brass strip, cross-laces and hardware.
    rows=[]
    for y,r,c in [(.153,.067,.006),(.239,.068,.017),(.320,.071,.023),(.39,.074,.008)]:
        row=[]
        for k in range(7):
            t=(k-3)*.233
            p=(x+.064*sin(t),y+cos(2*t)*.006,c-(r+.005)*cos(t))
            row.append(vert(p,COPPER if k==0 else UMBER,knee))
        rows.append(row)
    grids(rows,False)
    for i in range(3):
        y=.195+i*.043
        for sign in [-1,1]:
            curve([(x+.032*sign,y,-.046),(x,y+.014,-.061),(x-.032*sign,y+.032,-.046)],.0031,knee,COPPER,4)
    softbox((x+s*.06,.364,-.005),(.006,.016,.018),knee,BRASS,8)
    softbox((x+s*.066,.364,-.005),(.003,.009,.01),knee,HIDE,6)
    # Hard sole, heel, toe cap, instep.
    def toe(p,t,i):
        return (p[0]-s*(p[2]+.019)*.074,p[1],p[2])
    loft([(.003,.054,.123,x,-.056),(.011,.06,.131,x,-.057),
          (.033,.06,.132,x,-.058),(.042,.059,.13,x,-.058)],boot,COAL,16,.69,toe)
    loft([(.032,.061,.132,x,-.058,.89),(.038,.061,.133,x,-.058,1.01),
          (.046,.06,.13,x,-.058,1.14)],boot,COPPER,16,.69,toe)
    loft([(.045,.059,.131,x,-.058,.85),(.056,.058,.129,x,-.059,.94),
          (.071,.058,.122,x,-.054,1.),(.081,.056,.102,x,-.036,1.07),
          (.093,.053,.086,x,-.023,1.13),(.119,.05,.067,x,.002,.94),
          (.14,.051,.065,x,.007,.68)],boot,UMBER,16,.72,toe)
    curve([(x+s*.054,.053,-.12),(x+s*.039,.074,-.121),(x+s*.009,.082,-.122),
           (x-s*.028,.077,-.121),(x-s*.042,.054,-.119)],.003,boot,HIDE,5)
    if s == -1:
        # Survey notebook pouch secured around the left thigh.
        for y in (.688,.762):
            band(y,-.102,-.004,.09,.025,.105,thigh,HIDE,14)
        softbox((-.177,.73,-.028),(.029,.074,.061),thigh,UMBER)
        softbox((-.196,.764,-.03),(.019,.035,.064),thigh,shade(COPPER,.85))
        bead((-.212,.741,-.018),.007,thigh,BRASS)


def arm(s):
    A,E,G=[side(s,name) for name in ("Arm","Elbow","Glove")]
    def limb(p):
        return joint(p[1],[(.855,G),(.912,E),(1.057,E),(1.176,A),(1.36,A),(1.466,B)])
    # Loose cream sleeves over a slate underlayer.
    sleeve=[
        (.998,.036,.041,.24,-.03,.76),(1.018,.047,.049,.239,-.02,.92),
        (1.054,.055,.058,.238,.0,.98),(1.089,.051,.052,.242,.013,.91),
        (1.115,.057,.059,.238,.024,.95),(1.162,.051,.052,.23,.016,.82),
        (1.179,.064,.062,.23,.015,1.),(1.21,.061,.064,.226,.006,.89),
        (1.283,.062,.064,.212,.006,.82),(1.355,.058,.059,.198,.005,.78),
        (1.405,.051,.055,.183,.006,.68),(1.444,.019,.021,.166,.003,.58)]
    def wrinkles(p,t,i):
        shift=.0037*sin(2*t+s*.47+i)
        return (p[0]+sin(t)*shift,p[1]+cos(t+i*.26)*.007,p[2]-cos(t)*shift)
    loft([(y,w,d,s*x,z,f) for y,w,d,x,z,f in sleeve],limb,HEMP,12,deform=wrinkles)
    band(1.04,s*.24,-.01,.058,.047,.061,E,shade(HEMP,.91),12,deform=wrinkles)
    band(1.015,s*.24,-.018,.055,.009,.059,E,COPPER,12)
    # Tapered leather gauntlets.
    loft([(.863,.035,.035,s*.231,-.071,.77),(.889,.037,.038,s*.232,-.061,.9),
          (.932,.04,.047,s*.237,-.046,.97),(.996,.052,.053,s*.239,-.029,1.04),
          (1.009,.052,.053,s*.241,-.023,1.1)],limb,HIDE,12)
    band(.988,s*.24,-.03,.054,.024,.057,E,UMBER)
    band(.919,s*.236,-.052,.044,.022,.05,E,UMBER)
    band(.875,s*.231,-.069,.039,.018,.041,limb,INK)
    # A compact rangefinder on one wrist.
    if s>0:
        softbox((s*.279,.951,-.039),(.016,.032,.039),E,COPPER,10)
        softbox((s*.292,.951,-.039),(.007,.029,.029),E,DARK,8)
        softbox((s*.299,.955,-.039),(.004,.021,.021),E,JADE,8)
        cord((s*.303,.942,-.048),(s*.304,.968,-.04),.003,E,MINT,4)
    # Gloves with separate fingers and exposed tips.
    x=s*.232
    loft([(.787,.019,.034,x,-.09,.84),(.8,.024,.04,x,-.09,.94),
          (.829,.026,.044,x,-.087,1.),(.869,.022,.033,x,-.075,.95),
          (.89,.02,.026,x,-.068,.95)],G,BARK,10)
    def fingers(p):
        return joint(p[1],[(.769,side(s,"Tips")),(.782,side(s,"Knuckles")),
                            (.794,side(s,"Knuckles")),(.808,G)])
    for i in range(4):
        z=-.119+.0198*i
        l=[.061,.068,.063,.051][i]
        curve([(x,.816,z+.01),(x+s*.002,.788,z),(x-s*.009,.773,z-.005)],
              [.014,.012,.009],fingers,HIDE,7)
        curve([(x-s*.009,.781,z-.005),(x-s*.018,.805-l,z-.008),
               (x-s*.032,.801-l,z-.006),(x-s*.037,.807-l,z-.004)],
              [.009,.009,.008,.005],fingers,SKIN,7)
    curve([(x-s*.006,.847,-.106),(x-s*.02,.818,-.132),(x-s*.032,.797,-.132)],
          [.018,.015,.012],G,HIDE,8)
    curve([(x-s*.029,.807,-.131),(x-s*.042,.792,-.13),(x-s*.048,.785,-.123)],
          [.011,.01,.007],G,SKIN,7)
    # Stitched panel on the glove back.
    softbox((x+s*.023,.821,-.086),(.004,.016,.024),G,UMBER,6)
    for k in range(3):
        z=-.10+.014*k
        cord((x+s*.027,.81,z),(x+s*.027,.83,z+.006),.00155,G,COPPER,4)


def jacket():
    # Shared hip, curved waist and pieced doublet.
    loft([(.831,.091,.069,0,.016,.64),(.86,.138,.086,0,.015,.78),
          (.902,.157,.098,0,.014,.84),(.969,.153,.099,0,.004,.86),
          (1.013,.128,.085,0,-.002,.81)],P,DENIM,18)
    def drape(pos,t,i):
        x,y,z=pos
        fold=.006*cos(8*t+y*29.)+.003*sin(13*t)
        return x+sin(t)*fold,y+.006*sin(t*3.9+3.5),z-cos(t)*fold
    body=[
        (.943,.167,.114,0,.008,.83),(.973,.161,.111,0,.008,.98),
        (1.029,.135,.093,0,.003,.72),(1.06,.13,.09,0,.003,.88),
        (1.076,.142,.098,0,.0,1.),(1.098,.134,.09,0,.0,.9),
        (1.143,.136,.092,0,-.003,.98),(1.224,.149,.097,0,-.006,.94),
        (1.284,.161,.098,0,-.004,.8),(1.35,.173,.089,0,-.004,.86),
        (1.397,.192,.08,0,-.002,.78),(1.436,.175,.074,0,.006,.67),
        (1.461,.092,.065,0,.006,.66)]
    loft(body,torso,lambda p,t,i:shade(DENIM,.99+.18*cos(3*t+i*.59)),24,.89,drape)
    # Neck beneath the scarf.
    loft([(1.392,.079,.069,0,-.003,.64),(1.468,.064,.055,0,.006,.68),
          (1.527,.051,.051,0,-.004,.84),(1.588,.062,.056,0,-.012,.77)],
         outline,SKIN,16)
    # Leather waistband and brass hook.
    band(1.029,0,.004,.153,.052,.11,P,HIDE,24,.88)
    band(1.052,0,.004,.153,.007,.111,P,COPPER,24,.88)
    band(1.005,0,.004,.154,.005,.111,P,UMBER,24,.88)
    softbox((-.023,1.029,-.111),(.048,.029,.011),P,BRASS,10)
    softbox((-.023,1.029,-.119),(.031,.019,.007),P,HIDE,10)
    cord((-.024,1.029,-.127),(.021,1.029,-.127),.004,P,BRASS,6)
    # Chest closures and belt pockets.
    for i in range(2):
        y=1.097+i*.074
        bead((.021,y,-.108-i*.008),.008,torso,BRASS)
    for i in range(2):
        x=.075+.044*i
        z=-.097+.031*i
        softbox((x,1.002,z),(.021,.034,.022),P,UMBER)
        softbox((x,1.018,z-.011),(.022,.021,.017),P,COPPER)
        bead((x,1.011,z-.027),.005,P,BRASS)

    def rain(p,t,i):
        # The front edge drapes above the belt. The back continues in the
        # separate split mantle below.
        x,y,z=p
        wave=.005*(sin(7*t-.3)+sin(4*t+i*.53))
        hem=(1.-ramp(y,1.23,1.44))
        return (x+sin(t)*wave,y+hem*(-.106*cos(t)**6-.043*sin(t)+.009*sin(6*t)),z-cos(t)*wave)
    cape_profile=[
        (1.242,.311,.147,0,.001,.64),(1.252,.31,.148,0,.001,.77),
        (1.257,.31,.149,0,.001,.9),(1.260,.31,.149,0,.001,.96),
        (1.266,.309,.149,0,.001,.96),(1.27,.307,.149,0,.001,.88),
        (1.277,.305,.147,0,.001,.91),
        (1.292,.302,.143,0,.001,.89),(1.34,.29,.139,0,.002,.98),
        (1.394,.27,.129,0,.004,1.),(1.425,.243,.115,0,.004,1.1),
        (1.453,.181,.094,0,.003,1.),(1.471,.083,.068,0,.003,.73)]
    def dye(p,t,i):
        col=[CLAY,CLAY,EMBER,IVORY,IVORY,APRICOT,EMBER,
             EMBER,EMBER,EMBER,APRICOT,APRICOT,CLAY][i]
        return shade(col,1.+.072*sin(8*t+.2)+.042*sin(4*t+.78*i))
    def shoulder(p):
        x,y,z=p
        w=ramp(abs(x),.141,.238)*ramp(y,1.454,1.353)
        return blend(B,side(x,"Arm"),w) if w>0 else torso(p)
    loft(cape_profile,shoulder,dye,40,.865,rain,ends=(False,True))
    # A cross-body strap and keeper, following the high collar.
    frontstrap=[(-.118,1.032,-.064),(-.087,1.103,-.087),(-.068,1.124,-.116),
                (-.047,1.15,-.154),(-.016,1.215,-.163),(.035,1.269,-.159),
                (.092,1.337,-.15),(.141,1.407,-.113),(.156,1.439,-.084),
                (.159,1.458,-.019),(.152,1.453,.056),(.151,1.426,.112),(.159,1.384,.136)]
    curve(frontstrap,.024,shoulder,HIDE,8,.22,(.8,-.5,.4))
    for s in [-1,1]:
        curve([(x+s*.016,y-s*.009,z-.004) for x,y,z in frontstrap[:9]],
              .00164,shoulder,shade(COPPER,.96),4)
    softbox((.047,1.286,-.165),(.026,.028,.007),torso,BRASS,9)
    softbox((.047,1.286,-.171),(.019,.018,.004),torso,HIDE,8)
    bead((.047,1.286,-.176),.009,torso,COPPER)
    bead((.155,1.395,.133),.012,shoulder,BRASS)
    bead((.155,1.395,.142),.006,shoulder,HIDE)

    # Circular enamel instrument pin. The geometry is shared with the bag.
    compass((-.12,1.38,-.13),.035,B,-1)
    curve([(-.139,1.36,-.131),(-.132,1.327,-.14),(-.129,1.30,-.149),
           (-.123,1.285,-.15)],.0031,B,HEMP,5)
    bead((-.123,1.285,-.15),.008,B,BRASS)


def compass(p,r,j,side):
    def point(x,y,z):
        return a(p,mul((x,y,side*z),r))
    curve([point(0,0,-.24),point(0,0,.1),point(0,0,.22)],[r,.99*r,.92*r],j,BRASS,20)
    curve([point(0,0,.23),point(0,0,.25)],r*.805,j,BLUE,20)
    for k in range(8):
        angle=tau*k/8.
        dx,dy=sin(angle),cos(angle)
        length=.53 if k%2==0 else .68
        cord(point(length*dx,length*dy,.27),point(.79*dx,.79*dy,.27),.034*r,j,IVORY,4)
    for s in [-1,1]:
        tip=point(s*.24,s*.68,.33)
        curve([point(0,0,.31),tip],[.138*r,.018*r],j,IVORY if s==1 else APRICOT,5,.42)
    bead(point(0,0,.35),r*.135,j,GOLD)


def cloak_weights(p):
    return joint(p[1],[(1.20,"Hem"),(1.30,"Flap"),(1.33,"Flap"),(1.419,B)])


def mantle():
    # Dipped asymmetric rear cape with a copper lining. Its motif follows
    # the same curves and bone weights as the fabric.
    def sheet(t,u):
        x=-.007+t*(.163+.016*u)-.014*u
        y=1.414-u*(.247-.061*t+.048*cos(1.9*t+1.38))+.014*t*t
        z=.142+.041*sin(u*1.54)+.024*u*u-.041*t*t
        z+=min(u,0.)*.36
        z+=(.003+.013*u)*sin(4*t+.35)*sin(10*t+u*.8)
        return (x,y,z)
    rows=[]
    v=[-.093,0.,.19,.42,.57,.7,.8,.846,.87,.887,.936,.953,.962,.984,1.]
    for k,u in enumerate(v):
        row=[]
        for i in range(23):
            t=(i/11)-1.
            c = [CLAY,EMBER,EMBER,APRICOT,APRICOT,EMBER,EMBER,EMBER,
                 IVORY,EMBER,CLAY,IVORY,APRICOT,CLAY,CLAY][k]
            col=shade(c,(.85+.15*sin(t*9.+1.3)+.08*sin(t*5.+.34))* (1.0 if i>0 else .7))
            row.append(vert(sheet(t,u),col,cloak_weights))
        rows.append(row)
    grids(rows,False)
    for s in [-1,1]:
        curve([sheet(s,u) for u in v],.004,cloak_weights,CLAY,5)
    # Circular embroidered horizon broken by a long north needle.
    def stitch(x,y):
        p=sheet((x-.006)/.178,.44-y/.317)
        return a(p,(0,0,.005))
    for i in range(2):
        for s in [-1,1]:
            line=[]
            for k in range(16):
                t=.31+(pi-.62)*k/15
                r=.067-.014*i
                line.append(stitch(s*r*sin(t),r*cos(t)))
            curve(line,.0034 if i==0 else .002,cloak_weights,IVORY,5)
    for s in [-1,1]:
        curve([stitch(s*.025,0.),stitch(0.,s*.086),stitch(-s*.025,0.)],.0031,cloak_weights,IVORY,5)
        curve([stitch(0.,0.),stitch(s*.082,0.)],[.004,.002],cloak_weights,IVORY,5)
    bead(stitch(0.,0.),.011,cloak_weights,GOLD)


def bag():
    # The satchel sits behind the waist, below the asymmetric mantle.
    j="Belt"
    softbox((.065,.968,.145),(.115,.086,.049),j,HIDE,14)
    softbox((.065,.97,.161),(.115,.08,.048),j,UMBER,14)
    softbox((.065,.995,.186),(.12,.058,.031),j,shade(COPPER,.85),14)
    curve([(-.034,.966,.216),(-.029,.959,.22),(.067,.952,.222),(.143,.958,.22),
           (.166,.966,.212)],.003,j,BRASS,6)
    for x in [-.007,.136]:
        curve([(x,1.03,.139),(x,1.052,.164),(x,1.04,.212),(x,1.002,.221),
               (x,.962,.22),(x,.931,.216),(x,.914,.207)],.013,j,HIDE,8,.27,X)
        softbox((x,.961,.22),(.018,.018,.005),j,BRASS,6)
        softbox((x,.961,.225),(.012,.013,.003),j,HIDE,6)
        bead((x,.932,.217),.004,j,COPPER)
    compass((.064,.994,.224),.033,j,1)
    # Rolled field charts in a stitched sheath.
    tail=(-.182,.937,.172)
    tip=(-.10,1.129,.181)
    line=lambda t: mix(tail,tip,t)
    curve([(-.132,1.02,.039),(-.146,1.016,.108),line(.381),(-.035,.981,.175)],
          .024,j,HIDE,8,.32,Y)
    curve([tail,tip],.032,j,HEMP,12)
    curve([line(-.06),line(.035),line(.765)],[.03,.044,.043],j,UMBER,12)
    for t in [.012,.305,.728,.896]:
        r=.046 if t<.8 else .034
        cord(line(t-.024),line(t+.024),r,j,BRASS if t<.8 else CLAY,12)
    curve([line(1.),line(1.02)],.025,j,COPPER,12)
    cord(line(1.019),line(1.023),.02,j,IVORY,10)
    cord(line(1.023),line(1.024),.008,j,HIDE,8)


def scarf_path(u):
    return (-.096-.648*u+.046*sin(5.5*u),1.457-.215*u+.052*sin(7.08*u+.34)-.025,
            .076+.612*u+.076*sin(3.65*u))


def scarf():
    def veil(p,t,i):
        x,y,z=p
        return x,y+.018*sin(t+.4)-.021*cos(t)**2+.009*cos(t*3+i*.9),z
    loft([(1.421,.092,.091,0,-.006,.6),(1.452,.135,.12,0,-.002,.75),
          (1.458,.141,.123,.001,-.002,.92),(1.464,.144,.124,.001,0,.92),
          (1.47,.146,.126,.001,.002,.93),(1.478,.144,.124,.001,.002,.92),
          (1.49,.124,.102,.002,-.004,.79),(1.509,.114,.101,0,.001,.98),
          (1.535,.104,.092,0,-.003,.93),(1.543,.075,.069,0,-.004,.97)],B,
         lambda p,t,k: [BLUE,BLUE,JADE,MINT,JADE,JADE,BLUE,JADE,JADE,BLUE][k],28,.96,veil)
    ball((-.104,1.461,.07),(.05,.048,.058),"Knot",BLUE,10,6)
    bead((-.138,1.457,.113),.017,"Knot",BRASS)
    # The six bone tail is curved in bind pose and waves from collar to tip.
    rows=[]
    for i in range(26):
        u=i/25.
        p=scarf_path(u)
        ik=min(4,int(u*6))
        b=blend("Sail"+str(ik),"Sail"+str(ik+1),u*6.-ik)
        row=[]
        for k in range(7):
            t=(k-3)/3.
            v=(.043+.024*u)*t
            twist=sin(u*7.5+.44)
            offset=(.46*twist*v+.067*(1.-abs(t))*u**14,v,.74*twist*v+.009*sin(t*pi))
            col=JADE if k not in (0,6) else MINT
            if i in [20,22]:
                col=GOLD
            elif i in [21,25]:
                col=BLUE
            elif k in (2,4):
                col=shade(col,.83 if k==2 else 1.17)
            row.append(vert(a(p,offset),col,b))
        rows.append(row)
    grids(rows,False)


FACE=[
    # y, width, depth, Z, skin brightness, nose extrusion, nose width
    (1.506,.022,.032,-.039,.75,0.,.014),
    (1.514,.034,.045,-.031,.84,0.,.014),
    (1.524,.046,.062,-.022,.96,0.,.014),
    (1.535,.056,.073,-.014,1.,0.,.014),
    (1.549,.064,.082,-.009,1.,.001,.014),
    (1.563,.07,.088,-.006,1.,0.,.014),
    (1.571,.073,.089,-.005,1.,.008,.016),
    (1.578,.075,.09,-.004,.98,.021,.014),
    (1.584,.077,.092,-.004,1.,.025,.012),
    (1.591,.08,.095,-.005,1.,.019,.011),
    (1.602,.083,.098,-.004,.99,.014,.012),
    (1.612,.084,.100,-.003,.97,.011,.012),
    (1.622,.084,.1,-.002,.94,.008,.011),
    (1.634,.084,.102,-.002,1.,.005,.014),
    (1.645,.086,.106,-.003,1.,.002,.018),
    (1.676,.089,.108,0.,.92,0.,.018),
    (1.703,.084,.105,.005,.85,0.,.018),
    (1.735,.068,.077,.009,.79,0.,.018),
    (1.754,.034,.045,.015,.72,0.,.018),
]


def nose(x,y):
    for l,h in zip(FACE,FACE[1:]):
        if l[0]<=y<=h[0]:
            t=ramp(y,l[0],h[0])
            _,w,d,z,_,r,f=[b*t+a*(1.-t) for a,b in zip(l,h)]
            bulge=r*exp(-(x/f)**2)
            socket=.005*exp(-((abs(x)-.034)/.021)**2-((y-1.617)/.012)**2)
            chin=.004*exp(-(x/.023)**2-((y-1.55)/.014)**2)
            return z-d*sqrt(max(.0,1.-(x/w)**2))-bulge+socket-chin
    return -.08


def mark(x,y,w=0.):
    return (x,y,nose(x,y)-w)


def features():
    def sculpt(p,t,i):
        if cos(t)<0.:
            return p
        return mark(p[0],p[1])
    def pigment(p,t,i):
        x,y,z=p
        if cos(t)<=.0:
            return SKIN
        warm=exp(-((y-1.59)/.017)**2-((abs(x)-.046)/.028)**2)
        return mix(rgb(LIGHTSKIN),rgb(BLUSH),.81*warm)
    loft([(y,w,d,0,z,f) for y,w,d,z,f,_,_ in FACE],H,pigment,48,deform=sculpt)
    for s in [-1,1]:
        ball((s*.083,1.59,.0),(.017,.034,.02),H,BLUSH,10,7)
        ball((s*.095,1.595,-.005),(.006,.02,.013),H,SKIN,9,6)
        bead((s*.094,1.57,-.004),.008,H,BRASS)
        if s==1:
            cord((s*.093,1.563,-.005),(s*.093,1.542,-.012),.0025,H,COPPER)
            bead((s*.093,1.537,-.012),.006,H,MINT)
        # Tapered brows and inset eyes. Whites are ivory rather than pure white.
        base=1.617
        eye="Blink"
        def point(u,v,d=.003):
            return mark(s*(.034+u*.020),base+v,d)
        row1=[]
        row2=[]
        for i in range(13):
            t=i/6.-1.
            lift=(1.-t*t)**.68
            row1.append(vert(point(t,-.0062*lift+t*.0022),IVORY,eye))
            row2.append(row1[-1] if i in (0,12) else vert(point(t,.0078*lift+t*.0022),HEMP,eye))
        grids([row1,row2],False,s<0)
        def iris(radius,thickness,pig,up=0.,right=0.):
            center=vert(point(right,up,thickness),pig,eye)
            edges=[]
            for i in range(14):
                t=tau*i/14.
                edges.append(vert(point(right+radius/.02*cos(t),
                                        max(-.0062,min(.0075,up+radius*sin(t))),thickness),
                                  shade(pig,1.-.2*sin(t)),eye))
            for i in range(len(edges)):
                v,w=edges[i],edges[(i+1)%len(edges)]
                F.append((center,w,v) if s>0 else (center,v,w))
        iris(.0086,.0047,HAIR)
        iris(.0068,.0057,COPPER)
        iris(.0047,.0067,DARK)
        iris(.0024,.0077,IVORY,.0024,-.14*s)
        curve([point(t,.0078*max(0.,1.-t*t)**.68+t*.0022,.0062) for t in [-1.,-.64,-.32,.0,.43,.72,1.,1.23]],
              [.0006,.00145,.00185,.0022,.0026,.0023,.0014,.0003],eye,DARK,6)
        curve([point(t,-.0063*(1.-t*t)**.68+t*.0022,.0041) for t in [-.65,-.27,.16,.56,.96]],
              [.0003,.00054,.00074,.00095,.0012],eye,UMBER,5)
        curve([point(u,v,.0026) for u,v in [(-1.,.015),(-.5,.017),(.3,.022),(.8,.0235),(1.36,.0185)]],
              [.002,.0037,.004,.003,.00072],H,HAIR,7,.64,Y)
        # Warm cheek markings and a few freckles below the eyes.
        for k in range(3):
            x=s*(.042+k*.0055)
            y=1.594+.003*sin(k*2.)
            bead(mark(x,y,.00035),.00124,H,OCHRE)
        curve([mark(s*x,y,.0009) for x,y in [(.004,1.574),(.009,1.573),(.012,1.576)]],
              [.00035,.00148,.00032],H,OCHRE,5)
    curve([mark(x,1.549+.003*(abs(x)/.021)**2,.0016) for x in [-.02,-.012,-.004,.0,.008,.014,.021]],
          [.0004,.002,.0023,.002,.0022,.00184,.0003],H,"a64939",7,.7,Y)
    curve([mark(x,1.548-.0008*cos(x/.016*pi),.0021) for x in [-.015,-.009,0.,.01,.015]],
          [.00032,.0012,.00175,.0013,.00034],H,"ec926d",6)


def hair():
    # One fitted dark cap below overlapping locks.
    def crown(p,t,i):
        x,y,z=p
        drop=(.052-.049*cos(t))*max(0.,1.-(y-1.662)/.111)
        return (x,y-drop,z)
    loft([(1.657,.094,.114,0,.002,.8),(1.69,.098,.117,0,.005,.94),
          (1.722,.093,.107,0,.012,1.),(1.75,.079,.088,0,.01,1.1),
          (1.77,.058,.063,0,.01,1.12),(1.78,.018,.021,.006,.005,1.09)],
          H,HAIR,24,deform=crown,ends=(False,True))
    def lock(points,r,tones=(HAIR,LOCK),j=H,flat=.62):
        def pigment(i,k):
            if k in (0,4):
                return shade(tones[0],.85)
            if i in (1,2) and k in (2,6):
                return shade(tones[1],1.15)
            if k in (1,5):
                return tones[1]
            return tones[0]
        # Cut corners once along each strand to keep the silhouette smooth.
        path,thickness=[points[0]],[r[0]]
        for i in range(1,len(points)-1):
            for neighbor in (i-1,i+1):
                path.append(mix(points[i],points[neighbor],.225))
                thickness.append(.82*r[i]+.18*r[neighbor])
        curve(path+[points[-1]],thickness+[r[-1]],j,HAIR,8,flat,stripe=pigment)
    # Side-swept fringe in overlapping arcs.
    for i in range(5):
        u=i/4.
        lock([(.066-.045*u,1.715+.05*u,-.039),
              (.04-.057*u,1.713+.009*u,-.096),
              (.013-.074*u,1.679-.006*u,-.113+.018*u),
              (-.014-.067*u,1.66-.022*u,-.108+.043*u),
              (-.035-.048*u,1.646-.047*u,-.1+.055*u)],
             [.015,.029,.024,.017,.0016],
             (HAIR,LOCK if i%2 else SHEEN),flat=.51)
    for s in [-1,1]:
        # Long cheek-framing side locks.
        lock([(s*.067,1.71,-.054),(s*.079,1.673,-.061),
              (s*.079,1.621,-.044),(s*.083,1.589,-.028),
              (s*.072,1.555,-.041)],[.015,.025,.02,.013,.0015])
        for i in range(4):
            u=i/3.
            lock([(s*(.048+.021*u),1.72-.11*u,-.037+.095*u),
                  (s*(.086+.004*u),1.698-.092*u,-.004+.061*u),
                  (s*(.082-.016*u),1.68-.087*u,.068+.036*u),
                  (s*.046,1.699-.073*u,.106+.013*u),
                  (-s*.014,1.69-.083*u,.118+.014*u)],
                 [.015,.024,.023,.016,.001],
                 (HAIR,LOCK if i%2 else SHEEN))
        for i in range(2):
            x=s*(.057+i*.015)
            lock([(x,1.667,.037),(x,1.608,.056),(1.12*x,1.573,.066),
                  (1.34*x,1.544,.085)],[.022,.022,.014,.0015])
    for i in [-2,-1,0,1,2]:
        x=i*.023
        lock([(x+.027,1.736,-.036),(x+.002,1.76-abs(i)*.004,.0),
              (x,1.738,.072),(x*.64,1.692,.111),
              (x*.33,1.681,.142)],[.012,.028,.027,.022,.003],
             (LOCK if not i else HAIR,SHEEN if i%2 else LOCK))
    # Narrow highlights follow the two loose strands in front of the part.
    lock([(.059,1.711,-.05),(.072,1.688,-.083),(.061,1.658,-.092),
          (.043,1.644,-.096)],[.006,.009,.005,.0008],(HAIR,SHEEN),flat=.64)
    lock([(.043,1.729,-.065),(.033,1.718,-.109),(-.007,1.695,-.13),
          (-.036,1.673,-.109),(-.059,1.641,-.092)],
         [.004,.008,.009,.005,.0006],(LOCK,SHEEN),flat=.5)
    # Brass hair clasp and dark tied ponytail.
    tie="Tie"
    ball((.006,1.685,.116),(.049,.052,.035),H,DARK,11,7)
    cord((.004,1.679,.124),(.006,1.688,.143),.047,H,CLAY,12)
    cord((.005,1.684,.132),(.005,1.687,.138),.0485,H,BRASS,12)
    for i in range(4):
        v=i/3.
        side=(v-.5)*.062
        lock([(.003+side*.78,1.693,.141),(.012+side,1.71-.049*v,.172),
              (.026+side*1.22,1.677-.053*v,.201),(.05+side,1.615-.066*v,.212),
              (.021+side,1.556-.085*v,.238)],
              [.024,.043,.035,.021,.001],(HAIR,LOCK if i%2 else SHEEN),tie,.52)


if __name__ == "__main__":
    rig()
    for s in [-1,1]:
        leg(s)
        arm(s)
    jacket()
    mantle()
    bag()
    scarf()
    features()
    hair()
    mesh(TARGET)
