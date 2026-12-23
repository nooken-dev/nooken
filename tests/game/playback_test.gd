extends "res://qa/ui_test.gd"
## Native transport test. Every run gets a separate profile, FFmpeg creates
## the movie fixture locally and mpv opens the null audio output in QA.
var SCRATCH := ProjectSettings.globalize_path("res://../target/playback").simplify_path()+"/"
var media
var profile := ""
var prefix := ""


func exercise():
    profile = profile_root(SCRATCH).path_join("profiles/run-" + str(Time.get_ticks_usec()) + "-" + str(randi()))
    DirAccess.make_dir_recursive_absolute(profile)
    DirAccess.make_dir_recursive_absolute(SCRATCH.path_join("captures"))
    await boot(profile)
    prepare_pockets(["gift_tape","gift_record"])
    media = game.modules.media
    prefix = "compact-" if root.size.x <= 1100 else ""
    if not await prepare():
        await done()
        return
    game.equip("gift_tape")
    game.use("telly")
    var loaded := await active("gift_tape")
    check(loaded, "Opening the assigned TV renders the island film")
    if not loaded:
        printerr("Decoder ", media.player)
        await done()
        return
    await transport()
    await collection()
    await tracks()
    await floating()
    await stereo()
    await errors()
    await done()


func text_asset(name: String, text: String) -> String:
    var path := profile.path_join(name)
    var out := FileAccess.open(path, FileAccess.WRITE)
    out.store_string(text)
    out.close()
    return path


