extends "res://qa/ui_test.gd"
## Exercise actual island controls against a local route recorder. The Windows
## desk is never installed, so this test can't enumerate or attach a window.
const Layout=preload("res://features/keypad/layout.gd")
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
    for page in ["browser","editor"]: game.pages[page] = func(_params): pass
    for _i in 100:
        if not game.service.first_install:break
        await create_timer(.06).timeout
    await create_timer(.61).timeout
    suffix="_"+str(root.size.x)
    await phone()
    await computer()
    await other_routes()
    corners()
    check(not game.pages.has("editor") and not game.modules.browser.current_workspace and not game.service.running_id,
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

func phone():
    await keyboard(KEY_TAB)
    await capture("app_nav_phone"+suffix)
    fit(["PhoneCorners","PhoneConnections","PhoneBluetooth","PhoneRadio","PhoneSettings","PhoneUpdates"])
    for id in ["PhoneCorners","PhoneSettings"]:
        var action=field(id)
        var icon=action.find_child("ActionIcon",true,false).get_global_rect()
        var label=action.find_child("ActionLabel",true,false).get_global_rect()
        check(absf(icon.merge(label).get_center().x-action.get_global_rect().get_center().x)<=1.,
            "Center the icon and caption together on "+id)
    for id in ["PhoneT3","PhoneBrowser","PhoneWeChat","PhoneWeb","PhoneCode","PhoneApps"]:
        check(not field(id), "Keep app shortcuts off the phone · " + id)
    await press("PhoneIsland")
    fit(["PhoneToolBag","PhoneToolStyle","PhoneToolCamera"])
    await press("PhoneToolStyle")
    check(game.mode == "style", "Outfits is available in Island tools")
    for id in ["PreviewWatch","PreviewVisor"]:
        var accessory=field(id)
        if not accessory: continue
        var margin=accessory.get_theme_stylebox("normal").get_content_margin(SIDE_LEFT)
        for state in ["pressed","hover_pressed"]:
            check(accessory.get_theme_stylebox(state).get_content_margin(SIDE_LEFT)==margin,
                "Accessory icon stays put on "+id+" when "+state)
    game.back()
    check(game.mode == "phone" and field("PhoneToolStyle"), "Back returns to Island tools")
    game.close_all()
    await keyboard(KEY_T,true)
    check(arrived("t3"),"Ctrl + T opens the chooser even without a detected installation")
    game.close_all()

func computer():
    game.use("shore")
    await capture("app_nav_computer"+suffix)
    fit(["DeskT3","DeskBrowser","DeskWeChat","DeskWeb","DeskCode","DeskCodex",
        "PinDesktopMenu","PinDesktopT3","PinDesktopBrowser","PinDesktopWeChat"])
    for name:String in KINDS:
        var kind:String=KINDS[name]
        await press("Desk"+name)
        check(arrived(kind,"shore"),"Open "+name+" on the selected desk")
        game.open("computer",{"id":"shore"},false)
        await press("PinDesktop"+name)
        var record:Dictionary=db.objects.shore
        check(record.get("open_t3",false)==(kind=="t3") and record.get("open_native","")==("" if kind=="t3" else kind),
            "One assignment with a compatible T3 flag for "+name)
        check(game.stage.screen_source.get("shore")==game.modules.screens.WALLPAPERS[kind],
            "Illustrated wallpaper for "+name)
        game.close_all()
        game.use("shore")
        check(arrived(kind,"shore"),"Use the pinned "+name+" from the island")
        game.open("item",{"id":"shore"},false)
        await press("ComputerMenu")
        check(game.mode=="computer","The computer menu stays accessible")
    await press("PinDesktopMenu")
    check(not game.modules.screens.default_app("shore") and not game.stage.screen_source.has("shore"),"Return to menu and clear wallpaper")
    game.close_all()
    check(not db.undo() and game.modules.screens.default_app("shore")=="wechat","Undo restores a native assignment")
    game.equip("pocket_usb")
    game.use("shore")
    check(game.mode=="storage" and db.objects.pocket_usb.holder=="shore","USB insertion takes priority over desktop apps")
    game.close_all()

func other_routes():
    game.open("projects")
    await capture("app_nav_corner"+suffix)
    fit(["DeskT3","DeskBrowser","DeskWeChat","DeskWeb","DeskCode","DeskCodex"])
    await press("DeskWeChat")
    check(arrived("wechat"),"Open WeChat from a corner without claiming a particular computer")
    game.close_all()
    for pair in [["wechat","wechat"],["edge","browser"],["t3code","t3"]]:
        game.open("quick_find",{"query":pair[0],"filter":"Tools"})
        await keyboard(KEY_ENTER)
        check(arrived(pair[1]),"Quick find · "+pair[0])
        game.close_all()
    for pair in [["wechat","wechat"],["desktop_browser","browser"],["t3","t3"]]:
        check(game.modules.keypad.actions.run("studio",Layout.fresh(pair[0])) and arrived(pair[1]),"Desk key · "+pair[0])
        game.close_all()
    game.open("help",{"chapter":Guide.CHAPTERS.size()-1})
    await capture("app_nav_guide"+suffix)
    fit(["GuideAction","GuideAlternative","GuideExtra"])
    await press("GuideAlternative")
    check(arrived("browser"),"Guide opens the PC browser chooser")
    game.close_all()

func corners():
    var studio=game.work_corners()
    for kind in ["t3","browser","edge","chrome","wechat"]:
        desk.joined=true
        studio.remember("t3",{"native":kind,"computer":"shore","title":"Ignore","token":"Ignore"})
        desk.joined=false
        var expected:Dictionary={"page":"t3"} if kind=="t3" else {"page":"t3","native":kind}
        check(db.prefs("projects").studio.resume==expected,"Persist just the surface kind · "+kind)
        studio.resume("studio")
        check(arrived(kind),"Resume the correct chooser · "+kind)
        game.close_all()
    var kept:Dictionary=studio.last_view("studio")
    studio.remember("t3",{"native":"edge"})
    desk.joined=true
    studio.remember("t3",{"native":"unknown"})
    desk.joined=false
    check(studio.last_view("studio")==kept and studio.surface_title(kept)=="WeChat","Unjoined and unknown routes leave resume alone")
