//! The persistent model is a flat collection of world transforms. Windows
//! directories are derived from locations and containers, never the other way round.
use bevy::prelude::*;
use serde::{Deserialize,Serialize};
use std::{fs,io::{self,Read},path::{Path,PathBuf,Component}};
use windows::{core::HSTRING, Win32::Storage::FileSystem::MoveFileW};

pub type Id=u64;
pub const START:Vec2=Vec2::new(0.,5.55);
pub const DESKS:[Vec2;2]=[Vec2::new(-2.32,1.15),Vec2::new(2.32,1.15)];
pub const DESK_Y:f32=0.966;

#[derive(Clone,Debug,Serialize,Deserialize,PartialEq)]
pub enum Kind {File(String),Case,Shelf,Barrel,Planter,Site(String)}
impl Kind {
    pub fn title(&self)->String {
        match self {
            Self::File(name)=>name.clone(),
            Self::Case=>"Travel case".into(),
            Self::Barrel=>"Oak barrel".into(),
            Self::Shelf=>"Bookcase".into(),
            Self::Planter=>"Planter".into(),
            Self::Site(url)=>url::Url::parse(url).ok().and_then(|u|u.host_str().map(str::to_owned)).unwrap_or_else(||"Web".into()),
        }
    }
    pub fn is_file(&self)->bool {matches!(self,Self::File(_))}
    pub fn container(&self)->bool {matches!(self,Self::Case|Self::Shelf|Self::Barrel|Self::Planter)}
    pub fn height(&self)->f32 {match self {Self::File(_)=>0.37,Self::Case=>0.4,Self::Barrel=>0.89,Self::Shelf=>2.07,Self::Planter=>0.68,Self::Site(_)=>0.56}}
    pub fn radius(&self)->f32 {match self {Self::File(_)=>0.19,Self::Case=>0.46,Self::Barrel=>0.38,Self::Shelf=>0.77,Self::Planter=>0.31,Self::Site(_)=>0.15}}
}
#[derive(Clone,Debug,Serialize,Deserialize,PartialEq)]
pub struct Object {
    pub id:Id,
    pub kind:Kind,
    // A loose item uses absolute XYZ. A stored item uses coordinates local to its case.
    pub xyz:[f32;3],
    pub yaw:f32,
    pub inside:Option<Id>,
}
impl Object {
    pub fn pos(&self)->Vec3{ self.xyz.into() }
    pub fn area(&self)->String {
        if let Some(id)=self.inside {return format!("Container {id:04}");}
        let [x,_,z]=self.xyz;
        if z>8. {"Pier"}else if x< -0.99 {"West gallery"}else if x>0.99 {"East gallery"}else{"Terrace"}.into()
    }
    fn relative(&self)->Option<PathBuf> {
        if let Kind::File(ref name)=self.kind {Some(PathBuf::from(self.area()).join(name))}else{None}
    }
}

#[derive(Clone,Debug,Serialize,Deserialize,PartialEq)]
pub struct Layout {
    pub objects:Vec<Object>,pub player:[f32;2],next:Id,
}
impl Default for Layout {
    fn default()->Self {Self{objects:vec![],player:START.into(),next:1}}
}
impl Layout {
    pub fn item(&self,id:Id)->Option<&Object>{self.objects.iter().find(|o|o.id==id)}
    pub fn add(&mut self,kind:Kind,pos:Vec3,yaw:f32)->Id {
        let id=self.next; self.next+=1;
        self.objects.push(Object{id,kind,xyz:pos.into(),yaw,inside:None});id
    }
    pub fn count(&self,parent:Id)->usize {self.objects.iter().filter(|o|o.inside==Some(parent)).count()}
    pub fn place(&mut self,ids:&[Id],point:Vec3,target:Option<Id>,turn:f32)->io::Result<()> {
        let first=self.item(*ids.first().ok_or_else(||io::Error::other("Nothing selected"))?)
            .ok_or_else(||io::Error::other("Item missing"))?.clone();
        if let Some(container)=target {
            if !self.item(container).is_some_and(|o|o.kind.container()) || ids.iter().any(|id| !self.item(*id).is_some_and(|o|o.kind.is_file())) {
                return Err(io::Error::other("Only files fit inside a storage object."));
            }
        }
        let rotation=Quat::from_rotation_y(turn);
        for (i,&id) in ids.iter().enumerate() {
            let old=self.item(id).ok_or_else(||io::Error::other("Item missing"))?.clone();
            let point=if let Some(container)=target {
                let slot=(0..).find(|&n|{
                    let slot=slot_pos(n);
                    self.objects.iter().all(|o|o.id==id||o.inside!=Some(container)||o.pos().distance(slot)>0.04)
                }).unwrap();
                slot_pos(slot)
            } else if first.inside==old.inside && first.inside.is_none() {
                point+rotation*(old.pos()-first.pos())
            } else {
                point+rotation*Vec3::new(i as f32*0.39,0.,0.)
            };
            let item=self.objects.iter_mut().find(|o|o.id==id).unwrap();
            item.inside=target;
            item.xyz=point.into();
            item.yaw=if target.is_some(){0.}else{old.yaw+turn};
        }
        Ok(())
    }
}
fn slot_pos(i:usize)->Vec3 {
    Vec3::new((i%7)as f32*0.103-0.308,(i/14)as f32*0.38+0.054,((i/7)%2)as f32*0.152-0.084)
}

