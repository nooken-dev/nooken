extends SceneTree
## No profile or services. Run headless for geometry, material and mount checks.
## Use the native renderer with -- gallery for the actual in-room captures.
## Add movie to use a scratch profile, the bundled tour and silent Rust decoder.

const Cinema := preload("res://features/cinema/kit.gd")
const Props := preload("res://world/props.gd")
const StudioLight := preload("res://world/light.gd")
const Actor := preload("res://world/people/actor.gd")
const SIZE := Vector3(1.740, 1.100, .096)
const CENTER := Vector3(0., .574, .040)
const PANEL := Vector2(1.568, .882)

var target := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var gallery := false
var checks := 0
var errors := 0
var studio: Node3D
var camera: Camera3D
var lamp: StudioLight
var room: Node3D
var scenes: Array[Image] = []


func _initialize() -> void:
    inspect.call_deferred()


func verify(valid: bool, note: String) -> void:
    checks += 1
    if not valid:
        errors += 1
        push_error(note)


func fit(mesh: Mesh) -> void:
    var bounds := mesh.get_aabb()
    print("Cinema bounds ", bounds)
    verify(bounds.position.is_equal_approx(Vector3(-.87, 0., -.048)), "Origin centered in depth, lower rail at y = 0")
    verify(bounds.size.is_equal_approx(SIZE), "Catalog dimensions")
    for side in [-1., 1.]:
        var mount := Transform3D(Basis(Vector3.UP, PI if side < 0. else 0.), Vector3(0., 1.08, side * .131))
        var box := mount * bounds
        var rear := box.position.z if side > 0. else -box.end.z
        verify(is_equal_approx(rear, .083), "Bracket clears .08 m wall face")
        verify(box.position.x >= -.871 and box.end.x <= .871, "Side insets of a 2 m panel")
        verify(box.position.y >= 0. and box.end.y < 2.64, "Clear of baseboard and wall cap")
    var faces := mesh.get_faces()
    print("Full resolution ", faces.size()/3, " triangles plus 2 for the display")
    verify(faces.size()/3 <= 6400, "Triangle budget")
    var tree := TriangleMesh.new()
    tree.create_from_faces(faces)
    # Include corners and the visible outermost millimetre of the picture.
    for angle in [0., -1., 1.]:
        var covered := 0
        for y in 10:
            for x in 17:
                var pixel := Vector2(x/16., y/9.) - Vector2(.5, .5)
                var offset := pixel * (PANEL - Vector2(.002, .002))
                var to := CENTER + Vector3(offset.x, offset.y, .0)
                var eye := CENTER + Vector3(1.665 * angle, .99 * absf(angle), 2.165)
                if tree.intersect_segment(eye, to):
                    covered += 1
        verify(covered == 0, "No moulding occludes the picture, angle %s, %d/170 samples covered" % [angle, covered])


