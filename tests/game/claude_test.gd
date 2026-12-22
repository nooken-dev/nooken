extends "res://qa/managed_windows.gd"
## Exercise the game picker with real Wayland terminals and a disposable CLI.

func run_desks():
    if OS.get_environment("CLAUDE_CONFIG_DIR") != output.path_join("profile") \
            or OS.get_environment("HOME") != output.path_join("home"):
        check(false,"Disposable Claude profile required")
        return
    game.force_input = true
    var tokens := []
    for action in ["new","resume"]:
        space.pick(computer_profile("shore"))
        if not await tap_named(desk.controls.root,"LaunchClaude"): return
        if action=="new":
            var history := desk.controls.root.find_child("ClaudeHistory",true,false) as Button
            check(history and history.is_visible_in_tree(),"Chat history has a separate destination")
            if not await tap_named(desk.controls.root,"ClaudeBack"): return
            if not await tap_named(desk.controls.root,"LaunchClaude"): return
            if not await tap_named(desk.controls.root,"ClaudeTerminal"): return
        else:
            space.launch("claude",computer_profile("shore"),true,desk.selected,{"external":true,"resume":true})
        var slot := await ready_slot("claude",computer_profile("shore"))
        if slot < 0: return
        var info: Dictionary = feeds.info(slot)
        var deadline := Time.get_ticks_msec()+4500
        while Time.get_ticks_msec()<deadline and (not info.has("agent_activity") or not FileAccess.file_exists(output.path_join(action))):
            await pause(.08)
            info = feeds.info(slot)
        check(FileAccess.get_file_as_string(output.path_join(action))==space.sessions.folder(computer_profile("shore")),action+" uses the configured project and profile")
        check(info.title=="Claude Code" and not info.token in tokens,"Claude has its own titled window")
        tokens.append(info.token)
        var workers: Array = info.get("agent_activity",{}).get("workers",[])
        check(workers.size()==2 and workers[0].activity=="think" and workers[1].activity=="read" and workers[1].parent==workers[0].id,"Parent and subagent report independently")
        check(not JSON.stringify(info).contains("private fixture"),"Prompt stays in Claude")
        await pause(.35)
        var count := 0
        for work in game.modules.crew.workers.values():
            if work.token==info.token: count+=1
        check(count==2,"Both visitors are linked to this terminal")
    check(FileAccess.get_file_as_string(output.path_join("profile/settings.json"))=="{}","Settings preserved")
