extends SceneTree
## Exercise local installs, the real plugin controls, and a private island save.
const Game := preload("res://runtime/island.gd")
const Actions := preload("res://desktop/agent_game.gd")
const ID := "example.qa"
const VISOR := "nooken.visor"
const RETIRED := ["nooken.phone", "nooken.meetings", "nooken.work_corners", "example.breakwater", "nooken.star_chime", "nooken.home_assistant"]
const THEME := "example.qa-theme"
const U := preload("res://ui/paint.gd")
const Packages := preload("res://qa/fixtures/plugin_packages.gd")
const ROBOT := Packages.ROBOT + ":robot"
const LEGACY_CHARACTER := "example.qa-legacy-character"
const Clips := preload("res://world/people/character_clips.gd")
const Assets := preload("res://plugins/host/assets.gd")
const HudCatalog := preload("res://ui/hud_shortcut_catalog.gd")
const Package := preload("res://plugins/host/package.gd")
const StartupChoices := preload("res://plugins/host/startup_choices.gd")
const QA_GUEST := "res://qa/fixtures/plugin_qa.wasm"

var _app: Node
var _checks := 0
var _failures := 0


func _initialize() -> void:
    _run.call_deferred()


func _run() -> void:
    var folder := ProjectSettings.globalize_path("user://plugins-qa-%d" % Time.get_ticks_usec())
    DirAccess.make_dir_recursive_absolute(folder)
    var config := folder.path_join("qa.toml")
    var file := FileAccess.open(config, FileAccess.WRITE)
    file.store_string("[game.session]\ntutorial_enabled = false\nagent_tools_enabled = false\n")
    file.close()
    await _initial_plugin_choices(folder)
    OS.set_environment("NOOKEN_GAME_CONFIG", config)
    var profile := folder.path_join("Island")
    await _boot(profile)
    var plugins = _app.plugins
    var defaults: Array = plugins.list_plugins().filter(func(entry): return entry.enabled).map(func(entry): return entry.id)
    defaults.sort()
    var expected := ["nooken.visor", "nooken.watch"]
    for id in ["nooken.moon", "nooken.office"]:
        if not _entry(id).is_empty(): expected.append(id)
    expected.sort()
    _check(defaults == expected, "Fresh profiles enable only Nooken Watch, VR Headset and the included Moon and Office plugins")
    var network := _entry("nooken.tailscale")
    if not network.is_empty():
        _check(network.permissions == [L10n.text("Read and control the local Tailscale client, use Taildrop, and open SSH sessions")],
            "The manifest explains Tailscale client access once")
    _model_budgets()
    await _local_model()
    _model_cutaway()
    await _local_widget()
    _stock_furniture()
    _retired_theme()
    await _linked_desktop()
    _check(plugins.plugin("nooken.watch") != null, "The bundled watch is enabled on a fresh profile")
    _check(_entry(VISOR).active and _app.monitors.spatial_available() and not _app.monitors.wearing_visor(),
        "The bundled headset starts available and unworn")
    await _check_device_shortcuts()
    _press(_app.ui, "ToggleVisor")
    var visor: Node3D = _app.stage.player.get_accessory(&"nooken.visor")
    _check(_app.monitors.wearing_visor() and visor != null and visor.get_parent().name == &"Head"
        and _app.stage.player._walls._attachments.has(&"nooken.visor"), "The headset adds its mesh with wall clearance")
    _app.open("settings",{"category":"integrations"})
    _press(_app.ui, "OpenPlugins")
    _check(_app.mode == "plugins", "Settings opens the installed plugins page")
    await _plugin_navigation()
    _toggle("nooken.watch")
    _check(plugins.plugin("nooken.watch") == null and not _app.pages.has("watch"), "The toggle unloads the watch and its page")
    await process_frame
    _toggle(VISOR)
    _check(not _app.monitors.spatial_available() and not _app.monitors.wearing_visor()
        and not _app.stage.player.get_accessory(&"nooken.visor") and _app.db.settings.visor
        and not _app.stage.player._walls._attachments.has(&"nooken.visor"), "Disabling removes the headset and preserves the wear choice")
    _check(not _app.ui.shortcuts.button_for("visor") and not _app.set_visor(true), "The disabled headset has no HUD toggle or equip action")
    var wearable := Actions.call_tool(_app, "nooken_set_wearables", {"visor": true})
    _check(wearable.has("error") and not _app.monitors.wearing_visor(), "The wearables tool cannot equip a disabled headset")
    _check(not _app.pages.has("style"), "The outfit editor is absent")
    _check(not _app.pages.has("plugin_content"), "There is no standalone plugin content route")
    _app.db.settings.tutorial_step = _app.ui.Tutorial.Step.VISOR
    _app.ui.start_tutorial()
    _check(_app.ui.tutorial.step == _app.ui.Tutorial.Step.AGENT_SETUP,
        "The tutorial skips the disabled headset and reaches agent setup")
    _app.ui.tutorial._finish()

    var path := folder.path_join("plugin.zip")
    _check(_package(path, "1.0.0"), "Create a ZIP with code, a PNG, and embedded GLB models")
    var result: String = plugins.install_package(path)
    _check(result.is_empty(), "Install the package through the game manager. " + result)
    if not result.is_empty():
        await _finish()
        return
    _check(not _entry(ID).enabled and plugins.content_plugins().is_empty(), "ZIP installation waits for explicit enablement")
    await process_frame
    _toggle(ID)
    _check(_entry(ID).active, "The installed plugin enables from Settings")
    await _status()
    _check(plugins._status_labels.has(ID), "An enabled Wasm plugin returns a HUD status without a permission")
    await _localized_package()
    await _walking_events()

    _open_details(ID)
    var actions := _app.ui.find_child("PluginActions", true, false) as Control
    _check(actions and actions.find_child(_action("hello"), true, false), "The command appears in the plugin actions card")
    await _live_plugin_metrics(config)
    await _builder_objects(folder)
    _open_details(ID)
    await _host_theme(folder, config)
    await _file_viewers(folder, config)
    _open_details(ID)
    _press(_app.ui, _action("hello"))
    _press(_app.ui, _action("triangle"))
    _press(_app.ui, _action("visitor"))
    _press(_app.ui, _action("wrist"))
    var placements := _app.stage.get_node_or_null("AddonPlacements") as Node3D
    _check(placements and placements.get_child_count() == 2, "Model and character contributions appear on the island")
    _check(_app.stage.player.get_accessory(&"example.qa:wrist") != null, "A wearable attaches to the player’s wrist")
    var placed_action := _app.ui.find_child(_action("triangle"), true, false) as Button
    var worn_action := _app.ui.find_child(_action("wrist"), true, false) as Button
    _check(placed_action and placed_action.text == "Remove" and worn_action and worn_action.text == "Take off",
        "The detail updates placement and wear controls in place")
    _app.stage.arrive("cottage", Vector2.ZERO, 0.)
    if placements:
        for node: Node3D in placements.get_children():
            _check(not node.is_visible_in_tree(), "Island placements stay out of the room")

    _check(_package(path, "1.1.0", Package.API + 1), "Create an incompatible package")
    _check(not plugins.install_package(path).is_empty() and _entry(ID).active, "An incompatible replacement leaves the running plugin intact")
    _check(_package(path, "1.1.0") and plugins.install_package(path).is_empty(), "Install a new package version")
    _check(_entry(ID).version == "1.1.0" and not _entry(ID).enabled and not plugins._status_labels.has(ID),
        "Replacing a package revokes its previous activation")
    _check(_app.stage.player.get_accessory(&"example.qa:wrist") == null, "Unloading removes the wearable")
    _check(not placements or not is_instance_valid(placements) or placements.get_child_count() == 0, "Unloading removes world contributions")
    _check(plugins.set_enabled(ID, true).is_empty(), "Approve the updated version")
    await _playable_characters(folder)
    _character_import_validation(folder)
    _app.db.settings.merge({"outfit": 2, "hair": 7, "hat": 3, "skin": 5}, true)
    _check(_app.db.remember(), "Load a save with legacy outfit preferences on the next boot")
    await _app.shutdown()
    _app.queue_free()
    await process_frame
    await process_frame
    await _boot(profile)
    plugins = _app.plugins
    _check(plugins.player_characters.current == ROBOT and _app.stage.player.playable_scene != null,
        "Reopening the island restores the approved playable character")
    var legacy: Dictionary = plugins.player_characters.resolve(LEGACY_CHARACTER + ":figure")
    _check(_entry(LEGACY_CHARACTER).get("active", false) and legacy.get("model") != null,
        "An already installed static character keeps its playable model across restart")
    _check(plugins.remove_plugin(LEGACY_CHARACTER).is_empty(), "Remove the legacy test package")
    _check(plugins.remove_plugin(Packages.ROBOT).is_empty() and _app.stage.player.playable_scene == null
        and plugins.player_characters.available().is_empty(), "Removing the selected character returns the player to Kitt")
    var kitt = _app.stage.player
    _check(kitt.style == 0 and kitt._part.HatPost.visible and not kitt._part.HatSprout.visible,
        "Legacy outfit preferences do not change Kitt’s standard look")
    _check(plugins.plugin("nooken.watch") == null and _entry(ID).active, "Saved choices restore for the exact approved package")
    await _status()
    _app.open("settings",{"category":"integrations"})
    _press(_app.ui, "OpenPlugins")
    _check(RETIRED.all(func(id): return _entry(id).is_empty()), "Retired plugins stay hidden after reopening the profile")
    _check(_app.db.objects.get("legacy_whiteboard", {}).get("meeting", {}).has("elements"),
        "Retained furniture saves keep their existing metadata")
    _check(not _entry(VISOR).active and _app.db.settings.visor, "The headset stays disabled after restarting the profile")
    _toggle(VISOR)
    _check(_app.monitors.wearing_visor() and _app.stage.player.get_accessory(&"nooken.visor") != null
        and _app.ui.shortcuts.button_for("visor") != null, "Re-enabling restores the headset, HUD shortcut, and saved wear state")
    await process_frame
    _press(_app.ui, "Plugin_" + ID.validate_node_name())
    await _cancel_removal()
    _press(_app.ui, "RemovePlugin")
    _press(_app.ui, "ConfirmPluginRemoval")
    _check(_entry(ID).is_empty() and not FileAccess.file_exists(plugins.plugins_directory().path_join("plugin-" + ID + ".zip")),
        "Confirmed removal deletes the package and unloads it")
    await _local_status_reads(folder)
    await _finish()