pub fn data_dir()->PathBuf {
    std::env::var_os("GAMEOS_DATA_DIR").map(PathBuf::from)
        .unwrap_or_else(||dirs::data_local_dir().unwrap_or_else(std::env::temp_dir).join("GameOS"))
}

fn leaf(name:&str)->bool {
    let mut parts=Path::new(name).components();
    matches!(parts.next(),Some(Component::Normal(_))) && parts.next().is_none() &&
        !name.contains(['\\','/',':','\0']) && !name.ends_with([' ','.'])
}
fn save_json(path:&Path,data:&impl Serialize)->io::Result<()> {
    let temp=path.with_extension("tmp");
    let mut file=fs::File::create(&temp)?;
    std::io::Write::write_all(&mut file,&serde_json::to_vec_pretty(data)?)?;
    file.sync_all()?;
    drop(file);
    fs::rename(temp,path)
}
fn relocate(from:&Path,to:&Path)->io::Result<()> {
    fs::create_dir_all(to.parent().unwrap())?;
    // Both HSTRINGs live through the call. MoveFileW refuses an existing target.
    unsafe{MoveFileW(&HSTRING::from(from.as_os_str()),&HSTRING::from(to.as_os_str()))}
        .map_err(io::Error::other)
}

#[derive(Serialize,Deserialize)]
struct Intent {before:Layout,after:Layout}
impl Intent {
    fn changes(&self,root:&Path)->Vec<(PathBuf,PathBuf)> {
        self.before.objects.iter().filter_map(|o| {
            let a=o.relative()?;
            let b=self.after.item(o.id)?.relative()?;
            (a!=b).then(||(root.join(a),root.join(b)))
        }).collect()
    }
}
fn validate(layout:&Layout)->io::Result<()> {
    let mut seen=std::collections::HashSet::new();
    for item in &layout.objects {
        if !seen.insert(item.id) || item.id>=layout.next || !item.pos().is_finite() || !item.yaw.is_finite() ||
            matches!(&item.kind,Kind::File(s) if !leaf(s)) ||
            item.inside.is_some_and(|id| !item.kind.is_file() || !layout.item(id).is_some_and(|o|o.kind.container())) {
            return Err(io::Error::other("Invalid spatial layout"));
        }
    }
    Ok(())
}

