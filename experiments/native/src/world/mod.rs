mod characters;
mod objects;

use crate::{island,vault::DESKS};
use bevy::{
    anti_alias::taa::TemporalAntiAliasing,camera::{Exposure,Hdr},core_pipeline::tonemapping::Tonemapping,
    light::{CascadeShadowConfigBuilder,DirectionalLightShadowMap,NotShadowCaster,FogVolume,VolumetricFog,VolumetricLight},
    math::vec3 as v,post_process::bloom::Bloom,prelude::*,reflect::TypePath,
    render::{view::{ColorGrading,ColorGradingGlobal},render_resource::AsBindGroup},shader::ShaderRef,
};

pub struct CoastPlugin;
impl Plugin for CoastPlugin{
    fn build(&self,app:&mut App){
        app.add_plugins(MaterialPlugin::<Harbour>::default())
            .insert_resource(DirectionalLightShadowMap{size:3072})
            .insert_resource(GlobalAmbientLight{color:Color::srgb(0.82,0.89,1.),brightness:920.,..default()})
            .add_systems(Startup,(lighting,scenery,characters::spawn))
            .add_systems(Update,(island::movement,characters::animate,objects::populate,objects::pose,objects::photos).chain());
    }
}

#[derive(Asset,TypePath,AsBindGroup,Clone,Debug)]
struct Harbour {
    #[texture(0)]
    #[sampler(1)]
    panorama:Handle<Image>,
    #[uniform(2)]
    settings:Vec4,
}
impl Material for Harbour {
    fn fragment_shader()->ShaderRef {"shaders/harbour.wesl".into()}
}

fn lighting(mut commands:Commands,server:Res<AssetServer>,mut meshes:ResMut<Assets<Mesh>>,mut mats:ResMut<Assets<Harbour>>) {
    commands.spawn((
        Camera3d::default(),Hdr,Msaa::Off,
        Projection::Perspective(PerspectiveProjection{fov:island::FOV,far:360.,near:0.043,..default()}),
        Exposure{ev100:10.35},Tonemapping::AcesFitted,
        ColorGrading{global:ColorGradingGlobal{post_saturation:0.97,exposure:0.13,..default()},..default()},
        TemporalAntiAliasing::default(),bevy::pbr::ScreenSpaceAmbientOcclusion{radius:0.62,..default()},
        Bloom{intensity:0.085,..Bloom::NATURAL},
        VolumetricFog{ambient_intensity:0.03,step_count:40,..default()},
        DistanceFog{color:Color::srgb(0.94,0.812,0.657),falloff:FogFalloff::Linear{start:14.,end:87.},..default()},
    ));
    commands.spawn((FogVolume{density_factor:0.018,scattering:0.24,absorption:0.13,..default()},
        Transform::from_xyz(0.,4.,0.).with_scale(v(45.,16.,45.))));
    commands.spawn((
        DirectionalLight{
            color:Color::srgb(1.,0.814,0.59),illuminance:15350.,shadow_maps_enabled:true,
            shadow_depth_bias:0.016,shadow_normal_bias:0.57,..default()
        },VolumetricLight,Transform::from_xyz(-5.8,5.6,-11.).looking_at(Vec3::ZERO,Vec3::Y),
        CascadeShadowConfigBuilder{first_cascade_far_bound:5.,maximum_distance:50.,..default()}.build(),
    ));
    let panorama=server.load("surfaces/harbour.jpg");
    let mut sea_material=|water:f32|mats.add(Harbour{panorama:panorama.clone(),settings:Vec4::X*water});
    let sphere=Sphere::new(185.).mesh().uv(96,48).with_inverted_winding().unwrap();
    commands.spawn((Mesh3d(meshes.add(sphere)),MeshMaterial3d(sea_material(0.)),NotShadowCaster));
    commands.spawn((Mesh3d(meshes.add(Plane3d::default().mesh().size(242.,242.))),MeshMaterial3d(sea_material(1.)),Transform::from_xyz(0.,-1.57,0.),NotShadowCaster));
}

fn model(server:&AssetServer,name:&str)->WorldAssetRoot {
    WorldAssetRoot(server.load(GltfAssetLabel::Scene(0).from_asset(format!("props/{name}.glb"))))
}
fn scenery(mut commands:Commands,server:Res<AssetServer>,mut materials:ResMut<Assets<StandardMaterial>>,mut meshes:ResMut<Assets<Mesh>>) {
    commands.spawn(WorldAssetRoot(server.load(GltfAssetLabel::Scene(0).from_asset("gallery.glb"))));
    let lamp=materials.add(StandardMaterial{emissive:LinearRgba::rgb(11.,6.4,1.96),..default()});
    let bulb=meshes.add(Sphere::new(0.042));
    let mut add=|name:&str,p:Vec3,yaw:f32,scale:f32|{
        commands.spawn((model(&server,name),Transform::from_translation(p).with_scale(Vec3::splat(scale)).with_rotation(Quat::from_rotation_y(yaw))));
    };
    for desk in DESKS {add("painted_wooden_table",island::xyz(desk),0.,1.006);}
    for s in [-1.,1.] {
        add("painted_wooden_bench",v(s*4.4,0.,-6.77),-0.081*s,1.18);
        add("island_tree_01",v(s*10.62,-0.48,4.62),s*1.36,1.42);
        add("island_tree_01",v(s*11.51,-1.06,-6.35),-s*0.81,1.82);
        add("coast_rocks_01",v(s*13.,-1.92,2.3),0.41*s,0.35);
        for k in 0..5 {
            let z=-6.54+1.55*k as f32;
            add("wooden_bookshelf_worn",v(s*9.59,0.,z),-s*1.57,1.06);
            for n in 0..11 {
                let y=0.18+0.34*(n%5)as f32;
                add("book_encyclopedia_set_01",v(s*9.41,y,z-0.33+0.061*n as f32),-s*1.57,1.15);
            }
        }
        for (x,z) in [(2.,-7.56),(6.23,-7.12),(7.85,0.93),(9.38,4.18),(3.5,8.5)] {
            add("potted_plant_04",v(x*s,0.,z),s*x,4.72);
        }
        for n in 0..28 {
            let t=n as f32;
            let pos=v(s*(9.82+0.12*(t*2.7).sin()),-0.025,1.8+0.232*t);
            add("shrub_03",pos,s*t*0.92,1.45+0.54*(t*1.21).cos());
            add("grass_medium_01",pos-v(s*0.34,0.,0.),t,1.41);
            add("grass_medium_01",v(s*(3.42+t*0.235),0.,8.64),t*0.61,1.7);
        }
    }
    let lanterns=[v(-3.28,0.961,0.779),v(3.26,0.961,0.781),v(-6.64,0.072,-3.02),v(6.28,0.06,-3.13),v(-2.,0.448,-7.79),v(2.,0.448,-7.79)];
    for &p in &lanterns {add("Lantern_01",p,1.32,1.73);}
    for pos in lanterns {
        commands.spawn((Mesh3d(bulb.clone()),MeshMaterial3d(lamp.clone()),Transform::from_translation(pos+Vec3::Y*0.22),NotShadowCaster));
        commands.spawn((PointLight{color:Color::srgb(1.,0.61,0.26),intensity:970.,radius:0.085,range:4.9,..default()},Transform::from_translation(pos+Vec3::Y*0.24)));
    }
}
