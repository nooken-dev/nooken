mod style;
mod work;
mod plaza;

use crate::{island::{Island,Mode,xyz},browser::Browser,vault::Kind};
use bevy::{prelude::{Entity,Local,NonSendMut,ResMut,Single,With,Vec3},window::PrimaryWindow};
use bevy_egui::{EguiContexts,egui::*};
use style::*;

fn shortcuts(ctx:&Context,s:&mut Island,b:&mut Browser) {
    let key=|k|ctx.input(|i|i.key_pressed(k));
    if key(Key::Escape){
        if s.mode!=Mode::Plaza {s.switch(Mode::Plaza);}
        else if s.carry.is_some(){s.carry=None;s.selected.clear();}
        else if !s.selected.is_empty(){s.selected.clear();}
        else if s.open.is_some(){s.close_case();}
        else{s.view.reset();}
        return;
    }
    if s.mode==Mode::Browser && ctx.input(|i|i.modifiers.command) && key(Key::L){b.location();return;}
    if s.mode!=Mode::Plaza || s.carry.is_some(){return;}
    if key(Key::B){s.switch(Mode::Browser);b.location();}
    if key(Key::C){s.build(Kind::Case);}
    if key(Key::F){
        if s.view.focus.is_some(){s.open=None;s.view.reset();}
        else {
            let anchor=xyz(s.player)+s.view.rotation()*Vec3::NEG_Z*3.16;
            s.view.focus=Some(Vec3::new(anchor.x,0.47,anchor.z));s.view.distance=7.84;s.view.pitch=0.99;
            s.hud=true;
        }
    }
    if key(Key::F1){s.switch(Mode::Help);}
    if key(Key::H){s.hud= !s.hud;}
    if key(Key::N){s.switch(Mode::Note);}
    if key(Key::Num0){s.open=None;s.view.reset();}
}

pub fn draw(mut contexts:EguiContexts,mut island:ResMut<Island>,mut browser:NonSendMut<Browser>,
    window:Single<Entity,With<PrimaryWindow>>,mut initialized:Local<bool>,mut reading:Local<work::Reading>,
    mut press:Local<plaza::Press>)->bevy::prelude::Result{
    let ctx=contexts.ctx_mut()?;
    if !*initialized {configure(ctx);*initialized=true;return Ok(());}
    let screen=ctx.viewport_rect();
    if screen.width()<2.||screen.height()<2.{browser.hide();return Ok(());}
    let mut ui=Ui::new(ctx.clone(),"gallery".into(),UiBuilder::new().layer_id(LayerId::background()).max_rect(screen));
    browser.poll(&mut island,ctx.memory(|m|m.has_focus(Id::new("url"))));
    shortcuts(ctx,&mut island,&mut browser);
    let mut web_rect=None;
    match island.mode{
        Mode::Plaza=>plaza::draw(&mut ui,&mut island,&mut browser,&mut press),
        Mode::Help=>work::guide(&ui,&mut island),
        Mode::Note|Mode::Read=>work::book_view(&mut ui,&mut island,&mut reading),
        Mode::Browser=>web_rect=work::browser(&mut ui,&mut island,&mut browser),
    }
    if let Some(rect)=web_rect {browser.show(*window,rect,ctx.pixels_per_point());}
    else{browser.hide();}
    if island.mode!=Mode::Browser {
        let message=island.fault.as_ref().or_else(||island.notice.as_ref().filter(|(t,_)|t.elapsed().as_secs_f32()<3.6).map(|(_,text)|text));
        if let Some(msg)=message {
            let c=screen.center_top()+vec2(0.,41.);
            let w=(msg.chars().count() as f32*7.8+39.).min(screen.width()-30.);
            card(ui.painter(),Rect::from_center_size(c,vec2(w,39.)),7,INK);
            middle(ui.painter(),c,msg,strong(14.),PAPER);
        }
    }
    Ok(())
}
