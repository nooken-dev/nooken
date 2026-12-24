extends "res://qa/ui_test.gd"
## Exercise actual island controls against a local route recorder. The Windows
## desk is never installed, so this test can't enumerate or attach a window.
const Guide=preload("res://ui/settings/guide.gd")
const KINDS={"T3":"t3","Browser":"browser","WeChat":"wechat"}

class Profile extends "res://runtime/state.gd":
    func _setup_info()->Dictionary:
        return {"studio":root.path_join("Studio"),"printers":[],
            "apps":{"codex":false,"t3":false,"editor":"","chrome":false,"edge":false,"wechat":false}}

class Recorder extends Node:
    var joined:=false
    var last:Dictionary={}
    func route(params:Dictionary):
        last=params.duplicate()
    func shutdown():pass

class Island extends "res://runtime/island.gd":
    func install(key:String,path:String):
        if key!="t3":
            super.install(key,path)
            return
        var desk:=Recorder.new()
        modules.t3=desk
        pages.t3=desk.route
        add_child(desk)

var desk:Recorder
var suffix:=""

func exercise():
    game=Island.new()
    game.db=Profile.new()
    game.qa_path=profile_root().path_join("nav-%s-%s"%[Time.get_ticks_usec(),randi()])
    root.add_child(game)
    await game.started
    db=game.db
    desk=game.modules.t3
    game.pages.browser = func(_params): pass
    for _i in 100:
        if not game.service.first_install:break
        await create_timer(.06).timeout
    await create_timer(.61).timeout
    suffix="_"+str(root.size.x)
    await unused_alt_digits()
    await pockets()
    await computer()
    await other_routes()
    check(not game.pages.has("editor") and not game.modules.browser.current_workspace,
        "Navigation launched no real work session")
    await done()

func field(id:String)->Control:
    return game.ui.overlay.find_child(id,true,false)

func press(id:String):
    await create_timer(.31).timeout
    var control=field(id)
    check(is_instance_valid(control) and control.is_visible_in_tree(),"Find "+id)
    if control:await click(control)

func arrived(kind:String,computer_id:="")->bool:
    return game.mode=="t3" and desk.last.get("native","t3")==kind and desk.last.get("computer","")==computer_id

func fit(names:Array):
    var bounds:=root.get_visible_rect().grow(2.)
    for id:String in names:
        var tile=field(id)
        var ok:bool=tile!=null and tile.is_visible_in_tree() and bounds.encloses(tile.get_global_rect())
        if ok:
            for child in tile.find_children("*","Label",true,false):
                if not tile.get_global_rect().grow(2.).encloses(child.get_global_rect()):ok=false
        check(ok,id+" fits the viewport and contains its caption")

func unused_alt_digits():
    check(not game.pages.has("keypad") and not game.modules.has("keypad"),"Desk Keys is no longer registered")
    for digit: Key in [KEY_0,KEY_1]:
        for down in [true,false]:
            var event := InputEventKey.new()
            event.pressed=down
            event.keycode=digit
            event.physical_keycode=digit
            event.alt_pressed=true
            root.push_input(event,true)
            await process_frame
        check(not game.mode and not db.hand and not game._choosing_file(),
            "Alt + "+str(digit-KEY_0)+" leaves the island and Pockets alone")

func pockets():
    await keyboard(KEY_I)
    await capture("app_nav_pockets"+suffix)
    fit(["ImportFiles", "PocketSettings"])
    check(game.mode == "bag" and not field("PocketAddons") and not field("PocketOutfits") and not field("LockerTab"),
        "I opens Pockets with its item controls")
    await press("PocketSettings")
    check(game.mode == "pocket_slots", "Pockets opens the slot settings")
    game.back()
    check(game.mode == "bag" and field("ImportFiles"), "Back returns to Pockets")
    game.close_all()
    await keyboard(KEY_T,true)
    check(arrived("t3"),"Ctrl + T opens the chooser even without a detected installation")
    game.close_all()

func computer():
    game.use("shore")
    await capture("app_nav_computer"+suffix)
    fit(["DeskT3","DeskBrowser","DeskWeChat","DeskWeb","OpenMonitors"])
    for name:String in KINDS:
        await press("Desk"+name)
        check(arrived(KINDS[name],"shore"),"Open "+name+" on the selected desk")
        game.close_all()
        game.use("shore")
        check(game.mode=="computer","Using the computer returns to its apps and files")
    game.close_all()
    game.equip("pocket_usb")
    game.use("shore")
    check(game.mode=="computer" and db.hand=="pocket_usb" and db.objects.pocket_usb.holder=="bag","A held USB drive leaves the desk menu and Pockets available")
    check(not db.accepts("shore",db.objects.pocket_usb),"Computers are unavailable as drive destinations")
    game.close_all()

func other_routes():
    for pair in [["wechat","wechat"],["edge","browser"],["t3code","t3"]]:
        game.open("quick_find",{"query":pair[0],"filter":"Tools"})
        await keyboard(KEY_ENTER)
        check(arrived(pair[1]),"Quick find · "+pair[0])
        game.close_all()
    game.service.commit_delivery({"kind":"paper","name":"Navigation sample","text":"Sample note"},
        {"id":"find_sample","quiet":true})
    game.open("quick_find",{"query":"Navigation sample","filter":"Files"})
    await keyboard(KEY_ENTER)
    check(game.mode=="item" and game.args.get("id")=="find_sample","Quick Find opens a saved file in Pockets")
    game.close_all()
    game.open("help",{"chapter":Guide.CHAPTERS.size()-1})
    await capture("app_nav_guide"+suffix)
    fit(["GuideAction","GuideAlternative","GuideExtra"])
    await press("GuideAlternative")
    check(arrived("browser"),"Guide opens the PC browser chooser")
    game.close_all()
