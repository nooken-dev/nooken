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
    setup(app, L10n.text("Devices"), "", OWNERS.devices)
    if editing:
        # The extra form lives on the right. Do not push the directory down.
        _trail.visible = app.trail.size() > 1
        _parent.text = L10n.text("Device details")
    panel = U.sheet(self, U.PAPER, U.R_DIALOG, U.LG, U.XXL)
    panel.name = "DevicePanel"
    # Keep the ribbon, Landside mark and tab hints in front of both sheets.
    move_child(panel, sheet.get_index() + 1)
    _viewport = U.scroll(panel)
    _viewport.name = "DevicePanelScroll"
    _viewport.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
    var inset := U.pad(_viewport, U.SM, U.SNUG)
    U.stretch(inset, true)
    _stack = U.col(inset, U.LG)
    _back_row = U.row(_stack, U.MD)
    U.secondary(_back_row, L10n.text("Devices"), app.back, "back", U.TOOL).name = "BackToDevices"
    U.gap(_back_row)
    U.round_btn(_back_row, "close", L10n.text("Close menu"), app.close_all, U.ACTION)
    details = U.col(_stack, U.MD)
    details.name = "DeviceDetails"
    U.stretch(details, true)
    item_rect_changed.connect(arrange)
    get_parent().resized.connect(arrange)
    U.watch_palette(self, arrange)
    arrange()


func add_actions() -> void:
    actions = Layout.flow(body)
    actions.name = "DeviceActions"
    arrange()


func arrange() -> void:
    if not is_inside_tree(): return
    var space := U.px(U.SECTION)
    var available := companion_width()
    _compact = available < U.px(U.LIMIT) + U.px(U.PICKER)
    var showing: bool = _compact and (_editing or _state.get("detail_open", false))
    sheet.visible = not showing
    panel.visible = not _compact or showing
    _back_row.visible = showing
    panel.position = Vector2.ZERO if _compact else Vector2(size.x + space, 0.)
    panel.size = size if _compact else Vector2(available,size.y)


func reveal() -> void:
    var focus := get_viewport().gui_get_focus_owner()
    var keyboard := focus and focus.has_focus(true) and sheet.is_ancestor_of(focus)
    _state.detail_open = true
    _viewport.scroll_vertical = 0
    arrange()
    Motion.reveal(details,_app.db.settings.get("hud_animation"))
    if _compact and keyboard: _back_row.get_node("BackToDevices").grab_focus()


func return_to_list() -> bool:
    if not _compact or not panel.visible or _editing: return false
    _state.detail_open = false
    arrange()
    turn_page()
    return true
