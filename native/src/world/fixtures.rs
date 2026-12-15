use super::geometry::*;
use bevy::{math::vec3 as v, prelude::*};
use std::f32::consts::{PI,TAU};

pub const OAK: Paint=0xb97542;
pub const WOOD: Paint=0x7e452d;
pub const DARK: Paint=0x472d28;
pub const GOLD: Paint=0xf3b34e;
pub const BRASS: Paint=0xb66a25;
pub const TEAL: Paint=0x237d79;
pub const DEEP: Paint=0x154959;
pub const WALL: Paint=0xffe5b3;
pub const ROCK: Paint=0xce9867;
pub const ROOF: Paint=0xcb522b;
pub const PAPER: Paint=0xfff2cc;

pub fn scope(m:&mut Model,base:Vec3) {
    let pivot=base+Vec3::Y*1.05;
    for i in 0..3 {
        let foot=base+radial(TAU*i as f32/3.+0.8)*0.43;
        m.beam(foot,pivot,0.073,0.071,WOOD);
        m.tube(foot,foot.lerp(pivot,0.09),0.052,BRASS);
        m.tube(foot.lerp(pivot,0.4),foot.lerp(pivot,0.45),0.054,GOLD);
    }
    m.column(pivot-Vec3::Y*0.1,0.126,0.2,BRASS);
    spyglass(m,pivot+Vec3::Y*0.12,v(-0.79,0.42,-0.46).normalize(),0.9);
}
fn spyglass(m:&mut Model,p:Vec3,axis:Vec3,s:f32) {
    let at=|t:f32|p+axis*t*s;
    for (a,b,r,c) in [(-0.61,-0.25,0.077,DARK),(-0.51,-0.09,0.103,BRASS),
        (-0.31,0.62,0.147,GOLD),(0.42,0.73,0.172,BRASS),(0.7,0.79,0.2,GOLD),
        (0.79,0.798,0.16,DEEP),(-0.36,-0.29,0.159,GOLD),(0.27,0.33,0.16,WOOD),(-0.64,-0.57,0.107,GOLD)] {
        m.taper(at(a),at(b),s*r,s*r,18,c);
    }
}

pub fn bookcase(m:&mut Model,p:Vec3,w:f32,h:f32,rows:usize,seed:i32) {
    m.block(p+v(0.,h*0.5,-0.16),v(w,h,0.08),DARK);
    for side in [-1.,1.] {
        m.block(p+v(side*(w-0.08)*0.5,h*0.5,0.),v(0.085,h,0.41),WOOD);
    }
    let pitch=h/rows as f32;
    let books=[0x267278,0xb34931,0xffca64,0xefe3c2,0x407353,0x3f5675,0x935249,0x6b9184];
    for row in 0..=rows {
        let bottom=p+Vec3::Y*pitch*row as f32;
        m.block(bottom,v(w+0.07,0.067,0.46),OAK);
        if row==rows {break;}
        if row==0 {
            for d in [-1.,1.] {
                let ctr=bottom+v(d*(w-0.18)*0.25,pitch*0.5,0.);
                m.block(ctr,v(w*0.5-0.1,pitch-0.08,0.38),WOOD);
                m.block(ctr+Vec3::Z*0.197,v(w*0.5-0.16,pitch-0.14,0.025),OAK);
                m.block(ctr+Vec3::Z*0.225,v(0.14,0.043,0.035),GOLD);
            }
            continue;
        }
        let mut left=-w/2.+0.098;
        for i in 0..30 {
            let k=seed+row as i32*53+i;
            let width=0.058+0.081*random(k);
            if left+width>w/2.-0.082 {break;}
            let height=(pitch-0.096)*(0.69+0.31*random(k+155));
            let at=bottom+v(left+width/2.,height*0.5+0.033,0.037+random(k+8)*0.023);
            m.block(at,v(width,height,0.264),books[(random(k+300)*7.99) as usize]);
            m.block(at+v(0.,height*0.16,0.135),v(width*0.67,0.038,0.01),PAPER);
            left+=width+0.011;
        }
    }
}

