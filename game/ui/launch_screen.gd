extends CanvasLayer
## This screen can draw before the island's scripts and their assets are loaded.
const BASE_FONT := preload("res://assets/art/fonts/Nunito.ttf")
const ILLUSTRATION := preload("res://assets/art/nooken-coast.png")
const WORDMARK := preload("res://assets/art/nooken-logo-white.svg")
const M := preload("res://ui/metrics.gd")
const Config := preload("res://config/game_config.gd")
const Palette := preload("res://ui/palette.gd")

var _veil: ColorRect
var _art_frame: Control
var _art: TextureRect
var _scrim: TextureRect
var _gradient := GradientTexture2D.new()
var _center: CenterContainer
var _stack: VBoxContainer
var _logo: TextureRect
var _status: Label
var _close: Button
var _bar: ProgressBar
var _message_width: int
var _logo_width: int


func _enter_tree() -> void:
    Config.watch(self,[],_read_palette)
    if is_instance_valid(_veil): _apply_palette()


func _ready() -> void:
    name = "LaunchScreen"
    layer = 60
    _veil = ColorRect.new()
    add_child(_veil)
    _veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

    _art_frame = Control.new()
    _art_frame.name = "LaunchIllustration"
    _art_frame.clip_contents = true
    _art_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _veil.add_child(_art_frame)
    _art = _texture(_art_frame, ILLUSTRATION)
    _gradient.gradient = Gradient.new()
    _scrim = _texture(_art_frame, _gradient)

    _center = CenterContainer.new()
    _veil.add_child(_center)
    _message_width = Config.integer("ui.loading","message_width_px",280,160,550)
    _logo_width = Config.integer("ui.loading","logo_width_px",288,140,420)
    _stack = VBoxContainer.new()
    _stack.add_theme_constant_override("separation",M.px(M.MD))
    _center.add_child(_stack)
    _logo = _texture(_stack, WORDMARK)
    _logo.name = "LaunchLogo"
    _logo.accessibility_name = L10n.text("Nooked")
    _logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    _bar = ProgressBar.new()
    _bar.custom_minimum_size = Vector2(M.px(M.TILE_XL),M.px(M.XS))
    _bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    _bar.max_value = 1.
    _bar.step = 0.
    _bar.show_percentage = false
    _stack.add_child(_bar)
    var status_size := Config.integer("ui.loading","message_size_px",16,12,28)
    _status = _label(L10n.text("Loading game resources…"),M.scaled(status_size,"font"),M.metric(M.REGULAR))
    _status.name = "LoadingStage"
    _status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _read_palette()
    _veil.resized.connect(_layout)
    _layout()


func _texture(parent: Control, texture: Texture2D) -> TextureRect:
    var rect := TextureRect.new()
    rect.texture = texture
    rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(rect)
    return rect


func _layout() -> void:
    var bounds := _veil.size
    var compact := bounds.x <= bounds.y
    _art_frame.size = Vector2(bounds.x, bounds.y * (.64 if compact else 1.))
    var source := ILLUSTRATION.get_size()
    var frame := _art_frame.size
    var cover := maxf(frame.x / source.x, frame.y / source.y)
    _art.size = source * cover
    _art.position = (frame - _art.size) * Vector2(.9 if compact else .5, .5)
    _scrim.position = Vector2(0., frame.y * .72 if compact else 0.)
    _scrim.size = Vector2(frame.x, frame.y * .28) if compact else Vector2(frame.x * .58, frame.y)
    _gradient.fill_from = Vector2(0., 1.) if compact else Vector2.ZERO
    _gradient.fill_to = Vector2.ZERO if compact else Vector2(1., 0.)
    _gradient.gradient.colors = PackedColorArray([
        Color(_veil.color, 1. if compact else .56), Color(_veil.color, 0.)
    ])

    _center.position = Vector2(0., frame.y if compact else 0.)
    var content := Vector2(bounds.x if compact else bounds.x * .44, bounds.y - _center.position.y)
    var available := maxf(1., content.x - 2 * M.px(M.MD))
    var logo_width := minf(_logo_width, available)
    if compact:
        logo_width = minf(logo_width, content.y - M.px(M.TOOL) - M.px(M.BODY) - 2 * M.px(M.MD))
    _logo.custom_minimum_size = Vector2.ONE * maxf(1., logo_width)
    _stack.custom_minimum_size.x = minf(_message_width, available)
    _center.size = content


func progress(text: String, fraction: float) -> void:
    _status.text = text
    _bar.value = maxf(_bar.value,fraction)


func failed(message: String) -> void:
    _status.text = message
    _bar.hide()
    _close = Button.new()
    _close.text = L10n.text("Close")
    _close.custom_minimum_size = Vector2(M.px(M.NORMAL),M.px(M.TOOL))
    _close.add_theme_font_override("font",_font(M.metric(M.STRONG)))
    _close.add_theme_font_size_override("font_size",M.px(M.SMALL))
    _close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    _close.pressed.connect(get_tree().quit)
    _stack.add_child(_close)
    _apply_palette()
    _close.grab_focus()


func finish() -> void:
    progress(L10n.text("Ready"),1.)
    var duration := Config.number("ui.loading","fade_seconds",.24,0.,2.)
    duration *= Config.number("ui.motion","duration_scale",1.,0.,4.)
    if duration > 0.:
        var fade := create_tween()
        fade.tween_property(_veil,"modulate:a",0.,duration).set_trans(Tween.TRANS_SINE)
        await fade.finished
    hide()
    await RenderingServer.frame_post_draw
    await get_tree().process_frame
    queue_free()


func _label(text: String, px: int, weight: int) -> Label:
    var label := Label.new()
    label.add_theme_font_override("font",_font(weight))
    label.add_theme_font_size_override("font_size",px)
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    label.text = text
    _stack.add_child(label)
    return label


func _font(weight: int) -> FontVariation:
    var font := FontVariation.new()
    font.base_font = BASE_FONT
    font.fallbacks = [L10n.cjk_font(weight)]
    font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):weight}
    return font


func _apply_palette() -> void:
    _veil.color = _color("background",&"loading.background")
    _layout()
    _status.add_theme_color_override("font_color",_color("message_color",&"loading.message"))
    _bar.add_theme_stylebox_override("background",_plate(_color("track_color",&"loading.track"),M.px(M.R_TRACK)))
    _bar.add_theme_stylebox_override("fill",_plate(_color("progress_color",&"loading.progress"),M.px(M.R_TRACK)))
    if not is_instance_valid(_close): return
    for state: String in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
        var style := _plate(Palette.resolve(StringName("loading.close_" + state)),M.px(M.R_SMALL))
        if state == "focus":
            style.set_border_width_all(M.px(M.FOCUS))
            style.border_color = Palette.resolve(&"loading.close_focus_border")
        _close.add_theme_stylebox_override(state,style)
        var text := Palette.resolve(StringName("loading.close_" + state + "_text"))
        _close.add_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color",text)


func _read_palette() -> void:
    if not get_parent().has_method("apply_settings"):
        Palette.apply(Config.text("preferences.display","app_theme","dark",Palette.MODES))
    _apply_palette()


func _color(legacy: String, paint: StringName) -> Color:
    var saved: Variant = Config.color_value("ui.loading",legacy)
    return saved if saved is Color else Palette.resolve(paint)


func _plate(color: Color, radius: int) -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color = color
    style.set_corner_radius_all(radius)
    return style
