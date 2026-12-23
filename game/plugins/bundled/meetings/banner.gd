extends HBoxContainer
## Upload a finished print. Only the dimensions and crop belong to the stand.
const U := preload("res://ui/paint.gd")
const Kit := preload("res://plugins/bundled/meetings/kit.gd")
const Art := preload("res://plugins/bundled/meetings/artwork.gd")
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
    _save = U.button(bar,L10n.text("Save banner"),save.bind(item,_data),U.PINE,U.WHITE,"check")
    _save.name = "SavePrint"
    U.separation(self,U.LG)
    var stage := U.sheet(self,&"meeting.banner_backdrop",U.R_CONTROL,U.XXL,U.XXL)
    U.stretch(stage,true)
    stage.add_child(_frame)
    var panel := U.col(U.sheet(self,U.WHITE,U.R_CONTROL,U.XL,U.XXL),U.MD)
    panel.custom_minimum_size.x = 300
    U.txt(panel,L10n.text("Artwork"),U.LEAD)
    _upload = U.button(panel,L10n.text("Upload image"),_pick,U.MINT,U.DARK,"upload")
    _upload.name = "BannerUpload"
    _info = U.txt(panel,"",U.SMALL,U.SOFT)
    U.wrap(_info)
    U.txt(panel,L10n.text("Print size"),U.LEAD)
    var dimensions := U.row(panel)
    var face := Kit.banner_face(_data)
    _width = _measure(dimensions,L10n.text("Width"),face.x,5.28)
    _height = _measure(dimensions,L10n.text("Height"),face.y,3.52)
    _match = U.button(panel,L10n.text("Match image proportions"),_proportions,U.FOG,U.INK,"",U.TOOL)
    _match.name = "BannerProportions"
    U.txt(panel,L10n.text("Image fit"),U.LEAD)
    var fit := U.row(panel,U.SNUG)
    for mode: String in FITS:
        var button := U.button(fit,FITS[mode],_choose.bind(mode),U.FOG,U.INK,"",U.TOOL)
        button.name = "Banner" + FITS[mode]
        button.toggle_mode = true
        button.add_theme_stylebox_override("pressed",U.plate(U.MINT,U.R_SMALL,U.GAP,0))
        button.add_theme_stylebox_override("hover_pressed",U.plate(U.MINT,U.R_SMALL,U.GAP,0))
        U.stretch(button)
        _choices[mode] = button
    _refresh()

func _measure(parent: Control, label: String, value: float, maximum: float) -> SpinBox:
    var field := U.col(parent,U.XS)
    U.stretch(field)
    U.txt(field,label,U.SMALL,U.SOFT)
    var measure := SpinBox.new()
    measure.name = "Banner" + label
    measure.min_value = .4
    measure.max_value = maximum
    measure.step = .01
    measure.value = value
    measure.suffix = "m"
    measure.custom_minimum_size = Vector2(136,44)
    var edit := measure.get_line_edit()
    edit.add_theme_font_override("font",U.font(U.STRONG))
    U.type_size(edit, U.BODY)
    U.font_color(edit,U.INK)
    U.font_color(edit,U.PINE,&"caret_color")
    edit.add_theme_stylebox_override("normal",U.plate(U.FOG,U.R_SMALL,U.MD,U.XS))
    edit.add_theme_stylebox_override("focus",U.plate(U.CLEAR,U.R_SMALL,U.MD,U.XS,0,U.TEAL,U.FOCUS))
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
    _upload.text = L10n.text("Replace image") if has_art else L10n.text("Upload image")
    _info.text = (L10n.text("%d × %d px") % [_image_size.x,_image_size.y] if has_art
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
        _room.app.toast(L10n.text("Choose a readable SVG up to 512 KiB or an image up to 4 MiB."),"help")
        return
    var payload := {"svg":file.get_as_text()} if svg else {"data":Marshalls.raw_to_base64(file.get_buffer(file.get_length()))}
    _upload.disabled = true
    _save.disabled = true
    _upload.text = L10n.text("Loading…")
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