pub fn bench(m:&mut Model,p:Vec3) {
    for x in [-0.69,0.69] {
        for z in [-0.22,0.22] { m.block(p+v(x,0.22,z),v(0.093,0.44,0.09),DEEP); }
        m.beam(p+v(x,0.26,-0.2),p+v(x,1.,-0.33),0.081,0.075,TEAL);
        m.block(p+v(x,0.66,0.),v(0.09,0.069,0.62),TEAL);
        m.block(p+v(x,0.54,0.22),v(0.08,0.23,0.08),TEAL);
    }
    for i in 0..4 {m.block(p+v(0.,0.43,-0.21+0.14*i as f32),v(1.54,0.065,0.123),0x389c95);}
    for i in 0..3 {m.block(p+v(0.,0.61+0.144*i as f32,-0.212-0.023*i as f32),v(1.54,0.12,0.062),TEAL);}
}

pub fn pot(m:&mut Model,p:Vec3,r:f32) {
    m.taper(p,p+Vec3::Y*r*1.42,r*0.68,r,12,0xc3613b);
    m.column(p+Vec3::Y*r*1.29,r*1.07,r*0.25,0xed8755);
    m.column(p+Vec3::Y*r*1.53,r*0.9,r*0.04,DARK);
}
pub fn lemon(m:&mut Model,p:Vec3) {
    pot(m,p,0.33);
    m.tube(p+Vec3::Y*0.41,p+Vec3::Y*1.39,0.057,WOOD);
    for i in 0..18 {
        let angle=i as f32*2.4;
        let r=radial(angle);
        let pt=p+r*(0.18+0.21*random(i+8))+Vec3::Y*(1.03+0.66*random(i+3));
        m.tube(p+Vec3::Y*0.85,pt,0.023,WOOD);
        m.leaf(pt,v(0.32,0.25,0.32),[0x3e8142,0x72a334,0x407043][i as usize%3]);
        if i%2==0 {m.ball(pt+r*0.23-Vec3::Y*0.13,v(0.086,0.115,0.086),0xffc72a);}
    }
}

