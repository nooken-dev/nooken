extends SceneTree
## Run with --script res://qa/model_test.gd in a private copy of the island.
## Fixtures are generated here and brought in through the real bridge.
const App = preload("res://runtime/island.gd")
var OUT := ProjectSettings.globalize_path("res://../target/models").simplify_path()+"/"
const LAYERS = [
    [23, 0, 0], [25, 0.25, 0], [26, 1, 0], [26.4, 2, 0], [26, 3, 0],
    [24, 5, 0], [24, 6, 0.2], [27, 9, 0.9], [32, 15, 1.8], [36, 22, 2.5],
    [38.3, 29, 2.9], [39.1, 36, 3.0], [38.2, 43, 3.1], [36, 50, 3.0],
    [32, 57, 2.7], [25, 65, 2.0], [21, 71, 1.4], [19.8, 75, 0.6],
    [19.6, 77, 0.2], [19.7, 79, 0], [20, 80, 0], [22.5, 81, 0],
    [23, 81.8, 0], [23, 82.6, 0], [22.7, 83.2, 0], [21, 84, 0],
    [18, 84, 0], [17, 83.5, 0], [16.5, 82.6, 0], [16.5, 76, 0],
    [17, 69, 0], [27, 57, 0], [33, 44, 0], [34, 37, 0],
    [33, 29, 0], [28, 18, 0], [20, 10, 0], [16, 8, 0],
]

var game
var studio
var path := OUT.path_join("case-%s-%s" % [Time.get_ticks_usec(), randi()])
var checked := 0
var bad := 0

func _initialize() -> void:
    call_deferred("run")

func check(condition: bool, message: String) -> void:
    checked += 1
    if condition:
        print("PASS ", message)
    else:
        bad += 1
        printerr("FAIL ", message)

func run() -> void:
    DirAccess.make_dir_recursive_absolute(path)
    game = App.new()
    game.qa_path = path
    root.add_child(game)
    await game.started
    for i in 150:
        if not game.service.first_install:
            break
        await create_timer(0.04).timeout
    await create_timer(0.63).timeout
    for item: Dictionary in game.db.inside("bag"):
        game.db.transfer(item.id,game.db.UNNUMBERED_POCKETS)
    check(game.db.change(game.db.pocket_resize(10)).is_empty(),"Reserve Pockets for imported models and photos")
    studio = game.plugins.plugin("puffin.snapmaker").studio
    await scenarios()
    print("MODEL STUDIO QA: ", checked, " checks, ", bad, " failures")
    game.quittable = true
    await game.shutdown()
    quit(1 if bad else 0)

func vase(segments := 96) -> PackedByteArray:
    var text := PackedStringArray(["# Spiral ceramic", "mtllib ignored.mtl", "o Seashell", "v 0 0 0", "v 0 0 8"])
    for ring in LAYERS:
        for i in segments:
            var phi := TAU * i / segments
            var radius: float = ring[0] + ring[2] * cos(phi * 12.0 + ring[1] * 0.11)
            text.append("v %.6f %.6f %.6f" % [radius * cos(phi), radius * sin(phi), ring[1]])
    for i in segments:
        var a := 3 + i
        var b := 3 + (i + 1) % segments
        text.append("f 1 %d %d" % [b, a])
        for ring in LAYERS.size() - 1:
            text.append("f %d %d %d %d" % [a, b, b + segments, a + segments])
            a += segments
            b += segments
        text.append("f 2 %d %d" % [a, b])
    return "\n".join(text).to_utf8_buffer()

func deliver(filename: String, data: PackedByteArray) -> String:
    var file := FileAccess.open(path.path_join(filename), FileAccess.WRITE)
    file.store_buffer(data)
    file.close()
    game.service.queue_import(PackedStringArray([path.path_join(filename)]))
    for i in 200:
        for item in game.db.inside("bag"):
            if item.get("filename", "") == filename:
                check(item.kind == "model", "A real model prop for " + filename)
                return item.id
        await create_timer(0.035).timeout
    check(false, "Timed out importing " + filename)
    return ""

func loaded(id: String) -> bool:
    for i in 360:
        if studio.requested == game.db.objects[id].asset and studio.reading == "":
            break
        await create_timer(0.05).timeout
    var okay: bool = game.mode == "model" and is_instance_valid(studio.preview) and studio.reading == "" and is_instance_valid(studio.preview.lens)
    check(okay, "Native job and 3D preview for " + game.db.title(id))
    if not okay:
        await capture("error")
    return okay

