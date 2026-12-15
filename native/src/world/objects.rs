use super::model;
use crate::{island::Island,vault::{Kind,Id}};
use bevy::{asset::RenderAssetUsages, math::vec3 as v, prelude::*,tasks::{AsyncComputeTaskPool,Task,block_on,futures_lite::future},};
use std::path::{Path,PathBuf};

#[derive(Component)]
pub(super) struct Prop(Option<Id>);
#[derive(Component)]
pub(super) struct Lid(Id);
#[derive(Component)]
pub(super) struct Photo(Task<Option<image::DynamicImage>>);

fn photograph(path:&Path)->bool {
    path.extension().is_some_and(|s|matches!(s.to_string_lossy().to_ascii_lowercase().as_str(),"jpg"|"jpeg"|"png"))
}

fn thumbnail(path:PathBuf)->Option<image::DynamicImage> {
    let mut image=image::ImageReader::open(path).ok()?;
    let mut limits=image::Limits::default();
    limits.max_image_width=Some(12000);
    limits.max_image_height=Some(12000);
    limits.max_alloc=Some(320*1024*1024);
    image.limits(limits);
    Some(image.decode().ok()?.thumbnail(1024,1024))
}

#[derive(Default)]
pub(super) struct DrawState {revision:u64,preview:Option<Kind>}

#[allow(clippy::too_many_arguments)]
pub(super) fn populate(mut commands:Commands,state:Res<Island>,mut last:Local<DrawState>,
    old:Query<(Entity,&Prop)>,server:Res<AssetServer>,mut meshes:ResMut<Assets<Mesh>>,
    mut materials:ResMut<Assets<StandardMaterial>>) {
    let preview=state.carry.as_ref().and_then(|c|c.new.clone());
    if last.revision==state.revision && last.preview==preview{return;}
    let refresh=last.revision!=state.revision;
    for (e,prop) in &old {
        if refresh || prop.0.is_none(){commands.entity(e).despawn();}
    }
    last.revision=state.revision;
    last.preview=preview.clone();
    let items=state.vault.layout.objects.iter().filter(|_|refresh).map(|item|(Some(item.id),&item.kind))
        .chain(preview.as_ref().map(|k|(None,k)));
    for (id,kind) in items {
        let root=commands.spawn((Prop(id),Transform::default(),Visibility::Hidden)).id();
        let path=id.and_then(|key|state.vault.path(key));
        if let Some(path)=path.filter(|path|photograph(path)) {
            let frame=materials.add(StandardMaterial{base_color:Color::srgb(0.88,0.824,0.72),perceptual_roughness:0.82,..default()});
            commands.spawn((ChildOf(root),Mesh3d(meshes.add(Cuboid::new(0.355,0.327,0.027))),MeshMaterial3d(frame),Transform::from_xyz(0.,0.164,0.)));
            let photo=AsyncComputeTaskPool::get().spawn(async move{thumbnail(path)});
            commands.spawn((ChildOf(root),Photo(photo),Mesh3d(meshes.add(Rectangle::new(0.32,0.282))),
                Transform::from_xyz(0.,0.175,0.015)));
        } else {
            let (name,scale,turn)=match kind {
                Kind::File(_)=>("book_encyclopedia_set_01",1.58,std::f32::consts::FRAC_PI_2),
                Kind::Case=>("wooden_crate_01",1.12,0.),
                Kind::Shelf=>("wooden_bookshelf_worn",1.,0.),
                Kind::Planter=>("potted_plant_04",2.57,0.),
                Kind::Barrel=>("wine_barrel_01",1.,0.),
                Kind::Site(_)=>("Lantern_01",1.84,0.),
            };
            commands.spawn((ChildOf(root),model(&server,name),Transform::from_rotation(Quat::from_rotation_y(turn)).with_scale(Vec3::splat(scale))));
            if matches!(kind,Kind::Case) {
                let hinge=commands.spawn((ChildOf(root),Lid(id.unwrap_or_default()),Transform::from_xyz(0.,0.354,-0.216),Visibility::Inherited)).id();
                let texture=server.load("surfaces/weathered_brown_planks/Diffuse.jpg");
                let wood=materials.add(StandardMaterial{base_color_texture:Some(texture),perceptual_roughness:0.83,..default()});
                commands.spawn((ChildOf(hinge),Mesh3d(meshes.add(Cuboid::new(0.934,0.049,0.458))),
                    MeshMaterial3d(wood),Transform::from_xyz(0.,0.013,0.213)));
                let brass=materials.add(StandardMaterial{base_color:Color::srgb(0.66,0.422,0.164),metallic:0.71,perceptual_roughness:0.31,..default()});
                for s in [-1.,1.] {
                    commands.spawn((ChildOf(hinge),Mesh3d(meshes.add(Cuboid::new(0.028,0.06,0.47))),
                        MeshMaterial3d(brass.clone()),Transform::from_xyz(s*0.342,0.013,0.213)));
                }
            }
        }
    }
}
pub(super) fn photos(mut commands:Commands,mut tasks:Query<(Entity,&mut Photo)>,
    mut materials:ResMut<Assets<StandardMaterial>>,mut images:ResMut<Assets<Image>>){
    for (entity,mut task) in &mut tasks {
        if let Some(image)=block_on(future::poll_once(&mut task.0)) {
            if let Some(image)=image {
                let ratio=image.width() as f32/image.height() as f32;
                let scale=if ratio>1.135 {v(1.,1.135/ratio,1.)}else{v(ratio/1.135,1.,1.)};
                let texture=images.add(Image::from_dynamic(image,true,RenderAssetUsages::default()));
                let mat=materials.add(StandardMaterial{base_color_texture:Some(texture),perceptual_roughness:0.47,..default()});
                commands.entity(entity).insert((MeshMaterial3d(mat),Transform::from_xyz(0.,0.168,0.015).with_scale(scale)));
            }
            commands.entity(entity).remove::<Photo>();
        }
    }
}
pub(super) fn pose(state:Res<Island>,time:Res<Time>,mut props:Query<(&Prop,&mut Transform,&mut Visibility)>,
    mut lids:Query<(&Lid,&mut Transform),Without<Prop>>) {
    for (prop,mut tr,mut shown) in &mut props {
        let pose=if let Some(id)=prop.0 {
            state.item(id).and_then(|o|state.pose(o))
        }else{
            state.carry.as_ref().and_then(|c|c.point.map(|p|(p,c.yaw)))
        };
        if let Some((position,yaw))=pose {
            *shown=Visibility::Inherited;
            tr.translation=position;
            tr.rotation=Quat::from_rotation_y(yaw);
        } else {*shown=Visibility::Hidden;}
    }
    for (lid,mut tr) in &mut lids {
        let open=state.open==Some(lid.0)||state.carry.as_ref().is_some_and(|c|c.target==Some(lid.0));
        tr.rotation=tr.rotation.slerp(Quat::from_rotation_x(if open{-1.97}else{0.}),(time.delta_secs()*11.).min(1.));
    }
}