func fittings() -> void:
    var seen := {}
    var start := Time.get_ticks_usec()
    var bytes := 0
    var wide := ImageTexture.create_from_image(Image.create_empty(80, 45, false, Image.FORMAT_RGB8))
    var square := ImageTexture.create_from_image(Image.create_empty(36, 36, false, Image.FORMAT_RGB8))
    for style in 6:
        var unit := Cinema.make(style)
        var neighbor := Cinema.make(style - 6)
        var frame := unit.get_node("Carving") as MeshInstance3D
        var panel := unit.get_node("Screen") as MeshInstance3D
        var idle := panel.mesh.material as ShaderMaterial
        if style == 0:
            fit(frame.mesh)
        verify(not unit.is_inside_tree() and unit.get_child_count() == 2, "Two parts, no scene dependency")
        verify(frame.mesh.get_surface_count() == 1 and frame.mesh == neighbor.get_node("Carving").mesh, "Shared single-surface carving")
        verify(frame.material_override == neighbor.get_node("Carving").material_override, "Shared finish")
        verify(panel.mesh == neighbor.get_node("Screen").mesh and panel.mesh is QuadMesh, "Shared print quad")
        verify(panel.position == CENTER and panel.mesh.size == PANEL, "16:9 panel sits in front of the gasket")
        verify(not panel.material_override and idle and idle.shader == Cinema.PAPER, "Idle print")
        var art := idle.get_shader_parameter("artwork") as Texture2D
        verify(art.get_size() == Vector2(640, 360), "Art dimensions")
        verify(not seen.has(art), "Unique print")
        seen[art] = true
        Props.screen(unit, wide, true)
        var live := panel.material_override as ShaderMaterial
        verify(live and live.shader == Props.SURFACE, "Uses the stock video shader")
        verify(live.get_shader_parameter("artwork") == wide and live.get_shader_parameter("display"), "Real texture and display mode")
        verify(is_equal_approx(live.get_shader_parameter("ratio"), 1.), "Exact widescreen aspect ratio")
        verify(not neighbor.get_node("Screen").material_override, "Playback is isolated to one unit")
        Props.screen(unit, square, true)
        verify(is_equal_approx(live.get_shader_parameter("ratio"), 16./9.), "Square photos retain aspect ratio")
        Props.screen(unit, null)
        verify(not panel.material_override and panel.mesh.material == idle, "Restores print")
        Props.alpha(unit, .55)
        verify(is_equal_approx(panel.transparency, .55) and is_equal_approx(frame.transparency, .55), "Builder ghost")
        if DisplayServer.get_name() != "headless":
            var image := art.get_image()
            verify(image.has_mipmaps(), "Mipmaps for gameplay distances")
            bytes += image.get_data_size()
            image.clear_mipmaps()
            image.convert(Image.FORMAT_RGB8)
            scenes.append(image)
        neighbor.free()
        unit.free()
    print("Cold fittings and tests ", Time.get_ticks_usec()-start, " us. Decoded prints ", bytes, " bytes")
    verify(bytes < 8000000, "Decoded art budget")
    start = Time.get_ticks_usec()
    for i in 240:
        Cinema.make(i).free()
    print("240 warm creations ", Time.get_ticks_usec()-start, " us")


func inspect() -> void:
    gallery = "gallery" in OS.get_cmdline_user_args()
    if not target.ends_with("/target/cinema"):
        target = target.path_join("target/cinema")
    if gallery:
        DirAccess.make_dir_recursive_absolute(target)
    fittings()
    if DisplayServer.get_name() != "headless":
        await render()
    print("Wall cinema ", checks-errors, "/", checks)
    quit(1 if errors else 0)



func aim(at: Vector3, distance: float, pitch: float, yaw: float) -> void:
    var arm := Vector3.BACK.rotated(Vector3.RIGHT, -deg_to_rad(pitch)).rotated(Vector3.UP, deg_to_rad(yaw))
    camera.position = at + distance * arm
    camera.look_at(at)
    lamp.focus(distance, false)


func capture(label := "") -> Image:
    for i in 6:
        await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    if gallery and label:
        var path := target.path_join(label + ".png")
        verify(image.save_png(path) == OK, "Write " + path)
        print("Shot ", path)
    return image


func prop(kind: String, at: Vector3, style := 0, yaw := 0., shadow := Vector2.ZERO) -> Node3D:
    var item := Props.make(kind, style)
    room.add_child(item)
    item.position = at
    item.rotation_degrees.y = yaw
    if shadow.x:
        Props.shade(item, shadow.x, shadow.y)
    return item


func panel(at: Vector3, style: int) -> Node3D:
    var unit := Cinema.make(style)
    room.add_child(unit)
    unit.position = at
    return unit


func swatches() -> void:
    var backdrop := MeshInstance3D.new()
    var face := BoxMesh.new()
    face.size = Vector3(10., 5., .16)
    var plaster := StandardMaterial3D.new()
    plaster.albedo_color = Color("eadcbd")
    plaster.roughness = .94
    face.material = plaster
    backdrop.mesh = face
    room.add_child(backdrop)
    backdrop.position = Vector3(0., 1.32, -.97)
    for i in 6:
        panel(Vector3((i%3-1)*1.922, 1.42 if i < 3 else .12, -.839), i)
    aim(Vector3(0., 1.32, -.839), 4.962, .0, .0)
    await capture("finishes")
    room.free()


