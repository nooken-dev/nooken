extends Node3D
## Each knuckle contact leaves a brief mark on the glass and sends its own
## word drifting out into the foreground.
const U := preload("res://ui/paint.gd")
const BEATS: Array[float] = [.46, .70, .99]
const PERIOD := 3.18
const WORD_TIME := 1.24

signal tapped

static var _mark_mesh: ImmediateMesh
var camera: Camera3D
var hand := 0
var _letters: Color
var _ink: Color
var _glass: Color
var _word_half: Vector2
var _words: Array[Label3D] = []
var _marks: Array[MeshInstance3D] = []
var _impacts: Array[Vector3] = []
var _next := 0
var _cycle := -1


func _init() -> void:
    name = "ScreenKnocks"
    U.bind_color(self, ^"_letters", &"attention_knock.letters")
    U.bind_color(self, ^"_ink", &"attention_knock.ink")
    U.bind_color(self, ^"_glass", &"attention_knock.glass")
    for i in BEATS.size():
        var word := Label3D.new()
        word.name = "KnockWord"
        word.text = L10n.text("KNOCK!")
        word.font = U.font(U.HEAVY)
        word.font_size = 64
        word.pixel_size = .00155
        word.outline_size = 19
        if i == 0:
            _word_half = (word.font.get_string_size(word.text, HORIZONTAL_ALIGNMENT_LEFT, -1, word.font_size) * .5
                + Vector2.ONE * word.outline_size) * word.pixel_size
        word.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(word)
        _words.append(word)

        var mark := MeshInstance3D.new()
        mark.name = "GlassImpact"
        mark.mesh = _glass_marks()
        mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        var paint := StandardMaterial3D.new()
        paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        paint.cull_mode = BaseMaterial3D.CULL_DISABLED
        mark.material_override = paint
        add_child(mark)
        _marks.append(mark)
    begin()


static func _glass_marks() -> ImmediateMesh:
    if _mark_mesh: return _mark_mesh
    _mark_mesh = ImmediateMesh.new()
    _mark_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
    for angle: float in [-2.9, -1.8, -.68, .47, 1.6, 2.45]:
        var ray := Vector3(cos(angle), sin(angle), .0)
        var edge := Vector3(-ray.y, ray.x, .0) * .013
        var start := ray * .045
        var tip := ray * (.13 + .045 * absf(sin(angle * 1.84)))
        for vertex: Vector3 in [start - edge, start + edge, tip]:
            _mark_mesh.surface_add_vertex(vertex)
    _mark_mesh.surface_end()
    return _mark_mesh


static func side(lead: int) -> float:
    return -1. if lead == 0 else 1.


static func motion(elapsed: float) -> Vector2:
    elapsed = fposmod(elapsed, PERIOD)
    var extension := smoothstep(.06, .31, elapsed) * (1. - smoothstep(1.10, 1.52, elapsed))
    var impact := .0
    for beat: float in BEATS:
        impact = maxf(impact, smoothstep(beat - .127, beat, elapsed) * (1. - smoothstep(beat, beat + .139, elapsed)))
    return Vector2(extension, impact)


static func estimated_impact(view: Camera3D, feet: Vector3, height: float, lead: int) -> Vector3:
    var toward := view.global_position - feet
    var stance := Basis(Vector3.UP, atan2(toward.x, toward.z))
    return feet + stance * Vector3(side(lead) * .411, minf(.78, height * .529), .445)


static func _project(view: Camera3D, center: Vector3, across: Vector3, up: Vector3) -> Rect2:
    if view.is_position_behind(center): return Rect2()
    var result := Rect2(view.unproject_position(center - across - up), Vector2.ZERO)
    for corner: Vector3 in [center + across - up, center - across + up, center + across + up]:
        result = result.expand(view.unproject_position(corner))
    return result


static func sweep_bounds(view: Camera3D, feet: Vector3, height: float, lead: int) -> Rect2:
    var hit := estimated_impact(view, feet, height, lead)
    # Room for every word's ascent, including the overshoot of the spring.
    var middle := hit + view.global_basis * Vector3(side(lead) * .19, .26, .08)
    return _project(view, middle, view.global_basis.x * .41, view.global_basis.y * .51)


func begin() -> void:
    _cycle = -1
    _clear_impacts()


func _clear_impacts() -> void:
    _impacts.clear()
    _next = 0
    hide()
    for word: Label3D in _words: word.hide()
    for mark: MeshInstance3D in _marks: mark.hide()


func strike(knuckles: Vector3, elapsed: float) -> void:
    if not is_instance_valid(camera): return
    var cycle := floori(elapsed / PERIOD)
    if cycle != _cycle:
        _clear_impacts()
        _cycle = cycle
    elapsed = fposmod(elapsed, PERIOD)
    while _next < BEATS.size() and elapsed >= BEATS[_next]:
        _impacts.append(knuckles)
        _next += 1
        tapped.emit()
    if _impacts.is_empty(): return
    var view := camera.global_basis.orthonormalized()
    for i in _impacts.size():
        var age := elapsed - BEATS[i]
        _draw_word(i, view, age)
        _draw_impact(i, view, age)
    show()


func _draw_word(index: int, view: Basis, age: float) -> void:
    var word := _words[index]
    word.visible = age < WORD_TIME
    if not word.visible: return
    var t := age / WORD_TIME
    var outward := side(hand)
    var rise := 1. - pow(1. - t, 1.46)
    var offset := Vector3(outward * (.148 + .12 * rise + .024 * (2 - index)),
        .139 + .50 * rise - .047 * index, .081 + .065 * t)
    var tilt := outward * (-.21 + .12 * index + .15 * t)
    var pop := .21 + .86 * smoothstep(.0, .104, age) + .22 * sin(21. * age) * exp(-5. * age)
    pop *= .93 + .084 * index
    var fade := 1. - smoothstep(.60, 1., t)
    word.modulate = Color(_letters, fade)
    word.outline_modulate = Color(_ink, fade)
    var axes := view * Basis(Vector3.BACK, tilt)
    word.global_transform = Transform3D(axes.scaled_local(Vector3.ONE * pop), _impacts[index] + view * offset)


func _draw_impact(index: int, view: Basis, age: float) -> void:
    var mark := _marks[index]
    mark.visible = age < .28
    if not mark.visible: return
    var spread := .53 + .85 * (1. - exp(-14. * age)) + .11 * index
    var paint := mark.material_override as StandardMaterial3D
    paint.albedo_color = Color(_glass, 1. - smoothstep(.038, .28, age))
    mark.global_transform = Transform3D(view.scaled_local(Vector3.ONE * spread),
        _impacts[index] + view.z * .067)


func bounds(view: Camera3D) -> Rect2:
    var frame := Rect2()
    for word: Label3D in _words:
        if not word.visible: continue
        var letter := _project(view, word.global_position,
            word.global_basis.x * _word_half.x, word.global_basis.y * _word_half.y)
        frame = frame.merge(letter) if frame.has_area() else letter
    return frame
