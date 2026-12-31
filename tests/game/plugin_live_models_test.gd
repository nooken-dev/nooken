extends "res://qa/ui_test.gd"
## End-to-end synthetic managed plugin, saved Builder prop, and bounded live loopback data.

const Package := preload("res://plugins/host/package.gd")
const Model := preload("res://plugins/host/live_model.gd")
const Feed := preload("res://plugins/host/live_feed.gd")
const ID := "example.kinetic-display"
const KIND := "addon." + ID + ".sculpture"
const LIVE := {"parts": ["Arm", "Platform", "Wheel"], "preview": {"path": "/geometry", "parent": "Platform"}}


class Service extends Node:
    var server := TCPServer.new()
    var peers: Array[StreamPeerTCP] = []
    var payload := {}
    var geometry := PackedByteArray()
    var response_key := "different-job"
    var downloads := 0

    func _process(_delta: float) -> void:
        while server.is_connection_available(): peers.append(server.take_connection())
        for peer: StreamPeerTCP in peers.duplicate():
            peer.poll()
            if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
                peers.erase(peer)
                continue
            if not peer.get_available_bytes(): continue
            var line := peer.get_utf8_string(peer.get_available_bytes()).get_slice("\r\n", 0)
            var bytes := JSON.stringify(payload).to_utf8_buffer()
            var headers := "Content-Type: application/json\r\n"
            if line.begins_with("GET /geometry "):
                downloads += 1
                bytes = geometry
                headers = "Content-Type: model/gltf-binary\r\nX-Nooken-Preview-Key: " + response_key + "\r\n"
            peer.put_data(("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: %d\r\n%s\r\n" % [bytes.size(), headers]).to_utf8_buffer())
            peer.put_data(bytes)
            peer.disconnect_from_host()
            peers.erase(peer)


class Companion extends Node:
    var origin := ""
    var digest := ""
    var running := false

    func describe(_id: String, _companion: String) -> Dictionary:
        return {"name": "Kinetic Display companion", "platform": "Fixture", "origin": origin}

    func provision(_id: String, _companion: String, approved: String, complete: Callable) -> void:
        digest = approved
        complete.call_deferred("")

    func start(_id: String, _companion: String, approved: String) -> String:
        running = not approved.is_empty() and digest == approved
        return "" if running else "Fixture companion not approved"

    func stop(_id: String) -> void:
        running = false

    func status(_id: String, _companion: String, _digest: String) -> Dictionary:
        return {"state": "running" if running else "installed"}


