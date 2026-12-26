extends RefCounted

const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const SECTION := "preferences.hud_animation"
const STYLES := {
    "slide": "Slide", "center": "Center first", "edges": "Edges first",
    "fade": "Fade", "instant": "Instant",
}
const DEFAULTS := {"style": "slide", "exit_ms": 180, "return_ms": 220, "stagger_ms": 120}
const LIMITS := {"exit_ms": Vector2i(60, 600), "return_ms": Vector2i(60, 600), "stagger_ms": Vector2i(0, 300)}
const STEP_MS := 10

# The slot stays in the row while its icon moves. A row can resize or be
# rebuilt during a transition without laying the moving icon out again.
class Slot extends Container:
    var _shift := 0.
    var lift := 0

    func _get_minimum_size() -> Vector2:
        return get_child(0).get_combined_minimum_size() if get_child_count() else Vector2.ZERO

    func _notification(what: int) -> void:
        if what == NOTIFICATION_SORT_CHILDREN: _place()

    func pose(shift: float, opacity: float) -> void:
        modulate.a = opacity
        if is_equal_approx(_shift, shift): return
        _shift = shift
        _place()

    func _place() -> void:
        if get_child_count(): fit_child_in_rect(get_child(0), Rect2(Vector2(0., _shift - lift), size))

var phase := 0.
var _surface: Control
var _top: Control
var _bottom: Control
var _overlays: Array[Control]
var _slots: Array[Slot] = []
var _insets := Vector2.ZERO
var _style := "slide"
var _spread := 0.
var _returning := false


func _init(surface: Control, top: Control, bottom: Control, overlays: Array[Control] = []) -> void:
    _surface = surface
    _top = top
    _bottom = bottom
    _overlays = overlays


static func defaults() -> Dictionary:
    var values := DEFAULTS.duplicate()
    values.style = Config.text(SECTION,"style",DEFAULTS.style,STYLES.keys())
    for key: String in LIMITS:
        var limits: Vector2i = LIMITS[key]
        values[key] = roundi(Config.integer(SECTION,key,DEFAULTS[key],limits.x,limits.y) / float(STEP_MS)) * STEP_MS
    return values


static func preferences(saved: Variant) -> Dictionary:
    var values := defaults()
    if not saved is Dictionary: return values
    var style: Variant = saved.get("style")
    if not Config.prefers_file(SECTION,"style") and style is String and STYLES.has(style): values.style = style
    for key: String in LIMITS:
        if Config.prefers_file(SECTION,key): continue
        var value: Variant = saved.get(key)
        var limits: Vector2i = LIMITS[key]
        if (value is int or value is float) and is_finite(float(value)):
            values[key] = roundi(clampf(float(value), limits.x, limits.y) / STEP_MS) * STEP_MS
    return values


static func staggered(style: String) -> bool:
    return style in ["center", "edges"]


static func seconds(values: Dictionary, returning: bool, include_stagger := true) -> float:
    var travel: int = values.return_ms if returning else values.exit_ms
    var stagger: int = values.stagger_ms if include_stagger and staggered(values.style) else 0
    return (travel + stagger) * .001


# A change inside an open window leaves its frame and hit targets in place.
# A second selection continues from the current opacity instead of flashing.
static func reveal(surface: Control, saved: Variant) -> Tween:
    var previous: Tween = surface.get_meta(&"page_reveal") if surface.has_meta(&"page_reveal") else null
    var interrupted := previous and previous.is_valid()
    if interrupted: previous.kill()
    var values := preferences(saved)
    var duration := 0. if values.style == "instant" else minf(.16,seconds(values,true,false))
    var start := surface.modulate.a if interrupted else .35
    surface.modulate.a = start
    var tween := U.motion(surface,func(alpha: float): surface.modulate.a = alpha,start,1.,duration,U.QUART)
    if tween: surface.set_meta(&"page_reveal",tween)
    return tween


# An editor can change what a surface contains during a page turn. A new
# filter result should never inherit the previous result's partial opacity.
static func finish_reveal(surface: Control) -> void:
    if not surface.has_meta(&"page_reveal"): return
    var tween: Tween = surface.get_meta(&"page_reveal")
    if tween and tween.is_valid(): tween.kill()
    surface.remove_meta(&"page_reveal")
    surface.modulate.a = 1.


static func open_window(surface: Control, saved: Variant, panel: Control = null) -> Tween:
    var values := preferences(saved)
    var duration := U.seconds(seconds(values, true, false))
    if U.reduced_motion or values.style == "instant" or duration <= 0.: return null
    var opacity := surface.modulate.a
    surface.modulate.a = 0.
    var tween := surface.create_tween().set_ignore_time_scale(true).set_parallel(true)
    var scales: bool = panel != null and values.style != "fade"
    tween.tween_property(surface,"modulate:a",opacity,duration).set_custom_interpolator(U.ease.bind(U.QUINT))
    if scales:
        var settled := panel.scale
        # The control's hit rectangle stays centered through a resize or page change.
        panel.pivot_offset_ratio = Vector2(.5,.5)
        panel.scale = settled * .985
        tween.tween_property(panel,"scale",settled,duration).set_custom_interpolator(U.ease.bind(U.EXPO))
    return tween


