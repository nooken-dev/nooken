extends VBoxContainer
## Inline color editor. Linear RGB triples keep their exact unedited components.
## Palette literals can additionally edit opacity in bytes or as a percentage.
const U := preload("res://ui/paint.gd")

signal picked(value: Variant)
signal dismissed

class Swatch extends Control:
    var color := Color.TRANSPARENT:
        set(value):
            color = value
            queue_redraw()

    func _draw() -> void:
        var chip := StyleBoxFlat.new()
        var tile := size/4.
        var radius := mini(U.px(U.R_SMALL),floori(minf(tile.x,tile.y)))
        if color.a < 1:
            var light := U.background(U.WHITE)
            var dark := U.background(U.SOFT)
            for y in 4:
                for x in 4:
                    chip.corner_radius_top_left = radius if x==0 and y==0 else 0
                    chip.corner_radius_top_right = radius if x==3 and y==0 else 0
                    chip.corner_radius_bottom_left = radius if x==0 and y==3 else 0
                    chip.corner_radius_bottom_right = radius if x==3 and y==3 else 0
                    chip.bg_color = light if (x+y)%2 else dark
                    draw_style_box(chip,Rect2(Vector2(x,y)*tile,tile))
        chip.set_corner_radius_all(radius)
        chip.bg_color = color
        draw_style_box(chip,Rect2(Vector2.ZERO,size))


class Spectrum extends Control:
    signal selected(saturation: float, brightness: float)
    var hue := 0.0
    var saturation := 0.0
    var brightness := 1.0
    var _hue := GradientTexture2D.new()
    var _shade := GradientTexture2D.new()

    func _ready() -> void:
        U.watch_draw(self)
        focus_mode = Control.FOCUS_ALL
        mouse_default_cursor_shape = Control.CURSOR_CROSS
        accessibility_name = "Saturation and brightness. Use the arrow keys to adjust."
        U.min_height(self,U.EDIT_SHORT)
        _hue.gradient = Gradient.new()
        _hue.fill_to = Vector2.RIGHT
        _shade.gradient = Gradient.new()
        _shade.fill_to = Vector2.DOWN
        _shade.gradient.colors = PackedColorArray([Color(0,0,0,0),Color.BLACK])
        focus_entered.connect(queue_redraw)
        focus_exited.connect(queue_redraw)

    func update_color(h: float, s: float, v: float) -> void:
        hue = h
        saturation = s
        brightness = v
        _hue.gradient.colors = PackedColorArray([Color.WHITE,Color.from_hsv(hue,1,1)])
        queue_redraw()

    func _draw() -> void:
        var rect := Rect2(Vector2.ZERO,size)
        draw_texture_rect(_hue,rect,false)
        draw_texture_rect(_shade,rect,false)
        var line := U.px(U.FOCUS)
        if has_focus(): draw_rect(rect.grow(line),U.foreground(&"button_focus"),false,line)
        var marker := size*Vector2(saturation,1.-brightness)
        draw_circle(marker,U.px(U.SNUG),Color.BLACK,false,line*2.,true)
        draw_circle(marker,U.px(U.SNUG),Color.WHITE,false,line,true)

    func _gui_input(event: InputEvent) -> void:
        if event is InputEventKey and event.pressed:
            var step := .1 if event.shift_pressed else .01
            var ds := 0.
            var dv := 0.
            match event.keycode:
                KEY_LEFT: ds = -step
                KEY_RIGHT: ds = step
                KEY_UP: dv = step
                KEY_DOWN: dv = -step
                _: return
            selected.emit(clampf(saturation+ds,0.,1.),clampf(brightness+dv,0.,1.))
            accept_event()
        elif (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed
                or event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT):
            grab_focus()
            var xy: Vector2 = (event.position / size).clamp(Vector2.ZERO,Vector2.ONE)
            selected.emit(xy.x,1.-xy.y)
            accept_event()


var _source: Variant
var _initial: Color
var _color: Color
var _spectrum: Spectrum
var _hue: HSlider
var _opacity: HSlider
var _preview: Swatch
var _hex: LineEdit
var _error: Label
var _apply: Button
var _channels: Array[LineEdit] = []
var _linear := false


static func swatch(parent: Control, label: String, action: Callable, color: Color, height: StringName) -> Button:
    var button := U.button(parent,"",action,U.FOG,U.INK,"",height,0,U.R_CONTROL)
    U.min_width(button,height)
    button.tooltip_text = label
    button.accessibility_name = label
    var result := Swatch.new()
    result.name = "Chip"
    result.color = color
    result.mouse_filter = Control.MOUSE_FILTER_IGNORE
    button.add_child(result)
    U.fill(result,U.SNUG)
    U.watch_draw(result)
    return button


