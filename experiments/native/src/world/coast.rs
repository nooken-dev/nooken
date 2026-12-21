use super::{fixtures::*,geometry::*};
use crate::island::{ARCHIVE,OBSERVATORY,BENCH,xyz};
use bevy::{math::vec3 as v,prelude::*};
use std::f32::consts::TAU;

fn pine(m:&mut Model,p:Vec3,h:f32,seed:i32) {
    let joint=p+v(-0.07,h*0.47,0.);
    m.taper(p,joint,h*0.058,h*0.032,9,WOOD);
    for i in 0..7 {
        let n=i+seed;
        let out=radial(i as f32*2.41)*h*0.29*random(n+9);
        let pt=p+out+Vec3::Y*h*(0.75+0.23*random(n));
        m.taper(joint,pt,h*0.029,h*0.012,7,0x78432d);
        m.ball(pt,v(0.29,0.145,0.25)*h,shade(0x327052,0.83+0.49*random(n+7)));
        for j in 0..4 {
            let q=pt+radial(j as f32*1.52)*h*0.17+Vec3::Y*h*0.075;
            m.leaf(q,v(0.19,0.108,0.175)*h,shade(0x659039,0.81+random(n+j+38)*0.42));
        }
    }
}

fn shrub(m:&mut Model,p:Vec3,s:f32,i:i32) {
    m.leaf(p+Vec3::Y*s*0.25,v(0.55,0.51,0.5)*s,shade(0x447643,0.75+0.39*random(i)));
    for j in 0..6 {
        let a=i+j*21;
        let r=radial(a as f32*1.71);
        let end=p+r*0.45*s+Vec3::Y*s*(0.22+random(a+7)*0.4);
        m.leaf(end,v(0.265,0.28,0.26)*s,shade(0x79a335,0.73+0.48*random(a+2)));
        if a%3==0 {
            let c=[0xffcc3d,0xfff1cf,0xf37855,0xef9ab1][a.unsigned_abs() as usize%4];
            m.leaf(end+Vec3::Y*0.24*s,Vec3::splat(0.105*s),c);
        }
    }
}

fn flowers(m:&mut Model, base:Vec3, seed:i32) {
    pot(m,base,0.398);
    let root=base+Vec3::Y*0.627;
    for j in 0..26 {
        let i=seed+j*13;
        let out=radial(i as f32*2.37);
        let top=root+out*(0.12+random(i+12)*0.32)+Vec3::Y*(0.29+random(i)*0.477);
        m.taper(root,top,0.018,0.011,5,0x42693b);
        m.leaf(root+out*0.25+Vec3::Y*(random(i+7)*0.226),v(0.158,0.225,0.137),shade(0x65943d,0.78+random(i+21)*0.43));
        if j%3!=0 {
            let c=if j%2==0 {0x9870c9}else{0x7158b0};
            for n in 0..3 {
                let r=0.059-n as f32*0.008;
                m.leaf(top+Vec3::Y*n as f32*0.073,v(r,0.079,r),shade(c,0.95+0.1*n as f32));
            }
        } else {
            for n in 0..5 {
                let offset=radial(TAU*n as f32/5.)*0.066;
                m.leaf(top+offset,v(0.054,0.044,0.055),if j%2==0 {0xffead0}else{0xff8564});
            }
            m.leaf(top+Vec3::Y*0.037,Vec3::splat(0.042),GOLD);
        }
    }
}
fn paving(m:&mut Model) {
    m.block(v(0.,-0.95,0.),v(26.,1.72,20.1),0xaa8255);
    m.block(v(0.,-0.067,0.),v(25.8,0.092,19.88),0x81a841);
    m.block(v(0.,-0.052,0.),v(20.55,0.07,16.92),0xba946e);
    for row in -12..12 {
        for col in -11..=11 {
            let k=(row+12)*24+col;
            let p=v(col as f32*0.911+(row%2) as f32*0.45,-0.039,(row as f32+0.5)*0.7);
            let color=mix(0xecc495,0xffe9bd,random(k+110));
            m.block(p,v(0.901,0.074+random(k)*0.005,0.69),color);
        }
    }
    for i in 0..430 {
        let x=(random(i+1028)-0.5)*19.82;
        let z=(random(i+68)-0.5)*16.4;
        if Vec2::new(x,z-2.62).length()<2.65 {continue;}
        let width=0.02+0.056*random(i+637);
        let c=if i%3==0 {0xffe5b7}else{0xd4ae87};
        m.face(&[v(x,0.003,z),v(x+0.022,0.003,z+0.021),v(x+width,0.003,z+0.013)],c);
    }
    let center=v(0.,0.007,2.62);
    for (r,w,c) in [(2.18,0.048,ROCK),(2.32,0.105,TEAL),(2.46,0.036,ROCK),(1.52,0.031,GOLD),(0.51,0.072,ROCK)] {
        m.ring(center,r,w,c);
    }
    for i in 0..8 {
        let a=radial(TAU*i as f32/8.);
        let b=Vec3::Y.cross(a);
        let o=center+Vec3::Y*(0.004+0.001*i as f32);
        let tip=o+a*if i%2==0 {2.11}else{1.4};
        let k=o+a*0.34;
        m.face(&[o,tip,k+b*0.276],if i%2==0 {TEAL}else{ROOF});
        m.face(&[o,k-b*0.276,tip],if i%2==0 {DEEP}else{GOLD});
    }
    for i in 0..48 {
        let direction=radial(TAU*i as f32/48.);
        let at=center+direction*2.26;
        m.face(&[at+direction*0.045,at+Vec3::Y.cross(direction)*0.031,at-direction*0.046,at-Vec3::Y.cross(direction)*0.031],BRASS);
    }
    m.column(center+Vec3::Y*0.015,0.174,0.012,BRASS);
}

