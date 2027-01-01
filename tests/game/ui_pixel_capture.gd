extends "res://qa/ui_test.gd"
## Capture the live UI into a physical-pixel PNG from a disposable profile.

const U := preload("res://ui/paint.gd")
const Host := preload("res://qa/ui_pixel_host.gd")
const AssetSample := preload("res://ui/asset_capture_sample.gd")
const AddonSample := preload("res://qa/fixtures/sample_addons.gd")
const ConferenceTvSample := preload("res://qa/fixtures/conference_tv_sample.gd")
const LinkArt := preload("res://qa/fixtures/link_art.gd")
const TutorialPackage := preload("res://plugins/host/tutorial_package.gd")
const InstallChoice := preload("res://ui/install_choice.gd")
const LaunchScreen := preload("res://ui/launch_screen.gd")
const WindowPreview := preload("res://ui/settings/window_preview.gd")
const HudWidth := preload("res://qa/ui_pixel_hud_width.gd")
const Sandbox := preload("res://sandbox/sandbox.gd")
const DEFAULT_SETTLE_MS := 360
const MAX_WAIT_MS := 5000
const UPDATE_SOURCE := "b8ae8a91884396fee74897fd2725bf11e3074650"
const UPDATE_TARGET := "a57e061000000000000000000000000000000000"
const UPDATE_FAILURE := "The downloaded ZIP failed its SHA-256 check."
const ANCHORS := ["OptionsPage", "BuildCatalogWindow", "PropSearchWindow", "MenuHeader", "MenuRail", "SettingsCategory",
    "CloseOptions", "HudPhone", "HudSettings", "IslandClock", "Launcher", "AppLibrary", "CheckQuit"]
const KEY_ALIASES := {"esc": "Escape", "arrowup": "Up", "arrowdown": "Down",
    "arrowleft": "Left", "arrowright": "Right", "return": "Enter", " ": "Space"}

var _size: Vector2i
var _appearance: String
var _matte: Color
var _report: Dictionary
var _pointer := Vector2(-1, -1)
var _held := false
var _acted: Array[String] = []
var _host := Host.new()
var _hud_width := HudWidth.new()
var _settings: Dictionary
var _setup: CanvasLayer
var _sandbox: Sandbox
var _update


