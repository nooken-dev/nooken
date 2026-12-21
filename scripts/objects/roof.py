"""Modular roofs. Six shared meshes cover all sixteen local exposure masks.

Slope tiles are clipped to the diagonal hips of adjoining eaves. The central
flat terrace is invariant under quarter-turns, including at a grid seam.
"""
from clay import *

RUN=.925
PITCH=.579
BASE=.134
NROW=5
TILE=paint('main','shingle',.76)
SHADOW=paint('shade','shingle')
RIDGE=paint('main','shingle',.95)


def rise(d):
    return BASE+d*PITCH


def clip(shape,measure):
    """Clip a convex tile outline to one plane of its roof pitch."""
    if not shape:return []
    result=[]
    for a,b in zip(shape[-1:]+shape[:-1],shape):
        d0,d1=measure(*a),measure(*b)
        if (d0>=0)!=(d1>=0):
            t=d0/(d0-d1)
            result.append((a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t))
        if d1>=0:result.append(b)
    return result


def course(shape,c,lo=None,hi=None):
    """A convex sloped panel, or a shingle with rolled nose and eased rim."""
    if len(shape)<3:return
    area=sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(shape,shape[1:]+shape[:1]))
    if area<.00001:return
    m=len(shape)
    cx=sum(p[0] for p in shape)/m;cd=sum(p[1] for p in shape)/m
    pts,norms,faces=[],[],[]
    normal=V((0,1,PITCH)).normalized()
    rows=[(0.,0.),(0.,1.)] if lo is None else [(0.,0.),(0.,.51),(.074,.907),(.125,1.)]
    for j,(inset,blend) in enumerate(rows):
        base=len(pts)
        for i,(x,d) in enumerate(shape):
            dx,dd=cx-x,cd-d
            u=x+dx*inset;v=d+dd*inset
            if lo is None:
                h=.058 if j==0 else rise(v)
            else:
                lip=.018*(1.-(v-lo)/(hi-lo))
                h=rise(v)-.006+(.031+lip)*blend
            pts.append((u,h,1.-v))
            before,after=V(shape[i-1]),V(shape[(i+1)%m])
            tangent=(after-V((x,d))).normalized()+(V((x,d))-before).normalized()
            side=V((tangent.y,0,tangent.x)).normalized()
            if lo is None:n=normal if j else side
            else:n=side.lerp(normal,[.0,.126,.61,1.][j]).normalized()
            norms.append(n)
            if j>0:
                l=base-m+i;r=base-m+(i+1)%m
                faces.append((l,r,r+m,l+m))
    # Centred cap provides a gentle clay swell, avoiding a perfectly flat tile.
    centre=len(pts)
    h=rise(cd) if lo is None else rise(cd)+.030+.018*(1.-(cd-lo)/(hi-lo))
    pts.append((cx,h,1.-cd));norms.append(normal)
    end=m*(len(rows)-1)
    faces.extend((centre,end+i,end+(i+1)%m) for i in range(m))
    add(pts,norms,faces,c)


def slope(left,right):
    x0,x1=(-1+RUN if left else -1),(1-RUN if right else 1)
    course([(-.993 if left else -1.,.007),(.993 if right else 1.,.007),(x1,RUN),(x0,RUN)],SHADOW)
    for j in range(NROW):
        lo=j*RUN/NROW;hi=(j+1)*RUN/NROW
        a=-1.-(j%2)/6
        while a<.999:
            b=a+1./3
            l=max(-1.,a+.0025);r=min(1.,b-.0025)
            # Each row laps over the previous row. Rounded leading corners
            # create a scalloped shadow under the lower edge of the tile.
            outline=[(l,lo+.034),(l+.009,lo+.009),(l+.032,lo+.002),
                     (r-.032,lo+.002),(r-.009,lo+.009),(r,lo+.034),
                     (r,hi+.002),(l,hi+.002)]
            if left:outline=clip(outline,lambda x,d:1.+x-d)
            if right:outline=clip(outline,lambda x,d:1.-x-d)
            tint=.871+.157*SEED.random()
            course(outline,paint(TILE,factor=tint),lo,hi)
            a=b
    # All four diagonal seams belong to the clockwise face alone.
    if right:
        def hip(t):return V((1.-t,rise(t)+.041-.03*clamp((t-.756)/.169),1.-t))
        for j in range(NROW):
            a=max(.034,j*RUN/NROW);b=(j+1)*RUN/NROW
            rod(hip(a),hip(b),.037,RIDGE,.031,12,.004)
    rod((x0,.68,1.-RUN),(x1,.68,1.-RUN),.03,RIDGE,n=14,bevel=.003)


def roof(mask):
    sides=[(mask>>i)&1 for i in range(4)]
    # A closed soffit looks finished when the roof is visible from below.
    slab((0,.048,0),(2.,.096,2.),OAK,.014,.006,n=2)
    slab((0,.113,0),(1.994,.055,1.994),HONEY,.012,.004,n=2)
    for i,exposed in enumerate(sides):
        if exposed:
            with at((0,0,0),ry(i*pi/2)):
                slope(sides[(i-1)%4],sides[(i+1)%4])
    xmin=-1+RUN*sides[3]
    xmax=1-RUN*sides[1]
    zmin=-1+RUN*sides[2]
    zmax=1-RUN*sides[0]
    # Cap the central section. These ceramics read identically from any side.
    slab(((xmin+xmax)*.5,.362,(zmin+zmax)*.5),(xmax-xmin,.625,zmax-zmin),SHADOW,.009,.004,n=2)
    for j in range(6):
        z0=max(zmin,-1+j/3)+.002
        z1=min(zmax,-1+(j+1)/3)-.002
        if z1-z0<.028:continue
        for i in range(6):
            x0=max(xmin,-1+i/3)+.002
            x1=min(xmax,-1+(i+1)/3)-.002
            if x1-x0<.028:continue
            c=paint(TILE,factor=.933+SEED.random()*.145)
            slab(((x0+x1)*.5,.688,(z0+z1)*.5),(x1-x0,.044,z1-z0),c,.019,.009,n=2,steps=1)


ROOFS={'roof':15,'roof_centre':0,'roof_eave':1,'roof_corner':3,'roof_ridge':5,'roof_end':7}
RECIPES={key:(lambda mask=mask:roof(mask),(2.,2.,.71)) for key,mask in ROOFS.items()}
