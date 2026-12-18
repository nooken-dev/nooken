extends HBoxContainer
## Upload a finished print. Only the dimensions and crop belong to the stand.
const U := preload("res://ui/paint.gd")
const Kit := preload("res://meeting/kit.gd")
const Art := preload("res://meeting/artwork.gd")
const FITS := {"contain":"Fit", "cover":"Fill", "stretch":"Stretch"}

var _room
var _item: Dictionary
var _data: Dictionary
var _frame := AspectRatioContainer.new()
var _width: SpinBox
var _height: SpinBox
var _upload: Button
var _save: Button
var _match: Button
var _info: Label
var _choices := {}
var _image_size := Vector2.ZERO

func setup(room, item: Dictionary, bar: Control, save: Callable) -> void:
    _room = room
    _item = item
    _data = item.get("meeting",{}).duplicate(true)
    _save = U.button(bar,"Save banner",save.bind(item,_data),U.PINE,U.WHITE,"check")
    _save.name = "SavePrint"
    add_theme_constant_override("separation",16)
    var stage := U.sheet(self,Color("17373a"),18,26,26,0)
    U.stretch(stage,true)
    stage.add_child(_frame)
    var panel := U.col(U.sheet(self,U.WHITE,18,21,24,0),12)
    panel.custom_minimum_size.x = 300
    U.txt(panel,"Artwork",22)
    _upload = U.button(panel,"Upload image",_pick,U.MINT,U.DARK,"upload")
    _upload.name = "BannerUpload"
    _info = U.txt(panel,"",16,U.SOFT)
    U.wrap(_info)
    U.txt(panel,"Print size",20)
    var dimensions := U.row(panel,12)
    var face := Kit.banner_face(_data)
    _width = _measure(dimensions,"Width",face.x,5.28)
    _height = _measure(dimensions,"Height",face.y,3.52)
    _match = U.button(panel,"Match image proportions",_proportions,U.FOG,U.INK,"",42,10,14,16)
    _match.name = "BannerProportions"
    U.txt(panel,"Image fit",20)
    var fit := U.row(panel,6)
    for mode: String in FITS:
        var button := U.button(fit,FITS[mode],_choose.bind(mode),U.FOG,U.INK,"",40,10,14,16)
        button.name = "Banner" + FITS[mode]
        button.toggle_mode = true
        button.add_theme_stylebox_override("pressed",U.plate(U.MINT,14,10,0))
        button.add_theme_stylebox_override("hover_pressed",U.plate(U.MINT,14,10,0))
        U.stretch(button)
        _choices[mode] = button
    _refresh()

func _measure(parent: Control, label: String, value: float, maximum: float) -> SpinBox:
    var field := U.col(parent,4)
    U.stretch(field)
    U.txt(field,label,16,U.SOFT)
    var measure := SpinBox.new()
    measure.name = "Banner" + label
    measure.min_value = .4
    measure.max_value = maximum
    measure.step = .01
    measure.value = value
    measure.suffix = "m"
    measure.custom_minimum_size = Vector2(136,44)
    var edit := measure.get_line_edit()
    edit.add_theme_font_override("font",U.font(780))
    edit.add_theme_font_size_override("font_size",18)
    edit.add_theme_color_override("font_color",U.INK)
    edit.add_theme_color_override("caret_color",U.PINE)
    edit.add_theme_stylebox_override("normal",U.plate(U.FOG,13,12,4))
    edit.add_theme_stylebox_override("focus",U.plate(U.CLEAR,13,12,4,0,U.TEAL,2))
    field.add_child(measure)
    measure.value_changed.connect(_resize.unbind(1))
    return measure

func _resize() -> void:
    _data.width = _width.value
    _data.height = _height.value
    _frame.ratio = Kit.banner_face(_data).aspect()

func _proportions() -> void:
    var aspect := _image_size.aspect()
    var width := clampf(_width.value,maxf(.4,.4 * aspect),minf(5.28,3.52 * aspect))
    _width.value = width
    _height.value = width / aspect

func _choose(mode: String) -> void:
    _data.fit = mode
    _refresh()

func _refresh() -> void:
    _frame.ratio = Kit.banner_face(_data).aspect()
    for child in _frame.get_children():
        _frame.remove_child(child)
        child.queue_free()
    var print_view = _room.artwork(_item.kind,_data,0)
    _frame.add_child(print_view)
    _image_size = print_view.image_size()
    var has_art := _image_size.x > 0
    _upload.text = "Replace image" if has_art else "Upload image"
    _info.text = ("%d × %d px" % [_image_size.x,_image_size.y] if has_art
        else "SVG up to 512 KiB or PNG, JPEG and WebP up to 4 MiB")
    _match.disabled = not has_art or _image_size.aspect() < .4/3.52 or _image_size.aspect() > 5.28/.4
    for key: String in _choices:
        _choices[key].disabled = not has_art
        _choices[key].set_pressed_no_signal(key == _data.get("fit","contain"))

func _pick() -> void:
    _room.app.file_dialog(FileDialog.FILE_MODE_OPEN_FILE,"Choose banner artwork",_load_file,"",
        PackedStringArray(["*.svg,*.png,*.jpg,*.jpeg,*.webp ; Banner artwork"]))

func _load_file(path: String) -> void:
    var file := FileAccess.open(path,FileAccess.READ)
    var svg := path.get_extension().to_lower() == "svg"
    if not file or file.get_length() <= 0 or file.get_length() > (Art.MAX_SVG if svg else 4194304):
        _room.app.toast("Choose a readable SVG up to 512 KiB or an image up to 4 MiB.","help")
        return
    var payload := {"svg":file.get_as_text()} if svg else {"data":Marshalls.raw_to_base64(file.get_buffer(file.get_length()))}
    _upload.disabled = true
    _save.disabled = true
    _upload.text = "Loading…"
    _room.app.service.request("meeting_art",payload,_loaded)

func _loaded(result: Dictionary) -> void:
    if not is_inside_tree() or _room.app.mode != "meeting" or _room.app.args.get("id") != _item.id: return
    _upload.disabled = false
    _save.disabled = false
    if result.has("error"):
        _room.app.toast(result.error,"help")
    else:
        _data.erase("shared_image")
        _data.image = result.asset
    _refresh()
