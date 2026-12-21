extends "res://qa/ui_test.gd"
## Run headless in a disposable profile. PUFFIN_WAYLAND_QA also enables
## the real nested app check, using a local calculator with no account.
const AV = preload("res://plugins/bundled/meetings/av.gd")
const Kit = preload("res://plugins/bundled/meetings/kit.gd")
const TV := "fixture_tv"
var av := AV.new()
var fixture: Dictionary
var panel: MeshInstance3D
var updates := 0


func until(condition: Callable) -> bool:
    var deadline := Time.get_ticks_msec() + 6500
    while Time.get_ticks_msec() < deadline:
        if condition.call():
            return true
        await process_frame
    return false


func present(id: String) -> void:
    updates += 1
    Kit.display(fixture.stage.nodes[id], av.texture(id))


func exercise():
    await boot()
    var screen := Kit.make("meeting_tv")
    game.add_child(screen)
    panel = screen.get_node("Screen")
    # Isolate the TV from the saved island. Use the game's actual imported
    # asset, decoder, mixer, compositor and monitor assignments.
    var items: Dictionary = db.objects.duplicate()
    items[TV] = {"kind":"meeting_tv", "holder":""}
    fixture = {"db":{"objects":items, "native":db.native}, "stage":{"nodes":{TV:screen}},
        "feeds":game.feeds, "monitors":game.monitors, "modules":game.modules, "sound":game.sound,
        "qa_path":game.qa_path, "work_focus":{"active":false}, "mode":""}
    game.add_child(av)
    av.setup(fixture)
    av.changed.connect(present)
    var media = game.modules.media
    var tape: Dictionary = db.objects.gift_tape
    check(av.play_video("wireless", tape) != "", "Reject an invalid destination")
    check(av.play_video(TV, db.objects.gift_record) != "", "Reject an audio recording")
    check(av.play_video(TV, {"id":tape.id, "asset":"other"}) != "", "Reject a substituted asset")
    check(not av.play_video(TV, tape), "Open an imported movie")
    check(await until(func(): return av.texture(TV) != null), "Decode the first frame")
    var first := av.texture(TV)
    check(first and first.get_width() == 1280 and panel.material_override.get_shader_parameter("artwork") == first,
        "The 3D meeting TV samples the HD movie texture")
    check(await until(func(): return media.native("status").get("position", 0.) > .45), "Movie time advances")
    check(updates == 2 and av.texture(TV) == first, "Subsequent frames reuse the texture")
    check(tape.holder == "bag" and not media.device and game.sound.file_audio, "Keep the tape in place and quiet the score")
    av.toggle_pause(TV)
    check(await until(func(): return media.native("status").get("paused", false)), "Pause reaches the decoder")
    check(av.paused(TV) and not av.playing(TV) and av.video(TV) == tape.id, "Keep the paused source")
    av.toggle_pause(TV)
    check(await until(func(): return not media.native("status").get("paused", true)), "Resume reaches the decoder")
    fixture.work_focus.active = true
    check(await until(func(): return media.native("status").get("paused", false)), "Focus pauses the movie")
    fixture.work_focus.active = false
    check(await until(func(): return not media.native("status").get("paused", true)), "Leaving Focus resumes it")
    items[TV].holder = "bag"
    check(await until(func(): return not av.source(TV)), "Packing the TV stops playback")
    check(not panel.material_override and media.native("status").state == "idle" and not game.sound.file_audio,
        "Release the picture, decoder and sound mix")
    items[TV].holder = ""
    check(not av.play_video(TV, tape), "Restart the TV for a decoder handoff")
    game.equip("gift_record")
    game.use("wireless")
    check(await until(func(): return not av.source(TV) and media.ready()), "The stereo can take over the decoder")
    check(av.play_video(TV, tape) != "" and media.source == "gift_record" and game.sound.file_audio,
        "Do not interrupt a recording on another device")
    media._eject()
    if game.feeds.nested and OS.get_environment("PUFFIN_WAYLAND_QA").is_absolute_path():
        await live_window()
    await done()


func live_window() -> void:
    var desk = game.monitors
    desk.prepare_screens()
    check(desk.workspace.launch("calculator", desk.workspace.computer), "Launch a private Wayland calculator")
    if not await until(func(): return not av.windows().is_empty()):
        check(false, "Receive the calculator texture")
        return
    var window: Dictionary = av.windows()[0]
    var slot: int = window.screen - 1
    var info: Dictionary = game.feeds.info(slot)
    check(window.id == str(info.token).sha256_text().left(24) and not window.has("token") and not window.has("title"),
        "Use the workspace ID and omit native handles and titles")
    check(not av.bind_window(TV, window.id) and av.texture(TV) == game.feeds.texture(slot),
        "The TV borrows the compositor texture directly")
    fixture.mode = "camera"
    check(await until(func(): return not panel.material_override), "Camera mode masks the private app")
    fixture.mode = ""
    check(await until(func(): return panel.material_override != null), "The live picture returns")
    var token: String = info.token
    info.token = "replacement"
    check(not av.texture(TV), "A reused monitor slot cannot expose another client")
    info.token = token
    desk.workspace.minimize(slot)
    check(await until(func(): return not av.source(TV) and not panel.material_override), "Minimizing clears the picture")
    check(av.bind_window(TV, window.id) != "", "A stale handle cannot revive a hidden app")
    game.feeds.close_app(slot)
