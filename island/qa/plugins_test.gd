extends SceneTree
## Exercise local installs, the real plugin controls, and a private island save.
const Game := preload("res://core/island.gd")
const Actions := preload("res://desktop/agent_game.gd")
const ID := "example.qa"
const VISOR := "puffin.visor"
# Import-free guest. Allocate at byte 1024 and return the JSON at byte zero.
const WASM := "0061736d01000000010c0260017f017f60027f7f017e03030200010503010001072803066d656d6f727902000c70756666696e5f616c6c6f6300000c70756666696e5f6576656e7400010a0c0205004180080b0400421d0b0b23010041000b1d7b22737461747573223a22514120706c7567696e20737461747573227d"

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
    OS.set_environment("PUFFIN_GAME_CONFIG", config)
    var profile := folder.path_join("Island")
    await _boot(profile)
    var plugins = _app.plugins
    _check(plugins.plugin("puffin.watch") != null, "The bundled watch is enabled on a fresh profile")
    _check(_entry(VISOR).active and _app.monitors.spatial_available() and not _app.monitors.wearing_visor(),
        "The bundled headset starts available and unworn")
    _press(_app.ui, "ToggleVisor")
    var visor: Node3D = _app.stage.player.get_accessory(&"puffin.visor")
    _check(_app.monitors.wearing_visor() and visor != null and visor.get_parent().name == &"Head"
        and _app.stage.player._walls._attachments.has(&"puffin.visor"), "The headset adds its mesh with wall clearance")
    _app.open("settings")
    _press(_app.ui, "OpenPlugins")
    _check(_app.mode == "plugins", "Settings opens the installed plugins page")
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
    _check(not _app.ui.teaching() and _app.db.settings.tutorial_step == _app.ui.Tutorial.Step.DONE,
        "The tutorial skips headset practice when the plugin is disabled")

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

    _app.open("phone", {"phone_tab": "island"})
    _press(_app.ui, "PhoneAddons")
    _check(_app.mode == "plugin_content", "Phone Island opens the add-on contributions")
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
    await _app.shutdown()
    _app.queue_free()
    await process_frame
    await process_frame
    await _boot(profile)
    plugins = _app.plugins
    _check(plugins.plugin("puffin.watch") == null and _entry(ID).active, "Saved choices restore for the exact approved package")
    await _status()
    _app.open("settings")
    _press(_app.ui, "OpenPlugins")
    _check(not _entry(VISOR).active and _app.db.settings.visor, "The headset stays disabled after restarting the profile")
    _toggle(VISOR)
    _check(_app.monitors.wearing_visor() and _app.stage.player.get_accessory(&"puffin.visor") != null
        and _app.ui.shortcuts.button_for("visor") != null, "Re-enabling restores the headset, HUD shortcut, and saved wear state")
    await process_frame
    var row: Node = _app.ui.find_child("Plugin_" + ID.validate_node_name(), true, false)
    _press(row, "RemovePlugin")
    _press(_app.ui, "ConfirmPluginRemoval")
    _check(_entry(ID).is_empty() and not FileAccess.file_exists(plugins.plugins_directory().path_join("plugin-" + ID + ".zip")),
        "Confirmed removal deletes the package and unloads it")
    await _finish()


func _boot(profile: String) -> void:
    _app = Game.new()
    _app.qa_path = profile
    root.add_child(_app)
    await _app.started


func _entry(id: String) -> Dictionary:
    for entry: Dictionary in _app.plugins.list_plugins():
        if entry.id == id: return entry
    return {}


func _status() -> void:
    var deadline := Time.get_ticks_msec() + 3000
    while not _app.plugins._status_labels.has(ID) and Time.get_ticks_msec() < deadline:
        await process_frame


func _toggle(id: String) -> void:
    _press(_app.ui.find_child("Plugin_" + id.validate_node_name(), true, false), "TogglePlugin")


func _press(parent: Node, name: String) -> void:
    var button := parent.find_child(name, true, false) as Button if is_instance_valid(parent) else null
    _check(button != null and button.is_visible_in_tree(), "Show " + name)
    if button and button.is_visible_in_tree(): button.pressed.emit()


func _action(contribution: String) -> String:
    return "AddonAction_" + (ID + ":" + contribution).validate_node_name()


func _package(path: String, version: String, api := 1) -> bool:
    var zip := ZIPPacker.new()
    if zip.open(path) != OK: return false
    var icon := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
    icon.fill(Color.WHITE)
    var manifest := {"id": ID, "name": "Plugin QA", "version": version, "api": api,
        "icon": "icon.png", "wasm": "plugin.wasm", "permissions": ["hud"], "events": ["area_entered"],
        "commands": [{"id": "hello", "name": "Say hello", "icon": "icon.png"}],
        "models": [{"id": "triangle", "name": "Triangle", "asset": "model.glb"}],
        "characters": [{"id": "visitor", "name": "Triangle visitor", "asset": "model.glb"}],
        "wearables": [{"id": "wrist", "name": "Wrist triangle", "asset": "wrist.glb", "socket": "left_wrist"}]}
    var files := {"plugin.json": JSON.stringify(manifest).to_utf8_buffer(), "icon.png": icon.save_png_to_buffer(),
        "plugin.wasm": WASM.hex_decode(), "model.glb": _glb(.3), "wrist.glb": _glb(.09)}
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
    var json := JSON.stringify(description).to_utf8_buffer()
    while json.size() % 4: json.append(32)
    var glb := PackedByteArray()
    glb.resize(20)
    glb.encode_u32(0, 0x46546c67)
    glb.encode_u32(4, 2)
    glb.encode_u32(8, 28 + json.size() + triangles.size())
    glb.encode_u32(12, json.size())
    glb.encode_u32(16, 0x4e4f534a)
    glb.append_array(json)
    var bin_header := glb.size()
    glb.resize(bin_header + 8)
    glb.encode_u32(bin_header, triangles.size())
    glb.encode_u32(bin_header + 4, 0x004e4942)
    glb.append_array(triangles)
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
