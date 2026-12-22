extends SceneTree
## Exercise local installs, the real plugin controls, and a private island save.
const Game := preload("res://runtime/island.gd")
const Actions := preload("res://desktop/agent_game.gd")
const ID := "example.qa"
const VISOR := "puffin.visor"
const SNAPMAKER := "puffin.snapmaker"
const MEETINGS := "puffin.meetings"
const HOME_ASSISTANT := "puffin.home_assistant"
const WORK_CORNERS := "puffin.work_corners"
const THEME := "example.qa-theme"
const U := preload("res://ui/paint.gd")
const SampleAddons := preload("res://qa/fixtures/sample_addons.gd")
const ROBOT := SampleAddons.ROBOT + ":robot"
const LEGACY_CHARACTER := "example.qa-legacy-character"
const Clips := preload("res://world/people/character_clips.gd")
const Assets := preload("res://plugins/host/assets.gd")
const HudCatalog := preload("res://ui/hud_shortcut_catalog.gd")
const Package := preload("res://plugins/host/package.gd")
const StartupChoices := preload("res://plugins/host/startup_choices.gd")
# Import-free guest. Allocate at byte 1024 and return the JSON at byte zero.
const WASM := "0061736d01000000010c0260017f017f60027f7f017e03030200010503010001072803066d656d6f727902000c70756666696e5f616c6c6f6300000c70756666696e5f6576656e7400010a0d0205004180080b050042fc000b0b8201010041000b7c7b22737461747573223a22514120706c7567696e20737461747573222c2270726576696577223a7b227469746c65223a225061636b65742070726576696577222c2274657874223a2254686520706c7567696e206f70656e6564207468652066696c652e227d2c22736f756e64223a22737461725f6368696d65227d"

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
    OS.set_environment("PUFFIN_GAME_CONFIG", config)
    var profile := folder.path_join("Island")
    await _boot(profile)
    var plugins = _app.plugins
    var defaults: Array = plugins.list_plugins().filter(func(entry): return entry.enabled).map(func(entry): return entry.id)
    defaults.sort()
    var expected := ["puffin.visor", "puffin.watch"]
    for id in ["puffin.moon", "puffin.office"]:
        if not _entry(id).is_empty(): expected.append(id)
    expected.sort()
    _check(defaults == expected, "Fresh profiles enable only Puffin Watch, VR Headset and the included Moon and Office plugins")
    for id in ["puffin.phone", MEETINGS, HOME_ASSISTANT, WORK_CORNERS, "puffin.star_chime"]:
        _check(plugins.set_enabled(id, true).is_empty(), "Opt in to " + id + " for lifecycle coverage")
    if not _entry("puffin.snapmaker").is_empty():
        _check(plugins.set_enabled("puffin.snapmaker", true).is_empty(), "Enable Snapmaker for the printer fixture")
    await _meeting_lifecycle()
    await _home_assistant_lifecycle()
    await _work_corners_lifecycle()
    _check(plugins.plugin("puffin.watch") != null, "The bundled watch is enabled on a fresh profile")
    _check(_entry(VISOR).active and _app.monitors.spatial_available() and not _app.monitors.wearing_visor(),
        "The bundled headset starts available and unworn")
    await _check_device_shortcuts()
    _press(_app.ui, "ToggleVisor")
    var visor: Node3D = _app.stage.player.get_accessory(&"puffin.visor")
    _check(_app.monitors.wearing_visor() and visor != null and visor.get_parent().name == &"Head"
        and _app.stage.player._walls._attachments.has(&"puffin.visor"), "The headset adds its mesh with wall clearance")
    _app.open("settings",{"category":"integrations"})
    _press(_app.ui, "OpenPlugins")
    _check(_app.mode == "plugins", "Settings opens the installed plugins page")
    await _plugin_navigation()
    _toggle("puffin.watch")
    _check(plugins.plugin("puffin.watch") == null and not _app.pages.has("watch"), "The toggle unloads the watch and its page")
    await process_frame
    _toggle(VISOR)
    _check(not _app.monitors.spatial_available() and not _app.monitors.wearing_visor()
        and not _app.stage.player.get_accessory(&"puffin.visor") and _app.db.settings.visor
        and not _app.stage.player._walls._attachments.has(&"puffin.visor"), "Disabling removes the headset and preserves the wear choice")
    _check(not _app.ui.shortcuts.button_for("visor") and not _app.set_visor(true), "The disabled headset has no HUD toggle or equip action")
    var outfit := Actions.call_tool(_app, "puffin_set_outfit", {"visor": true})
    _check(outfit.has("error") and not _app.monitors.wearing_visor(), "The outfit tool cannot equip a disabled headset")
    _app.open("style")
    _check(not _app.ui.overlay.find_child("PreviewVisor", true, false), "The disabled headset is absent from Outfits")
    _app.back()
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
    _check(plugins._status_labels.has(ID), "An enabled Wasm plugin returns a permitted HUD status")
    await _walking_events()

    _app.open("phone", {"phone_tab": "island"})
    _press(_app.ui, "PhoneAddons")
    _check(_app.mode == "plugin_content", "Phone Island opens the add-on contributions")
    await _live_plugin_metrics(config)
    await _host_theme(folder, config)
    await _file_viewers(folder, config)
    _app.open("phone", {"phone_tab": "island"})
    _press(_app.ui, "PhoneAddons")
    _press(_app.ui, _action("hello"))
    _press(_app.ui, _action("triangle"))
    _press(_app.ui, _action("visitor"))
    _press(_app.ui, _action("wrist"))
    var placements := _app.stage.get_node_or_null("AddonPlacements") as Node3D
    _check(placements and placements.get_child_count() == 2, "Model and character contributions appear on the island")
    _check(_app.stage.player.get_accessory(&"example.qa:wrist") != null, "A wearable attaches to the player’s wrist")
    _app.stage.arrive("cottage", Vector2.ZERO, 0.)
    if placements:
        for node: Node3D in placements.get_children():
            _check(not node.is_visible_in_tree(), "Island placements stay out of the room")

    _check(_package(path, "1.1.0", 2), "Create an incompatible package")
    _check(not plugins.install_package(path).is_empty() and _entry(ID).active, "An incompatible replacement leaves the running plugin intact")
    _check(_package(path, "1.1.0") and plugins.install_package(path).is_empty(), "Install a new package version")
    _check(_entry(ID).version == "1.1.0" and not _entry(ID).enabled and not plugins._status_labels.has(ID),
        "Replacing a package revokes its previous activation")
    _check(_app.stage.player.get_accessory(&"example.qa:wrist") == null, "Unloading removes the wearable")
    _check(not placements or not is_instance_valid(placements) or placements.get_child_count() == 0, "Unloading removes world contributions")
    _check(plugins.set_enabled(ID, true).is_empty(), "Approve the updated version")
    await _playable_characters(folder)
    _character_import_validation(folder)
    await _phone_lifecycle()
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
    _check(plugins.remove_plugin(SampleAddons.ROBOT).is_empty() and _app.stage.player.playable_scene == null
        and plugins.player_characters.available().is_empty(), "Removing the selected character returns the player to Kitt")
    _check(plugins.plugin("puffin.watch") == null and _entry(ID).active, "Saved choices restore for the exact approved package")
    await _status()
    _app.open("settings",{"category":"integrations"})
    _press(_app.ui, "OpenPlugins")
    _check(not _entry("puffin.phone").active and not _app.pages.has("phone") and not _app.ui.phone_btn,
        "Phone stays disabled when reopening the island")
    _toggle("puffin.phone")
    var restored_phone = plugins.plugin("puffin.phone")
    _check(restored_phone != null and restored_phone.radio.deck.channel == "jazz"
        and _app.pages.has("album") and _app.ui.phone_btn != null, "Turning Phone back on restores its apps and saved station")
    _check(not _entry(WORK_CORNERS).active and not _app.pages.has("projects"), "Work Corners stays disabled after restarting the profile")
    if _app.feeds.nested:
        var workspace = _app.monitors.workspace
        var owner: String = workspace.sessions.for_desk("shore")
        _check(workspace.computer.is_empty() and owner in workspace.sessions.saved_owners()
            and workspace.sessions.recent(owner).any(func(item): return item.kind == "editor" and int(item.instance) == 3),
            "Restarting with Work Corners disabled keeps the physical computer’s app history")
    _toggle(WORK_CORNERS)
    _check(_entry(WORK_CORNERS).active and _app.db.projects.paper.notes == "Keep this work corner",
        "Re-enabling restores access to the saved project")
    _check(not _entry(VISOR).active and _app.db.settings.visor, "The headset stays disabled after restarting the profile")
    _toggle(VISOR)
    _check(_app.monitors.wearing_visor() and _app.stage.player.get_accessory(&"puffin.visor") != null
        and _app.ui.shortcuts.button_for("visor") != null, "Re-enabling restores the headset, HUD shortcut, and saved wear state")
    await process_frame
    _press(_app.ui, "Plugin_" + ID.validate_node_name())
    _press(_app.ui, "RemovePlugin")
    _press(_app.ui, "CancelPluginRemoval")
    _check(_entry(ID).active, "Cancel keeps the plugin installed and enabled")
    _press(_app.ui, "RemovePlugin")
    _press(_app.ui, "ConfirmPluginRemoval")
    _check(_entry(ID).is_empty() and not FileAccess.file_exists(plugins.plugins_directory().path_join("plugin-" + ID + ".zip")),
        "Confirmed removal deletes the package and unloads it")
    await _finish()