func exercise() -> void:
    OUT = OS.get_environment("NOOKEN_UI_PIXELS_OUT").replace("\\", "/")
    var input := OS.get_environment("NOOKEN_UI_PIXELS_CASES").replace("\\", "/")
    var resolution := OS.get_environment("NOOKEN_UI_PIXELS_RESOLUTION").to_lower().split("x")
    _appearance = OS.get_environment("NOOKEN_UI_PIXELS_APPEARANCE")
    if not _absolute(OUT) or not _absolute(input):
        await _fail("Set absolute paths in NOOKEN_UI_PIXELS_OUT and NOOKEN_UI_PIXELS_CASES.")
        return
    if DirAccess.make_dir_recursive_absolute(OUT) != OK:
        await _fail("Could not create the capture directory.")
        return
    _report = {"viewport": [], "appearance": _appearance, "matte": null, "cases": []}
    if resolution.size() != 2 or not resolution[0].is_valid_int() or not resolution[1].is_valid_int():
        await _fail("Use WxH for NOOKEN_UI_PIXELS_RESOLUTION.")
        return
    _size = Vector2i(int(resolution[0]), int(resolution[1]))
    _report.viewport = [_size.x, _size.y]
    if _size.x < 1 or _size.y < 1 or _appearance not in ["light", "dark"]:
        await _fail("Use a positive resolution and choose light or dark appearance.")
        return
    var json := JSON.new()
    var opened := FileAccess.open(input, FileAccess.READ)
    if not opened or json.parse(opened.get_as_text()) != OK or not json.data is Dictionary:
        await _fail("Could not read the capture cases JSON object.")
        return
    var manifest: Dictionary = json.data
    var sample_fps: Variant = manifest.get("sample_fps", 0)
    if (not sample_fps is float and not sample_fps is int) or sample_fps < 0 or sample_fps > 240 or sample_fps != int(sample_fps):
        await _fail("Use an integer sample_fps of 0 to 240 in the capture cases.")
        return
    var swatch: Variant = manifest.get("matte")
    if not swatch is String or swatch.length() != 7 or not swatch.begins_with("#") or not Color.html_is_valid(swatch):
        await _fail("Set matte to an opaque #RRGGBB color in the capture cases.")
        return
    _matte = Color.html(swatch)
    _report.matte = swatch.to_lower()
    var cases: Variant = manifest.get("cases")
    var problem := _validate_cases(cases)
    if problem:
        await _fail(problem)
        return
    if DisplayServer.get_name() == "headless":
        await _fail("A rendered Godot window is required for native pixel capture.")
        return

    var profile := profile_root(OUT).path_join("ui-pixels-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
    if DirAccess.make_dir_recursive_absolute(profile) != OK:
        await _fail("Could not create the disposable capture profile.")
        return
    if not OS.has_environment("NOOKEN_GAME_CONFIG"):
        var patch := profile.path_join("audit.toml")
        var config := FileAccess.open(patch, FileAccess.WRITE)
        if not config or not config.store_string("[game.session]\nagent_tools_enabled = false\ntutorial_enabled = false\n"):
            await _fail("Could not write the disposable capture configuration.")
            return
        config.close()
        OS.set_environment("NOOKEN_GAME_CONFIG", patch)
    root.size = _size
    var matte := _add_matte()
    await process_frame
    var probe := await _image()
    if not _physical(probe):
        await _fail(_physical_error(probe))
        return
    var probe_samples := _samples(probe)
    if probe_samples.any(func(sample: String) -> bool: return sample != "#" + _matte.to_html()):
        await _fail("The rendered matte differs from %s. Samples were %s." % [_report.matte, probe_samples])
        return
    _report.matte_probe = probe_samples
    _report.display_server = DisplayServer.get_name()
    _report.renderer = RenderingServer.get_current_rendering_method()
    _report.rendering_driver = RenderingServer.get_current_rendering_driver_name()
    _report.graphics_device = RenderingServer.get_video_adapter_name()
    _report.sample_fps = int(sample_fps)

    # The sandbox is a standalone scene. Exercise its real camera and controls
    # before the island installs its input handlers and hides the world.
    var declared := {}
    var island_cases := []
    var scale_mode := root.content_scale_mode
    var motion := U.reduced_motion
    for entry: Dictionary in cases:
        var target: Variant = entry.get("native")
        if target is Dictionary and not target.get("skip_reason", target.get("skip", false)):
            for key: String in ["page", "expected_initial_page", "expected_page"]:
                if target.has(key): declared[target[key]] = true
            if target.get("page") == "sandbox":
                matte.hide()
                await _capture_sandbox(entry, profile.path_join(entry.id))
                continue
        island_cases.append(entry)
    if island_cases.is_empty():
        await _finish(declared)
        return

    # The sandbox uses physical pixels. Restore the game's logical canvas.
    root.content_scale_mode = scale_mode
    U.reduced_motion = motion
    matte.show()
    _hide_island_rendering()
    await boot(profile, _host.prepare_apps)
    _host.setup(game)
    if OS.get_environment("NOOKEN_QA_MOON_PACKAGE") and not install_moon():
        await _fail("Could not install the Moon QA package")
        return
    var widget_issue := AddonSample.enable_capture_widgets(game.plugins)
    if widget_issue:
        await _fail(widget_issue)
        return
    game.world_rendering.sample_fps = _report.sample_fps
    game.force_input = true
    # This full-window tint belongs to the outer island camera, alongside the 3D scene.
    game.stage.light.edge.get_parent().hide()
    game.screen_change.connect(_screen_changed)
    var update_issue := _install_update_fixture(profile)
    if update_issue:
        await _fail(update_issue)
        return
    if game.modules.has("app_library") and not game.modules.has("agent_access"):
        game.install("agent_access", "res://desktop/agent_access.gd")
    db.settings.app_theme = _appearance
    U.apply_theme(_appearance)
    if U.theme_mode(db.settings) != _appearance:
        await _fail("A game configuration override prevents the requested appearance.")
        return
    _settings = db.settings.duplicate(true)
    if OS.get_environment("NOOKEN_UI_PIXELS_APP_CATALOG") == "1":
        var shelf := AssetSample.named_table_shelf(db.objects)
        if not shelf.is_empty():
            var issue: String = db.change({"put": [shelf]})
            if issue:
                await _fail("Could not name the sample shelf. " + issue)
                return
    for entry: Dictionary in island_cases:
        _host.allow_terminal = entry.get("web_window_sample", false)
        _record(await _capture_case(entry))
        _host.allow_terminal = false
    await _finish(declared)


func _capture_sandbox(entry: Dictionary, profile: String) -> void:
    if DirAccess.make_dir_recursive_absolute(profile) != OK:
        _record({"id": entry.id, "status": "error", "reason": "Could not create the sandbox profile."})
        return
    _acted.clear()
    _motion(Vector2(-1, -1))
    _sandbox = Sandbox.new()
    _sandbox.qa_path = profile
    root.add_child(_sandbox)
    await _sandbox.started
    _host.prepare_sandbox(_sandbox)
    _sandbox.reduced_motion = entry.native.get("reduced_motion", false)
    U.apply_theme(_appearance)
    _record(await _capture_case(entry))
    if _held:
        _motion(Vector2(-1, -1))
        _button(MOUSE_BUTTON_LEFT, false)
    _sandbox.queue_free()
    await process_frame
    _sandbox = null


func _record(result: Dictionary) -> void:
    _report.cases.append(result)
    print("UI PIXELS ", result.id, " ", result.status, " ", result.get("reason", ""))
    if result.status == "error": failures += 1


func _finish(declared: Dictionary) -> void:
    if declared.has("launcher"): declared["quick_find"] = true
    var routes: Array = game.pages.keys() if game else []
    routes.append("sandbox")
    routes.sort()
    _report.inventory = {"routes": routes,
        "unpaired_routes": routes.filter(func(route: String) -> bool: return not declared.has(route))}
    if not _write_report(): failures += 1
    if game:
        game.ui.removable_drives.observe([])
        game.quittable = true
        await game.shutdown()
    quit(1 if failures else 0)


func _validate_cases(cases: Variant) -> String:
    if not cases is Array or cases.is_empty(): return "The capture cases must be a nonempty array."
    var pattern := RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9_.-]*$")
    var used := {}
    for entry: Variant in cases:
        if not entry is Dictionary or not entry.get("id") is String or not pattern.search(entry.id):
            return "Each capture needs an ID that can be used as a filename."
        var key: String = entry.id.to_lower()
        if used.has(key): return "Duplicate capture ID %s." % entry.id
        used[key] = true
    return ""


