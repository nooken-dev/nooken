extends "res://qa/ui_test.gd"
## Native app integration smoke test. Only Godot events are injected.
## The fixture never opens a device, shell or remote project.
var DEST := ProjectSettings.globalize_path("res://../target/options").simplify_path()+"/"
var opts
var prefix := ""
var area := Vector2.ZERO


func exercise() -> void:
    var args := OS.get_cmdline_user_args()
    DirAccess.make_dir_recursive_absolute(DEST)
    var folder := profile_root(DEST).path_join("profile-" + str(Time.get_ticks_usec()) + str(randi()))
    if args.has("restore"):
        var prior := FileAccess.get_file_as_string(DEST + "last-profile.txt").strip_edges()
        if not prior.begins_with("profile-") or not prior.is_valid_filename():
            printerr("Run the first pass before restoring its test profile.")
            quit(1)
            return
        folder = profile_root(DEST).path_join(prior)
    await boot(folder)
    if not args.has("restore"):prepare_pockets()
    opts = game.modules.get("options")
    check(opts != null, "Install settings, guide, camera and outfits")
    if not opts:
        await done()
        return
    area = game.ui.screen.size
    if root.size.x <= 1100:
        prefix = "compact-"
    print("Screen ", root.size, " canvas ", area, " on ", folder)
    if args.has("restore"):
        await restored()
        await done()
        return
    var mark := FileAccess.open(DEST + "last-profile.txt", FileAccess.WRITE)
    mark.store_string(folder.get_file())
    mark.close()
    await preferences()
    await guide()
    await outfits()
    await camera_mode()
    await exit_dialog()


func capture(tag: String) -> void:
    await create_timer(.33).timeout
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    image.save_png(DEST + prefix + tag + ".png")
    _layout(tag)


func _layout(tag: String) -> void:
    var bounds := Rect2(Vector2.ZERO, area).grow(2.)
    var clipped := []
    for c in game.ui.overlay.find_children("*", "Control", true, false):
        if c.is_visible_in_tree() and (c is Label or c is Button or c is HSlider):
            var rect: Rect2 = c.get_global_rect()
            var parent: Node = c.get_parent()
            while parent:
                if parent is ScrollContainer:
                    var view: Rect2 = parent.get_global_rect().grow(2.)
                    if rect.position.x < view.position.x or rect.end.x > view.end.x:
                        clipped.append(c.name)
                    rect = rect.intersection(view)
                parent = parent.get_parent()
            if rect.has_area() and not bounds.encloses(rect):
                clipped.append(c.name)
    check(clipped.is_empty(), "%s fits within the viewport %s" % [tag, clipped])