func _status_package(path: String, id: String, port: int, endpoint: String) -> bool:
    var manifest := {"id": id, "api": Package.API, "version": "1.0.0", "name": id,
        "min_game_version": "0.1.0-beta", "wasm": "guest.wasm", "permissions": ["loopback_http"],
        "local_service": {"port": port, "status_path": endpoint}}
    return _zip(path, {"plugin.json": JSON.stringify(manifest).to_utf8_buffer(),
        "guest.wasm": FileAccess.get_file_as_bytes(QA_GUEST)}) and _app.plugins.install_package(path).is_empty()


func _local_status_reads(folder: String) -> void:
    var listener := TCPServer.new()
    _check(listener.listen(0, "127.0.0.1") == OK, "Reserve a private loopback port for plugin status reads")
    if not listener.is_listening(): return
    var port := listener.get_local_port()
    var plugins = _app.plugins
    var local = plugins._local_service
    var path := folder.path_join("service.zip")
    var ids: Array[String] = []
    for i in 8:
        var id := "example.status%d" % i
        if not _status_package(path, id, port, "/status/%d" % i) or not plugins.set_enabled(id, true).is_empty():
            _check(false, "Install and approve " + id)
            return
        ids.append(id)
    var replies: Array[String] = []
    local.response.connect(func(id: String, body: Variant):
        if body == "{}" and local.available(id): replies.append(id))
    plugins._timer.stop()
    plugins._on_interval()
    _check(local._requests.keys() == ids.slice(0, 4) and local.get_child_count() == 4,
        "Only four approved reads allocate HTTP requests while earlier polls are outstanding")
    var clients := {}
    var paths: Array[String] = []
    var reply := "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"
    var deadline := Time.get_ticks_msec() + 4000
    while not local._requests.is_empty() and Time.get_ticks_msec() < deadline:
        await process_frame
        while listener.is_connection_available(): clients[listener.take_connection()] = ""
        for peer: StreamPeerTCP in clients.keys():
            peer.poll()
            if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
                clients.erase(peer)
                continue
            if not peer.get_available_bytes(): continue
            clients[peer] += peer.get_utf8_string(peer.get_available_bytes())
            var headers: String = clients[peer]
            if not headers.contains("\r\n\r\n"): continue
            if headers.begins_with("GET ") and headers.contains("Accept: application/json"):
                paths.append(headers.get_slice(" ", 1))
            peer.put_data(reply.to_utf8_buffer())
            peer.disconnect_from_host()
            clients.erase(peer)
    paths.sort()
    replies.sort()
    _check(paths == range(8).map(func(i): return "/status/%d" % i), "Read each approved status URL exactly once")
    _check(replies == ids and local._requests.is_empty(),
        "Every waiting plugin receives one reply without another interval or duplicate poll")
    if replies != ids or not local._requests.is_empty(): return

    # Control the completion order within one frame for revocation and reentry.
    plugins._on_interval()
    var previous: HTTPRequest = local._requests[ids[0]]
    _check(_status_package(path, ids[4], port, "/replacement") and not _entry(ids[4]).enabled,
        "Replacing a waiting package revokes its approved URL")
    _check(plugins.set_enabled(ids[0], false).is_empty()
        and local._requests.size() == 4 and local._requests.has(ids[5]),
        "Disabling a live plugin gives its slot to the first waiting plugin still approved")
    _check(plugins.set_enabled(ids[0], true).is_empty(), "Reapprove a canceled plugin")
    local.response.connect(func(_id: String, _body: Variant): plugins.set_enabled(ids[6], false), CONNECT_ONE_SHOT)
    var failed: HTTPRequest = local._requests[ids[1]]
    failed.cancel_request()
    failed.request_completed.emit(HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), PackedByteArray())
    _check(not local.available(ids[1]) and local._requests.has(ids[7]) and not local._requests.has(ids[6]),
        "A failed read frees capacity after response handlers can revoke pending work")
    plugins.set_enabled(ids[2], false)
    previous.request_completed.emit(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(["Content-Type: application/json"]),
        "{}".to_utf8_buffer())
    _check(local._requests.has(ids[0]) and not local.available(ids[0]) and replies == ids,
        "Late callbacks cannot complete the new activation of a plugin")
    plugins._on_interval()
    # A second interval must not crowd out later plugins or grow the queue.
    var service := {"origin": "http://127.0.0.1:%d" % port, "status_path": "/status"}
    for i in 32: local.poll_service("example.waiting%d" % i, service)
    var waiting: int = local._pending.size()
    for i in 32: local.poll_service("example.waiting%d" % i, service)
    _check(local._requests.size() == 4 and local._pending.size() == waiting and local._pending.has("example.waiting31"),
        "Keep one waiting URL for each additional plugin even beyond the first twenty")
    listener.stop()


func _cancel_removal() -> void:
    for action in ["CancelPluginRemoval", "Escape", "MenuBack"]:
        await process_frame
        var trigger := _app.ui.find_child("RemovePlugin", true, false) as Button
        if not trigger: return
        var scroll := _app.ui.find_child("SettingsScroll", true, false) as ScrollContainer
        trigger.grab_focus()
        await process_frame
        var offset := scroll.scroll_vertical
        _check(trigger.size.x <= ceilf(trigger.get_combined_minimum_size().x), "Removal fits its label and leaves room for the plugin")
        _press(_app.ui, "RemovePlugin")
        await process_frame
        var cancel := _app.ui.find_child("CancelPluginRemoval", true, false) as Button
        var toggle := _app.ui.find_child("TogglePlugin", true, false) as Button
        _check(cancel and cancel.has_focus() and not cancel.accessibility_description.is_empty(),
            "Removing a plugin starts with a named, focused safe choice")
        _check(not toggle or not toggle.is_visible_in_tree(), "The decision replaces the plugin controls")
        if action == "Escape":
            var event := InputEventKey.new()
            event.keycode = KEY_ESCAPE
            event.pressed = true
            root.push_input(event)
            event.pressed = false
            root.push_input(event)
        else:
            _press(_app.ui, action)
        await process_frame
        await process_frame
        _check(_entry(ID).active and _app.mode == "plugin_details" and is_instance_valid(trigger)
            and trigger.is_visible_in_tree() and trigger.has_focus() and scroll.scroll_vertical == offset,
            action + " returns to the same control and leaves the plugin enabled")