func _playable_characters(folder: String) -> void:
    var plugin := SampleAddons.ROBOT
    var source: String = SampleAddons.ARCHIVES[plugin].path
    var plugins = _app.plugins
    var roster = plugins.player_characters
    var stage = _app.stage
    var player = stage.player
    var installed: String = plugins.install_package(source)
    _check(installed.is_empty(), "Install a data-only playable character ZIP. " + installed)
    if installed: return
    _check(roster.available().is_empty() and _entry(plugin).permissions.is_empty(),
        "The character needs approval and no code permissions")
    _app.open("style")
    var picker := _app.ui.find_child("PlayerCharacter", true, false) as OptionButton
    _check(picker and not picker.is_visible_in_tree(), "Disabled characters stay out of Outfits")
    _app.open("plugins")
    _toggle(plugin)
    _app.open("phone", {"phone_tab": "island"})
    _press(_app.ui, "PhoneAddons")
    var action := "AddonAction_" + ROBOT.validate_node_name()
    _press(_app.ui, action)
    var wardrobe = _app.modules.options.wardrobe
    _check(_app.mode == "style" and wardrobe.model.playable_scene != null and player.playable_scene == null,
        "Preview the ZIP character from the phone without changing the player")
    _press(_app.ui, "DiscardLook")
    _check(_app.mode == "plugin_content" and roster.current.is_empty(), "Cancel returns to the add-ons list")
    _press(_app.ui, action)
    _press(_app.ui, "Wear")
    _check(roster.current == ROBOT and player.playable_scene != null and _app.stage.player == player,
        "Play as the model on the same player actor")
    if not player.playable_scene: return
    _check(not player._courier.suit.visible and player._part.Head.layers == 0,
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
    _check(stage.flight._playable != null and not stage.flight._suit.visible
        and stage.flight._playable.animation.player.current_animation == &"travel",
        "Map travel plays the character’s embedded travel clip")
    stage.flight.finish()
    _check(_app.db.area == "cottage" and player.playable_scene != null and player.is_visible_in_tree(),
        "Travel lands the same character inside a room")
    _app.open("style")
    _check(plugins.set_enabled(plugin, false).is_empty() and player.playable_scene == null
        and _app.db.settings.get("player_character") == ROBOT, "Disabling the ZIP falls back to Kitt while keeping the choice")
    await process_frame
    await process_frame
    picker = _app.ui.find_child("PlayerCharacter", true, false) as OptionButton
    _check(picker and not picker.is_visible_in_tree() and wardrobe.model.playable_scene == null,
        "An open Outfits view stops previewing the disabled character")
    _app.back()
    _check(player._courier.suit.visible and player._part.Head.layers != 0
        and player.get_accessory(&"qa_equipment") == attachment and attachment.get_parent().name == &"ForearmL",
        "Fallback restores Kitt and moves equipment back to the host socket")
    _check(plugins.set_enabled(plugin, true).is_empty() and roster.current == ROBOT,
        "Re-enabling restores the saved character")
    _app.open("style")
    picker = _app.ui.find_child("PlayerCharacter", true, false) as OptionButton
    if not picker:
        _check(false, "Outfits shows the character picker")
        return
    picker.select(0)
    picker.item_selected.emit(0)
    _press(_app.ui, "Wear")
    _check(roster.current.is_empty() and player.playable_scene == null and not _app.db.settings.has("player_character"),
        "Pick Kitt directly from Outfits")
    _app.open("style")
    picker = _app.ui.find_child("PlayerCharacter", true, false) as OptionButton
    picker.select(1)
    picker.item_selected.emit(1)
    _press(_app.ui, "Wear")
    _check(roster.current == ROBOT, "Select an installed character directly from Outfits")
    player.detach_accessory(&"qa_equipment")
    var update := folder.path_join("character-update.zip")
    _check(_character_update(source, update, true, ["run", "travel"]), "Build an update missing two required clips")
    var missing: String = plugins.install_package(update)
    _check("run, travel" in missing and roster.current == ROBOT and _entry(plugin).version == "1.1.0",
        "List both missing clips and keep the approved character during a rejected update")
    _check(_character_update(source, update, false) and not plugins.install_package(update).is_empty() and roster.current == ROBOT,
        "A character update with a missing asset leaves the current character in play")
    _check(_character_update(source, update, true, ["phone_sit"]) and plugins.install_package(update).is_empty()
        and roster.current.is_empty() and not _entry(plugin).active, "A valid replacement waits for fresh approval")
    _check(plugins.set_enabled(plugin, true).is_empty() and roster.current == ROBOT
        and roster.available()[0].name == "Harbor Robot II", "Approval restores the stable character ID from the new package")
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
    manifest.playable_characters[0].name = "Harbor Robot II"
    var files := {"plugin.json": JSON.stringify(manifest).to_utf8_buffer()}
    if valid: files[manifest.playable_characters[0].asset] = model
    return _zip(output, files)


func _character_import_validation(folder: String) -> void:
    var manifest := {"api": 1, "id": LEGACY_CHARACTER, "name": "QA legacy character", "version": "1.0.0",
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


func _phone_lifecycle() -> void:
    var plugins = _app.plugins
    var phone = plugins.plugin("puffin.phone")
    _check(phone != null, "Phone remains available after explicit opt-in")
    if not phone: return
    _app.close_all()
    _app.open("settings", {"category": "integrations"})
    _press(_app.ui, "OpenPlugins")
    _press(_app.ui, "Plugin_" + "puffin.phone".validate_node_name())
    _press(_app.ui, "OpenPhoneDefaults")
    _check(_app.mode == "phone_defaults" and _app.ui.find_child("StockSearch", true, false) != null,
        "Phone settings opens its configuration editor")
    _app.back()
    _check(_app.mode == "plugin_details" and _app.args.plugin == "puffin.phone",
        "Back returns to Phone settings")
    _press(_app.ui, "OpenPhone")
    _app.open("album")
    _app.open("tuner")
    phone.radio._station("jazz")
    _check(plugins.set_enabled("puffin.phone", false).is_empty() and _app.mode == "plugin_details",
        "Disabling Phone closes the tuner and removes its pages from Back")
    for page in ["phone", "album", "camera", "tuner", "web_photo", "phone_defaults"]:
        _check(not _app.pages.has(page) and not _app.trail.any(func(entry): return entry[0] == page),
            "Phone disable removes " + page)
    _check(not _app.ui.phone_btn and not _app.ui.shortcuts.actions.has("camera")
        and not _app.ui.shortcuts.actions.has("tuner"), "Phone disable removes the island shortcuts")
    _check(phone.radio.get_children().all(func(voice): return not voice.playing and not voice.stream),
        "Phone disable stops both radio voices")
    _check(Actions.call_tool(_app, "puffin_radio", {"action": "play"}).has("error")
        and not _app.db.build_kind_enabled("tuner"), "Disabled Cove Radio has no agent or Builder action")
    _check(_app.pages.has("photo") and _app.pages.has("media") and _app.pages.has("connections"),
        "Island files, local media and connectivity keep their game routes")
    await process_frame


func _walking_events() -> void:
    var denied := Package._manifest({"id": "example.denied", "api": 1, "name": "Denied",
        "version": "1.0.0", "wasm": "plugin.wasm", "events": ["walking_path_drawn"]}, {}, false)
    _check("walking_path permission" in denied.get("error", ""), "Subscriptions require walking path permission")

    var plugins = _app.plugins
    var chime: AudioStream = _app.sound._FX.star_chime
    for voice in _app.sound._voices:
        if voice.stream == chime: voice.stop()
    plugins._clear_status(ID)
    var points := PackedVector2Array([Vector2.ZERO, Vector2(-21, 40), Vector2(33, 51)])
    for i in 2:
        _app.stage.footpath.walking_path_drawn.emit(points)
    var jobs: Array = plugins._jobs.filter(func(job): return job.plugin == ID and job.event == "walking_path_drawn")
    _check(jobs.size() == 2 and jobs[0].data.points == [[0, 0], [-21, 40], [33, 51]],
        "Identical completed strokes enqueue separate events with ordered pixel pairs")
    await _status()
    _check(plugins._status_labels.has(ID) and _app.sound._voices.any(func(voice): return voice.stream == chime and voice.playing),
        "The installed guest handles the drawing event and plays a permitted chime")


func _check_device_shortcuts() -> void:
    var shortcuts = _app.ui.shortcuts
    _check(shortcuts.pins.top == HudCatalog.DEFAULT_TOP, "The top defaults include Devices, the headset and Pockets")
    _app.open("hud_shortcuts")
    var ui: Control = _app.ui.screen
    _check(ui.find_child("HudAdd_watch",true,false) != null and ui.find_child("HudAdd_album",true,false) == null,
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
    _check(ui.find_child("HudAdd_album",true,false) != null and ui.find_child("HudAdd_watch",true,false) == null,
        "App Shortcuts recommends apps")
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
    patch.store_string(original + "\n[ui.metrics]\nbutton_compact = 40\nfont_caption = 16\nspace_gap = 12\nradius_small = 8\n" +
        "\n[ui.palette.shared.plugins.example.qa]\nmint_hover_pressed = \"#80b6bd\"\npine_pressed_text = \"#142424\"\n")
    patch.close()
    var deadline := Time.get_ticks_msec() + 6000
    while action.custom_minimum_size.y != 40 and Time.get_ticks_msec() < deadline:
        await create_timer(.05).timeout
    _check(action.custom_minimum_size.y == 40 and action.get_theme_font_size("font_size") == 16
        and style.content_margin_left == 12 and style.corner_radius_top_left == 8,
        "Update the installed ZIP's existing button without reloading the guest")
    _check(status.get_theme_font_size("font_size") == 16, "Apply the same caption change to its HUD status")
    _check(held.bg_color == Color("80b6bd") and pressed.bg_color == Color("62a7a9") and
        action.get_theme_color("font_pressed_color") == Color("142424") and
        action.get_theme_color("font_hover_pressed_color") == Color("142424"),
        "Reload the command in place and prefer the local pressed role over authored colors")
    patch = FileAccess.open(config, FileAccess.WRITE)
    patch.store_string(original)
    patch.close()


func _host_theme(folder: String, config: String) -> void:
    var plugins = _app.plugins
    var id := SampleAddons.PAINT
    var sample: String = SampleAddons.ARCHIVES[id].path
    var action := _app.ui.find_child(_action("hello"), true, false) as Button
    var done := _app.ui.find_child("DoneAddons", true, false) as Button
    _check(action != null and done != null, "Host theme test finds a real add-on command and native action")
    if not action or not done: return
    var addon_state: StyleBoxFlat = action.get_theme_stylebox("normal")
    var native_state: StyleBoxFlat = done.get_theme_stylebox("normal")
    var focus_ring: StyleBoxFlat = done.get_theme_stylebox("focus")
    var category := U.category(_app.ui.play, "Theme QA", "settings", func(): pass)
    U.set_category(category, true)
    category.hide()
    var navigation: StyleBoxFlat = category.get_theme_stylebox("normal")
    var prior_appearance := U.Palette.dark
    var deadline := Time.get_ticks_msec() + 6000
    while U.px(U.CAPTION) != 14 and Time.get_ticks_msec() < deadline:
        await create_timer(.025).timeout

    _check(plugins.install_package(sample).is_empty() and not _entry(id).enabled
        and _entry(id).permissions == ["Change game and add-on colors, typography, and layout"],
        "Install Harbor Paint without granting the separate host theme permission")
    for mode: String in ["light", "dark"]:
        U.apply_theme(mode)
        var stock_native := native_state.bg_color
        var stock_addon := addon_state.bg_color
        var stock_focus := focus_ring.border_color
        var stock_navigation := navigation.bg_color
        _check(action.get_theme_font_size("font_size") == 14 and addon_state.content_margin_left == 10,
            "Installed but disabled host theme leaves stock Paint metrics in " + mode)
        action.grab_focus()
        _check(plugins.set_enabled(id, true).is_empty(), "Approve the host theme in " + mode)
        await process_frame
        _check(is_instance_valid(action) and action.has_focus() and
            action.get_theme_stylebox("normal") == addon_state and done.get_theme_stylebox("normal") == native_state,
            "Keep the visible add-on command, native action and keyboard focus in " + mode)
        if not is_instance_valid(action): return
        var dark := mode == "dark"
        _check(native_state.bg_color == Color("483870" if dark else "e3d8ff")
            and addon_state.bg_color == Color("3b3653" if dark else "eee7fd"),
            "Apply shared theme colors to both existing action styles in " + mode)
        _check(done.get_theme_font_size("font_size") == 17 and native_state.content_margin_left == 13
            and native_state.border_width_left == 2 and action.get_theme_font_size("font_size") == 15
            and addon_state.content_margin_left == 11,
            "Apply type, insets and outlines through normal Paint presets in " + mode)
        _check(focus_ring.border_color == Color("dec6ff" if dark else "834cde")
            and focus_ring.border_width_top == 3 and native_state.corner_radius_top_left == 8
            and navigation.bg_color == Color("423564" if dark else "e6d9f9"),
            "Apply keyboard focus, corners and scoped navigation through Paint in " + mode)
        _check(action.get_theme_stylebox("pressed").bg_color == Color("62a7a9"),
            "Retain the add-on author’s explicit color in " + mode)
        _check(plugins.set_enabled(id, false).is_empty() and native_state.bg_color == stock_native
            and addon_state.bg_color == stock_addon and action.get_theme_font_size("font_size") == 14
            and focus_ring.border_color == stock_focus and focus_ring.border_width_top == 2
            and native_state.corner_radius_top_left == 12 and navigation.bg_color == stock_navigation,
            "Disabling the host theme restores both controls in " + mode)

    _check(plugins.set_enabled(id, true).is_empty(), "Re-enable the data-only ZIP")
    var original := FileAccess.get_file_as_string(config)
    var patch := FileAccess.open(config, FileAccess.WRITE)
    patch.store_string(original + "\n[ui.metrics]\nfont_caption = 14\nspace_gap = 10\nline_focus = 2\n" +
        "\n[ui.palette.shared]\nactive = \"#c7ace8\"\n" +
        "\n[ui.palette.shared.settings]\nnavigation = \"#d4c1ef\"\n" +
        "\n[ui.colors]\nselected_surface_dark = \"#47546d\"\n")
    patch.close()
    deadline = Time.get_ticks_msec() + 6000
    while addon_state.bg_color != Color("47546d") and Time.get_ticks_msec() < deadline:
        await create_timer(.025).timeout
    _check(native_state.bg_color == Color("c7ace8") and addon_state.bg_color == Color("47546d")
        and action.get_theme_font_size("font_size") == 14 and addon_state.content_margin_left == 10
        and focus_ring.border_width_top == 2 and navigation.bg_color == Color("d4c1ef"),
        "Explicit local roles, referenced variables and stock-valued metrics override the theme")
    patch = FileAccess.open(config, FileAccess.WRITE)
    patch.store_string(original)
    patch.close()
    deadline = Time.get_ticks_msec() + 6000
    while action.get_theme_font_size("font_size") != 15 and Time.get_ticks_msec() < deadline:
        await create_timer(.025).timeout
    _check(native_state.bg_color == Color("483870") and addon_state.bg_color == Color("3b3653")
        and focus_ring.border_width_top == 3 and navigation.bg_color == Color("423564"),
        "Removing the local patch returns to the approved theme")
    _check(plugins.remove_plugin(id).is_empty() and _entry(id).is_empty()
        and action.get_theme_font_size("font_size") == 14 and native_state.border_width_left == U.px(U.BUTTON_OUTLINE),
        "Removing an active host theme restores stock styling and forgets approval")
    _check(plugins.install_package(sample).is_empty() and not _entry(id).enabled and plugins.remove_plugin(id).is_empty(),
        "Reinstalling the same archive requires fresh approval")
    category.queue_free()
    U.apply_theme("dark" if prior_appearance else "light")
    _reject_host_themes(folder, sample)


func _reject_host_themes(folder: String, sample: String) -> void:
    var archive := ZIPReader.new()
    if archive.open(sample) != OK:
        _check(false, "Read the Harbor Paint fixture")
        return
    var base: Dictionary = JSON.parse_string(archive.read_file("plugin.json").get_string_from_utf8())
    archive.close()
    var rejected := {
        "the legacy plugin-only permission": {"permissions": ["theme_overrides"]},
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
        "plugin default roles": {"host_theme": {"colors": {"dark": {"plugin_defaults.puffin.snapmaker.white": "#012345"}}}},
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
            and _entry(SampleAddons.PAINT).is_empty(), "Reject a host theme with " + label + " " + problem)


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
    var theme := {"id": THEME, "name": "QA colors", "version": "1.0.0", "api": 1,
        "permissions": ["theme_overrides"],
        "color_overrides": {ID: {"shared": {"paper": "#535ea9"}}}}
    zip.open(theme_path)
    zip.start_file("plugin.json")
    zip.write_file(JSON.stringify(theme).to_utf8_buffer())
    zip.close_file()
    zip.close()
    _check(plugins.install_package(theme_path).is_empty() and fill.bg_color == Color("31492c"),
        "A theme package needs approval before it paints another plugin")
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
    var builtin = plugins.plugin(SNAPMAKER)
    _app.use(print_file)
    for _frame in 80:
        if builtin.studio.preview: break
        await create_timer(.025).timeout
    _check(_app.mode == "toolpath" and is_instance_valid(builtin.studio.preview)
        and builtin.studio.report.get("segments") == 4, "G-code opens the bundled viewer and renders extrusion geometry")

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
    _check(_app.mode == "plugin_file_viewer", "A configured viewer wins for an overlapping extension")
    _check(plugins.set_enabled(ID,false).is_empty() and _app.mode != "plugin_file_viewer",
        "Disabling the guest dismisses its open preview")
    _app.use(print_file)
    _check(_app.mode == "toolpath", "A disabled preference falls back to the bundled viewer")
    _check(plugins.set_enabled(SNAPMAKER,false).is_empty(), "Disable the bundled Snapmaker")
    _app.use(print_file)
    _check(_app.mode == "item" and _app.pages.has("devices") and not _app.pages.has("model"),
        "Disabling Snapmaker removes its viewers and keeps the generic file and device screens")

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
    OS.set_environment("PUFFIN_GAME_CONFIG", config)
    var profile := folder.path_join("SetupIsland")
    var selection := {"puffin.watch": false, VISOR: true, ID: true}
    _check(StartupChoices.save(profile, selection), "First-run setup can write plugin choices before the island exists")
    await _boot(profile)
    var stored: Dictionary = _app.db.prefs("settings").get("plugins", {})
    _check(not _entry("puffin.watch").enabled and not _entry("puffin.watch").active
        and _entry(VISOR).active, "Setup choices apply before plugin activation and override stock defaults")
    _check(stored.get("puffin.watch") == false and stored.get(VISOR) == true and not stored.has(ID)
        and not FileAccess.file_exists(StartupChoices.path(profile)),
        "Setup choices are saved on the island without granting approval to other packages")
    _check(_app.plugins.set_enabled("puffin.watch", true).is_empty(), "Settings can change the initial plugin choice")
    await _app.shutdown()
    _app.queue_free()
    await process_frame
    _check(StartupChoices.save(profile, selection), "Stage a retry of the original setup choices")
    await _boot(profile)
    _check(_entry("puffin.watch").active and not FileAccess.file_exists(StartupChoices.path(profile)),
        "A retry preserves the player's saved plugin choice")
    await _app.shutdown()
    _app.queue_free()
    await process_frame


func _boot(profile: String) -> void:
    _app = Game.new()
    _app.qa_path = profile
    root.add_child(_app)
    await _app.started


func _meeting_lifecycle() -> void:
    var plugins = _app.plugins
    var db = _app.db
    _check(_entry(MEETINGS).active and db.build_kind_enabled("whiteboard"), "Meetings starts enabled with its Builder pieces")
    var board: Dictionary = db.incoming(db.create("whiteboard"))
    board.meeting = {"elements":[{"type":"sticky","x":80,"y":40,"text":"Keep the board"}]}
    var saved: String = db.change({"put":[board]})
    _check(saved.is_empty(), "Save a whiteboard before toggling the plugin")
    if saved: return
    _app.open("phone", {"phone_tab":"island"})
    _press(_app.ui, "PhoneToolMeetings")
    _check(_app.mode == "meetings", "Meetings contributes its phone entry and page")
    _app.use(board.id)
    _check(_app.mode == "meeting" and _app.ui.overlay.find_child("BoardEditor", true, false) != null,
        "Player can use the saved board")
    _check(plugins.set_enabled(MEETINGS, false).is_empty() and _app.mode != "meeting",
        "Disabling closes the active board")
    _check(not _app.pages.has("meetings") and not plugins.item_view("whiteboard") and not db.build_kind_enabled("whiteboard"),
        "Disabling removes the meeting pages, item action and Builder pieces")
    _app.open("phone", {"phone_tab":"island"})
    _check(not _app.ui.overlay.find_child("PhoneToolMeetings", true, false), "Phone hides the disabled plugin")
    _app.open("settings", {"category":"integrations"})
    _press(_app.ui, "OpenPlugins")
    _toggle(MEETINGS)
    await process_frame
    _app.use(board.id)
    _check(_entry(MEETINGS).active and _app.mode == "meeting" and db.objects[board.id].meeting == board.meeting,
        "Re-enabling in Settings restores the editor with the saved drawing")
    _app.close_all()


func _home_assistant_lifecycle() -> void:
    var plugins = _app.plugins
    var routes := ["home_assistant", "home_reconnect", "home_link", "home_disconnect"]
    _check(_entry(HOME_ASSISTANT).active and routes.all(func(route): return _app.pages.has(route)),
        "Home Assistant starts enabled with its contributed pages")
    _app.open("settings", {"category":"integrations"})
    _press(_app.ui, "OpenPlugins")
    _press(_app.ui, "Plugin_" + HOME_ASSISTANT.validate_node_name())
    _press(_app.ui, "OpenHomeAssistant")
    _check(_app.mode == "home_assistant", "Open Home Assistant from its plugin settings")
    _check(plugins.set_enabled(HOME_ASSISTANT, false).is_empty() and _app.mode == "plugin_details",
        "Disabling Home Assistant closes the panel and returns to its settings")
    _check(not routes.any(func(route): return _app.pages.has(route)) and not HudCatalog.entries(_app).has("home_assistant"),
        "Disabling removes Home Assistant pages and its HUD shortcut")
    _app.open("devices")
    _check(not _app.ui.overlay.find_child("DeviceHomeAssistant",true,false), "Devices hides the disabled plugin")
    _app.back()
    await process_frame
    _press(_app.ui, "TogglePlugin")
    _check(_entry(HOME_ASSISTANT).active and HudCatalog.entries(_app).has("home_assistant"),
        "Re-enabling restores the Home Assistant shortcut")
    _app.open("devices")
    _press(_app.ui, "DeviceHomeAssistant")
    _check(_app.mode == "devices" and _app.ui.overlay.find_child("DeviceSettings",true,false), "Devices embeds the Home Assistant connection settings")
    _press(_app.ui, "OpenHomeAssistant")
    _check(_app.mode == "home_assistant", "Devices opens the enabled plugin")
    _app.close_all()


func _work_corners_lifecycle() -> void:
    var plugins = _app.plugins
    var db = _app.db
    var routes := ["projects", "corner_form", "corner_sites"]
    if _app.feeds.nested: routes.append_array(["corner_settings", "corner_desks", "corner_preset"])
    _check(_entry(WORK_CORNERS).active and routes.all(func(route): return _app.pages.has(route)),
        "Work Corners starts enabled with its contributed pages")
    var space = _app.monitors.workspace
    var saved_desk := ""
    var saved_portable := ""
    if space:
        saved_desk = space.sessions.for_desk("shore")
        saved_portable = space.sessions.portable("paper")
        _check(saved_desk != saved_portable and space.select_computer(saved_desk) and space.computer == saved_desk,
            "Enabled Work Corners selects a physical desktop profile")
        var example := {"computer":saved_desk,"kind":"editor","instance":3,"state":"live"}
        _check(space.sessions.remember(example), "Record a recent app in the physical profile")
    db.projects.paper.notes = "Keep this work corner"
    _check(db.persist("projects",db.projects), "Save a project before toggling Work Corners")
    _app.open("settings", {"category":"integrations"})
    _press(_app.ui, "OpenPlugins")
    _press(_app.ui, "Plugin_" + WORK_CORNERS.validate_node_name())
    _press(_app.ui, "OpenWorkCorners")
    _check(_app.mode == "projects", "Open Work Corners from its plugin settings")
    _app.open("corner_form", {"key":"paper"})
    _check(plugins.set_enabled(WORK_CORNERS, false).is_empty() and _app.mode == "plugin_details",
        "Disabling closes the corner editor and removes its history entries")
    _check(not routes.any(func(route): return _app.pages.has(route)) and not HudCatalog.entries(_app).has("projects")
        and not _app.ui.corner_btn.visible, "Disabling removes Work Corners pages and HUD controls")
    _check(db.projects.paper.notes == "Keep this work corner", "Disabling preserves the saved corner")
    if space:
        _check(space.computer.is_empty() and saved_desk in space.sessions.saved_owners() and not space.sessions.recent(saved_desk).is_empty()
            and space.select_computer(saved_desk) and not space.select_computer(saved_portable),
            "Disabling Work Corners retains physical profiles and hides the portable corner")
        _check(not space.belongs({"computer":saved_desk,"kind":"editor","instance":3,"state":"live"},""),
            "A desk window stays outside the shared desktop")
        space.dock._computers()
        var dock_menu: Control = space.dock.menu
        _check(dock_menu and dock_menu.name == "Workspaces" and not dock_menu.find_child("DockCorners",true,false)
            and not dock_menu.find_children("*","Button",true,false).any(func(button):return button.has_meta("computer")),
            "The dock keeps its workspaces and removes the computer switcher")
        space.dock.dismiss()
    _app.open("phone")
    _check(not _app.ui.overlay.find_child("PhoneCorners",true,false), "The phone hides the disabled corner selector")
    _app.open("quick_find", {"query":"work corners","owner":saved_desk})
    var find = _app.modules.quick_find
    _check("Corners" not in find.filters and find.launch_desk == saved_desk and not find.index.rows.any(func(item):
        return item.type in ["corner","personal"] or item.get("page") == "projects"),
        "Launcher keeps the physical computer and excludes disabled corners")
    _app.open("computer", {"id":"shore"})
    _check(_app.mode == "computer" and _app.ui.overlay.find_child("DeskApps",true,false),
        "A physical computer keeps its apps available")
    if space: await _physical_desktop_routes(space)
    _app.open("codex")
    _check(_app.mode == "codex" and is_instance_valid(_app.modules.prompt.field), "Pip still opens without Work Corners")
    _app.close_all()
    var active: String = db.active
    for key in [KEY_M, KEY_2, KEY_SPACE]:
        var event := InputEventKey.new()
        event.pressed = true
        event.keycode = key
        event.physical_keycode = key
        event.ctrl_pressed = key != KEY_M
        root.push_input(event,true)
        event = event.duplicate()
        event.pressed = false
        root.push_input(event,true)
    _check(_app.mode.is_empty() and db.active == active, "Work Corners keyboard shortcuts are inactive")
    _app.open("settings", {"category":"integrations"})
    _press(_app.ui, "OpenPlugins")
    _toggle(WORK_CORNERS)
    _check(routes.all(func(route): return _app.pages.has(route)) and _app.ui.corner_btn.visible,
        "Re-enabling restores the corner routes and HUD entry")
    if space:
        _check(space.sessions.for_desk("shore") == saved_desk and space.sessions.portable("paper") == saved_portable
            and space.sessions.recent(saved_desk).any(func(item):return item.kind == "editor" and int(item.instance) == 3),
            "Re-enabling restores the original profile and its recent apps")
    _toggle(WORK_CORNERS)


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


func _toggle(id: String) -> void:
    _press(_app.ui, "Plugin_" + id.validate_node_name())
    _check(_app.mode == "plugin_details" and _app.args.get("plugin") == id, "Open preferences for " + id)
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
        _check(search != null, "Search the plugin directory at " + str(viewport))
        if not search: break
        search.text = "watch"
        search.text_changed.emit(search.text)
        _check(not _app.ui.find_child("Plugin_" + VISOR.validate_node_name(), true, false).visible,
            "Filter unrelated plugins")
        var frame: Control = _app.ui.find_child("OptionsPage", true, false)
        var rail: Control = _app.ui.find_child("MenuRail", true, false)
        _check(rail.visible == (viewport.x > U.px(U.BOOK_WIDTH)), "The directory uses the expected navigation at " + str(viewport))
        _check(Rect2(Vector2.ZERO, viewport).encloses(frame.get_rect()), "Plugin directory fits its viewport")
        var width := frame.size.x
        search.text_submitted.emit(search.text)
        await process_frame
        await process_frame
        var strap := _app.ui.find_child("WatchStrap", true, false) as OptionButton
        _check(_app.mode == "plugin_details" and strap != null, "Enter opens the watch plugin and its strap menu")
        if strap:
            var watch = _app.plugins.plugin("puffin.watch")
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


func _action(contribution: String) -> String:
    return "AddonAction_" + (ID + ":" + contribution).validate_node_name()


func _package(path: String, version: String, api := 1) -> bool:
    var icon := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
    icon.fill(Color.WHITE)
    var manifest := {"id": ID, "name": "Plugin QA", "version": version, "api": api,
        "icon": "icon.png", "wasm": "plugin.wasm",
        "permissions": ["hud", "file_preview", "walking_path", "sound_effects"],
        "events": ["area_entered", "walking_path_drawn"],
        "commands": [{"id": "hello", "name": "Say hello", "icon": "icon.png"}],
        "viewers": [{"id": "packet", "name": "Open packet", "extensions": ["qaformat", "gcode"]}],
        "colors": {"shared": {"paper": "#daedd6", "mint_pressed": "#62a7a9",
            "pine_pressed_text": "#203d3e", "pine_hover_pressed_text": "#192745"}, "dark": {"paper": "#31492c"}},
        "models": [{"id": "triangle", "name": "Triangle", "asset": "model.glb"}],
        "characters": [{"id": "visitor", "name": "Triangle visitor", "asset": "model.glb"}],
        "wearables": [{"id": "wrist", "name": "Wrist triangle", "asset": "wrist.glb", "socket": "left_wrist"}]}
    var files := {"plugin.json": JSON.stringify(manifest).to_utf8_buffer(), "icon.png": icon.save_png_to_buffer(),
        "plugin.wasm": WASM.hex_decode(), "model.glb": _glb(.3), "wrist.glb": _glb(.09)}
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
    await _app.shutdown()
    print("QA checks ", _checks, " issues ", _failures)
    quit(1 if _failures else 0)
