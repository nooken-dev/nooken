extends "res://qa/ui_test.gd"
## Shoot an actual self-contained game session. All work takes place inside
## boot()'s clean QA island. Never visit a real account or send an agent turn.
const FPS:=60
const BASE:="res://../target/godot/tour"
var stage
var tape:=""
var point:=Vector2(1320,750)
var tip:Pointer
var start:int
var desk:=""
var snapshot:=false

# A local cursor for offline capture. The Windows cursor does not appear in
# Godot Movie Maker. Each point is also sent as an input to the live game.
class Pointer extends Control:
    var down:=false
    func _draw():
        if down:
            draw_circle(Vector2.ZERO,24,Color("ffe9b142"),true,-1.,true)
            draw_circle(Vector2.ZERO,19,Color("fff1b8cf"),false,2.,true)
        var arrow=PackedVector2Array([Vector2(0,0),Vector2(2,28),Vector2(9,21),Vector2(15,32),Vector2(20,29),Vector2(15,19),Vector2(24,18),Vector2(0,0)])
        draw_polyline(arrow,Color("123432e6"),6,true)
        draw_colored_polygon(arrow,Color("fffdf2"))
        draw_polyline(arrow,Color("21403a"),1.8,true)

func wait(sec:float):
    for n in roundi(FPS*sec):await process_frame

func mark(tag:String):
    print("SHOT ",tag," ",Engine.get_process_frames()," ",game.mode," ",db.area," ",db.player)
    if snapshot:
        await RenderingServer.frame_post_draw
        var file=ProjectSettings.globalize_path(BASE).simplify_path()+"/"+tag+".jpg"
        root.get_texture().get_image().save_jpg(file,.94)
        await process_frame

func glide(goal:Vector2,sec:=.63,arc:=0.):
    tip.visible=true
    var begin=point
    var steps=maxi(1,roundi(FPS*sec))
    for k in steps:
        var f=smoothstep(0.,1.,float(k+1)/steps)
        var p=begin.lerp(goal,f)+Vector2(0,arc*sin(f*PI))
        var e=InputEventMouseMotion.new()
        e.position=p
        e.global_position=p
        e.relative=p-point
        e.button_mask=MOUSE_BUTTON_MASK_LEFT if tip.down else 0
        point=p
        tip.position=point
        root.push_input(e,true)
        await process_frame

func press(flag:bool):
    var event=InputEventMouseButton.new()
    event.position=point
    event.global_position=point
    event.button_index=MOUSE_BUTTON_LEFT
    event.pressed=flag
    event.button_mask=MOUSE_BUTTON_MASK_LEFT if flag else 0
    tip.down=flag
    tip.queue_redraw()
    root.push_input(event,true)
    await wait(.14)

func tap(where:Vector2,sec:=.58,after:=.64):
    await glide(where,sec,-16.)
    await wait(.14)
    await press(true)
    await press(false)
    await wait(after)

func choose(control:Control,sec:=.58,after:=.64):
    await tap(control.get_global_rect().get_center(),sec,after)

func key(code:Key,after:=.6):
    tip.visible=false
    await keyboard(code)
    await wait(after)

func pan(h:float,v:float,r:float,sec:float):
    var orbit:float=stage.orbit
    var pitch:float=stage.pitch
    var dist:float=stage.zoom
    var steps=roundi(sec*FPS)
    for i in steps:
        var f=smoothstep(0.,1.,float(i+1)/steps)
        stage.orbit=lerp_angle(orbit,h,f)
        stage.pitch=lerpf(pitch,v,f)
        stage.zoom=lerpf(dist,r,f)
        await process_frame

func pixel(id:String)->Vector2:
    return stage.camera.unproject_position(stage.boxes[id].center)

func bag(id:String)->Vector2:
    return game.modules.pockets.item_buttons[id].get_global_rect().get_center()

func handoff(tile:Vector2,to:Vector2,tag:String):
    await glide(tile,.57,-38)
    await wait(.17)
    await press(true)
    await glide(to,.91,-53)
    await wait(.52)
    await mark(tag)
    await press(false)
    await wait(.69)

func make_card() -> String:
    var cards=game.modules.postcards
    var action=game.ui.overlay.find_child("MakePostcard",true,false)
    if not action:return ""
    await choose(action,.63,.57)
    if game.mode!="postcard" or not cards.caption.has_focus():return ""
    tip.visible=false
    for letter in "South Pier":
        for down in [true,false]:
            var event=InputEventKey.new()
            event.keycode=letter.to_upper().unicode_at(0)
            event.unicode=letter.unicode_at(0)
            event.pressed=down
            root.push_input(event,true)
        await wait(.09 if letter!=" " else .21)
    if cards.caption.text!="South Pier":return ""
    await choose(cards.finish_buttons[1],.62,.41)
    await choose(cards.show_name,.41,.71)
    tip.visible=false
    await mark("05_press")
    await choose(cards.save_btn,.54,.52)
    tip.visible=false
    var tick:=Time.get_ticks_msec()
    while cards.saving and Time.get_ticks_msec()-tick<9000:
        await process_frame
    var id:String=cards.latest
    print("Pressed in ",Time.get_ticks_msec()-tick," ms   ",game.mode,"   ",id)
    if game.mode!="photo" or not db.objects.has(id) or db.objects[id].postcard.corner!="paper":return ""
    await wait(.39)
    await mark("05_pier")
    await wait(.83)
    return id

