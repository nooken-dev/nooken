extends "res://ui/menu_book.gd"
## One persistent device directory, with a second sheet for the selected provider.
## Compact screens swap the two sheets without rebuilding either one.
const Layout := preload("res://ui/menu_layout.gd")

var panel: PanelContainer
var details: VBoxContainer
var actions: HFlowContainer
var _stack: VBoxContainer
var _back_row: HBoxContainer
var _viewport: ScrollContainer
var _state: Dictionary
var _editing := false
var _compact := false


func build(app, state: Dictionary, editing: bool) -> void:
    _state = state
    _editing = editing
    setup(app, "Devices")
    if editing:
        # The extra form lives on the right. Do not push the directory down.
        _trail.visible = app.trail.size() > 1
        _parent.text = "Device details"
    panel = U.sheet(self, U.PAPER, U.R_DIALOG, U.LG, U.XXL)
    panel.name = "DevicePanel"
    # Keep the ribbon, puffin and tab hints in front of both sheets.
    move_child(panel, sheet.get_index() + 1)
    _viewport = U.scroll(panel)
    _viewport.name = "DevicePanelScroll"
    _viewport.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
    var inset := U.pad(_viewport, U.SM, U.SNUG)
    U.stretch(inset, true)
    _stack = U.col(inset, U.LG)
    _back_row = U.row(_stack, U.MD)
    U.button(_back_row, "Devices", app.back, U.FACE, U.INK, "back", U.TOOL).name = "BackToDevices"
    U.gap(_back_row)
    U.round_btn(_back_row, "close", "Close menu", app.close_all, U.ACTION)
    details = U.col(_stack, U.MD)
    details.name = "DeviceDetails"
    U.stretch(details, true)
    item_rect_changed.connect(arrange)
    get_parent().resized.connect(arrange)
    U.watch_palette(self, arrange)
    arrange()


func add_actions() -> void:
    actions = Layout.flow(_stack)
    actions.name = "DeviceActions"
    arrange()


func arrange() -> void:
    if not is_inside_tree(): return
    var space := U.px(U.SECTION)
    _compact = position.x + size.x * 2. + space * 2. > get_parent_control().size.x
    var showing: bool = _compact and (_editing or _state.get("detail_open", false))
    sheet.visible = not showing
    panel.visible = not _compact or showing
    _back_row.visible = showing
    panel.position = Vector2.ZERO if _compact else Vector2(size.x + space, 0.)
    panel.size = size
    if actions:
        var holder := body if _compact and not showing else _stack
        if actions.get_parent() != holder: actions.reparent(holder, false)


func reveal() -> void:
    _state.detail_open = true
    _viewport.scroll_vertical = 0
    arrange()


func return_to_list() -> bool:
    if not _compact or not panel.visible or _editing: return false
    _state.detail_open = false
    arrange()
    return true
