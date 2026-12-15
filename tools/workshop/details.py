"""Desk stationery, brass findings and linework at miniature scale."""
from clay import *

PAPER=paint('fff1ce','felt')
CREAM=paint('fff6df','felt')
MANILA=paint('deb880','felt')
RED=paint('de5141','enamel')
DARK_RED=paint('953742','textile')
TEAL=paint('257e70','enamel')
PINE=paint('1e5551','plastic')
LAGOON=paint('5bc1a0','felt')
BRIGHT=paint('ffcf55','plastic')
GILT=paint('e79d42','brass')
BLACK=paint('3e3a46','metal')
LEAD=paint('26323e','rubber')


def print_bar(x,y,z,w,h,c,rot=I):
    """Ink on the sheet, subtly softened at both ends."""
    small((x,y,z),(w,h,.0011),c,min(h*.44,w*.42),.00022,rot)


def seal(pos,r,rot=I):
    with at(pos,rot):
        # Flowing wax perimeter, stamped with the studio sprout.
        for j in range(11):
            a=TAU*j/11
            t=.74+.05*cos(5*a)
            coin((cos(a)*r*t,sin(a)*r*t,0),r*(.24+.03*sin(3*a)),r*.16,RED,n=8)
        coin((0,0,.07*r),.9*r,.28*r,RED,n=24)
        coin((0,0,.203*r),.686*r,.062*r,paint(RED,factor=.52),n=24)
        torus((0,0,.212*r),.666*r,r*.064,RED,F,22,6)
        seed(0,0,.241*r,r*1.23,BRASS)


def pencil(origin,rot=I,r=.014,h=.36,c=BRIGHT):
    with at(origin,rot):
        # Sharpened hexagonal cedar, ferrule and a soft pink eraser.
        cyl((0,.057*h,0),r,.106*h,paint('ff8468','rubber'),n=10,bevel=r*.39)
        cyl((0,.124*h,0),r*1.073,.088*h,SILVER,n=12,bevel=.001)
        for y in [.099,.149]:
            cyl((0,y*h,0),r*1.128,.006*h,SLATE,n=12,bevel=0)
        cyl((0,.507*h,0),r*1.11,.686*h,c,n=6,bevel=.0011,steps=1)
        cyl((0,.906*h,0),r*1.09,.119*h,HONEY,n=6,bevel=0,top=r*.378)
        cyl((0,.979*h,0),r*.391,.043*h,LEAD,n=6,bevel=0,top=r*.08)


def screw(pos,r=.011,rot=I):
    with at(pos,rot):
        coin((0,0,0),r,r*.71,SILVER,n=10)
        print_bar(0,0,r*.372,r*1.34,r*.21,SLATE,rz(.676))

