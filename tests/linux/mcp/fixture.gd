extends SceneTree
## Test the real island index and main-loop adapter without loading the game,
## opening windows or using the player's saved island.
class Screen extends Node3D:
    const RIM := .038
    var aperture := Vector2(3.2,1.8)
    var id := 0
    var area := "bay"

class Worker:
    var nested := true
    var reports := []
    func info(id: int) -> Dictionary:
        return {"kind":"t3","token":"b".repeat(32),"state":"live"} if id==0 else {}
    func find_window(token: String) -> Dictionary:
        return info(0) if token=="b".repeat(32) else {}
    func external(client: Dictionary, action: String, reported: bool, browser: String, source: String) -> bool:
        if not reported or client!=info(0): return false
        if browser and browser!="a".repeat(24) or source and source!="c".repeat(24): return false
        reports.append(action)
        return true
    func confirm(client: Dictionary, prompt: String, request: String) -> Dictionary:
        if client!=info(0) or (not prompt and request!="d".repeat(32)):return {"error":"Missing request."}
        return {"state":"pending","request":"d".repeat(32)}

class Actor:
    var visor_equipped := false
    var style := 0
    var hair := 0
    var hat := 0
    var skin := 0
    func set_style(index: int): style = index

class Stand extends Node3D:
    var workspace
    var night := 0.
    var close_up := false
    var player := Actor.new()
    var weather := {"mode":"Clear"}
    var editing := false
    var light := {"room":false, "compatibility":false, "cinematic":false, "lens":{"dof_blur_far_enabled":false}}
    func features(update_outfit := false):
        var settings: Dictionary = get_tree().db.settings
        if update_outfit: player.set_style(settings.outfit)
        for key in ["hat","skin","hair"]: player.set(key,settings.get(key,0))
    func wearing_visor(): return player.visor_equipped
    func refresh_typing(): pass
    enum Mode { WALK, PICK, USE, EDIT }
    var screens := {}
    var mode := Mode.WALK
    var selected := 0
    var spatial
    var camera := Camera3D.new()
    func busy(): return false
    func is_focused(): return mode != Mode.WALK
    func altitude(_point): return 0.

# The fixture exercises plugin contributions without opening UI.
class Accessories:
    var headset := preload("res://plugins/bundled/visor/headset.gd").new()
    var radio
    var radio_agent = load("res://plugins/external/phone/agent.gd")

    func call_hook(hook: StringName, params: Array) -> Array:
        match hook:
            &"agent_settings": radio_agent.describe(params[0], radio)
            &"agent_radio": return [radio_agent.change(params[0], radio)]
            &"outfit_validate": return [headset._outfit_validate(params[0],params[1])]
            &"outfit_values": headset._outfit_values(params[0])
            &"outfit_apply":
                if params[0].has("visor"): headset._app.set_visor(params[0].visor,false)
        return []

var plugins := Accessories.new()
var windows = preload("res://runtime/window_layout.gd").new()
var stage := Stand.new()
var monitors := stage
var feeds := Worker.new()
var pages := {"tuner": true}
var modules := {"crew":feeds,"editor":stage,"watch":{"worn":true,"band":0}}
var sound
var trail := []
var args := {}
var wall_clock_mode := "Day"
var db
var bridge
var initialized := true
var busy := false
var mode := ""
var carry := {"source":""}

func toast(text, _icon): print(text)

func set_vsync(_value): pass

func configured_lighting() -> String: return ""

func set_visor(equipped, _save_now):
    stage.player.visor_equipped = equipped
    db.settings.visor = equipped

func apply_settings():
    stage.weather.mode = db.settings.get("weather","Clear")
    wall_clock_mode = db.settings.get("lighting","Day")
    sound.set_mix(db.settings.get("effects",.73),db.settings.get("ambience",.57))
    if plugins.radio: plugins.radio.sync_volume()
    sound.switches = db.settings.get("typing_switches",{})

func setup_settings():
    windows.setup(root,{},true)
    # Exercise the real display toggles, audio mixer and radio on a dummy audio
    # driver. This fixture never opens a real window or changes host VSync.
    sound = load("res://audio/sound.gd").new()
    root.add_child(sound)
    sound.setup()
    var options = load("res://ui/options.gd").new()
    options.app = self
    options.db = db
    options._fps = PanelContainer.new()
    options._fps.hide()
    options.add_child(options._fps)
    root.add_child(options)
    modules.options = options
    apply_settings()
    db.settings.radio_corners = {}
    var tuner = load("res://plugins/external/phone/tuner.gd").new()
    tuner.app = self
    tuner.db = db
    tuner.sound = sound
    root.add_child(tuner)
    tuner.set_process(false)
    tuner.setup_playback()
    plugins.radio = tuner
    process_frame.connect(func(): tuner.deck.tick(root.get_process_delta_time()))
    tuner._listen(db.active)

func _initialize():
    call_deferred("boot")