func _absolute(path: String) -> bool:
    return path.is_absolute_path() and not path.begins_with("res://") and not path.begins_with("user://")


func _add_matte() -> CanvasLayer:
    var backing := CanvasLayer.new()
    backing.layer = -1
    root.add_child(backing)
    var fill := ColorRect.new()
    fill.color = _matte
    fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
    backing.add_child(fill)
    fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    return backing


func _screen_changed(_previous: String, _current: String) -> void:
    _hide_island_rendering()


func _hide_island_rendering() -> void:
    # Leave the gameplay viewport's disable_3d flag and child SubViewports alone.
    # Settings reads the flag to distinguish play from Work Focus.
    RenderingServer.viewport_set_disable_3d(root.get_viewport_rid(), true)


func _image() -> Image:
    if is_instance_valid(game):
        _hide_island_rendering()
        game.world_rendering.wake()
    await RenderingServer.frame_post_draw
    return root.get_texture().get_image()


func _physical(image: Image) -> bool:
    return root.size == _size and image != null and image.get_size() == _size


func _physical_error(image: Image) -> String:
    return "Requested %s physical pixels, window is %s and texture is %s." % [
        _size, root.size, image.get_size() if image else "unavailable"]


func _samples(image: Image) -> Array[String]:
    var right := image.get_width() - 1
    var bottom := image.get_height() - 1
    var pixels: Array[String] = []
    for point: Vector2i in [Vector2i.ZERO, Vector2i(right, 0), Vector2i(0, bottom), Vector2i(right, bottom), _size / 2]:
        pixels.append("#" + image.get_pixelv(point).to_html())
    return pixels


func _capture_case(entry: Dictionary) -> Dictionary:
    var id: String = entry.id
    var native: Variant = entry.get("native")
    if native == null:
        return {"id": id, "status": "skipped", "reason": "No native state declared."}
    if not native is Dictionary: return _error(id, "Native case must be an object.")
    var skip: Variant = native.get("skip_reason", native.get("skip"))
    if skip is String and not skip.is_empty():
        return {"id": id, "status": "skipped", "reason": skip}
    var page: Variant = native.get("page")
    var args: Variant = native.get("args", {})
    var steps: Variant = native.get("steps", [])
    var assertions: Variant = native.get("assertions", [])
    var measure: Variant = native.get("measure", [])
    var lesson: Variant = native.get("tutorial", "")
    var layout_frame: Variant = native.get("settled_layout", "")
    var settle := _duration(native.get("settle_ms", DEFAULT_SETTLE_MS))
    if not page is String or not args is Dictionary or not steps is Array or not assertions is Array or not measure is Array or settle < 0:
        return _error(id, "Invalid native page, args, steps, assertions, measure or settling time.")

    var default_page: String = "quick_find" if page == "launcher" else page
    var expected: Variant = native.get("expected_page", default_page)
    var initial: Variant = native.get("expected_initial_page", expected if steps.is_empty() else default_page)
    if not expected is String or not initial is String: return _error(id, "Expected pages must be strings.")
    var tutorial := TutorialPackage.entry() if lesson else null
    if not lesson is String or (lesson and (not tutorial or lesson.to_upper() == "DONE" or not tutorial.Step.has(lesson.to_upper()))):
        return _error(id, "Unrecognized tutorial lesson.")
    if not layout_frame is String or (layout_frame and not WindowPreview.Picker.CHOICES.has(layout_frame)):
        return _error(id, "Unrecognized settled window layout.")
    if _sandbox:
        return await _capture_controls(id, native, initial, expected, settle)

    var reset_issue := _reset_case()
    if reset_issue: return _error(id, reset_issue)
    if native.has("location"):
        var location: String = native.location
        await game.locations.choose(location)
        if game.locations.current() != location: return _error(id, "Could not travel to %s." % location)
        game.ui.dismiss_toast()
    if native.has("near"):
        var item: Dictionary = db.objects.get(native.near,{})
        if item.is_empty() or item.area != db.area: return _error(id, "No %s in this area." % native.near)
        var gap: float = db.spec(native.near).size[0]*.5 + game.stage.RADIUS + .14
        var edge := Vector2(item.x,item.z) + Vector2(gap,0.).rotated(-item.yaw)
        game.stage.arrive(db.area,edge,item.yaw)
    if args.get("sample_link_art", false):
        var pinned := LinkArt.seed(game)
        if not pinned: return _error(id, "Could not set up the sample links.")
        args = {"card": pinned} if page == "board" else {"id": LinkArt.ITEM}
    if args.get("sample_conference_tv", false):
        var tv_issue := ConferenceTvSample.place(game)
        if tv_issue: return _error(id, tv_issue)
        args = {"id":ConferenceTvSample.ID}
    if native.get("wifi_signin", false):
        game.ui.wifi_signin.observe("portal", "sample-wifi")
    if native.has("usb_drives"):
        game.ui.removable_drives.observe(native.usb_drives)
        game.ui.dismiss_toast()

    if native.has("update_state"):
        var update_issue := _set_update_fixture(native.update_state)
        if update_issue: return _error(id, update_issue)
    if native.get("saved_computer", false):
        if page != "computer" or not game.feeds.nested:
            return _error(id, "A saved window needs a physical computer on Wayland.")
        var sessions = game.monitors.workspace.sessions
        var profile: String = sessions.for_desk(args.get("id", ""))
        if not profile: return _error(id, "The sample computer is unavailable.")
        sessions.records[profile].open_windows = [{"kind":"editor", "instance":0, "workspace":1}]
    if lesson:
        db.settings.tutorial_step = tutorial.Step[lesson.to_upper()]
        game.ui.start_tutorial()
        if not game.ui.teaching(): return _error(id, "The tutorial lesson is unavailable.")
        if native.get("mouse", false):
            game.ui.tutorial._mouse_route = true
            game.ui.tutorial._enter(tutorial.Step[lesson.to_upper()])
    if native.get("setup", "") in ["loading", "loading_failed"]:
        # The real launch has already finished by the time the audit starts.
        var launch := LaunchScreen.new()
        _setup = launch
        game.add_child(launch)
        if native.setup == "loading_failed":
            launch.failed(L10n.text("Nooken couldn’t load its game resources."))
    elif native.get("setup", ""):
        var choice := InstallChoice.new()
        choice.appearance = _appearance
        choice.portable = native.setup == "portable"
        if native.setup == "plugins": choice.confirm_plugins = func(_choices): return ""
        _setup = choice
        game.add_child(choice)
    if args.get("sample_asset") == "skipped": AssetSample.skipped(game)
    _host.sample_displays(game, int(native.get("display_count", 0)), str(native.get("display_background", "")))
    if not page.is_empty(): game.open(page, args.duplicate(true))
    var host_issue := await _wait_host(native.get("host_wait", []))
    if host_issue: return _error(id, host_issue)
    return await _capture_controls(id, native, initial, expected, settle)


