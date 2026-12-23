extends VBoxContainer
## Anchored color editor. Linear RGB triples keep their exact unedited components.
## Palette literals can additionally edit opacity in bytes or as a percentage.
const U := preload("res://ui/paint.gd")

signal picked(value: Variant)
signal dismissed

class Swatch extends TextureRect:
    var color := Color.TRANSPARENT:
        set(value):
            if color == value: return
            color = value
            _paint()

    func _ready() -> void:
        expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        resized.connect(_paint)
        U.watch_palette(self,_paint)
        _paint()

    # Use the same antialiased disc for a Button icon and a live preview.
    # Composite transparency over the checkerboard inside the circle only.
    static func disc(value: Color, side := U.px(U.ICON_MD)) -> Texture2D:
        var bitmap := Image.create(side,side,false,Image.FORMAT_RGBA8)
        var radius := side*.5
        var light := U.background(U.WHITE).blend(value)
        var dark := U.background(U.SOFT).blend(value)
        var rim := U.foreground(U.INK)
        var line := U.px(U.RULE)
        for y in side:
            for x in side:
                var depth := radius-Vector2(x+.5-radius,y+.5-radius).length()
                if depth <= -.5: continue
                var tint := light if (floori(x*4./side)+floori(y*4./side))%2 else dark
                tint = tint.lerp(rim,clampf(line+.5-depth,0.,1.)*.48)
                bitmap.set_pixel(x,y,Color(tint,clampf(depth+.5,0.,1.)))
        return ImageTexture.create_from_image(bitmap)

    func _paint() -> void:
        var side := floori(minf(size.x,size.y))
        if side>0: texture = disc(color,side)


# Keep the spectrum and the two slider tracks inside the same rounded masks.
class Ramp:
    static func mask(parent: Control, radius: StringName) -> Panel:
        var surface := U.panel(parent,U.WHITE,radius)
        U.fill(surface)
        surface.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
        surface.show_behind_parent = true
        return surface

    static func layer(surface: Panel, colors: PackedColorArray, direction := Vector2.RIGHT) -> Gradient:
        var texture := GradientTexture2D.new()
        texture.fill_to = direction
        texture.gradient = Gradient.new()
        var offsets := PackedFloat32Array()
        for i in colors.size(): offsets.append(float(i)/(colors.size()-1))
        texture.gradient.offsets = offsets
        texture.gradient.colors = colors
        var view := U.texture(surface,texture,0.)
        view.stretch_mode = TextureRect.STRETCH_SCALE
        U.fill(view)
        return texture.gradient

    static func checks(canvas: Control) -> void:
        var side := U.px(U.SNUG)
        for x in ceili(canvas.size.x/side):
            canvas.draw_rect(Rect2(x*side,(x%2)*side,side,side),U.background(U.SOFT))


class Spectrum extends Control:
    signal selected(saturation: float, brightness: float)
    var hue := 0.0
    var saturation := 0.0
    var brightness := 1.0
    var _hue: Gradient

    func _ready() -> void:
        U.watch_draw(self)
        focus_mode = Control.FOCUS_ALL
        mouse_default_cursor_shape = Control.CURSOR_CROSS
        accessibility_name = "Saturation and brightness. Use the arrow keys to adjust."
        U.min_height(self,U.EDIT_SHORT)
        var surface := Ramp.mask(self,U.R_SMALL)
        _hue = Ramp.layer(surface,[Color.WHITE,Color.RED])
        Ramp.layer(surface,[Color(0,0,0,0),Color.BLACK],Vector2.DOWN)
        focus_entered.connect(queue_redraw)
        focus_exited.connect(queue_redraw)

    func update_color(h: float, s: float, v: float) -> void:
        hue = h
        saturation = s
        brightness = v
        _hue.set_color(1,Color.from_hsv(hue,1,1))
        queue_redraw()

    func _draw() -> void:
        var rect := Rect2(Vector2.ZERO,size)
        var line := U.px(U.FOCUS)
        var edge := &"button_focus" if has_focus() else U.CONTROL_OUTLINE
        draw_style_box(U.plate(U.CLEAR,U.R_SMALL,0,0,0,edge,U.FOCUS,false),rect)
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
var _alpha_ramp: Gradient
var _preview: Swatch
var _hex: LineEdit
var _error: Label
var _apply: Button
var _channels: Array[LineEdit] = []
var _linear := false
var _popup := Popover.new()


