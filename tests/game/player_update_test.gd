extends "res://qa/settings_test.gd"
## Run through scripts/launch/play.sh with isolated XDG directories and an update on main.

var _expected := OS.get_environment("NOOKEN_EXPECTED_REVISION")
var _method := OS.get_environment("NOOKEN_TEST_UPDATE_METHOD")


func _wait_for_state(state: String, seconds: float) -> bool:
    var update = game.modules.options.player_update
    var deadline := Time.get_ticks_msec() + int(seconds * 1000)
    while Time.get_ticks_msec() < deadline:
        if not update.working() and update.state == state: return true
        if not update.working() and update.state == "error":
            print("Update error: ",update.problem)
            return false
        await create_timer(.1).timeout
    print("Update timed out in state ",update.state)
    return false


func exercise() -> void:
    var profile := profile_root().path_join("update-roundtrip")
    await boot(profile)
    game.open("settings",{"category":"system"})
    await create_timer(.5).timeout
    var running := OS.get_environment("NOOKEN_BUILD_REVISION")
    check(_control("GameVersion").text.ends_with(running.left(7) + "/dev"),"Settings displays the running commit")
    if running == _expected:
        check(db.settings.lighting == "Night","The player reopened the same island after restarting")
        await _press("CheckGameUpdate")
        check(await _wait_for_state("current",45),"The updated game sees the latest commit on GitHub main")
        await create_timer(1.2).timeout
        await done()
        return
    db.settings.lighting = "Night"
    await _press("CheckGameUpdate")
    var available := await _wait_for_state("available",45)
    check(available and game.modules.options.player_update.target == _expected,"System found the expected commit on GitHub main")
    if not available:
        await done()
        return
    await _press("BuildGameUpdate" if _method == "client" else "DownloadGameUpdate")
    var ready := await _wait_for_state("ready",2400)
    check(ready,"The selected ZIP was verified, prepared and boot-tested")
    if not ready:
        await done()
        return
    check(_control("GameVersion").text.ends_with(running.left(7) + "/dev"),"The old revision remains active until restart")
    await _press("RestartForUpdate")
    check(game.mode == "confirm_quit" and _control("ApproveQuit").text == "Save and restart","Restart requires confirmation")
    await _press("CancelQuit")
    await create_timer(.4).timeout
    check(game.mode == "settings" and game.args.category == "system","Cancel returns to System")
    await _press("RestartForUpdate")
    if failures:
        await done()
        return
    print("Update pre-restart checks ",checks," issues ",failures)
    await _press("ApproveQuit")