func _mode() -> String:
    return "sandbox" if _sandbox else game.mode


func _args() -> Dictionary:
    if _sandbox:
        return {"panel": _sandbox.panel, "windows": _sandbox.desktop.windows().size(),
            "tiled": _sandbox.desktop.tiled, "workspace": _sandbox.desktop.workspace,
            "heading": posmod(-roundi(rad_to_deg(_sandbox.navigation.yaw)), 360),
            "zoom": roundi(_sandbox.navigation.zoom * 100.)}
    return game.args


func _capture_controls(id: String, native: Dictionary, initial: String, expected: String, settle: int) -> Dictionary:
    var steps: Array = native.get("steps", [])
    var layout_frame: String = native.get("settled_layout", "")
    await _settle(settle)
    if _mode() != initial: return _error(id, "Opening %s reached %s. Expected %s." % [native.page, _mode(), initial])
    if native.has("hud_width_phase"):
        var sample_issue := _hud_width.arm(game, native.hud_width_phase)
        if sample_issue: return _error(id, sample_issue)
    for step: Variant in steps:
        var problem := await _act(step)
        if problem: return _error(id, problem)
    if not steps.is_empty(): await _settle(settle)
    if _mode() != expected: return _error(id, "Final page is %s. Expected %s." % [_mode(), expected])
    if U.Palette.dark != (_appearance == "dark"):
        return _error(id, "The final appearance changed during this case.")
    for assertion: Variant in native.get("assertions", []):
        var problem := _assert_state(assertion)
        if problem: return _error(id, problem)
        if assertion.has("target"): _acted.append(assertion.target)

    var frame := _hud_width.frame()
    var frame_deadline := Time.get_ticks_msec() + MAX_WAIT_MS
    while frame.get("mode") == "pending" and Time.get_ticks_msec() < frame_deadline:
        await process_frame
        frame = _hud_width.frame()
    if frame.get("mode") in ["error", "pending"]:
        return _error(id, frame.get("reason", "The Edit HUD width sample did not settle."))
    if frame.is_empty() and layout_frame:
        frame = await _settled_layout(layout_frame)
        if frame.is_empty(): return _error(id, "The requested window layout did not settle visibly.")
    var image := await _image()
    if not _physical(image): return _error(id, _physical_error(image))
    var file := id + ".png"
    var saved := image.save_png(OUT.path_join(file))
    if saved != OK: return _error(id, "Writing %s failed (%s)." % [file, error_string(saved)])
    var details := _evidence(native.get("measure", []))
    details.samples = _samples(image)
    if not frame.is_empty(): details.frame = frame
    return {"id": id, "status": "captured", "path": file, "details": details}