# Keep overlays in the editor's theme and lifetime, outside the scrolling
# rows' minimum size. Only the picker blocks interaction with the list.
class Popover extends Control:
    var anchor: Control
    var panel: PanelContainer
    var clip: ScrollContainer
    var _content: Control

    func open(editor: Control, target: Control, content: Control, blocking: bool) -> void:
        anchor = target
        _content = content
        top_level = true
        mouse_filter = MOUSE_FILTER_STOP if blocking else MOUSE_FILTER_IGNORE
        editor.add_child(self)
        U.fill(self)
        panel = U.sheet(self,U.PAPER,U.R_GROUP,U.MD,U.LG)
        panel.mouse_filter = MOUSE_FILTER_STOP
        clip = U.scroll(panel)
        var inset := U.pad(clip,U.SNUG,U.SNUG)
        U.stretch(inset)
        inset.add_child(content)
        resized.connect(_place)
        content.minimum_size_changed.connect(_place)
        anchor.item_rect_changed.connect(_place)
        _place()
        # The content finishes measuring after insertion. Fade without
        # tweening a stale position over the final anchor placement.
        if blocking:
            panel.modulate.a = 0.
            U.motion(panel,func(value: float): panel.modulate.a = value,0.,1.,.14,U.EXPO)

    func _place() -> void:
        if not is_instance_valid(anchor) or not is_inside_tree(): return
        var bounds := get_viewport_rect().grow(-U.px(U.LG))
        var gap := U.px(U.SM)
        var trigger := anchor.get_global_rect()
        var height := _content.get_combined_minimum_size().y + 2*(U.px(U.LG)+U.px(U.SNUG))
        panel.size = Vector2(U.px(U.LIMIT)+U.px(U.XXL),height).min(bounds.size)
        var extent := panel.size
        var at := Vector2(trigger.get_center().x-extent.x*.5,trigger.position.y-gap-extent.y)
        if at.y < bounds.position.y:
            at.y = trigger.end.y+gap
            if at.y+extent.y > bounds.end.y:
                at.y = trigger.get_center().y-extent.y*.5
                if trigger.end.x+gap+extent.x <= bounds.end.x: at.x = trigger.end.x+gap
                elif trigger.position.x-gap-extent.x >= bounds.position.x: at.x = trigger.position.x-gap-extent.x
        panel.position = at.clamp(bounds.position,bounds.end-extent).round()

    func close() -> void:
        hide()
        queue_free()


static func swatch(parent: Control, label: String, action: Callable, color: Color, height: StringName) -> Button:
    var button := U.round_btn(parent,"",label,action,height)
    var result := Swatch.new()
    result.name = "Chip"
    result.color = color
    result.mouse_filter = Control.MOUSE_FILTER_IGNORE
    button.add_child(result)
    U.fill(result,U.SNUG)
    return button


func present(owner_view: Control, anchor: Button, key: String, original: Variant, current: Color) -> void:
    _popup.name = "ColorPopover"
    _popup.open(owner_view,anchor,self,true)
    _popup.gui_input.connect(_outside)
    _build(key,original,current)
    _spectrum.grab_focus.call_deferred()