func setup(original: Variant, current: Color, compact: bool) -> void:
    _source = original
    _initial = current
    _linear = original is Array
    _color = current
    U.separation(self,U.SM)
    _spectrum = Spectrum.new()
    _spectrum.name = "Spectrum"
    add_child(_spectrum)
    _spectrum.selected.connect(func(s: float,v: float):
        _color = Color.from_hsv(_hue.value/360.,s,v,_color.a)
        _sync()
    )
    _hue = _slider("Hue","Hue",360)
    _hue.value_changed.connect(func(h: float):
        _color = Color.from_hsv(h/360.,_spectrum.saturation,_spectrum.brightness,_color.a)
        _sync()
    )
    if not _linear:
        _opacity = _slider("Alpha","Opacity",255)
        _opacity.value_changed.connect(func(a: float):
            _color.a8 = roundi(a)
            _sync()
        )
    var count := 3 if _linear else 4
    var channels := U.grid(self,2 if compact and not _linear else count,U.SM)
    for i in count:
        var cell := U.col(channels,U.XXS)
        U.stretch(cell)
        var label := ["Red","Green","Blue","Alpha"][i] as String
        U.txt(cell,label,U.CAPTION,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
        var field := U.input(cell,"0","",U.COMPACT)
        field.name = "Byte"+label
        field.accessibility_name = label+" from 0 to 255"
        field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
        field.clear_button_enabled = false
        field.max_length = 3
        field.alignment = HORIZONTAL_ALIGNMENT_CENTER
        U.interface_text(field)
        _channels.append(field)
        field.text_changed.connect(_channel_edit.bind(i))
    var preview := U.row(self,U.SM)
    swatch(preview,"Restore opening color",_restore,_initial,U.TOOL)
    var after := swatch(preview,"New color",Callable(),_color,U.TOOL)
    after.disabled = true
    _preview = after.get_node("Chip")
    _hex = U.input(preview,"Hex color","",U.TOOL)
    _hex.name = "ColorHex"
    _hex.accessibility_name = "Hex color"
    _hex.max_length = 7 if _linear else 9
    _hex.clear_button_enabled = false
    U.interface_text(_hex)
    _hex.text_changed.connect(_hex_edit)
    _error = U.wrap(U.txt(self,"",U.CAPTION,&"settings.destructive_text"))
    var actions := U.row(self,U.SM,BoxContainer.ALIGNMENT_END)
    U.button(actions,"Cancel",dismissed.emit,U.FOG,U.INK,"",U.TOOL).name = "ColorCancel"
    _apply = U.button(actions,"Use color",_choose,U.PINE,U.WHITE,"check",U.TOOL)
    _apply.name = "ColorApply"
    _sync(null,true)


func _slider(id: String, label: String, maximum: int) -> HSlider:
    var bar := U.row(self,U.SM)
    U.txt(bar,label,U.SMALL,U.INK,U.HEAVY)
    var slider := HSlider.new()
    slider.name = id
    slider.max_value = maximum
    slider.step = 1.
    slider.accessibility_name = label
    slider.scrollable = false
    bar.add_child(slider)
    U.min_height(slider,U.COMPACT)
    U.stretch(slider)
    var number := U.txt(bar,"",U.CAPTION,U.PINE,U.HEAVY,HORIZONTAL_ALIGNMENT_RIGHT)
    number.name = "Output"
    U.min_width(number,U.HERO)
    return slider


func _restore() -> void:
    _color = _initial
    _sync(null,true)


func _sync(active: LineEdit = null, from_rgb := false) -> void:
    _error.visible = false
    _apply.disabled = false
    _preview.color = _color
    if from_rgb and _color.s > 0: _hue.set_value_no_signal(_color.h*360.)
    var saturation := _color.s if from_rgb or _color.v > 0. else _spectrum.saturation
    _spectrum.update_color(_hue.value/360.,saturation,_color.v)
    _hue.get_parent().get_node("Output").text = "%d°" % roundi(_hue.value)
    if _opacity:
        _opacity.set_value_no_signal(_color.a8)
        _opacity.get_parent().get_node("Output").text = "%d%%" % roundi(_color.a*100.)
    if active != _hex: _hex.text = "#"+_color.to_html(not _linear and _color.a8<255)
    for i in _channels.size():
        if _channels[i] != active:
            _channels[i].text = str(roundi(_color[i]*255.))


func _channel_edit(text: String, i: int) -> void:
    if not text.is_valid_int() or text.to_int()<0 or text.to_int()>255:
        _invalid("Use whole numbers from 0 to 255.")
        return
    _color[i] = text.to_int()/255.
    _sync(_channels[i],true)


func _hex_edit(text: String) -> void:
    var raw := text.trim_prefix("#")
    if (raw.length()!=6 and (_linear or raw.length()!=8)) or not Color.html_is_valid(text):
        _invalid("Use #RRGGBB." if _linear else "Use #RRGGBB or #RRGGBBAA.")
        return
    _color = Color.html(text)
    _sync(_hex,true)


func _invalid(reason: String) -> void:
    _error.text = reason
    _error.visible = true
    _apply.disabled = true


func _choose() -> void:
    if _color.is_equal_approx(_initial):
        picked.emit(_source)
    elif _linear:
        var triple: Array = _source.duplicate()
        var next := _color.srgb_to_linear()
        for i in 3:
            if not is_equal_approx(_color[i],_initial[i]):
                triple[i] = snappedf(next[i],.00001)
        picked.emit(triple)
    else:
        var with_alpha: bool = _color.a8 != 255 or _source.trim_prefix("#").length()==8
        picked.emit("#"+_color.to_html(with_alpha))