func _reset_case() -> String:
    if is_instance_valid(_setup):
        game.remove_child(_setup)
        _setup.queue_free()
        _setup = null
    _hud_width.reset()
    if _held:
        # Cancel a pending button activation by releasing outside its target.
        _motion(Vector2(-1, -1))
        _button(MOUSE_BUTTON_LEFT, false)
    if is_instance_valid(game.ui.tutorial):
        var tutorial: Control = game.ui.tutorial
        if game.ui.teaching(): tutorial._finish()
        tutorial.get_parent().remove_child(tutorial)
        tutorial.queue_free()
        game.ui.tutorial = null
    if game.feeds.nested:
        var workspace = game.monitors.workspace
        workspace.palette.dismiss(false)
        workspace.dock.dismiss()
        if game.work_focus.active or game.monitors.is_focused(): game.monitors.leave()
    game.close_all()
    if game.locations.current() != "island": game.stage.home()
    game.ui.wifi_signin.observe("none", "")
    game.service.skipped_files.clear()
    if db.hand: game.equip("")
    var owner := root.gui_get_focus_owner()
    if owner: owner.release_focus()
    _motion(Vector2(-1, -1))
    if db.settings != _settings:
        db.settings.assign(_settings.duplicate(true))
        game.apply_settings()
        game.set_vsync(db.vsync_enabled())
        game.configure_battery_saver()
        if game.feeds.nested:
            var workspace = game.monitors.workspace
            workspace._read_layout()
            workspace._refresh_config()
    U.apply_theme(_appearance)
    _acted.clear()
    _host.reset()
    game.ui.removable_drives.observe([])
    if _update and not _update.working(): _set_update_fixture("idle")
    game.ui.dismiss_toast()
    return ""


func _install_update_fixture(profile: String) -> String:
    if OS.get_name() != "Linux": return ""
    _update = game.modules.options.get("player_update")
    if not _update: return ""
    var path := profile.path_join("update-fixture.py")
    var file := FileAccess.open(path, FileAccess.WRITE)
    if not file: return "Could not write the disposable update fixture."
    file.store_string("import json, sys\n"
        + "state = 'available' if sys.argv[1] == 'check' else 'ready'\n"
        + "print(json.dumps({'state': state, 'revision': '" + UPDATE_TARGET + "'}))\n")
    file.close()
    _update.revision = UPDATE_SOURCE
    _update._script = path
    return ""


func _set_update_fixture(state: Variant) -> String:
    if not _update: return "The managed Linux update UI is unavailable."
    if state not in ["idle", "available", "ready", "error", "current"]:
        return "Unknown requested update state."
    _update.state = "" if state == "idle" else state
    _update.target = UPDATE_TARGET if state in ["available", "ready", "error"] else ""
    _update.problem = UPDATE_FAILURE if state == "error" else ""
    return ""


func _duration(value: Variant) -> int:
    if (value is int or value is float) and is_finite(value) and int(value) == value and value >= 0 and value <= MAX_WAIT_MS:
        return int(value)
    return -1


func _settle(ms: int) -> void:
    if ms > 0: await create_timer(ms / 1000.).timeout
    await process_frame
    await process_frame


func _settled_layout(layout: String) -> Dictionary:
    var preview := root.find_child("WindowPreview", true, false) as WindowPreview
    if not is_instance_valid(preview) or not preview.is_visible_in_tree() or preview.mode != layout: return {}
    var deadline := Time.get_ticks_msec() + MAX_WAIT_MS
    while is_instance_valid(preview) and preview.is_processing():
        if Time.get_ticks_msec() >= deadline: return {}
        await process_frame
    if not is_instance_valid(preview) or not preview.is_visible_in_tree() or preview.mode != layout: return {}
    var final_frame: Array = WindowPreview.SCENES[layout].back()
    return {"mode": "settled", "layout": layout, "active_animations": 0,
        "stable": true, "windows_in_final_layout": final_frame.size()}


func _wait_host(value: Variant) -> String:
    if not value is Array or value.any(func(key: Variant) -> bool: return not key is String):
        return "Host wait requires an array of read keys."
    return await _host.wait_for(self, value)


func _act(step: Variant) -> String:
    var network: Node = game.plugins.plugin("nooken.tailscale") if game else null
    if network and not network.client.preview:
        return "Refusing to automate controls with a live Tailscale client."
    if not step is Dictionary or not step.get("action") is String:
        return "Each native step must specify an action."
    var action: String = step.action
    var target: Variant = step.get("target", "")
    if not target is String: return "Step target must be a string."
    var ms := _duration(step.get("ms", step.get("value") if action == "wait" else 0))
    if ms < 0: return "Step wait requires 0–%d ms." % MAX_WAIT_MS
    var problem := ""
    match action:
        "wait": pass
        "key":
            problem = await _key(step)
        "click", "right_click", "hover", "press", "release", "scroll", "focus", "type":
            var control: Control
            if target:
                var matches := _matches(target, action != "scroll")
                if matches.size() != 1:
                    return "%s needs one visible target for %s, found %d." % [action, target, matches.size()]
                control = matches[0]
                if not _acted.has(target): _acted.append(target)
            elif action not in ["release", "scroll", "type"]:
                return "%s requires a target." % action
            if action in ["focus", "type"]:
                problem = await _focus_or_type(control, step)
            else:
                problem = await _mouse_action(control, step)
        _:
            return "Unknown native action %s." % action
    if problem: return problem
    if action == "wait" or ms > 0: await _settle(ms)
    if step.has("host_wait"):
        problem = await _wait_host(step.host_wait)
        if problem: return problem
    return _assert_state(step) if step.has("expect") else ""