func _playable_characters(folder: String) -> void:
    var plugin := Packages.ROBOT
    var source: String = Packages.ROBOT_ZIP
    var plugins = _app.plugins
    var roster = plugins.player_characters
    var stage = _app.stage
    var player = stage.player
    var installed: String = plugins.install_package(source)
    _check(installed.is_empty(), "Install a data-only playable character ZIP. " + installed)
    if installed: return
    _check(roster.available().is_empty() and _entry(plugin).permissions.is_empty(),
        "The character needs approval and no code permissions")
    _open_details(plugin)
    var action := "AddonAction_" + ROBOT.validate_node_name()
    _check(not _app.ui.find_child(action, true, false), "A disabled character ZIP has no Preview action in its settings")
    var picker: OptionButton
    _press(_app.ui, "TogglePlugin")
    await process_frame
    _check(not _app.ui.find_child(_action("hello"), true, false), "Each plugin detail shows contributions from its own ZIP")
    _press(_app.ui, action)
    var preview = _app.modules.options.character_preview
    _check(_app.mode == "player_characters" and preview.model.playable_scene != null and player.playable_scene == null,
        "Preview the ZIP character from its settings without changing the player")
    _press(_app.ui, "CancelCharacter")
    _check(_app.mode == "plugin_details" and _app.args.get("plugin") == plugin and roster.current.is_empty(),
        "Cancel returns to the same plugin settings without applying the character")
    _press(_app.ui, action)
    _press(_app.ui, "PlayCharacter")
    _check(roster.current == ROBOT and player.playable_scene != null and _app.stage.player == player,
        "Play as the model on the same player actor")
    if not player.playable_scene: return
    _check(not player._courier.suit.is_visible_in_tree() and not player._courier.face.is_visible_in_tree(),
        "The model replaces Kitt’s visible artwork")
    var motion: AnimationPlayer = player._playable.animation.player if player._playable.animation else null
    _check(motion != null and Clips.REQUIRED.all(func(clip: StringName): return motion.has_animation(clip)),
        "The installed model supplies every required player animation")
    if not motion: return
    var skeletons: Array = player._playable.find_children("*", "Skeleton3D", true, false)
    var skeleton := skeletons[0] as Skeleton3D if skeletons.size() == 1 else null
    var head := skeleton.find_bone("Head") if skeleton else -1
    var rest := skeleton.get_bone_pose_rotation(head) if head >= 0 else Quaternion.IDENTITY
    var attachment := Node3D.new()
    var socket: StringName = &"ForearmL"
    _check(player.attach_accessory(&"qa_equipment", socket, attachment) and attachment.get_parent().name == &"LeftWristSocket",
        "Equipment follows the model’s authored wrist marker")
    player.pose(0., "inspect_wrist", .06)
    _check(motion.current_animation == &"inspect_wrist", "The watch selects the authored wrist clip")
    _check(head >= 0 and not skeleton.get_bone_pose_rotation(head).is_equal_approx(rest),
        "The embedded wrist clip animates a skinned head joint")
    player.pose(0., "phone", .06)
    var marker: Node3D = player._playable.animation.socket(&"Phone")
    _check(motion.current_animation == &"phone" and marker and player.phone_socket.global_position.is_equal_approx(marker.global_position),
        "The animated handset holds to the exported phone marker")
    player.pose(0., "", .06, true, .5)
    _check(motion.current_animation == &"sit_down" and is_equal_approx(motion.current_animation_position,
        motion.get_animation(&"sit_down").length * .5), "The seat transition samples the authored clip at the chair progress")
    player.pose(0., "work", .06, true, 1.)
    _check(motion.current_animation == &"work", "Seated work plays the authored desk loop")
    player.pose(0., "phone", .06, true, 1.)
    _check(motion.current_animation == &"phone_sit", "Using the phone while seated selects the authored variant")
    player.pose(0., "", .06, false, .5)
    _check(motion.current_animation == &"stand_up", "Leaving a chair plays the authored stand transition")
    player.gesture("pickup")
    player.pose(0., "", .09, false, 0.)
    _check(motion.current_animation == &"pickup", "Picking up an item selects the authored pickup clip")
    player.gesture("build")
    player.pose(0., "", .09, false, 0.)
    _check(motion.current_animation == &"build", "Builder gestures select the authored construction clip")
    player.pose(0., "carry", .08, false, 0.)
    marker = player._playable.animation.socket(&"Carry")
    _check(motion.current_animation == &"carry" and marker and player.hand_socket.global_position.is_equal_approx(marker.global_position),
        "A held object follows the authored carry marker")
    stage.home()
    var start: Vector2 = _app.db.player
    var shoe := player._playable.find_child("FootL", true, false) as Node3D
    var pose: Transform3D = player.global_transform.affine_inverse() * shoe.global_transform if shoe else Transform3D.IDENTITY
    for _step in 21:
        stage.walk(.025, Vector2.RIGHT, false)
    _check(_app.db.player.distance_to(start) > .25, "Walk the installed character with the normal player controller")
    _check(shoe and not pose.is_equal_approx(player.global_transform.affine_inverse() * shoe.global_transform),
        "The player gait moves the model’s authored foot")
    _check(motion.current_animation == &"walk", "Controller walking plays the GLB’s walk cycle")
    for _step in 33:
        stage.walk(.025, Vector2.RIGHT, true)
    _check(motion.current_animation == &"run", "Controller sprinting plays the GLB’s run cycle")
    stage.flight.start(_app, {"area": "cottage", "spot": Vector2.ZERO, "yaw": 0.})
    stage.flight.advance(stage.flight.duration * .18)
    _check(stage.flight._playable != null and not stage.flight._skeleton.visible
        and stage.flight._playable.animation.player.current_animation == &"travel",
        "Map travel plays the character’s embedded travel clip")
    stage.flight.finish()
    _check(_app.db.area == "cottage" and player.playable_scene != null and player.is_visible_in_tree(),
        "Travel lands the same character inside a room")
    _open_details(plugin)
    _press(_app.ui, action)
    _check(plugins.set_enabled(plugin, false).is_empty() and player.playable_scene == null
        and _app.db.settings.get("player_character") == ROBOT, "Disabling the ZIP falls back to Kitt while keeping the choice")
    await process_frame
    await process_frame
    picker = _app.ui.find_child("PlayerCharacter", true, false) as OptionButton
    _check(picker and picker.disabled and preview.model.playable_scene == null,
        "The preview falls back to Kitt when the add-on is disabled")
    _app.back()
    _check(_app.mode == "plugin_details" and not _app.ui.find_child(action, true, false),
        "Back returns to the disabled character plugin")
    _check(player._courier.suit.is_visible_in_tree() and player._courier.face.is_visible_in_tree()
        and player.get_accessory(&"qa_equipment") == attachment and attachment.get_parent().name == &"ForearmL",
        "Fallback restores Kitt and moves equipment back to the host socket")
    _check(plugins.set_enabled(plugin, true).is_empty() and roster.current == ROBOT,
        "Re-enabling restores the saved character")
    await process_frame
    _press(_app.ui, action)
    picker = _app.ui.find_child("PlayerCharacter", true, false) as OptionButton
    if not picker:
        _check(false, "The add-on preview shows the character picker")
        return
    picker.select(0)
    picker.item_selected.emit(0)
    _press(_app.ui, "PlayCharacter")
    _check(roster.current.is_empty() and player.playable_scene == null and not _app.db.settings.has("player_character"),
        "Pick Kitt from the add-on preview")
    _open_details(plugin)
    _press(_app.ui, action)
    picker = _app.ui.find_child("PlayerCharacter", true, false) as OptionButton
    picker.select(1)
    picker.item_selected.emit(1)
    _press(_app.ui, "PlayCharacter")
    _check(roster.current == ROBOT, "Select an installed character from the add-on preview")
    player.detach_accessory(&"qa_equipment")
    var installed_version: String = _entry(plugin).version
    var update := folder.path_join("character-update.zip")
    _check(_character_update(source, update, true, ["run", "travel"]), "Build an update missing two required clips")
    var missing: String = plugins.install_package(update)
    _check("run, travel" in missing and roster.current == ROBOT and _entry(plugin).version == installed_version,
        "List both missing clips and keep the approved character during a rejected update")
    _check(_character_update(source, update, false) and not plugins.install_package(update).is_empty() and roster.current == ROBOT,
        "A character update with a missing asset leaves the current character in play")
    _check(_character_update(source, update, true, ["phone_sit"]) and plugins.install_package(update).is_empty()
        and roster.current.is_empty() and not _entry(plugin).active, "A valid replacement waits for fresh approval")
    _check(plugins.set_enabled(plugin, true).is_empty() and roster.current == ROBOT
        and roster.available()[0].name == "QA Playable Rig II", "Approval restores the stable character ID from the new package")
    player.pose(0., "phone", .06, true, 1.)
    _check(player._playable.animation.player.current_animation == &"sit",
        "An omitted seated variant uses the same model’s seated clip")


func _character_update(source: String, output: String, valid: bool, remove_clips: Array = []) -> bool:
    var archive := ZIPReader.new()
    if archive.open(source) != OK: return false
    var manifest: Dictionary = JSON.parse_string(archive.read_file("plugin.json").get_string_from_utf8())
    var model := archive.read_file(manifest.playable_characters[0].asset)
    archive.close()
    if not remove_clips.is_empty():
        var size := model.decode_u32(12)
        var json: Dictionary = JSON.parse_string(model.slice(20, 20 + size).get_string_from_utf8())
        json.animations = json.animations.filter(func(clip: Dictionary): return clip.name not in remove_clips)
        model = _binary_model(json, model.slice(28 + size))
        if "run" in remove_clips:
            _check(Assets.model(model).has("error"), "Static models and wearables reject embedded character animations")
    manifest.version = "1.2.0"
    manifest.playable_characters[0].name = "QA Playable Rig II"
    var files := {"plugin.json": JSON.stringify(manifest).to_utf8_buffer()}
    if valid: files[manifest.playable_characters[0].asset] = model
    return _zip(output, files)


func _character_import_validation(folder: String) -> void:
    var manifest := {"api": Package.API, "min_game_version": "0.1.0-beta", "id": LEGACY_CHARACTER,
        "name": "QA legacy character", "version": "1.0.0",
        "playable_characters": [{"id": "figure", "name": "QA figure", "asset": "figure.glb"}]}
    var model := _glb(.3)
    var archive := folder.path_join("missing-clips.zip")
    var files := {"plugin.json": JSON.stringify(manifest).to_utf8_buffer(), "figure.glb": model}
    _check(_zip(archive, files), "Build a playable ZIP with no animation table")
    var plugins = _app.plugins
    var required := ", ".join(PackedStringArray(Clips.REQUIRED))
    _app.open("plugins")
    _app.modules.options.plugin_settings._install(archive)
    var feedback := _app.ui.find_child("PluginFeedback", true, false) as Label
    _check(feedback and feedback.is_visible_in_tree() and "figure.glb" in feedback.text
        and required in feedback.text and _entry(LEGACY_CHARACTER).is_empty(),
        "The ZIP installer lists all missing clips and leaves the package uninstalled")

    var size := model.decode_u32(12)
    var json: Dictionary = JSON.parse_string(model.slice(20, 20 + size).get_string_from_utf8())
    json.animations = []
    var incoming: String = plugins.plugin_uploads_directory().path_join("empty-clips.zip")
    _check(_zip(incoming, files.merged({"figure.glb": _binary_model(json, model.slice(28 + size))}, true)),
        "Build a playable ZIP with an empty animation table")
    var inspection: Dictionary = plugins.agent_install_package("empty-clips.zip", "", "", false)
    _check(required in inspection.get("error", "") and not inspection.has("digest"),
        "Agent inspection lists all required clips when the archive has no animations")

    # Simulate a package approved on a version that admitted static characters.
    var destination: String = plugins.plugins_directory().path_join("plugin-" + LEGACY_CHARACTER + ".zip")
    _check(DirAccess.copy_absolute(archive, destination) == OK, "Restore a previously installed static ZIP fixture")
    _app.db.settings.get_or_add("plugins", {})[LEGACY_CHARACTER] = FileAccess.get_sha256(destination)
    _app.db.remember()


func _walking_events() -> void:
    var subscribed := Package._manifest({"id": "example.subscribed", "api": Package.API, "min_game_version": "0.1.0-beta", "name": "Subscribed",
        "version": "1.0.0", "wasm": "plugin.wasm", "events": ["walking_path_drawn"]}, {}, false)
    _check(not subscribed.has("error") and subscribed.permissions.is_empty(), "Walking events need only an event subscription")

    _app.close_all()
    var plugins = _app.plugins
    var chime: AudioStream = _app.sound._FX.star_chime
    for voice in _app.sound._voices:
        if voice.stream != chime: continue
        voice.stop()
        voice.stream = null
    plugins._clear_status(ID)
    var points := PackedVector2Array([Vector2.ZERO, Vector2(-21, 40), Vector2(33, 51)])
    for i in 2:
        _app.stage.footpath.walking_path_drawn.emit(points)
    var jobs: Array = plugins._jobs.filter(func(job): return job.plugin == ID and job.event == "walking_path_drawn")
    _check(jobs.size() == 2 and jobs[0].data.points == [[0, 0], [-21, 40], [33, 51]],
        "Identical completed strokes enqueue separate events with ordered pixel pairs")
    await _status()
    _check(plugins._status_labels.has(ID) and _app.sound._voices.any(func(voice): return voice.stream == chime),
        "The installed guest handles the drawing event and plays the built-in chime without a permission")