func prepare() -> bool:
    var source := profile.path_join("The morning ferry.mkv")
    var lyrics := text_asset("English.srt", "1\n00:00:00,100 --> 00:00:11,950\nThe ferry is here.\n")
    var custom := text_asset("Pier captions.vtt", "WEBVTT\n\n00:00.100 --> 00:11.950\nSee you at the pier!\n")
    var tags := text_asset("chapters.txt", ";FFMETADATA1\ntitle=The morning ferry\nartist=The Islanders\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=5000\ntitle=Harbour\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=5000\nEND=12000\ntitle=Departure\n")
    var args := PackedStringArray([
        "-nostdin", "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "color=c=0x256979:s=640x360:r=24",
        "-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=44100",
        "-i", lyrics, "-f", "ffmetadata", "-i", tags,
        "-map", "0:v", "-map", "1:a", "-map", "1:a", "-map", "2:s",
        "-map_metadata", "3", "-map_chapters", "3", "-metadata:s:a:0", "title=Original",
        "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=jpn",
        "-metadata:s:a:1", "title=Commentary", "-metadata:s:s:0", "language=eng",
        "-t", "12", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-c:s", "srt", source])
    var out := []
    var status := OS.execute("ffmpeg", args, out, true, false)
    check(status == 0, "Create silent film, two voices, subtitles and chapters with FFmpeg")
    if status:
        printerr(out)
        return false
    var song := profile.path_join("Welcome/Tidepool.ogg")
    var failed := text_asset("Unreadable.mp4", "This is an invalid film used to verify error handling.")
    for item in [
        ["ferry", source, "bag", ""],
        ["archived", source, "trunk", "A second recording with a very long name from the old boathouse by the ferry terminal.mkv"],
        ["private_copy", source, "evening", "Other TV"],
        ["singles", song, "pocket_usb", "Seashells.ogg"],
        ["captions", custom, "pocket_usb", ""],
        ["bad_film", failed, "bag", ""]
    ]:
        var delivered := {}
        game.service.request("import", {"path":item[1]}, func(data): delivered.merge(data))
        if not await until(func(): return not delivered.is_empty()):
            check(false, "Media import timed out " + item[0])
            return false
        if delivered.has("error"):
            check(false, "Import fixture " + item[0] + " " + delivered.error)
            return false
        var prop: Dictionary = db.file_item(delivered)
        prop.id = item[0]
        if item[3]:
            prop.name = item[3]
        var issue: String = db.change({"put":[db.at_slot(prop, item[2])]})
        check(issue.is_empty(), "Place fixture " + item[0] + " in " + item[2] + " " + issue)
        if issue:
            return false
    return true


func until(condition: Callable, timeout := 4000) -> bool:
    var limit := Time.get_ticks_msec() + timeout
    while Time.get_ticks_msec() < limit:
        if condition.call():
            return true
        await process_frame
    return false


func active(id: String) -> bool:
    return await until(func(): return media.source == id and media.ready() and not media.player.seeking and (not media.is_movie or media.frame_count > 1), 6500)


func paused() -> bool:
    if not media.waiting():
        media.pause()
    return await until(func(): return media.player.get("paused", false) and not media.player.seeking)


func at(second: float, margin := .14) -> bool:
    return await until(func(): return media.ready() and not media.player.seeking and absf(media.player.position - second) < margin)


func control(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func press(id: String):
    await process_frame
    var item := control(id)
    if not item or not item.is_visible_in_tree():
        check(false, "Missing control " + id)
        return
    var parent := item.get_parent()
    while parent:
        if parent is ScrollContainer:
            parent.ensure_control_visible(item)
        parent = parent.get_parent()
    await process_frame
    await click(item)
    await process_frame


func snap(tag: String, native_window: Window = null) -> void:
    await create_timer(.25).timeout
    await RenderingServer.frame_post_draw
    var window: Window = native_window if native_window else root
    var image := window.get_texture().get_image()
    image.save_png(SCRATCH.path_join("captures/" + prefix + tag + ".png"))
    var tree: Node = window if native_window else game.ui.overlay
    var size: Vector2 = Vector2(window.size) if native_window else game.ui.screen.size
    var bounds := Rect2(Vector2.ZERO, size).grow(2.)
    var bad := []
    for c in tree.find_children("*", "Control", true, false):
        if not c.is_visible_in_tree() or not (c is Label or c is Button or c is HSlider):
            continue
        var extent: Rect2 = c.get_global_rect()
        var parent: Node = c.get_parent()
        while parent:
            if parent is ScrollContainer:
                extent = extent.intersection(parent.get_global_rect())
            parent = parent.get_parent()
        if extent.has_area() and not bounds.encloses(extent):
            bad.append([c.name, extent])
    check(not bad, "%s controls fit in the window %s" % [tag, bad])


func transport():
    check(media.frame.get_width() == 1920, "Focus video at 1080p")
    await keyboard(KEY_SPACE)
    check(await paused(), "Pause a running movie")
    await snap("transport")
    await keyboard(KEY_UP)
    check(await until(func(): return media.player.volume == 59.), "Volume reaches native player")
    await press("PlaybackMute")
    check(await until(func(): return media.player.volume == .0), "Mute button")
    await keyboard(KEY_M)
    check(await until(func(): return media.player.volume == 59.), "Unmute restores previous volume")
    await keyboard(KEY_5)
    check(await at(media.length() * .5), "Digit jumps to the requested fraction")
    await keyboard(KEY_HOME)
    check(await at(.0), "Home rewinds")
    await keyboard(KEY_L)
    check(await at(10.), "Ten-second keyboard seek")
    var rail := control("PlaybackTimeline")
    var rect := rail.get_global_rect()
    await hit(rect.position + rect.size * Vector2(.33, .5))
    check(await at(media.length() * .33, .24), "Timeline click seeks")
    await press("PlaybackSpeed")
    await press("Rate5")
    check(await until(func(): return is_equal_approx(media.player.speed, 1.75)), "Speed sheet updates decoder")
    await press("RepeatChoice")
    check(media.repeat and db.settings.repeat, "Repeat state follows the recording")
    await press("ResumeChoice")
    check(not media.resume, "Disable remembered positions")
    await press("ResumeChoice")
    check(media.resume, "Enable remembered positions")
    await snap("playback-settings")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "cinema" and not media.panels.visible(), "Escape closes only the sheet")
    await keyboard(KEY_R)
    await keyboard(KEY_COMMA)
    check(await until(func(): return is_equal_approx(media.player.speed, 1.5) and not media.repeat), "Keyboard speed and repeat")
    var ctrl := InputEventKey.new()
    ctrl.keycode = KEY_L
    ctrl.ctrl_pressed = true
    check(not media.shortcut(ctrl), "Player preserves app shortcuts")
    media.seek(5.45)
    check(await at(5.45), "Prepare resume point")
    await create_timer(.4).timeout
    check(db.prefs("settings").get("volume") == 59. and db.prefs("settings").get("tape_rate") == 1.5, "Volume and tape rate persisted")


func collection():
    await press("PlaybackQueue")
    check(media.panels.visible(), "Open the tape collection without leaving the movie")
    check(not control("Play_private_copy") and not control("Play_singles"), "Other TVs and incompatible records are excluded")
    await press("TabBag")
    check(control("Queue_ferry") != null and not control("Queue_archived"), "Pockets only")
    await press("Queue_ferry")
    await press("TabAll")
    await snap("collection")
    var input := control("PlaybackSearch") as LineEdit
    if input:
        input.grab_focus()
        input.text = "boathouse"
        input.text_changed.emit(input.text)
        await process_frame
        check(control("Play_archived") != null and not control("Play_ferry"), "Filter collection using the entire recording name")
        var key := InputEventKey.new()
        key.keycode = KEY_M
        check(not media.shortcut(key), "Typing in search does not mute the film")
    await press("Queue_archived")
    check(db.objects.archived.holder == "trunk" and db.objects.ferry.holder == "bag", "Queuing leaves both files in place")
    await press("TabQueue")
    await press("First_archived")
    check(media.deck.queue == ["archived", "ferry"], "Reorder queued movies")
    await snap("up-next")
    var stored = db.prefs("journal").get("decks", {}).get("telly", {}).get("next", [])
    check(stored.size() == 2 and stored[0].id == "archived", "TV remembers its queue")
    await press("Remove_archived")
    check(media.deck.queue == ["ferry"], "Remove a planned item")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_N)
    check(await active("ferry"), "Next loads an imported MKV")
    check(db.objects.gift_tape.holder == "bag" and db.objects.ferry.holder == "telly", "Current tape returned to pockets in one swap")
    check(absf(db.prefs("journal").positions.get("gift_tape", 0.) - 5.45) < .16, "Store last paused frame per tape")
    await keyboard(KEY_B)
    check(await active("gift_tape"), "Previous restores the prior item")
    check(media.player.position >= 5.25 and media.player.position < 6.8, "Previous resumes at remembered timestamp")
    check(media.deck.queue == ["ferry"], "Next returns to interrupted movie")
    await press("PlaybackNext")
    check(await active("ferry"), "Next button reopens interrupted recording")
    check(await paused(), "Pause imported film")
    media.seek(3.)
    check(await at(3.), "Seek to an active subtitle cue")


func tracks():
    await press("PlaybackTracks")
    check(media.tracks("audio").size() == 2 and media.tracks("sub").size() == 1, "Enumerate embedded audio and subtitle tracks")
    await press("Track_subtitle1")
    check(await until(func(): return media.player.subtitle == 1), "Select embedded captions")
    await press("TabAudio")
    await press("Track_audio2")
    check(await until(func(): return media.player.audio == 2), "Switch audio streams")
    await snap("audio-tracks")
    await press("TabChapters")
    await press("Chapter_1")
    check(await at(5.), "Jump to chapter by title")
    await press("PlaybackTracks")
    await press("Attach_captions")
    check(await until(func(): return media.player.sidecar == db.objects.captions.asset), "Attach an imported WebVTT caption file")
    check(db.objects.captions.holder == "pocket_usb", "Caption file stays on its USB drive")
    await press("CaptionLater")
    check(await until(func(): return media.player.delay == .25), "Adjust caption timing")
    await press("LargeText")
    check(media.large_text, "Increase caption size")
    await snap("caption-sheet")
    await press("PlaybackMute")
    check(media.panels.visible() and media.gain == .0, "Transport stays usable beside the settings sheet")
    await press("PlaybackMute")
    var actual: Rect2 = media.controls.view.get_global_rect()
    var settings: Rect2 = media.panels.stack.get_parent().get_global_rect()
    check(not actual.intersects(settings), "All caption pixels fit beside the settings sheet")
    await keyboard(KEY_ESCAPE)
    await snap("captions-visible")
    var bar := control("PlaybackTimeline") as HSlider
    var hover := InputEventMouseMotion.new()
    hover.position = bar.size * Vector2(.8, .5)
    bar.gui_input.emit(hover)
    await process_frame
    var cue := control("PlaybackCue") as Label
    check(cue and cue.is_visible_in_tree() and "Departure" in cue.text and "0:09" in cue.text, "Timeline hover previews chapter and time")
    await snap("chapter-cue")
    bar.mouse_exited.emit()
    check(is_equal_approx(media.controls.view.size.x, game.ui.screen.size.x), "Closing settings restores the full picture")
    await keyboard(KEY_C)
    check(await until(func(): return media.player.subtitle == 0), "Keyboard hides captions")
    await keyboard(KEY_C)
    check(await until(func(): return media.player.sidecar == db.objects.captions.asset), "Keyboard restores last selection")
    await create_timer(.6).timeout
    var choice: Dictionary = db.prefs("journal").get("media_tracks", {}).get("ferry", {})
    check(choice.get("audio") == 2 and choice.get("delay") == .25 and choice.get("sidecar") == db.objects.captions.asset,
        "Save soundtrack and caption preferences with the tape")
    check(not media.deck.reserve("archived"), "Reserve an item in a case")
    check(not db.transfer("archived", "pocket_usb") and not media.deck.queue, "Moving the reservation cancels that planned move")
    check(not media.deck.reserve("archived"), "Reserve the item in its new location")
    await press("PlaybackRepeat")
    media.seek(media.length() - .45)
    check(await at(media.length() - .45), "Ready to repeat")
    media.pause()
    check(await until(func(): return media.player.position < 2. and media.player.position > .1 and not media.waiting()), "Repeat restarts before consuming Up next")
    check(media.source == "ferry" and media.deck.queue == ["archived"], "Loop keeps its reservation")
    await keyboard(KEY_R)


func float_key(key: Key):
    var event := InputEventKey.new()
    event.pressed = true
    event.keycode = key
    media.pip_window.window_input.emit(event)
    await process_frame


func floating():
    await press("PlaybackPopout")
    check(media.pip_visible and not game.mode, "Move active player into a floating window")
    if not media.pip_visible:
        return
    var window: Window = media.pip_window
    await float_key(KEY_SPACE)
    check(await paused(), "Native floating keyboard controls")
    await float_key(KEY_M)
    check(await until(func(): return media.player.volume == .0), "Mute from floating window")
    await float_key(KEY_M)
    window.size = Vector2i(318, 224)
    await snap("pip-small", window)
    check(media.frame.get_width() == 640, "Small floating player uses a lighter texture")
    window.size = Vector2i(860, 546)
    check(await until(func(): return media.frame.get_width() == 1280), "Larger PiP restores HD without restarting")
    await snap("pip-wide", window)
    await float_key(KEY_5)
    check(await at(media.length() * .5), "Floating keyboard seeks")
    game.open("bag")
    media.seek(media.length() - .38)
    await at(media.length() - .38)
    media.pause()
    check(await active("archived"), "EOF starts Up next while working in another app")
    check(media.pip_visible and game.mode == "bag" and window.title.contains("recording"), "Background swap keeps PiP and the user's focus")
    check(db.objects.ferry.holder == "bag" and db.objects.archived.holder == "telly", "Auto advance physically loads the reserved tape")
    check(not db.prefs("journal").positions.has("ferry"), "A completed recording starts at the beginning next time")
    await float_key(KEY_B)
    check(await active("ferry"), "Previous in PiP")
    check(media.player.audio == 2 and media.player.delay == .25 and media.player.sidecar == db.objects.captions.asset, "Reopening restores the soundtrack and caption file")
    await float_key(KEY_P)
    check(game.mode == "cinema" and not media.pip_visible, "Return to cinema without stopping playback")
    await press("PlaybackEject")
    check(not media.source and db.objects.ferry.holder == "bag", "Eject while a queued item is pending")
    check(db.objects.archived.holder == "bag", "Eject never loads the next recording")


func stereo():
    game.equip("gift_record")
    game.use("wireless")
    check(await active("gift_record"), "The bundled record plays on a stereo")
    check(media.frame_count == 0 and not media.frame, "Audio-only playback does not allocate video frames")
    check(is_equal_approx(media.rate, 1.) and media.gain == 59., "Records keep a separate playback rate with shared volume")
    check(media.deck.queue.is_empty(), "Stereo has an independent queue")
    await press("PlaybackQueue")
    await press("Queue_singles")
    await keyboard(KEY_ESCAPE)
    check(media.deck.queue == ["singles"], "Queue a record from USB")
    await snap("turntable")
    await press("SwitchRecord")
    var search := control("PlaybackSearch") as LineEdit
    check(media.panels.tab == "all" and search and search.visible, "Switch record opens the whole collection")
    if search:
        search.grab_focus()
        search.text = "Seashells"
        search.text_changed.emit(search.text)
    media.seek(media.length() - .35)
    check(await active("singles") and db.objects.singles.holder == "wireless", "Next loads the radio from USB")
    check(media.panels.visible() and is_instance_valid(search) and search.text == "Seashells" and search.has_focus(), "Automatic swaps preserve the open search")
    await keyboard(KEY_ESCAPE)
    check(db.objects.gift_record.holder == "bag", "Stereo ejects the previous record")
    check(not db.transfer("wireless", "bag"), "Put the radio into pockets")
    check(await until(func(): return not media.device and not game.mode), "Taking the player stops playback safely")


func errors():
    game.open("media")
    await snap("devices")
    media.browse("telly")
    await press("Play_bad_film")
    check(await until(func(): return media.player.has("error")), "Unreadable file reports an error")
    await press("PlaybackEject")
    check(db.objects.bad_film.holder == "bag" and not media.device, "Failed recordings can still be ejected")
    game.equip("gift_tape")
    game.use("telly")
    check(await active("gift_tape"), "Valid movie recovers after invalid file")
    check(media.deck.queue == ["archived"], "TV restores its own valid queue")
    await press("PlaybackQueue")
    await press("ClearQueue")
    check(not media.deck.queue and db.objects.archived.holder == "bag", "Clear queue without moving files")
    await keyboard(KEY_ESCAPE)
    media.seek(6.2)
    media._eject()
    check(absf(db.prefs("journal").positions.get("gift_tape", .0) - 6.2) < .02, "Eject immediately after a seek retains the requested frame")
