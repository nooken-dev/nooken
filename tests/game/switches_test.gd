extends "res://qa/ui_test.gd"
## Simulate in-game controls and verify independent desk keypad sounds on a disposable island.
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
    var patch={}
    for i in 6:
        patch["bay:%d:9"%[i+9]]={"kind":"path","style":i}
    patch["bay:14:6"]={"kind":"path","style":0}
    patch["bay:10:10"]={"kind":"water","style":1}
    patch["bay:11:10"]={"kind":"water","style":4}
    patch["bay:12:10"]={"kind":"water","style":3}
    patch["bay:14:11"]={"kind":"floor","style":3}
    patch["bay:11:11"]={"kind":"floor","style":1}
    check(not db.change({"tiles":patch},true),"Paint surface test strip")
    hear(Vector2(9.5,9.5),"dirt")
    hear(Vector2(9.04,9.03),"grass")
    hear(Vector2(10.5,9.5),"stone")
    hear(Vector2(13.5,9.5),"wood")
    hear(Vector2(10.5,10.5),"water")
    hear(Vector2(11.5,10.5),"wood")
    hear(Vector2(12.5,10.5),"stone")
    hear(Vector2(14.5,11.5),"stone")
    hear(Vector2(11.5,11.5),"wood")
    hear(Vector2(.2,24.),"wood")
    hear(Vector2(db.objects.shore_rug.x,db.objects.shore_rug.z),"rug")
    stage.weather.set_weather("Rain")
    hear(Vector2(9.5,9.5),"wet")
    hear(Vector2(13.5,9.5),"wet")
    hear(Vector2(10.5,10.5),"water")
    stage.weather.set_weather("Snow")
    hear(Vector2(9.5,9.5),"snow")
    hear(Vector2(10.5,10.5),"water")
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
    check(sound._takes.size()==15,"Complete set of touch sounds")
    for group in sound._takes:
        var prior
        for i in 9:
            var clip=sound._take(group)
            check(clip!=null and clip!=prior and clip.get_length()>.03,"Fresh take on "+group)
            prior=clip
    var project:String=db.active
    check(not sound.typing_enabled(project),"Typing is private and silent to start")
    await keyboard(KEY_ESCAPE)
    await create_timer(.35).timeout
    await press("SettingsAudio")
    await press("OpenSoundDetail")
    check(game.mode=="sound_detail","Discover key sounds via Settings")
    await create_timer(.35).timeout
    await press("SwitchMaple")
    await create_timer(.61).timeout
    check(sound.typing_enabled(project) and not sound.typing_enabled("paper"),"Only the selected project is audible")
    check(db.prefs("settings").get("typing_switches",{}).get(project)=="maple","Saved the switch")
    await bounds("typing_switches")
    var previous:int=sound._cursor
    sound.keystroke("paper")
    check(previous==sound._cursor,"Quiet corner stays quiet")
    sound.keystroke(project)
    var pressed=sound._voices[previous]
    check(previous!=sound._cursor and pressed.stream.resource_path.contains("touch/maple"),"Cap matches its sound")
    sound.set_playback("file",true)
    previous=sound._cursor
    await create_timer(.12).timeout
    sound.keystroke(project)
    check(previous==sound._cursor,"Writing during movies is quiet")
    sound.set_playback("file",false)
    for key in ["key_level","footsteps"]:
        var bar=ctrl(key)
        bar.value=0.
        check(sound.get(key)==0.,"Independent mute · "+key)
        bar.value=39.
        check(is_equal_approx(sound.get(key),.39),"Set · "+key)
    await press("StepGrass")
    await press("DoneSound")
    await create_timer(.3).timeout
    check(is_equal_approx(db.prefs("settings").get("footsteps",-1.),.39),"Save the mix after leaving")
    game.close_all()
    game.use("shore_keys")
    await bounds("keyboard_setup")
    await press("MixKeyboard")
    await create_timer(.42).timeout
    check(ctrl("SwitchMaple").active,"A linked keyboard recalls the switch")
    await press("SwitchOff")
    check(not sound.typing_enabled(project) and not db.prefs("settings").typing_switches.has(project),"Turn it off again")
    game.close_all()
    await create_timer(.80).timeout
    check(not sound.media_ducked,"Playback hold has ended")
    game.use("@otter")
    check(game.mode=="codex" and sound._greet_gap>0.,"Quiet hello opens Codex with no turn")
    check(not game.service.turn_id(project),"An otter greeting never sends a prompt")
    await done()