func _check_device_shortcuts() -> void:
    var shortcuts = _app.ui.shortcuts
    _check(shortcuts.pins.top == HudCatalog.DEFAULT_TOP, "The top defaults include Devices, the headset and Pockets")
    _app.open("hud_shortcuts")
    var ui: Control = _app.ui.screen
    _check(ui.find_child("HudAdd_watch",true,false) != null and ui.find_child("HudAdd_build",true,false) == null,
        "Devices recommends wearables")
    var directory = _app.modules.devices
    var uid: String = _app.db.native.uid()
    _app.db.devices.hubs.append({"id": uid, "type": "dashboard", "name": "Test dashboard",
        "url": "https://unit.invalid/"})
    directory.links.changed.emit()
    var pin := HudCatalog.PAIRED_DEVICE + uid
    _press(ui, "HudAdd_" + pin)
    await process_frame
    _press(ui, "HudTab_bottom")
    _check(ui.find_child("HudAdd_islands",true,false) != null and ui.find_child("HudAdd_watch",true,false) == null,
        "App Shortcuts recommends tools outside Devices")
    _press(ui, "HudDone")
    _check(pin in _app.db.settings.get("hud_shortcuts",{}).get("top",[]), "The paired device pin saves its stable ID")
    _press(ui, "Hud_" + pin)
    _check(_app.mode == "devices" and directory.selected == uid, "A paired device shortcut opens its controls")
    _app.close_all()
    var renamed: Dictionary = directory.links.save("hub", uid, "Renamed dashboard", "https://unit.invalid", "")
    var button: Button = shortcuts.button_for(pin)
    _check(renamed.get("id") == uid and button and button.accessibility_name == "Renamed dashboard",
        "Renaming the paired device updates its shortcut")
    _check(directory.links.remove(uid) and not shortcuts.button_for(pin),
        "Removing the paired device clears its shortcut from the HUD")
    shortcuts.pins = shortcuts.defaults()
    shortcuts.save()


func _live_plugin_metrics(config: String) -> void:
    await _status()
    var action := _app.ui.find_child(_action("hello"),true,false) as Button
    var status: Label = _app.plugins._status_labels.get(ID)
    _check(action != null and status != null, "Show the installed package's command and status together")
    if not action or not status: return
    var style: StyleBoxFlat = action.get_theme_stylebox("normal")
    var pressed: StyleBoxFlat = action.get_theme_stylebox("pressed")
    var held: StyleBoxFlat = action.get_theme_stylebox("hover_pressed")
    _check(pressed.bg_color == Color("62a7a9") and held.bg_color == pressed.bg_color,
        "Use the installed pressed fill while the pointer stays over the command")
    _check(action.get_theme_color("font_pressed_color") == Color("203d3e") and
        action.get_theme_color("font_hover_pressed_color") == Color("192745"),
        "An explicit hover-pressed ink takes precedence in the same palette layer")
    var original := FileAccess.get_file_as_string(config)
    var patch := FileAccess.open(config, FileAccess.WRITE)
    patch.store_string(original + "\n[ui.metrics]\nbutton_compact = 40\nfont_caption = 16\nfont_small = 18\nspace_gap = 12\nradius_small = 8\n" +
        "\n[ui.palette.shared.plugins.example.qa]\nmint_hover_pressed = \"#80b6bd\"\npine_pressed_text = \"#142424\"\n")
    patch.close()
    var deadline := Time.get_ticks_msec() + 6000
    while action.custom_minimum_size.y != 40 and Time.get_ticks_msec() < deadline:
        await create_timer(.05).timeout
    _check(action.custom_minimum_size.y == 40 and action.get_theme_font_size("font_size") == 18
        and style.content_margin_left == 12 and style.corner_radius_top_left == 8,
        "Update the installed ZIP's existing button without reloading the guest")
    _check(status.get_theme_font_size("font_size") == 16, "Apply the independent caption change to its HUD status")
    _check(held.bg_color == Color("80b6bd") and pressed.bg_color == Color("62a7a9") and
        action.get_theme_color("font_pressed_color") == Color("142424") and
        action.get_theme_color("font_hover_pressed_color") == Color("142424"),
        "Reload the command in place and prefer the local pressed role over authored colors")
    patch = FileAccess.open(config, FileAccess.WRITE)
    patch.store_string(original)
    patch.close()


func _host_theme(folder: String, config: String) -> void:
    var plugins = _app.plugins
    var id := Packages.PAINT
    var sample: String = Packages.PAINT_ZIP
    var action := _app.ui.find_child(_action("hello"), true, false) as Button
    var back := _app.ui.find_child("MenuBack", true, false) as Button
    _check(action != null and back != null, "Host theme test finds the plugin command and Settings Back control")
    if not action or not back: return
    var addon_state: StyleBoxFlat = action.get_theme_stylebox("normal")
    var native_state: StyleBoxFlat = back.get_theme_stylebox("normal")
    var focus_ring: StyleBoxFlat = back.get_theme_stylebox("focus")
    var category := U.category(_app.ui.play, "Theme QA", "settings", func(): pass)
    U.set_category(category, true)
    category.hide()
    var navigation: StyleBoxFlat = category.get_theme_stylebox("normal")
    var prior_appearance := U.Palette.dark
    var deadline := Time.get_ticks_msec() + 6000
    while U.px(U.CAPTION) != 14 and Time.get_ticks_msec() < deadline:
        await create_timer(.025).timeout

    _check(plugins.install_package(sample).is_empty() and not _entry(id).enabled
        and _entry(id).permissions.is_empty(), "Install QA Paint Metrics without an access permission and wait for enablement")
    for mode: String in ["light", "dark"]:
        U.apply_theme(mode)
        var stock_native := native_state.bg_color
        var stock_addon := addon_state.bg_color
        var stock_focus := focus_ring.border_color
        var stock_navigation := navigation.bg_color
        _check(action.get_theme_font_size("font_size") == 16 and addon_state.content_margin_left == 10,
            "Installed but disabled host theme leaves stock Paint metrics in " + mode)
        action.grab_focus()
        _check(plugins.set_enabled(id, true).is_empty(), "Approve the host theme in " + mode)
        await process_frame
        _check(is_instance_valid(action) and action.has_focus() and
            action.get_theme_stylebox("normal") == addon_state and back.get_theme_stylebox("normal") == native_state,
            "Keep the visible add-on command, native action and keyboard focus in " + mode)
        if not is_instance_valid(action): return
        var dark := mode == "dark"
        _check(native_state.bg_color == Color("353149" if dark else "f2ebff")
            and addon_state.bg_color == native_state.bg_color,
            "Apply shared theme colors to both existing action styles in " + mode)
        _check(back.get_theme_font_size("font_size") == 17 and native_state.content_margin_left == 13
            and native_state.border_width_left == 2 and action.get_theme_font_size("font_size") == 17
            and U.px(U.CAPTION) == 15 and addon_state.content_margin_left == 11,
            "Apply type, insets and outlines through normal Paint presets in " + mode)
        _check(focus_ring.border_color == Color("dec6ff" if dark else "834cde")
            and focus_ring.border_width_top == 3 and native_state.corner_radius_top_left == 8
            and navigation.bg_color == Color("423564" if dark else "e6d9f9"),
            "Apply keyboard focus, corners and scoped navigation through Paint in " + mode)
        _check(action.get_theme_stylebox("pressed").bg_color == Color("62a7a9"),
            "Retain the add-on author’s explicit color in " + mode)
        _check(plugins.set_enabled(id, false).is_empty() and native_state.bg_color == stock_native
            and addon_state.bg_color == stock_addon and action.get_theme_font_size("font_size") == 16
            and focus_ring.border_color == stock_focus and focus_ring.border_width_top == 2
            and native_state.corner_radius_top_left == 12 and navigation.bg_color == stock_navigation,
            "Disabling the host theme restores both controls in " + mode)

    _check(plugins.set_enabled(id, true).is_empty(), "Re-enable the data-only ZIP")
    var original := FileAccess.get_file_as_string(config)
    var patch := FileAccess.open(config, FileAccess.WRITE)
    patch.store_string(original + "\n[ui.metrics]\nfont_caption = 14\nfont_small = 16\nspace_gap = 10\nline_focus = 2\n" +
        "\n[ui.palette.shared]\nbutton_face = \"#c7ace8\"\n" +
        "\n[ui.palette.shared.plugins.example.qa]\nmint = \"$selected_surface_dark\"\n" +
        "\n[ui.palette.shared.settings]\nnavigation = \"#d4c1ef\"\n" +
        "\n[ui.colors]\nselected_surface_dark = \"#47546d\"\n")
    patch.close()
    deadline = Time.get_ticks_msec() + 6000
    while addon_state.bg_color != Color("47546d") and Time.get_ticks_msec() < deadline:
        await create_timer(.025).timeout
    _check(native_state.bg_color == Color("c7ace8") and addon_state.bg_color == Color("47546d")
        and action.get_theme_font_size("font_size") == 16 and addon_state.content_margin_left == 10
        and U.px(U.CAPTION) == 14 and focus_ring.border_width_top == 2 and navigation.bg_color == Color("d4c1ef"),
        "Explicit local roles, referenced variables and stock-valued metrics override the theme")
    patch = FileAccess.open(config, FileAccess.WRITE)
    patch.store_string(original)
    patch.close()
    deadline = Time.get_ticks_msec() + 6000
    while action.get_theme_font_size("font_size") != 17 and Time.get_ticks_msec() < deadline:
        await create_timer(.025).timeout
    _check(native_state.bg_color == Color("353149") and addon_state.bg_color == native_state.bg_color
        and focus_ring.border_width_top == 3 and navigation.bg_color == Color("423564"),
        "Removing the local patch returns to the approved theme")
    _check(plugins.remove_plugin(id).is_empty() and _entry(id).is_empty()
        and action.get_theme_font_size("font_size") == 16 and native_state.border_width_left == U.px(U.BUTTON_OUTLINE),
        "Removing an active host theme restores stock styling and forgets approval")
    _check(plugins.install_package(sample).is_empty() and not _entry(id).enabled and plugins.remove_plugin(id).is_empty(),
        "Reinstalling the same archive requires fresh approval")
    category.queue_free()
    U.apply_theme("dark" if prior_appearance else "light")
    _reject_host_themes(folder, sample)


