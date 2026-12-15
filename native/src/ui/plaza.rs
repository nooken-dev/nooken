use super::style::*;
use crate::{browser::Browser,island::{Island,LENS,Mode,View},vault::{Kind,Id}};
use bevy::math::{Vec2 as World,Vec3,Vec3Swizzles};
use bevy_egui::egui::*;

#[derive(Default)]
pub struct Press {start:Option<(Pos2,Id)>}

fn project(view:View,p:Vec3)->Option<Pos2> {view.project(p).map(|at|pos2(at.x,at.y))}
fn identify(ui:&Ui,at:Pos2,title:&str,selected:bool)->Rect{
    let p=ui.painter();
    let title=if title.chars().count()>44 {format!("{}…",title.chars().take(43).collect::<String>())}else{title.into()};
    let color=if selected{GOLD}else{PAPER};
    let layout=p.layout_no_wrap(title,strong(14.),color);
    let r=Rect::from_center_size(at,layout.size()+vec2(23.,14.));
    p.rect_filled(r,5,Color32::from_rgba_unmultiplied(16,20,21,228));
    p.galley(r.center()-layout.size()/2.,layout,color);
    r
}
fn caption(ui:&Ui,text:&str) {
    let p=ui.painter();
    let mid=ui.max_rect().center_bottom()-vec2(0.,42.);
    let galley=p.layout_no_wrap(text.into(),strong(14.),PAPER);
    let size=galley.size()+vec2(39.,22.);
    p.rect_filled(Rect::from_center_size(mid,size),6,Color32::from_rgba_unmultiplied(14,18,18,222));
    p.galley(mid-galley.size()*0.5,galley,PAPER);
}

