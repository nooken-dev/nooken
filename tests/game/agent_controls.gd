extends "res://qa/managed_windows.gd"
## Run the real stdio adapter alongside the entire Linux game. The running
## player's session cannot be selected: tests have a fresh private runtime.
func run_desks():
    var runtime := OS.get_environment("NOOKEN_MCP_TEST_ROOT")
    var driver := OS.get_environment("NOOKEN_MCP_TEST_SCRIPT")
    if not runtime.begins_with("/tmp/nooken-ui.") or runtime.get_base_dir()!="/tmp" or not FileAccess.file_exists(driver):
        check(false,"Only run via --test-controls")
        return
    var original := OS.get_environment("XDG_RUNTIME_DIR")
    OS.set_environment("XDG_RUNTIME_DIR",runtime)
    var bridge = load("res://desktop/agent_bridge.gd").new()
    game.add_child(bridge)
    bridge.setup(game)
    check(bridge.inbox != null and game.modules.has("agent_access"),"Private test bridge ready")
    if not bridge.inbox: return
    var access = game.modules.agent_access
    check(access.enabled and not access.engine_logs,"Panel controls start allowed and engine logs start off")
    var patch := runtime.path_join("agent-tools.toml")
    _setting(patch,false)
    await pause(1.5)
    check(bridge.inbox == null,"Saving game.session.agent_tools_enabled = false closes the agent inbox")
    _setting(patch,true)
    await pause(1.5)
    check(bridge.inbox != null,"Saving the same setting to true reopens the agent inbox")
    if not bridge.inbox: return
    var pid := OS.create_process("/usr/bin/python3",["-I","-B",driver])
    check(pid>0,"Start MCP client")
    var deadline := Time.get_ticks_msec()+80000
    var finished := false
    while pid>0 and Time.get_ticks_msec()<deadline:
        if FileAccess.file_exists(runtime+"/completed"):
            finished=true
            break
        if not OS.is_process_running(pid): break
        if FileAccess.file_exists(runtime+"/checkpoint"):
            var marker := FileAccess.get_file_as_string(runtime+"/checkpoint")
            await pause(.32)
            match marker:
                "rain":
                    var weather = game.stage.weather
                    check(game.wall_clock_mode=="Day" and weather.mode=="Rain","MCP switched from snowy night to rainy day")
                    check(weather._drops and weather._drops.visible and weather._ripples.visible,"Rain and water ripples are active in the renderer")
                    check(db.prefs("settings").get("weather")=="Rain","Rain persisted to the real test island index")
                    check(feeds.active>=0 and feeds.info(feeds.active).kind=="calculator","Setting rain preserves application focus")
                    await keyboard(KEY_7)
                "world":
                    check(not desk.is_focused() and game.stage.weather.mode=="Rain","Island weather after leaving work")
                    await shot("mcp-weather")
                "access":
                    check(game.mode=="agent_access","Agent can show the access panel")
                    check(access.enabled,"Panel access is allowed without a player action")
                    await shot("mcp-access")
                "settings":
                    check(game.mode=="settings" and game.stage.weather.mode=="Snow","Widget automation uses the real weather button")
                    await shot("mcp-settings")
                "revoke":
                    if await tap_named(game.ui,"TogglePanelAccess"):check(not game.modules.agent_access.enabled,"Player can revoke panel access")
                _:check(false,"Unknown MCP test checkpoint")
            DirAccess.remove_absolute(runtime+"/checkpoint")
        await pause(.05)
    check(finished,"All live stdio MCP checks completed")
    if not finished and pid>0 and OS.is_process_running(pid): OS.kill(pid)
    if game.mode:game.close_all()
    desk.leave()
    if bridge.inbox: bridge.inbox.close_inbox()
    bridge.queue_free()
    OS.set_environment("XDG_RUNTIME_DIR",original)
    for file in ["checkpoint","completed","agent-tools.toml"]: DirAccess.remove_absolute(runtime.path_join(file))
    DirAccess.remove_absolute(runtime)


func _setting(path: String, enabled: bool) -> void:
    var text := "[game.session]\nagent_tools_enabled = %s\n" % ("true" if enabled else "false")
    var next := path + ".new"
    var file := FileAccess.open(next,FileAccess.WRITE)
    file.store_string(text)
    file.close()
    DirAccess.rename_absolute(next,path)