func _reject_host_themes(folder: String, sample: String) -> void:
    var archive := ZIPReader.new()
    if archive.open(sample) != OK:
        _check(false, "Read the QA Paint Metrics fixture")
        return
    var base: Dictionary = JSON.parse_string(archive.read_file("plugin.json").get_string_from_utf8())
    archive.close()
    var rejected := {
        "a sensitive permission": {"permissions": ["system_metrics"]},
        "unreadable menu text": {"host_theme": {"colors": {"shared": {"ink": "#fafafa", "paper": "#ffffff"}}}},
        "light text matching the bundled dialog background": {"host_theme": {"colors": {"light": {"ink": "#fff7de"}}}},
        "a dark dialog background matching its bundled text": {"host_theme": {"colors": {"dark": {"paper": "#ffffff"}}}},
        "arbitrary settings": {"host_theme": {"metrics": {"font_scale": 1}}},
        "out-of-bounds insets": {"host_theme": {"metrics": {"space_gap": 15}}},
        "fractional type sizes": {"host_theme": {"metrics": {"font_caption": 15.5}}},
        "transparent host colors": {"host_theme": {"colors": {"shared": {"active": "#ffffff00"}}}},
        "undefined roles": {"host_theme": {"colors": {"shared": {"missing_qa_role": "#012345"}}}},
        "numeric palette parameters": {"host_theme": {"colors": {"shared": {"button_hover_blend": "#012345"}}}},
        "plugin namespace roles": {"host_theme": {"colors": {"dark": {"plugins.example.qa.mint": "#012345"}}}},
        "plugin default roles": {"host_theme": {"colors": {"dark": {"plugin_defaults.example.qa.white": "#012345"}}}},
    }
    var path := folder.path_join("invalid-theme.zip")
    for label: String in rejected:
        var manifest := base.duplicate(true)
        manifest.merge(rejected[label], true)
        var zip := ZIPPacker.new()
        if zip.open(path) != OK or zip.start_file("plugin.json") != OK:
            _check(false, "Create a theme fixture with " + label)
            break
        zip.write_file(JSON.stringify(manifest).to_utf8_buffer())
        zip.close_file()
        zip.close()
        var problem: String = _app.plugins.install_package(path)
        var readability := label in ["unreadable menu text", "light text matching the bundled dialog background",
            "a dark dialog background matching its bundled text"]
        _check(not problem.is_empty() and (not readability or "too little contrast" in problem)
            and _entry(Packages.PAINT).is_empty(), "Reject a host theme with " + label + " " + problem)


func _file_viewers(folder: String, config: String) -> void:
    var plugins = _app.plugins
    var palette := U.Palette.dark
    var coat := U.sheet(_app.ui.play, &"plugins.example.qa.paper")
    var fill: StyleBoxFlat = coat.get_theme_stylebox("panel")
    U.apply_theme("light")
    _check(fill.bg_color == Color("daedd6"), "A visible plugin panel uses its author’s light palette")
    U.apply_theme("dark")
    _check(fill.bg_color == Color("31492c"), "Changing appearance repaints the existing panel")

    var zip := ZIPPacker.new()
    var theme_path := folder.path_join("theme.zip")
    var theme := {"id": THEME, "name": "QA colors", "version": "1.0.0", "api": Package.API, "min_game_version": "0.1.0-beta",
        "color_overrides": {ID: {"shared": {"paper": "#535ea9"}}}}
    zip.open(theme_path)
    zip.start_file("plugin.json")
    zip.write_file(JSON.stringify(theme).to_utf8_buffer())
    zip.close_file()
    zip.close()
    _check(plugins.install_package(theme_path).is_empty() and _entry(THEME).permissions.is_empty()
        and fill.bg_color == Color("31492c"), "The color theme waits for enablement without requesting access")
    _check(plugins.set_enabled(THEME, true).is_empty() and fill.bg_color == Color("535ea9"),
        "An approved code-free theme repaints another plugin")

    var packet := await _import(folder, "Report.QAFORMAT", "managed contents".rpad(8500, " "))
    var print_file := await _import(folder, "Square.gcode",
        "G90\nM83\nG0 X10 Y10 Z0.2\nG1 X30 E1\nG1 Y30 E1\nG1 X10 E1\nG1 Y10 E1\n")
    if packet.is_empty() or print_file.is_empty():
        _check(false, "Import both viewer fixtures as normal island files")
        coat.queue_free()
        return
    var read: Array[Dictionary] = []
    _app.service.request("plugin_file_preview", {"asset": _app.db.objects[packet].asset},
        func(data: Dictionary): read.append(data))
    for _frame in 80:
        if read: break
        await create_timer(.025).timeout
    _check(read.size() == 1 and read[0].get("size") == 8500 and read[0].get("truncated") == true
        and Marshalls.base64_to_raw(read[0].base64).size() == 8192, "A guest can receive only the documented prefix of a managed file")
    _app.use(packet)
    for _frame in 80:
        if _has_preview(): break
        await create_timer(.025).timeout
    _check(_app.mode == "plugin_file_viewer" and _has_preview(), "A case-insensitive registered extension renders Wasm preview text")
    _app.use(print_file)
    _check(_app.mode == "plugin_file_viewer", "The approved file viewer opens G-code")

    var original := FileAccess.get_file_as_string(config)
    var patch := FileAccess.open(config, FileAccess.WRITE)
    patch.store_string(original + "\n[ui.colors]\nqa_override = \"#62255b\"\n" +
        "\n[ui.palette.dark.plugins.example.qa]\npaper = \"$qa_override\"\n" +
        "\n[plugins.file_viewers]\ngcode = \"example.qa:packet\"\n")
    patch.close()
    for _frame in 60:
        if fill.bg_color == Color("62255b"): break
        await create_timer(.025).timeout
    _check(fill.bg_color == Color("62255b"), "The game’s TOML palette wins over enabled theme packages")
    _app.use(print_file)
    _check(_app.mode == "plugin_file_viewer", "A configured file viewer opens its declared extension")
    _check(plugins.set_enabled(ID,false).is_empty() and _app.mode != "plugin_file_viewer",
        "Disabling the guest dismisses its open preview")
    _app.use(print_file)
    _check(_app.mode == "item", "G-code returns to File details when its approved viewer is disabled")
    patch = FileAccess.open(config, FileAccess.WRITE)
    patch.store_string(original)
    patch.close()
    _check(plugins.set_enabled(THEME,false).is_empty()
        and plugins.set_enabled(ID,true).is_empty(),
        "Restore the viewer registrations after toggling the plugins")
    U.apply_theme("dark" if palette else "light")
    coat.queue_free()


func _import(folder: String, filename: String, content: String) -> String:
    var path := folder.path_join(filename)
    var file := FileAccess.open(path,FileAccess.WRITE)
    file.store_string(content)
    file.close()
    _app.service.queue_import(PackedStringArray([path]))
    for _frame in 100:
        for item: Dictionary in _app.db.objects.values():
            if item.get("filename") == filename: return item.id
        await create_timer(.025).timeout
    return ""


func _has_preview() -> bool:
    for label: Label in _app.ui.overlay.find_children("*","Label",true,false):
        if label.text == "The plugin opened the file." and label.is_visible_in_tree(): return true
    return false


func _initial_plugin_choices(folder: String) -> void:
    var config := folder.path_join("setup.toml")
    var file := FileAccess.open(config, FileAccess.WRITE)
    file.store_string("[game.session]\ntutorial_enabled = false\nagent_tools_enabled = false\n[plugins]\nvisor_enabled = false\n")
    file.close()
    OS.set_environment("NOOKEN_GAME_CONFIG", config)
    var profile := folder.path_join("SetupIsland")
    var selection := {"nooken.watch": false, VISOR: true, ID: true}
    _check(StartupChoices.save(profile, selection), "First-run setup can write plugin choices before the island exists")
    await _boot(profile)
    var stored: Dictionary = _app.db.prefs("settings").get("plugins", {})
    _check(not _entry("nooken.watch").enabled and not _entry("nooken.watch").active
        and _entry(VISOR).active, "Setup choices apply before plugin activation and override stock defaults")
    _check(stored.get("nooken.watch") == false and stored.get(VISOR) == true and not stored.has(ID)
        and not FileAccess.file_exists(StartupChoices.path(profile)),
        "Setup choices are saved on the island without granting approval to other packages")
    _check(_app.plugins.set_enabled("nooken.watch", true).is_empty(), "Settings can change the initial plugin choice")
    await _app.shutdown()
    _app.queue_free()
    await process_frame
    _check(StartupChoices.save(profile, selection), "Stage a retry of the original setup choices")
    await _boot(profile)
    _check(_entry("nooken.watch").active and not FileAccess.file_exists(StartupChoices.path(profile)),
        "A retry preserves the player's saved plugin choice")
    await _app.shutdown()
    _app.queue_free()
    await process_frame


func _boot(profile: String) -> void:
    _app = Game.new()
    _app.qa_path = profile
    root.add_child(_app)
    await _app.started


func _model_budgets() -> void:
    # A reused indexed mesh costs the same on every instance.
    var positions := PackedFloat32Array([0., 0., 0., 1., 0., 0., 0., 1., 0.]).to_byte_array()
    var faces := PackedByteArray()
    faces.resize(25_000 * 3)
    for i in faces.size(): faces[i] = i % 3
    var payload := positions + faces
    var model := {"asset":{"version":"2.0"}, "scene":0, "scenes":[{"nodes":[0,1,2]}],
        "nodes":[{"mesh":0},{"mesh":0},{"mesh":0}],
        "meshes":[{"primitives":[{"attributes":{"POSITION":0},"indices":1}]}],
        "buffers":[{"byteLength":payload.size()}],
        "bufferViews":[{"buffer":0,"byteLength":positions.size()},
            {"buffer":0,"byteOffset":positions.size(),"byteLength":faces.size()}],
        "accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3","min":[0,0,0],"max":[1,1,0]},
            {"bufferView":1,"componentType":5121,"count":faces.size(),"type":"SCALAR"}]}
    var glb := _binary_model(model, payload)
    _check(Assets._check_glb(glb, false).is_empty(), "Static indexed models allow 75,000 triangles")
    _check(not Assets._check_glb(glb, true).is_empty(), "Playable models keep their smaller triangle budget")
    model.nodes.append({"mesh":0})
    model.scenes[0].nodes.append(3)
    _check(not Assets._check_glb(_binary_model(model, payload), false).is_empty(),
        "The static triangle budget counts repeated instances")
    model.nodes = [{"mesh":0}]
    model.scenes[0].nodes = [0]
    var surface: Dictionary = model.meshes[0].primitives[0]
    model.meshes[0].primitives = [surface, surface, surface, surface]
    _check(not Assets._check_glb(_binary_model(model, payload), false).is_empty(),
        "The static triangle budget also counts all surfaces")