pub fn use_item(s:&mut Island,b:&mut Browser,id:Id) {
    let Some(item)=s.item(id) else{return;};
    match &item.kind {
        Kind::File(_)=>{s.inspect=Some(id);s.switch(Mode::Read);}
        Kind::Site(url)=>{b.visit(url);s.switch(Mode::Browser);}
        _=>s.toggle_case(id),
    }
}
fn orbit_input(ui:&Ui,s:&mut Island) {
    let (delta,scroll)=ui.input(|i|{
        let d=if i.pointer.button_down(PointerButton::Secondary){i.pointer.delta()}else{Vec2::ZERO};
        (d,i.smooth_scroll_delta().y)
    });
    s.view.yaw-=delta.x*0.0056;
    s.view.pitch=(s.view.pitch+delta.y*0.0041).clamp(-0.095,1.36);
    s.view.distance=(s.view.distance*(-scroll*0.00168).exp()).clamp(1.49,11.3);
}
pub fn draw(ui:&mut Ui,s:&mut Island,b:&mut Browser,press:&mut Press) {
    let key=|k|ui.input(|i|i.key_pressed(k));
    let (pointer,click,pressed,released,held,shift)=ui.input(|i|(
        i.pointer.interact_pos().or_else(||i.pointer.hover_pos()),
        i.pointer.primary_clicked(),i.pointer.primary_pressed(),i.pointer.primary_released(),
        i.pointer.primary_down(),i.modifiers.shift));
    let pos=pointer.unwrap_or(pos2(-800.,-800.));
    let coord=World::new(pos.x,pos.y);
    let screen=ui.max_rect();
    let view=s.view;
    let p=ui.painter();
    orbit_input(ui,s);
    let mut aimed=pointer.and_then(|_|s.pick(coord));
    let near=s.near();
    let lens=project(view,LENS+Vec3::Y*1.86);
    let lens_hit=pointer.is_some() && lens.is_some_and(|at|rect(at.x-61.,at.y-24.,122.,136.).contains(pos));
    if s.carry.is_none() && s.hud {
        let help=rect(screen.right()-66.,22.,42.,42.);
        if hit(ui,"Guide",help).on_hover_text("Controls  ·  F1").clicked(){s.switch(Mode::Help);return;}
        p.circle_filled(help.center(),20.,Color32::from_black_alpha(180));
        icon(p,help.center(),HELP,19.,PAPER);
        if help.contains(pos){return;}
        let loc=rect(24.,21.,196.,57.);
        p.rect_filled(loc,6,Color32::from_rgba_unmultiplied(15,19,21,195));
        compass(p,loc.left_center()+vec2(29.,0.),16.);
        label(p,loc.left_top()+vec2(55.,19.),"Breakwater",book(20.),PAPER);
        let zone=if s.player.y>8. {"Pier"}else if s.player.x.abs()<1. {"Terrace"}else if s.player.x>0. {"East gallery"}else{"West gallery"};
        let time=chrono::Local::now().format("%H:%M").to_string();
        label(p,loc.left_top()+vec2(56.,41.),&format!("{zone}   ·   {time}"),strong(12.5),GOLD);
        if loc.contains(pos){return;}
        if let Some(pt)=lens && screen.shrink(60.).contains(pt) {
            let r=identify(ui,pt,"Browser   B",lens_hit);
            line(p,r.center_bottom(),r.center_bottom()+vec2(0.,12.),GOLD);
        }
    }
    // Labels are attached to projected objects. Object picking is still available
    // with labels off. In survey mode, deconflict nearby titles vertically.
    let mut used:Vec<Rect>=vec![];
    let mut toggled=None;
    for obj in &s.vault.layout.objects {
        let Some((world,_))=s.pose(obj) else {continue;};
        let Some(at)=project(view,world+Vec3::Y*(obj.kind.height()+0.094)) else{continue;};
        if !screen.shrink2(vec2(12.,18.)).contains(at){continue;}
        let chosen=s.selected.contains(&obj.id);
        let hover=aimed==Some(obj.id);
        let carrying=s.carry.as_ref().is_some_and(|c|c.ids.contains(&obj.id));
        let storage=obj.kind.container();
        let highlight=s.carry.as_ref().is_some_and(|c|c.target==Some(obj.id));
        if chosen||hover||highlight {
            let hue=if carrying||highlight {GOLD}else{PAPER};
            p.circle_filled(at,4.6,hue);
            p.circle_stroke(at,7.,Stroke::new(1.,hue));
        }
        let survey=view.focus.is_some();
        let show=s.hud&&(hover||chosen||highlight||survey||s.carry.is_some()&&storage);
        if !show||carrying{continue;}
        let title=if storage {format!("{}  ·  {}",obj.kind.title(),s.vault.layout.count(obj.id))}else{obj.kind.title()};
        let mut center=at-vec2(0.,29.);
        for _ in 0..9 {
            let bounds=Rect::from_center_size(center,vec2(137.,34.));
            if !used.iter().any(|r|r.intersects(bounds)){break;}
            center.y-=36.;
        }
        if center.y<20. {continue;}
        line(p,at,center+vec2(0.,14.),Color32::from_white_alpha(136));
        let r=identify(ui,center,&title,highlight||chosen||hover);
        if r.contains(pos)&&s.carry.is_none(){toggled=Some(obj.id);}
        used.push(r);
    }
    if toggled.is_some(){aimed=toggled;}
    if let Some(id)=aimed && pressed {press.start=Some((pos,id));}
    if let Some((at,id))=press.start && held && pos.distance(at)>6. && s.carry.is_none() {
        s.carry_items(id,true);
        press.start=None;
    }
    if released {press.start=None;}
    if s.carry.is_some() {
        {
            let c=s.carry.as_mut().unwrap();
            if key(Key::R) {c.yaw+=std::f32::consts::FRAC_PI_4;}
            if key(Key::Q){c.lift=(c.lift+0.15).min(3.6);}
            if key(Key::Z){c.lift=(c.lift-0.15).max(0.);}
            if key(Key::Tab) && let Some(kind)=&mut c.new && kind.container() {
                *kind=match kind {Kind::Case=>Kind::Shelf,Kind::Shelf=>Kind::Barrel,Kind::Barrel=>Kind::Planter,_=>Kind::Case};
            }
        }
        s.point_carry(coord);
        let c=s.carry.as_ref().unwrap();
        ui.ctx().set_cursor_icon(CursorIcon::Grabbing);
        let instruction=if let Some(target)=c.target {
            format!("Store in {}   ·   Release or click",s.item(target).unwrap().kind.title())
        }else{
            let what=if let Some(kind)=&c.new {if kind.container(){format!("{}   ·   Tab  Change object",kind.title())}else{"Website lantern".into()}}
                else if c.ids.len()>1 {format!("{} objects",c.ids.len())} else {"Carrying".into()};
            let area=c.point.map(|p|if p.z>8.{"Pier"}else if p.x< -0.99{"West gallery"}else if p.x>0.99{"East gallery"}else{"Terrace"}).unwrap_or("Aim at a surface");
            format!("{what}   ·   {area}   ·   R  Rotate   ·   Q/Z  Height   ·   Esc  Cancel")
        };
        caption(ui,&instruction);
        if let Some(point)=c.point && let Some(at)=project(view,point) {
            p.circle_stroke(at,8.,Stroke::new(1.6,GOLD));
        }
        if click || (c.drag&&released) {
            s.put_down();
            if let Some(c)=&mut s.carry {c.drag=false;}
        }
        return;
    }
    if aimed.is_some()||lens_hit {ui.ctx().set_cursor_icon(CursorIcon::PointingHand);}
    if s.hud {
        let hint=if !s.selected.is_empty() {
            format!("{} selected    ·    G  Carry together    ·    Esc  Clear",s.selected.len())
        } else if s.open.is_some() {
            "Click a file to read   ·   Drag it out or press G   ·   Esc  Close".to_owned()
        }else if let Some(id)=aimed.or(near) {
            let o=s.item(id).unwrap();
            format!("{}    ·    Click  {}    ·    Drag  Move    ·    Shift + click  Group",o.kind.title(),if o.kind.container(){"Open"}else{"Read"})
        }else if view.focus.is_some() {
            "Drag files onto surfaces or into objects   ·   N  New note   ·   C  Add case   ·   F  Return".into()
        }else{
            "WASD  Walk    ·    Right drag  Look    ·    F  Organize    ·    B  Web    ·    F1  Guide".into()
        };
        caption(ui,&hint);
    }
    if key(Key::G) && let Some(id)=s.selected.first().copied().or(aimed).or(near) {
        s.carry_items(id,false);
        if s.open.is_some(){s.close_case();}
    } else if key(Key::Delete) && let Some(id)=aimed && s.item(id).is_some_and(|o|!o.kind.is_file()) {
        s.remove_empty(id);
    } else if (click&&lens_hit&&aimed.is_none()) || (key(Key::E)&&s.player.distance(LENS.xz())<1.72) {
        s.switch(Mode::Browser);b.location();
    } else if let Some(id)=if key(Key::E){near}else if click{aimed}else{None} {
        if shift{
            if s.selected.contains(&id){s.selected.retain(|i|*i!=id);}else{s.selected.push(id);}
        }else{use_item(s,b,id);}
    }else if click {s.selected.clear();}
}
