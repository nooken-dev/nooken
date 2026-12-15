extends "res://qa/ui_test.gd"
var stage
var weather
var prefs

func choose(option:String):
    if game.mode!="settings":
        game.open("settings")
        await create_timer(.3).timeout
    var n=int(prefs.WEATHER.find(option))
    var button=game.ui.overlay.find_child("weather"+str(n),true,false)
    check(is_instance_valid(button),"Weather setting · "+option)
    if is_instance_valid(button):
        await click(button)
        check(weather.mode==option and db.prefs("settings").weather==option,"Apply and save "+option)
    game.close_all()
    await create_timer(.45).timeout

func exercise():
    await boot()
    stage=game.stage
    weather=stage.weather
    prefs=game.modules.options
    check(weather.mode=="Clear" and not weather._active,"No weather cost by default")
    await choose("Rain")
    await capture("rain")
    check(weather._active and weather._ripples.visible and weather._drops.visible,"Rain and splashes on island")
    check(weather.is_sheltered(Vector2(-4.14,.32)),"Cottage is dry")
    var roof=db.create("roof","cover",Vector2(14.,6.))
    check(not db.change({"put":[roof]},true) and weather.is_sheltered(Vector2(14.,6.)),"New tile covers the area below")
    check(not db.undo() and not weather.is_sheltered(Vector2(14.,6.)),"Undo roof restores rain")
    var energy=stage.light.daylight.light_energy
    for i in 8:stage.lighting(0.)
    check(absf(stage.light.daylight.light_energy-energy)<.0001,"No cumulative weather tint")
    stage.arrive("cottage",Vector2(-1.,2.),PI)
    await create_timer(.44).timeout
    check(not weather._active and not weather._drops.visible and not weather._audio.playing,"No rain or precipitation loop indoors")
    stage.arrive("bay",Vector2(.1,7.3),0.)
    await create_timer(.57).timeout
    check(weather._active,"Weather resumes on return")
    await choose("Snow")
    check(not weather._ripples.visible and weather._drops.visible,"Snow replaces rain without ripples")
    stage.lighting(.76)
    await capture("snow")
    game.open("settings")
    await capture("weather_settings")
    await choose("Clear")
    check(not weather._active and not weather._drops.visible and not weather._audio.playing,"Clear turns off sound and particles")
    # Exit with a live weather player. The harness also rejects ObjectDB and
    # audio decoder errors that can be printed after the last assertion.
    weather.set_weather("Rain")
    check(weather.is_processing() and weather._audio.playing,"Leave the island during rainfall")
    await done()
