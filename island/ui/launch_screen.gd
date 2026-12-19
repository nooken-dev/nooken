extends CanvasLayer
## This screen can draw before the island's scripts and their assets are loaded.
const BASE_FONT := preload("res://art/fonts/Nunito.ttf")
const Config := preload("res://config/game_config.gd")
const PAPER := Color("f4efe1")
const SOFT := Color("a8c1b9")
const TRACK := Color("365954")
const FILL := Color("b7d5b7")

var _veil: ColorRect
var _stack: VBoxContainer
var _status: Label
var _bar: ProgressBar


func _ready() -> void:
    name = "LaunchScreen"
    layer = 60
    _veil = ColorRect.new()
    var background: Color = ProjectSettings.get_setting("application/boot_splash/bg_color")
    _veil.color = Config.color("ui.loading","background",background)
    add_child(_veil)
    _veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

    var center := CenterContainer.new()
    _veil.add_child(center)
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _stack = VBoxContainer.new()
    _stack.custom_minimum_size.x = Config.integer("ui.loading","message_width_px",280,160,550)
    _stack.add_theme_constant_override("separation",12)
    center.add_child(_stack)

    var title_size := Config.integer("ui.loading","title_size_px",36,22,64)
    _label("Puffin Bay",title_size,820,Config.color("ui.loading","title_color",PAPER))
    _bar = ProgressBar.new()
    _bar.custom_minimum_size = Vector2(192.,4.)
    _bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    _bar.max_value = 1.
    _bar.step = 0.
    _bar.show_percentage = false
    _bar.add_theme_stylebox_override("background",_plate(Config.color("ui.loading","track_color",TRACK),2))
    _bar.add_theme_stylebox_override("fill",_plate(Config.color("ui.loading","progress_color",FILL),2))
    _stack.add_child(_bar)
    var status_size := Config.integer("ui.loading","message_size_px",15,12,28)
    _status = _label("Loading game resources…",status_size,650,Config.color("ui.loading","message_color",SOFT))
    _status.name = "LoadingStage"
    _status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func progress(text: String, fraction: float) -> void:
    _status.text = text
    _bar.value = maxf(_bar.value,fraction)


func failed(message: String) -> void:
    _status.text = message
    _bar.hide()
    var close := Button.new()
    close.text = "Close"
    close.custom_minimum_size = Vector2(104.,38.)
    close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    close.pressed.connect(get_tree().quit)
    _stack.add_child(close)
    close.grab_focus()


func finish() -> void:
    progress("Ready",1.)
    var duration := Config.number("ui.loading","fade_seconds",.24,0.,2.)
    duration *= Config.number("ui.motion","duration_scale",1.,0.,4.)
    if duration > 0.:
        var fade := create_tween()
        fade.tween_property(_veil,"modulate:a",0.,duration).set_trans(Tween.TRANS_SINE)
        await fade.finished
    queue_free()


func _label(text: String, px: int, weight: int, color: Color) -> Label:
    var label := Label.new()
    var font := FontVariation.new()
    font.base_font = BASE_FONT
    font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):weight}
    label.add_theme_font_override("font",font)
    label.add_theme_font_size_override("font_size",px)
    label.add_theme_color_override("font_color",color)
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    label.text = text
    _stack.add_child(label)
    return label


func _plate(color: Color, radius: int) -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color = color
    style.set_corner_radius_all(radius)
    return style
