//! Third-person movement, picking and carrying. All distances are in metres.
use crate::vault::*;
use bevy::{prelude::*, window::FileDragAndDrop};
use std::{path::Path,time::Instant};

pub const FOV:f32=0.88;
pub const LENS:Vec3=Vec3::new(-4.4,0.,-3.3);
pub fn xyz(p:Vec2)->Vec3 {Vec3::new(p.x,0.,p.y)}
#[derive(Default,Copy,Clone,Eq,PartialEq,Debug)]
pub enum Mode {#[default] Plaza,Browser,Read,Help,Note}

#[derive(Clone)]
pub struct Carry {
    pub ids:Vec<Id>,
    pub new:Option<Kind>,
    pub target:Option<Id>,
    pub point:Option<Vec3>,
    pub yaw:f32,
    pub lift:f32,
    pub drag:bool,
}

#[derive(Resource)]
pub struct Island {
    pub vault:Vault,
    pub player:Vec2,
    pub facing:f32,
    pub speed:f32,
    pub mode:Mode,
    pub hud:bool,
    pub expanded:bool,
    pub view:View,
    pub selected:Vec<Id>,
    pub carry:Option<Carry>,
    pub open:Option<Id>,
    pub inspect:Option<Id>,
    pub revision:u64,
    pub notice:Option<(Instant,String)>,
    pub fault:Option<String>,
}

impl Default for Island {
    fn default()->Self {
        let root=data_dir().join("Collection");
        let (vault,fault)=match Vault::open(root.clone()){
            Ok(v)=>(v,None),
            Err(e)=>(Vault::locked(root),Some(format!("Collection unavailable. {e}"))),
        };
        let player=vault.layout.player.into();
        Self{vault,player,fault,facing:0.,speed:0.,mode:Mode::Plaza,hud:true,expanded:false,
            view:View::default(),selected:vec![],carry:None,open:None,inspect:None,revision:1,notice:None}
    }
}

impl Island {
    pub fn tell(&mut self,text:impl Into<String>){self.notice=Some((Instant::now(),text.into()));}
    pub fn switch(&mut self,mode:Mode) {
        self.carry=None;self.mode=mode;
        if mode!=Mode::Plaza {self.hud=true;}
    }
    pub fn item(&self,id:Id)->Option<&Object>{self.vault.layout.item(id)}
    pub fn pose(&self,item:&Object)->Option<(Vec3,f32)> {
        if let Some(c)=&self.carry && let Some(index)=c.ids.iter().position(|&i|i==item.id) {
            let point=c.point.unwrap_or_else(||xyz(self.player)+Quat::from_rotation_y(self.facing)*Vec3::new(0.,1.02,-0.46));
            let first=self.item(c.ids[0])?;
            let offset=if first.inside.is_none() && item.inside.is_none() {item.pos()-first.pos()}
                else {Vec3::X*(index as f32*0.39)};
            return Some((point+Quat::from_rotation_y(c.yaw)*offset,item.yaw+c.yaw));
        }
        if let Some(parent)=item.inside {
            if self.open!=Some(parent){return None;}
            let holder=self.item(parent)?;
            let display=item.pos()*Vec3::new(2.85,1.16,3.4)+Vec3::Y*holder.kind.height();
            return Some((holder.pos()+Quat::from_rotation_y(holder.yaw)*display,holder.yaw));
        }
        Some((item.pos(),item.yaw))
    }
    pub fn pick(&self,pixel:Vec2)->Option<Id>{
        let ray=self.view.ray(pixel);
        self.vault.layout.objects.iter().filter(|o|!self.carry.as_ref().is_some_and(|c|c.ids.contains(&o.id)))
            .filter_map(|o|{
                let (p,angle)=self.pose(o)?;
                let half=match o.kind {
                    Kind::File(_)=>Vec3::new(0.151,0.195,0.084),
                    Kind::Shelf=>Vec3::new(0.701,1.05,0.31),
                    Kind::Case=>Vec3::new(0.476,0.206,0.25),
                    _=>Vec3::new(o.kind.radius(),o.kind.height()*0.5,o.kind.radius()),
                };
                let inv=Quat::from_rotation_y(-angle);
                ray_box(inv*(self.view.eye-p-Vec3::Y*half.y),inv*ray,half).map(|d|(o.id,d))
            }).min_by(|a,b|a.1.total_cmp(&b.1)).map(|t|t.0)
    }
    pub fn near(&self)->Option<Id>{
        self.vault.layout.objects.iter().filter_map(|o|{
            let (pos,_)=self.pose(o)?;
            let d=self.player.distance(pos.xz())-o.kind.radius();
            (d<1.65).then_some((o.id,d))
        }).min_by(|a,b|a.1.total_cmp(&b.1)).map(|p|p.0)
    }
    pub fn carry_items(&mut self,id:Id,drag:bool){
        if !self.selected.contains(&id){self.selected=vec![id];}
        let mut ids=self.selected.clone();
        if let Some(slot)=ids.iter().position(|i|*i==id){ids.swap(0,slot);}
        self.carry=Some(Carry{ids,new:None,target:None,point:None,yaw:0.,lift:0.,drag});
    }
    pub fn build(&mut self,kind:Kind){
        self.switch(Mode::Plaza);self.close_case();self.selected.clear();
        self.carry=Some(Carry{ids:vec![],new:Some(kind),target:None,point:None,yaw:self.view.yaw,lift:0.,drag:false});
    }
    pub fn close_case(&mut self) {
        if self.open.take().is_some(){self.view.reset();}
    }
    pub fn toggle_case(&mut self,id:Id){
        if self.open==Some(id) {self.close_case();return;}
        if let Some(o)=self.item(id) {
            let focus=o.pos()+Vec3::Y*(o.kind.height()+0.15);
            let yaw=o.yaw;
            self.open=Some(id);
            self.view.focus=Some(focus);
            self.view.yaw=yaw;self.view.pitch=0.52;self.view.distance=2.71;
        }
    }
    pub fn point_carry(&mut self,pixel:Vec2) {
        let Some(c)=&self.carry else{return;};
        let storable=c.new.is_none() && c.ids.iter().all(|id|self.item(*id).is_some_and(|o|o.kind.is_file()));
        let target=self.pick(pixel).filter(|&id|storable && self.item(id).is_some_and(|o|o.kind.container()));
        let point=if let Some(o)=target.and_then(|id|self.item(id)) {Some(o.pos()+Vec3::Y*(o.kind.height()+0.01))}
            else {self.view.surface(pixel,c.lift).filter(|p|inside_world(p.xz(),0.15))};
        let c=self.carry.as_mut().unwrap();c.target=target;c.point=point;
    }
    pub fn put_down(&mut self) {
        let Some(c)=self.carry.clone() else{return;};
        let Some(point)=c.point else {self.tell("Aim at a surface or a container");return;};
        let mut next=self.vault.layout.clone();
        let ids=if let Some(kind)=c.new {
            vec![next.add(kind,point,c.yaw)]
        } else {
            if let Err(e)=next.place(&c.ids,point,c.target,c.yaw){self.tell(e.to_string());return;}
            c.ids
        };
        if c.target.is_none() {
            for &id in &ids {
                let o=next.item(id).unwrap();
                let here=o.pos();
                let r=if o.kind.is_file(){0.105}else{o.kind.radius()};
                if !inside_world(here.xz(),r) || here.y< -0.01 || here.y>5. ||
                    (on_desk(here.xz(),0.) && here.y<DESK_Y-0.01) ||
                    (here.y<1.78 && self.player.distance(here.xz())<r+0.26) ||
                    next.objects.iter().any(|other|{
                        if ids.contains(&other.id)||other.inside.is_some(){return false;}
                        let pos=other.pos();
                        here.xz().distance(pos.xz())<r+other.kind.radius()*0.78 &&
                            here.y<pos.y+other.kind.height()-0.02 && pos.y<here.y+o.kind.height()-0.02
                    }) {
                    self.tell("Choose a clear space for the group");return;
                }
            }
        }
        next.player=self.player.into();
        let area=next.item(ids[0]).unwrap().area();
        match self.vault.commit(next) {
            Ok(())=>{
                self.revision+=1; self.selected.clear(); self.carry=None;
                if self.open.is_some_and(|id|ids.contains(&id)){self.close_case();}
                self.tell(if let Some(id)=c.target {format!("Stored in {}  ·  {} inside",self.item(id).unwrap().kind.title(),self.vault.layout.count(id))}
                    else {format!("Placed in {area}")});
            }
            Err(e)=>self.tell(e.to_string()),
        }
    }
    pub fn remove_empty(&mut self,id:Id) {
        let Some(o)=self.item(id) else{return};
        if o.kind.is_file() || self.vault.layout.count(id)>0 {self.tell("Take the files out first");return;}
        let mut next=self.vault.layout.clone();
        next.objects.retain(|o|o.id!=id);
        match self.vault.commit(next){
            Ok(())=>{self.selected.clear();self.close_case();self.revision+=1;}
            Err(e)=>self.tell(e.to_string()),
        }
    }
    pub fn free_spot(&self,point:Option<Vec3>)->Vec3 {
        let seed=point.unwrap_or_else(||xyz(self.player)+Quat::from_rotation_y(self.view.yaw)*Vec3::NEG_Z*1.66);
        for i in 0..2048 {
            let n=i as f32;
            let off=Vec2::from_angle(2.4*n)*n.sqrt()*0.272;
            let p=seed.xz()+off;
            let q=xyz(p)+Vec3::Y*if on_desk(p,0.){DESK_Y}else{0.};
            if inside_world(p,0.21)&&p.distance(self.player)>0.45&&self.vault.layout.objects.iter().all(|o|
                o.inside.is_some()||o.pos().distance(q)>o.kind.radius()+0.146) {return q;}
        }
        xyz(START)
    }
    pub fn import(&mut self,path:&Path,at:Option<Vec3>) {
        let pos=self.free_spot(at);
        match self.vault.import(path,pos){
            Ok(id)=>{self.revision+=1;self.selected=vec![id];self.tell("Imported a working copy");}
            Err(e)=>self.tell(format!("Could not import. {e}")),
        }
    }
    pub fn create(&mut self,name:&str,text:&str)->bool {
        let pos=self.free_spot(None);
        let name=if name.trim().is_empty(){"New note"}else{name.trim()};
        match self.vault.import_reader(&format!("{name}.txt"),text.as_bytes(),pos){
            Ok(id)=>{self.revision+=1;self.selected=vec![id];self.switch(Mode::Plaza);self.carry_items(id,false);true}
            Err(e)=>{self.tell(e.to_string());false}
        }
    }
}
fn ray_box(origin:Vec3,dir:Vec3,half:Vec3)->Option<f32>{
    let a=(-half-origin)/dir;
    let b=(half-origin)/dir;
    let near=a.min(b).max_element().max(0.);
    let far=a.max(b).min_element();
    (far>=near).then_some(near)
}
fn inside_world(p:Vec2,r:f32)->bool {
    (p.x.abs()<9.62-r&&p.y> -7.79+r&&p.y<8.72-r) ||
        (p.x.abs()<2.65-r && p.y>7. && p.y<16.7-r)
}
fn on_desk(p:Vec2,r:f32)->bool {
    DESKS.iter().any(|d|(p-*d).abs().cmplt(Vec2::new(1.21+r,0.57+r)).all())
}
#[derive(Clone,Copy,Debug)]
pub struct View {
    pub yaw:f32,pub pitch:f32,pub distance:f32,pub screen:Vec2,pub eye:Vec3,pub focus:Option<Vec3>,
}
impl Default for View {
    fn default()->Self {Self{yaw:0.,pitch:0.194,distance:4.61,screen:Vec2::new(1440.,810.),eye:Vec3::ZERO,focus:None}}
}
impl View {
    pub fn reset(&mut self) {*self=Self{screen:self.screen,eye:self.eye,..default()};}
    pub fn rotation(self)->Quat {Quat::from_rotation_y(self.yaw)*Quat::from_rotation_x(-self.pitch)}
    fn focal(self)->f32 {self.screen.y*0.5/(FOV*0.5).tan()}
    pub fn project(self,p:Vec3)->Option<Vec2> {
        let q=self.rotation().inverse()*(p-self.eye);
        (q.z< -0.05).then(||self.screen*0.5+Vec2::new(q.x,-q.y)*(self.focal()/-q.z))
    }
    pub fn ray(self,p:Vec2)->Vec3 {
        let offset=(p-self.screen*0.5)/self.focal();
        self.rotation()*Vec3::new(offset.x,-offset.y,-1.).normalize()
    }
    pub fn surface(self,p:Vec2,lift:f32)->Option<Vec3>{
        let dir=self.ray(p);
        if dir.y>=-0.005 {return None;}
        let at=|height:f32|self.eye+dir*((height-self.eye.y)/dir.y);
        let top=at(DESK_Y);
        let mut contact=if self.eye.y>DESK_Y && on_desk(top.xz(),0.){top}else{at(0.)};
        contact.y+=lift;
        Some(contact)
    }
}

pub fn movement(
    mut island:ResMut<Island>,keys:Res<ButtonInput<KeyCode>>,time:Res<Time>,
    window:Single<&Window>, mut camera:Single<&mut Transform,With<Camera3d>>,mut drops:MessageReader<FileDragAndDrop>
) {
    let s=&mut *island;
    let dt=time.delta_secs().min(0.05);
    let pressed=|k|if keys.pressed(k){1.}else{0.};
    let mut input=Vec2::ZERO;
    if s.mode==Mode::Plaza {
        input.x=pressed(KeyCode::KeyD)-pressed(KeyCode::KeyA);
        input.y=pressed(KeyCode::KeyS)-pressed(KeyCode::KeyW);
        s.view.yaw+=dt*1.73*(pressed(KeyCode::ArrowLeft)-pressed(KeyCode::ArrowRight));
        s.view.pitch=(s.view.pitch+dt*(pressed(KeyCode::ArrowDown)-pressed(KeyCode::ArrowUp))).clamp(-0.095,1.36);
        if input!=Vec2::ZERO && s.open.is_some(){s.close_case();}
    }
    let speed=if keys.pressed(KeyCode::ShiftLeft){4.64}else{2.23};
    let step=(Quat::from_rotation_y(s.view.yaw)*xyz(input.normalize_or_zero())).xz()*speed*dt;
    let before=s.player;
    for axis in [Vec2::X,Vec2::Y] {
        let p=s.player+axis*step;
        if inside_world(p,0.31)&&!on_desk(p,0.28)&&p.distance(LENS.xz())>0.79&&
            s.vault.layout.objects.iter().all(|o|o.inside.is_some() || o.kind.is_file() ||
                o.pos().y>1.78 || p.distance(o.pos().xz())>o.kind.radius()+0.28) {s.player=p;}
    }
    let moving=s.player.distance(before)>0.0001;
    if moving {
        let dir=(-step.x).atan2(-step.y)-s.facing;
        s.facing+=dir.sin().atan2(dir.cos())*(dt*16.).min(1.);
    } else if s.speed>0. {
        let mut next=s.vault.layout.clone();next.player=s.player.into();
        if let Err(e)=s.vault.commit(next){s.tell(e.to_string());}
    }
    s.speed=if moving{speed}else{0.};
    let view=&mut s.view;
    view.screen=window.size();
    let target=view.focus.unwrap_or_else(||xyz(s.player)+Vec3::Y*1.38+view.rotation()*Vec3::X*0.44);
    let back=view.rotation()*Vec3::Z;
    let mut len=view.distance;
    for i in 1..=70 {
        let d=view.distance*i as f32/70.;
        let q=target+back*d;
        let near_post=[-9.95,-5.,0.,5.,9.95].into_iter().any(|x|q.xz().distance(Vec2::new(x,-8.46))<0.54);
        if q.y<0.18 || q.x.abs()>10.13 || q.z< -9.02 || near_post || (q.y<1.1&&on_desk(q.xz(),0.15)) ||
            s.vault.layout.objects.iter().any(|o|o.inside.is_none()&&!o.kind.is_file()&&q.y<o.pos().y+o.kind.height()+0.11 &&
                q.y>o.pos().y && q.xz().distance(o.pos().xz())<o.kind.radius()+0.09) {
            len=(d-0.15).max(0.6);break;
        }
    }
    view.eye=target+back*len;
    **camera=Transform::from_translation(view.eye).with_rotation(view.rotation());
    for event in drops.read() {
        if let FileDragAndDrop::DroppedFile{path_buf,..}=event && s.mode==Mode::Plaza {
            let contact=window.cursor_position().and_then(|p|s.view.surface(p,0.));
            s.import(path_buf,contact);
        }
    }
}