func settle() -> void:
    await create_timer(0.29).timeout
    await RenderingServer.frame_post_draw

func capture(tag: String) -> void:
    await settle()
    var frame := root.get_texture().get_image()
    frame.save_png(OUT + tag + ".png")
    var overflow := []
    bounds(game.ui.overlay, root.get_visible_rect(), overflow)
    check(overflow.is_empty(), "Controls fit · " + tag)
    if overflow:
        print(overflow.slice(0, 5))

func bounds(control: Control, area: Rect2, overflow: Array) -> void:
    if not control.is_visible_in_tree():
        return
    if not area.grow(1.0).encloses(control.get_global_rect()):
        overflow.append([control.get_class(), control.get_global_rect()])
    for child in control.get_children():
        if child is Control:
            bounds(child, area, overflow)

func button(key: String) -> Button:
    for btn in game.ui.overlay.find_children("*", "Button", true, false):
        if btn.is_visible_in_tree() and (btn.text == key or btn.tooltip_text == key):
            return btn
    return null

func click(key: String) -> void:
    await settle()
    var node := button(key)
    check(node != null, "Find " + key)
    if node:
        var target := node.get_global_rect().get_center()
        motion(target)
        await process_frame
        press(target, MOUSE_BUTTON_LEFT, true)
        await process_frame
        press(target, MOUSE_BUTTON_LEFT, false)
        await process_frame

func press(p: Vector2, which: MouseButton, down: bool) -> void:
    var e := InputEventMouseButton.new()
    e.button_index = which
    e.pressed = down
    e.position = p
    e.global_position = p
    root.push_input(e, true)

func motion(p: Vector2, delta := Vector2.ZERO, mask := 0) -> void:
    var e := InputEventMouseMotion.new()
    e.position = p
    e.global_position = p
    e.relative = delta
    e.button_mask = mask
    root.push_input(e, true)

func drag(which: MouseButton, delta: Vector2) -> void:
    var start: Vector2 = studio.preview.get_global_rect().get_center()
    motion(start)
    await process_frame
    press(start, which, true)
    await process_frame
    motion(start + delta, delta, MOUSE_BUTTON_MASK_LEFT if which == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT)
    await process_frame
    press(start + delta, which, false)
    await process_frame

func pick(at: Vector2) -> void:
    motion(at)
    await process_frame
    press(at, MOUSE_BUTTON_LEFT, true)
    await process_frame
    press(at, MOUSE_BUTTON_LEFT, false)
    await process_frame

func binary_plate() -> PackedByteArray:
    # Two upward facing triangles. Header begins like ASCII.
    var data := "solid Paper".to_ascii_buffer()
    data.resize(184)
    data.encode_u32(80, 2)
    var points := [Vector3.ZERO, Vector3(20, 0, 0), Vector3(20, 10, 0), Vector3(0, 10, 0)]
    for i in 2:
        var face := [0, 1, 2] if i == 0 else [0, 2, 3]
        var record := 84 + i * 50
        data.encode_float(record + 8, 1.0)
        for j in 3:
            for axis in 3:
                data.encode_float(record + 12 + j * 12 + axis * 4, points[face[j]][axis])
    return data

func tetrahedron() -> PackedByteArray:
    var xml := """<?xml version="1.0" encoding="UTF-8"?>
<model unit="centimeter" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02">
  <resources><object id="1" type="model"><mesh>
    <vertices><vertex x="0" y="0" z="0"/><vertex x="1" y="0" z="0"/>
      <vertex x="0" y="2" z="0"/><vertex x="0" y="0" z="3"/></vertices>
    <triangles><triangle v1="0" v2="2" v3="1"/><triangle v1="0" v2="1" v3="3"/>
      <triangle v1="1" v2="2" v3="3"/><triangle v1="2" v2="0" v3="3"/></triangles>
  </mesh></object></resources>
  <build><item objectid="1" transform="1 0 0 0 1 0 0 0 1 77 89 14"/></build>
</model>"""
    var zip_file := path.path_join("fixture.zip")
    var archive := ZIPPacker.new()
    archive.open(zip_file)
    archive.start_file("3D/3dmodel.model")
    archive.write_file(xml.to_utf8_buffer())
    archive.close_file()
    archive.close()
    return FileAccess.get_file_as_bytes(zip_file)

