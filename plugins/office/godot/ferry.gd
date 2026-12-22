extends Control
## A painted harbor and a reusable ferry sprite cover the scene handoff.
signal finished

const PORT := preload("res://plugins/external/office/ferry-harbor.webp")
const FERRY := preload("res://plugins/external/office/ferry-launch.webp")
const COVER_SECONDS := .24
const LAND_SECONDS := .63
const REVEAL_SECONDS := .91
const TOTAL_SECONDS := 1.19

var _ship := Node2D.new()
var _stage
var _landing: Callable
var _elapsed := 0.
var _rate := 1.
var _direction := 1.


func _ready() -> void:
    name = "HarborCrossing"
    mouse_filter = MOUSE_FILTER_IGNORE
    hide()
    var view := TextureRect.new()
    view.texture = PORT
    view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
    view.mouse_filter = MOUSE_FILTER_IGNORE
    add_child(view)
    view.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    add_child(_ship)
    _wake()
    _shadow()
    var hull := Sprite2D.new()
    hull.texture = FERRY
    _ship.add_child(hull)


func _wake() -> void:
    var foam := Gradient.new()
    foam.colors = PackedColorArray([Color(1., 1., 1., 0.), Color(1., 1., 1., .30)])
    var bounds := FERRY.get_size()
    for offset: float in [0., .065]:
        var crest := Line2D.new()
        crest.gradient = foam
        crest.width = bounds.x * .008
        crest.antialiased = true
        crest.points = PackedVector2Array([
            Vector2(-1.16, .57 + offset) * bounds, Vector2(-.92, .56 + offset * .7) * bounds,
            Vector2(-.69, .51 + offset * .4) * bounds, Vector2(-.41, .46) * bounds,
        ])
        _ship.add_child(crest)


func _shadow() -> void:
    var contact := Gradient.new()
    contact.colors = PackedColorArray([Color(.025, .16, .20, .45), Color(.025, .16, .20, 0.)])
    var texture := GradientTexture2D.new()
    texture.gradient = contact
    texture.fill = GradientTexture2D.FILL_RADIAL
    texture.fill_from = Vector2(.5, .5)
    texture.fill_to = Vector2(1., .5)
    var mark := Sprite2D.new()
    mark.texture = texture
    mark.position.y = FERRY.get_height() * .49
    mark.scale = FERRY.get_size() * Vector2(1.20, .22) / texture.get_size()
    _ship.add_child(mark)


func warm_graphics() -> void:
    # Submit the same canvas items under the startup curtain that travel uses.
    _elapsed = LAND_SECONDS
    _pose()
    show()
    await RenderingServer.frame_post_draw
    if not _stage: hide()


func start(stage, land: Callable, toward_office: bool) -> void:
    _stage = stage
    _landing = land
    _elapsed = 0.
    _direction = 1. if toward_office else -1.
    _rate = GameConfig.number("world.animation", "travel_speed", 1., .5, 3.)
    _stage.stand(true)
    _stage.velocity = Vector2.ZERO
    _stage.travel_director = self
    _pose()
    show()


func advance(delta: float) -> void:
    _elapsed = minf(TOTAL_SECONDS, _elapsed + minf(delta, .075) * _rate)
    if _landing.is_valid() and _elapsed >= LAND_SECONDS:
        # Even at maximum speed, keep the artwork fully opaque on arrival.
        _elapsed = LAND_SECONDS
        _pose()
        var land := _landing
        _landing = Callable()
        land.call()
        return
    _pose()
    if _elapsed >= TOTAL_SECONDS: finish()


func finish() -> void:
    if not _stage: return
    hide()
    _stage.travel_director = null
    _stage = null
    _landing = Callable()
    finished.emit()


func _pose() -> void:
    modulate.a = smoothstep(0., COVER_SECONDS, _elapsed) * (1. - smoothstep(REVEAL_SECONDS, TOTAL_SECONDS, _elapsed))
    var progress := _elapsed / TOTAL_SECONDS
    var art := FERRY.get_size()
    var factor := minf(size.x * .35 / art.x, size.y * .36 / art.y)
    _ship.scale = Vector2(_direction, 1.) * factor
    var wave := sin(progress * TAU * 1.2)
    _ship.position = size * Vector2(.5 + (progress - .5) * .64 * _direction, .69 + wave * .009)
    _ship.rotation = wave * .023 * _direction


func _exit_tree() -> void:
    if is_instance_valid(_stage) and _stage.travel_director == self:
        _stage.travel_director = null
