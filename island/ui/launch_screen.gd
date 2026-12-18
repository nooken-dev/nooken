extends CanvasLayer
## This screen can draw before the island's scripts and their assets are loaded.
const BASE_FONT := preload("res://art/fonts/Nunito.ttf")
const SCENERY := preload("res://views/bay.jpg")
const CREST := preload("res://badges/game.svg")
const PAPER := Color("fff9e9")
const BAY := Color("125b59")
const INK := Color("214743")
const SOFT := Color("59746c")

var _veil: ColorRect
var _card: Panel
var _art: TextureRect
var _stack: VBoxContainer
var _status: Label
var _bar: ProgressBar


func _ready() -> void:
    name = "LaunchScreen"
    layer = 60
    _veil = ColorRect.new()
    _veil.color = BAY
    add_child(_veil)
    _veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _card = Panel.new()
    _card.add_theme_stylebox_override("panel",_plate(PAPER,34))
    _veil.add_child(_card)
    _stack = VBoxContainer.new()
    _stack.add_theme_constant_override("separation",11)
    _stack.alignment = BoxContainer.ALIGNMENT_CENTER
    _card.add_child(_stack)

    var crest := TextureRect.new()
    crest.texture = CREST
    crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    crest.custom_minimum_size = Vector2(84,84)
    crest.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    _stack.add_child(crest)
    _label("Puffin Bay",56,950,INK)
    _status = _label("Loading game resources…",20,810,SOFT)
    _status.name = "LoadingStage"
    _status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _bar = ProgressBar.new()
    _bar.custom_minimum_size.y = 10.
    _bar.max_value = 1.
    _bar.step = 0.
    _bar.show_percentage = false
    _bar.add_theme_stylebox_override("background",_plate(Color("dce8db"),5))
    _bar.add_theme_stylebox_override("fill",_plate(Color("14816e"),5))
    _stack.add_child(_bar)

    var frame := Panel.new()
    frame.add_theme_stylebox_override("panel",_plate(BAY,24))
    frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
    _card.add_child(frame)
    _art = TextureRect.new()
    var view := AtlasTexture.new()
    view.atlas = SCENERY
    view.region = Rect2(0,0,SCENERY.get_width()*.5,SCENERY.get_height()/3.)
    view.filter_clip = true
    _art.texture = view
    _art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
    frame.add_child(_art)
    _art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _veil.resized.connect(_layout)
    _layout()


func _layout() -> void:
    var width := minf(1290.,_veil.size.x*.88)
    var height := minf(520.,_veil.size.y*.78)
    var inset := 19.
    var text_width := width*.34
    var gap := clampf(width*.038,22.,50.)
    _card.size = Vector2(width,height)
    _card.position = ((_veil.size-_card.size)*.5).round()
    _stack.position = Vector2(gap,inset)
    _stack.size = Vector2(text_width-gap,height-inset*2.)
    var frame: Control = _art.get_parent()
    frame.position = Vector2(text_width+inset,inset)
    frame.size = Vector2(width-text_width-inset*2.,height-inset*2.)


func progress(text: String, fraction: float) -> void:
    _status.text = text
    _bar.value = maxf(_bar.value,fraction)


func failed(message: String) -> void:
    _status.text = message
    _bar.hide()
    var close := Button.new()
    close.text = "Close"
    close.custom_minimum_size.y = 42.
    close.pressed.connect(get_tree().quit)
    _stack.add_child(close)
    close.grab_focus()


func finish() -> void:
    progress("Ready",1.)
    var fade := create_tween()
    fade.tween_property(_veil,"modulate:a",0.,.24).set_trans(Tween.TRANS_SINE)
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
    label.text = text
    _stack.add_child(label)
    return label


func _plate(color: Color, radius: int) -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color = color
    style.set_corner_radius_all(radius)
    return style