pub fn observatory(m:&mut Model,base:Vec3) {
    m.column(base,2.72,0.35,ROCK);
    m.column(base+Vec3::Y*0.32,2.61,2.83,WALL);
    for (y,r,h,c) in [(0.28,2.69,0.17,0xe2b887),(2.96,2.71,0.14,ROCK),(3.1,2.83,0.17,WALL),
            (3.27,2.77,0.16,DEEP),(3.43,2.69,0.075,GOLD)] {
        m.column(base+Vec3::Y*y,r,h,c);
    }
    let top=base+Vec3::Y*3.5;
    let dome=|i:i32,j:i32| {
        let angle=PI*0.5*j as f32/9.;
        top+radial(TAU*i as f32/32.)*2.63*angle.cos()+Vec3::Y*2.19*angle.sin()
    };
    for i in 0..32 {
        for j in 0..9 {
            let (a,b,d,e)=(dome(i,j),dome(i,j+1),dome(i+1,j+1),dome(i+1,j));
            let c=shade(0x238c89,0.88+0.21*random(i+15));
            if j<8 {m.face(&[a,b,d,e],c);} else {m.face(&[a,b,e],c);}
            if i%2==0 {m.tube(a,b,0.05,if i%8==0 {BRASS}else{DEEP});}
        }
    }
    m.column(top+Vec3::Y*2.12,0.37,0.14,DEEP);
    m.column(top+Vec3::Y*2.25,0.16,0.24,BRASS);
    m.ball(top+Vec3::Y*2.57,Vec3::splat(0.195),GOLD);
    for j in 0..45 {
        let a=0.76+random(j+68)*0.32+if j%2==0 {1.41}else{0.};
        let root=base+radial(a)*2.674+Vec3::Y*(2.92-0.38*random(j+15));
        let depth=(1.+random(j+881)*3.) as i32;
        for k in 0..depth {
            let p=root+v(0.051*(k as f32*1.66).sin(),-k as f32*0.14,0.);
            m.leaf(p,v(0.141,0.157,0.128),shade(0x548035,0.78+random(j*3+k)*0.47));
            if (j+k)%4==0 {m.leaf(p+radial(a)*0.116,Vec3::splat(0.068),if j%3==0{0xffda46}else{0xf87950});}
        }
    }
    let axis=v(-0.79,0.39,0.47).normalize();
    m.ball(top+axis*2.31,Vec3::splat(0.68),DEEP);
    spyglass(m,top+axis*2.92,axis,2.28);

    // Arched joinery on every side, with a wider front door.
    for i in 0..8 {
        let angle=TAU*i as f32/8.;
        let q=Quat::from_rotation_y(angle);
        let pt=|x:f32,y:f32,z:f32|base+q*v(x,y,z);
        let door=i==0;
        let (r,sill,lintel)=if door {(0.77,0.06,1.82)}else{(0.49,0.94,2.12)};
        let h=lintel-sill;
        for slat in 0..12 {
            let x=(slat as f32-5.5)*r/6.;
            let a=h+(r*r-x*x).sqrt();
            m.oriented(pt(x,sill+a/2.,2.632),v(r/6.-0.004,a,0.115),q,
                if door {shade(TEAL,0.82+0.15*random(slat))} else {DEEP});
        }
        for sign in [-1.,1.] {
            m.oriented(pt(sign*(r+0.055),sill+h*0.5,2.65),v(0.135,h,0.21),q,ROCK);
        }
        for j in 0..12 {
            let arch=|u:i32| {
                let theta=PI*u as f32/12.;
                pt((r+0.055)*theta.cos(),lintel+(r+0.055)*theta.sin(),2.68)
            };
            m.beam(arch(j),arch(j+1),0.158,0.185,if j==6{WALL}else{ROCK});
        }
        m.oriented(pt(0.,sill,2.68),v(r*2.+0.3,0.15,0.42),q,0xecc69c);
        m.oriented(pt(0.,lintel,2.71),v(2.*r,0.092,0.073),q,WOOD);
        if door {
            m.ball(pt(0.49,0.95,2.79),Vec3::splat(0.092),GOLD);
            for i in [0.35,1.58] {m.oriented(pt(0.,i,2.71),v(1.52,0.06,0.067),q,BRASS);}
        } else {
            m.oriented(pt(0.,lintel-h*0.29,2.71),v(0.048,h+r,0.059),q,OAK);
            m.oriented(pt(0.,lintel-h*0.53,2.71),v(r*2.,0.05,0.067),q,OAK);
        }
    }
    for sign in [-1.,1.] {
        let p=base+v(1.26*sign,2.04,2.43);
        m.beam(p,p+Vec3::Z*0.44,0.044,0.044,DARK);
        m.column(p+v(0.,-0.34,0.37),0.117,0.29,0xffcc6c);
        m.taper(p+v(0.,-0.062,0.37),p+Vec3::Z*0.37,0.16,0.055,6,DARK);
    }
}