func _local_model() -> void:
    var listener := TCPServer.new()
    _check(listener.listen(0, "127.0.0.1") == OK, "Reserve a private port for a sample gallery")
    var view := {"title": "Sculpture", "image": "poster", "model": "/gallery/object"}
    var manifest := {"id": "example.gallery", "name": "Gallery", "api": 1, "version": "1.0.0",
        "min_game_version": "0.2.1-beta", "wasm": "gallery.wasm", "permissions": ["loopback_http"],
        "commands": [{"id": "show", "name": "Show"}],
        "local_service": {"port": listener.get_local_port(), "command": "show", "ui": {"entry": "main",
            "views": {"main": view}, "images": {"poster": {"path": "/poster", "alt": "Sculpture"}}}}}
    _check(Package._manifest(manifest, {}, false).has("error"), "Model views declare the first compatible release")
    manifest.min_game_version = "0.2.2-beta"
    for invalid: Variant in ["", "https://example.org/object", "//example.org", "/../other", "/object?q=1", 3]:
        view.model = invalid
        _check(Package._manifest(manifest, {}, false).has("error"), "Model URLs use fixed loopback paths")
    view.model = "/gallery/object"
    view.refresh = 1
    _check(Package._manifest(manifest, {}, false).has("error"), "Live images cannot repeatedly import models")
    view.erase("refresh")
    view.data = "/gallery/data"
    _check(Package._manifest(manifest, {}, false).has("error"), "Model views do not also request a page of data")
    view.erase("data")
    view.image = "missing"
    _check(Package._manifest(manifest, {}, false).has("error"), "The fallback must be a declared image")
    view.image = "poster"
    var clean := Package._manifest(manifest, {}, false)
    _check(not clean.has("error"), "Accept a static model with a fallback image")
    if clean.has("error"): return
    var service: Dictionary = clean.local_service
    _check(service.origin + "/gallery/object" in Package.access(clean), "Review includes the model endpoint")
    for valid in [false, true]:
        var body: Control = _app.ui.window("Gallery", roundi(U.px(U.BOOK_WIDTH)), 0)
        var panel := preload("res://plugins/host/local_panel.gd").new()
        panel.setup(body, service, service.ui.views.main, null, Callable(), func(): return true)
        var photo := body.find_child("PluginWindowImage", true, false) as TextureRect
        var deadline := Time.get_ticks_msec() + 5000
        var paths := []
        while not photo.texture and Time.get_ticks_msec() < deadline:
            await process_frame
            if not listener.is_connection_available(): continue
            var peer := listener.take_connection()
            var headers := ""
            while not headers.contains("\r\n\r\n") and Time.get_ticks_msec() < deadline:
                peer.poll()
                if peer.get_available_bytes(): headers += peer.get_utf8_string(peer.get_available_bytes())
                await process_frame
            var path := headers.get_slice(" ", 1)
            paths.append(path)
            var payload := _glb(.5) if valid else "invalid".to_ascii_buffer()
            if path == "/poster": payload = Image.create_empty(8, 8, false, Image.FORMAT_RGBA8).save_png_to_buffer()
            if valid and paths.size() == 1: payload.clear()
            var status := "202 Accepted" if payload.is_empty() else "200 OK"
            var response := "HTTP/1.1 %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status, payload.size()]
            peer.put_data(response.to_ascii_buffer() + payload)
            peer.disconnect_from_host()
        var viewport := photo.find_child("PluginWindowModel", true, false) as SubViewport
        if valid:
            _check(paths == ["/gallery/object", "/gallery/object"] and viewport != null and viewport.own_world_3d,
                "A pending model becomes an isolated 3D view")
            if viewport:
                var camera := viewport.get_camera_3d()
                var initial := camera.transform
                var size := camera.size
                var drag := InputEventMouseMotion.new()
                drag.relative = Vector2(25, 12)
                drag.button_mask = MOUSE_BUTTON_MASK_LEFT
                photo.gui_input.emit(drag)
                _check(camera.transform != initial, "Drag turns the model view")
                _press(body, "PluginModelZoomIn")
                _check(camera.size < size, "Zoom in enlarges the model")
                drag.shift_pressed = true
                photo.gui_input.emit(drag)
                _check(camera.h_offset < 0. and camera.v_offset > 0., "Shift-drag moves the enlarged view")
                _press(body, "PluginModelReset")
                _check(camera.transform.is_equal_approx(initial) and is_equal_approx(camera.size, size)
                    and camera.h_offset == 0. and camera.v_offset == 0., "Reset restores the starting angle and fit")
                var key := InputEventKey.new()
                key.pressed = true
                key.keycode = KEY_RIGHT
                photo.gui_input.emit(key)
                _check(not camera.transform.is_equal_approx(initial), "Arrow keys rotate the model")
                key.keycode = KEY_HOME
                photo.gui_input.emit(key)
                _check(camera.transform.is_equal_approx(initial), "Home resets the model")
        else:
            _check(paths == ["/gallery/object", "/poster"] and photo.texture is ImageTexture and not viewport,
                "Invalid geometry falls back to the approved image")
        _app.close_all()
        await process_frame
    listener.stop()


func _model_cutaway() -> void:
    const Cutaway := preload("res://world/cutaway.gd")
    var solid := StandardMaterial3D.new()
    var glass := StandardMaterial3D.new()
    glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    glass.albedo_color = Color(1., 1., 1., .2)
    var model := ArrayMesh.new()
    for paint in [solid, glass]:
        model.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
        model.surface_set_material(model.get_surface_count() - 1, paint)
    var blocker := Node3D.new()
    var panel := MeshInstance3D.new()
    panel.mesh = model
    blocker.add_child(panel)
    var inner := panel.duplicate() as MeshInstance3D
    blocker.add_child(inner)
    var other := panel.duplicate() as MeshInstance3D
    var renderer := Cutaway._gl
    for compatibility in [false, true]:
        Cutaway._gl = compatibility
        Cutaway.apply(blocker, .4, 0.)
        var faded := panel.get_active_material(0) as BaseMaterial3D
        _check(faded != solid and faded.next_pass is ShaderMaterial and faded.next_pass.render_priority < 0,
            "An imported solid writes the nearest depth before fading")
        _check(inner.get_active_material(0) == faded and not panel.get_active_material(1).next_pass,
            "All parts share the depth pass without sealing transparent windows")
        _check(other.get_active_material(0) == solid and not solid.next_pass and is_equal_approx(glass.albedo_color.a, .2),
            "The cutaway leaves the source and other placements untouched")
        Cutaway.apply(other, .5, 0.)
        Cutaway.apply(blocker, .75, .4)
        if compatibility:
            _check(is_equal_approx(faded.albedo_color.a, .25) and is_equal_approx(panel.get_active_material(1).albedo_color.a, .05)
                and is_equal_approx(other.get_active_material(0).albedo_color.a, .5),
                "OpenGL scales each placement from the original solid and glass opacity")
        Cutaway.apply(other, 0., .5)
        Cutaway.apply(blocker, 0., .75)
        _check(panel.get_active_material(0) == solid and panel.get_active_material(1) == glass and not inner.get_surface_override_material(0),
            "Walking out of the sightline restores the model's original materials")
    Cutaway._gl = renderer
    blocker.free()
    other.free()


func _local_widget() -> void:
    const Widget := preload("res://plugins/host/local_widget.gd")
    const Artwork := preload("res://plugins/host/local_widget_art.gd")
    _check(Artwork.description({"key":"f1"}).columns == 1, "Widget art defaults to a still")
    for invalid: Variant in [null, "image", {"key":"https://example.org/"}, {"key":"ab\r\nHeader: x"},
            {"key":"a", "columns":1.5}, {"key":"b", "rows":9, "columns":8, "fps":1},
            {"key":"c", "fps":100}, {"key":"d", "columns":2}, {"key":"e", "columns":"4"}]:
        _check(Artwork.description(invalid).is_empty(), "Reject malformed or over-budget widget artwork")
    var widget := Widget.new()
    var hud = _app.ui.widgets
    var key := "example.local-widget"
    var actions: Array[String] = []
    var service := {"ui":{"widget":{"image":""}}}
    widget.mount(hud, key, "Sample", null, func(): actions.append("main"),
        func(): actions.append("shortcut"), "Open image", "eye", service)
    widget.update(JSON.stringify({"widget":{"title":"Task", "progress":0, "status":"Working",
        "notes":["Loaded"], "detail":"Time remaining", "art":{"key":"ab"}}}))
    await process_frame
    _check(widget._art == null and widget._percent.text == "0%" and "Loaded" in widget._card.tooltip_text,
        "Widget with no declared art ignores data-provided images and keeps zero progress and hover notes")
    widget._button.pressed.emit()
    widget._card.pressed.emit()
    _check(actions == ["shortcut", "main"], "Secondary widget action stays separate from the card")
    widget.update(null)
    _check(not widget._meter.visible and not widget._detail.visible and "Loaded" not in widget._card.tooltip_text,
        "A failed poll clears stale widget details")
    widget.unmount()
    await process_frame
    _check(key not in hud.available_ids(), "Unmounting a local widget removes its HUD entry")


func _stock_furniture() -> void:
    var db = _app.db
    for id: String in RETIRED: db.settings.get_or_add("plugins", {})[id] = true
    _check(db.remember(), "Store legacy plugin choices in the test profile")
    _check(RETIRED.all(func(id): return _entry(id).is_empty()), "Removed plugins are absent from Settings")
    _check(not ["phone","camera","album","tuner","projects","corner_settings","meetings","meeting","web_photo",
        "home_assistant","home_reconnect","home_link","home_disconnect"].any(func(page):
        return _app.pages.has(page)), "Retired pages are absent from the game")
    var props := preload("res://world/props.gd")
    for kind in ["whiteboard","meeting_tv","conference_table","meeting_banner","handout","files_drawer","tuner"]:
        var model := props.make(kind, 2)
        _check(db.build_kind_enabled(kind) and U.Art.icon(kind, 2) and model.get_child_count() > 0,
            db.catalog[kind].name + " is stock furniture with a portrait and model")
        model.free()
    var board: Dictionary = db.incoming(db.create("whiteboard","legacy_whiteboard"))
    board.meeting = {"elements":[{"type":"sticky","x":80,"y":40,"text":"Keep the board"}]}
    _check(db.change({"put":[board]}).is_empty() and not _app.plugins.item_view("whiteboard"),
        "An existing whiteboard keeps its data with no plugin item action")


