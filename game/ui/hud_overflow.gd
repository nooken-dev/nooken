extends Control

signal dismiss_requested

const U := preload("res://ui/paint.gd")
const Motion := preload("res://ui/hud_motion.gd")

var _panel: PanelContainer
var _grid: GridContainer
var _pager: HBoxContainer
var _previous: Button
var _next: Button
var _page_text: Label
var _buttons: Array[Button] = []
var _cells: Array[Control] = []
var _per_page := 1
var _page := 0
var _room: Rect2
var _anchor: Rect2
var _top := true
var _right := true
var _entry: Tween


func open_at(anchor: Button, corner: String, alignment: String, ids: Array, build: Callable, animation: Variant) -> void:
    U.fill(self)
    _top = corner == "top"
    _right = alignment != "left"
    var inset := U.px(U.MD)
    _room = Rect2(Vector2.ZERO,size).grow(-inset)
    _anchor = Rect2(anchor.global_position - global_position,anchor.size)
    _panel = U.sheet(self,U.PAPER,U.R_FRAME,U.XL,U.XL)
    _panel.name = "HudOverflowGrid"
    _panel.accessibility_name = L10n.text("%s HUD shortcuts") % corner.capitalize()
    var body := U.col(_panel,U.SM)
    _grid = U.grid(body,1,U.SM)
    _grid.size_flags_horizontal = U.MID
    var gap := Vector2(_grid.get_theme_constant("h_separation"),_grid.get_theme_constant("v_separation"))
    var tile := Vector2(U.px(U.NORMAL),0.)
    var caption_height := 0.
    for id: String in ids:
        var slot := U.col(_grid)
        var button: Button = build.call(U.center(slot),id)
        tile = tile.max(button.get_combined_minimum_size())
        # Keep the caption inside the button's input hierarchy, so clicking
        # its name activates the same shortcut as clicking the artwork.
        var caption := U.txt(button,button.get_meta("shortcut_title"),U.SMALL,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
        tile.x = maxf(tile.x,minf(caption.get_combined_minimum_size().x,U.px(U.WIDE)))
        U.trim(caption)
        caption.name = "ShortcutLabel"
        caption.mouse_filter = MOUSE_FILTER_PASS
        caption.mouse_default_cursor_shape = CURSOR_POINTING_HAND
        caption_height = maxf(caption_height,caption.get_combined_minimum_size().y)
        button.gui_input.connect(_navigate.bind(button))
        _buttons.append(button)
        _cells.append(slot)
    var caption_y := tile.y * .5 + U.px(U.SM)
    var extent := tile + Vector2(0.,U.px(U.SM) + caption_height)
    for i in _buttons.size():
        var button := _buttons[i]
        button.get_parent().custom_minimum_size = tile
        _cells[i].custom_minimum_size = extent
        U.anchor(button.get_node("ShortcutLabel"),PRESET_CENTER,Vector2(tile.x,caption_height),
            Vector2(0.,caption_y + caption_height * .5))

    var available := _room.size - _panel.get_theme_stylebox("panel").get_minimum_size()
    var cell := extent + gap
    var max_columns := maxi(1,floori((available.x + gap.x) / cell.x))
    var rows := maxi(1,floori((available.y + gap.y) / cell.y))
    _grid.columns = clampi(maxi(ceili(sqrt(ids.size())),ceili(ids.size() / float(rows))),1,max_columns)
    _per_page = rows * _grid.columns
    if ids.size() > _per_page:
        _pager = U.row(body,U.SM,BoxContainer.ALIGNMENT_CENTER)
        _previous = U.round_btn(_pager,"left",L10n.text("Previous page"),_show_page.bind(-1),U.TOOL)
        _page_text = U.txt(_pager,"",U.SMALL,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
        U.min_width(_page_text,U.SHORT)
        _next = U.round_btn(_pager,"right",L10n.text("Next page"),_show_page.bind(1),U.TOOL)
        for button: Button in [_previous,_next]: button.gui_input.connect(_navigate.bind(button))
        available.y -= _pager.get_combined_minimum_size().y + body.get_theme_constant("separation")
        rows = maxi(1,floori((available.y + gap.y) / cell.y))
        _per_page = rows * _grid.columns
        # The last page may contain only one tile. Preserve the first page's
        # footprint so the panel and its paging controls stay under the pointer.
        _grid.custom_minimum_size = Vector2(_grid.columns,rows) * cell - gap
    _show_page(0)
    _entry = Motion.open_window(self,animation,_panel)


func dismiss(owner_layer: CanvasLayer, animation: Variant) -> void:
    if _entry and _entry.is_valid(): _entry.kill()
    Motion.close_window(owner_layer,self,_panel,animation)
    get_parent().remove_child(self)
    queue_free()


func _show_page(step: int) -> void:
    var pages := ceili(_buttons.size() / float(_per_page))
    _page = clampi(_page + step,0,pages - 1)
    var first := _page * _per_page
    var last := mini(first + _per_page,_buttons.size())
    var focus: Array[Button] = []
    for i in _buttons.size():
        var button := _buttons[i]
        var slot := _cells[i]
        slot.visible = i >= first and i < last
        if slot.visible: focus.append(button)
    var count := focus.size()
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
        if i >= count:
            button.focus_neighbor_top = button.get_path_to(focus[count - 1])
            button.focus_neighbor_bottom = button.get_path_to(focus[0])
            continue
        var column := i % _grid.columns
        var bottom := count - 1 - posmod(count - 1 - column,_grid.columns)
        var up := i - _grid.columns if i >= _grid.columns else bottom
        var down := i + _grid.columns if i + _grid.columns < count else column
        button.focus_neighbor_top = button.get_path_to(focus[up])
        button.focus_neighbor_bottom = button.get_path_to(focus[down])
    focus[0].grab_focus()

    var gap := U.px(U.SM)
    var panel_size := _panel.get_combined_minimum_size()
    var x := _anchor.position.x - gap - panel_size.x if _right else _anchor.end.x + gap
    var y := _anchor.position.y if _top else _anchor.end.y - panel_size.y
    var point := Vector2(x,y).clamp(_room.position,(_room.end - panel_size).max(_room.position))
    U.anchor(_panel,Control.PRESET_TOP_LEFT,panel_size,point)


func _navigate(event: InputEvent, button: Button) -> void:
    if not event is InputEventKey or not event.pressed or event.get_modifiers_mask(): return
    match event.keycode:
        KEY_HOME: _buttons[_page * _per_page].grab_focus()
        KEY_END: _buttons[mini((_page + 1) * _per_page,_buttons.size()) - 1].grab_focus()
        KEY_PAGEUP,KEY_PAGEDOWN:
            if not _pager: return
            _show_page(1 if event.keycode == KEY_PAGEDOWN else -1)
        _: return
    button.accept_event()


func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
        accept_event()
        dismiss_requested.emit()
