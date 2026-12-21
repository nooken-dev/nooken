extends SceneTree
## A short souvenir filmed in-engine, entirely from local original assets.
var OUT := ProjectSettings.globalize_path("res://../target/godot/film").simplify_path()+"/"
func _initialize():call_deferred("shoot")
func shoot():
    DirAccess.make_dir_recursive_absolute(OUT)
    var db=preload("res://runtime/state.gd").new()
    var err=db.setup(OUT+"test")
    if err:
        printerr(err)
        quit(1)
        return
    var stage=preload("res://world/stage.gd").new()
    root.add_child(stage)
    stage.setup(db)
    stage.light.lens.dof_blur_far_enabled=false
    stage.player.visible=false
    stage.table.visible=false
    stage.ground.visible=false
    for v in stage.visitors.values():v.actor.visible=false
    stage.camera.fov=38.
    stage.camera.position=Vector3(-1.6,3.,-13.)
    stage.camera.look_at(Vector3(2.1,1.7,-30.3))
    for i in 12:await process_frame
    for i in 480:
        var t=i/120.
        var p=fmod(t,1.)
        var camera=stage.camera
        if t<1.0:
            camera.position=Vector3(-2.4+3.6*p,3.65+p,-13.6-3.1*p)
            camera.look_at(Vector3(2.1,2.36,-30.3))
        elif t<2.:
            camera.position=Vector3(3.3-2.44*p,2.6-p,14.6+2.6*p)
            camera.look_at(Vector3(0.,.2,25.2))
        elif t<3.:
            if i==240:
                stage.table.visible=true
                stage.ground.visible=true
                stage.player.visible=true
                for v in stage.visitors.values():v.actor.visible=true
            camera.position=Vector3(2.1-2.5*p,2.7+.42*p,11.3+p)
            camera.look_at(Vector3(.03,1.23,4.5))
            for v in stage.visitors.values():v.actor.pose(0.,"wave",1./30.)
            stage.player.pose(0.,"wave",1./30.)
        else:
            if i==360:stage.lighting(.88)
            camera.position=Vector3(4.1-2.2*p,5.74+p,9.81+1.8*p)
            camera.look_at(Vector3(-2.1,1.75,1.1))
            for v in stage.visitors.values():v.actor.pose(0.,"",1./30.)
            stage.player.pose(0.,"",1./30.)
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_jpg(OUT+"%04d.jpg"%i,.954)
        await process_frame
    quit()