pub fn island() -> Model {
    let mut m=Model::default();
    paving(&mut m);
    observatory(&mut m,xyz(OBSERVATORY));
    archive(&mut m,xyz(ARCHIVE));
    workbench(&mut m,xyz(BENCH));
    for i in 0..26 {
        for s in [-1.,1.] {
            let x=i as f32-12.5;
            let z=s*9.24;
            let p=v(x,0.,z);
            if s<0. || x.abs()>3. {
                m.block(p+Vec3::Y*0.28,v(0.986,0.59,0.42),shade(0xd7ae7d,0.95+0.101*random(i)));
                m.block(p+Vec3::Y*0.62,v(0.997,0.116,0.53),WALL);
            }
            if i%4==0 && (s<0.||x.abs()>3.) { m.block(p+Vec3::Y*0.406,v(0.61,0.84,0.61),0xe6c09c); }
            if s>0. && x.abs()<=3.5 {continue;}
            for c in 0..2 {
                let r=0.49+random(c*14+i)*0.61;
                m.leaf(v(x+0.5*c as f32,-0.99,s*(10.+random(i+c))),v(0.94,1.16,1.19)*r,shade(0x9b795f,0.85+0.36*random(i)));
            }
        }
    }
    for s in [-1.,1.] {
        flowers(&mut m,v(s*3.42,0.,7.78),if s<0. {721}else{411});
        flowers(&mut m,v(s*2.11,0.,-8.41),if s<0. {89}else{123});
        for i in 0..38 {
            let x=10.91+random(i+77)*1.07;
            let z=i as f32*0.518-9.62;
            shrub(&mut m,v(s*x,0.,z),0.49+random(i+128)*0.97,i*23);
            m.leaf(v(s*12.92,-0.68,z),v(0.96,0.79,0.83),shade(0x9e8270,0.89+random(i)*0.32));
            if i%2==0 {
                let px=s*(3.39+i as f32*0.207);
                shrub(&mut m,v(px,0.,8.81),0.51+random(i+21)*0.57,i*133);
            }
        }
        for (i,(x,z,size)) in [(10.79,-4.95,6.92),(11.1,2.9,6.35),(10.86,7.93,5.42),(6.47,-8.53,4.1)].into_iter().enumerate() {
            pine(&mut m,v(s*x,0.,z),size,i as i32*148);
        }
        for j in 0..3 {
            let pt=v(s*(3.08+random(j)*0.57),0.,-6.38-j as f32*0.97);
            let h=2.91+random(j+192)*2.9;
            m.column(pt,0.105,1.76,WOOD);
            m.ball(pt+Vec3::Y*h*0.55,v(0.46,h*0.48,0.48),shade(0x316b45,0.81+random(j)*0.39));
        }
        for (i,(x,z)) in [(3.52,-1.52),(8.86,-0.32),(9.36,4.71),(2.97,-8.39)].into_iter().enumerate() {
            let p=v(s*x,0.,z);
            pot(&mut m,p,0.37);
            shrub(&mut m,p+Vec3::Y*0.52,0.88,i as i32*15);
        }
        for i in 0..15 {
            let a=i as f32*0.111;
            let p=v(s*(6.39+3.12*a.cos()),0.,-3.34+3.3*a.sin());
            if (p.x.abs()-6.45).abs()>1.54 {shrub(&mut m,p,0.63+random(i+4)*0.45,i*3);}
        }
    }
    bench(&mut m,v(-1.24,0.,-8.33));
    for j in 0..25 {
        m.block(v(0.,-0.11,9.01+0.34*j as f32),v(5.95,0.196,0.324),shade(OAK,0.85+0.247*random(j)));
    }
    for s in [-1.,1.] {
        for j in 0..5 {
            let base=v(s*2.91,-1.65,9.19+1.91*j as f32);
            m.column(base,0.17,2.37,WOOD);
            m.column(base+Vec3::Y*2.27,0.185,0.06,GOLD);
            if j<4 {m.tube(base+Vec3::Y*2.,base+v(0.,2.,1.91),0.033,ROCK);}
        }
    }
    m
}

