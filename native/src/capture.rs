//! Reproducible hidden-window integration run. Exercises real inputs in a disposable profile.
use crate::{browser::Browser, island::{Island,Mode},vault::{self,START}};
use bevy::{prelude::*,render::view::screenshot::{Screenshot,save_to_disk},time::TimeUpdateStrategy};
use bevy_egui::{EguiInput,EguiPreUpdateSet,egui::{self,Event,Key,PointerButton}};

pub fn install(app:&mut App) {
    assert!(std::env::var_os("GAMEOS_DATA_DIR").is_some(),"Choose a scratch GAMEOS_DATA_DIR");
    app.insert_resource(TimeUpdateStrategy::ManualDuration(std::time::Duration::from_secs_f64(1./60.)))
        .add_systems(PreUpdate,run.after(EguiPreUpdateSet::ProcessInput).before(EguiPreUpdateSet::BeginPass));
}

fn tap(input:&mut EguiInput,key:Key) {
    for pressed in [true,false] {
        input.0.events.push(Event::Key{key,physical_key:Some(key),pressed,repeat:false,modifiers:Default::default()});
    }
}
fn pointer(input:&mut EguiInput,pos:egui::Pos2,button:PointerButton,pressed:bool) {
    input.0.events.push(Event::PointerMoved(pos));
    input.0.events.push(Event::PointerButton{pos,button,pressed,modifiers:Default::default()});
}

#[allow(clippy::too_many_arguments)]
fn run(
    mut commands:Commands, mut frame:Local<u32>,mut state:ResMut<Island>,
    browser:NonSend<Browser>, mut window:Single<&mut Window>, mut inputs:Query<&mut EguiInput>,
    mut keys:ResMut<ButtonInput<KeyCode>>,
) {
    let Ok(mut ui)=inputs.single_mut() else {return;};
    ui.0.focused=true;
    let dir=vault::data_dir();
    let mut capture=|name:&str|{
        commands.spawn(Screenshot::primary_window()).observe(save_to_disk(dir.join(format!("{name}.png"))));
    };
    *frame+=1;
    let f=*frame;
    match f {
        1=>{
            std::fs::create_dir_all(&dir).unwrap();
            assert!(state.fault.is_none(),"{:?}",state.fault);
            window.resolution.set(1440.,810.);
        }
        135=>capture("gallery"),
        143=>tap(&mut ui,Key::F),
        159=>capture("survey"),
        162|163|187|188|193|197|198=>{
            let id=if f<=187 {7}else{2};
            let obj=state.item(id).unwrap();
            let p=state.view.project(obj.pos()+Vec3::Y*obj.kind.height()*0.48).unwrap();
            assert_eq!(state.pick(p),Some(id));
            let at=egui::pos2(p.x,p.y);
            if f==188 {ui.0.events.push(Event::PointerMoved(at));}
            else {pointer(&mut ui,at,PointerButton::Primary,matches!(f,162|187|197));}
        }
        177=>{assert_eq!(state.mode,Mode::Read);capture("read");}
        180=>tap(&mut ui,Key::Escape),
        196=>{
            assert_eq!(state.item(7).unwrap().inside,Some(2));
            let p=state.vault.path(7).unwrap();
            assert_eq!(std::fs::read(&p).unwrap(),include_bytes!("../assets/welcome.txt"));
            assert_eq!(vault::Vault::open(dir.join("Collection")).unwrap().layout,state.vault.layout);
            info!("Verified the stowed file and saved layout. {}",p.display());
        }
        203=>ui.0.events.push(Event::PointerGone),
        225=>{assert_eq!(state.open,Some(2));capture("case");}
        227=>tap(&mut ui,Key::Escape),
        230=>tap(&mut ui,Key::B),
        238=>{assert_eq!(state.mode,Mode::Browser);capture("browser");}
        242=>if let Ok(url)=std::env::var("GAMEOS_SMOKE_URL") {ui.0.events.push(Event::Text(url));},
        245=>if std::env::var_os("GAMEOS_SMOKE_URL").is_some(){tap(&mut ui,Key::Enter);},
        248..=535 if std::env::var_os("GAMEOS_SMOKE_URL").is_some()=>{
            if let Some(view)=browser.page() && !browser.current.is_empty() && !browser.loading {
                info!("Browser loaded {}. Bounds {:?}",browser.current,view.bounds());
                view.evaluate_script_with_callback("document.title",|title|println!("Document title {title}")).unwrap();
                *frame=535;
            }
            assert!(f<535,"WebView failed. {:?} {:?}",browser.address,browser.error);
        }
        248..=535=>*frame=535,
        545=>tap(&mut ui,Key::Escape),
        551=>{assert_eq!(state.mode,Mode::Plaza);keys.press(KeyCode::KeyW);}
        593=>{keys.release(KeyCode::KeyW);assert!(state.player.y<START.y-1.25);}
        610=>pointer(&mut ui,egui::pos2(756.,390.),PointerButton::Secondary,true),
        611..=635=>ui.0.events.push(Event::PointerMoved(egui::pos2(756.-(f-610) as f32*6.5,390.+(f-610) as f32))),
        636=>pointer(&mut ui,egui::pos2(593.5,415.),PointerButton::Secondary,false),
        644=>{assert!(state.view.yaw>0.6);capture("orbit");}
        650=>{state.view.yaw=2.66;state.hud=false;}
        667=>capture("pier"),
        673=>{
            state.view.reset();
            state.hud=true;
            state.player=START;
            window.resolution.set(960.,585.);
        }
        692=>capture("compact"),
        696=>tap(&mut ui,Key::F1),
        705=>capture("guide"),
        711=>tap(&mut ui,Key::Escape),
        715=>tap(&mut ui,Key::F),
        725=>capture("compact-files"),
        741=>{commands.write_message(AppExit::Success);}
        _=>(),
    }
}