func _matches(target: String, prefer_interactive := false) -> Array[Control]:
    var matches: Array[Control] = []
    var by_text := target.begins_with("text:")
    var label := target.trim_prefix("text:")
    for node: Control in root.find_children("*" if by_text else target, "Control", true, false):
        if not _visible(node): continue
        if by_text:
            var text := _label(node)
            if label not in [text, _semantic_text(node, text), node.get_meta(&"tab_title", ""), node.get_meta(&"setting_title", "")]:
                continue
        elif node.name != target:
            continue
        matches.append(node)
    if prefer_interactive and matches.size() > 1:
        var interactive := matches.filter(func(node: Control) -> bool: return node.focus_mode != Control.FOCUS_NONE)
        if not interactive.is_empty(): return interactive
    return matches


func _control(target: String) -> Control:
    var matches := _matches(target, true)
    return matches[0] if matches.size() == 1 else null


func _visible(node: Control) -> bool:
    if not node.is_visible_in_tree() or node.get_viewport() != root or node.is_queued_for_deletion(): return false
    if is_zero_approx(node.self_modulate.a): return false
    var parent: Node = node
    while parent != root:
        if parent.is_queued_for_deletion() or (parent is CanvasLayer and not parent.visible): return false
        if parent is CanvasItem and is_zero_approx(parent.modulate.a): return false
        parent = parent.get_parent()
    return true


func _label(node: Control) -> String:
    if node is Button or node is Label or node is RichTextLabel: return node.text.strip_edges()
    if node is LineEdit or node is TextEdit: return node.placeholder_text
    return ""


func _rect(node: Control) -> Rect2:
    return node.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, node.size)


func _clipped_rect(node: Control) -> Rect2:
    var rect := _rect(node).intersection(root.get_visible_rect())
    var parent := node.get_parent()
    while parent != root and rect.has_area():
        if parent is Control and (parent.clip_contents or parent is ScrollContainer):
            rect = rect.intersection(_rect(parent))
        parent = parent.get_parent()
    return rect


func _reveal(node: Control) -> void:
    var parent := node.get_parent()
    var target := node
    while parent != root:
        if parent is ScrollContainer:
            parent.ensure_control_visible(target)
            target = parent
        parent = parent.get_parent()
    await process_frame
    await process_frame


func _mouse_action(node: Control, step: Dictionary) -> String:
    var action: String = step.action
    if node:
        # A hover sweep probes the target where the player saw it. Asking
        # nested ScrollContainers to reveal it again can scroll the parent.
        if action != "scroll" and (action != "hover" or not _clipped_rect(node).is_equal_approx(_rect(node))):
            await _reveal(node)
        if not is_instance_valid(node) or not _visible(node): return "%s target disappeared." % action
        var hitbox := _clipped_rect(node)
        if not hitbox.has_area(): return "%s target %s is outside the viewport." % [action, node.name]
        _motion(hitbox.get_center())
        await process_frame
        if action in ["click", "right_click", "press", "hover"] and node is BaseButton and not node.is_hovered():
            return "Pointer did not reach %s." % node.name
    match action:
        "press":
            if _held: return "Left button is already held."
            _button(MOUSE_BUTTON_LEFT, true)
            if node is BaseButton and node.get_draw_mode() not in [BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED]:
                return "Pointer did not press %s." % node.name
        "release":
            if not _held: return "There is no left button press to release."
            _button(MOUSE_BUTTON_LEFT, false)
        "click", "right_click":
            if _held: return "Release the held button before clicking."
            var button := MOUSE_BUTTON_LEFT if action == "click" else MOUSE_BUTTON_RIGHT
            _button(button, true)
            _button(button, false)
        "scroll":
            if not root.get_visible_rect().has_point(_pointer): return "Scroll requires a pointer inside the viewport."
            var amount: Variant = step.get("amount", step.get("value", 120))
            if not (amount is int or amount is float) or not is_finite(amount) or amount == 0:
                return "Scroll requires a finite nonzero wheel delta."
            var button := MOUSE_BUTTON_WHEEL_DOWN if amount > 0 else MOUSE_BUTTON_WHEEL_UP
            _button(button, true, absf(amount) / 120.)
    await process_frame
    return ""


func _motion(point: Vector2) -> void:
    var event := InputEventMouseMotion.new()
    event.position = point
    event.global_position = point
    event.relative = point - _pointer
    event.button_mask = MOUSE_BUTTON_MASK_LEFT if _held else 0
    _pointer = point
    root.push_input(event, true)