pub struct Vault {
    pub layout:Layout,
    root:PathBuf,
    writable:bool,
}
impl Vault {
    pub fn locked(root:PathBuf)->Self {Self{layout:Layout::default(),root,writable:false}}
    pub fn open(root:PathBuf)->io::Result<Self> {
        fs::create_dir_all(&root)?;
        let path=root.join("space.json");
        let mut vault=Self{layout:Layout::default(),root,writable:true};
        let pending=vault.root.join("pending.json");
        if path.try_exists()? {
            vault.layout=serde_json::from_slice(&fs::read(&path)?)?;
            validate(&vault.layout)?;
            if pending.try_exists()? {
                let intent:Intent=serde_json::from_slice(&fs::read(&pending)?)?;
                validate(&intent.before)?;
                validate(&intent.after)?;
                if vault.layout==intent.before {
                    for (a,b) in intent.changes(&vault.root).into_iter().rev() {
                        if !a.try_exists()? && b.try_exists()? {relocate(&b,&a)?;}
                    }
                } else if vault.layout!=intent.after {return Err(io::Error::other("Unresolved file move"));}
                fs::remove_file(pending)?;
            }
        } else {
            if pending.try_exists()? {return Err(io::Error::other("Layout missing during move"));}
            vault.layout.add(Kind::Case,Vec3::new(-2.87,DESK_Y,1.12),0.08);
            vault.layout.add(Kind::Case,Vec3::new(2.82,DESK_Y,1.07),-0.11);
            vault.layout.add(Kind::Shelf,Vec3::new(5.7,0.,-3.6),-0.51);
            vault.layout.add(Kind::Barrel,Vec3::new(-4.52,0.,2.19),0.);
            vault.layout.add(Kind::Planter,Vec3::new(4.5,0.,2.15),0.);
            vault.layout.add(Kind::Site("https://bevy.org/".into()),Vec3::new(-1.4,DESK_Y,0.89),0.);
            save_json(&path,&vault.layout)?;
            vault.import_reader("Welcome.txt",include_bytes!("../assets/welcome.txt").as_slice(),Vec3::new(-1.89,DESK_Y,1.34))?;
            vault.import_reader("Field notes.md",b"# Field notes\n\nA place for observations from the harbour.\n".as_slice(),Vec3::new(1.66,DESK_Y,1.21))?;
            vault.import_reader("Harbour.jpg",fs::File::open(crate::assets_dir().join("surfaces/harbour.jpg"))?,Vec3::new(2.07,DESK_Y,1.2))?;
        }
        Ok(vault)
    }
    pub fn path(&self,id:Id)->Option<PathBuf> {
        self.layout.item(id)?.relative().map(|rel|self.root.join(rel))
    }
    pub fn commit(&mut self,next:Layout)->io::Result<()> {
        if !self.writable {return Err(io::Error::other("The collection is read-only."));}
        validate(&next)?;
        let plan=Intent{before:self.layout.clone(),after:next};
        let moves=plan.changes(&self.root);
        let pending=self.root.join("pending.json");
        for (from,to) in &moves {
            if !from.is_file() {return Err(io::Error::other("Source file is missing"));}
            if to.try_exists()? {return Err(io::Error::other("That location already contains a file with this name"));}
        }
        if !moves.is_empty(){ save_json(&pending,&plan)?; }
        let mut completed=0;
        let result=(||{
            for (from,to) in &moves {relocate(from,to)?;completed+=1;}
            save_json(&self.root.join("space.json"),&plan.after)
        })();
        if let Err(err)=result {
            for (from,to) in moves[..completed].iter().rev() {
                if relocate(to,from).is_err() {
                    self.writable=false;
                    return Err(io::Error::other("Move interrupted. Restart to recover the layout."));
                }
            }
            if !moves.is_empty(){fs::remove_file(pending)?;}
            return Err(err);
        }
        self.layout=plan.after;
        if !moves.is_empty() {let _=fs::remove_file(pending);}
        Ok(())
    }
    pub fn import(&mut self,source:&Path,point:Vec3)->io::Result<Id> {
        if !source.is_file(){return Err(io::Error::other("Drop one or more individual files."));}
        let name=source.file_name().unwrap().to_string_lossy();
        self.import_reader(&name,fs::File::open(source)?,point)
    }
    pub fn import_reader(&mut self,name:&str, mut source:impl Read,point:Vec3)->io::Result<Id> {
        if !self.writable || !leaf(name) {return Err(io::Error::other("Cannot import this file name."));}
        let mut next=self.layout.clone();
        let id=next.add(Kind::File(name.to_owned()),point,0.);
        let item=next.objects.last_mut().unwrap();
        let mut path=self.root.join(item.relative().unwrap());
        if path.try_exists()? {
            item.kind=Kind::File(format!("{id} - {name}"));
            path=self.root.join(item.relative().unwrap());
        }
        fs::create_dir_all(path.parent().unwrap())?;
        let mut out=fs::File::create_new(&path)?;
        if let Err(e)=io::copy(&mut source,&mut out).and_then(|_|out.sync_all()).and_then(|_|self.commit(next)) {
            drop(out);
            let _=fs::remove_file(path);
            return Err(e);
        }
        Ok(id)
    }
}
