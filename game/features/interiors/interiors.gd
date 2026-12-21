extends RefCounted
## Local +Y up, +Z front. Wall fittings are anchored 0.076 m behind their
## placement origin, flush with the plaster on either face of a panel.

const IDS: Array = [
    "wall_shelf", "hanging_vines", "wall_clock", "wall_light", "calendar",
    "book_divider", "desk_chair", "workbench", "floor_plant", "tea_table"
]
const WALL_IDS: Array = ["wall_shelf", "hanging_vines", "wall_clock", "wall_light", "calendar"]
const DRAWERS: Array = ["book_divider", "workbench", "tea_table"]
const SKIN = preload("res://features/interiors/interiors.gdshader")
const KIT = preload("res://features/objects/kit.gd")
const DATE_INK = preload("res://features/interiors/date_ink.gd")
const MONTHS = [
    "JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE",
    "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER"
]
const DAYS = ["SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY"]

static var _models := {}
static var _skins := {}
static var _night := 0.
static var _hands := Vector3.ZERO
static var _date := 0
static var _letters: DATE_INK


static func _geometry(kind: String) -> Mesh:
    if not _models.has(kind):
        var model := load("res://features/interiors/%s.glb" % kind) as PackedScene
        if not model:
            return null
        var shape := model.instantiate()
        var source := shape as MeshInstance3D
        if not source:
            source = shape.find_children("*", "MeshInstance3D", true, false).front() as MeshInstance3D
        _models[kind] = source.mesh
        shape.free()
    return _models[kind]


static func _paint(style: int) -> ShaderMaterial:
    style = posmod(style, KIT.DYES.size())
    if not _skins.has(style):
        var colors := PackedColorArray()
        for value in KIT.DYES[style].split(" "):
            colors.append(Color(value).srgb_to_linear())
        var paint := ShaderMaterial.new()
        paint.shader = SKIN
        paint.set_shader_parameter("dyes", colors)
        paint.set_shader_parameter("evening", _night)
        paint.set_shader_parameter("needles", _hands)
        _skins[style] = paint
    return _skins[style]


static func make(kind: String, style: int = 0) -> Node3D:
    var node := MeshInstance3D.new()
    if kind not in IDS:
        push_error("Unknown interior fitting " + kind)
        return node
    node.name = kind.to_pascal_case()
    node.mesh = _geometry(kind)
    node.material_override = _paint(style)
    node.extra_cull_margin = .186 if kind in DRAWERS or kind == "desk_chair" else .028
    if kind == "wall_clock" or kind == "calendar":
        tick()
    if kind == "calendar":
        var print_layer := MeshInstance3D.new()
        print_layer.name = "Date"
        print_layer.mesh = _letters
        print_layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        node.add_child(print_layer)
    if kind == "wall_light":
        var glow := OmniLight3D.new()
        glow.name = "Light"
        glow.position = Vector3(0., .289, .203)
        glow.light_color = Color("ffbc75")
        glow.omni_range = 2.71
        glow.omni_attenuation = 1.23
        glow.light_specular = .322
        glow.light_energy = .77
        node.add_child(glow)
        set_lit(node, true)
    return node


static func set_lit(node: Node3D, on: bool) -> void:
    if node is MeshInstance3D:
        node.set_instance_shader_parameter("lit", on)
        var lamp := node.get_node_or_null("Light") as OmniLight3D
        if lamp:
            lamp.visible = on


static func set_open(node: Node3D, amount: float) -> void:
    if node is MeshInstance3D:
        node.set_instance_shader_parameter("drawer", clampf(amount, 0., 1.))


static func set_contents(node: Node3D, count: int) -> void:
    if node is MeshInstance3D:
        node.set_instance_shader_parameter("contents", clampi(count, 0, 5))


static func set_swivel(node: Node3D, angle: float) -> void:
    if node is MeshInstance3D:
        node.set_instance_shader_parameter("swivel", angle)


static func set_time(night: float) -> void:
    _night = clampf(night, 0., 1.)
    for paint: ShaderMaterial in _skins.values():
        paint.set_shader_parameter("evening", _night)


## Call once per second from the same clock that drives the HUD.
static func tick() -> void:
    if _models.has("wall_clock") or _models.has("calendar"):
        _update_clock(Time.get_datetime_dict_from_system())


static func _update_clock(t: Dictionary) -> void:
    var second := float(t.second)
    var minute := float(t.minute) + second / 60.
    var hour := float(int(t.hour) % 12) + minute / 60.
    var angles := Vector3(hour / 12., minute / 60., second / 60.) * TAU
    if _hands != angles:
        _hands = angles
        for paint: ShaderMaterial in _skins.values():
            paint.set_shader_parameter("needles", angles)
    var key := int(t.year) * 10000 + int(t.month) * 100 + int(t.day)
    if key != _date and _models.has("calendar"):
        _date = key
        _print_day(t)


## All calendars share one sheet of ink. Only rebuild it on a date change.
static func _print_day(t: Dictionary) -> void:
    if not _letters:
        _letters = DATE_INK.new()
    var color := "c74431" if t.weekday in [0, 6] else "225356"
    _letters.begin_page()
    _letters.line("%s  %04d" % [MONTHS[t.month-1], t.year], .505, .536, .057, "863e27")
    _letters.line("%02d" % t.day, .308, .436, .212, color)
    _letters.line(DAYS[t.weekday], .12, .477, .047, "2e6062")
    _letters.end_page()
