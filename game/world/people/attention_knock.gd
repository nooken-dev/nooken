extends Node3D
## Each knuckle contact leaves a brief mark on the glass and sends its own
## word drifting out into the foreground.
const U := preload("res://ui/paint.gd")
const Art := preload("res://world/people/attention_art.gd")
const BEATS: Array[float] = [.46, .70, .99]
const PERIOD := 3.18
const WORD_TIME := 1.24

signal tapped

var camera: Camera3D
var hand := 0
var _letters: Color
var _ink: Color
var _glass: Color
var _word_half: Vector2
var _words: Array[Label3D] = []
var _mark: MeshInstance3D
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

    var paint := StandardMaterial3D.new()
    paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    paint.vertex_color_use_as_albedo = true
    # Let both the label and its outline pass in front of the glint.
    paint.render_priority = -2
    _mark = Art.mount(self, &"GlassTap", paint)
    _mark.name = "GlassImpact"
    _mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    begin()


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
    _mark.hide()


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
        _draw_word(i, view, elapsed - BEATS[i])
    var latest := _impacts.size() - 1
    _draw_impact(latest, view, elapsed - BEATS[latest])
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
    # The first two taps are closer than a full fade. Finish the previous
    # glint at the next tap so two marks never share the same glass.
    var duration := minf(.28, BEATS[index + 1] - BEATS[index]) if index + 1 < BEATS.size() else .28
    _mark.visible = age < duration
    if not _mark.visible: return
    var spread := .53 + .85 * (1. - exp(-14. * age)) + .11 * index
    var paint := _mark.material_override as StandardMaterial3D
    paint.albedo_color = Color(_glass, 1. - smoothstep(.038, duration, age))
    _mark.global_transform = Transform3D(view.scaled_local(Vector3.ONE * spread),
        _impacts[index] + view.z * .067)


func bounds(view: Camera3D) -> Rect2:
    var frame := Rect2()
    for word: Label3D in _words:
        if not word.visible: continue
        var letter := _project(view, word.global_position,
            word.global_basis.x * _word_half.x, word.global_basis.y * _word_half.y)
        frame = frame.merge(letter) if frame.has_area() else letter
    return frame