pub fn archive(m:&mut Model,base:Vec3) {
    let p=|x,y,z|base+v(x,y,z);
    m.block(p(0.,0.09,0.),v(5.84,0.18,4.87),ROCK);
    for i in 0..19 {
        m.block(p((i-9) as f32*0.297,0.182,0.),v(0.288,0.035,4.75),shade(OAK,0.9+random(i)*0.22));
    }
    m.block(p(0.,1.74,-2.19),v(5.5,3.17,0.21),WALL);
    for s in [-1.,1.] {
        m.block(p(2.61*s,1.74,-0.46),v(0.24,3.15,3.65),WALL);
        for z in [-2.25,0.,2.2] {
            m.block(p(2.62*s,1.8,z),v(0.221,3.54,0.24),WOOD);
            m.block(p(2.62*s,0.44,z),v(0.43,0.68,0.42),WALL);
            m.beam(p(2.62*s,2.57,z),p(1.91*s,3.32,z),0.142,0.18,WOOD);
        }
        // Terracotta courses separated by raised barrel tiles.
        let q=Quat::from_rotation_z(-s*0.525);
        for j in 0..10 {
            let x=0.168+j as f32*0.327;
            let y=5.34-0.58*x;
            m.oriented(p(s*x,y,0.),v(0.412,0.139,5.7),q,shade(ROOF,0.87+random(j)*0.22));
        }
        for j in 0..22 {
            let z=(j as f32-10.5)*0.261;
            m.tube(p(0.,5.435,z),p(s*3.28,3.535,z),0.085,shade(0xe57039,0.88+random(j+84)*0.19));
        }
        for z in [-2.87,2.87] {
            m.beam(p(0.,5.31,z),p(3.36*s,3.37,z),0.22,0.22,WOOD);
            m.beam(p(0.,5.46,z),p(3.34*s,3.54,z),0.102,0.253,0xe47840);
        }
    }
    for z in [-2.53,2.53] {
        m.face(&[p(-3.1,3.45,z),p(3.1,3.45,z),p(0.,5.23,z)],if z>0.{TEAL}else{WALL});
        m.block(p(0.,3.41,z),v(6.19,0.225,0.36),WOOD);
        for i in -4..=4 {
            let x=i as f32*0.526;
            let h=1.78-0.58*x.abs();
            m.block(p(x,3.47+h*0.5,z+z.signum()*0.066),v(0.09,h,0.12),WOOD);
        }
    }
    m.tube(p(0.,5.5,-2.91),p(0.,5.5,2.91),0.15,0xe2773d);
    m.tube(p(0.,4.21,2.66),p(0.,4.21,2.82),0.428,GOLD);
    m.tube(p(0.,4.21,2.82),p(0.,4.21,2.84),0.344,DEEP);
    for sign in [-1.,1.] {m.oriented(p(0.126*sign,4.21,2.85),v(0.228,0.279,0.048),Quat::from_rotation_z(sign*0.16),PAPER);}
    for i in -1..=1 {bookcase(m,p(i as f32*1.61,0.24,0.56),1.59,2.85,6,i*27);}
    m.block(p(0.37,1.07,2.11),v(2.08,0.136,0.94),OAK);
    for x in [-0.54,1.28] {
        for z in [1.77,2.43] {m.block(p(x,0.59,z),v(0.092,0.91,0.096),WOOD);}
    }
    for i in 0..4 {m.block(p(1.,1.19+i as f32*0.081,2.11),v(0.47,0.076,0.34),[TEAL,ROOF,PAPER,DEEP][i]);}
    m.column(p(-0.3,1.13,2.08),0.05,0.57,BRASS);
    m.taper(p(-0.3,1.56,2.08),p(-0.3,1.76,2.08),0.235,0.101,12,TEAL);
    for dx in [0.,0.47] {m.beam(p(-2.02+dx,0.2,2.25),p(-1.65+dx,3.26,0.98),0.072,0.079,OAK);}
    for n in 0..9 {
        let a=p(-2.02,0.2,2.25).lerp(p(-1.65,3.26,0.98),0.07+n as f32*0.11);
        m.beam(a,a+Vec3::X*0.47,0.068,0.057,OAK);
    }
    for i in 0..48 {
        let x=random(i+42)*5.9-2.95;
        if x.abs()<1.24 { continue; }
        let y=3.64-0.17*x.abs()-random(i+8)*0.5;
        m.leaf(p(x,y,2.91),v(0.29,0.23,0.23),if i%2==0 {0x739831}else{0x40723b});
        if i%3==0 {m.leaf(p(x,y-0.24,2.98),v(0.095,0.28,0.102),0xbb93df);}
    }
}
pub fn workbench(m:&mut Model,p:Vec3) {
    for i in 0..6 {m.block(p+v(0.,1.,(i as f32-2.5)*0.159),v(2.23,0.124,0.15),shade(OAK,0.9+random(i)*0.21));}
    for s in [-1.,1.] {
        for f in [-1.,1.] {m.block(p+v(0.91*s,0.46,0.312*f),v(0.145,0.94,0.135),WOOD);}
        m.block(p+v(0.91*s,0.16,0.),v(0.119,0.115,0.766),OAK);
    }
    m.block(p+v(0.,0.23,0.),v(1.87,0.091,0.69),OAK);
    for j in 0..3 {m.block(p+v(-0.43,1.11+0.088*j as f32,-0.12),v(1.1,0.084,0.34),shade(ROCK,0.9+random(j)*0.19));}
    m.block(p+v(0.61,1.195,-0.15),v(0.48,0.27,0.36),TEAL);
    for i in 0..4 {
        let at=p+v(0.47+0.081*i as f32,1.26,-0.17);
        m.tube(at,at+v(random(i)*0.18-0.09,0.31+random(i+8)*0.21,0.),0.04,WOOD);
    }
    m.beam(p+v(0.05,1.102,0.32),p+v(0.51,1.106,0.19),0.068,0.063,WOOD);
    m.block(p+v(0.51,1.128,0.19),v(0.12,0.136,0.27),DEEP);
}
