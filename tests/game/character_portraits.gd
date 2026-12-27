extends SceneTree
## Render static portraits offline from the live actor rigs. Use a disposable QA
## project with the QA fixtures staged, default game settings and a working 3D renderer.
## godot --path island --script res://qa/character_portraits.gd -- --out=/tmp/faces --robot=/path/to/harbor-robot.glb
## Add --only=fox,otter to select file stems. Plugin assets are only needed for
## their own portraits. Inspect the transparent WebPs before copying them back.

const Actor := preload("res://world/people/actor.gd")
const Props := preload("res://world/props.gd")
const Assets := preload("res://plugins/host/assets.gd")
const Visual := preload("res://world/people/playable_model.gd")
const HERMES := "res://qa/fixtures/messenger_art/hermes.gd"
# Per bust, store orthographic height, aim height and horizontal offset in metres.
const BUSTS := {
    "axolotl": [1.264, .851, -.051], "fox": [1.019, 1.052, -.015], "otter": [.946, 1.033, -.02],
    "owl": [.852, .947, -.014], "puffin": [.985, 1.019, -.01], "rabbit": [1.236, 1.135, -.071],
    "red_panda": [.935, .973, -.013],
    "bramble": [.923, 1.055, .01],
}
# Assignment and animation phase at 60 Hz for each Hermes status.
const POSES := {
    "hermes-idle": ["", 6], "hermes-attention": ["question", 170],
    "hermes-thinking": ["think", 52], "hermes-working": ["tool", 12],
    "hermes-speaking": ["reply", 158],
}
var output := ""
var robot := ""
var only := PackedStringArray()
var viewport: SubViewport
var view: Camera3D


func _initialize() -> void:
    _capture.call_deferred()


func _capture() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--out="): output = arg.trim_prefix("--out=")
        if arg.begins_with("--robot="): robot = arg.trim_prefix("--robot=")
        if arg.begins_with("--only="): only = arg.trim_prefix("--only=").split(",")
    if output.is_empty() or DisplayServer.get_name() == "headless":
        push_error("Pass --out=<directory> to a rendered Godot session.")
        quit(1)
        return
    var stems := BUSTS.keys() + POSES.keys() + ["kitt-portrait", "harbor-robot"]
    for name in only:
        if not stems.has(name):
            push_error("Unknown portrait %s" % name)
            quit(1)
            return
    if not only.is_empty(): stems = Array(only)
    if stems.has("harbor-robot") and (robot.is_empty() or not FileAccess.file_exists(robot)):
        push_error("Pass --robot=<path to harbor-robot.glb>")
        quit(1)
        return
    if stems.any(func(key): return POSES.has(key)) and not ResourceLoader.exists(HERMES):
        push_error("Stage the Hermes character at %s" % HERMES)
        quit(1)
        return
    if DirAccess.make_dir_recursive_absolute(output) != OK:
        push_error("Could not create %s" % output)
        quit(1)
        return
    _studio()
    for stem: String in stems:
        if not await _portrait(stem):
            quit(1)
            return
    quit()


func _studio() -> void:
    viewport = SubViewport.new()
    view = Camera3D.new()
    viewport.own_world_3d = true
    viewport.transparent_bg = true
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    viewport.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    root.add_child(viewport)
    viewport.add_child(view)
    view.projection = Camera3D.PROJECTION_ORTHOGONAL
    view.current = true
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color(0., 0., 0., 0.)
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("d4eaff")
    env.ambient_light_energy = .71
    env.tonemap_white = 5.
    env.adjustment_contrast = 1.08
    view.environment = env
    for source in [[Vector3(-44., -31., 0.), Color("fff0ce"), 1.28],
            [Vector3(-24., 147., 0.), Color("fff8e4"), .47]]:
        var sun := DirectionalLight3D.new()
        viewport.add_child(sun)
        sun.rotation_degrees = source[0]
        sun.light_color = source[1]
        sun.light_energy = source[2]


func _frame(stem: String) -> Vector2i:
    var bust := BUSTS.has(stem)
    var messenger := POSES.has(stem)
    var picker := not bust and not messenger
    var size := Vector2i(140, 140) if bust else Vector2i(260, 308) if messenger else Vector2i(728, 820)
    viewport.size = size * (8 if bust else 4)
    view.environment.tonemap_mode = Environment.TONE_MAPPER_ACES if picker else Environment.TONE_MAPPER_LINEAR
    view.environment.tonemap_exposure = .827 if picker else .77
    view.environment.adjustment_enabled = messenger
    view.environment.ambient_light_energy = .82 if messenger else .71
    var aim := Vector3(0., .873, 0.)
    view.size = 2.09
    if bust:
        view.size = BUSTS[stem][0]
        aim.y = BUSTS[stem][1]
        aim.x = BUSTS[stem][2]
    if messenger:
        view.size = 1.694
        aim.y = .742
    view.position = aim + Vector3(0., 1.067 if picker else 1.156 if bust else .66, 5.6)
    view.look_at(aim)
    return size


func _portrait(stem: String) -> bool:
    var size := _frame(stem)
    var bust := BUSTS.has(stem)
    var messenger := POSES.has(stem)
    var actor: Actor = load(HERMES).new() if messenger else Actor.new()
    viewport.add_child(actor)
    actor.setup(stem if bust else "player")
    if stem == "harbor-robot":
        var model := Assets.model(FileAccess.get_file_as_bytes(robot), true)
        if model.has("error"):
            push_error(model.error)
            return false
        actor.set_playable_model(Visual.pack(model.scene, model.bounds))
    actor.rotation.y = .154 if bust else -.19
    if not bust and not messenger: Props.shade(actor, 1.11, .85, .006)
    if messenger: actor.set_assignment(POSES[stem][0])
    # Separate settling time from idle motion. Freeze the random blink and catch
    # the player's wave just as the eyes close.
    var frames := 3 if bust else 36
    var phase: int = POSES[stem][1] if messenger else 110 if stem == "kitt-portrait" else frames
    actor._age = (phase - frames) / 60.
    actor._blink = phase / 60. - .07 if stem == "kitt-portrait" else 4.
    if bust: actor._daily.expression.x = 1.
    for i in frames:
        actor.pose(.0, "wave" if stem == "kitt-portrait" else "", 1. / 60.)
    if bust:
        # Keep off-duty props and stray tail tips clear of the face crop.
        for prop: StringName in [&"Pencil", &"Tail"]:
            if actor._part.has(prop): actor._part[prop].hide()
    await process_frame
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var shot := viewport.get_texture().get_image()
    actor.free()
    if not shot or shot.is_empty() or shot.get_used_rect().size.x < viewport.size.x / 4.:
        push_error("Missing character in %s" % stem)
        return false
    _downsample(shot, size)
    var path := output.path_join(stem + ".webp")
    var saved := shot.save_webp(path, true, .91)
    print(path, "  ", shot.get_used_rect(), "  ", error_string(saved))
    return saved == OK


func _downsample(shot: Image, size: Vector2i) -> void:
    shot.convert(Image.FORMAT_RGBA8)
    # Filter premultiplied samples so the cleared background cannot tint the silhouette.
    shot.premultiply_alpha()
    shot.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
    var pixels := shot.get_data()
    for i in range(0, pixels.size(), 4):
        var alpha := pixels[i + 3]
        if alpha == 0 or alpha == 255: continue
        for c in 3:
            pixels[i + c] = mini(255, roundi(pixels[i + c] * 255. / alpha))
    shot.set_data(size.x, size.y, false, Image.FORMAT_RGBA8, pixels)
    shot.fix_alpha_edges()