func exercise():
    snapshot="--stills" in OS.get_cmdline_user_args()
    await boot()
    game.force_input=true
    stage=game.stage
    db.settings.intro=true
    game.ui.legend.visible=false
    stage.light.set_quality(3)
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    var layer=CanvasLayer.new()
    layer.layer=114
    root.add_child(layer)
    tip=Pointer.new()
    tip.mouse_filter=Control.MOUSE_FILTER_IGNORE
    layer.add_child(tip)
    tip.visible=false
    stage.arrive("bay",Vector2(.43,13.16),PI)
    stage.pitch=17.
    stage.orbit=-.22
    stage.zoom=9.75
    stage.snap_view()
    await wait(.66)
    start=Engine.get_process_frames()
    print("IN ",start)
    await mark("01_bay")
    await wait(.42)
    check(stage.footpath.go(Vector2(-3.06,5.96)),"Walk into the village")
    await pan(.018,26.,10.48,2.38)
    await mark("02_stroll")
    await pan(.55,48.,10.72,2.19)
    await wait(.42)
    check(db.player.distance_to(Vector2(-3.06,5.96))<.27,"Reach the photo table")
    if failures:await done();return
    await key(KEY_I,.72)
    await mark("03_pockets")
    await handoff(bag("gift_snap"),pixel("daylight"),"04_move")
    check(db.objects.gift_snap.holder=="daylight" and db.objects.gift_picture.holder=="bag","Swap two real prints")
    if failures:await done();return
    await keyboard(KEY_2,true)
    await wait(.74)
    check(db.active=="paper","Switch to Field Notes")
    await tap(pixel("daylight"),.18,.75)
    check(game.mode=="photo","Look at the pier")
    await mark("05_photo")
    await wait(.47)
    var print_id:=await make_card()
    check(not print_id.is_empty(),"Print a postcard for the selected corner")
    if failures:await done();return
    game.close_all()
    await wait(.35)
    await pan(-.095,26.,10.55,1.7)
    await key(KEY_M,.65)
    var projects=game.modules.studio
    await wait(.68)
    await mark("06_work")
    await choose(projects.house_btn,.63,.98)
    var builder=game.builder
    check(game.mode=="build" and builder.kind=="project_home","Furnished home tool")
    if failures:await done();return
    var first=builder.seed
    var panel=game.build_ui
    await mark("07_plot")
    await choose(panel.buttons.NextPlan,.54,.56)
    await choose(panel.buttons.NextPlan,.06,.62)
    await choose(panel.buttons.swatch_4,.46,.68)
    await mark("08_furnish")
    await choose(panel.buttons.PlaceHome,.47,.76)
    check(db.objects.has(first+"_display"),"Build the Field Notes media room")
    if failures:await done();return
    tip.visible=false
    await mark("09_built")
    await key(KEY_B,.39)
    var entrance=Vector2(db.objects[first].x,db.objects[first].z+3.05)
    check(stage.footpath.go(entrance),"Take the path to the newly built studio")
    await pan(1.04,47.,12.09,2.05)
    await mark("09_walk")
    await pan(.06,16.,9.64,2.42)
    await wait(.68)
    check(db.player.distance_to(entrance)<.24,"Reach the new door")
    if failures:await done();return
    await mark("10_outside")
    await key(KEY_E,.15)
    await wait(1.48)
    check(db.area==first,"Enter the furnished room")
    if failures:await done();return
    var shelf=first+"_display"
    var aisle=Vector2(-1.93,.147)
    check(stage.footpath.go(aisle),"Walk around the table")
    await pan(1.98,25.,7.71,2.16)
    await wait(.36)
    check(db.player.distance_to(aisle)<.21,"Reached the display aisle")
    await mark("11_inside")
    var rack=game.modules.display
    var base:Transform3D=db.world_transform(db.objects[shelf])
    var aim=stage.camera.unproject_position(base*Vector3(-.43,1.23,0.))
    check(stage.pick(aim)==shelf,"The display is within reach")
    if failures:await done();return
    await tap(aim,.59,.68)
    check(game.mode=="display","Look at our rack")
    if failures:await done();return
    await mark("12_display")
    var frame=rack.view.global_position+rack.view.project(Vector3(-.41,2.14,0))
    check(rack.controls.has(print_id),"Take the new print from Pockets")
    if failures:await done();return
    await handoff(rack.controls[print_id].get_global_rect().get_center(),frame,"13_frame")
    check(db.objects[print_id].holder==shelf+"_photo","Frame the project postcard")
    var ledge=rack.view.global_position+rack.view.project(Vector3(-.38,1.27,0.))
    await handoff(rack.controls.gift_tape.get_global_rect().get_center(),ledge,"14_tape")
    check(db.objects.gift_tape.on==shelf,"Put the tape on the middle shelf")
    if failures:await done();return
    tip.visible=false
    await mark("15_case")
    await wait(.68)
    game.close_all()
    await wait(.59)
    await key(KEY_TAB,.89)
    var button=game.ui.overlay.find_child("PhoneRadio",true,false)
    await mark("16_phone")
    await choose(button,.73,.88)
    var radio=game.modules.tuner
    check(game.mode=="tuner","Open Cove Radio from the phone")
    if failures:await done();return
    await choose(radio.stations.jazz,.62,1.87)
    tip.visible=false
    await mark("17_blue")
    await wait(1.29)
    game.close_all()
    await pan(.37,27.,8.8,1.51)
    await mark("18_inside")
    check(stage.footpath.go(Vector2(0.,3.84)),"Walk back to the door")
    await pan(-.085,42.,8.99,1.94)
    await wait(.25)
    await key(KEY_E,.15)
    await wait(1.1)
    await pan(-.45,19.,9.93,2.1)
    check(db.area=="bay","Return outside with the station playing")
    await mark("19_return")
    await wait(.49)
    print("OUT ",Engine.get_process_frames())
    await done()