func exercise() -> void:
    await boot()
    var service := Service.new()
    root.add_child(service)
    check(service.server.listen(0, "127.0.0.1") == OK, "Start the isolated companion fixture")
    var bridge := Companion.new()
    bridge.origin = "http://127.0.0.1:%d" % service.server.get_local_port()
    game.plugins._companions.queue_free()
    game.plugins._companions = bridge
    game.plugins.add_child(bridge)

    var manifest := {"id": ID, "name": "Kinetic Display", "api": 1, "version": "1.0.0",
        "min_game_version": Package.LIVE_MODEL_MINIMUM, "wasm": "guest.wasm", "permissions": ["loopback_http"],
        "setup": {"companion": "kinetic-display"}, "local_service": {"port": service.server.get_local_port(), "status_path": "/status"},
        "models": [{"id": "sculpture", "name": "Kinetic Display", "asset": "sculpture.glb",
            "build": {"section": "Studio"}, "live": LIVE}]}
    check(not Package._manifest(manifest, {}, false).has("error"), "Validate the declared live model")
    var invalid := manifest.duplicate(true)
    invalid.models[0].live.preview.path = "https://example.test/other"
    check(Package._manifest(invalid, {}, false).has("error"), "Reject an off-origin preview URL")
    var zip := game.qa_path.path_join("kinetic.zip") as String
    var bytes := _glb([
        {"name": "Platform", "mesh": 0, "scale": [1., .12, 1.], "translation": [0., .08, 0.]},
        {"name": "Arm", "mesh": 0, "scale": [.14, .12, .55], "translation": [-.35, .55, 0.]},
        {"name": "Wheel", "mesh": 0, "scale": [.18, .18, .18], "translation": [.35, .55, 0.]},
    ])
    _zip(zip, manifest, bytes)
    var draft: Dictionary = game.plugins.prepare_package(zip)
    check(not draft.has("error") and draft.has("companion"), "Inspect the whole ZIP before dependency approval")
    if draft.has("error"):
        print(draft.error)
        await done()
        return

    var installed := {"done": false, "error": ""}
    game.plugins.install_with_companion(draft, func(error: String):
        installed.error = error
        installed.done = true)
    await _until(func(): return installed.done)
    check(installed.done and installed.error.is_empty() and not bridge.running, "Install the validated ZIP without starting its service")
    check(game.plugins.set_enabled(ID, true).is_empty() and bridge.running, "Enable the approved companion and Builder contribution")

    game.open("build", {"kind": KIND})
    var placed := {}
    for at in [Vector2(9, -2), Vector2(11, -4), Vector2(10, 7), Vector2(-5, 7)]:
        var patch: Dictionary = game.builder.placement(at)
        if not patch.is_empty() and game.builder.commit(patch):
            placed = patch.put[0]
            break
    game.close_all()
    var nodes := get_nodes_in_group(Model.GROUP)
    check(not placed.is_empty() and nodes.size() == 1, "Track the saved world prop without tracking the Builder ghost")
    if nodes.is_empty():
        await done()
        return
    var live = nodes[0]
    var arm: Node3D = live._parts.Arm.node
    var wheel: MeshInstance3D = live._parts.Wheel.node
    var rest := arm.position
    if DisplayServer.get_name() != "headless":
        db.settings.quality = 0
        game.apply_settings()
        root.scaling_3d_scale = .65
        for scenery: Node in [game.stage.bay, game.stage.ecology, game.stage.weather]:
            if scenery is Node3D: scenery.hide()
        var camera := Camera3D.new()
        game.stage.add_child(camera)
        camera.position = live._scene.global_position + Vector3(2.1, 1.35, 2.1)
        camera.look_at(live._scene.global_position + Vector3.UP * .28)
        camera.current = true
    service.geometry = _glb([{"name": "PreviewFixture", "mesh": 0, "scale": [220., 240., 200.]}])
    check(not Feed._pack_preview(service.geometry).is_empty(),
        "Accept bounded raw millimetre dimensions independently of the furniture limit")
    var oversized := _glb([{"name": "PreviewFixture", "mesh": 0, "scale": [1010., 240., 200.]}])
    check(Feed._pack_preview(oversized).is_empty(), "Reject geometry above the raw preview envelope")
    var updates := {"active": true, "parts": {
        "Arm": {"offset": [.4, 0., 0.], "rotation": [0., .8, 0.]},
        "Wheel": {"color": "#f05b2a"}},
        "preview": {"key": "fixture-job", "offset": [0., .12, 0.], "size": [.54, .42, .54], "progress": .42}}
    service.payload = {"models": {"sculpture": updates}}
    check(await _until(func(): return arm.position.x > rest.x + .35 and service.downloads > 0),
        "Apply the status pose and start loading the geometry")
    check(not is_instance_valid(live._preview), "Discard a response whose job key differs from the snapshot")
    var paint := wheel.get_active_material(0) as BaseMaterial3D
    check(paint and paint.albedo_color.is_equal_approx(Color("#f05b2a")), "Tint just the approved mesh instance")
    service.response_key = "fixture-job"
    check(await _until(func(): return is_instance_valid(live._preview)), "Render geometry returned for the current job")
    if is_instance_valid(live._preview):
        var cutoff: float = live._materials[0].get_shader_parameter("cutoff")
        var downloaded := service.downloads
        updates.active = false
        updates.preview.progress = .82
        updates.preview.offset[0] = .1
        updates.parts.Wheel.visible = false
        var growing := func() -> bool:
            return not live._materials.is_empty() and live._materials[0].get_shader_parameter("cutoff") > cutoff
        check(await _until(growing), "Move the same cached geometry and grow its clipped portion")
        check(service.downloads == downloaded and not wheel.visible, "Pause without extra downloads and apply declared visibility")
        updates.parts.Wheel.visible = true
        if DisplayServer.get_name() != "headless":
            await create_timer(2.2).timeout
            await capture("live-model-progress")
    bridge.running = false
    game.plugins._poll_local(ID, game.plugins._records[ID].manifest.local_service)
    check(arm.position.is_equal_approx(rest) and wheel.visible and not is_instance_valid(live._preview),
        "Losing the owned service restores the authored model and removes the preview")
    check(game.plugins.set_enabled(ID, false).is_empty() and db.objects.has(placed.id),
        "Revoking the plugin preserves the saved object")
    root.remove_child(service)
    service.queue_free()
    await done()


func _until(condition: Callable) -> bool:
    var expires := Time.get_ticks_msec() + 12_000
    while not condition.call() and Time.get_ticks_msec() < expires:
        await create_timer(.02).timeout
    return condition.call()


func _zip(path: String, manifest: Dictionary, bytes: PackedByteArray) -> void:
    var archive := ZIPPacker.new()
    if archive.open(path) != OK: return
    var files := {"plugin.json": JSON.stringify(manifest).to_utf8_buffer(), "sculpture.glb": bytes,
        "guest.wasm": FileAccess.get_file_as_bytes("res://qa/fixtures/plugin_qa.wasm")}
    for key: String in files:
        archive.start_file(key)
        archive.write_file(files[key])
        archive.close_file()
    archive.close()


func _glb(nodes: Array) -> PackedByteArray:
    var box := BoxMesh.new()
    var positions := box.get_faces().to_byte_array()
    var description := {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": range(nodes.size())}],
        "nodes": nodes, "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "material": 0}]}],
        "materials": [{"pbrMetallicRoughness": {"baseColorFactor": [.45, .64, .86, 1.], "roughnessFactor": .8}}],
        "buffers": [{"byteLength": positions.size()}],
        "bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": positions.size(), "target": 34962}],
        "accessors": [{"bufferView": 0, "componentType": 5126, "count": positions.size() / 12, "type": "VEC3",
            "min": [-.5, -.5, -.5], "max": [.5, .5, .5]}]}
    var json := JSON.stringify(description).to_utf8_buffer()
    while json.size() % 4: json.append(32)
    var bytes := PackedByteArray()
    bytes.resize(20)
    bytes.encode_u32(0, 0x46546c67)
    bytes.encode_u32(4, 2)
    bytes.encode_u32(8, 28 + json.size() + positions.size())
    bytes.encode_u32(12, json.size())
    bytes.encode_u32(16, 0x4e4f534a)
    bytes.append_array(json)
    var binary := bytes.size()
    bytes.resize(binary + 8)
    bytes.encode_u32(binary, positions.size())
    bytes.encode_u32(binary + 4, 0x004e4942)
    bytes.append_array(positions)
    return bytes