func _retired_theme() -> void:
    var plugins = _app.plugins
    var id := "example.breakwater"
    var manifest := {"id": id, "name": "Retired theme fixture", "api": Package.API, "version": "1.0.0",
        "min_game_version": "0.1.0-beta",
        "host_theme": {"colors": {"shared": {"fog": "#f3f6fa"}}}}
    var path: String = plugins.plugins_directory().path_join("plugin-" + id + ".zip")
    _check(_zip(path, {"plugin.json": JSON.stringify(manifest).to_utf8_buffer()}), "Seed a retired ZIP in the profile")
    _check(plugins.install_package(path) == "This plugin has been retired." and _entry(id).is_empty(),
        "The retired package cannot be imported")

func _linked_desktop() -> void:
    _app.open("computer", {"id":"shore"})
    _check(_app.mode == "computer" and _app.ui.overlay.find_child("DeskApps",true,false),
        "Physical computers keep their installed app shortcuts")
    var space = _app.monitors.workspace
    if space:
        var owner: String = space.sessions.for_desk("shore")
        _check(space.sessions.folder(owner) == _app.db.projects.studio.path,
            "Physical desktops keep their linked project directory")
        await _physical_desktop_routes(space)
    _app.close_all()

func _physical_desktop_routes(space) -> void:
    var db = _app.db
    var before: String = db.active
    var old_area: String = db.area
    var browser: String = space.browser("")
    var folder: String = space.sessions.folder("")
    space.set_layout("floating")
    var first: String = space.launch_owner()
    _check(not first.is_empty() and not _app.ui.overlay.find_child("PinDesktopMenu",true,false),
        "The physical computer opens scoped apps and hides corner startup controls")
    var island: String = "bay_" + db.native.uid()
    var machine: Dictionary = db.create("computer","shared_desktop_test",Vector2(4.,4.),0.,0,island)
    machine.project = "paper"
    var issue: String = db.change({"islands":{island:{"name":"Shared Desktop","style":"mist"}},"put":[machine]})
    _check(issue.is_empty(),"Save a computer with a different project on another island")
    if issue: return
    _app.close_all()
    _app.stage.arrive(island,Vector2.ZERO,0.)
    await process_frame
    _app.open("computer",{"id":machine.id})
    var second: String = space.sessions.for_desk(machine.id)
    _check(db.area == island and db.active == before and first != second and space.computer == second
        and space.launch_owner() == second and space.sessions.folder("") == folder
        and space.browser("") == browser and space.layout_for(first) == "floating" and space.follows_default,
        "A computer on another island has an independent desktop profile and layout")
    _app.close_all()
    space.pick("")
    _check(not _app.ui.screen.find_child("OtherProfile",true,false), "The app picker hides profile navigation")
    _app.monitors.leave()
    _app.stage.arrive(old_area,Vector2.ZERO,0.)
    await process_frame


func _entry(id: String) -> Dictionary:
    for entry: Dictionary in _app.plugins.list_plugins():
        if entry.id == id: return entry
    return {}


func _status() -> void:
    var deadline := Time.get_ticks_msec() + 3000
    while not _app.plugins._status_labels.has(ID) and Time.get_ticks_msec() < deadline:
        await process_frame


func _open_details(id: String) -> void:
    if _app.mode != "plugins": _app.open("plugins")
    _press(_app.ui, "Plugin_" + id.validate_node_name())
    _check(_app.mode == "plugin_details" and _app.args.get("plugin") == id, "Open preferences for " + id)


func _toggle(id: String) -> void:
    _open_details(id)
    _press(_app.ui, "TogglePlugin")
    _press(_app.ui, "MenuBack")
    _check(_app.mode == "plugins", "Return from plugin preferences to the directory")


func _plugin_navigation() -> void:
    for entry: Dictionary in _app.plugins.list_plugins():
        if not entry.bundled: continue
        var id: String = entry.id
        var tile := _app.ui.find_child("Plugin_" + id.validate_node_name(), true, false) as Button
        var textures := tile.find_children("*", "TextureRect", true, false) if tile else []
        var art := (textures[0] as TextureRect).texture if not textures.is_empty() else null
        _check(art != null and art == U.badge_texture("res://assets/badges/%s.svg" % entry.badge),
            "Show the illustrated plugin badge for " + entry.name)
    # Set the actual menu canvas so minimum desktop sizes cannot mask compact issues.
    var overlay: Control = _app.ui.overlay
    var original := overlay.size
    for viewport in [Vector2(1920, 1080), Vector2(580, 510)]:
        overlay.size = viewport
        await process_frame
        await process_frame
        var search := _app.ui.find_child("DirectorySearch", true, false) as LineEdit
        var row := _app.ui.find_child("Plugin_" + "nooken.watch".validate_node_name(), true, false) as Button
        _check(search != null and row != null, "Find the search field and watch row at " + str(viewport))
        if not (search and row): break
        var field := search.get_global_rect()
        var unfiltered := row.get_global_rect()
        var field_width := search.size.x
        _check(is_equal_approx(unfiltered.position.x, field.position.x) and is_equal_approx(unfiltered.size.x, field.size.x),
            "The plugin rows align with both edges of the search field at " + str(viewport))
        search.text = "watch"
        search.text_changed.emit(search.text)
        await process_frame
        await process_frame
        _check(not _app.ui.find_child("Plugin_" + VISOR.validate_node_name(), true, false).visible,
            "Filter unrelated plugins")
        var filtered := row.get_global_rect()
        var filtered_field := search.get_global_rect()
        _check(is_equal_approx(filtered.position.x, filtered_field.position.x)
            and is_equal_approx(filtered.size.x, filtered_field.size.x) and is_equal_approx(search.size.x, field_width),
            "Filtering keeps the search and row widths stable at " + str(viewport))
        row.grab_focus()
        var outline := row.get_theme_stylebox("focus") as StyleBoxFlat
        _check(row.has_focus() and outline and outline.border_width_left > 0 and is_zero_approx(outline.expand_margin_left),
            "The focused row draws its outline inside the scroll viewport")
        var frame: Control = _app.ui.find_child("OptionsPage", true, false)
        var sidebar: Control = _app.ui.find_child("MenuSidebar", true, false)
        var picker: OptionButton = _app.ui.find_child("SettingsCategory", true, false)
        var title: Label = _app.ui.find_child("MenuPageTitle", true, false)
        var wide: bool = viewport.x >= U.px(U.BOOK_WIDTH) + U.px(U.BOOK_NAV_WIDTH) + 3 * U.px(U.LG)
        _check(sidebar and sidebar.is_visible_in_tree() == wide and picker and picker.is_visible_in_tree() != wide
            and title and title.is_visible_in_tree() == wide,
            "Plugins shows a title beside the index or the compact category picker at " + str(viewport))
        _check((title.text if wide else picker.text) == L10n.text("Plugins"),
            "The active directory is named at " + str(viewport))
        _check(Rect2(Vector2.ZERO, viewport).encloses(frame.get_rect()), "Plugin directory fits its viewport")
        var width := frame.size.x
        search.text_submitted.emit(search.text)
        await process_frame
        await process_frame
        var strap := _app.ui.find_child("WatchStrap", true, false) as OptionButton
        _check(_app.mode == "plugin_details" and strap != null, "Enter opens the watch plugin and its strap menu")
        if strap:
            var watch = _app.plugins.plugin("nooken.watch")
            var equipped: bool = watch.worn
            _press(_app.ui, "WearWatch")
            _check(watch.worn != equipped and strap.is_inside_tree(), "Wear the watch without rebuilding other fields")
            _press(_app.ui, "WearWatch")
            _press(_app.ui, "WatchMetric_gpu_temperature")
            _check(watch.hud_metrics.has("gpu_temperature") and
                _app.db.prefs("settings").get("watch_hud_metrics", []).has("gpu_temperature") and
                watch._widget.find_child("MetricValue_gpu_temperature", true, false) != null,
                "The temperature switch updates the HUD and saves the choice")
            _press(_app.ui, "WatchMetric_gpu_temperature")
            _check(not watch.hud_metrics.has("gpu_temperature") and
                watch._widget.find_child("MetricValue_gpu_temperature", true, false) == null,
                "Turning off a metric removes only that reading")
            var previous: int = watch.band
            var next := (previous + 1) % strap.item_count
            strap.item_selected.emit(next)
            _check(watch.band == next, "Strap preference applies to the real watch")
            strap.item_selected.emit(previous)
        var detail_frame: Control = _app.ui.find_child("OptionsPage", true, false)
        _check(is_equal_approx(detail_frame.size.x, width), "Plugin settings preserve the menu width")
        _press(_app.ui, "MenuBack")
        search = _app.ui.find_child("DirectorySearch", true, false) as LineEdit
        _check(search != null and search.text == "watch", "Back restores the filter")
        if not search: break
        search.text = ""
        search.text_changed.emit(search.text)
    overlay.size = original
    await process_frame


func _press(parent: Node, name: String) -> void:
    var button := parent.find_child(name, true, false) as Button if is_instance_valid(parent) else null
    _check(button != null and button.is_visible_in_tree(), "Show " + name)
    if button and button.is_visible_in_tree(): button.pressed.emit()


func _action(contribution: String) -> String:
    return "AddonAction_" + (ID + ":" + contribution).validate_node_name()


