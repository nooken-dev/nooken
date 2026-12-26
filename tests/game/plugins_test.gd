extends SceneTree
## Exercise local installs, the real plugin controls, and a private island save.
const Game := preload("res://runtime/island.gd")
const Actions := preload("res://desktop/agent_game.gd")
const ID := "example.qa"
const VISOR := "nooken.visor"
const SNAPMAKER := "nooken.snapmaker"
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
const KEEPER := ID + ":keeper"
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
    var snapmaker := _entry(SNAPMAKER)
    if not snapmaker.is_empty():
        _check(L10n.text("Connect to saved local IP addresses and ports") in snapmaker.permissions,
            "Snapmaker lists the shared local network permission")
        _check(plugins.set_enabled(SNAPMAKER, true).is_empty(), "Enable Snapmaker for the printer fixture")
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
    _piano()
    await _localized_package()
    await _walking_events()

    _open_details(ID)
    var controls := _app.ui.find_child("PluginControls", true, false) as Control
    _check(controls and controls.find_child(_action("hello"), true, false), "The command appears alongside the plugin settings")
    await _live_plugin_metrics(config)
    await _host_theme(folder, config)
    await _file_viewers(folder, config)
    _open_details(ID)
    _press(_app.ui, _action("hello"))
    _press(_app.ui, _action("triangle"))
    _press(_app.ui, _action("visitor"))
    _press(_app.ui, _action("wrist"))
    var placed_action := _app.ui.find_child(_action("triangle"), true, false) as Button
    var worn_action := _app.ui.find_child(_action("wrist"), true, false) as Button
    _check(placed_action and placed_action.text == "Remove" and worn_action and worn_action.text == "Take off",
        "The detail updates placement and wear controls in place")
    await _playable_character()
    await _plugin_place()
    var placements := _app.stage.get_node_or_null("AddonPlacements") as Node3D
    _check(placements and placements.get_child_count() == 2, "Model and character contributions appear on the island")
    _check(_app.stage.player.get_accessory(&"example.qa:wrist") != null, "A wearable attaches to the player’s wrist")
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
    _check(_app.stage.player.kind == "player" and _app.db.settings.get("character") == KEEPER,
        "Unloading a playable character returns to Kitt and keeps the saved choice")
    _check(plugins.idle_character(KEEPER) == null and plugins.character_spots().has(KEEPER),
        "Disabling a plugin removes its idle characters and keeps where they stood")
    _app.db.settings.erase("character")
    _check(not placements or not is_instance_valid(placements) or placements.get_child_count() == 0, "Unloading removes world contributions")
    _check(plugins.set_enabled(ID, true).is_empty(), "Approve the updated version")
    await process_frame
    await process_frame
    var idle_keeper: Node3D = plugins.idle_character(KEEPER)
    _check(idle_keeper != null and idle_keeper.visible, "Re-enabling a plugin brings its idle characters back")
    var keeper_spot: Dictionary = plugins.character_spots().get(KEEPER, {}).duplicate()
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
    await process_frame
    await process_frame
    var kept: Dictionary = plugins.character_spots().get(KEEPER, {})
    _check(kept.get("area") == keeper_spot.get("area") and is_equal_approx(float(kept.get("x", 99.)), float(keeper_spot.get("x", 0.)))
        and is_equal_approx(float(kept.get("z", 99.)), float(keeper_spot.get("z", 0.))) and plugins.idle_character(KEEPER) != null,
        "Idle characters keep their place across a restart " + str(kept))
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
        for _frame in 3: await process_frame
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


