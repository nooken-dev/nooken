extends Control

signal dismiss_requested

const U := preload("res://ui/paint.gd")

var _panel: PanelContainer
var _rows: GridContainer
var _pager: HBoxContainer
var _previous: Button
var _next: Button
var _page_text: Label
var _buttons: Array[Button] = []
var _per_page := 1
var _page := 0
var _room: Rect2
var _anchor: Rect2
var _top := true
var _right := true


func open_at(anchor: Button, corner: String, alignment: String, ids: Array, build: Callable) -> void:
    U.fill(self)
    _top = corner == "top"
    _right = alignment != "left"
    var inset := U.px(U.MD)
    _room = Rect2(Vector2.ZERO,size).grow(-inset)
    _anchor = Rect2(anchor.global_position - global_position,anchor.size)
    var title := "%s HUD shortcuts" % corner.capitalize()
    _panel = U.sheet(self,U.PAPER,U.R_FRAME,U.MD,U.MD)
    _panel.name = "HudOverflowList"
    _panel.accessibility_name = title
    var body := U.col(_panel,U.SM)
    var heading := U.txt(body,title,U.BODY,U.INK,U.HEAVY)
    _rows = U.grid(body,1,U.XS)
    var gap := _rows.get_theme_constant("h_separation")
    var padding := _panel.get_theme_stylebox("panel").get_minimum_size()
    var width := minf(U.px(U.PICKER),_room.size.x - padding.x)
    var row_height := 0.
    for id: String in ids:
        var button: Button = build.call(_rows,id,width)
        button.custom_minimum_size.x = width
        row_height = maxf(row_height,button.get_combined_minimum_size().y)
        _buttons.append(button)

    var row_gap := _rows.get_theme_constant("v_separation")
    var separation := body.get_theme_constant("separation")
    var available := _room.size - padding - Vector2(0.,heading.get_combined_minimum_size().y + separation)
    var max_columns := maxi(1,floori((available.x + gap) / (width + gap)))
    var rows := maxi(1,floori((available.y + row_gap) / (row_height + row_gap)))
    _rows.columns = clampi(ceili(ids.size() / float(rows)),1,max_columns)
    _per_page = rows * _rows.columns
    if ids.size() > _per_page:
        _pager = U.row(body,U.SM,BoxContainer.ALIGNMENT_CENTER)
        _previous = U.round_btn(_pager,"left","Previous page",_show_page.bind(-1),U.TOOL)
        _page_text = U.txt(_pager,"",U.SMALL,U.INK,U.STRONG)
        _next = U.round_btn(_pager,"right","Next page",_show_page.bind(1),U.TOOL)
        available.y -= _pager.get_combined_minimum_size().y + separation
        rows = maxi(1,floori((available.y + row_gap) / (row_height + row_gap)))
        _per_page = rows * _rows.columns
    _show_page(0)
    U.pop(_panel,Vector2.ZERO)


func _show_page(step: int) -> void:
    var pages := ceili(_buttons.size() / float(_per_page))
    _page = clampi(_page + step,0,pages - 1)
    var first := _page * _per_page
    var last := mini(first + _per_page,_buttons.size())
    var focus: Array[Button] = []
    for i in _buttons.size():
        var button := _buttons[i]
        button.visible = i >= first and i < last
        if button.visible: focus.append(button)
    if _pager:
        _page_text.text = "%d / %d" % [_page + 1,pages]
        _previous.disabled = _page == 0
        _next.disabled = _page + 1 >= pages
        for button: Button in [_previous,_next]:
            if not button.disabled: focus.append(button)
    for i in focus.size():
        var button := focus[i]
        var before := button.get_path_to(focus[posmod(i - 1,focus.size())])
        var after := button.get_path_to(focus[(i + 1) % focus.size()])
        button.focus_previous = before
        button.focus_next = after
        button.focus_neighbor_left = before
        button.focus_neighbor_right = after
        button.focus_neighbor_top = button.get_path_to(focus[posmod(i - _rows.columns,focus.size())])
        button.focus_neighbor_bottom = button.get_path_to(focus[(i + _rows.columns) % focus.size()])
    focus[0].grab_focus()

    var gap := U.px(U.SM)
    var panel_size := _panel.get_combined_minimum_size()
    var x := _anchor.position.x - gap - panel_size.x if _right else _anchor.end.x + gap
    var y := _anchor.position.y if _top else _anchor.end.y - panel_size.y
    var point := Vector2(x,y).clamp(_room.position,(_room.end - panel_size).max(_room.position))
    U.anchor(_panel,Control.PRESET_TOP_LEFT,panel_size,point)


func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
        accept_event()
        dismiss_requested.emit()
