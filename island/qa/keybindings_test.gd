extends "res://qa/desktop_shortcuts.gd"
## A separate profile, with a second Godot process reading the first one's
## settings. All keys and mouse clicks go to the test viewport.
const Bindings = preload("res://desktop/keybindings.gd")


func exercise() -> void:
    output = OS.get_environment("PUFFIN_WORKSPACE_QA")
    var restore := "--restore-keybindings" in OS.get_cmdline_user_args()
    if not OS.is_debug_build() or not output.is_absolute_path() or not output.get_file().begins_with("workspace.") \
            or DirAccess.dir_exists_absolute(output.path_join("island")) != restore:
        quit(2)
        return
    await boot(output.path_join("island"))
    desk = game.monitors
    feeds = game.feeds
    space = desk.workspace
    check(space != null and space.keys.bindings != null,"Native Linux shortcut editor installed")
    if space and space.keys.bindings:
        if restore: await _restored()
        else: await _configure()
    for slot in feeds.clients: feeds.close_app(slot)
    await done()


func _configure() -> void:
    var model: Bindings = space.keys.bindings
    var palette = space.palette
    check(model.prefix == SUPER and not space.keys.alternate(),"Windows key is Super without the WSL alias")
    var problems := []
    for id: String in model.rows:
        var code: int = model.rows[id].code
        if model.bindings.get(id) != code or model.conflicts(id,code): problems.append(id)
        for prefix in Bindings.PREFIXES:
            model.prefix = prefix
            if model.translate(model.translate(code)) != code: problems.append(id)
    model.prefix = SUPER
    check(not problems,"All %d defaults resolve uniquely under every Super choice %s" % [model.rows.size(),problems])
    await chord(KEY_K)
    check(palette.visible and palette.editor != null,"Win + K opens the editor")
    if not palette.editor: return
    await shot("editor")
    check(root.get_visible_rect().encloses(palette._panel.get_global_rect()),"Editor fits viewport")
    await type_query("terminal")
    if not await tap_named(palette,"Bind_terminal"): return
    await chord(KEY_SPACE)
    check(palette.editor.recording() and model.hint("launcher")=="Win + Space","Capture blocks launching and asks before replacing")
    await shot("conflict")
    await keyboard(KEY_ESCAPE)
    check(not palette.editor.recording() and model.hint("terminal")=="Win + Enter","Escape cancels without assigning")
    if not await tap_named(palette,"Bind_terminal"): return
    await chord(KEY_Y,SUPER | SHIFT)
    check(model.hint("terminal")=="Win + Shift + Y","Capture records the chosen combination")
    if not await tap_named(palette,"GroupDesktop"): return
    if not await tap_named(palette,"Bind_launcher"): return
    await chord(KEY_K)
    if not await tap_named(palette,"ReplaceBinding"): return
    check(not model.hint("keys") and model.hint("launcher")=="Win + K","Replace clears only the conflicting action")
    await keyboard(KEY_ESCAPE)
    await chord(KEY_SPACE)
    check(not palette.visible,"Old launcher binding is inactive")
    await chord(KEY_K)
    check(palette.kind=="launcher","Replacement dispatches the launcher")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_ESCAPE)
    await pause(.3)
    check(game.mode=="settings","Settings remains available")
    await shot("settings")
    if not await tap_named(game.ui,"SettingsControls"): return
    if not await tap_named(game.ui,"EditKeybindings"): return
    if not await tap_named(palette,"Bind_launcher"): return
    if not await tap_named(palette,"DefaultBinding"): return
    if not await tap_named(palette,"Bind_keys"): return
    await chord(KEY_SEMICOLON)
    if not await tap_named(palette,"Bind_stats"): return
    if not await tap_named(palette,"ClearBinding"): return
    if not await tap_named(palette,"GroupIsland"): return
    if not await tap_named(palette,"Bind_bag"): return
    await keyboard(KEY_U)
    if not await tap_named(palette,"Super"+str(ALT)): return
    check(model.hint("terminal")=="Alt + Shift + Y","Changing Super updates custom combinations")
    if not await tap_named(palette,"GroupCustomized"): return
    await shot("custom")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_I)
    check(not game.mode,"Old pocket shortcut is inactive")
    await keyboard(KEY_U)
    check(game.mode=="bag","Custom shortcut opens Pockets")
    await keyboard(KEY_U)
    check(not game.mode,"Same shortcut closes Pockets")
    var bag: Button = game.ui.pocket_btn
    check(bag.get_node("Hotkey").get_child(0).text=="U" and bag.tooltip_text.contains("U"),"HUD and tooltip reflect the new shortcut")
    await chord(KEY_SPACE)
    check(not palette.visible,"Windows + Space no longer launches after changing Super")
    await chord(KEY_SPACE,ALT)
    check(palette.kind=="launcher","New modifier launches")
    await keyboard(KEY_ESCAPE)
    _event(KEY_ALT,true,ALIAS,0,KEY_LOCATION_RIGHT)
    _event(KEY_K,true,ALIAS,0x40)
    _event(KEY_K,false,ALIAS)
    _event(KEY_ALT,false,0,0,KEY_LOCATION_RIGHT)
    check(not game.mode and not palette.visible,"AltGr stays available for typing")
    await chord(KEY_SEMICOLON,ALT)
    check(palette.kind=="keys","Custom editor shortcut works")
    await keyboard(KEY_ESCAPE)