func _piano() -> void:
    var Piano := preload("res://plugins/bundled/atrium_piano.gd")
    _check(Piano.is_piano("shared.atrium-lounge.piano") and not Piano.is_piano("piano") and not Piano.is_piano("shared.atrium-lounge.sofa"),
        "Only shared-collection pianos are playable")
    _check(Piano.note_for(KEY_A) == 0 and Piano.note_for(KEY_E) == 3 and Piano.note_for(KEY_K) == 12 and Piano.note_for(KEY_Z) == -1,
        "Piano keys follow the Atrium's A–K layout")
    _check(is_equal_approx(Piano.frequency(9), 440.) and is_equal_approx(Piano.frequency(0), 261.6255653), "The piano is tuned from middle C")
    var notes: Array[AudioStreamWAV] = Piano.render_notes()
    _check(notes.size() == 13 and notes[0].data.size() == Piano.RATE * 4, "The piano renders a full octave of notes")
    var record: Dictionary = _app.plugins.list_plugins().filter(func(entry: Dictionary): return entry.id == Piano.ID).front()
    _check(not record.get("enabled", true), "The playable piano starts off until Gideon Bay is opted in")
    _check(not _app.plugins.walking_held(), "Walking is free when nobody plays the piano")
    var bindings = preload("res://desktop/keybindings.gd").new()
    _check(bindings.rows.has("character") and bindings.rows.character.code == KEY_Z and bindings.rows.character.scope == "island"
        and bindings.conflicts("character", KEY_Z).is_empty(), "Z is bound to Switch character without clashing with another shortcut")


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
    var added: Dictionary = directory.links.save("printer", "", "Test printer", "127.0.0.1:7181", "")
    var uid: String = added.get("id","")
    _check(not uid.is_empty(), "Save a printer in the device directory")
    if uid.is_empty():
        _app.close_all()
        return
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
    var renamed: Dictionary = directory.links.save("printer", uid, "Renamed printer", "127.0.0.1:7181", "")
    var button: Button = shortcuts.button_for(pin)
    _check(renamed.get("id") == uid and button and button.accessibility_name == "Renamed printer",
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
            and addon_state.bg_color == Color("3b3653" if dark else "eee7fd"),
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
    _check(native_state.bg_color == Color("353149") and addon_state.bg_color == Color("3b3653")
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
        "plugin default roles": {"host_theme": {"colors": {"dark": {"plugin_defaults.nooken.snapmaker.white": "#012345"}}}},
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
    _check(_app.mode == "plugin_file_viewer" and _app.pages.has("printer_camera")
        and not _app.pages.has("model") and not _app.pages.has("toolpath"),
        "The approved file viewer opens G-code while Snapmaker exposes its printer controls")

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
    _check(plugins.set_enabled(SNAPMAKER,false).is_empty(), "Disable the bundled Snapmaker")
    _app.use(print_file)
    _check(_app.mode == "item" and _app.pages.has("devices") and not _app.pages.has("printer_camera"),
        "Disabling Snapmaker closes its camera route and keeps File details available")

    patch = FileAccess.open(config, FileAccess.WRITE)
    patch.store_string(original)
    patch.close()
    _check(plugins.set_enabled(THEME,false).is_empty()
        and plugins.set_enabled(SNAPMAKER,true).is_empty() and plugins.set_enabled(ID,true).is_empty(),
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
    _press(_app.ui, "Plugin_" + SNAPMAKER.validate_node_name())
    var printer_hidden: bool = _app.ui.widgets.hidden_ids.has("printer")
    _press(_app.ui, "ShowPrinter")
    _check(_app.ui.widgets.hidden_ids.has("printer") != printer_hidden, "Printer preferences update the HUD")
    _press(_app.ui, "ShowPrinter")
    var origin: Dictionary = _app.db.devices.duplicate(true)
    var fields: Array = _app.ui.overlay.find_children("*", "LineEdit", true, false).filter(func(field): return field.is_visible_in_tree())
    _check(fields.size() == 2, "Printer settings expose the display name and address")
    if fields.size() == 2:
        fields[0].text = "QA printer"
        fields[1].text = "not-an-address"
        _press(_app.ui, "SaveDeviceConnection")
        _check(_app.mode == "plugin_details" and _app.db.devices == origin, "Invalid printer addresses stay local and leave the saved devices unchanged")
    _press(_app.ui, "MenuBack")
    overlay.size = original
    await process_frame


func _press(parent: Node, name: String) -> void:
    var button := parent.find_child(name, true, false) as Button if is_instance_valid(parent) else null
    _check(button != null and button.is_visible_in_tree(), "Show " + name)
    if button and button.is_visible_in_tree(): button.pressed.emit()


func _playable_character() -> void:
    _check(Assets._check_glb(_rig_glb(), Assets.RIG).is_empty(), "A rig with the crew's named parts is a valid playable character")
    var missing := Assets._check_glb(_rig_glb(["HandL"]), Assets.RIG)
    _check(missing.contains("HandL"), "A playable character without a hand part is rejected")
    _check(not Assets._check_glb(_glb(.3), Assets.RIG).is_empty(), "A single static mesh is not playable")
    var shins := {"CalfL": [0., -.25, .006], "CalfR": [0., -.25, .006]}
    _check(Assets._check_glb(_rig_glb([], shins), Assets.RIG).is_empty(), "A playable character may bring longer legs")
    var uneven := Assets._check_glb(_rig_glb([], {"CalfL": [0., -.25, .006]}), Assets.RIG)
    _check(uneven.contains("Calf"), "A playable character keeps both legs the same length")
    # It ends with the cast checks, which wait for frames, so the rest must wait for it.
    await _default_features()


## Every playable character must support the game's default features. A broken
## one is refused at install with the full list of what it lacks.
func _default_features() -> void:
    var entry := {"id": "keeper", "name": "Lighthouse keeper", "asset": "keeper.glb", "scale": 1.42}
    _check(Assets.conformance(_rig_glb(), entry).is_empty(), "A Kitt-sized keeper supports every default feature")
    var tiny := Assets.conformance(_rig_glb(), {"id": "mite", "name": "Mite", "asset": "mite.glb", "scale": .4})
    for feature: String in ["Kitt's height", "Sitting at desks"]:
        _check(tiny.contains(feature), "An undersized character is refused for: " + feature)
    _check(tiny.begins_with("Mite can’t be played"), "The refusal names the character in plain English")
    _check(tiny.contains("Mite is 0.28× Kitt's height; playable characters must be 0.8–1.15×"), "The refusal says how far off the height is")
    var giant := Assets.conformance(_rig_glb(), {"id": "giant", "name": "Giant", "asset": "giant.glb", "scale": 3})
    for feature: String in ["Kitt's height", "VR headset"]:
        _check(giant.contains(feature), "An oversized character is refused for: " + feature)
    var wide := Assets.conformance(_rig_glb([], {"ArmL": [-.5, .273, 0.], "ArmR": [.5, .273, 0.]}), entry)
    _check(wide.contains("shoulders"), "A character with odd proportions is refused")
    var young := {"id": "kid", "name": "Kid", "asset": "kid.glb", "scale": 1.}
    _check(Assets.conformance(_rig_glb(), young).contains("Kitt's height"), "A child-sized character needs the child flag")
    young.child = true
    _check(Assets.conformance(_rig_glb(), young).is_empty(), "A child within its band is allowed")
    var manifest := Package._manifest({"id": "example.mite", "api": Package.API, "min_game_version": "1.6.0", "name": "Mite", "version": "1.0.0",
        "characters": [{"id": "mite", "name": "Mite", "asset": "mite.glb", "playable": true, "scale": .4}]}, {}, false)
    _check(not manifest.has("error") and Assets.validate(manifest, {"mite.glb": _rig_glb()}).contains("Kitt's height"),
        "Installing a broken character package is refused")
    var flagged := Package._manifest({"id": "example.kid", "api": Package.API, "min_game_version": "1.6.0", "name": "Kid", "version": "1.0.0",
        "characters": [{"id": "kid", "name": "Kid", "asset": "kid.glb", "child": true}]}, {}, false)
    _check(str(flagged.get("error", "")).contains("child"), "Only playable characters can be children")
    var sunk := Assets._check_glb(_rig_glb([], {"CalfL": [0., -.3, .006], "CalfR": [0., -.3, .006]}), Assets.RIG)
    _check(sunk.contains("above the ground"), "A playable character keeps its feet above the ground")
    var hips := Assets._check_glb(_rig_glb([], {"ThighL": [-.098, .5, 0.]}), Assets.RIG)
    _check(hips.contains("ThighL"), "A playable character keeps the crew's hip height")
    var label := _app.ui.find_child(_action("keeper"), true, false) as Button
    _check(label and label.text == "Play as", "A playable character offers Play as")
    var people: Array[Dictionary] = _app.plugins.characters()
    _check(people.size() >= 2 and people[0].key == "player" and people.any(func(person: Dictionary): return person.key == KEEPER),
        "The character picker lists Kitt and the playable characters")
    _app.open("player_characters")
    _check(_app.ui.find_child("Character_" + KEEPER.validate_node_name(), true, false) != null, "Playable characters shows who can walk the island")
    _check(_app.plugins.play_character(KEEPER).is_empty() and _app.stage.player.kind == KEEPER, "The picker switches characters")
    var framing: float = _app.stage.framing()
    _check(_app.stage.player.frame_height > 0. and framing >= .3 and framing <= 1.4 and not is_equal_approx(framing, 1.),
        "The camera frames a plugin character by its own height, within safe limits")
    var visor_was_off: bool = not _app.monitors.spatial_available()
    var wear_choice: Variant = _app.db.settings.get("visor")
    if visor_was_off: _app.plugins.set_enabled(VISOR, true)
    _check(_app.monitors.request_spatial_view(true, false) and _app.monitors.wearing_visor()
        and _app.stage.player.get_accessory(&"puffin.visor") != null, "A plugin character can wear the VR headset")
    _check(_app.plugins.play_character("player").is_empty() and _app.monitors.wearing_visor(), "VR stays on when switching back to Kitt")
    _check(is_equal_approx(_app.stage.framing(), 1.), "Kitt keeps the tuned camera")
    _app.monitors.request_spatial_view(false, false)
    if visor_was_off: _app.plugins.set_enabled(VISOR, false)
    if wear_choice == null: _app.db.settings.erase("visor")
    else: _app.db.settings.visor = wear_choice
    _check(_app.plugins.play_character(KEEPER).is_empty(), "Play as the keeper again")
    _check(people.filter(func(person: Dictionary): return person.key != person.base).size() == 1
        and _app.ui.find_child("Character_" + (KEEPER + "-rain").validate_node_name(), true, false) == null,
        "An outfit is not listed as a separate character")
    _app.open("player_characters")
    _check(_app.ui.find_child("Outfit_" + (KEEPER + "-rain").validate_node_name(), true, false) != null, "The picker offers the character's outfits")
    _check(_app.plugins.play_character(KEEPER + "-rain").is_empty() and _app.stage.player.kind == KEEPER + "-rain", "The picker changes outfit")
    _check(_app.plugins.play_character("player").is_empty() and _app.stage.player.kind == "player", "The picker switches back to Kitt")
    var first: String = _app.plugins.next_character()
    _check(first != "" and first != "Kitt" and _app.stage.player.kind != "player", "Z switches to the next character")
    var seen := {}
    for i in people.size():
        seen[_app.stage.player.kind] = true
        if _app.stage.player.kind == "player": break
        _app.plugins.next_character()
    _check(_app.stage.player.kind == "player" and not seen.keys().any(func(kind: String): return kind.ends_with("-rain")),
        "Z cycles through every character, skips outfits and comes back to Kitt")
    await _cast()
    _app.db.settings.erase("character")
    _app.close_all()
    _open_details(ID)
    _press(_app.ui, _action("keeper"))
    var player = _app.stage.player
    _check(player.kind == KEEPER and player.from_plugin() and not player.has_courier(), "Play as swaps the walking body")
    _check(is_equal_approx(player._model.scale.y, .841 * 1.42), "The manifest scale sizes the character")
    _check(is_equal_approx(player._gait._thigh, Vector3(0., -.177, .006).length()) and is_equal_approx(player._forearm_rest.y, -.163),
        "The walk and arms use the character's own limb lengths")
    _check(_app.db.settings.get("character") == KEEPER, "The chosen character is saved")
    _check(player.get_accessory(&"example.qa:wrist") == null, "Add-on wearables come off with Kitt’s body")
    player.pose(.1, "", .5)
    _check(player._part.HandL.is_inside_tree() and player._part.Head.is_inside_tree(), "The plugin rig poses like the crew")
    label = _app.ui.find_child(_action("keeper"), true, false) as Button
    _check(label and label.text == "Stop playing", "The playing character offers Stop playing")
    _press(_app.ui, _action("keeper"))
    _check(_app.stage.player.kind == "player" and _app.stage.player.has_courier(), "Stop playing returns to Kitt")
    _press(_app.ui, _action("keeper"))
    _press(_app.ui, _action("wrist"))
    _check(_app.stage.player.kind == KEEPER and _app.stage.player.get_accessory(&"example.qa:wrist") != null,
        "A wearable attaches to a playable character")


## Every character stays in the world; switching hands control from one body to another.
func _cast() -> void:
    var plugins = _app.plugins
    _app.stage.arrive("bay", Vector2(2., 2.), 0., false)
    var kitt_at: Vector2 = _app.db.player
    _check(plugins.play_character(KEEPER).is_empty() and _app.stage.player.kind == KEEPER, "Switch to the keeper")
    await process_frame
    var kitt_body = plugins.idle_character("player")
    var kitt_spot: Dictionary = plugins.character_spots().get("player", {})
    _check(kitt_body != null and kitt_body.visible and kitt_spot.get("area") == "bay"
        and Vector2(kitt_spot.get("x", 99.), kitt_spot.get("z", 99.)).distance_to(kitt_at) < .01
        and Vector2(kitt_body.position.x, kitt_body.position.z).distance_to(kitt_at) < .01, "Switching leaves Kitt idle where Kitt stood "
        + str([kitt_at, kitt_spot, kitt_body.position if kitt_body else null, kitt_body.visible if kitt_body else null, _app.db.area]))
    _check(kitt_body != null and kitt_body.kind == "player" and kitt_body.has_courier(), "The idle Kitt is Kitt's own body")
    _check(plugins.idle_character(KEEPER) == null and not plugins.character_spots().has(KEEPER), "The played character has no idle double")
    _app.stage.arrive("bay", Vector2(-3., 4.), 1., false)
    var keeper_at: Vector2 = _app.db.player
    _check(plugins.next_character() == "Kitt" and _app.stage.player.kind == "player" and _app.db.player.distance_to(kitt_at) < .05,
        "Z takes control of Kitt where Kitt stood")
    var keeper_body: Node3D = plugins.idle_character(KEEPER)
    _check(keeper_body != null and keeper_body.visible and Vector2(keeper_body.position.x, keeper_body.position.z).distance_to(keeper_at) < .01
        and is_equal_approx(keeper_body.rotation.y, 1.), "The keeper stays idle where it was left, facing the same way")
    _check(plugins.idle_character("player") == null, "Kitt's idle body goes when Kitt is played again")
    _app.stage.arrive("bay", Vector2(6., 1.), 0., false)
    _check(plugins.call_character(KEEPER).is_empty(), "Call the keeper over")
    var called: Dictionary = plugins.character_spots().get(KEEPER, {})
    _check(called.get("area") == "bay" and Vector2(called.x, called.z).distance_to(_app.db.player) < 3.
        and Vector2(keeper_body.position.x, keeper_body.position.z).distance_to(Vector2(called.x, called.z)) < .01,
        "Call here brings the keeper beside the player")
    _check(not plugins.call_character("player").is_empty(), "You can't call the character you are playing")
    _app.open("player_characters")
    _check(_app.ui.find_child("Call_" + KEEPER.validate_node_name(), true, false) != null, "The page offers to call a character over")
    _app.close_all()
    _app.stage.arrive("cottage", Vector2.ZERO, 0.)
    _check(not keeper_body.visible, "An idle character stays in its own area")
    _app.stage.arrive("bay", Vector2(6., 1.), 0., false)
    _check(keeper_body.visible, "Coming back shows the idle character again")


func _plugin_place() -> void:
    var key := ID + ":plaza"
    var area := "@" + key.replace(".", "_").replace(":", "_").replace("-", "_")
    _check(_app.locations.options().any(func(place: Dictionary): return place.id == key), "A plugin place appears in Travel")
    _check(_app.db.title(area) == "Triangle plaza", "A plugin place keeps its name")
    _check(_app.db.dimensions(area) == Vector2(6., 4.), "A plugin place is as wide and deep as its manifest says")
    _check(_app.db.native.can_stand(area, Vector2(5.5, 3.5), .366), "The player can walk to the edge of a plugin place")
    _check(not _app.db.native.can_stand(area, Vector2(7., 0.), .366), "A plugin place stops walking at its edge")
    var placed: String = _app.db.change({"put": [{"id": "qa_place_desk", "kind": "desk", "area": area}]})
    _check(placed.contains("not available") and not _app.db.objects.has("qa_place_desk"), "Nothing can be built in a plugin place")
    var yard := "@" + (ID + ":yard").replace(".", "_").replace(":", "_").replace("-", "_")
    var built: String = _app.db.change({"put": [_app.db.create("desk", "qa_yard_desk", Vector2(2., 0.), 0., 0, yard)]})
    _check(built.is_empty() and _app.db.objects.has("qa_yard_desk"), "A buildable plugin place accepts Builder pieces " + built)
    _app.db.change({"remove": ["qa_yard_desk"]})
    await _place_layout(yard)
    _app.stage.arrive(area, Vector2(0., 2.), PI)
    _check(_app.db.area == area and _app.stage.room_shell.get_child_count() > 0, "Visiting a plugin place shows its scenery")
    _app.stage.home()
    var wide := Package._manifest({"id": "example.wide", "api": Package.API, "min_game_version": "1.6.0", "name": "Wide", "version": "1.0.0",
        "places": [{"id": "plain", "name": "Plain", "asset": "plain.glb", "size": [600, 8]}]}, {}, false)
    _check(str(wide.get("error", "")).contains("512 metres"), "A plugin place larger than 512 metres is rejected")
    var town := Package._manifest({"id": "example.town", "api": Package.API, "min_game_version": "1.6.0", "name": "Town", "version": "1.0.0",
        "places": [{"id": "town", "name": "Town", "asset": "town.glb", "size": [216, 412]}]}, {}, false)
    _check(not town.has("error") and _app.db.native.add_place("@qa_town", Vector2(108., 206.), true).is_empty()
        and _app.db.native.can_stand("@qa_town", Vector2(100., 200.), .366), "A town-sized place up to 512 metres can be walked to its edge")
    _app.db.native.remove_place("@qa_town")
    var sunny := Package._manifest({"id": "example.sunny", "api": Package.API, "min_game_version": "1.6.0", "name": "Sunny", "version": "1.0.0",
        "places": [{"id": "bay", "name": "Bay", "asset": "bay.glb", "size": [40, 40],
        "environment": {"daylight": true, "fog": [40, 100], "fog_color": "#bcd6e4", "ambient_color": "#ffe9cc", "sun_color": "#fff1d6", "night_color": "#6c7099", "sun": 2, "ambient": 1.2, "exposure": 1}}]}, {}, false)
    var held: Dictionary = sunny.get("places", [{}])[0].get("environment", {})
    _check(not sunny.has("error") and held.get("daylight") == true and held.get("fog") == [40., 100.], "A plugin place can hold daylight and set its fog")
    _check(held.get("ambient_color") == "#ffe9cc" and held.get("sun_color") == "#fff1d6" and held.get("night_color") == "#6c7099", "A plugin place can bring its own sky, sun and night light colours")
    for bad: Dictionary in [{"fog": [90, 20]}, {"sun": 9}, {"fog_color": "blue"}, {"ambient_color": "#fff"}, {"weather": "rain"}, {}]:
        var refused := Package._manifest({"id": "example.cloudy", "api": Package.API, "min_game_version": "1.6.0", "name": "Cloudy", "version": "1.0.0",
            "places": [{"id": "bay", "name": "Bay", "asset": "bay.glb", "size": [40, 40], "environment": bad}]}, {}, false)
        _check(str(refused.get("error", "")).contains("environment"), "A place environment outside the allowed fields is rejected: " + JSON.stringify(bad))
    var open_place := preload("res://plugins/host/place.gd").new()
    open_place._environment = held
    _check(open_place.open_air() and open_place.shown_time(.9) == 0., "A daylight place shows noon at night")
    var probe := preload("res://world/light.gd").new()
    probe.env.fog_depth_end = 10.
    open_place.relight(probe)
    _check(probe.env.fog_depth_end == 100. and probe.daylight.light_energy == 2., "A place environment sets fog distance and sun strength")
    probe.free()
    # At night a place's own sun dims with the island's clock instead of holding noon strength.
    var dusk := preload("res://world/light.gd").new()
    dusk.evening = 1.
    open_place.relight(dusk)
    _check(dusk.daylight.light_energy < .5 and dusk.env.fog_light_color.b > dusk.env.fog_light_color.r, "A place dims its sun and blues its fog at night")
    dusk.free()
    # A place can wrap itself in a painted panorama with open sea below, checked like the Atrium's bay.
    var framed := Package._manifest({"id": "example.bay", "api": Package.API, "min_game_version": "1.6.0", "name": "Bay", "version": "1.0.0",
        "places": [{"id": "bay", "name": "Bay", "asset": "bay.glb", "size": [40, 40],
        "panorama": {"image": "bay.png", "radius": 50.4, "height": 52.8, "lift": 5.44, "repeat": 2, "offset": .28}}]}, {}, false)
    var painted: Dictionary = framed.get("places", [{}])[0].get("panorama", {})
    _check(not framed.has("error") and painted.get("radius") == 50.4 and painted.get("repeat") == 2 and painted.get("sea") == "#117fc1",
        "A place can carry a panorama painting with open sea")
    for bad: Dictionary in [{"image": "bay.jpg"}, {"image": "bay.png", "repeat": 1.5}, {"image": "bay.png", "radius": 900}, {"image": "bay.png", "glow": 1}]:
        var refused := Package._manifest({"id": "example.bay", "api": Package.API, "min_game_version": "1.6.0", "name": "Bay", "version": "1.0.0",
            "places": [{"id": "bay", "name": "Bay", "asset": "bay.glb", "size": [40, 40], "panorama": bad}]}, {}, false)
        _check(str(refused.get("error", "")).contains("panorama"), "A panorama outside the allowed fields is rejected: " + JSON.stringify(bad))
    var painting := Image.create(512, 128, false, Image.FORMAT_RGB8)
    painting.fill(Color("7fb0d0"))
    var view := preload("res://plugins/host/panorama.gd").new()
    view.setup(painted, painting)
    var holder := Node3D.new()
    get_root().add_child(holder)
    holder.add_child(view)
    var eye := Camera3D.new()
    eye.far = 4000.
    holder.add_child(eye)
    eye.current = true
    eye.global_position = Vector3(30., 2., -20.)
    view._process(0.)
    var sky_node: MeshInstance3D = view.get_node("PanoramaSky")
    var sea_node: MeshInstance3D = view.get_node("PanoramaSea")
    _check(Vector2(sky_node.global_position.x, sky_node.global_position.z).is_equal_approx(Vector2(30., -20.))
        and is_equal_approx(sky_node.global_position.y, 5.44) and sea_node.global_position.y < 0.,
        "The panorama rides with the camera at its own height, with the sea below it")
    _check(is_equal_approx(eye.far, 50.4 * 136. / 63.), "The world ends where the panorama takes over, as in the Atrium")
    _check(sky_node.mesh.get_faces().size() == 96 * 6 and is_equal_approx(sky_node.mesh.get_aabb().size.x, 100.8),
        "The panorama is a smooth 96-sided cylinder of its own radius")
    eye.global_position = Vector3(0., 40., 0.)
    view._process(0.)
    _check(view.soaring() == 1. and is_equal_approx(sky_node.scale.y, 2.3), "Flying high stretches the panorama so the view never sees past it")
    view.set_time(.5)
    var warm: Color = view.tint()
    view.set_time(1.)
    var night: Color = view.tint()
    _check(warm.r > warm.b and night.b > night.r and night.v < .6, "The panorama warms at sunset and darkens at night")
    holder.remove_child(view)
    _check(eye.far == 4000., "Leaving the place gives the camera back its own reach")
    view.free()
    holder.free()
    open_place.free()
    # A town keeps its doors, wheels, lamps, screens and use spots as named nodes.
    var parts: Array = []
    # Moving parts carry a mesh; use spots are empty markers. Draw surfaces stay within the place budget.
    for i in 60: parts.append({"mesh": 0, "name": "Spin_y_%d" % i})
    for i in 40: parts.append({"name": "Spot_seat_%d" % i})
    var many := Assets._check_glb(_glb(.3, parts, range(100)), Assets.PLACE)
    _check(many.is_empty(), "A place model may keep 100 separate named parts " + many)
    _check(not Assets._check_glb(_glb(.3, parts, range(100)), Assets.MODEL).is_empty(), "A small model still has the lower node limit")
    var mapped := Package._manifest({"id": "example.roads", "api": Package.API, "min_game_version": "1.6.0", "name": "Roads", "version": "1.0.0",
        "places": [{"id": "bay", "name": "Bay", "asset": "bay.glb", "size": [40, 40], "drive_map": "bay-roads.png"}]}, {}, false)
    _check(not mapped.has("error") and mapped.places[0].get("drive_map") == "bay-roads.png", "A place can carry a drive map")
    var jpeg := Package._manifest({"id": "example.roads", "api": Package.API, "min_game_version": "1.6.0", "name": "Roads", "version": "1.0.0",
        "places": [{"id": "bay", "name": "Bay", "asset": "bay.glb", "size": [40, 40], "drive_map": "roads.jpg"}]}, {}, false)
    _check(str(jpeg.get("error", "")).contains("drive_map"), "A drive map must be a PNG")
    # Left half open road, right half a building; the map covers a 40 by 20 metre place.
    var roads := Image.create(8, 4, false, Image.FORMAT_L8)
    roads.fill(Color.BLACK)
    roads.fill_rect(Rect2i(0, 0, 4, 4), Color.WHITE)
    var road_place := preload("res://plugins/host/place.gd").new()
    road_place._half = Vector2(20., 10.)
    road_place._drive_bytes = func(): return roads.save_png_to_buffer()
    _check(road_place.has_drive_map() and road_place.drivable(Vector2(-10., 0.), 1.), "Open ground on the drive map is drivable")
    _check(not road_place.drivable(Vector2(10., 0.)) and not road_place.drivable(Vector2(-.5, 0.), 1.),
        "Vehicles stop at blocked ground on the drive map, footprint included")
    _check(not road_place.drivable(Vector2(-10., 10.5)), "Vehicles can't leave the drive map")
    var no_map := preload("res://plugins/host/place.gd").new()
    _check(no_map.drivable(Vector2(100., 100.)) and not no_map.has_drive_map(), "A place without a drive map leaves driving as it was")
    var broken := preload("res://plugins/host/place.gd").new()
    broken._drive_bytes = func(): return PackedByteArray([1, 2, 3])
    _check(broken.drivable(Vector2.ZERO) and not broken.has_drive_map(), "A broken drive map is ignored, not fatal")
    road_place.free()
    no_map.free()
    broken.free()
    var stray := Package._manifest({"id": "example.stray", "api": Package.API, "min_game_version": "1.6.0", "name": "Stray", "version": "1.0.0",
        "characters": [{"id": "coat", "name": "Coat", "asset": "coat.glb", "playable": true, "outfit": "Coat", "outfit_of": "nobody"}]}, {}, false)
    _check(str(stray.get("error", "")).contains("outfit_of"), "An outfit must belong to a character in the same plugin")
    var tall := Package._manifest({"id": "example.tall", "api": Package.API, "min_game_version": "1.6.0", "name": "Tall", "version": "1.0.0",
        "characters": [{"id": "giant", "name": "Giant", "asset": "giant.glb", "playable": true, "scale": 3.5}]}, {}, false)
    _check(str(tall.get("error", "")).contains("0.4 to 3"), "A character scale above 3 is rejected")


func _place_layout(yard: String) -> void:
    var key := ID + ":yard"
    var provider = _app.db.location_areas[yard].provider
    var first: Array[String] = provider.seed_layout()
    var seeded: Dictionary = _app.db.objects.get(first[0] if first.size() == 1 else "", {})
    _check(first.size() == 1 and seeded.kind == "desk" and seeded.area == yard and Vector2(seeded.x, seeded.z) == Vector2(-3., -3.)
        and is_equal_approx(seeded.yaw, 1.5708), "A place layout builds its starting pieces where the manifest puts them")
    _check(_app.db.settings.get("place_layouts", {}).get(key, []) == ["start-desk"], "A layout piece of a missing kind waits for its collection")
    _app.db.change({"remove": first})
    _check(provider.seed_layout().is_empty() and not _app.db.objects.has(first[0] if first else ""), "A removed layout piece stays removed")
    _app.db.settings.place_layouts.erase(key)
    _check(_app.db.change({"put": [_app.db.create("desk", "qa_layout_block", Vector2(-3., -3.), 0., 0, yard)]}).is_empty()
        and provider.seed_layout().is_empty() and not _app.db.settings.get("place_layouts", {}).has(key), "A player's own piece in the way skips a layout piece")
    _app.db.change({"remove": ["qa_layout_block"]})
    _app.db.settings.place_layouts[key] = ["start-desk"]
    await _place_packs(yard)
    var plaza := "@" + (ID + ":plaza").replace(".", "_").replace(":", "_").replace("-", "_")
    _check(_app.db.location_accepts(yard, ["office"]) and _app.db.kind_available("bush", yard) and not _app.db.build_kind_enabled("fir", yard)
        and not _app.db.location_accepts(plaza, ["island"]), "A buildable place takes island and office pieces, but not outdoor-only ones")
    var office_desk: String = _app.db.change({"put": [_app.db.create("office_desk", "qa_yard_office", Vector2(0., 3.), 0., 0, yard)]})
    _app.stage.arrive(yard, Vector2(0., -1.), 0.)
    _check(office_desk.is_empty() and _app.db.item_available("qa_yard_office"), "An office piece can be built and used in a buildable place " + office_desk)
    _app.stage.home()
    _app.db.change({"remove": ["qa_yard_office"]})
    var size := [10., 10.]
    for bad: Variant in [[], [{"id": "a", "kind": "desk", "x": 6, "z": 0}], [{"id": "a", "kind": "desk", "x": 0, "z": 0, "y": 5}],
            [{"id": "a", "kind": "desk", "x": 0, "z": 0}, {"id": "a", "kind": "desk", "x": 1, "z": 1}],
            [{"id": "a", "kind": "Desk!", "x": 0, "z": 0}], [{"id": "a", "kind": "desk", "x": 0, "z": 0, "scale": 9}],
            [{"id": "a", "kind": "desk", "x": 0, "z": 0, "colour": "red"}], {"id": "a"}]:
        _check(Package._place_layout(bad, size).is_empty(), "A place layout outside the allowed fields is rejected: " + JSON.stringify(bad))
    var flat := Package._manifest({"id": "example.flat", "api": Package.API, "min_game_version": "1.6.0", "name": "Flat", "version": "1.0.0",
        "places": [{"id": "lawn", "name": "Lawn", "asset": "lawn.glb", "size": [10, 10], "layout": [{"id": "a", "kind": "desk", "x": 0, "z": 0}]}]}, {}, false)
    _check(str(flat.get("error", "")).contains("buildable place a layout"), "Only a buildable place can have a layout")
    _walk_map(yard)


## A place's walk map stops feet at walls and at the edge of its ground; doorways stay open.
func _walk_map(yard: String) -> void:
    var walk := Package._manifest({"id": "example.walls", "api": Package.API, "min_game_version": "1.6.0", "name": "Walls", "version": "1.0.0",
        "places": [{"id": "bay", "name": "Bay", "asset": "bay.glb", "size": [40, 40], "walk_map": "bay-walk.png"}]}, {}, false)
    _check(not walk.has("error") and walk.places[0].get("walk_map") == "bay-walk.png", "A place can carry a walk map")
    var gif := Package._manifest({"id": "example.walls", "api": Package.API, "min_game_version": "1.6.0", "name": "Walls", "version": "1.0.0",
        "places": [{"id": "bay", "name": "Bay", "asset": "bay.glb", "size": [40, 40], "walk_map": "walls.gif"}]}, {}, false)
    _check(str(gif.get("error", "")).contains("walk_map"), "A walk map must be a PNG")
    # The 10 by 10 metre yard: open floor, a wall along x = 1 to 2 with a doorway at z = -1 to 1,
    # and nothing to stand on past z = 4 (the edge of the ground).
    var map := Image.create(20, 20, false, Image.FORMAT_L8)
    map.fill(Color.WHITE)
    map.fill_rect(Rect2i(12, 0, 2, 20), Color.BLACK)
    map.fill_rect(Rect2i(12, 8, 2, 4), Color.WHITE)
    map.fill_rect(Rect2i(0, 18, 20, 2), Color.BLACK)
    var place = _app.db.location_areas[yard].provider
    place._walk = map
    _check(place.has_walk_map() and place.walkable(Vector2(-2., -3.), .3) and not place.walkable(Vector2(1.5, -3.)),
        "Floor on the walk map is walkable and walls are not")
    var stage = _app.stage
    stage.arrive(yard, Vector2(-1., -2.), 0.)
    var start: Vector2 = _app.db.player
    var at: Vector2 = start
    for i in 40: at = stage._try_move(at, Vector2(.1, 0.), stage.RADIUS)
    _check(at.x < 1. - stage.RADIUS + .05 and at.x > start.x + 1., "Walking into a wall stops at the wall " + str(at))
    at = Vector2(-2., 0.)
    for i in 60: at = stage._try_move(at, Vector2(.1, 0.), stage.RADIUS)
    _check(at.x > 3., "A doorway in the wall lets you through " + str(at))
    at = Vector2(-2., 2.)
    for i in 40: at = stage._try_move(at, Vector2(0., .1), stage.RADIUS)
    _check(at.y < 4. - stage.RADIUS + .05 and at.y > 2.5, "Walking stops at the edge of the ground instead of stepping onto air " + str(at))
    var slide: Vector2 = stage._try_move(Vector2(.6, -3.), Vector2(.1, .1), stage.RADIUS)
    _check(is_equal_approx(slide.x, .6) and slide.y > -3., "Walking along a wall slides instead of sticking")
    var spot: Vector2 = stage.free_spot(yard, Vector2(1.5, -3.))
    _check(place.walkable(spot, stage.RADIUS), "Arriving inside a wall puts you on open floor " + str(spot))
    _check(stage._try_move(Vector2(1.5, -3.), Vector2(-.1, 0.), stage.RADIUS) != Vector2(1.5, -3.), "Someone stuck in a wall can walk out")
    stage.home()
    place._walk = null


## Builder packs tied to a place show only there, merged into one tab with a section each.
func _place_packs(yard: String) -> void:
    var db = _app.db
    var root: String = db.shared_objects.directory
    var packs := {"qa-yard-desks": ["Build yard desks", ID + ":yard"], "qa-yard-cars": ["Build yard cars", ID + ":yard"],
        "qa-loose": ["Loose things", ""]}
    for id: String in packs:
        DirAccess.make_dir_recursive_absolute(root.path_join(id))
        var glb := FileAccess.open(root.path_join(id).path_join("thing.glb"), FileAccess.WRITE)
        glb.store_buffer(_glb(.3))
        glb.close()
        var manifest := {"api": 1, "id": id, "name": packs[id][0], "objects": [{"id": "thing", "name": "Thing", "asset": "thing.glb"}]}
        if packs[id][1]: manifest.place = packs[id][1]
        var file := FileAccess.open(root.path_join(id).path_join("collection.json"), FileAccess.WRITE)
        file.store_string(JSON.stringify(manifest))
        file.close()
    _app.refresh_shared_objects()
    var desk := "shared.qa-yard-desks.thing"
    var car := "shared.qa-yard-cars.thing"
    var loose := "shared.qa-loose.thing"
    var section := "shared." + ID + ":yard"
    _check(db.catalog.get(desk, {}).get("section") == section and db.catalog.get(car, {}).get("section") == section
        and db.catalog.get(desk, {}).get("place") == ID + ":yard", "Collections of one place share one Builder pack")
    _check(db.build_kind_enabled(desk, yard) and not db.build_kind_enabled(desk, "bay") and db.build_kind_enabled(loose, "bay"),
        "A place's pack can be built only in that place; packs without a place still build on the island")
    var catalog = _app.build_ui
    _app.stage.arrive(yard, Vector2(0., -1.), 0.)
    var inside: Array = catalog._groups()
    _check(inside == [section] and catalog._label(section) == "Build yard", "In a place with its own pack, Builder shows only that pack " + str(inside))
    _check(catalog._parts(section) == ["Build yard cars", "Build yard desks"] and catalog._part_label(section, "Build yard desks") == "Desks",
        "The place pack has one section per collection")
    _app.open("build")
    await process_frame
    await process_frame
    _check(_app.ui.action.find_child("BuildPartBuild yard desks", true, false) != null, "The Builder dock labels each section of a place pack "
        + str([_app.mode, _app.busy, catalog.category, catalog.minimized, _app.ui.teaching(), _app.db.area]))
    catalog.query = "thing"
    catalog._results()
    _check(catalog.visible_choices.has(desk) and not catalog.visible_choices.has(loose) and not catalog.visible_choices.has("desk"),
        "Search in a place with its own pack finds only that pack " + str(catalog.visible_choices))
    _app.open("build_catalog", {"section": section, "part": "Build yard cars"})
    await process_frame
    _check(_app.ui.overlay.find_child("CatalogPartAll", true, false) != null and catalog.visible_choices == [car],
        "The build catalog filters a place pack by section " + str(catalog.visible_choices))
    _app.close_all()
    _app.stage.home()
    var outside: Array = catalog._groups()
    _check(section not in outside and "shared.qa-loose" in outside and outside.size() > 1, "On the island the place's pack is hidden and the others stay " + str(outside))
    var refused: Dictionary = db.shared_objects._manifest(DirAccess.open(root.path_join("qa-loose")), "qa-loose")
    _check(not refused.has("error") and refused.place == "", "A collection without a place is unchanged")
    var file := FileAccess.open(root.path_join("qa-loose").path_join("collection.json"), FileAccess.WRITE)
    file.store_string(JSON.stringify({"api": 1, "id": "qa-loose", "name": "Loose", "place": "nowhere",
        "objects": [{"id": "thing", "name": "Thing", "asset": "thing.glb"}]}))
    file.close()
    refused = db.shared_objects._manifest(DirAccess.open(root.path_join("qa-loose")), "qa-loose")
    _check(str(refused.get("error", "")).contains("place"), "A collection's place must be a plugin place ID")
    for id: String in packs:
        for name: String in ["thing.glb", "collection.json"]: DirAccess.remove_absolute(root.path_join(id).path_join(name))
        DirAccess.remove_absolute(root.path_join(id))
    _app.refresh_shared_objects()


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
        "characters": [{"id": "visitor", "name": "Triangle visitor", "asset": "model.glb"},
            {"id": "keeper", "name": "Lighthouse keeper", "asset": "keeper.glb", "playable": true, "scale": 1.42},
            {"id": "keeper-rain", "name": "Lighthouse keeper", "asset": "keeper.glb", "playable": true, "scale": 1.42,
                "outfit": "Raincoat", "outfit_of": "keeper"}],
        "wearables": [{"id": "wrist", "name": "Wrist triangle", "asset": "wrist.glb", "socket": "left_wrist"}],
        "places": [{"id": "plaza", "name": "Triangle plaza", "asset": "model.glb", "size": [12, 8]},
            {"id": "yard", "name": "Build yard", "asset": "model.glb", "size": [10, 10], "buildable": true,
                "layout": [{"id": "start-desk", "kind": "desk", "x": -3, "z": -3, "yaw": 1.5708},
                    {"id": "later", "kind": "shared.qa-missing.chair", "x": 3, "z": -3}]}]}
    var files := {"plugin.json": JSON.stringify(manifest).to_utf8_buffer(), "icon.png": icon.save_png_to_buffer(),
        "plugin.wasm": guest, "model.glb": _glb(.3), "wrist.glb": _glb(.09), "keeper.glb": _rig_glb()}
    return _zip(path, files)


func _zip(path: String, files: Dictionary) -> bool:
    var zip := ZIPPacker.new()
    if zip.open(path) != OK: return false
    for name: String in files:
        if zip.start_file(name) != OK or zip.write_file(files[name]) != OK or zip.close_file() != OK:
            zip.close()
            return false
    return zip.close() == OK


## The crew's part tree with one small triangle on every part, in the otter's rest positions.
func _rig_glb(omit: Array = [], moved: Dictionary = {}) -> PackedByteArray:
    var rest := {"Root": [0., 0., 0.], "Body": [0., .437, 0.], "Head": [0., .422, .01], "Phone": [0., 0., 0.],
        "ArmL": [-.215, .273, 0.], "ForearmL": [0., -.163, .005], "HandL": [0., -.117, -.005],
        "ArmR": [.215, .273, 0.], "ForearmR": [0., -.163, .005], "HandR": [0., -.117, -.005],
        "ThighL": [-.098, .437, 0.], "CalfL": [0., -.177, .006], "FootL": [0., -.156, -.006],
        "ThighR": [.098, .437, 0.], "CalfR": [0., -.177, .006], "FootR": [0., -.156, -.006],
        "EyeL": [-.166, .363, .327], "LashL": [-.166, .363, .327], "BrowL": [-.166, .464, .305],
        "EyeR": [.166, .363, .327], "LashR": [.166, .363, .327], "BrowR": [.166, .464, .305]}
    rest.merge(moved, true)
    var names: Array = rest.keys().filter(func(part: String): return part not in omit)
    var nodes := []
    for part: String in names:
        var children := []
        for child: String in names:
            if Assets.RIG_PARTS[child] == part: children.append(names.find(child))
        var node := {"name": part, "translation": rest[part], "mesh": 0}
        if part == "Root": node.erase("mesh")
        if children: node.children = children
        nodes.append(node)
    # A head of Kitt-like proportions, so the keeper fits the size band.
    var head := names.find("Head")
    if head >= 0:
        nodes[head].children = nodes[head].get("children", []) + [nodes.size()]
        nodes.append({"name": "Face", "scale": [5., 12., 5.], "mesh": 0})
    # Soles that reach the ground, so the keeper's feet land when it walks.
    for side in ["L", "R"]:
        var foot := names.find("Foot" + side)
        if foot < 0: continue
        nodes[foot].children = nodes[foot].get("children", []) + [nodes.size()]
        nodes.append({"name": "Sole" + side, "translation": [0., -.104, 0.], "mesh": 0})
    return _glb(.05, nodes, [names.find("Root")])


func _glb(size: float, nodes: Array = [{"mesh": 0}], roots: Array = [0]) -> PackedByteArray:
    var triangles := PackedFloat32Array([-size, 0., 0., size, 0., 0., 0., size, 0.]).to_byte_array()
    var description := {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": roots}],
        "nodes": nodes, "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}],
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