func _outside(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
        _popup.accept_event()
        dismissed.emit()


func close() -> void:
    _popup.close()


func _build(key: String, original: Variant, current: Color) -> void:
    _source = original
    _initial = current
    _linear = original is Array
    _color = current
    U.separation(self,U.SM)
    var title := U.row(self,U.SM)
    U.trim(U.txt(title,key,U.BODY,U.PINE,U.HEAVY))
    var cancel := U.round_btn(title,"close",L10n.text("Cancel color"),dismissed.emit,U.COMPACT)
    _spectrum = Spectrum.new()
    _spectrum.name = "Spectrum"
    add_child(_spectrum)
    _spectrum.selected.connect(func(s: float,v: float):
        _color = Color.from_hsv(_hue.value/360.,s,v,_color.a)
        _sync()
    )
    _hue = _slider("Hue",L10n.text("Hue"),360)
    _hue.value_changed.connect(func(h: float):
        _color = Color.from_hsv(h/360.,_spectrum.saturation,_spectrum.brightness,_color.a)
        _sync()
    )
    if not _linear:
        _opacity = _slider("Alpha",L10n.text("Opacity"),255)
        _opacity.value_changed.connect(func(a: float):
            _color.a8 = roundi(a)
            _sync()
        )
    var count := 3 if _linear else 4
    var channels := U.grid(self,count,U.SM)
    for i in count:
        var cell := U.col(channels,U.XXS)
        U.stretch(cell)
        var label := [L10n.text("Red"),L10n.text("Green"),L10n.text("Blue"),L10n.text("Alpha")][i] as String
        U.txt(cell,label.left(1),U.CAPTION,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
        var field := U.input(cell,"0","",U.COMPACT)
        field.name = "Byte"+label
        field.accessibility_name = label+L10n.text(" from 0 to 255")
        field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
        field.clear_button_enabled = false
        field.max_length = 3
        # Four equally sized cells share the available width.
        field.add_theme_constant_override("minimum_character_width",0)
        field.alignment = HORIZONTAL_ALIGNMENT_CENTER
        U.interface_text(field)
        _channels.append(field)
        field.text_changed.connect(_channel_edit.bind(i))
    var preview := U.row(self,U.SM)
    swatch(preview,L10n.text("Restore opening color"),_restore,_initial,U.TOOL)
    var after := swatch(preview,L10n.text("New color"),Callable(),_color,U.TOOL)
    after.disabled = true
    _preview = after.get_node("Chip")
    _hex = U.input(preview,L10n.text("Hex color"),"",U.TOOL)
    _hex.name = "ColorHex"
    _hex.accessibility_name = L10n.text("Hex color")
    _hex.max_length = 7 if _linear else 9
    _hex.clear_button_enabled = false
    U.interface_text(_hex)
    _hex.text_changed.connect(_hex_edit)
    _error = U.wrap(U.txt(self,"",U.CAPTION,&"settings.destructive_text"))
    var actions := U.row(self,U.SM,BoxContainer.ALIGNMENT_END)
    U.button(actions,L10n.text("Cancel"),dismissed.emit,U.CANCEL_FILL,U.ACTIVE_INK,"",U.TOOL).name = "ColorCancel"
    _apply = U.button(actions,L10n.text("Use color"),_choose,U.PINE,U.WHITE,"check",U.TOOL)
    _apply.name = "ColorApply"
    cancel.focus_previous = cancel.get_path_to(_apply)
    _apply.focus_next = _apply.get_path_to(cancel)
    _sync(null,true)


func _slider(id: String, label: String, maximum: int) -> HSlider:
    var section := U.col(self,0)
    var bar := U.row(section,U.SM)
    U.stretch(U.txt(bar,label,U.SMALL,U.INK,U.HEAVY))
    var slider := HSlider.new()
    slider.name = id
    slider.max_value = maximum
    slider.step = 1.
    slider.accessibility_name = label
    slider.scrollable = false
    section.add_child(slider)
    U.min_height(slider,U.COMPACT)
    U.stretch(slider)
    U.txt(bar,"",U.CAPTION,U.PINE,U.HEAVY,HORIZONTAL_ALIGNMENT_RIGHT).name = "Output"
    bar.name = "Readout"
    U.style_slider(slider)
    var surface := Ramp.mask(slider,U.R_CHIP)
    surface.anchor_top = .5
    surface.anchor_bottom = .5
    U.bind_appearance(surface,^"offset_top",func(): return -U.px(U.SNUG))
    U.bind_appearance(surface,^"offset_bottom",U.px.bind(U.SNUG))
    if id=="Hue":
        var colors := PackedColorArray()
        for i in 7: colors.append(Color.from_hsv(i/6.,1.,1.))
        Ramp.layer(surface,colors)
    else:
        var checks := U.layer(surface)
        checks.draw.connect(Ramp.checks.bind(checks))
        U.watch_draw(checks)
        _alpha_ramp = Ramp.layer(surface,[Color.TRANSPARENT,Color.WHITE])
    slider.add_theme_stylebox_override("slider",U.plate(U.CLEAR,U.R_CHIP,0,U.SNUG,0,U.CONTROL_OUTLINE,U.RULE))
    for state in ["grabber_area","grabber_area_highlight"]:
        slider.add_theme_stylebox_override(state,StyleBoxEmpty.new())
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
    _hue.get_parent().get_node("Readout/Output").text = "%d°" % roundi(_hue.value)
    if _opacity:
        _opacity.set_value_no_signal(_color.a8)
        _alpha_ramp.colors = PackedColorArray([Color(_color,0.),Color(_color,1.)])
        _opacity.get_parent().get_node("Readout/Output").text = "%d%%" % roundi(_color.a*100.)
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
