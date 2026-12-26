extends CanvasLayer
## This screen can draw before the island's scripts and their assets are loaded.
const BASE_FONT := preload("res://assets/art/fonts/Nunito.ttf")
const ILLUSTRATION := preload("res://assets/art/launch-island.png")
const M := preload("res://ui/metrics.gd")
const Config := preload("res://config/game_config.gd")
const Palette := preload("res://ui/palette.gd")

var _veil: ColorRect
var _stack: VBoxContainer
var _title: Label
var _status: Label
var _close: Button
var _bar: ProgressBar


func _enter_tree() -> void:
    Config.watch(self,[],_read_palette)
    if is_instance_valid(_veil): _apply_palette()


func _ready() -> void:
    name = "LaunchScreen"
    layer = 60
    _veil = ColorRect.new()
    add_child(_veil)
    _veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

    var center := CenterContainer.new()
    _veil.add_child(center)
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _stack = VBoxContainer.new()
    _stack.custom_minimum_size.x = Config.integer("ui.loading","message_width_px",280,160,550)
    _stack.add_theme_constant_override("separation",M.px(M.MD))
    center.add_child(_stack)

    var art := TextureRect.new()
    art.name = "LaunchIllustration"
    art.texture = ILLUSTRATION
    art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    var width := M.px(M.WIDGET_ILLUSTRATED_WIDTH)
    art.custom_minimum_size = Vector2(width, roundf(width / ILLUSTRATION.get_size().aspect()))
    art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    art.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _stack.add_child(art)

    var title_size := Config.integer("ui.loading","title_size_px",36,22,64)
    _title = _label(L10n.text("Landside"),M.scaled(title_size,"font"),M.metric(M.STRONG))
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


func progress(text: String, fraction: float) -> void:
    _status.text = text
    _bar.value = maxf(_bar.value,fraction)


func failed(message: String) -> void:
    _status.text = message
    _bar.hide()
    _close = Button.new()
    _close.text = L10n.text("Close")
    _close.custom_minimum_size = Vector2(M.px(M.NORMAL),M.px(M.TOOL))
    _close.add_theme_font_override("font",_title.get_theme_font("font"))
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
    var font := FontVariation.new()
    font.base_font = BASE_FONT
    font.fallbacks = [L10n.cjk_font(weight)]
    font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):weight}
    label.add_theme_font_override("font",font)
    label.add_theme_font_size_override("font_size",px)
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    label.text = text
    _stack.add_child(label)
    return label


func _apply_palette() -> void:
    _veil.color = _color("background",&"loading.background")
    _title.add_theme_color_override("font_color",_color("title_color",&"loading.title"))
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