func _restored() -> void:
    var model: Bindings = space.keys.bindings
    var palette = space.palette
    check(model.prefix==ALT and not model.hint("stats") and model.hint("bag")=="U","Fresh process restores unassigned and custom keys")
    await chord(KEY_SEMICOLON,ALT)
    if not await tap_named(palette,"ResetKeybindings"): return
    if not await tap_named(palette,"ConfirmKeyReset"): return
    check(model.prefix==SUPER and model.hint("keys")=="Win + K" and model.hint("stats")=="F9","Global restore includes Super and unassigned actions")
    if not await tap_named(palette,"Bind_stats"): return
    var fullscreen: bool = game.windows.is_fullscreen()
    await keyboard(KEY_F11)
    check(palette.editor.recording() and fullscreen == game.windows.is_fullscreen(),"Recording F11 never toggles the outer window")
    await keyboard(KEY_ESCAPE)
    if not await tap_named(palette,"Super"+str(ALIAS)): return
    await keyboard(KEY_ESCAPE)
    await chord(KEY_K,ALIAS)
    check(palette.kind=="keys","Ctrl + left Alt can act as Super")
    if not await tap_named(palette,"Super"+str(CTRL)): return
    await keyboard(KEY_ESCAPE)
    await chord(KEY_K,CTRL)
    check(palette.kind=="keys","Ctrl can act as Super")
    if not await tap_named(palette,"Super"+str(SUPER)): return
    await type_query("move window")
    if not await tap_named(palette,"Bind_drag"): return
    for down in [true,false]:
        await _button(root.get_visible_rect().get_center(),MOUSE_BUTTON_RIGHT,down,true)
    check(palette.editor.recording(),"Mouse shortcut collision requires confirmation")
    await keyboard(KEY_ESCAPE)
    if not await tap_named(palette,"GroupBuild"): return
    if not await tap_named(palette,"Bind_build_exit"): return
    await keyboard(KEY_U)
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_B)
    await keyboard(KEY_B)
    check(game.mode=="build","Build tool override is independent of the island shortcut")
    await keyboard(KEY_U)
    check(not game.mode,"Reassigned shortcut exits build mode")
    var actions := []
    game.modules.options.system.transport = func(job,args,callback):
        if job=="controls" and args.get("action")=="lock":
            actions.append("lock")
            callback.call({"success":true})
        elif callback.is_valid(): callback.call({"error":"Isolated test"})
    await chord(KEY_L,SUPER | CTRL)
    check(actions==["lock"],"Win + Ctrl + L requests one lock through the system service")
    await chord(KEY_L)
    check(space.layout_name=="floating","Win + L changes the layout")
    await chord(KEY_L,SUPER | ALT)
    check(space.layout_name=="dwindle","Reverse cycle returns to Dwindle")
    await chord(KEY_ESCAPE)
    check(game.mode=="system_panel","Win + Esc opens System")
    await keyboard(KEY_ESCAPE)
    await chord(KEY_B,SUPER | CTRL)
    check(game.mode=="connections" and game.modules.options.connections._radio=="bluetooth","Bluetooth shortcut selects the correct radio")
    await keyboard(KEY_ESCAPE)
    await chord(KEY_SPACE)
    check(palette.kind=="launcher","Restored Win + Space launches")
    await keyboard(KEY_ESCAPE)
    model.restore()