func inspect_photo() -> bool:
    for item in game.db.inside("bag"):
        if item.name.begins_with("Model Studio ") and item.kind == "photo":
            var image := Image.load_from_file(game.db.image_path(item, false))
            if not image or image.get_width() < 1400:
                return false
            var pixel := image.get_pixel(image.get_width() / 2, image.get_height() / 2)
            return pixel.r > pixel.g * 1.2 and pixel.r > pixel.b * 1.2
    return false

func rendered() -> bool:
    var img: Image = studio.preview.viewport.get_texture().get_image()
    if img == null or img.is_empty():
        return false
    var center := img.get_pixel(img.get_width() / 2, img.get_height() / 2)
    var outside := img.get_pixel(4, 4)
    var contrast := Vector3(center.r - outside.r, center.g - outside.g, center.b - outside.b)
    return center.g > center.r * 1.3 and contrast.length() > 0.16

func compact_studio() -> void:
    var size := root.size
    var canvas := root.content_scale_size
    var minimum := root.min_size
    root.min_size = Vector2i.ONE
    root.content_scale_size = Vector2i(1000, 654)
    root.size = Vector2i(1000, 654)
    await settle()
    var viewport := root.get_visible_rect()
    check(viewport.encloses(game.ui._window_panel.get_global_rect()), "Compact window retains its heading and close action")
    check(viewport.encloses(studio.preview.get_global_rect()), "The full turntable fits in the compact window")
    check(viewport.encloses(studio.controls.stand.get_global_rect()), "Turntable tools wrap inside the compact window")
    root.content_scale_size = canvas
    root.size = size
    root.min_size = minimum
    await settle()

