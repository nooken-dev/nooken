extends "res://qa/ui_test.gd"
## Verify terrain sounds and the Footsteps settings on a disposable island.
var sound
var stage
func ctrl(id:String):
    return game.ui.overlay.find_child(id,true,false)

func press(id:String):
    var button=ctrl(id)
    check(button!=null and button.is_visible_in_tree(),"Available · "+id)
    if button:await click(button)

func bounds(tag:String):
    await capture(tag)
    var area=Rect2(Vector2.ZERO,game.ui.screen.size).grow(1.)
    for control in game.ui.overlay.find_children("*","Control",true,false):
        if control.is_visible_in_tree() and (control is Label or control is Button or control is Slider):
            check(area.encloses(control.get_global_rect()),tag+" fits "+str(control.name))

func hear(pos:Vector2,want:String):
    var got=stage.underfoot.sample(stage,pos)
    check(got==want,"At %s expect %s and hear %s"%[pos,want,got])

func terrain():
    # Paint inside the east lawn. A starter hydrangea reaches into row 10.
    var patch={}
    for i in 6:
        patch["bay:%d:7"%[i+9]]={"kind":"path","style":i}
    patch["bay:14:6"]={"kind":"path","style":0}
    patch["bay:10:8"]={"kind":"water","style":1}
    patch["bay:11:8"]={"kind":"water","style":4}
    patch["bay:12:8"]={"kind":"water","style":3}
    patch["bay:14:9"]={"kind":"floor","style":3}
    patch["bay:11:9"]={"kind":"floor","style":1}
    var error: String = db.change({"tiles":patch},true)
    check(error.is_empty(),"Paint surface test strip " + error)
    hear(Vector2(9.5,7.5),"dirt")
    hear(Vector2(9.04,7.03),"grass")
    hear(Vector2(10.5,7.5),"stone")
    hear(Vector2(13.5,7.5),"wood")
    hear(Vector2(10.5,8.5),"water")
    hear(Vector2(11.5,8.5),"wood")
    hear(Vector2(12.5,8.5),"stone")
    hear(Vector2(14.5,9.5),"stone")
    hear(Vector2(11.5,9.5),"wood")
    hear(Vector2(.2,24.),"wood")
    hear(Vector2(db.objects.shore_rug.x,db.objects.shore_rug.z),"rug")
    stage.weather.set_weather("Rain")
    hear(Vector2(9.5,7.5),"wet")
    hear(Vector2(13.5,7.5),"wet")
    hear(Vector2(10.5,8.5),"water")
    stage.weather.set_weather("Snow")
    hear(Vector2(9.5,7.5),"snow")
    hear(Vector2(10.5,8.5),"water")
    var roof=db.create("roof","quiet_roof",Vector2(14.,6.))
    var problem:String=db.change({"put":[roof]},true)
    check(not problem,"Roof over the path "+problem)
    hear(Vector2(14.25,6.25),"dirt")
    stage.arrive("cottage",Vector2(.2,2.4),0.)
    hear(db.player,"wood")
    stage.arrive("bay",Vector2(.2,7.),0.)
    stage.weather.set_weather("Clear")

func exercise():
    await boot()
    sound=game.sound
    stage=game.stage
    terrain()
    check(sound._takes.size()==11,"Complete set of footstep and greeting sounds")
    for group in sound._takes:
        var prior
        for i in 9:
            var clip=sound._take(group)
            check(clip!=null and clip!=prior and clip.get_length()>.03,"Fresh take on "+group)
            prior=clip
    await keyboard(KEY_ESCAPE)
    await create_timer(.35).timeout
    await press("SettingsAudio")
    check(game.mode=="settings" and game.args.category=="audio" and ctrl("footsteps") and ctrl("Mute_footsteps"),
        "Find Footsteps in the main Audio mixer")
    await create_timer(.35).timeout
    await bounds("footsteps")
    var steps := ctrl("footsteps") as HSlider
    var effects := ctrl("effects") as HSlider
    var prior_effects := effects.value
    steps.value=0.
    var previous:int=sound._cursor
    sound.step("grass")
    check(sound.footsteps==0. and previous==sound._cursor,"Footsteps can be muted independently")
    steps.value=39.
    check(is_equal_approx(sound.footsteps,.39),"Adjust the Footsteps level")
    effects.value=0.
    sound.step("grass")
    check(previous==sound._cursor,"Sound effects also controls Footsteps")
    effects.value=prior_effects
    await press("StepGrass")
    check(previous!=sound._cursor,"Play the grass sample")
    await press("CloseOptions")
    await create_timer(.3).timeout
    check(is_equal_approx(db.prefs("settings").get("footsteps",-1.),.39),"Save the mix after leaving")
    game.close_all()
    sound.set_playback(true)
    check(sound.media_ducked,"Playback lowers ambient sounds")
    sound.set_playback(false)
    await create_timer(sound._recording_hold+.20).timeout
    check(not sound.media_ducked,"Playback hold has ended")
    previous=sound._cursor
    sound.greet("otter")
    check(sound._cursor!=previous and sound._greet_gap>0.,"Play the otter greeting after playback ends")
    await done()

