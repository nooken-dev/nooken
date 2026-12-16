"""Bake the cypress and unfurling bracken as one draw per species."""

from math import pi, tau, sin, cos, sqrt, floor, ceil
from random import Random
from build import (OUT, UP, SUN, EAST, Surface, add, sub, dot, cross, unit, byte,
                   scale, lerp, blend, ramp, radial, image, save)


SIZE=512
TILE=256
ROWS=239
SOLID=(.25,.973)


def masks():
    """Cypress sprays, a pinnate frond, bark and solid texels for stems."""
    rng=Random(7228)
    w=rng.uniform
    data=bytearray(SIZE*SIZE*4)
    for i in range((ROWS*2+3)*SIZE,SIZE*SIZE):
        data[4*i:4*i+4]=bytes((133,133,133,255))

    def brush(p,q,width,value,stem=False,warmth=0.):
        x,y=p
        a,b=q
        dx,dy=a-x,b-y
        length=sqrt(dx*dx+dy*dy)
        if length<.002:
            return
        curl=w(-.16,.16)
        for j in range(max(4,floor((min(b,y)-width)*ROWS)),min(ROWS-5,ceil((max(b,y)+width)*ROWS))):
            for i in range(max(4,floor((min(a,x)-width)*TILE)),min(TILE-4,ceil((max(a,x)+width)*TILE))):
                u=((i+.5)/TILE-x)/length
                v=((j+.5)/ROWS-y)/length
                t=(u*dx+v*dy)/length
                if not 0.<=t<=1.:
                    continue
                r=(u*dy-v*dx)/width
                if stem:
                    if abs(r)>1.-t*.51:
                        continue
                    tone=value
                else:
                    r+=curl*sin(pi*t)
                    spread=sin(pi*t)**.71*(1.12-.26*t)
                    if abs(r)>spread*(.91+.09*((t*9)%1.)):
                        continue
                    tone=value+.24*(t-.4)
                    if r>.0:
                        tone+=.056
                    if abs(r)<.086:
                        tone+=.191
                index=((tile//2*ROWS+j)*SIZE+tile%2*TILE+i)*4
                data[index:index+4]=bytes((byte(tone+warmth),byte(tone),byte(tone-.33*warmth),255))

    for tile in range(3):
        evergreen=tile<2
        def stem(t):
            curl=.027 if tile%2 else -.032
            return (.5+curl*sin(pi*t*1.5),.97-.89*t)

        for j in range(7):
            brush(stem(j/7.),stem((j+1)/7.),.018-.0015*j,.66,True,.09)
        count=17 if evergreen else 19
        for i in range(count):
            t=(i+.6)/count
            side=-1 if (i+tile)%2 else 1
            p=stem(t*.95)
            if evergreen:
                width=(.34+.043*sin(8.*t))*sin(pi*(.14+.84*t))**.64
                end=(p[0]+side*width,p[1]-w(.057,.12)-.057*t)
                brush(p,end,.017,.39+t*.11,True)
                for k in range(10):
                    f=.08+.095*k
                    base=(blend(p[0],end[0],f),blend(p[1],end[1],f))
                    length=w(.094,.154)*(1.-.24*t)
                    angle=w(.82,1.32) if k%2 else w(.08,.58)
                    q=(base[0]+side*length*cos(angle),base[1]-length*sin(angle))
                    brush(base,q,w(.016,.032),w(.18,.64)+.16*t,False,.036)
            else:
                span=.43*sin(pi*(.067+t*.899))**.66*w(.91,1.02)
                tip=(p[0]+side*span,p[1]-.045-w(.01,.074))
                brush(p,tip,w(.038,.057)*(1.-t*.40),w(.32,.69)+.09*t)
                for j in range(5):
                    u=.11+.168*j
                    a=(blend(p[0],tip[0],u),blend(p[1],tip[1],u))
                    b=(a[0]+span*.23*side,a[1]-.034*(1.-u))
                    brush(a,b,.017,.55+.13*t,False,.04)
        brush(stem(.83),(.47 if tile%2 else .55,.016),.048,.71)
    # The fourth tile gives the lower trunk a weathered grain and moss.
    for j in range(ROWS):
        y=tau*j/ROWS
        for i in range(TILE):
            u=tau*i/TILE
            t=u+.075*sin(2.*y+sin(4.*u))+.034*sin(6.*y+sin(7.*u))
            flute=.21*cos(t*12.)+.11*sin(t*29.+y)+.083*cos(46.*t)
            cut=ramp(.61,.94,sin(24.*t-1.03*sin(y*2.)))
            moss=ramp(4.23,5.91,y+.61*sin(6.*t)+.55*cos(23.*t+11.*y))
            tone=.58+flute-.29*cut+w(-.025,.025)
            idx=((ROWS+j)*SIZE+TILE+i)*4
            data[idx:idx+4]=bytes((byte(tone-.21*moss),byte(tone+.18*moss),byte(tone-.24*moss),255))
    image(OUT/"sprigs.png",SIZE,4,data)


def lin(hexcode):
    return tuple((int(hexcode[i:i+2],16)/255.)**2.2 for i in range(0,6,2))


FIR=[lin(t) for t in ("183537","265449","3b7861","81aa5f","b4cf63")]
FERN=[lin(t) for t in ("113535","226342","468039","8fb53b","d2db59")]
BARK=[lin(t) for t in ("422e2b","533e37","76503f","806045","94694a")]


def hue(palette,key):
    t=max(0.,min(3.999,key*4.))
    i=int(t)
    return lerp(palette[i],palette[i+1],t-i)


def point(surface,p,n,color,uv,flex):
    idx=surface.vertex(p,n,color,uv)
    surface.colors[idx]=surface.colors[idx][:3]+(byte(flex),)
    return idx


def tube(surface,path,radii,sides,pigments,flex,bark=False):
    old=None
    u=EAST
    for i,p in enumerate(path):
        axis=unit(sub(path[min(len(path)-1,i+1)],path[max(0,i-1)]))
        if abs(dot(axis,u))>.97:
            u=UP if abs(axis[1])<.97 else EAST
        v=unit(cross(axis,u))
        u=unit(cross(v,axis))
        ring=[]
        for j in range(sides+int(bark)):
            t=tau*j/sides
            n=add(scale(u,cos(t)),scale(v,sin(t)))
            q=add(p,scale(n,radii[i]*(1.+.057*sin(t*3.+i*.47))))
            c=scale(pigments[i],.92+.17*sin(t*3.))
            uv=SOLID
            if bark:
                uv=(.513+.47*j/sides,.915-.412*ramp(-.37,1.8,p[1]))
            ring.append(point(surface,q,n,c,uv,flex[i]))
        if old:
            surface.join(old,ring,not bark)
        old=ring
    for j in range(1,sides-1):
        surface.tris.append((old[0],old[j],old[j+1]))


def uv(tile,across,u):
    return ((tile%2+.5+.5*across)/2.,(tile//2+1.-u)*ROWS/SIZE)


def trunk(y):
    # The foot stays vertical for collision. Only the upper leader sweeps.
    x=.045*sin(3.*y)-.13*ramp(.58,2.33,y)-.155*ramp(2.74,3.34,y)
    return (x,y,.047*sin(3.76*y)*ramp(.12,1.37,y))


def cypress():
    rng=Random(383)
    w=rng.uniform
    c=Surface("Cypress")
    heights=[-.47,-.04,.08,.24,.54,.92,1.34,1.8,2.32,2.76,3.05,3.23]
    radii=[.162,.144,.121,.096,.079,.068,.056,.043,.033,.02,.016,.007]
    tube(c,[trunk(y) for y in heights],radii,12,
         [hue(BARK,.48-.12*y) for y in heights],[0.]*len(heights),True)
    for i in range(5):
        angle=i*tau/5.+.25
        path=[add(trunk(.195),scale(radial(angle),.057)),
              add(trunk(.047),scale(radial(angle+.08),.125)),
              add(trunk(-.114),scale(radial(angle+.24),.233))]
        tube(c,path,[.04,.051,.027],5,[hue(BARK,.29)]*3,[0.]*3,True)

    def bough(base,end,angle,width,key,tip,roll):
        tile=rng.randrange(2)
        normal=unit(radial(angle,.32))
        tangent=unit(sub(end,base))
        rim=radial(angle+pi*.5)
        edge=unit(add(scale(rim,cos(roll)),scale(cross(rim,tangent),sin(roll))))
        curl=w(-.075,.075)
        prev=None
        for u,span in [(0.,.56),(.33,.99),(.65,.98),(1.,.41)]:
            row=[]
            center=lerp(base,end,u)
            center=add(center,scale(normal,.061*sin(pi*u)))
            center=add(center,scale(edge,curl*sin(pi*u)))
            for s in [-1.,0.,1.]:
                p=add(center,scale(edge,s*width*span))
                p=add(p,scale(normal,(1.-abs(s))*.28*width))
                n=unit(add(normal,add(scale(edge,.5*s),scale(UP,(u-.4)*.88))))
                tint=hue(FIR,key+.37*u+.065*s+.061*sin(p[1]*11.22))
                motion=(.14+.57*tip)*u
                row.append(point(c,p,n,tint,uv(tile,s*span,u),motion))
            if prev:
                c.join(prev,row)
            prev=row

    for j in range(42):
        t=j/41.
        angle=j*2.399963+.76*sin(1.7*j)
        wind=(-.16*t,.0,.0)
        low=.37+t*2.47+w(-.06,.055)
        outward=radial(angle)
        start=trunk(low)
        spread=(.4+.15*sin(pi*t))*(1.-.66*t)*w(.75,1.12)
        span=w(.525,.85)*(1.-.43*t)
        end=add(trunk(low+span),add(scale(outward,spread),wind))
        key=.17+.23*t+w(-.124,.092)+.081*dot(SUN,outward)
        bough(start,end,angle,.27-.13*t,key,t,w(-.48,.48))
        # A staggered counter-spray catches side light on the outside of
        # each bough, leaving irregular openings around the leader.
        side_base=lerp(start,end,.35)
        turn=angle+w(.46,1.06)*(1. if j%2 else -1.)
        side_end=add(trunk(low+span*.88),add(scale(radial(turn),spread*1.19),wind))
        bough(side_base,side_end,turn,.196-.071*t,key+.048,t,w(-.98,.98))
    for j in range(8):
        angle=j*2.399963
        top=2.34+j*.093
        end=add(trunk(top),scale(radial(angle),.216))
        bough(trunk(top-.57),end,angle,.194,.342+.088*sin(angle),.87,.52)
    for j in range(5):
        end=add(trunk(3.35-.05*j),scale(radial(j*2.39),.048+.014*j))
        bough(trunk(2.74),end,2.39*j,.145-.013*j,.52+.035*sin(j),1.,0.)
    return c

def bracken():
    rng=Random(124)
    w=rng.uniform
    fern=Surface("Bracken")
    for idx,(x,z,size,blades) in enumerate([(-.043,.015,1.,11),(.252,.023,.68,7),(-.248,-.101,.59,6)]):
        center=(x,-.058,z)
        for j in range(blades):
            t=j/blades
            angle=2.399963*j+idx*1.38+w(-.34,.34)
            edge=radial(angle+pi*.5)
            forward=radial(angle)
            outward=w(.315,.49)*size*(1.22-.87*t)
            height=w(.425,.58)*size*(.78+.25*t)
            droop=w(.13,.24)*size*(1.1-t)
            twist=w(-.56,.56)
            width=w(.064,.092)*size
            key=w(.11,.26)+t*.108
            tile=2
            prev=None
            # An arched midrib with pinnate leaflets. The lower leaf bases
            # converge below soil so a cluster still reads on a slope.
            for i in range(9):
                u=i/8.
                p=add(center,scale(forward,(.32*u+.68*u*u)*outward))
                p=add(p,(0.,height*sin(pi*.60*u)-droop*u*u*u,0.))
                p=add(p,scale(edge,twist*u*u*.109))
                slope=height*pi*.60*cos(pi*.60*u)-3.*droop*u*u
                n=unit(add(scale(forward,-slope),scale(UP,(.32+1.36*u)*outward)))
                across=unit(add(edge,scale(n,sin(u*4.1)*twist)))
                span=.58+.42*sin(pi*u)**.73
                row=[]
                for s in (-1.,0.,1.):
                    q=add(p,scale(across,s*span*width))
                    q=add(q,scale(n,abs(s)*width*.19*span))
                    normal=unit(add(n,add(scale(UP,.62),scale(across,-.25*s))))
                    color=hue(FERN,key+.53*u+.065*dot(normal,SUN)+.034*s)
                    row.append(point(fern,q,normal,color,uv(tile,s*span,u),.26*u*u))
                if prev:
                    fern.join(prev,row)
                prev=row
        # Young gold-green fiddleheads catch the light above the dark rosette.
        for shoot in range(2 if idx==0 else 1):
            direction=radial(2.16*idx+shoot*2.35)
            shift=w(.069,.121)
            height=w(.406,.526)*size*(1. if shoot==0 else .88)
            points=[]
            for i in range(6):
                t=i/5.
                p=add(center,scale(direction,t*shift))
                points.append(add(p,(0.,t*height,0.)))
            anchor=add(points[-1],scale(direction,.029*size))
            for i in range(1,13):
                t=i/12.
                a=t*2.32*pi
                d=add(scale(direction,-cos(a)),scale(UP,sin(a)))
                points.append(add(anchor,scale(d,.028*size*(1.-.74*t))))
            tube(fern,points,[size*(.0041+.0022*ramp(4,13,i)) for i in range(len(points))],
                 5,[lerp(lin("386832"),lin("dfb349"),ramp(0,8,i)) for i in range(len(points))],
                 [.16*ramp(0,5,i) for i in range(len(points))])
    return fern


if __name__=="__main__":
    masks()
    plants=[cypress(),bracken()]
    for plant in plants:
        limits=[(round(min(column),3),round(max(column),3)) for column in zip(*plant.positions)]
        print(plant.name,limits)
        if len(plant.tris)>1800 or any(dot(n,n)<.99 for n in plant.normals):
            raise ValueError("Invalid sprig budget or normals")
    save(OUT/"sprigs.glb",plants,"Wayside")
