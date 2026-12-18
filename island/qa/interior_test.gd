extends "res://qa/ui_test.gd"
var stage
var b

func exercise():
    await boot()
    prepare_pockets(["gift_letter"])
    stage=game.stage
    b=game.builder
    var trapped=Vector2(2.25,4.03)
    check(not db.native.can_stand("bay",trapped,stage.RADIUS),"Desk and chair do not count as free space")
    stage.arrive("bay",trapped,.0)
    check(db.player.distance_to(trapped)>.25 and db.native.can_stand("bay",db.player,stage.RADIUS),"Arrive only on clear ground")
    check(not db.change({"put":[db.at_slot(db.objects.gift_snap,"bag")]}),"Files can move at the desk")
    game.use("shore_seat")
    game.use("shore_seat")
    check(not stage.sit and db.native.can_stand("bay",db.player,stage.RADIUS),"Stand beside the selected chair")
    stage.arrive("printshop",Vector2(3.98,-3.39),PI)
    stage.zoom=6.7
    stage.pitch=17.
    stage.snap_view()
    await capture("study")
    check(stage.nodes.has("write_calendar") and stage.nodes.has("store_light"),"Current calendar and wall lighting")
    game.use("store_light")
    check(not stage.nodes.store_light.get_node("Light").visible,"Wall sconce switched off")
    game.use("store_light")
    check(stage.nodes.store_light.get_node("Light").visible,"Wall sconce switched on")
    game.equip("gift_letter")
    game.use("writing_desk")
    check(db.objects.gift_letter.holder=="writing_desk","Put a document in the actual desk drawer")
    game.use("writing_desk")
    check(game.mode=="storage" and stage.lid=="writing_desk","Open a drawer")
    await create_timer(.42).timeout
    check(stage.nodes.writing_desk.get_instance_shader_parameter("drawer")>.97,"Drawer reached open position")
    game.close_all()
    await create_timer(.45).timeout
    check(stage.nodes.writing_desk.get_instance_shader_parameter("drawer")<.01,"Close the drawer")
    var desk=db.objects.writing_desk.duplicate(true)
    desk.z+=.21
    var blocked:String=db.change({"put":[desk]},false,true)
    check(not blocked.is_empty(),"Prevent desk from covering the chair · "+blocked)
    desk.z-=.42
    desk.x-=.84
    var reason:String=db.change({"put":[desk]},true)
    check(not reason and db.inside("writing_desk")[0].id=="gift_letter" and db.mounted("writing_desk").size()==5 and db.objects.writing_pad.on=="writing_desk","Move a desk with everything in it and on it · "+reason)
    check(not db.undo(),"Undo occupied furniture move")
    stage.arrive("printshop",Vector2(5.9,-2.87),PI)
    game.open("build",{"kind":"wall_clock"})
    stage.plan_center=Vector2(5.,-5.05)
    stage.plan_zoom=8.9
    stage.plan_pitch=29.
    stage.snap_view()
    await create_timer(.18).timeout
    var eye=stage.plan_center
    var shade=b.tint
    await click(game.build_ui.buttons.Islands)
    check(game.mode=="islands","A map tap never places wall decorations behind it")
    await keyboard(KEY_ESCAPE)
    check(game.mode=="build" and b.kind=="wall_clock" and b.tint==shade and stage.plan_center.is_equal_approx(eye) and is_equal_approx(stage.plan_zoom,8.9),"Return from the map to the same tool and camera")
    stage.snap_view()
    await create_timer(.24).timeout
    var at:Vector2=stage.camera.unproject_position(Vector3(5.,1.94,-5.949))
    var pos=stage.camera.unproject_position(Vector3(3.04,1.63,-5.949))
    b.motion(pos)
    check(not b.reason.is_empty(),"Perimeter windows stay unobstructed")
    b.motion(at)
    var id=b.seed
    check(b.reason.is_empty(),"Fit the back wall · "+b.reason)
    await hit(at)
    if not db.objects.has(id):
        print("Wall pointer at ",at," view ",game.get_viewport().get_visible_rect()," control ",game.get_viewport().gui_get_hovered_control()," issue ",b.reason," active ",b.kind)
        await capture("wall_pointer")
    check(db.objects.has(id) and not db.objects[id].on and absf(db.objects[id].z+5.949)<.005,"Place directly on the room's back wall")
    if db.objects.has(id):
        b.motion(at)
        check(not b.reason.is_empty(),"Prevent overlapping clocks")
        await keyboard(KEY_Z,true)
        check(not db.objects.has(id),"Undo back-wall placement")
    b.choose("wall_light")
    stage.orbit=-PI*.5
    stage.plan_center=Vector2(5.,-3.2)
    stage.snap_view()
    at=stage.camera.unproject_position(Vector3(7.949,1.7,-3.12))
    b.motion(at)
    check(not b.reason and absf(b.patch.put[0].x-7.949)<.01,"Hang on east wall from inside · "+b.reason)
    if not b.reason:
        id=b.seed
        b.down(at)
        check(db.objects.has(id),"Place east light")
        if db.objects.has(id):
            stage.orbit=PI*.5
            stage.snap_view()
            check(not stage.nodes[id].visible,"Cutaway hides wall accessories with their wall")
    game.close_all()
    stage.arrive("bay",Vector2(13,8),0.)
    var wall=db.create("wall","testwall",Vector2(14,6))
    var high=db.create("wall_clock","high")
    high.merge({"on":"testwall","z":.131,"y":1.67},true)
    var low=db.create("wall_shelf","low")
    low.merge({"on":"testwall","z":.131,"y":.5},true)
    var opposite=low.duplicate()
    opposite.merge({"id":"other","z":-.131,"yaw":PI},true)
    check(not db.change({"put":[wall,high,low,opposite]},true),"Both faces of a panel and two heights on one face")
    var bad=db.create("wall_light","oops")
    bad.merge({"on":"testwall","z":.131,"y":.81},true)
    check(not db.change({"put":[bad]},false,true).is_empty(),"Reject overlapping a mounted shelf")
    var resolved=db.native.walk("bay",Vector2(14,9),Vector2(0,-15),stage.RADIUS)
    check(resolved.y>6.68,"Swept player stays outside projecting wall shelf")
    stage.arrive("cottage",Vector2(-.16,2.73),PI)
    await capture("cozy")
    stage.arrive("cottage",Vector2(-2.03,-.64),PI)
    stage.pitch=24.
    stage.zoom=7.5
    stage.snap_view()
    await capture("maker")
    game.use("cove_seat")
    check(stage.sit=="cove_seat","Sit in swivel chair")
    await capture("working")
    game.use("cove_seat")
    check(db.native.can_stand("cottage",db.player,stage.RADIUS),"Clear of the desk on standing")
    await done()
