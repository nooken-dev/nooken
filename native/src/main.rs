#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

#[cfg(feature="capture")]
mod capture;
mod vault;
mod island;
mod world;
mod ui;
mod archive;
mod browser;

use bevy::{
    prelude::*,
    window::{WindowResolution,WindowResizeConstraints},
    winit::{UpdateMode, WinitSettings},
};
use bevy_egui::EguiPlugin;
use std::time::Duration;

fn assets_dir()->std::path::PathBuf {
    let exe=std::env::current_exe().expect("application path");
    let nearby=exe.parent().unwrap().join("assets");
    if nearby.is_dir(){nearby}else{std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("assets")}
}
fn main() {
    let mut app=App::new();
    #[cfg(feature="capture")]
    capture::install(&mut app);
    app
        .insert_resource(ClearColor(Color::srgb(0.055,0.153,0.166)))
        .insert_resource(WinitSettings {
            focused_mode: UpdateMode::reactive_low_power(Duration::from_millis(16)),
            unfocused_mode: UpdateMode::reactive_low_power(Duration::from_millis(if cfg!(feature="capture"){16}else{110})),
        })
        .add_plugins(DefaultPlugins.set(AssetPlugin{file_path:assets_dir().display().to_string(),..default()}).set(bevy::render::RenderPlugin {
            synchronous_pipeline_compilation:true,
            ..default()
        }).set(WindowPlugin {
            primary_window: Some(Window {
                visible: !cfg!(feature="capture"),
                title:"GameOS  /  Breakwater".into(),
                resolution:WindowResolution::new(1440,810),
                resize_constraints:WindowResizeConstraints { min_width: 940.,min_height:570., ..default() },
                ..default()
            }),
            ..default()
        }))
        .add_plugins(EguiPlugin::default())
        .init_resource::<island::Island>()
        .init_non_send::<browser::Browser>()
        
        .add_plugins(world::CoastPlugin)
        .add_systems(bevy_egui::EguiPrimaryContextPass,ui::draw)
        
        .run();
}



