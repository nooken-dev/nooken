extends SceneTree
var db
var stage
var sound
var builder
var issues:=0
var checks:=0
var OUT := ProjectSettings.globalize_path("res://../target/godot").simplify_path()+"/"
func _initialize():call_deferred("start")
func toast(words:String,_glyph:String):print("Hint ",words)
func cue(_what:String):pass
func close_all():pass
func ok(condition:bool,message:String):
    checks+=1
    if not condition:
        issues+=1
        printerr("FAIL ",message)
    else:print("PASS ",message)
func capture(label:String):
    for i in 18:
        stage.tick(.016,Vector2.ZERO,false)
        await process_frame
    await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_png(OUT+label+".png")
func start():
    sound=self
    db=preload("res://runtime/state.gd").new()
    var dir=OUT.path_join("play-%d"%Time.get_ticks_usec()+str(randi()))
    var result=db.setup(dir)
    if result:
        printerr(result)
        quit(1)
        return
    stage=preload("res://world/stage.gd").new()
    root.add_child(stage)
    stage.setup(db)
    builder=preload("res://runtime/build.gd").new()
    root.add_child(builder)
    builder.setup(self)
    stage.arrive("bay",Vector2(13,8),0.)
    builder.enter()
    builder.choose("room")
    var patch:Dictionary=builder.placement(Vector2(14,5.8))
    ok(patch.put.size()==12 and patch.tiles.size()==16,"4 x 4 m prefab")
    var door=""
    for piece in patch.put:
        if piece.kind=="door":
            door=piece.id
            print("Door at ",piece.x,", ",piece.z)
    ok("Step out" in db.change(patch,false,true),"Reject wall through the avatar")
    stage.arrive("bay",Vector2(15,9.8),PI)
    var collision:String=db.change(patch,false,true)
    ok(not collision,"Validate aligned roof, corners and 16 tiles together. "+collision)
    if collision:
        quit(1)
        return
    ok(builder.commit(patch),"Place room")
    builder.history(true)
    ok(not db.objects.has(door) and not db.tiles.has("bay:14:6"),"Undo entire room")
    builder.history(false)
    ok(db.objects.has(door) and db.tiles.has("bay:14:6"),"Redo entire room")
    builder.leave()
    stage.arrive("bay",Vector2(15,9.8),PI)
    await capture("newhouse")
    for i in 96:stage.walk(1./120.,Vector2.UP,true)
    ok(db.player.y>8.43 and db.player.y<8.47,"Character stopped at the front of the sliding door")
    ok(stage.toggle(door)=="","Slide the door open")
    var threshold=db.player
    for i in 4:stage.walk(1./60.,Vector2.UP,true)
    ok(db.player.distance_to(threshold)<.008,"Opening panels still block a running avatar")
    await create_timer(.4).timeout
    for i in 25:stage.walk(1./120.,Vector2.UP,false)
    ok(db.player.y<8.01,"Pass between open door panels")
    ok(stage.toggle(door)!="","Can't close door on the player")
    for i in 122:stage.walk(1./120.,Vector2.UP,true)
    ok(db.player.y>=4.43 and db.player.y<4.49,"No run-through at the far wall")
    ok(stage.toggle(door)=="","Close the door from inside")
    for i in 180:stage.walk(1./120.,Vector2.DOWN,true)
    ok(db.player.y<7.57 and db.player.y>7.52,"Closed door blocks exit too")
    stage.velocity=Vector2.ZERO
    await capture("cutaway")
    ok(stage.nearby()==door,"Closed cutaway door can still be opened from inside")
    var all_faint=true
    for o in patch.put:
        if o.kind=="roof":
            var fade:float=stage.hidden.get(o.id,0.)
            if not stage.nodes[o.id].visible or fade<.75 or fade>.95:all_faint=false
    ok(all_faint,"Connected roof tiles stay faint while revealing the entire room")
    stage.arrive("cottage",Vector2(0,3.95),PI)
    await capture("interior")
    for i in 126:stage.walk(1./120.,Vector2.DOWN,true)
    ok(db.player.y<4.64 and stage.nearby()=="@exit","Interior exit stays usable, perimeter blocks movement")
    stage.arrive("printshop",Vector2(1.,1.),PI)
    await capture("binder")
    stage.home()
    ok(stage.nodes.has("shore_keys") and not stage.nodes.has("writing"),"Physical area unloaded and main corner restored")
    var item:Dictionary=db.objects.shore_stick
    ok(not db.transfer("shore_stick","shore") and not stage.nodes.has("shore_stick"),"Insert USB into the computer")
    ok(db.transfer("shore_stick","bag")=="" and db.inside("bag").has(db.objects.shore_stick),"Eject USB into pocket")
    builder.enter("shore_stick")
    var spot:Vector2=stage.camera.unproject_position(stage.nodes.shore_desk.transform*Vector3(.694,.86,.25))
    var original=builder.placement(Vector2.ZERO,spot)
    ok(original.put[0].on=="shore_desk" and not db.change(original,false,true),"Mouse pick resolves desktop in local coordinates")
    ok(builder.commit(original),"Re-seat USB")
    builder.leave()
    builder.enter("shore_desk")
    var moved=builder.placement(Vector2(14.,2.66))
    ok(builder.commit(moved),"Move the furnished desk")
    builder.leave()
    ok(stage.nodes.shore_stick.position.x>14. and stage.nodes.shore.position.x>13.,"PC and mounted drive followed desk")
    ok(db.undo()=="","Undo furniture transfer")
    stage.home()
    await capture("bay")
    ok(db.transfer("pocket_usb","trunk")=="","Store USB in travel chest")
    stage.open_case("trunk")
    await create_timer(.4).timeout
    ok(stage.nodes.trunk.get_node("Lid").rotation.x< -1.3,"Case lid opens")
    print("Checks ",checks,", issues ",issues)
    sound=null
    quit(0 if issues==0 else 1)

