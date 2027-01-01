extends "res://qa/desktop_shortcuts.gd"
## A separate profile, with a second Godot process reading the first one's
## settings. All keys and mouse clicks go to the test viewport.
const Bindings = preload("res://desktop/keybindings.gd")
const Guide = preload("res://ui/settings/guide.gd")


func exercise() -> void:
    output = OS.get_environment("NOOKEN_WORKSPACE_QA")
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


func _compact_editor(palette) -> void:
    var editor = palette.editor
    var initial: Vector2 = palette._root.size
    palette._root.size = Vector2(580,570)
    await pause(.1)
    var group: OptionButton = editor._group_picker
    var super_key: OptionButton = editor._prefix_picker
    check(group.is_visible_in_tree() and super_key.is_visible_in_tree() and not editor._nav.visible
        and group.item_count == Bindings.GROUPS.size() + 1 and super_key.item_count == Bindings.PREFIXES.size(),
        "Compact shortcuts keep every group and Super key choice")
    check(palette._root.get_global_rect().encloses(palette._panel.get_global_rect()),
        "The compact editor fits search, results and pagination")
    var rows: int = editor._list.get_child_count()
    await keyboard(KEY_PAGEDOWN)
    check(rows > 0 and editor._selected == rows,"Page Down advances by the visible number of shortcuts")
    await keyboard(KEY_PAGEUP)
    check(editor._selected == 0,"Page Up returns to the first shortcut")
    var reset: Button = palette._panel.find_child("ResetShortcuts",true,false)
    reset.grab_focus()
    await keyboard(KEY_ENTER)
    var cancel: Button = palette._root.find_child("CancelKeyReset",true,false)
    check(cancel and cancel.has_focus(),"Restore defaults opens with Cancel focused")
    await keyboard(KEY_TAB)
    var confirm: Button = palette._root.find_child("ConfirmKeyReset",true,false)
    check(confirm and confirm.has_focus(),"Tab reaches the reset confirmation")
    await keyboard(KEY_TAB,false,true)
    await keyboard(KEY_ENTER)
    check(not editor.recording() and editor._query.has_focus(),"Cancel returns to shortcut search")
    group.grab_focus()
    await keyboard(KEY_ENTER)
    await keyboard(KEY_DOWN)
    await keyboard(KEY_ENTER)
    await pause(.1)
    check(editor._group == "Desktop" and editor._query.has_focus(),
        "Choosing a compact shortcut group returns keyboard focus to search")
    palette._root.size = initial
    await pause(.1)
    check(editor._group == "Desktop" and editor._nav.is_visible_in_tree(),
        "Resizing back to the full sidebar retains the chosen group")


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
    await _compact_editor(palette)
    await type_query("terminal")
    if not await tap_named(palette,"Bind_terminal"): return
    var opener: Button = palette._root.find_child("Bind_terminal",true,false)
    check(opener.get_focus_mode_with_override()==Control.FOCUS_NONE and
        opener.get_mouse_filter_with_override()==Control.MOUSE_FILTER_IGNORE,
        "The recording sheet takes the shortcut list out of pointer and keyboard navigation")
    await chord(KEY_SPACE)
    check(palette.editor.recording() and model.hint("launcher")=="Win + Space","Capture blocks launching and asks before replacing")
    var cancel: Button = palette._root.find_child("CancelKeyConflict",true,false)
    var replace: Button = palette._root.find_child("ReplaceBinding",true,false)
    check(cancel and cancel.has_focus(),"A shortcut conflict starts on Cancel")
    await shot("conflict")
    await keyboard(KEY_TAB)
    check(is_instance_valid(replace) and replace.has_focus() and model.hint("terminal")=="Win + Enter",
        "Tab reaches Replace without recording a new binding")
    await keyboard(KEY_TAB)
    var close: Button = palette._root.find_child("CancelBinding",true,false)
    check(close and close.has_focus(),"Tab wraps within the conflict instead of reaching the shortcut list")
    await keyboard(KEY_TAB,false,true)
    await keyboard(KEY_TAB,false,true)
    check(is_instance_valid(cancel) and cancel.has_focus(),"Shift + Tab returns to Cancel")
    await keyboard(KEY_ENTER)
    check(not palette.editor.recording() and palette.editor._query.has_focus() and model.hint("terminal")=="Win + Enter"
        and model.hint("launcher")=="Win + Space","Cancel restores the search and both original shortcuts")
    check(opener.get_focus_mode_with_override()!=Control.FOCUS_NONE and
        opener.get_mouse_filter_with_override()!=Control.MOUSE_FILTER_IGNORE,
        "Cancel makes the shortcut list interactive again")
    if not await tap_named(palette,"Bind_terminal"): return
    await chord(KEY_SPACE)
    await keyboard(KEY_ESCAPE)
    check(not palette.editor.recording() and model.hint("terminal")=="Win + Enter","Escape cancels without assigning")
    if not await tap_named(palette,"Bind_terminal"): return
    await chord(KEY_Y,SUPER | SHIFT)
    check(model.hint("terminal")=="Win + Shift + Y","Capture records the chosen combination")
    if not await tap_named(palette,"GroupDesktop"): return
    if not await tap_named(palette,"Bind_launcher"): return
    await chord(KEY_K)
    await keyboard(KEY_TAB)
    await keyboard(KEY_ENTER)
    check(not model.hint("keys") and model.hint("launcher")=="Win + K","Replace clears only the conflicting action")
    await keyboard(KEY_ESCAPE)
    await chord(KEY_SPACE)
    check(game.mode!="quick_find","Old launcher binding is inactive")
    await chord(KEY_K)
    check(game.mode=="quick_find","Replacement dispatches the launcher")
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
    if not await tap_named(palette,"Bind_graphics_lab"): return
    await keyboard(KEY_F6)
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
    await keyboard(KEY_F7)
    check(not game.graphics_lab,"The previous live preview shortcut is inactive")
    await keyboard(KEY_F6)
    check(game.graphics_lab != null and not game.mode,"The new shortcut opens live preview on the island")
    await keyboard(KEY_F6)
    check(not game.graphics_lab and not game.mode,"The same shortcut closes live preview")
    game.open("visual_effects")
    var preview := game.ui.overlay.find_child("GraphicsLivePreview",true,false) as Button
    check(preview and preview.tooltip_text.contains("F6") and preview.accessibility_description.contains("F6"),
        "The Live preview action announces the custom shortcut")
    await keyboard(KEY_F7)
    check(game.mode == "visual_effects" and not game.graphics_lab,"Visual effects respects the reassigned shortcut")
    await keyboard(KEY_F6)
    check(game.graphics_lab != null and not game.mode,"The new shortcut opens live preview from Settings")
    await keyboard(KEY_ESCAPE)
    await _preview_control_keys(model)
    var explore := Guide._topic(game,0)
    check(explore.keys.any(func(row): return row[0] == "F6"),"F1 shows the active live preview shortcut")
    var files := Guide._topic(game,1)
    var browser := Guide._topic(game,7)
    var windows := Guide._topic(game,Guide.CHAPTERS.size()-1)
    check(files.keys[2][0]=="U","F1 shows the active Pockets shortcut")
    check(["Alt + Shift + Esc","Leave fullscreen or return to the island."] in browser.keys
        and ["Esc","Send Escape to the focused app."] in browser.keys,
        "F1 distinguishes returning to the island from sending Escape to a browser")
    check(["Alt + Shift + Esc",model.rows.back.title] in windows.keys,
        "F1 uses the same return shortcut for all desktop apps")
    await chord(KEY_SPACE)
    check(game.mode!="quick_find","Windows + Space no longer launches after changing Super")
    await chord(KEY_SPACE,ALT)
    check(game.mode=="quick_find","New modifier launches")
    await keyboard(KEY_ESCAPE)
    _event(KEY_ALT,true,ALIAS,0,KEY_LOCATION_RIGHT)
    _event(KEY_K,true,ALIAS,0x40)
    _event(KEY_K,false,ALIAS)
    _event(KEY_ALT,false,0,0,KEY_LOCATION_RIGHT)
    check(not game.mode and not palette.visible,"AltGr stays available for typing")
    await chord(KEY_SEMICOLON,ALT)
    check(palette.visible,"Custom editor shortcut works")
    await keyboard(KEY_ESCAPE)


