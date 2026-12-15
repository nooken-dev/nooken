use crate::island::Island;
use bevy::{prelude::*,world_serialization::WorldInstanceReady};
use std::time::Duration;

const MODEL:&str="actor/keeper.glb";
#[derive(Component)]
pub struct Keeper;
#[derive(Resource)]
pub(super) struct Motion {
    graph:Handle<AnimationGraph>,
    clips: Vec<AnimationNodeIndex>,
}
#[derive(Component,Default)]
pub struct Action(usize);

pub(super) fn spawn(mut commands:Commands,server:Res<AssetServer>,mut graphs:ResMut<Assets<AnimationGraph>>){
    let (graph,clips)=AnimationGraph::from_clips((0..5).map(|n|server.load(GltfAssetLabel::Animation(n).from_asset(MODEL))));
    commands.insert_resource(Motion{graph:graphs.add(graph),clips});
    commands.spawn((
        Keeper,WorldAssetRoot(server.load(GltfAssetLabel::Scene(0).from_asset(MODEL))),
        Transform::from_scale(Vec3::splat(0.938)),
    )).observe(ready);
}
fn ready(e:On<WorldInstanceReady>,children:Query<&Children>,mut players:Query<&mut AnimationPlayer>,
    mut commands:Commands,motion:Res<Motion>){
    for id in children.iter_descendants(e.entity) {
        if let Ok(mut player)=players.get_mut(id) {
            let mut transitions=AnimationTransitions::new();
            transitions.play(&mut player,motion.clips[0],Duration::ZERO).repeat();
            commands.entity(id).insert((AnimationGraphHandle(motion.graph.clone()),transitions,Action::default()));
        }
    }
}

pub(super) fn animate(state:Res<Island>,motion:Res<Motion>,mut keeper:Single<(&mut Transform,&mut Visibility),With<Keeper>>,
    mut players:Query<(&mut AnimationPlayer,&mut AnimationTransitions,&mut Action)>) {
    let (tr,visibility)=&mut *keeper;
    tr.translation=crate::island::xyz(state.player);
    tr.rotation=Quat::from_rotation_y(state.facing+std::f32::consts::PI);
    **visibility=if state.view.focus.is_some() || state.view.eye.distance(tr.translation+Vec3::Y*1.4)<0.79 {
        Visibility::Hidden
    } else {Visibility::Inherited};
    let idx=if state.carry.is_some(){if state.speed>0.{4}else{3}}
        else if state.speed>3. {2} else if state.speed>0. {1} else {0};
    for (mut player,mut transitions,mut action) in &mut players {
        if action.0!=idx {
            transitions.play(&mut player,motion.clips[idx],Duration::from_millis(172))
                .set_speed(if idx==1||idx==4 {1.34}else{1.}).repeat();
            action.0=idx;
        }
    }
}