func furnish() -> Node3D:
    var board := BoxMesh.new()
    board.size = Vector3(2.067, .066, .357)
    var grain := StandardMaterial3D.new()
    grain.albedo_color = Color("d69b59")
    grain.roughness = .715
    board.material = grain
    for row in range(-4, 18):
        for col in range(-5, 6):
            var plank := MeshInstance3D.new()
            plank.mesh = board
            plank.position = Vector3(col*2.073 + row%2*.654, -.033, row*.362)
            room.add_child(plank)
    for i in range(-5, 6):
        prop("wall", Vector3(i*2., .0, -.97), 3)
        prop("wall", Vector3(i*2., 2.64, -.97), 3)
    var cinema := panel(Vector3(0., 1.091, -.839), 0)
    prop("tea_table", Vector3(0., 0., -.264), 0, 0., Vector2(1.72,.98))
    prop("radio", Vector3(-.391, .49, -.29), 2)
    prop("tape", Vector3(.39, .49, -.34), 0, -8.)
    prop("tape", Vector3(.416, .49, -.066), 3, -11.)
    prop("floor_plant", Vector3(-1.731, 0., -.157), 1, 14., Vector2(.86,.81))
    prop("cabinet", Vector3(1.811, 0., -.422), 4, 0., Vector2(1.23,.76))
    prop("wall_clock", Vector3(1.631, 1.661, -.81), 4)
    prop("hanging_vines", Vector3(3.275, 1.02, -.807), 3)
    prop("wall_shelf", Vector3(-3.034, 1.788, -.812), 1)
    prop("wall_light", Vector3(-1.446, 1.781, -.809), 0)
    prop("book_divider", Vector3(-3.51, 0., -.601), 0, 0., Vector2(1.94,.50))
    prop("rug", Vector3(.037, 0., 1.287), 3)
    prop("sofa", Vector3(.02, 0., 2.774), 0, 180., Vector2(2.14,.96))
    prop("basket", Vector3(1.933, 0., 2.44), 1, 12., Vector2(.88,.80))
    return cinema


func difference(a: Image, b: Image) -> float:
    var total := .0
    for y in range(-100, 100, 4):
        for x in range(-192, 192, 4):
            var at := a.get_size()/2 + Vector2i(x, y)
            var c := a.get_pixelv(at) - b.get_pixelv(at)
            total += absf(c.r) + absf(c.g) + absf(c.b)
    return total / (96 * 50 * 3)


func render() -> void:
    studio = Node3D.new()
    root.add_child(studio)
    camera = Camera3D.new()
    studio.add_child(camera)
    camera.current = true
    camera.near = .06
    camera.fov = 39.8
    lamp = StudioLight.new()
    studio.add_child(lamp)
    lamp.setup(camera)
    lamp.set_quality(2)
    lamp.apply(.0, true)
    if gallery:
        room = Node3D.new()
        studio.add_child(room)
        await swatches()
    room = Node3D.new()
    studio.add_child(room)
    var unit := furnish()
    if gallery:
        var actor := Actor.new()
        studio.add_child(actor)
        actor.setup("player", 0)
        actor.position = Vector3(-.823, .021, 1.589)
        actor.rotation.y = 2.75
        Props.shade(actor, 1.04, .85, .023)
        for i in 10:
            actor.pose(0., "", 1./60.)
        aim(Vector3(.04, 1.094, .605), 6.195, 28., -4.6)
        await capture("gameplay")
        actor.free()
        aim(Vector3(-.017, 1.306, -.463), 3.693, 10., 8.)
        await capture("living")
    aim(unit.position + CENTER, 1.886, 7., -18.)
    var idle := await capture("framed")
    var film := ImageTexture.create_from_image(scenes[1])
    Props.screen(unit, film, true)
    var frame := await capture("playing")
    verify(difference(idle, frame) > .072, "Live image replaces the print")
    film.update(scenes[2])
    var next := await capture("updated")
    verify(difference(frame, next) > .072, "Texture update visible without rebinding")
    Props.screen(unit, null)
    var restored := await capture()
    var residual := difference(idle, restored)
    print("Mean absolute idle residual ", residual)
    verify(residual < .005, "Identical print restored in world")
    if "movie" in OS.get_cmdline_user_args():
        await movie(unit)
    if gallery:
        aim(Vector3(.118, 1.484, -.62), 2.728, 11., -24.)
        lamp.apply(1., true)
        await capture("evening")
    studio.free()