func _preview_control_keys(model: Bindings) -> void:
    var previous: int = model.bindings.graphics_lab
    model.assign("graphics_lab",CTRL | KEY_HOME)
    await chord(KEY_HOME,CTRL)
    var lab = game.graphics_lab
    check(lab and lab.has_control_focus(),"Ctrl + Home opens live preview with keyboard focus")
    if lab:
        var slider := lab.find_child("GraphicsSlider_soft_shadows",true,false) as HSlider
        var reset := lab.find_child("GraphicsReset_soft_shadows",true,false) as Button
        var toggle := lab.find_child("GraphicsToggle_soft_shadows",true,false) as Button
        var compare := lab.find_child("GraphicsCompare",true,false) as Button
        slider.grab_focus()
        await keyboard(KEY_TAB)
        check(lab.find_child("GraphicsDetails_ambient_occlusion",true,false).has_focus()
            and compare.focus_mode == Control.FOCUS_NONE,"Tab skips unavailable reset and comparison actions")
        slider.grab_focus()
        await keyboard(KEY_END)
        await keyboard(KEY_HOME)
        await keyboard(KEY_TAB)
        check(slider.value == 0 and reset.has_focus(),"Plain Home adjusts the slider and Tab reaches its enabled Reset")
        compare.grab_focus()
        await keyboard(KEY_ENTER)
        check(game.stage.preview_preset and toggle.focus_mode == Control.FOCUS_NONE and reset.focus_mode == Control.FOCUS_NONE
            and lab.find_child("GraphicsReset",true,false).focus_mode == Control.FOCUS_NONE,
            "Compare removes locked switches and resets from keyboard navigation")
        await keyboard(KEY_ENTER)
        reset.grab_focus()
        await keyboard(KEY_ENTER)
        check(toggle.has_focus() and reset.focus_mode == Control.FOCUS_NONE,"Reset restores focus to the enabled switch")
        await chord(KEY_HOME,CTRL)
        check(not game.graphics_lab and not game.mode,"Ctrl + Home closes live preview from a focused control")
        if game.graphics_lab: await keyboard(KEY_ESCAPE)
    model.assign("graphics_lab",previous)