func _localized_package() -> void:
    var plugins = _app.plugins
    var locale := TranslationServer.get_locale()
    for code in ["pt_BR", "zh_CN"]:
        TranslationServer.set_locale(code)
        var expected_name := "Plugin de teste" if code == "pt_BR" else "测试插件"
        var expected_command := "Dizer olá" if code == "pt_BR" else "打招呼"
        var expected_status := "Status do plugin de teste" if code == "pt_BR" else "测试插件状态"
        var entry := _entry(ID)
        var content: Dictionary = plugins.content_plugins().filter(func(plugin): return plugin.id == ID)[0]
        _check(entry.name == expected_name and content.commands[0].name == expected_command,
            "Plugin names and commands use the package translations in " + code)
        _check(entry.description == ("Um plugin de teste." if code == "pt_BR" else "一个测试插件。"),
            "Plugin descriptions use the package translations in " + code)
        _app.open("plugins")
        var search := _app.ui.find_child("DirectorySearch", true, false) as LineEdit
        var row := _app.ui.find_child("Plugin_" + ID.validate_node_name(), true, false) as Button
        _check(search != null and row != null, "Show the installed package in " + code)
        if search and row:
            for term in ["unrelated package", expected_name, "Plugin QA", ID]:
                search.text = term
                search.text_changed.emit(term)
                _check(row.visible == (term != "unrelated package") and row.accessibility_name == expected_name,
                    "Filter the localized plugin by " + term + " in " + code)
            search.text_submitted.emit(search.text)
            await process_frame
            await process_frame
            var run := _app.ui.find_child(_action("hello"), true, false) as Button
            _check(run and run.text == L10n.text("Run") and run.accessibility_name.contains(expected_command),
                "The host translates the action and preserves the package command in " + code)
            for item in [["triangle", "Place nearby", "Remove"], ["wrist", "Wear", "Take off"]]:
                var action := _app.ui.find_child(_action(item[0]), true, false) as Button
                _check(action and action.text == L10n.text(item[1]) and action.text != item[1],
                    "Show the translated " + item[1] + " action in " + code)
                if not action: continue
                var bounds := action.get_global_rect()
                action.pressed.emit()
                await process_frame
                await process_frame
                _check(action.text == L10n.text(item[2]) and action.get_global_rect().is_equal_approx(bounds),
                    "The translated " + item[2] + " action keeps the same target in " + code)
                action.pressed.emit()
        _app.close_all()
        _check(plugins.run_command(ID, "hello").is_empty(), "Translated commands still use their stable IDs")
        var deadline := Time.get_ticks_msec() + 5000
        while plugins._status_labels.get(ID) != null and plugins._status_labels[ID].text != expected_status \
                and Time.get_ticks_msec() < deadline:
            await process_frame
        _check(plugins._status_labels.has(ID) and plugins._status_labels[ID].text == expected_status,
            "Plugin HUD status uses the package translations in " + code)
    TranslationServer.set_locale(locale)


func _builder_objects(folder: String) -> void:
    var id := "example.builder"
    var kind := Package.BUILD_PREFIX + id + ".furniture"
    var path := folder.path_join("builder.zip")
    var image := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
    image.fill(Color.CORNFLOWER_BLUE)
    var manifest := {"id": id, "name": "Builder fixture", "version": "1.0.0", "api": Package.API,
        "min_game_version": Package.BUILD_OBJECTS_MINIMUM, "icon": "badge.png", "wasm": "guest.wasm",
        "commands": [{"id": "hello", "name": "Say hello"}],
        "models": [{"id": "furniture", "name": "Tall triangle", "asset": "model.glb",
            "build": {"section": "Studio", "command": "hello"}}]}
    var plugins = _app.plugins
    var db = _app.db
    var files := {"plugin.json": JSON.stringify(manifest).to_utf8_buffer(), "model.glb": _glb(.9),
        "badge.png": image.save_png_to_buffer(), "guest.wasm": FileAccess.get_file_as_bytes(QA_GUEST)}
    _check(_zip(path, files) and plugins.install_package(path).is_empty(), "Install a ZIP with a Builder model")
    if _entry(id).is_empty(): return
    _check(plugins.package_icon(id) != null and not db.build_kind_enabled(kind), "The icon is available while the Builder model is disabled")
    _open_details(id)
    var badge := _app.ui.overlay.find_child("PluginBadge", true, false) as TextureRect
    _check(badge and badge.texture == plugins.package_icon(id), "Plugin settings use the package icon")
    _app.open("plugins")
    var tile: Node = _app.ui.overlay.find_child("Plugin_" + id.validate_node_name(), true, false)
    var badges: Array[Node] = tile.find_children("*", "TextureRect", true, false) if tile else []
    _check(badges.any(func(node: TextureRect): return node.texture == plugins.package_icon(id)), "The installed row uses the package icon")
    _check(plugins.set_enabled(id, true).is_empty() and db.build_kind_enabled(kind), "Enable exposes the Builder model")
    if not db.build_kind_enabled(kind): return
    _app.open("build_catalog", {"section": "Studio"})
    var offered: Array = _app.build_ui._kinds()
    _check(kind in offered and db.sized_art(kind) != null, "Builder and its catalog use the installed model and artwork")
    _app.open("build", {"kind": kind})
    var placed := {}
    for at in [Vector2(9, -2), Vector2(11, -4), Vector2(10, 7), Vector2(-5, 7)]:
        var patch: Dictionary = _app.builder.placement(at)
        if not patch.is_empty() and _app.builder.commit(patch):
            placed = patch.put[0]
            break
    _check(not placed.is_empty(), "Place a plugin model with the normal Builder rules")
    _app.close_all()
    if placed.is_empty(): return
    var at := Vector2(placed.x, placed.z)
    var prop: String = placed.id
    _check(_app.stage.nodes.has(prop) and not db.native.can_stand(db.area, at, .30), "The model is picked and collides like a saved prop")
    _check(_app.label_for(prop) == "Say hello" and plugins.object_action(prop).has("use"), "Hover advertises the model's declared command")
    _app.use(prop)
    await process_frame
    _check(plugins._jobs.any(func(job: Dictionary): return job.plugin == id)
        or plugins._requests.values().any(func(job: Dictionary): return job.plugin == id)
        or plugins._status_labels.has(id), "Using the prop dispatches the command to its plugin")
    _check(plugins.set_enabled(id, false).is_empty() and not db.build_kind_enabled(kind)
        and plugins.object_action(prop).is_empty(), "Disabling removes the catalog tile and interaction")
    _check(db.objects.has(prop) and not db.native.can_stand(db.area, at, .30), "Disabling preserves the saved prop and its collision")
    _check(plugins.set_enabled(id, true).is_empty() and _app.label_for(prop) == "Say hello", "Re-enabling restores the model and command")
    db.change({"remove": [prop]})
    plugins.remove_plugin(id)


func _package(path: String, version: String, api := Package.API) -> bool:
    var guest := FileAccess.get_file_as_bytes(QA_GUEST)
    if guest.is_empty(): return false
    var icon := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
    icon.fill(Color.WHITE)
    var manifest := {"id": ID, "name": "Plugin QA", "version": version, "api": api, "min_game_version": "0.1.0-beta",
        "description": "A test plugin.",
        "translations": {
            "pt_BR": {"Plugin QA": "Plugin de teste", "A test plugin.": "Um plugin de teste.",
                "Say hello": "Dizer olá", "QA plugin status": "Status do plugin de teste"},
            "zh_CN": {"Plugin QA": "测试插件", "A test plugin.": "一个测试插件。",
                "Say hello": "打招呼", "QA plugin status": "测试插件状态"}
        },
        "icon": "icon.png", "wasm": "plugin.wasm",
        "permissions": ["file_preview"],
        "events": ["area_entered", "walking_path_drawn"],
        "commands": [{"id": "hello", "name": "Say hello", "icon": "icon.png"}],
        "viewers": [{"id": "packet", "name": "Open packet", "extensions": ["qaformat", "gcode"]}],
        "colors": {"shared": {"paper": "#daedd6", "mint_pressed": "#62a7a9",
            "pine_pressed_text": "#203d3e", "pine_hover_pressed_text": "#192745"}, "dark": {"paper": "#31492c"}},
        "models": [{"id": "triangle", "name": "Triangle", "asset": "model.glb"}],
        "characters": [{"id": "visitor", "name": "Triangle visitor", "asset": "model.glb"}],
        "wearables": [{"id": "wrist", "name": "Wrist triangle", "asset": "wrist.glb", "socket": "left_wrist"}]}
    var files := {"plugin.json": JSON.stringify(manifest).to_utf8_buffer(), "icon.png": icon.save_png_to_buffer(),
        "plugin.wasm": guest, "model.glb": _glb(.3), "wrist.glb": _glb(.09)}
    return _zip(path, files)


func _zip(path: String, files: Dictionary) -> bool:
    var zip := ZIPPacker.new()
    if zip.open(path) != OK: return false
    for name: String in files:
        if zip.start_file(name) != OK or zip.write_file(files[name]) != OK or zip.close_file() != OK:
            zip.close()
            return false
    return zip.close() == OK


func _glb(size: float) -> PackedByteArray:
    var triangles := PackedFloat32Array([-size, 0., 0., size, 0., 0., 0., size, 0.]).to_byte_array()
    var description := {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0}], "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}],
        "buffers": [{"byteLength": triangles.size()}],
        "bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": triangles.size(), "target": 34962}],
        "accessors": [{"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3",
            "min": [-size, 0., 0.], "max": [size, size, 0.]}]}
    return _binary_model(description, triangles)


func _binary_model(description: Dictionary, payload: PackedByteArray) -> PackedByteArray:
    var json := JSON.stringify(description).to_utf8_buffer()
    while json.size() % 4: json.append(32)
    var glb := PackedByteArray()
    glb.resize(20)
    glb.encode_u32(0, 0x46546c67)
    glb.encode_u32(4, 2)
    glb.encode_u32(8, 28 + json.size() + payload.size())
    glb.encode_u32(12, json.size())
    glb.encode_u32(16, 0x4e4f534a)
    glb.append_array(json)
    var bin_header := glb.size()
    glb.resize(bin_header + 8)
    glb.encode_u32(bin_header, payload.size())
    glb.encode_u32(bin_header + 4, 0x004e4942)
    glb.append_array(payload)
    return glb


func _check(ok: bool, note: String) -> void:
    _checks += 1
    if ok: print("PASS ", note)
    else:
        _failures += 1
        printerr("FAIL ", note)


func _finish() -> void:
    var local = _app.plugins._local_service
    var starts := []
    local.child_entered_tree.connect(func(node: Node): starts.append(node.get_instance_id()))
    await _app.shutdown()
    _check(starts.is_empty() and local._requests.is_empty(), "Shutdown cancels pending reads before freeing live slots")
    print("QA checks ", _checks, " issues ", _failures)
    quit(1 if _failures else 0)