pub fn horizon() -> Model {
    let mut m=Model::default();
    for i in 0_i32..48 {
        let ang=TAU*i as f32/48.;
        if (i-36).abs()<2 {continue;}
        let p=radial(ang)*(54.+random(i+64)*52.)-Vec3::Y*2.4;
        let h=2.1+random(i+30)*10.;
        m.leaf(p,v(15.,h,13.),shade(0x52899c,0.86+random(i)*0.36));
        m.leaf(p+Vec3::Y*0.44*h,v(10.,h*0.65,9.),0x65988b);
    }
    for i in 0..19 {
        let p=radial(i as f32*TAU/19.)*103.+Vec3::Y*(10.+random(i+34)*21.);
        for j in 0..7 {
            let off=radial(i as f32*TAU/19.+1.57)*(j-3) as f32*3.15;
            m.ball(p+off,v(5.7,1.48+random(j+i*7)*3.7,4.8),PAPER);
        }
    }
    // A second, distant island, with a striped harbour light.
    for j in 0..10 {
        m.leaf(v(10.+random(j)*7.,-0.3,-33.+random(j+22)*4.),v(3.,2.+random(j)*2.9,3.2),0x987d6c);
    }
    for i in 0..5 {
        let p=v(13.,2.7+i as f32*1.26,-31.8);
        let r=1.26-i as f32*0.108;
        m.taper(p,p+Vec3::Y*1.26,r,r-0.108,12,if i%2==0{PAPER}else{ROOF});
    }
    let top=v(13.,9.,-31.8);
    m.column(top,1.12,0.28,DEEP);
    m.column(top+Vec3::Y*0.28,0.63,1.23,GOLD);
    m.taper(top+Vec3::Y*1.51,top+Vec3::Y*2.27,0.96,0.017,12,ROOF);
    m
}

pub fn ocean() -> Model {
    let mut m=Model::default();
    m.block(v(0.,-1.71,0.),v(370.,0.13,370.),0x137cbb);
    m.column(v(0.,-1.651,0.),27.,0.039,0x179fc3);
    for i in 0..2100 {
        let p=radial(random(i+68)*TAU)*(10.+random(i+8)*41.)-Vec3::Y*1.607;
        let w=0.14+random(i+491)*0.89;
        let c=if i%14==0{0xe0ffff}else{[0x65d3dc,0x38b3cf,0x2ca9c5,0x1e9fb7][i as usize%4]};
        m.face(&[p-Vec3::X*w,p+Vec3::Z*0.048,p+Vec3::X*w,p-Vec3::Z*0.048],c);
    }
    m
}

pub fn boat() -> Model {
    let mut m=Model::default();
    m.ball(Vec3::ZERO,v(1.97,0.54,0.74),0xa64d2c);
    m.block(v(0.,0.37,0.),v(3.39,0.19,0.94),WALL);
    m.tube(Vec3::ZERO,Vec3::Y*5.5,0.054,WOOD);
    m.face(&[v(-0.09,0.72,0.),v(-0.09,5.22,0.),v(-1.87,0.72,0.)],PAPER);
    m.face(&[v(0.12,0.75,0.),v(1.68,0.75,0.),v(0.12,4.37,0.)],0xffd291);
    m.face(&[v(0.,5.01,0.),v(0.96,5.27,0.),v(0.,5.47,0.)],ROOF);
    m
}
