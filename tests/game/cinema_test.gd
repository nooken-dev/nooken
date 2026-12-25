extends "res://qa/ui_test.gd"
## Exercise a framed display as scenery, a photo holder and a real tape deck.
const Props=preload("res://world/props.gd")
var stage
var cinema
var item:String
var suffix:=""
var previous=OUT+"cinema-dir.txt"

func pause(t:=.24):
    await create_timer(t).timeout
    await RenderingServer.frame_post_draw

func screen():
    return stage.nodes[item].get_node("Screen")

func image():
    if not screen().material_override:return null
    return screen().material_override.get_shader_parameter("artwork")

func wait_for_movie():
    var deadline=Time.get_ticks_msec()+8000
    while Time.get_ticks_msec()<deadline and cinema.frame_count<5:await process_frame
    return cinema.frame_count>=5 and cinema.player.get("state")=="ready" and cinema.frame!=null

func exercise():
    var restore="--restore" in OS.get_cmdline_user_args()
    var remembered=FileAccess.get_file_as_string(previous).split("\n") if restore else []
    await boot(remembered[0] if restore else "")
    if not restore:prepare_pockets(["gift_snap","gift_tape"])
    stage=game.stage
    cinema=game.modules.media
    suffix="_small" if root.size.x<1200 else ""
    if restore:
        item=remembered[1]
        check(db.objects.has(item) and db.objects.gift_snap.holder==item and db.objects.gift_tape.holder=="bag","Reload the frame with the correct photo and tape location")
        check(stage.nodes.has(item) and image()==Props.image(db.image_path(db.objects.gift_snap,false)),"Photo still shown after launch")
        check(not cinema.device and not cinema.pip_visible,"No automatic video playback on launch")
        await done()
        return
    var b=game.builder
    stage.arrive("printshop",Vector2(4.16,-2.75),PI)
    game.open("build")
    await pause(.42)
    await click(game.build_ui.buttons.Media)
    await pause()
    check(game.build_ui.buttons.has("wall_cinema"),"Wall cinema available in Media")
    if not game.build_ui.buttons.has("wall_cinema"):
        await done()
        return
    await click(game.build_ui.buttons.wall_cinema)
    await pause()
    check(b.kind=="wall_cinema" and game.ui.Art.icon("wall_cinema",2)!=null,"Choose the gallery display")
    stage.plan_center=Vector2(5.,-5.05)
    stage.plan_zoom=8.83
    stage.plan_pitch=29.
    stage.snap_view()
    await pause()
    var at:Vector2=stage.camera.unproject_position(Vector3(5.,1.63,-5.949))
    var window:Vector2=stage.camera.unproject_position(Vector3(3.,1.63,-5.949))
    b.motion(window)
    check(not b.reason.is_empty(),"Cannot hang a display over the window")
    await click(game.build_ui.buttons.swatch_2)
    await pause()
    b.motion(at)
    check(stage.pick(at)=="chalk" and not b.reason.is_empty(),"A tall shelf blocks mounting on an obscured wall")
    stage.plan_pitch=51.
    stage.snap_view()
    at=stage.camera.unproject_position(Vector3(5.,1.63,-5.949))
    b.motion(at)
    item=b.seed
    check(not b.reason,"Fit a solid section of the room "+b.reason)
    await hit(at)
    await pause()
    check(db.objects.has(item),"Place a wall cinema with a real pointer click")
    if not db.objects.has(item):
        await done()
        return
    check(db.objects[item].style==2 and not image(),"Idle screen has built-in artwork")
    b.motion(at)
    check(not b.reason.is_empty(),"Reject a second display in the same spot")
    await keyboard(KEY_Z,true)
    check(not db.objects.has(item),"Undo the new cinema")
    await keyboard(KEY_Y,true)
    check(db.objects.has(item),"Restore it")
    game.close_all()
    stage.zoom=6.48
    stage.pitch=18.
    stage.orbit=.07
    stage.snap_view()
    await pause()
    var aim=stage.camera.unproject_position(stage.boxes[item].center)
    check(stage.pick(aim)=="chalk","A tall shelf in front of the cinema intercepts a pointer click")
    var storage=db.objects.chalk.duplicate()
    storage.merge({"x":7.47,"z":-3.24,"yaw":-PI/2.},true)
    var exposed=db.change({"put":[storage]},true)
    check(not exposed,"Move the tall shelf sideways to uncover the screen "+exposed)
    await capture("cinema_empty"+suffix)
    check(stage.pick(aim)==item,"Click targets the mounted screen instead of the wall")
    game.equip("gift_snap")
    await hit(aim)
    await wait_for_walk()
    await pause()
    check(game.mode=="photo" and db.objects.gift_snap.holder==item,"Framing a photograph opens the original")
    game.close_all()
    var still=Props.image(db.image_path(db.objects.gift_snap,false))
    check(still!=null and image()==still,"The prop shows the actual chosen image")
    await capture("cinema_still"+suffix)
    game.equip("gift_tape")
    game.use(item)
    check(game.mode=="cinema" and db.objects.gift_tape.holder==item and db.objects.gift_snap.holder=="bag","Swap photo for a tape with no loss")
    check(await wait_for_movie(),"Decode H.264 from the inserted tape")
    check(image()!=null and image()==cinema.frame,"Same decoded image in world and player")
    check(not cinema.deck.available("gift_snap") and not cinema.deck.available("gift_record"),"Neither stills nor records enter the movie queue")
    if cinema.device:
        await keyboard(KEY_P)
        await pause(.5)
        check(cinema.pip_visible and not game.mode,"Send a wall-mounted movie to PiP")
        var start:int=cinema.frame_count
        await capture("cinema_motion"+suffix)
        check(cinema.frame_count>start and image()==cinema.frame,"PiP and wall receive frames together")
        check(not db.transfer("gift_snap",item,true),"Return the photo while a movie plays")
        await pause()
        check(not cinema.device and not cinema.pip_visible and image()==still,"Stop both movie views and restore the photograph")
        check(db.objects.gift_tape.holder=="bag","Tape returns to pockets")
    # A freestanding wall panel has two independent facing surfaces.
    stage.arrive("bay",Vector2(14.,9.4),0.)
    var wall=db.create("wall","pier_panel",Vector2(14,6))
    var side=db.create("wall_cinema","pier_screen")
    side.merge({"on":wall.id,"z":.131,"y":1.02},true)
    var rear=side.duplicate()
    rear.merge({"id":"rear_screen","z":-.131,"yaw":PI},true)
    var issue=db.change({"put":[wall,side,rear]},true)
    check(not issue,"Two displays can use opposite sides of a panel "+issue)
    if not issue:
        var stop=db.native.walk("bay",Vector2(14,9),Vector2(0,-12),stage.RADIUS)
        check(stop.y>6.53 and stop.y<6.57,"Walk collision includes the cinema frame")
        var shifted=db.objects.pier_panel.duplicate()
        shifted.x+=1.
        check(not db.change({"put":[shifted]},true) and stage.nodes.pier_screen.position.x==15.,"Wall movement carries the real display")
        check(not db.undo() and stage.nodes.pier_screen.position.x==14.,"Undo restores the assembly")
    stage.arrive("printshop",Vector2(4.16,-2.75),PI)
    check(image()==still,"Changing rooms restores the framed photo")
    var file=FileAccess.open(previous,FileAccess.WRITE)
    file.store_string(db.root+"\n"+item)
    file.close()
    await done()
