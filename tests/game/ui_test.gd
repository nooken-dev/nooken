extends SceneTree
const App=preload("res://runtime/island.gd")
var OUT := ProjectSettings.globalize_path("res://../target/godot").simplify_path()+"/"
var game
var db
var failures=0
var checks=0
## Bundled plugins a test opts in to after each boot; fresh profiles start with most plugins off.
var plugins_on: Array = []
const GIDEON_BAY_PLUGINS := ["puffin.atrium_piano", "puffin.atrium_gideon", "puffin.atrium_ui",
    "puffin.atrium_world", "puffin.atrium_park", "puffin.atrium_office"]
func _initialize():call_deferred("exercise")
func profile_root(other:="")->String:
    var parent:=OS.get_environment("NOOKEN_QA_PROFILES")
    return parent if parent.is_absolute_path() else (other if other else OUT)

func computer_profile(id: String) -> String:
    return game.monitors.workspace.sessions.for_desk(id)
func boot(dir:="",prepare := Callable()):
    game=App.new()
    game.qa_path=dir if dir else profile_root().path_join("ui-"+str(Time.get_ticks_usec())+str(randi()))
    if prepare.is_valid(): prepare.call(game)
    root.add_child(game)
    await game.started
    db=game.db
    for id: String in plugins_on:
        var problem: String = game.plugins.set_enabled(id, true)
        if problem: check(false, "Opt in to %s: %s" % [id, problem])
    for i in 100:
        if not game.service.first_install:break
        await create_timer(.05).timeout
    await create_timer(.62).timeout

# Explicit fixture for tests which start with extra media in hand or pack
# several objects at once. Regular boots still exercise the default limit.
func prepare_pockets(items:Array=[],capacity:=10):
    check(not db.change(db.pocket_resize(capacity)),"Set up %d numbered pockets"%capacity)
    for id in items:
        if db.parent(id)!="bag":check(not db.transfer(id,"bag"),"Assign "+id+" to a numbered pocket slot")

func check(test:bool,words:String):
    checks+=1
    if test:print("PASS ",words)
    else:
        failures+=1
        printerr("FAIL ",words)
func capture(tag:String):
    await create_timer(.42).timeout
    await RenderingServer.frame_post_draw
    var img=root.get_texture().get_image()
    var workspace := OS.get_environment("NOOKEN_WORKSPACE_QA")
    var output := workspace if workspace.is_absolute_path() and workspace.get_file().begins_with("workspace.") else OUT
    img.save_png(output.path_join(tag + ".png"))

func keyboard(k:Key,ctrl:=false,shift:=false,meta:=false):
    # Deliver shortcuts to the same viewport as clicks, outside the global input queue.
    for down in [true,false]:
        var event=InputEventKey.new()
        event.pressed=down
        event.keycode=k
        event.physical_keycode=k
        event.ctrl_pressed=ctrl
        event.shift_pressed=shift
        event.meta_pressed=meta
        root.push_input(event,true)
        await process_frame

func leave_hosted_app() -> void:
    var nested: bool = game.feeds.nested and game.monitors.mode == game.monitors.Mode.USE
    await keyboard(KEY_ESCAPE,false,nested,nested)

func click(c:Control):
    var pos=c.get_global_rect().get_center()
    await hit(pos,MOUSE_BUTTON_LEFT,c is BaseButton)

func wait_for_walk():
    var deadline:=Time.get_ticks_msec()+7500
    while game.stage.footpath.active and Time.get_ticks_msec()<deadline:
        await process_frame
    if game.stage.footpath.active:check(false,"Finish the approach without getting stuck")

func hit(pos:Vector2,button:=MOUSE_BUTTON_LEFT,tap:=false):
    var e=InputEventMouseMotion.new()
    e.position=pos;e.global_position=pos
    root.push_input(e,true)
    await process_frame
    for down in [true,false]:
        var ev=InputEventMouseButton.new()
        ev.button_index=button
        ev.pressed=down
        ev.position=pos;ev.global_position=pos
        root.push_input(ev,true)
        # Focus changes between press and release cancel a Button. Keep taps
        # together while leaving a frame for pointer gestures in the world.
        if not down or not tap:await process_frame

func exercise():
    await boot()
    check(db.objects.has("gift_tape") and db.objects.has("gift_record") and db.objects.has("gift_snap"),"Island media delivered")
    check(db.inside("daylight").size()==1 and db.inside("trunk").size()==1,"Photo and source delivered into objects")
    await capture("hud")
    await click(game.ui.pocket_btn)
    check(game.mode=="bag","Open Pockets by clicking the HUD")
    await capture("pockets")
    game.close_all()
    await keyboard(KEY_B)
    check(game.mode=="build","Builder shortcut")
    await capture("build")
    await click(game.build_ui.buttons["room"])
    check(game.builder.kind=="room","Select room template")
    await capture("room")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_ESCAPE)
    check(not game.mode,"Cancel and exit builder")
    await keyboard(KEY_1)
    check(db.hand=="pocket_usb","Hold drive by quick slot")
    game.use("shore")
    check(game.mode=="computer" and db.objects.pocket_usb.holder=="bag","Desk opens while the USB drive stays in Pockets")
    done()
func done():
    print("QA checks ",checks," issues ",failures)
    game.quittable=true
    await game.shutdown()
    quit(1 if failures else 0)

