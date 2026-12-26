extends RefCounted
## Absolute times let two independent models be scrubbed backward or paused
## together. Never write to a kit's shared material, animation or mesh.
const Props := preload("res://world/props.gd")
const Gear := preload("object_equipment.gd")
const Addons := preload("object_addons.gd")
const ACTIONS := {
    "case":"Lift lid", "door":"Slide doors", "gate":"Slide gate", "fan":"Spin fan",
    "disc":"Spin disc", "keypad":"Press switches", "cabinet":"File cards",
    "nas":"Disk activity", "sorter":"Sort mail", "plotter":"Feed print",
    "desk_chair":"Swivel seat", "wall_clock":"Clock hands", "wall_light":"Switch light",
    "terminal":"Tilt display", "folder":"Read document", "control":"Press buttons",
    "review":"Press button", "fairy":"Flutter and wave", "bottle":"Lift stopper",
    "balloons":"Sway tethers", "lantern":"Signal SOS", "garden_flag":"Wind",
    "windmill":"Turn sails", "cherry_tree":"Falling petals", "koi_pond":"Fish and ripples",
    "house":"Open door", "shop":"Open door", "smoke":"Rising smoke",
    "gull":"Flap wings", "butterfly":"Flutter", "fritillary":"Flutter", "sanderling":"Peck and look",
    "ant":"Walk", "ladybird":"Walk", "cricket":"Antennae", "hoverfly":"Beat wings",
    "spring":"Cascade", "cloud":"Drift", "tide":"Waves", "waterline":"Waves",
    "throat":"Spiral", "office_elevator":"Change floors", "office_teleport":"Open doorway",
    "waterfront":"Harbour lights", "moon_rover":"Roll wheels", "moon_dish":"Sweep receiver",
    "moon_habitat":"Open airlock", "rocket":"Open hatch", "conduit":"Relay beam",
    "harbor-robot":"Idle", "midnight_clock":"Clock and pendulum", "new_year_stars":"Fireworks",
    "snow_globe":"Falling snow", "toy_train":"Run train", "holiday_cocoa":"Rising steam",
    "reindeer":"Nod", "snowman":"Sway", "gingerbread_house":"Open door",
    "winter_chalet":"Open door", "tv":"Lighthouse", "computer":"Lighthouse",
    "bauble_stand":"Swing baubles", "christmas_tree":"Twinkle", "gingerbread":"Cookie dance",
    "light_garland":"Swing lights", "stocking_hearth":"Firelight", "tabletop_fir":"Twinkle",
    "meadow":"Tide", "stone_lantern":"Flicker",
}
const BREEZE := ["pear_tree", "pear_tree_near", "fir", "bush", "flowers", "verge",
    "rose_arch", "hedge", "tulips", "sunflowers", "hanging_vines", "floor_plant",
    "rushes", "lavender", "poppies", "buttercups", "clover", "daisies", "moss",
    "headland", "islet", "rock", "alpine", "autumn", "coral", "mist"]
const INCLUDE_CLOCKS := ["garden_vertex.gdshaderinc", "form_vertex.gdshaderinc", "christmas/motion.gdshaderinc"]
static var _shaders: Dictionary[String, Shader] = {}
var _clocks: Array[ShaderMaterial] = []
var _kind: String
var _kit: GDScript
var _rest: Array[Transform3D] = []
var _clip: AnimationPlayer
var _attachments: Array[Node]
var _cable: MeshInstance3D


func prepare(node: Node3D, entry: Dictionary) -> String:
    _kind = entry.kind
    if "/christmas/" in entry.path and _kind != "snow_globe_glass":
        node.material_override = node.material_override.duplicate()
        node.material_override.set_shader_parameter("animate", true)
    if _kind == "new_year_stars":
        # Sparks in motion.gdshaderinc start inside the launcher. Include
        # the three volleys in the fit, from ground to the highest burst.
        node.custom_aabb = AABB(Vector3(-2.10, 0., -1.36), Vector3(4.20, 5.81, 2.72))
    if entry.path.begins_with(Addons.MOON):
        _kit = load(Addons.MOON + "kit.gd")
    if _kind == "office_elevator":
        _kit = load(Addons.OFFICE + "kit.gd")
    if _kind == "harbor-robot":
        _clip = node.find_children("*", "AnimationPlayer", true, false)[0]
        _attachments = node.find_children("*", "BoneAttachment3D", true, false)
        _clip.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
        _clip.play(&"idle")
    if _kind == "printer" and ResourceLoader.exists(Addons.U1):
        _kit = load(Addons.U1)
        _cable = _kit._carry_tool(node, node.get_node("Carriage"), 0)
        for key in ["Carriage", "Rails", "Bed"]:
            _rest.append(node.get_node(key).transform)
        return "Move print head"
    if _kind == "keypad":
        var caps: MultiMesh = node.get_node("Caps").multimesh
        for i in caps.instance_count: _rest.append(caps.get_instance_transform(i))
    if _kind in Props.Interiors.DRAWERS:
        Props.Interiors.set_contents(node, 4)
        return "Slide drawer"
    if _kind.begins_with("curtain") or _kind.begins_with("window") and _kind != "window":
        return "Draw curtains"
    if _kind.ends_with("_foam"): return "Waves"
    if _kind in BREEZE or _kind.ends_with("_cay"): return "Breeze"
    return ACTIONS.get(_kind, "")


