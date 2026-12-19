extends RefCounted
## Theme the Godot widgets that draw their own menus, editing handles and scrollbars.
const Config := preload("res://config/game_config.gd")
const Palette := preload("res://ui/palette.gd")


static func install(theme: Theme, bind: Callable) -> void:
    var stock := ThemeDB.get_default_theme()
    for type in stock.get_type_list():
        for key in stock.get_color_list(type):
            var value := stock.get_color(key,type)
            bind.call(theme,NodePath(type+"/colors/"+key),_paint.bind(value,"widgets"))
        for key in stock.get_stylebox_list(type):
            var box := stock.get_stylebox(key,type)
            if box is StyleBoxFlat:
                var style := box.duplicate() as StyleBoxFlat
                bind.call(style,^"bg_color",_paint.bind(style.bg_color,"widgets"))
                bind.call(style,^"border_color",_paint.bind(style.border_color,"widgets"))
                bind.call(style,^"shadow_color",_paint.bind(style.shadow_color,"widgets"))
                theme.set_stylebox(key,type,style)
            elif box is StyleBoxLine:
                var line := box.duplicate() as StyleBoxLine
                bind.call(line,^"color",_paint.bind(line.color,"widgets"))
                theme.set_stylebox(key,type,line)
        for key in stock.get_icon_list(type):
            var icon := stock.get_icon(key,type).get_image()
            if not icon or icon.is_empty(): continue
            var original := _opaque_color(icon)
            bind.call(theme,NodePath(type+"/icons/"+key),_icon.bind(icon,original))


static func _paint(original: Color, group: String) -> Color:
    var table := Palette.section() + "." + group
    var key := "color_" + original.to_html()
    var value: Variant = Config.color_value(table,key)
    if not value is Color: value = Config.color_value(table,key,true)
    return value if value is Color else original


static func _opaque_color(image: Image) -> Color:
    var best := Color.TRANSPARENT
    for y in image.get_height():
        for x in image.get_width():
            var sample := image.get_pixel(x,y)
            if sample.a > best.a: best = sample
    return Color(best,1.)


static func _icon(source: Image, original: Color) -> ImageTexture:
    var tint := _paint(original,"widget_icons")
    if tint == original: return ImageTexture.create_from_image(source)
    var image := source.duplicate() as Image
    image.convert(Image.FORMAT_RGBA8)
    for y in image.get_height():
        for x in image.get_width():
            image.set_pixel(x,y,Color(tint,image.get_pixel(x,y).a * tint.a))
    return ImageTexture.create_from_image(image)