func scenarios() -> void:
    var data := vase()
    var id := await deliver("Seashell vase.obj", data)
    if not id:
        return
    game.use(id)
    if not await loaded(id):
        return
    await capture("vase")
    check(rendered(), "The shaded mesh is visible in its private viewport")
    check(not FileAccess.file_exists(studio.report.geometry), "Temporary geometry stream is consumed")
    check(studio.report.closed and studio.report.triangles == 2 * 96 * LAYERS.size(),
        "Spiral surface has paired edges and real triangle count")
    check(absf(studio.report.dimensions[2] - 84.0) < 0.0001 and studio.report.volume > 0,
        "Real measurements and signed volume")
    await compact_studio()
    await click("Measure")
    var middle: Vector2 = studio.preview.get_global_rect().get_center()
    await pick(middle + Vector2(-102, 20))
    await pick(middle + Vector2(104, 0))
    check(studio.preview.marks.size() == 2 and studio.distance_label.text.ends_with(" mm"), "Two point distance")
    await capture("ruler")
    var previous: String = studio.distance_label.text
    await click("cm")
    check(studio.distance_label.text != previous and studio.measures[2].text.begins_with("840"),
        "Unit assumption updates point and size measurements")
    await click("mm")
    check(studio.distance_label.text == previous, "Return to millimeters")
    var original_points: PackedVector3Array = studio.preview.marks.duplicate()
    await drag(MOUSE_BUTTON_LEFT, Vector2(120, -62))
    check(absf(studio.preview.yaw + 0.56) > 0.2 and studio.preview.marks == original_points and studio.distance_label.text == previous,
        "Dragging orbits without altering picked points")
    check(not studio.preview.podium.visible, "Underside is exposed when the orbital camera goes below the base")
    await click("Done")
    await click("Reset")
    await drag(MOUSE_BUTTON_RIGHT, Vector2(109, 32))
    check(studio.preview.offset_view.length() > 0.05, "Pan with a right drag")
    motion(middle)
    await process_frame
    press(middle, MOUSE_BUTTON_WHEEL_UP, true)
    press(middle, MOUSE_BUTTON_WHEEL_UP, false)
    await process_frame
    check(studio.preview.zoom > 1, "Scroll wheel magnifies the preview")
    await click("Zoom in")
    check(studio.preview.zoom > 1.3, "Zoom in control")
    await click("Zoom out")
    await click("Front")
    check(studio.preview.pitch == 0 and studio.preview.yaw == 0 and studio.preview.zoom == 1 and
        studio.preview.offset_view.is_zero_approx(), "Orthographic front and reframe")
    await click("Side")
    check(is_equal_approx(studio.preview.yaw, -PI * 0.5), "Orthographic side")
    await click("Stand")
    check(not studio.preview.podium.visible, "Hide the display stand")
    await click("Stand")
    await click("Smooth")
    check(not studio.preview.rounded, "True face shading")
    await click("Smooth")
    await click("Reset")
    await click("Papaya")
    await click("Spin")
    var before: float = studio.preview.yaw
    await create_timer(0.35).timeout
    check(studio.preview.auto_spin and absf(studio.preview.yaw - before) > 0.05, "Rotating turntable")
    await click("Pause")
    await click("Edges")
    await capture("edges")
    check(studio.preview.edges and not studio.preview.auto_spin and studio.paint == 1, "Glaze and edge controls")
    await click("Top")
    await capture("top")
    await click("Y up")
    await click("Top")
    await capture("axis")
    check(studio.preview.y_up and is_equal_approx(studio.preview.pitch, PI * 0.5), "Y-up OBJ and top view")
    await click("Z up")
    await click("Edges")
    await click("Take photo")
    await capture("sunset")
    for i in 160:
        if game.db.inside("bag").any(func(o): return o.name.begins_with("Model Studio ") and o.kind == "photo"):
            break
        await create_timer(0.04).timeout
    check(game.db.inside("bag").any(func(o): return o.name.begins_with("Model Studio ") and o.kind == "photo"),
        "Photograph appears in Pockets")
    check(inspect_photo(), "Photograph is a full-sized image of the chosen glaze")
    await click("Set miniature")
    var key: String = game.db.objects[id].asset
    check(game.db.prefs("settings").get("model_looks", {}).get(key, {}).get("paint") == 1,
        "Miniature pose and glaze persist with the island")
    game.equip(id)
    await settle()
    var held: Node3D = game.stage.hands
    check(valid_miniature(held), "A bounded miniature of the real OBJ is in hand")
    await close_up(id, "tiny")
    if held.has_node("Sculpture"):
        var cached: ArrayMesh = held.get_node("Sculpture").mesh
        game.equip("")
        game.equip(id)
        check(game.stage.hands.get_node("Sculpture").mesh == cached, "Hand and world copies share one miniature")
        game.equip("")
    var stored: String = path.path_join("Objects").path_join(game.db.objects[id].asset).path_join("content/Seashell vase.obj")
    check(FileAccess.get_file_as_bytes(stored) == data and FileAccess.get_file_as_bytes(path.path_join("Seashell vase.obj")) == data,
        "Source and managed file are unchanged after all edits")
    game.close_all()
    await other_formats(id)

func valid_miniature(prop: Node3D) -> bool:
    if not prop.has_node("Sculpture") or not prop.has_node("PrintBed") or prop.get_node("Craft").visible:
        return false
    var sculpture := prop.get_node("Sculpture") as MeshInstance3D
    var bounds := sculpture.transform * sculpture.mesh.get_aabb()
    var limits := AABB(Vector3(-0.27, 0.064, -0.185), Vector3(0.54, 0.376, 0.37))
    var faces: int = (sculpture.mesh as ArrayMesh).surface_get_array_len(0) / 3
    return faces <= 1200 and faces > 0 and limits.encloses(bounds)

func close_up(id: String, tag: String) -> void:
    var view := SubViewport.new()
    view.size = Vector2i(768, 608)
    view.world_3d = World3D.new()
    view.msaa_3d = Viewport.MSAA_4X
    view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(view)
    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-43, -35, 0)
    light.light_energy = 1.35
    view.add_child(light)
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color("f5ead1")
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_energy = 0.53
    env.ambient_light_color = Color("fff6e0")
    view.world_3d.environment = env
    var lens := Camera3D.new()
    lens.projection = Camera3D.PROJECTION_ORTHOGONAL
    lens.size = 0.62
    view.add_child(lens)
    lens.position = Vector3(0.9, 1.4, 2.0)
    lens.look_at(Vector3(0, 0.19, 0))
    var prop: Node3D = game.stage.Props.make("model")
    game.stage.Props.update_model(game.db, prop, game.db.objects[id])
    view.add_child(prop)
    await settle()
    view.get_texture().get_image().save_png(OUT + tag + ".png")
    check(valid_miniature(prop), "Tabletop print stays inside its catalog footprint · " + tag)
    view.queue_free()