# The active overlay must be empty immediately for keyboard focus, hit tests and
# new navigation. Retain only the old sheet and its dimmer for the short exit.
static func close_window(owner: CanvasLayer, overlay: Control, panel: Control, saved: Variant) -> Control:
    var values := preferences(saved)
    var duration := U.seconds(seconds(values, false, false))
    if U.reduced_motion or values.style == "instant" or duration <= 0.: return null
    if overlay.modulate.a * panel.modulate.a < .01: return null
    var leaving := U.layer(owner)
    leaving.theme = overlay.theme if overlay.theme else overlay.get_parent_control().theme
    leaving.process_mode = Node.PROCESS_MODE_DISABLED
    leaving.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    leaving.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
    leaving.modulate = overlay.modulate
    for child in overlay.get_children():
        if child is ColorRect or child == panel or child.is_ancestor_of(panel):
            child.reparent(leaving, false)
    var tween := leaving.create_tween().set_ignore_time_scale(true).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
    tween.tween_property(leaving,"modulate:a",0.,duration).set_custom_interpolator(U.ease.bind(U.QUART))
    if values.style != "fade":
        panel.pivot_offset_ratio = Vector2(.5, .5)
        tween.parallel().tween_property(panel,"scale",panel.scale * .985,duration).set_custom_interpolator(U.ease.bind(U.QUART))
    tween.tween_callback(leaving.queue_free)
    return leaving


func slot(parent: Control) -> Slot:
    var item := Slot.new()
    item.mouse_filter = Control.MOUSE_FILTER_IGNORE
    item.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    parent.add_child(item)
    _slots.append(item)
    item.tree_exiting.connect(func(): _slots.erase(item))
    return item


func begin(values: Dictionary, returning: bool) -> void:
    _style = values.style
    _returning = returning
    _spread = values.stagger_ms * .001 / seconds(values, returning) if staggered(_style) else 0.


func reserve_edges(insets: Vector2) -> void:
    _top.position.y += insets.x - _insets.x
    _bottom.position.y -= insets.y - _insets.y
    _insets = insets


# Resting offsets of the top and bottom bands. Controls placed against the
# dock subtract them so a band shift doesn't move them twice.
func edge_insets() -> Vector2:
    return _insets


func pose(progress: float) -> void:
    phase = progress
    var motion := _progress(phase, _spread * .5)
    var slides := _style in ["slide", "center", "edges"]
    var top := -_distance(_top, true) if slides else 0.
    var bottom := _distance(_bottom, false) if slides else 0.
    _top.position.y = _insets.x + top * motion
    _bottom.position.y = -_insets.y + bottom * motion
    _surface.modulate.a = 1. if _spread > 0. else 1. - motion
    for overlay in _overlays:
        overlay.modulate.a = 1. - motion if _spread > 0. else 1.
    if _spread > 0.: _pose_slots(top, bottom, motion)


func settle(progress: float) -> void:
    phase = progress
    _top.position.y = _insets.x
    _bottom.position.y = -_insets.y
    _surface.modulate.a = 1.
    for overlay in _overlays: overlay.modulate.a = 1.
    for item in _slots: item.pose(0., 1.)


func _pose_slots(top: float, bottom: float, band_motion: float) -> void:
    var center := _surface.get_global_rect().get_center().x
    var distances := {}
    var nearest := INF
    var farthest := 0.
    for item in _slots:
        if not item.is_visible_in_tree(): continue
        var distance := absf(item.get_global_rect().get_center().x - center)
        distances[item] = distance
        nearest = minf(nearest, distance)
        farthest = maxf(farthest, distance)
    for item in distances:
        var order := inverse_lerp(nearest, farthest, distances[item]) if farthest > nearest else .5
        if _style == "edges": order = 1. - order
        var motion := _progress(phase, _spread * order)
        var travel := top if _top.is_ancestor_of(item) else bottom
        item.pose(travel * (motion - band_motion), 1. - motion)


func _progress(progress: float, delay: float) -> float:
    # A reversal reuses the same phase and curve, so no slot jumps at the handoff.
    var part := clampf((progress - delay) / (1. - _spread), 0., 1.)
    return 1. - U.ease(1. - part,U.EXPO) if _returning else U.ease(part,U.QUART)


func _distance(band: Control, top: bool) -> float:
    var distance := 0.
    for child: Control in band.get_children():
        if not child.visible: continue
        var bounds := child.get_rect()
        distance = maxf(distance, bounds.end.y if top else band.size.y - bounds.position.y)
    return distance + U.px(U.GAP) + (_insets.x if top else _insets.y)