func tape(bridge: Object, path: String) -> String:
    var receipt := path.path_join("tour.txt")
    if FileAccess.file_exists(receipt):
        var asset := FileAccess.get_file_as_string(receipt)
        var check: Dictionary = JSON.parse_string(bridge.media("check", asset))
        if check.get("available", false):
            return asset
    var sample := path.path_join("Tour.mp4")
    var packed := ProjectSettings.globalize_path("res://assets/art/samples/Tour.bin")
    if DirAccess.copy_absolute(packed, sample) != OK:
        return ""
    var task: Dictionary = JSON.parse_string(bridge.start("import", JSON.stringify({"path": sample})))
    if not task.has("id"):
        return ""
    var deadline := Time.get_ticks_msec() + 6200
    while Time.get_ticks_msec() < deadline:
        var events: Array = JSON.parse_string(bridge.poll())
        for event in events:
            if event.id == task.id and event.phase != "progress":
                var asset: String = event.data.get("asset", "")
                if asset:
                    var handle := FileAccess.open(receipt, FileAccess.WRITE)
                    handle.store_string(asset)
                    handle.close()
                return asset
        await process_frame
    return ""


func movie(unit: Node3D) -> void:
    # Like playback.gd, rebind on a decoder size change and otherwise update
    # the same ImageTexture. The stand-alone scene opens no other windows.
    if not ProjectSettings.globalize_path("res://").simplify_path().trim_suffix("/").ends_with("/target/cinema/island"):
        verify(false, "Use the isolated project under target/cinema/island for the movie test")
        return
    var bridge: Object = ClassDB.instantiate("IslandBridge")
    var path := target.path_join("proof")
    DirAccess.make_dir_recursive_absolute(path)
    var ready: Dictionary = JSON.parse_string(bridge.configure(path.path_join("bridge")))
    if not ready.get("ready", false):
        verify(false, "Isolated profile for the media decoder")
        return
    var asset := await tape(bridge, path)
    if not asset:
        verify(false, "Import the bundled H.264 tour into the local scratch profile")
        return
    var request := {"asset": asset, "silent": true, "volume": 0., "quality": "low", "resume": 1.6}
    var status: Dictionary = JSON.parse_string(bridge.media("open", JSON.stringify(request)))
    var texture: ImageTexture
    var resolutions := {}
    var frames := 0
    var first: Image
    var deadline := Time.get_ticks_msec() + 6400
    aim(Vector3(.063, 1.448, -.542), 3.016, 12., -8.)
    while not status.has("error") and Time.get_ticks_msec() < deadline and frames < 32:
        await process_frame
        status = JSON.parse_string(bridge.media("status", ""))
        var data: PackedByteArray = bridge.frame()
        if not data:
            continue
        var w := 640 if data.size() == 640*360*4 else 1920 if data.size() == 1920*1080*4 else 1280
        var pixels := Image.create_from_data(w, w*9/16, false, Image.FORMAT_RGBA8, data)
        if not texture or texture.get_width() != w:
            texture = ImageTexture.create_from_image(pixels)
            Props.screen(unit, texture, true)
            resolutions[w] = true
        else:
            texture.update(pixels)
        frames += 1
        if frames == 4:
            first = await capture()
            bridge.media("quality", "high")
    print("Decoded ", frames, " H.264 frames at ", resolutions.keys(), " state ", status.get("state", ""))
    verify(status.get("state") == "ready" and frames >= 24, "Moving silent movie on the gallery display")
    verify(resolutions.has(640) and resolutions.has(1920), "After switching to 1080p, the cinema still plays")
    if first:
        var last := await capture("tour")
        verify(difference(first, last) > .001, "Actual decoder frames visible on the display")
    bridge.media("shutdown", "")
    Props.screen(unit, null)
    verify(not unit.get_node("Screen").material_override, "Movie ejection returns to the framed print")
