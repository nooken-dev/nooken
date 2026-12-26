extends "res://qa/desktop_shortcuts.gd"
## Native Chrome, Firefox and Mousepad exchange text through separate seats.
const Actions = preload("res://desktop/agent_game.gd")
const SOURCE := "Bay ★ 海 123"


func field(id: int) -> void:
    var view = space.views[id]
    await hit(view.point_for(Vector2(view.source.size)*Vector2(.42,.46)))
    await pause(.2)
    await chord(KEY_A,CTRL)


func press_pad(keys: Array) -> void:
    for key in keys:
        await keyboard(key)
    await pause(.2)


func run_desks():
    var initial := Actions.call_tool(game,"puffin_set_graphics",{"app_theme":"Dark"})
    check(initial.get("app_theme") == "Dark","Set the disposable island to dark before opening Chrome")
    space.launch("chrome",computer_profile("shore"))
    var web := await ready_slot("chrome",computer_profile("shore"))
    if web < 0: return
    check(await title_has(web,"Island · dark · "+SOURCE),"Chrome starts with the island’s dark preference")
    if not await tap_named(space,"ReturnIsland"): return
    game.open("settings",{"category":"appearance"})
    if not await tap_named(game.ui,"app_theme1"): return
    if not await tap_named(game.ui,"CloseOptions"): return
    if not await tap_named(space,"Window"+str(web)): return
    check(await title_has(web,"Island · light"),"An existing Chrome page follows the Settings control")
    space.launch("editor",computer_profile("shore"))
    var ed := await ready_slot("editor",computer_profile("shore"))
    if ed < 0: return
    space.open_view(web)
    await pause(.3)
    await field(web)
    await chord(KEY_C,CTRL)
    space.open_view(ed)
    await pause(.23)
    await chord(KEY_V,CTRL)
    await pause(.45)
    check(await title_has(ed,"*",3.),"Chrome copy survives immediate focus switch to Mousepad")
    await press_pad([KEY_KP_4,KEY_KP_2,KEY_KP_ADD,KEY_KP_7,KEY_KP_PERIOD,KEY_KP_0])
    await shot("editor")
    await chord(KEY_A,CTRL)
    await chord(KEY_C,CTRL)
    await pause(.25)
    space.launch("firefox",computer_profile("shore"))
    var second := await ready_slot("firefox",computer_profile("shore"))
    if second < 0: return
    check(await title_has(second,"Island · light"),"A new browser uses the saved light theme")
    await field(second)
    await chord(KEY_V,CTRL)
    check(await title_has(second,SOURCE+"42+7.0",3.),"Mousepad to Firefox preserves Unicode and numeric keypad input")
    await shot("exchange")
    var response := Actions.call_tool(game,"puffin_set_graphics",{"app_theme":"Dark"})
    check(response.get("app_theme") == "Dark" and await title_has(second,"· dark ·") and
        await title_has(web,"· dark ·"),"Two running browsers follow the same dark preference")
    await chord(KEY_END,0)
    await press_pad([KEY_KP_MULTIPLY,KEY_KP_8])
    await chord(KEY_A,CTRL)
    await chord(KEY_C,CTRL)
    await pause(.3)
    space.open_view(web)
    await pause(.2)
    await field(web)
    await chord(KEY_V,CTRL)
    check(await title_has(web,SOURCE+"42+7.0*8",3.),"Firefox pastes back to the same Chrome profile")
    await shot("dark")
    if OS.get_environment("NOOKEN_PRIVATE_KEYPAD_TEST") == "1":
        await chord(KEY_A,CTRL)
        print("PRIVATE_KEYPAD_READY")
        var passed := await title_has(web,"· 0123456789.+-*/5",4.)
        if not passed: print("Private keypad result: ",feeds.info(web).title)
        check(passed,"Outer Wayland seat handles Num Lock on, off navigation, delete and back on")
    var bad := Actions.call_tool(game,"puffin_set_graphics",{"app_theme":"blue","quality":"Light"})
    check(bad.has("error") and game.modules.options.theme_index() == 0,"Reject malformed theme changes")
    space.open_view(ed)
    await pause(.2)
    await chord(KEY_A,CTRL)
    await keyboard(KEY_DELETE)
    await pause(.15)
