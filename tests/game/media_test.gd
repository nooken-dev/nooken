extends "res://qa/ui_test.gd"
func exercise():
    await boot()
    prepare_pockets(["gift_tape","gift_record","gift_snap"])
    var controller=game.modules.media
    game.equip("gift_tape")
    game.use("telly")
    check(game.mode=="cinema" and db.objects.gift_tape.holder=="telly","Insert a held tape into the TV")
    var limit=Time.get_ticks_msec()+6500
    while controller.frame_count<5 and Time.get_ticks_msec()<limit:await process_frame
    await capture("cinema")
    check(controller.player.get("state")=="ready","Decoded the bundled H.264 movie")
    check(controller.frame_count>=5 and controller.frame.get_width()==1920,"Cinema view at 1080p")
    var scr=game.stage.nodes.telly.get_node("Screen")
    check(scr.material_override.get_shader_parameter("artwork")==controller.frame,"TV displays the same live frame")
    await keyboard(KEY_SPACE)
    await create_timer(.23).timeout
    check(controller.player.get("paused",false),"Pause by keyboard")
    controller.seek(5.45)
    await create_timer(.33).timeout
    check(abs(controller.player.get("position",0.)-5.45)<.15,"Accurate absolute seek")
    await keyboard(KEY_SPACE)
    await keyboard(KEY_P)
    await create_timer(.5).timeout
    var picture: Window = controller.pip_window
    var embedded := DisplayServer.get_name()=="Wayland" and root.gui_embed_subwindows
    check(controller.pip_visible and picture and picture.is_visible_in_tree() and picture.always_on_top and
        picture.is_embedded()==embedded and (embedded or picture.get_window_id()!=root.get_window_id()),
        "Movie floats above the game with the display driver's window placement")
    var initial=controller.player.get("position",0.)
    var start=controller.frame_count
    game.open("bag")
    await create_timer(.74).timeout
    check(controller.frame_count-start>12 and controller.player.get("position",0.)-initial>.4,"Decoding continues while using other apps")
    await RenderingServer.frame_post_draw
    controller.pip_window.get_texture().get_image().save_png(OUT+"floating.png")
    controller._close_pip()
    game.close_all()
    game.stage.zoom=5.14
    game.stage.pitch=16.
    game.stage.orbit=.35
    game.stage.arrive("bay",Vector2(-3.18,6.78),PI,false)
    await capture("tv_playing")
    game.stage.home()
    controller._eject()
    check(db.objects.gift_tape.holder=="bag" and not controller.device,"Eject tape and stop player")
    game.equip("gift_record")
    game.use("wireless")
    await capture("record")
    check(controller.player.get("duration",0.)>77. and game.mode=="media","Stereo recognizes original record")
    controller._eject()
    game.equip("gift_snap")
    game.use("daylight")
    await capture("photograph")
    check(db.objects.gift_picture.holder=="bag" and db.objects.gift_snap.holder=="daylight","Old framed photo returned intact")
    controller._zoom(1.5)
    check(controller.photo_zoom==1.5,"Zoom into full photo")
    game.close_all()
    await done()