func control(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func press(id: String) -> void:
    var c := control(id)
    if not c:
        check(false, "Missing control " + id)
        return
    var parent := c.get_parent()
    var target := c
    while parent:
        if parent is ScrollContainer:
            await process_frame
            parent.ensure_control_visible(target)
            target = parent
            await process_frame
        parent = parent.get_parent()
    await click(c)


func drag(start: Vector2, travel: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
    for step in 6:
        var pos := start + travel * clampf((step - 1) / 3., 0., 1.)
        if step == 1 or step == 5:
            var e := InputEventMouseButton.new()
            e.position = pos
            e.global_position = pos
            e.pressed = step == 1
            e.button_index = button
            e.button_mask = (1 << (button - 1)) if e.pressed else 0
            root.push_input(e, true)
        else:
            var e := InputEventMouseMotion.new()
            e.position = pos
            e.global_position = pos
            if step > 1:
                e.relative = travel / 3.
                e.button_mask = 1 << (button - 1)
            root.push_input(e, true)
        await process_frame


func preferences() -> void:
    await keyboard(KEY_ESCAPE)
    check(game.mode == "settings", "Escape opens preferences")
    await capture("settings")
    await press("SettingsControls")
    if control("cursor1") and control("cursor0"):
        var glove := control("cursor1").find_child("ChoiceArt",true,false) as TextureRect
        check(not opts.glove.enabled and glove and glove.texture != null and glove.is_visible_in_tree(),
            "Preview the glove with the system pointer still active")
        await press("cursor1")
        check(opts.glove.enabled and db.prefs("settings").get("glove_cursor",false), "Apply and save the glove immediately")
    else:
        check(false, "Settings offers System and Glove pointers")
    await press("SettingsGraphics")
    for level in [0, 1, 3, 2]:
        await press("quality" + str(level))
        var light = game.stage.light
        var smaa: bool = level == 1 and light.integrated_scene()
        var aa: bool = root.msaa_3d == (Viewport.MSAA_DISABLED if smaa else level)
        check(light.quality == level and aa and (not smaa or root.screen_space_aa == Viewport.SCREEN_SPACE_AA_SMAA),
            "Apply anti-aliasing for preset " + str(level))
        check(control("focus").disabled == (level < 2), "Show when distance blur is available")
        check(control("cinematic").disabled == (level != 3 or not light.cinematic_supported),
            "Show when cinematic effects are available")
        if level == 3 and light.cinematic_supported:
            await press("cinematic")
            check(not light.cinematic and not db.prefs("settings").cinematic,
                "Apply and save the cinematic effects switch immediately")
    await press("SettingsEnvironment")
    for i in [1, 2, 3, 0]:
        await press("lighting" + str(i))
        check(game.wall_clock_mode == opts.LIGHTS[i] and absf(game.stage.night - game.daylight()) < .003, "Lighting " + opts.LIGHTS[i])
        if i == 2:
            await capture("settings-night")
    await press("SettingsAudio")
    for key in ["effects", "ambience", "music"]:
        var bar := control(key)
        var p := bar.get_global_rect()
        var x := {"effects":.33, "ambience":.77, "music":.58}
        await hit(Vector2(p.position.x + p.size.x * x[key], p.get_center().y))
        var amount: float = db.settings.get(key, -1.)
        check(absf(amount - x[key]) < .055 and is_equal_approx(game.sound.get("_" + key), amount), "Live mixer adjusts " + key)
    check(game.sound.placement.enabled,"Directional sound starts enabled")
    await press("directional")
    check(not game.sound.placement.enabled,"Centre the directional sounds")
    await press("SettingsGraphics")
    await press("focus")
    await press("fps")
    await press("vsync")
    check(not game.stage.light.lens.dof_blur_far_enabled and not db.settings.focus, "Disable depth of field")
    check(not db.settings.vsync and DisplayServer.window_get_vsync_mode() in [DisplayServer.VSYNC_DISABLED,DisplayServer.VSYNC_MAILBOX], "Disable VSync")
    check(control("fullscreen").text == "Off", "Reflect window state without changing the host monitor")
    await press("CloseOptions")
    var prefs: Dictionary = db.prefs("settings")
    check(prefs.fps and prefs.quality == 2 and not prefs.focus and not prefs.vsync and prefs.music > 0., "Persist display and audio")
    check(opts._fps.is_visible_in_tree() and "fps" in opts._reading.text, "Optional frame counter in game")
    await capture("frame-rate")


func guide() -> void:
    var chapters := []
    for i in opts.Guide.CHAPTERS.size():
        chapters.append(opts.Guide._topic(game,i))
    await keyboard(KEY_F1)
    check(game.mode == "help", "Open the island field guide")
    var original := ["Explore", "Files", "Build", "Work", "Media"]
    for i in original.size():
        check(opts.Guide.CHAPTERS[i].name == original[i], "Keep " + original[i] + " at its original index")
    for i in chapters.size():
        if i > 0:
            await _select_chapter(i)
        var title: String = chapters[i].name
        check(game.args.get("chapter", 0) == i and control("GuideTitle").text == chapters[i].title, "Switch to " + title)
        await capture("help" + (str(i) if i > 0 else ""))
        _guide_layout(chapters[i])
    await keyboard(KEY_RIGHT)
    check(game.args.chapter == 0, "Arrow cycles through chapters")
    await press("GuidePrevious")
    check(game.args.chapter == chapters.size() - 1, "Previous wraps to the last chapter")
    await press("GuideNext")
    check(game.args.chapter == 0, "Next wraps to the first chapter")
    await keyboard(KEY_LEFT)
    check(game.args.chapter == chapters.size() - 1, "Left arrow cycles backwards")
    await _select_chapter(1)
    await press("GuideAction")
    check(game.mode == "bag", "Guide action opens pockets")
    game.back()
    await RenderingServer.frame_post_draw
    check(game.mode == "help" and game.args.get("chapter") == 1, "Back remembers the chapter")
    game.close_all()
    # Every jump runs in the fresh QA profile. Browser panels are blank or
    # local. The guide never sends a prompt, writes a project or starts a job.
    var original_count: int = db.objects.size()
    var original_projects: int = db.projects.size()
    for i in chapters.size():
        await _guide_jump(i, chapters[i].action, "GuideAction")
        await _guide_jump(i, chapters[i].also, "GuideAlternative")
        if chapters[i].has("extra"):
            await _guide_jump(i, chapters[i].extra, "GuideExtra")
    check(game.service.running_id == 0 and not game.modules.editor.has_shell(), "Guide links leave Codex and the shell idle")
    check(db.objects.size() == original_count and db.projects.size() == original_projects, "Jump buttons open a view without automatically building or creating projects")
    # Workbench was launched by the real guide links. End its synthetic
    # session so status polling cannot overwrite the quit test’s mock flags.
    game.modules.editor.shutdown()


func _select_chapter(chapter: int) -> void:
    var index := control("GuideIndex") as OptionButton
    index.select(chapter)
    index.item_selected.emit(chapter)
    await process_frame
    await process_frame


func _guide_layout(info: Dictionary) -> void:
    var index := control("GuideIndex") as OptionButton
    var page := control("GuidePage").get_global_rect().grow(2.)
    var fit: bool = index.is_visible_in_tree() and index.item_count == opts.Guide.CHAPTERS.size() and index.text == info.name
    for i in opts.Guide.CHAPTERS.size():
        var topic: Dictionary = opts.Guide.CHAPTERS[i]
        if game.feeds.nested: topic = opts.Guide.LINUX_TOPICS.get(topic.name,topic)
        fit = fit and index.get_item_text(i) == topic.name and not index.is_item_disabled(i)
    for i in info.keys.size():
        var pair := control("GuideRow" + str(i))
        fit = fit and is_instance_valid(pair) and page.encloses(pair.get_global_rect())
    for label in control("GuidePage").find_children("*", "Label", true, false):
        fit = fit and page.encloses(label.get_global_rect()) and label.get_visible_line_count() >= label.get_line_count()
    check(fit, "All topics and full key descriptions fit · " + info.name)


func _guide_jump(index: int, route: Array, id: String) -> void:
    game.open("help", {"chapter": index}, false)
    var ready := await _stable_control(id)
    var action := control(id) as Button
    check(ready and is_instance_valid(action) and not action.disabled and action.text == route[0], "Available jump · " + route[0])
    if not action:
        game.close_all()
        return
    # The Wayland host opens separate desktop applications for these routes.
    # Exercise the real button and its bound arguments without starting an
    # external browser, editor or coding session in the UI test profile.
    if game.feeds.nested and route[1] in ["browser","editor","t3"]:
        var invoked := []
        for connection in action.pressed.get_connections():
            var target: Callable = connection.callable
            if target.get_object() == game and target.get_method() == &"open":
                action.pressed.disconnect(target)
                action.pressed.connect(invoked.append.bind(target.get_bound_arguments()))
        await press(id)
        check(invoked == [[route[1],route[2] if route.size()>2 else {}]], "Desktop guide shortcut · " + route[0])
        game.close_all()
        await RenderingServer.frame_post_draw
        return
    await press(id)
    await RenderingServer.frame_post_draw
    var expected: bool = game.mode == route[1]
    if expected and route.size() > 2:
        var args: Dictionary = route[2]
        match route[1]:
            "keypad": expected = game.modules.keypad.editing == args.get("edit", false)
            "browser":
                var browser = game.modules.browser
                if args.has("panel"):
                    expected = browser.side == args.panel
                elif args.has("paired"):
                    expected = browser.paired and game.modules.editor.paired
            "build": expected = game.builder.kind == args.kind
            "search": expected = game.modules.pockets.category == args.category
    if not expected:
        print("Expected ", route[1], " from chapter ", index, ", got ", game.mode)
    check(expected, "Guide jump · " + route[0])
    game.close_all()
    await RenderingServer.frame_post_draw


func outfits() -> void:
    game.open("style")
    await capture("style")
    var designer = opts.wardrobe
    var before: int = game.stage.player.style
    await press("outfit1")
    await press("hat4")
    await press("skin3")
    await press("hair7")
    check(designer.model.style == 1 and designer.model.skin == 3 and designer.model.hair == 7 and designer.model.hat == 4, "Portrait accepts all four appearance controls")
    check(game.stage.player.style == before and designer.model.get_world_3d() != game.stage.player.get_world_3d(), "Preview is a separate live character")
    await press("PreviewVisor")
    check(designer.model.get_accessory(&"puffin.visor") != null and not game.monitors.wearing_visor(), "Trying on a headset stays in the portrait")
    await press("DiscardLook")
    check(not game.monitors.wearing_visor() and not db.settings.get("visor",false), "Discard headset preview without changing the island")
    check(game.stage.player.style == before and game.mode == "", "Cancel leaves the player unchanged")
    game.open("style")
    await create_timer(.26).timeout
    for key in designer.NAMES:
        var member: String = "style" if key == "outfit" else key
        var matches := true
        for index in designer.NAMES[key].size():
            await press(key + str(index))
            matches = matches and designer.model.get(member) == index
        check(matches, "All " + key + " options update the rig")
    await press("Match")
    check(designer.model.hat == 0 and designer.model.skin == 0 and designer.model.hair == 0, "Match outfit returns to model defaults")
    var pos := control("Portrait").get_global_rect().get_center()
    var angle: float = designer.model.rotation.y
    await drag(pos, Vector2(90., 0.))
    await create_timer(.21).timeout
    check(absf(designer.model.rotation.y - angle) > 1., "Drag to rotate in the preview")
    await press("TurnLeft")
    await press("outfit2")
    await press("hat3")
    await press("skin5")
    await press("hair7")
    await capture("look")
    await press("PortraitZoom")
    await press("PreviewVisor")
    await capture("portrait")
    check(designer.view.size < 1.42, "Zoom for a closer look")
    await press("Wear")
    var actor = game.stage.player
    check(game.mode == "" and actor.style == 2 and actor.hair == 7 and actor.hat == 3 and actor.skin == 5, "Wear the chosen appearance in the world")
    var prefs: Dictionary = db.prefs("settings")
    check(actor.get_accessory(&"puffin.visor") != null and prefs.get("visor",false), "Wear and save the headset with a custom hairstyle and hat")
    check(prefs.outfit == 2 and prefs.skin == 5 and prefs.hat == 3 and prefs.hair == 7, "Persist the complete appearance")


func camera_mode() -> void:
    var stage = game.stage
    var original := Vector3(stage.orbit, stage.zoom, stage.pitch)
    game.save()
    await keyboard(KEY_C)
    check(game.mode == "camera" and stage.free_cam, "C opens photo mode")
    await capture("camera")
    await press("PhotoGrid")
    check(control("Guides").visible, "Reveal composition grid")
    await press("HidePlayer")
    check(not stage.player.visible and control("Wave").disabled, "Scenery-only view")
    await press("HidePlayer")
    await press("Wave")
    check(stage.player.visible and stage.player_action == "wave", "Pose for a picture")
    await press("Lens2")
    await drag(area * .5, Vector2(90, 60))
    await create_timer(.2).timeout
    check(absf(stage.camera.h_offset) > .2 and absf(stage.camera.v_offset) > .16, "Drag on the camera plane")
    await drag(area * .5, Vector2(92, -70), MOUSE_BUTTON_RIGHT)
    check(absf(stage.orbit - original.x) > .15 and stage.pitch < original.z, "Right drag for orbit and tilt")
    check(is_equal_approx(stage.zoom, opts.photo.LENSES[2]), "Choose a camera lens")
    await capture("framed")
    game.save()
    var prefs: Dictionary = db.prefs("settings")
    check(Vector3(prefs.view, prefs.zoom, prefs.pitch).is_equal_approx(original), "Photo settings stay out of the gameplay view")
    var patch := ColorRect.new()
    patch.color = Color.MAGENTA
    patch.mouse_filter = Control.MOUSE_FILTER_IGNORE
    game.ui.notices.add_child(patch)
    patch.position = Vector2(100, 130)
    patch.size = Vector2(90, 90)
    var count: int = db.inside("bag").size()
    await press("Shutter")
    await _photo_arrives(count)
    check(not opts.photo.saving and game.ui.visible and game.ui.notices.visible and FileAccess.file_exists(opts.photo.last_file), "PNG saved, camera controls and notices restored")
    var saved := Image.load_from_file(opts.photo.last_file)
    if saved:
        check(saved.get_size() == root.size, "Capture full physical window resolution")
        var point := Vector2i(Vector2(145, 175) * Vector2(root.size) / area)
        var sample := saved.get_pixelv(point)
        check(sample.g > .02 or sample.r < .95 or sample.b < .95, "All HUD layers stay out of the snapshot")
        saved.save_png(DEST + prefix + "snapshot.png")
    else:
        check(false, "Photo opens as a PNG")
    patch.free()
    var found := false
    for item in db.inside("bag"):
        if item.get("filename", "") == opts.photo.last_file.get_file():
            found = item.kind == "photo" and FileAccess.file_exists(db.image_path(item))
    check(found, "Rust import creates a real photo prop and thumbnail")
    var first: String = opts.photo.last_file
    await keyboard(KEY_SPACE)
    await keyboard(KEY_ESCAPE)
    check(game.mode == "" and not stage.free_cam, "Close camera before the second file finishes")
    await _photo_arrives(count + 1)
    check(first != opts.photo.last_file and db.inside("bag").size() == count + 2, "Keep both shots with distinct names")
    check(Vector3(stage.orbit, stage.zoom, stage.pitch).is_equal_approx(original) and stage.camera.h_offset == 0. and stage.camera.v_offset == 0., "Restore the original play camera")
    check(stage.player.visible and stage.player_action == "", "Clear the pose on exit")
    game.open("album")
    await capture("album")
    game.close_all()


func _photo_arrives(count: int) -> void:
    var expires := Time.get_ticks_msec() + 6000
    while db.inside("bag").size() <= count and Time.get_ticks_msec() < expires:
        await process_frame


func exit_dialog() -> void:
    await keyboard(KEY_ESCAPE)
    await press("SettingsSystem")
    await press("Backups")
    await capture("backups")
    check(game.mode == "backup" and control("ShowTools").tooltip_text.get_file() == "PuffinBayBackup.exe", "Closed-game backup guidance locates the helper without launching it")
    await press("MenuBack")
    check(game.mode == "settings", "Backing out returns to settings")
    await press("QuitGame")
    await capture("confirm_quit")
    check(game.mode == "confirm_quit" and not opts.has_pending_work(), "Settings offers a clean exit")
    await press("CancelQuit")
    check(game.mode == "settings" and not game.quittable, "Cancel returns to the previous page")
    # Inject status flags only. No real task, terminal or job starts here.
    var editor = game.modules.editor
    var work = game.service
    var state: Dictionary = editor.state
    editor.state = {"any_terminal":true}
    check(opts.has_pending_work(), "Open terminal prevents a silent exit")
    editor.state = {"pending":true}
    check(opts.has_pending_work(), "Wait for pending editor status")
    editor.state = {"dirty":true, "any_terminal":true}
    work.set_process(false)
    work.turns[game.db.active] = {"id":30001,"task":{"state":"Reading"},"stopping":false}
    work.delivering = true
    await game.request_quit()
    await capture("quit-active")
    check(game.mode == "confirm_quit" and opts._quit_state.size() == 4, "OS close warns about edits, terminal, Codex and transfers")
    work.turns.erase(game.db.active)
    work.delivering = false
    work.set_process(true)
    editor.state = state
    var settled := await _stable_control("ApproveQuit")
    check(not opts.has_pending_work() and opts._quit_state.is_empty(), "Warnings clear when work finishes")
    check(settled, "The clean exit button settles after the warnings redraw")
    if failures:
        await done()
        return
    await press("ApproveQuit")
    check(game.quittable and game.busy, "Explicit confirmation runs the production shutdown")
    print("QA checks ", checks, " issues ", failures)
    if failures:
        quit(1)


func restored() -> void:
    var actor = game.stage.player
    check(opts.glove.enabled, "Relaunch restores the glove before opening Settings")
    check(actor.style == 2 and actor.hair == 7 and actor.hat == 3 and actor.skin == 5, "Relaunch restores the selected appearance")
    check(actor.get_accessory(&"puffin.visor") != null and game.ui.shortcuts.button_for("visor").tooltip_text.begins_with("Take off"), "Restore headset and HUD together")
    check(not game.sound.placement.enabled,"Remember the stereo preference")
    check(opts._fps.visible and not db.settings.vsync and not db.settings.focus and game.sound._music > .1, "Relaunch restores audio and graphics choices")
    if game.stage.light.cinematic_supported:
        check(not db.settings.get("cinematic",true), "Relaunch restores the cinematic effects choice")
    var count := 0
    for item in db.inside("bag"):
        if item.kind == "photo" and item.get("filename", "").begins_with("Puffin Bay "):
            count += 1
    check(count == 2, "Two photo props survive a relaunch")
    await capture("restored")


func _stable_control(id: String) -> bool:
    # Both guide navigation and dismissing quit warnings replace the panel.
    # Wait for its visible button to settle at the final centred position.
    var previous := Rect2()
    var identity := 0
    var stable := 0
    var deadline := Time.get_ticks_msec() + 3000
    while Time.get_ticks_msec() < deadline:
        await RenderingServer.frame_post_draw
        var button := control(id) as Button
        if id == "ApproveQuit":
            if not opts._quit_state.is_empty():
                stable = 0
                continue
        elif not control("OptionsPage") or control("OptionsPage").modulate.a < 0.99:
            continue
        if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled:
            stable = 0
            continue
        var rect := button.get_global_rect()
        if rect.has_area() and rect.is_equal_approx(previous) and button.get_instance_id() == identity:
            stable += 1
            if stable >= 2:
                return true
        else:
            stable = 0
        identity = button.get_instance_id()
        previous = rect
    return false