func other_formats(first: String) -> void:
    var model := await deliver("Marmalade.3mf", tetrahedron())
    var board := await deliver("Sketch.STL", binary_plate())
    var broken := await deliver("Broken.obj", "v NaN 3 4\nf 1 2 3".to_ascii_buffer())
    var step := await deliver("Design.step", "This fixture contains no mesh.".to_utf8_buffer())
    if not model or not board or not broken or not step:
        return
    game.equip(model)
    for i in 100:
        if game.stage.hands.has_node("Sculpture"):
            break
        await create_timer(0.05).timeout
    check(valid_miniature(game.stage.hands), "An uninspected 3MF builds a prop on demand")
    var cache: String = path.path_join("Preview/Models").path_join(game.db.objects[model].asset)
    check(FileAccess.file_exists(cache + ".mini") and not FileAccess.file_exists(cache + ".positions"),
        "Prop-only requests do not create a full preview")
    game.equip("")
    game.open("item", {"id": model})
    await click("Inspect model")
    if not await loaded(model):
        return
    await capture("assembly")
    check(studio.report.format == "3MF" and studio.units.is_empty(), "3MF uses the specified physical units")
    check(is_equal_approx(studio.report.volume, 1000.0) and studio.report.triangles == 4 and studio.report.closed,
        "Volume of a translated 3MF tetrahedron")
    await click("Back")
    check(game.mode == "item", "Back returns to the same inventory prop")
    game.close_all()
    game.use(board)
    if not await loaded(board):
        return
    await click("Top")
    await settle()
    check(studio.report.format == "STL" and studio.report.volume == null and not studio.report.closed and
        is_equal_approx(studio.report.area, 200.0), "Real binary STL lengths, area and open boundary")
    check(studio.measures[4].text == "Unavailable", "An open STL has no volume")
    await click("Measure")
    var at: Vector2 = studio.preview.get_global_rect().position
    # Just inside two corners of the upper face, about one pixel from a snap.
    var start: Vector2 = studio.preview._screen(Vector3(-1, 0, -0.5))
    var end: Vector2 = studio.preview._screen(Vector3(1, 0, -0.5))
    await pick(at + start + Vector2(2, 2))
    await pick(at + end + Vector2(-2, 2))
    check(studio.preview.marks.size() == 2 and studio.distance_label.text.begins_with("20.0 "),
        "Corners snap to a known 20 mm edge")
    await capture("plate")
    await click("in")
    check(studio.distance_label.text.begins_with("508.0 "), "STL inches apply a 25.4 conversion")
    game.close_all()
    game.use(board)
    if not await loaded(board):
        return
    check(studio.source_unit == 2, "Reopened source units follow this asset")
    game.close_all()
    game.use(broken)
    await settle()
    check(game.mode == "model" and not is_instance_valid(studio.preview) and button("Go back") != null,
        "Invalid coordinates produce a recoverable error")
    await capture("damaged")
    await click("Go back")
    game.use(step)
    await settle()
    check(game.mode == "item" and button("Inspect model") == null,
        "Unrecognized CAD formats remain ordinary managed files")
    game.close_all()
    game.use(first)
    game.close_all()
    game.use(model)
    if not await loaded(model):
        return
    check(studio.report.format == "3MF" and studio.requested == game.db.objects[model].asset,
        "A late callback cannot replace a newer model")
    game.close_all()
    game.use(first)
    game.close_all()
    await settle()
    check(game.mode == "" and not is_instance_valid(studio.preview), "Closing during native parsing leaves no overlay")
    if "--stress-model" in OS.get_cmdline_user_args():
        await stress()

func stress() -> void:
    var large := await deliver("High resolution.obj", vase(6500))
    if large.is_empty():
        return
    var started := Time.get_ticks_msec()
    var frames := Engine.get_process_frames()
    game.use(large)
    if not await loaded(large):
        return
    var elapsed := Time.get_ticks_msec() - started
    var rendered_frames := Engine.get_process_frames() - frames
    check(studio.report.triangles == 494000 and rendered_frames > 8,
        "Island keeps drawing while the half-million triangle fixture loads")
    print("LARGE MESH: ", elapsed, " ms, ", rendered_frames, " game frames")
    await capture("dense")
    await close_up(large, "dense-mini")
    game.close_all()