func _button(which: MouseButton, down: bool, factor := 1.) -> void:
    var event := InputEventMouseButton.new()
    event.position = _pointer
    event.global_position = _pointer
    event.button_index = which
    event.pressed = down
    event.factor = factor
    if which == MOUSE_BUTTON_LEFT: _held = down
    if _held: event.button_mask |= MOUSE_BUTTON_MASK_LEFT
    if which == MOUSE_BUTTON_RIGHT and down: event.button_mask |= MOUSE_BUTTON_MASK_RIGHT
    root.push_input(event, true)


func _key(step: Dictionary) -> String:
    var chord: Variant = step.get("key", step.get("value"))
    if not chord is String or chord.is_empty(): return "Key action requires a key string."
    var parts: PackedStringArray = chord.split("+") if chord != "+" else PackedStringArray([chord])
    var name: String = parts[parts.size() - 1]
    var code := OS.find_keycode_from_string(KEY_ALIASES.get(name.to_lower(), name))
    if code == KEY_NONE: return "Unknown native key %s." % name
    var event := InputEventKey.new()
    event.keycode = code
    event.physical_keycode = code
    event.ctrl_pressed = bool(step.get("ctrl", false))
    event.shift_pressed = bool(step.get("shift", false))
    event.alt_pressed = bool(step.get("alt", false))
    event.meta_pressed = bool(step.get("meta", false))
    for modifier: String in parts.slice(0, parts.size() - 1):
        match modifier.strip_edges().to_lower():
            "ctrl", "control": event.ctrl_pressed = true
            "shift": event.shift_pressed = true
            "alt", "option": event.alt_pressed = true
            "meta", "super", "cmd", "command": event.meta_pressed = true
            _: return "Unknown native key modifier %s." % modifier
    event.pressed = true
    root.push_input(event, true)
    await process_frame
    var release := event.duplicate() as InputEventKey
    release.pressed = false
    root.push_input(release, true)
    await process_frame
    return ""


func _focus_or_type(node: Control, step: Dictionary) -> String:
    if node:
        await _reveal(node)
        if not is_instance_valid(node) or not _visible(node): return "Focus target disappeared."
        node.grab_focus()
        await process_frame
        if not node.has_focus(): return "Could not focus %s." % node.name
    if step.action == "focus": return ""
    var field := root.gui_get_focus_owner()
    if not (field is LineEdit or field is TextEdit) or not field.editable:
        return "Type requires a focused editable text field."
    var words: Variant = step.get("value", step.get("text"))
    if not words is String: return "Type requires a string value."
    for i in words.length():
        var event := InputEventKey.new()
        event.unicode = words.unicode_at(i)
        event.pressed = true
        root.push_input(event, true)
    await process_frame
    return ""


func _assert_state(assertion: Variant) -> String:
    if not assertion is Dictionary or not assertion.get("expect") is Dictionary:
        return "Assertions require an expect object."
    var target: Variant = assertion.get("target", "")
    if not target is String: return "Assertion target must be a string."
    var matches: Array[Control] = []
    if target: matches = _matches(target, true)
    if matches.size() > 1: return "Assertion target %s matches %d controls." % [target, matches.size()]
    var state := _control_state(matches[0]) if not matches.is_empty() else {"visible": false}
    state.work_focus = game != null and game.work_focus.active
    for property: String in assertion.expect:
        var expected: Variant = assertion.expect[property]
        if property == "args":
            if not expected is Dictionary: return "An args assertion requires an object."
            var args := _args()
            for key: String in expected:
                if not args.has(key) or args[key] != expected[key]:
                    return "Argument %s is %s. Expected %s." % [key, args.get(key), expected[key]]
        elif not state.has(property) or state[property] != expected:
            return "%s %s is %s. Expected %s." % [target, property, state.get(property), expected]
    return ""