func clock(part: GeometryInstance3D) -> void:
    var source := part.material_override as ShaderMaterial
    if not source and part is MeshInstance3D and part.mesh and part.mesh.get_surface_count() == 1:
        source = part.get_active_material(0) as ShaderMaterial
    if not source or not source.shader: return
    var code := source.shader.code
    if not "TIME" in code and not INCLUDE_CLOCKS.any(func(path): return path in code): return
    # Keep all vertex includes and uniforms intact for the inspection passes.
    if not _shaders.has(code):
        var shader := Shader.new()
        shader.set_meta("gym_source", source.shader.resource_path)
        shader.code = code.replace("shader_type spatial;",
            "shader_type spatial;\nuniform float gym_time;\n#define TIME gym_time\n")
        _shaders[code] = shader
    # duplicate() can reset a PackedColorArray bound to a vec4 array on
    # both materials. Copy uniforms directly from the untouched original.
    var paint := ShaderMaterial.new()
    paint.shader = _shaders[code]
    paint.render_priority = source.render_priority
    paint.next_pass = source.next_pass
    for uniform: Dictionary in source.shader.get_shader_uniform_list():
        var value: Variant = source.get_shader_parameter(uniform.name)
        if value != null: paint.set_shader_parameter(uniform.name, value)
    part.material_override = paint
    _clocks.append(paint)


func sample(node: Node3D, seconds: float) -> void:
    for paint in _clocks: paint.set_shader_parameter("gym_time", seconds)
    var amount := .5 - .5 * cos(seconds * TAU / 4.)
    match _kind:
        "door", "gate": Props.Kit.set_open(node, amount)
        "house", "shop", "gingerbread_house", "winter_chalet": Props.Pieces.set_open(node, amount)
        "case": node.get_node("Lid").rotation.x = -1.41 * amount
        "fan": node.get_node("Rotor").rotation.z = 10.6 * seconds
        "disc": node.get_node("Record").rotation.y = -3.49 * seconds
        "keypad":
            var caps: MultiMesh = node.get_node("Caps").multimesh
            for i in _rest.size():
                var down := smoothstep(.0, 1., 1. - absf(fposmod(seconds * 4. - i + 4.5, 9.) - 4.5))
                caps.set_instance_transform(i, _rest[i].translated_local(Vector3.DOWN * (.012 * down)))
        "printer":
            if _kit: _print(node, seconds)
        "nas", "sorter", "plotter":
            var duration := 1.04 if _kind == "nas" else 1.38
            Props.Workshop._pose(fposmod(seconds, duration) / duration, node)
        "cabinet":
            var at := seconds / Props.Cabinet.DURATION
            Props.Cabinet._pose(fposmod(seconds, Props.Cabinet.DURATION),
                node.get_node("IndexCabinet"), 1 + posmod(floori(at), 6))
        "book_divider", "tea_table", "workbench": Props.Interiors.set_open(node, amount)
        "desk_chair": Props.Interiors.set_swivel(node, sin(seconds * 1.45) * 1.35)
        "wall_light": Props.Interiors.set_lit(node, amount < .7)
        "wall_clock":
            var now := 36600. + seconds
            node.material_override.set_shader_parameter("needles", Vector3(now / 43200., now / 3600., now / 60.) * TAU)
        "midnight_clock":
            node.material_override.set_shader_parameter("hands", Vector2(.63 - seconds * .05, -.86 - seconds * .6))
        "office_elevator":
            _kit.set_open(node, smoothstep(.24, .94, amount))
            _kit.set_floor(node, 1 + posmod(floori(seconds / 4.), 2))
        "office_teleport": node.get_node("Leaf").rotation.y = 1.68 * amount
        "moon_habitat", "rocket": _kit.set_open(node, amount)
        "moon_dish": _kit.set_azimuth(node, 1.66 * sin(seconds * .68))
        "moon_rover": _kit.roll_rover(node, seconds, .27 * sin(seconds))
        "conduit":
            node.material_override.set_shader_parameter("phase", .41 + .12 * amount)
            node.material_override.set_shader_parameter("clock", seconds)
        "sanderling":
            node.set_instance_shader_parameter("pose", Vector4(pow(amount, 6.), 0., sin(seconds * 7.), 0.))
            node.set_instance_shader_parameter("intent", Vector4(.46 * sin(seconds * 3.), 0., 0., .06))
        "throat": node.material_override.set_shader_parameter("phase", seconds * .5)
        "harbor-robot":
            _clip.seek(fposmod(seconds, _clip.current_animation_length), true)
            # The attached beacon and visor must follow the head before
            # the camera measures the new pose, including on reverse seeks.
            for socket: BoneAttachment3D in _attachments:
                var skeleton := socket.get_parent() as Skeleton3D
                socket.transform = skeleton.get_bone_global_pose(socket.bone_idx)
        _:
            if _kind.begins_with("curtain") or _kind.begins_with("window") and _kind != "window":
                node.get_node("LeftCurtain").material_override.set_shader_parameter("opened", 1. - amount)
            else:
                Gear.pose(node, _kind, seconds, amount)


func _print(node: Node3D, seconds: float) -> void:
    var carriage := node.get_node("Carriage") as MeshInstance3D
    var bed := node.get_node("Bed") as MeshInstance3D
    var head := Vector3(bed.position.x + .18 * sin(seconds * 3.2),
        _rest[0].origin.y, bed.position.z + .15 * sin(seconds * 1.6))
    _kit._move_head(head, carriage, _cable)
    node.get_node("Rails").position.z = head.z + _rest[1].origin.z - _rest[0].origin.z
    bed.position.y = _kit.BED_CEILING - .24 - .12 * cos(seconds)