func _restored() -> void:
    var model: Bindings = space.keys.bindings
    var palette = space.palette
    check(model.prefix==ALT and not model.hint("stats") and model.hint("bag")=="U","Fresh process restores unassigned and custom keys")
    check(model.hint("graphics_lab") == "F6","Fresh process restores the live preview shortcut")
    await chord(KEY_SEMICOLON,ALT)
    if not await tap_named(palette,"ResetKeybindings"): return
    if not await tap_named(palette,"ConfirmKeyReset"): return
    check(model.prefix==SUPER and model.hint("keys")=="Win + K" and model.hint("stats")=="F9","Global restore includes Super and unassigned actions")
    check(model.hint("graphics_lab") == "F7","Global restore returns live preview to F7")
    if not await tap_named(palette,"Bind_stats"): return
    var fullscreen: bool = game.windows.is_fullscreen()
    await keyboard(KEY_F11)
    check(palette.editor.recording() and fullscreen == game.windows.is_fullscreen(),"Recording F11 never toggles the outer window")
    if not await tap_named(palette,"ReplaceBinding"): return
    check(model.hint("stats")=="F11" and not model.hint("fullscreen") and fullscreen == game.windows.is_fullscreen(),
        "Pointer confirmation reassigns F11 without invoking it")
    if not await tap_named(palette,"ResetKeybindings"): return
    if not await tap_named(palette,"ConfirmKeyReset"): return
    if not await tap_named(palette,"Super"+str(ALIAS)): return
    await keyboard(KEY_ESCAPE)
    await chord(KEY_K,ALIAS)
    check(palette.visible,"Ctrl + left Alt can act as Super")
    if not await tap_named(palette,"Super"+str(CTRL)): return
    await keyboard(KEY_ESCAPE)
    await chord(KEY_K,CTRL)
    check(palette.visible,"Ctrl can act as Super")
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
    check(game.mode=="settings" and game.args.get("category")=="system","Back from Computer settings selects System")
    await keyboard(KEY_ESCAPE)
    check(not game.mode,"Escape from Settings returns to the island for the next desktop shortcut")
    await chord(KEY_B,SUPER | CTRL)
    check(game.mode=="connections" and game.modules.options.connections._radio=="bluetooth","Bluetooth shortcut selects the correct radio")
    await keyboard(KEY_ESCAPE)
    check(game.mode=="settings" and game.args.get("category")=="connectivity","Back from Bluetooth selects Connectivity")
    await keyboard(KEY_ESCAPE)
    await chord(KEY_SPACE)
    check(game.mode=="quick_find","Restored Win + Space launches")
    await keyboard(KEY_ESCAPE)
    model.restore()
