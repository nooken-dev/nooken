extends Control
## A single sheet over the current work window. A transfer can replace the
## contents without a second backdrop, entrance or trip through the toolbar.
const U = preload("res://ui/paint.gd")

var _window: Control
var _source: Control
var _paper: PanelContainer

func open(ui, window: Control, tint: StringName) -> void:
    name = "WorkDialog"
    mouse_filter = Control.MOUSE_FILTER_STOP
    ui.overlay.add_child(self)
    U.fill(self)
    _window = window
    _source = get_viewport().gui_get_focus_owner()
    window.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
    window.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    U.fill(U.panel(self, tint, 0))
    var middle := U.center(self)
    U.fill(middle)
    _paper = U.sheet(middle, U.PAPER, U.R_DIALOG, U.XXL, U.XXL)
    U.min_width(_paper, U.BOOK_WIDTH)
    ui.open_popup(self, _paper)

func page() -> VBoxContainer:
    U.clear(_paper)
    return U.col(_paper, U.XL)

func dismiss(fallback: Control) -> void:
    get_parent().remove_child(self)
    queue_free()
    _window.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
    _window.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
    # The drawer rebuilds its destination and actions after a transfer. The
    # board can also replace its inspector in response to an inventory update.
    for target in [_source, fallback]:
        if is_instance_valid(target) and _window.is_ancestor_of(target) and target.is_visible_in_tree() and \
                target.get_focus_mode_with_override() != Control.FOCUS_NONE and not (target is BaseButton and target.disabled):
            target.grab_focus()
            return

func handles(event: InputEventKey) -> bool:
    # Don't let an island shortcut replace a confirmation with another page.
    if event.ctrl_pressed or event.meta_pressed:
        return not event.alt_pressed and event.keycode in [KEY_F, KEY_K, KEY_L, KEY_O]
    if event.keycode != KEY_TAB or event.alt_pressed:
        return false
    # Search results and transfer controls can change while the sheet is open.
    var choices := _paper.find_children("*", "Control", true, false).filter(func(c: Control):
        return c.is_visible_in_tree() and c.get_focus_mode_with_override() == Control.FOCUS_ALL and \
            not (c is BaseButton and c.disabled))
    if choices:
        var index := choices.find(get_viewport().gui_get_focus_owner())
        if index < 0 and event.shift_pressed: index = 0
        choices[posmod(index + (-1 if event.shift_pressed else 1), choices.size())].grab_focus()
    return true