func boot():
    var scratch := OS.get_environment("PUFFIN_MCP_TEST_ROOT")
    if not scratch.is_absolute_path() or scratch != OS.get_environment("XDG_RUNTIME_DIR"):
        quit(2)
        return
    db = load("res://runtime/state.gd").new()
    var msg: String = db.setup(scratch.path_join("profile"))
    if msg:
        printerr(msg)
        quit(2)
        return
    root.add_child(stage)
    stage.add_child(plugins.headset)
    plugins.headset._app = self
    plugins.headset._active = true
    stage.add_child(stage.camera)
    stage.camera.position = Vector3(0,2,9)
    stage.spatial = stage
    stage.workspace = feeds
    var screen := Screen.new()
    stage.add_child(screen)
    screen.position = Vector3(0,2,0)
    stage.screens[0] = screen
    setup_settings()
    var logs = preload("res://ui/debug_console/logs.gd").start()
    logs.event("Fixture window opened")
    logs.event("Fixture window resized")
    logs.event("Fixture window validated")
    printerr("Private engine diagnostic fixture")
    bridge = load("res://desktop/agent_bridge.gd").new()
    root.add_child(bridge)
    bridge.setup(self)
    screen.hide()
    var hidden_move = bridge._call_tool("puffin_move_screen",{"screen":1,"x":1.,"y":2.,"z":1.})
    if not bridge._scene().screens.is_empty() or not hidden_move.has("error"):
        printerr("Hidden screens must not appear in the world or receive spatial edits")
        quit(2)
        return
    screen.show()
    print("Fixture ready")
    if not bridge.inbox:
        quit(2)
        return
    # Check defense in depth even for a directly written request.
    for args in [{"kind":"usb","x":0,"z":0},{"kind":"flowers","x":INF,"z":1}]:
        if not bridge._call_tool("puffin_place_decor",args).has("error"):
            quit(2)
            return
    for body in [{"status":"unknown"},{"status":"read","screen":1.5},{"status":"tool","screen":1,"text":"invalid"},{"status":"carry","_client":"not an id"},{"status":"read"}]:
        if not bridge._call_tool("puffin_activity",body).has("error"):
            quit(2)
            return
    for invalid in [
        ["puffin_set_weather",{"weather":"rain","lighting":"invalid"}],
        ["puffin_set_lighting",{"lighting":"night","weather":"rain"}],
        ["puffin_set_weather",{"weather":5}],
        ["puffin_set_graphics",{"fps":1}],
        ["puffin_set_sound",{"ambience":-2}],
        ["puffin_set_sound",{"effects":97.2}],
        ["puffin_set_outfit",{"hat":"invalid"}],
        ["puffin_radio",{"action":"next","position":3.}]
    ]:
        if not bridge._call_tool(invalid[0],invalid[1]).has("error"):
            quit(2)
            return
    var weather_test := OS.get_environment("PUFFIN_MCP_WEATHER_TEST") == "1"
    if weather_test:
        # Start from a snowy night to require both changes from the harness.
        bridge._call_tool("puffin_set_weather",{"weather":"Snow","lighting":"Night"})
    else:
        stage.mode = Stand.Mode.USE
        set_visor(true,false)
        var sky = bridge._call_tool("puffin_set_weather",{"weather":"RAIN","lighting":"sunset"})
        var blocked = bridge._call_tool("puffin_set_outfit",{"visor":false})
        if not blocked.has("error") or stage.mode != Stand.Mode.USE or stage.weather.mode != "Rain" or sky.get("lighting") != "Sunset":
            quit(2)
            return
        stage.mode = Stand.Mode.WALK
        set_visor(false,false)
        bridge._call_tool("puffin_set_weather",{"weather":"Clear","lighting":"Day"})
    for i in (3600 if weather_test else 600):
        await create_timer(.05).timeout
        if FileAccess.file_exists(scratch.path_join("end")):
            # Like the real game, let the mixer release Ogg playback before exit.
            sound.set_process(false)
            for voice in sound.find_children("*","AudioStreamPlayer",true,false):
                voice.stop()
                voice.stream = null
            await create_timer(.18).timeout
            var saved: Dictionary = db.prefs("settings")
            var sky_ok: bool = stage.weather.mode == "Rain" and wall_clock_mode == "Day" and saved.get("weather") == "Rain" and saved.get("lighting") == "Day"
            if weather_test:
                stage.spatial = null
                quit(0 if sky_ok else 1)
                return
            var good: bool = sky_ok and stage.player.style == 2 and stage.player.visor_equipped
            good = good and saved.get("quality") == 1 and saved.get("fps") == true and not db.vsync_enabled()
            good = good and saved.get("typing_switches",{}).get(db.active) == "felt" and is_equal_approx(plugins.radio.deck.volume,.30)
            good = good and saved.get("radio_paused") == true and saved.radio_corners.get(db.active,{}).get("song") == "lanterns"
            good = good and screen.position.is_equal_approx(Vector3(1.,2.,1.)) and db.undo_stack.size() == 1 and db.undo(true,db.area).is_empty()
            good = good and feeds.reports == ["web","read","search","carry","command","question","done","idle","edit","done"]
            stage.spatial = null
            quit(0 if good else 1)
            return
    quit(2)