func _control_state(node: Control) -> Dictionary:
    var rect := _rect(node)
    var visible := _clipped_rect(node)
    var transform := root.get_final_transform()
    var type := node.get_class()
    var text := _label(node)
    var state := {"name": String(node.name), "type": type, "text": text,
        "accessible_name": node.accessibility_name, "tooltip": node.tooltip_text,
        "semantic_text": _semantic_text(node, text), "visible": visible.has_area(), "focused": node.has_focus(),
        "fully_visible": visible.has_area() and visible.is_equal_approx(rect),
        "focus_visible": node.has_focus(true),
        "rect": _rect_data(rect), "pixel_rect": _rect_data(transform * rect),
        "clipped_pixel_rect": _rect_data(transform * visible) if visible.has_area() else []}
    var font_key := "normal_font" if node is RichTextLabel else "font"
    var size_key := "normal_font_size" if node is RichTextLabel else "font_size"
    var font := node.get_theme_font(font_key)
    if text or node is BaseButton or node is LineEdit or node is TextEdit:
        state.font_family = font.get_font_name()
        state.font_weight = font.get_font_weight()
        if font is FontVariation:
            var axis := TextServerManager.get_primary_interface().name_to_tag("wght")
            state.font_weight = font.variation_opentype.get(axis, state.font_weight)
        state.font_size = node.get_theme_font_size(size_key)
    if node is RichTextLabel:
        state.rendered_text = node.get_parsed_text()
        state.uniform_font = not node.bbcode_enabled
    if node is BaseButton:
        var marker := node.get_node_or_null("ChoiceMark") as Control
        var layer := node.get_canvas_layer_node()
        state.canvas_layer = layer.layer if layer else 0
        # A preview can disable its whole subtree without disabling individual
        # buttons. A button's own IGNORE filter still needs a real pointer test.
        state.mouse_disabled_by_tree = node.mouse_filter != Control.MOUSE_FILTER_IGNORE and node.get_mouse_filter_with_override() == Control.MOUSE_FILTER_IGNORE
        state.disabled = node.disabled
        state.hovered = node.is_hovered()
        state.draw_mode = node.get_draw_mode()
        state.pressed = state.draw_mode in [BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED]
        state.selected = (node.button_pressed or (marker != null and marker.visible)
            or node.accessibility_name.ends_with(L10n.text(", selected"))
            or node.accessibility_name.ends_with(L10n.text(" selected")))
        state.checked = node.text == L10n.text("On") if node.has_meta(&"setting_title") else node.button_pressed
    if node is OptionButton:
        state.selected_index = node.selected
        state.popup_visible = node.get_popup().visible
        state.popup_focused_item = node.get_popup().get_focused_item()
    if node is LineEdit or node is TextEdit:
        var secret: bool = node is LineEdit and node.secret
        state.text = "" if secret else node.text
        state.placeholder = node.placeholder_text
        if secret: state.text_redacted = true
        state.editable = node.editable
    if node is Slider:
        state.editable = node.editable
    if node is ScrollContainer:
        state.scroll_x = node.scroll_horizontal
        state.scroll_y = node.scroll_vertical
    return state


func _semantic_text(node: Control, text: String) -> String:
    if node.accessibility_name: return node.accessibility_name
    if text: return text
    if node is BaseButton:
        var hotkey := node.get_node_or_null("Hotkey")
        for label: Label in node.find_children("*", "Label", true, false):
            if hotkey and (hotkey == label or hotkey.is_ancestor_of(label)): continue
            if _visible(label) and label.text: return label.text.strip_edges()
    return ""


func _rect_data(rect: Rect2) -> Array:
    return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]


func _error(id: String, reason: String) -> Dictionary:
    return {"id": id, "status": "error", "reason": reason, "details": _evidence([])}


func _modal_input_layer(focused: Control) -> CanvasLayer:
    # Require a full-viewport input shield behind the focused branch. A
    # floating panel or an overlapping sibling alone need not be modal.
    if not focused or not _visible(focused): return null
    var layer := focused.get_canvas_layer_node()
    var branch: Node = focused
    while layer and branch != layer:
        for sibling in branch.get_parent().get_children():
            if sibling == branch: break
            if not (sibling is Panel or sibling is ColorRect): continue
            if sibling.get_mouse_filter_with_override() != Control.MOUSE_FILTER_STOP: continue
            if sibling.gui_input.get_connections().is_empty() or not _visible(sibling): continue
            if _clipped_rect(sibling).is_equal_approx(root.get_visible_rect()): return layer
        branch = branch.get_parent()
    return null


func _evidence(measure: Array) -> Dictionary:
    var bounds := root.get_visible_rect().size
    var scale := root.get_final_transform().get_scale()
    var focused := root.gui_get_focus_owner()
    var hovered := root.gui_get_hovered_control()
    var report := {"mode": _mode(), "args": _args().duplicate(true), "logical_viewport": [bounds.x, bounds.y],
        "canvas_scale": [scale.x, scale.y], "font_oversampling": root.oversampling_override,
        "focus": String(focused.name) if focused else null, "hover": String(hovered.name) if hovered else null,
        "game_disabled_3d": root.disable_3d, "work_focus": game != null and game.work_focus.active, "controls": {}}
    var modal := _modal_input_layer(focused)
    if modal: report.modal_input_layer = modal.layer
    for target: Variant in ANCHORS + _acted + measure:
        if not target is String or report.controls.has(target): continue
        var node := _control(target)
        if node: report.controls[target] = _control_state(node)
    var visible: Array[Dictionary] = []
    for node: Control in root.find_children("*", "Control", true, false):
        var action := node is BaseButton or node is LineEdit or node is TextEdit or node.focus_mode != Control.FOCUS_NONE
        var has_label: bool = (node is Label or node is RichTextLabel) and not node.text.is_empty()
        if not action and not has_label: continue
        if not _visible(node) or not _clipped_rect(node).has_area(): continue
        visible.append(_control_state(node))
    report.visible_controls = visible
    return report


func _fail(reason: String) -> void:
    printerr("UI PIXELS: ", reason)
    if not _report.is_empty():
        _report.error = reason
        _write_report()
    if is_instance_valid(game) and game.initialized:
        game.quittable = true
        await game.shutdown()
    quit(1)


func _write_report() -> bool:
    var file := FileAccess.open(OUT.path_join("results.json"), FileAccess.WRITE)
    if file and file.store_string(JSON.stringify(_report, "  ") + "\n"): return true
    printerr("UI PIXELS: Could not write results.json to ", OUT)
    return false
