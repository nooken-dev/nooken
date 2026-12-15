//! Small, vertex-painted meshes. Bake shared scenery into batches so a book or
//! roof tile doesn't need an entity, a material or a separate draw call.
use bevy::{asset::RenderAssetUsages, mesh::Indices, prelude::*, render::render_resource::PrimitiveTopology};
use std::f32::consts::{FRAC_PI_2,PI,TAU};

pub type Paint = u32;
pub fn shade(c:Paint, factor:f32)->Paint {
    let tone=|v:Paint|((v&255) as f32*factor).clamp(0.,255.) as Paint;
    (tone(c>>16)<<16)|(tone(c>>8)<<8)|tone(c)
}
fn linear(c: Paint)->[f32;4] {
    Color::srgb_u8((c>>16) as u8,(c>>8) as u8,c as u8).to_linear().to_f32_array()
}
pub fn mix(a:Paint,b:Paint,t:f32)->Paint {
    let blend=|s:u32|(((a>>s)&255) as f32*(1.-t)+((b>>s)&255) as f32*t) as Paint;
    (blend(16)<<16)|(blend(8)<<8)|blend(0)
}
pub fn random(n:i32)->f32 {
    let mut x=(n as u32).wrapping_mul(0x9e3779b9);
    x^=x>>16;
    x=x.wrapping_mul(0x21f0aaad);
    x^=x>>15;
    x as f32/u32::MAX as f32
}
pub fn radial(angle:f32)->Vec3 { Vec3::new(angle.cos(),0.,angle.sin()) }

#[derive(Default)]
pub struct Model {
    vertices: Vec<[f32;3]>,
    normals: Vec<[f32;3]>,
    colors: Vec<[f32;4]>,
    indices:Vec<u32>,
}
impl Model {
    pub fn mesh(self) -> Mesh {
        Mesh::new(PrimitiveTopology::TriangleList,RenderAssetUsages::default())
            .with_inserted_attribute(Mesh::ATTRIBUTE_POSITION,self.vertices)
            .with_inserted_attribute(Mesh::ATTRIBUTE_NORMAL,self.normals)
            .with_inserted_attribute(Mesh::ATTRIBUTE_COLOR,self.colors)
            .with_inserted_indices(Indices::U32(self.indices))
    }
    pub fn face(&mut self, corners:&[Vec3],c:Paint) {
        let n=(corners[1]-corners[0]).cross(corners[2]-corners[0]).normalize_or_zero();
        if n==Vec3::ZERO {return;}
        let base=self.vertices.len() as u32;
        let color=linear(c);
        for pt in corners {
            self.vertices.push(pt.to_array());
            self.normals.push(n.to_array());
            self.colors.push(color);
        }
        for i in 2..corners.len() as u32 {self.indices.extend([base,base+i-1,base+i]);}
    }
    pub fn block(&mut self,p:Vec3,dim:Vec3,c:Paint) { self.oriented(p,dim,Quat::IDENTITY,c); }
    pub fn oriented(&mut self,p:Vec3,dim:Vec3,q:Quat,c:Paint) {
        let [a,b,d]=[Vec3::X,Vec3::Y,Vec3::Z].map(|axis|q*(dim*axis*0.5));
        for (n,u,v) in [(a,b,d),(b,d,a),(d,a,b)] {
            self.face(&[p+n-u-v,p+n+u-v,p+n+u+v,p+n-u+v],c);
            self.face(&[p-n-u-v,p-n-u+v,p-n+u+v,p-n+u-v],c);
        }
    }
    pub fn beam(&mut self,a:Vec3,b:Vec3,w:f32,h:f32,c:Paint) {
        self.oriented((a+b)*0.5,Vec3::new(w,a.distance(b),h),Quat::from_rotation_arc(Vec3::Y,(b-a).normalize()),c);
    }
    pub fn tube(&mut self,a:Vec3,b:Vec3,r:f32,c:Paint) {self.taper(a,b,r,r,10,c);}
    pub fn column(&mut self,base:Vec3,r:f32,h:f32,c:Paint) {
        self.taper(base,base+Vec3::Y*h,r,r,24,c);
    }
    pub fn taper(&mut self,a:Vec3,b:Vec3,r:f32,s:f32,n:usize,c:Paint) {
        let q=Quat::from_rotation_arc(Vec3::Y,(b-a).normalize());
        for i in 0..n {
            let u=q*radial(TAU*i as f32/n as f32);
            let v=q*radial(TAU*(i+1) as f32/n as f32);
            let [l,m,j,k]=[a+r*u,a+r*v,b+s*u,b+s*v];
            if s<0.0001 { self.face(&[l,b,m],c); }
            else { self.face(&[l,j,k,m],c); self.face(&[b,k,j],c); }
            self.face(&[a,l,m],c);
        }
    }
    pub fn ball(&mut self,p:Vec3,r:Vec3,c:Paint) {self.round(p,r,12,8,c);}
    pub fn leaf(&mut self,p:Vec3,r:Vec3,c:Paint) {self.round(p,r,7,4,c);}
    pub fn round(&mut self,p:Vec3,r:Vec3,sides:usize,levels:usize,c:Paint) {
        let point=|i:usize,j:usize|{
            let a=PI*j as f32/levels as f32-FRAC_PI_2;
            p+r*(radial(TAU*i as f32/sides as f32)*a.cos()+Vec3::Y*a.sin())
        };
        for j in 0..levels {
            for i in 0..sides {
                let a=point(i,j);
                let b=point(i,j+1);
                let d=point(i+1,j+1);
                let e=point(i+1,j);
                let color=shade(c,0.85+0.17*(j+1) as f32/levels as f32);
                if j==0 {self.face(&[a,b,d],color);}
                else if j==levels-1 {self.face(&[a,b,e],color);}
                else {self.face(&[a,b,d,e],color);}
            }
        }
    }
    pub fn ring(&mut self,p:Vec3,r:f32,thickness:f32,c:Paint) {
        for i in 0..64 {
            let a=radial(TAU*i as f32/64.);
            let b=radial(TAU*(i+1) as f32/64.);
            self.face(&[p+a*r,p+b*r,p+b*(r+thickness),p+a*(r+thickness)],c);
        }
    }
    pub fn sky(&mut self) {
        let bands=[(-0.35,0x9bd5df),(0.,0xffedd1),(0.055,0xcdebf2),(0.21,0x8ed0f2),(0.48,0x55aeeb),(0.93,0x3882cf),(FRAC_PI_2,0x2664ac)];
        for pair in bands.windows(2) {
            let [(a,low),(b,high)]=[pair[0],pair[1]];
            for i in 0..56 {
                let point=|col:i32,angle:f32|(radial(TAU*col as f32/56.)*angle.cos()+Vec3::Y*angle.sin())*265.;
                let start=self.vertices.len();
                self.face(&[point(i,a),point(i+1,a),point(i+1,b),point(i,b)],low);
                if self.vertices.len()==start+4 {self.colors[start+2..start+4].fill(linear(high));}
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn solid_faces_point_out() {
        let mut model=Model::default();
        model.block(Vec3::ZERO,Vec3::ONE,0xffffff);
        model.ball(Vec3::ZERO,Vec3::ONE,0xff0000);
        model.taper(-Vec3::Y,Vec3::Y,1.,0.5,10,0x55aaff);
        for (v,n) in model.vertices.iter().zip(&model.normals) {
            assert!(Vec3::from(*v).dot(Vec3::from(*n))>0.);
        }
        assert_eq!(model.colors.len(),model.vertices.len());
    }
}
