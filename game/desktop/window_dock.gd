extends Control
## One dock follows the current computer across the island and flat app views.
const Apps = preload("res://desktop/linux_apps.gd")
const U = preload("res://ui/paint.gd")
const LayoutPicker = preload("res://desktop/layout_picker.gd")
const Motion = preload("res://ui/hud_motion.gd")
const Config = preload("res://config/game_config.gd")
const Items = preload("res://desktop/dock_items.gd")
const SECTION := "desktop.dock"
const EDGES := ["top", "bottom"]
const VISIBILITY_MODES := ["reserved", "overlay", "auto_hide"]
const MAX_WIDTH_FRACTION := .56
const TASK_LABEL_WIDTH := 126.
const REVEAL_EDGE := 8.
const HIDE_DELAY_MS := 450

class Shelf extends PanelContainer:
    var resting := Vector2.ZERO
    var phase := 1.
    var slides := true
    var tween: Tween

var space
var bar := Shelf.new()
var menu: PanelContainer
var audio := preload("res://desktop/sound_sources.gd").new()
var item_size := 42
var edge := "top"
var visibility_mode := "reserved"
var items: Array[String] = []
var _pad := 7
var _edge_margin := 18.
var _gap := 4
var _tool_icon := 24
var _app_icon := 32.
var _ink: Variant = U.config_color(SECTION, "background_color", &"desktop.dock_background")
var _shown := false
var _has_items := false
var _previewing := false
var _auto_hide := false
var _hide_at := 0
var _pointer := Vector2.INF
var _island_button: Button
var _scroll: ScrollContainer
var _reserved := 0.
var _active_task := -1
var _next_audio := 0
var _captured := false
var _last := ""
var _tasks := {}
var _running := 0
var _unread := 0
var _questions := 0

func setup(manager) -> void:
    space = manager
    apply_config()
    audio.setup(self)
    space.desk.app.service.agent_changed.connect(_progress)
    _unread = space.desk.app.service.update_count()
    name = "WindowDock"
    hide()
    U.fill(self)
    mouse_filter = MOUSE_FILTER_IGNORE
    bar.name = "Shelf"
    bar.mouse_filter = MOUSE_FILTER_STOP
    add_child(bar)
    bar.minimum_size_changed.connect(_arrange.call_deferred)
    resized.connect(_resized)
    get_window().mouse_exited.connect(_pointer_left)

func apply_config() -> void:
    var settings: Dictionary = space.desk.app.db.settings
    var saved: Variant = settings.get("dock_position")
    edge = Config.preferred({"position": saved if saved in EDGES else null}, SECTION, "position", "top", EDGES)
    var saved_visibility: Variant = settings.get("dock_visibility")
    visibility_mode = Config.preferred({"visibility": saved_visibility if saved_visibility in VISIBILITY_MODES else null},
        SECTION, "visibility", "reserved", VISIBILITY_MODES)
    var saved_items: Variant = settings.get("dock_items")
    items = Items.clean(Config.preferred({"items": saved_items if saved_items is Array else null}, SECTION, "items", Items.DEFAULT))
    item_size = Config.integer(SECTION, "item_size_px", 42, 28, 64)
    _pad = Config.integer(SECTION, "vertical_padding_px", 7, 0, 18)
    _edge_margin = Config.number(SECTION, "edge_margin_px", 18., 0., 48.)
    _gap = Config.integer(SECTION, "item_gap_px", 4, 0, 14)
    _tool_icon = mini(item_size - 4, Config.integer(SECTION, "tool_icon_px", 24, 10, 40))
    _app_icon = minf(item_size - 4., Config.number(SECTION, "app_icon_px", 32., 12., 44.))
    _last = ""

func reserved_height() -> float:
    if visibility_mode != "reserved" or not _has_items: return 0.
    var spacing := Config.number("ui.sizing", "spacing_scale", 1., .6, 1.35)
    var cell_height := U.control_size(item_size) + 2. * _pad * spacing
    return maxf(cell_height, bar.get_combined_minimum_size().y) + _edge_margin

# Local playback can start before the first app or monitor is created.
func _process(_dt: float) -> void:
    var now := Time.get_ticks_msec()
    if _hide_at and now >= _hide_at:
        _hide_at = 0
        if _auto_hide and not _keeps_dock_open(): _set_present(false)
    if now<_next_audio or not space.desk.app.initialized: return
    _next_audio = now+74
    audio.poll(now)

func _progress(_key: String) -> void:
    var jobs = space.desk.app.service
    if _running == jobs.turns.size() and _unread == jobs.update_count() and _questions == jobs.question_count(): return
    _running = jobs.turns.size()
    _unread = jobs.update_count()
    _questions = jobs.question_count()
    refresh()

func dismiss() -> bool:
    if not is_instance_valid(menu): return false
    remove_child(menu)
    menu.queue_free()
    menu = null
    _schedule_hide()
    return true

func menu_has_focus() -> bool:
    var focused := get_viewport().gui_get_focus_owner()
    return is_instance_valid(menu) and focused != null and menu.is_ancestor_of(focused)

func close_focused_menu() -> void:
    dismiss()
    _focus_switcher()

func _choice(kind: String) -> Array:
    return Apps.choice(kind)

func _place(panel: Control, at: Vector2) -> void:
    panel.size = panel.get_combined_minimum_size()
    var margin := Vector2(8, 8)
    panel.position = at.round().clamp(margin, (size - panel.size - margin).max(margin))

func _resized() -> void:
    _arrange()
    if _shown: refresh.call_deferred()

func _arrange() -> void:
    var extent := bar.get_combined_minimum_size()
    var y := _edge_margin if edge == "top" else size.y - extent.y - _edge_margin
    bar.size = extent
    bar.resting = Vector2(maxf(0., (size.x - extent.x) * .5), y).round()
    _pose_shelf(bar.phase)
    _reserve_hud_space()
    _align_menu()
    var height := reserved_height()
    if not is_equal_approx(_reserved,height):
        _reserved = height
        if space.showing: space.reflow.call_deferred()

func _reserve_hud_space() -> void:
    var top := edge == "top"
    var bounds := Rect2(bar.resting,bar.size) if _shown and not _previewing else Rect2()
    space.desk.app.ui.reserve_dock(bounds,top)

func _pose_shelf(phase: float) -> void:
    bar.phase = phase
    var offset := phase * phase
    var travel := -bar.resting.y - bar.size.y - 8. if edge == "top" else size.y - bar.resting.y + 8.
    bar.position = bar.resting + Vector2(0., travel * offset if bar.slides else 0.)
    bar.modulate.a = 1. - offset

func _set_present(present: bool) -> void:
    bar.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED if present and not _previewing else Control.FOCUS_BEHAVIOR_DISABLED
    if _shown == present: return
    _shown = present
    bar.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED if present else Control.MOUSE_BEHAVIOR_DISABLED
    if present:
        show()
        _arrange()
    else:
        dismiss()
        _captured = false
        _reserve_hud_space()
    if bar.tween:
        bar.tween.kill()
        bar.tween = null
    var values := Motion.preferences(space.desk.app.db.settings.get("hud_animation"))
    if bar.phase == 0. or bar.phase == 1.: bar.slides = values.style != "fade"
    var target := 0. if present else 1.
    var duration := Motion.seconds(values, present, false) * absf(bar.phase - target)
    if values.style == "instant" or is_zero_approx(duration):
        _pose_shelf(target)
        _finish_transition()
        return
    bar.tween = bar.create_tween().set_ignore_time_scale(true)
    bar.tween.tween_method(_pose_shelf, bar.phase, target, duration)
    bar.tween.tween_callback(_finish_transition)

func _finish_transition() -> void:
    bar.tween = null
    if not _shown: hide()

func refresh() -> void:
    var desk = space.desk
    _previewing = desk.app.mode == "dock_settings"
    if _previewing: dismiss()
    var walking: bool = desk.mode == desk.Mode.WALK and not desk.app.mode and not desk.app.stage.flight.active and not desk.app.ui.teaching()
    var ids: Array[int] = space.ids(space.computer)
    if not _previewing and (space.fullscreen_id >= 0 or not (space.showing or walking)):
        _auto_hide = false
        _hide_at = 0
        _set_present(false)
        return
    if is_instance_valid(menu) and menu.has_meta("task_slot") and not _task_menu_matches(): dismiss()
    var contributions: Array = desk.app.plugins.call_hook(&"dock_state")
    var key := str([Apps.revision, size, contributions, space.computer, space.title(space.computer), space.layout_name,
        desk.app.work_focus.active, space.pages.current(), space.pages.title(space.pages.current()),
        ids, space.sessions.has_corners(), _running, _unread, _questions,
        _previewing, audio.sources.is_empty()])
    for id in ids:
        var info: Dictionary = space.feeds.info(id)
        key += str([info.token, space.pages.number(id), space.hidden(id), space.sessions.nickname(info), _waiting(info)])
        if is_instance_valid(_tasks.get(id)):
            var task: Button = _tasks[id]
            _task_tip(task, id)
            if task.has_meta("window_label"): task.get_meta("window_label").text = _label(info, ids)
    var rebuilt := key != _last
    if rebuilt:
        _last = key
        _build(ids)
        _arrange.call_deferred()
    _sync_selection(rebuilt)
    var was_auto := _auto_hide
    _auto_hide = _has_items and not _previewing and space.showing and visibility_mode == "auto_hide"
    if not _auto_hide:
        _set_present(_has_items)
    elif not was_auto:
        _set_present(_at_reveal_edge())
    _schedule_hide()

func _build(ids: Array[int]) -> void:
    # Background app and activity changes can rebuild the controls while a
    # menu is open. Keep the menu when its actions still apply.
    if is_instance_valid(menu):
        var keep: bool = menu.has_meta("task_slot") \
            or (menu.name == "SoundMenu" and not audio.sources.is_empty()) \
            or (menu.name in ["RenameWorkspace","RemoveWorkspace"] and menu.get_meta("owner", "") == space.computer) \
            or (menu.name == "WindowLauncher" and menu.get_meta("owner", "") == space.launch_owner())
        if not keep: dismiss()
    _tasks.clear()
    _island_button = null
    var scroll_at := _scroll.scroll_horizontal if _scroll else 0
    _scroll = null
    U.clear(bar)
    var plate := U.raised_plate(_ink, U.R_GROUP, U.SM, _pad, U.XS)
    U.bevel(bar,plate,U.BUTTON_LIP,U.SELECT)
    bar.add_theme_stylebox_override("panel", plate)
    var row := U.row(bar, _gap, BoxContainer.ALIGNMENT_CENTER)
    var windows := {}
    var count := 0
    for id in ids:
        var kind: String = space.feeds.info(id).kind
        if Items.HIDDEN_APP + kind in items: continue
        var key := Items.APP + kind
        if key not in items: key = Items.WINDOWS
        if key not in items: continue
        if not windows.has(key): windows[key] = []
        windows[key].append(id)
        count += 1

    var task_rows := {}
    var keys: Dictionary = space.app_keys.assignments()
    var tools: Array[Button] = []
    for key in items:
        if windows.has(key):
            task_rows[key] = U.row(row, _gap, BoxContainer.ALIGNMENT_CENTER)
            for id in windows[key]: _task(task_rows[key],id,TASK_LABEL_WIDTH,ids,keys)
        else:
            var tool := _add_item(row, key, count)
            if tool: tools.append(tool)

    # Collapse empty sections in the stock shelf. Preserve every divider a player places.
    var collapse := not _previewing and items == Items.DEFAULT
    var divider: Control
    var has_item := false
    for child: Control in row.get_children():
        if collapse and child.has_meta("divider"):
            child.hide()
            divider = child
        else:
            if divider and has_item:divider.show()
            has_item = true
            divider = null
    _has_items = has_item
    # Keep the dock centred as windows open. Drop app names first so the fixed
    # controls stay visible longer, then scroll the row if the icons fill it.
    var cell := U.control_size(item_size)
    var room := maxf(cell,floorf(size.x * MAX_WIDTH_FRACTION) - plate.get_minimum_size().x)
    if row.get_combined_minimum_size().x > room:
        for key in task_rows:
            U.clear(task_rows[key])
            for id in windows[key]: _task(task_rows[key],id,cell,ids,keys)
    if row.get_combined_minimum_size().x > room:
        for button in tools: _compact_tool(button,cell)
    if row.get_combined_minimum_size().x > room:
        _scroll = U.scroll(bar,0.,true)
        _scroll.name = "DockScroll"
        _scroll.custom_minimum_size.x = room
        row.reparent(_scroll,false)
        _scroll.set_deferred("scroll_horizontal",scroll_at)
        _scroll.get_h_scroll_bar().value_changed.connect(func(_value): _align_menu.call_deferred())
    if _previewing:
        var content: Control = _scroll if _scroll else row
        content.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    if is_instance_valid(menu) and menu.has_meta("anchor") and not bar.find_child(menu.get_meta("anchor"), true, false):
        dismiss()

func _add_item(row: Control, key: String, count: int) -> Button:
    var desk = space.desk
    match key:
        Items.DIVIDER:
            var holder := U.pad(row,U.XS,0)
            holder.name = "Divider%d" % row.get_child_count()
            holder.set_meta("divider",true)
            var line := U.panel(holder, &"desktop.dock_divider", U.R_TRACK)
            U.min_width(line, U.SELECT)
            U.min_height(line, U.ICON)
            line.size_flags_vertical = U.MID
        "workspace":
            return _desk_button(row)
        "new":
            var add := U.round_btn(row,"plus","Launcher    "+space.keys.prefix_hint("launcher","Space"),
                desk.app.open.bind("launcher"),minf(item_size,U.metric(U.COMPACT)),U.ACTIVE,U.ACTIVE_INK)
            add.name = "NewWindow"
        "audio":
            if audio.sources: audio.button(row)
        "system":
            if OS.get_name() in ["Linux", "Windows"]:
                return _tool(row, "DockSystemTray", "sliders", "", "Open the system tray and controls", desk.app.open.bind("system_panel"))
        "pip":
            if _running + _unread: _pip_button(row)
        "focus":
            if desk.app.work_focus.active:
                _tool(row, "ExitFocus", "moon", "", "Resume the island    " + space.keys.prefix_hint("focus", "P"),
                    space.set_focus.bind(false), U.ACTIVE, U.ACTIVE_INK)
        "layout":
            var hint: String = "Window layout    ·    " + space.layout_name.capitalize() + "    " + space.keys.prefix_hint("layout", "L")
            return _tool(row, "WindowOptions", space.layout_name, "", hint, _options)
        "island":
            _island_button = U.button(row,"",desk.leave,U.CLEAR,U.INK,"",item_size,0,U.R_CONTROL)
            _island_button.name = "ReturnIsland"
            var surface := U.plate(U.RIBBON,U.R_CONTROL)
            U.bevel(_island_button,surface,U.RIBBON_EDGE,U.RULE)
            _island_button.add_theme_stylebox_override("disabled",surface)
            var group := U.row(_island_button,U.SNUG,BoxContainer.ALIGNMENT_CENTER)
            U.fill(group)
            var cell := U.control_size(item_size)
            U.texture(group,desk.app.ui.badge("dock_island"),cell).name = "IslandArt"
            var label := U.txt(group,"Island",U.LEAD,U.INK,U.HEAVY)
            _island_button.set_meta("island_label",label)
            _island_button.custom_minimum_size.x = group.get_combined_minimum_size().x + U.px(U.XL)
            return _island_button
        _:
            desk.app.plugins.call_hook(&"dock_item",[key,row,self,count > 3 or size.x < 1680.])
    return null

func _pip_button(row: Control) -> void:
    var needs_attention := _unread > 0 or _questions > 0
    var pip := U.button(row, "?" if _questions else str(_running + _unread), space.desk.app.open.bind("codex_tasks"),
        U.ACTIVE if needs_attention else U.CLEAR, U.ACTIVE_INK if needs_attention else U.INK, "agent", item_size, U.SM, U.R_SMALL, U.CAPTION)
    pip.name = "PipActivity"
    pip.tooltip_text = "Pip   ·   %d running   ·   %d new replies" % [_running, _unread]
    if _questions: pip.tooltip_text += "   ·   Needs your input"
    pip.accessibility_name = pip.tooltip_text

func _tool(row: Control, key: String, icon: String, title: String, hint: String, action: Callable, bg := U.CLEAR, fg := U.INK) -> Button:
    var button := U.button(row, title, action, bg, fg, icon, item_size, U.SM if title else 0, U.R_SMALL, U.CAPTION)
    button.custom_minimum_size.x = U.control_size(item_size)
    button.add_theme_constant_override("icon_max_width", _tool_icon)
    button.name = key
    button.tooltip_text = hint
    button.accessibility_name = hint
    return button

func _compact_tool(button: Button, cell: float) -> void:
    if button.has_meta("island_label"):
        button.get_meta("island_label").hide()
        button.custom_minimum_size.x = cell
    elif button.has_meta("workspace_label_width"):
        button.get_meta("workspace_arrow").hide()
        var identity: HBoxContainer = button.get_child(0)
        var label_width := minf(button.get_meta("workspace_label_width"),U.px(U.TILE_SM))
        button.custom_minimum_size.x = maxf(cell,identity.get_combined_minimum_size().x + label_width + U.px(U.MD))
    else:
        button.text = ""
        button.expand_icon = true
        button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _sync_selection(rebuilt: bool) -> void:
    if _island_button and (rebuilt or _island_button.disabled == space.showing):
        _island_button.disabled = not space.showing
        U.font_color(_island_button.get_meta("island_label"),U.INK if space.showing else &"desktop.dock_disabled_text")
        _island_button.tooltip_text = ("Return to the island    " + space.keys.hint("back", "Esc")) if space.showing else "You are on the island"
        _island_button.accessibility_name = _island_button.tooltip_text
    var selected: int = space.desk.selected if space.showing else -1
    var changed := selected != _active_task
    if not changed and not rebuilt: return
    _highlight(_tasks.get(_active_task), false)
    _active_task = selected
    _highlight(_tasks.get(selected), true)
    if changed and _scroll and _tasks.has(selected): _show_selected.call_deferred()

func _show_selected() -> void:
    if _scroll and is_instance_valid(_tasks.get(_active_task)):
        _scroll.ensure_control_visible(_tasks[_active_task])

func _highlight(button: Button, active: bool) -> void:
    if not is_instance_valid(button): return
    var bg := U.RIBBON if active else U.CLEAR
    var fg := U.KEYCAP if active else U.INK
    U.style_button(button, bg, fg, U.R_CONTROL)
    if active: U.bevel(button,button.get_theme_stylebox("normal"),U.RIBBON_EDGE,U.RULE)
    for label: Label in button.get_meta("labels", []): U.font_color(label, fg)

func _desk_button(row: Control) -> Button:
    var page: int = space.pages.current()
    var switcher := U.button(row,"",_computers,U.CLEAR,U.INK,"",item_size,0,U.R_CONTROL)
    switcher.name = "SwitchComputer"
    var profiles: bool = space.sessions.has_corners()
    var menu_label := "Computers and workspaces" if profiles else "Workspaces"
    switcher.tooltip_text = menu_label + "    ·    " + space.title(space.computer) + "    ·    " + space.pages.title(page)
    switcher.accessibility_name = switcher.tooltip_text
    var identity := U.row(switcher,U.SM,BoxContainer.ALIGNMENT_CENTER)
    U.fill(identity,U.XS)
    U.glyph(identity,"phone" if profiles and not space.computer else "desktop",_tool_icon,U.PINE)
    var label := U.txt(identity,space.pages.display_name(page),U.LEAD,U.INK,U.HEAVY)
    label.name = "ActiveWorkspace"
    var label_width := minf(U.px(U.TILE_LG),ceilf(label.get_minimum_size().x))
    U.trim(label)
    var arrow := U.glyph(identity,"down" if edge == "top" else "up",U.ICON_SM,U.PINE)
    switcher.set_meta("workspace_label_width",label_width)
    switcher.set_meta("workspace_arrow",arrow)
    switcher.custom_minimum_size.x = identity.get_combined_minimum_size().x + label_width + U.px(U.XL)
    return switcher

func _options() -> void:
    if not _menu("WindowOptionsMenu"): return
    LayoutPicker.draw(U.col(menu,U.SNUG),space.layout_name,_select_layout)
    _position_menu(bar.find_child("WindowOptions",true,false))

func _option(list: Control, key: String, icon: String, title: String, hint: String, action: Callable, active := false) -> Button:
    var button := U.button(list,"",action,U.FACE,U.INK,"",U.ACTION,0)
    U.set_choice(button, active)
    button.name = key
    button.accessibility_name = title + "    " + hint
    var row := U.row(button,U.SM)
    U.fill(row,U.GAP)
    U.glyph(row,icon,U.ICON_MD,U.ACTIVE_INK if active else U.PINE)
    U.trim(U.txt(row,title,U.SMALL,U.ACTIVE_INK if active else U.INK))
    U.txt(row,hint,U.CAPTION,U.ACTIVE_INK if active else U.SOFT)
    return button

func _select_layout(mode: String) -> void:
    dismiss()
    space.set_layout(mode)

func _focus() -> void:
    dismiss()
    space.set_focus(not space.desk.app.work_focus.active)

func _workspaces(list: Control) -> void:
    var pages = space.pages
    var total: int = pages.count()
    var active: int = pages.current()
    var header := U.row(list,U.SM)
    U.txt(header,"Workspaces",U.BODY,U.INK,U.HEAVY)
    U.trim(U.txt(header,space.title(space.computer),U.CAPTION,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_RIGHT))
    if total < pages.MAX_WORKSPACES:
        U.round_btn(header,"plus","Add workspace",_add_workspace,U.ACTION,U.FACE,U.INK).name = "AddWorkspace"
    var ids: Array[int] = space.ids(space.computer)
    var choices := U.col(list,U.XS)
    for index in range(1,total+1):
        var count := ids.filter(func(id): return pages.number(id)==index).size()
        var selected := active == index
        var title: String = pages.title(index)
        var row := U.row(choices,U.XS)
        var tile := U.button(row,"",_jump.bind(index),U.FACE,U.INK,"",U.ROW_SM,0)
        if count and not selected:
            U.style_button(tile,U.MINT,U.PINE,U.R_CONTROL,0,U.CONTROL_OUTLINE)
        else:
            U.set_choice(tile,selected,false)
        tile.name = "Workspace%d" % index
        U.min_width(tile,U.TILE_XL)
        U.stretch(tile)
        var text := U.col(tile,0,BoxContainer.ALIGNMENT_CENTER)
        U.fill(text)
        U.inset_x(text,U.MD)
        var ink := U.ACTIVE_INK if selected else U.INK
        U.trim(U.txt(text,pages.display_name(index),U.BODY,ink,U.HEAVY)).name = "WorkspaceTitle"
        var key: String = space.keys.prefix_hint("page%d"%index,str(index%10))
        if key: U.txt(text,key,U.CAPTION,ink,U.STRONG).name = "WorkspaceShortcut"
        tile.accessibility_name = title + (", selected" if selected else "")
        tile.tooltip_text = "%s\n%d window%s    ·    %s" % [title,count,"" if count==1 else "s",key]
        tile.tooltip_text += "\nMove here    " + space.keys.prefix_hint("move%d"%index,"Shift + %d"%(index%10))
        _workspace_action(row,"edit","Rename %s" % title,"NameWorkspace%d" % index,_rename_workspace.bind(index))
        _workspace_action(row,"up","Move %s up" % title,"MoveWorkspaceUp%d" % index,_move_workspace.bind(index,-1),index==1)
        _workspace_action(row,"down","Move %s down" % title,"MoveWorkspaceDown%d" % index,_move_workspace.bind(index,1),index==total)
        var remove := _workspace_action(row,"trash","Remove %s" % title,"RemoveWorkspace%d" % index,_remove_workspace.bind(index),total==1)
        if total == 1: remove.tooltip_text = "Keep at least one workspace"
    U.gap(list,U.HAIR,U.XS)

func _workspace_action(row: Control, icon: String, hint: String, key: String, action: Callable, disabled := false) -> Button:
    var button := U.round_btn(row,icon,hint,action,U.COMPACT,U.FACE,U.INK)
    button.name = key
    button.disabled = disabled
    return button

func _add_workspace() -> void:
    if not space.pages.add(): return
    dismiss()
    var next := "AddWorkspace" if space.pages.count() < space.pages.MAX_WORKSPACES else "Workspace%d" % space.pages.count()
    _computers(next)

func _move_workspace(index: int, step: int) -> void:
    var target := index+step
    if not space.pages.reorder(index,target): return
    var action := "MoveWorkspaceUp%d" if step < 0 else "MoveWorkspaceDown%d"
    _return_to_workspaces((action if target+step in range(1,space.pages.count()+1) else "Workspace%d") % target)

func _return_to_workspaces(focus_name := "") -> void:
    dismiss()
    _computers(focus_name)

func _rename_workspace(index: int) -> void:
    if not _menu("RenameWorkspace"): return
    menu.set_meta("owner",space.computer)
    var list := U.col(menu,U.GAP)
    U.min_width(list,U.LIMIT)
    U.txt(list,"Rename workspace",U.BODY,U.INK,U.HEAVY)
    var field := U.input(list,space.pages.default_name(index),space.pages.custom_name(index),U.ACTION)
    field.name = "WorkspaceName"
    field.accessibility_name = "Workspace name"
    field.max_length = space.pages.MAX_NAME_LENGTH
    var save := func():
        if not space.pages.rename(index,field.text): return
        dismiss()
        refresh()
        _focus_switcher()
    var footer := U.row(list,U.SM,BoxContainer.ALIGNMENT_END)
    U.button(footer,"Cancel",close_focused_menu,U.FACE,U.INK,"",U.COMPACT)
    U.button(footer,"Save",save,U.ACTIVE,U.ACTIVE_INK,"check",U.COMPACT).name = "SaveWorkspaceName"
    field.text_submitted.connect(func(_text): save.call())
    _position_menu(bar.find_child("SwitchComputer",true,false))
    field.grab_focus()
    field.select_all()

func _remove_workspace(index: int) -> void:
    if space.pages.count() <= 1 or not _menu("RemoveWorkspace"): return
    menu.set_meta("owner",space.computer)
    var list := U.col(menu,U.GAP)
    U.min_width(list,U.LIMIT)
    U.txt(list,"Remove workspace?",U.BODY,U.INK,U.HEAVY)
    var title: String = space.pages.title(index)
    var destination: String = space.pages.title(space.pages.neighbor(index))
    var message := "Remove “%s”?" % title
    if space.ids(space.computer).any(func(id): return space.pages.number(id)==index):
        message += " Its open apps will move to “%s”." % destination
    U.wrap(U.txt(list,message,U.SMALL,U.INK))
    var footer := U.row(list,U.SM,BoxContainer.ALIGNMENT_END)
    var cancel := U.button(footer,"Cancel",_return_to_workspaces.bind("RemoveWorkspace%d" % index),U.CANCEL_FILL,U.INK,"",U.COMPACT)
    var confirm := func():
        if not space.pages.remove(index): return
        _return_to_workspaces("Workspace%d" % mini(index,space.pages.count()))
    U.button(footer,"Remove",confirm,U.DANGER_FILL,U.WHITE,"trash",U.COMPACT).name = "ConfirmRemoveWorkspace"
    _position_menu(bar.find_child("SwitchComputer",true,false))
    cancel.grab_focus()

func _focus_switcher() -> void:
    var switcher := bar.find_child("SwitchComputer",true,false) as Button
    if switcher: switcher.grab_focus()

func _jump(index: int) -> void:
    dismiss()
    space.pages.go(index)

func _waiting(info: Dictionary) -> bool:
    var crew = space.desk.app.modules.get("crew")
    return crew and crew.needs_attention(info.token)

func _tip(id: int) -> String:
    var info: Dictionary = space.feeds.info(id)
    var verb := "Restore" if space.hidden(id) else ("Minimize" if space.showing and id == space.desk.selected else "Focus")
    return verb + " " + space.sessions.window_title(info) + "    ·    " + space.pages.title(space.pages.number(id)) + ("   ·   Needs your input" if _waiting(info) else "")

func _task_tip(button: Button, id: int) -> void:
    button.accessibility_name = _tip(id)
    var key: String = button.get_meta("app_key","")
    if key: button.accessibility_name += "    ·    Launch shortcut " + key
    button.tooltip_text = button.accessibility_name + "\nRight-click for window actions"

func _label(info: Dictionary, ids: Array[int]) -> String:
    var instance := int(info.get("instance",0))
    for sibling in ids:
        var item: Dictionary = space.feeds.info(sibling)
        if item.token != info.token and item.kind == info.kind and int(item.instance) == instance:
            var title := Apps.caption(info)
            if title: return title
    var alias: String = space.sessions.nickname(info)
    if alias: return alias
    return str(_choice(info.kind)[1])


func _task(row: Control, id: int, width: float, ids: Array[int], keys: Dictionary) -> void:
    var info: Dictionary = space.feeds.info(id)
    var minimized: bool = space.hidden(id)
    var item := _choice(info.kind)
    var button := U.button(row,"",_press.bind(id),U.CLEAR,U.INK,"",item_size,0,U.R_CONTROL)
    button.name = "Window%d" % id
    button.custom_minimum_size.x = width
    var key: String = keys.get(info.kind,"")
    button.set_meta("app_key",key)
    _task_tip(button,id)
    button.gui_input.connect(_task_menu.bind(id))
    _tasks[id] = button
    var named := width >= 96.
    var group := U.row(button,U.SM,BoxContainer.ALIGNMENT_CENTER)
    U.fill(group,U.XS if named else 0)
    var badge := U.texture(group,space.desk.controls._icon(item[2]),minf(_app_icon,U.control_size(item_size) - 4.))
    audio.mark(badge,info.token,not key.is_empty())
    space.app_keys.decorate(badge,button,key)
    if space.pages.number(id) != space.pages.current():
        _task_marker(button,str(space.pages.number(id)),U.MINT,U.PINE,PRESET_TOP_LEFT)
    var instance := int(info.get("instance",0))
    if named:
        var label := U.txt(group,_label(info,ids),U.SMALL,U.INK,U.HEAVY)
        var labels: Array[Label] = [label]
        # A shortened app name must never hide which copy this button raises.
        if instance and not space.sessions.nickname(info):
            var number_label := U.txt(group,str(instance+1),U.SMALL,U.INK,U.HEAVY)
            number_label.name = "Instance"
            labels.append(number_label)
        button.custom_minimum_size.x = minf(width,ceilf(group.get_combined_minimum_size().x) + U.px(U.LG))
        button.set_meta("window_label",U.trim(label))
        button.set_meta("labels",labels)
    elif instance and not _waiting(info):
        _task_marker(button,str(instance+1),U.GOLD,U.GOLD_INK,PRESET_TOP_RIGHT)
    if _waiting(info):
        var question := _task_marker(button,"?",U.GOLD,U.GOLD_INK,PRESET_TOP_RIGHT)
        question.name = "NeedsInput"
    if minimized:
        var dash := U.panel(button,U.GOLD,U.R_TRACK)
        U.anchor(dash,PRESET_CENTER_BOTTOM,Vector2(18,3),Vector2(0,-2))

func _task_marker(button: Button, words: String, bg: StringName, fg: StringName, anchor: int) -> PanelContainer:
    var marker := U.sheet(button,bg,U.R_TRACK,U.XXS,U.HAIR)
    marker.mouse_filter = MOUSE_FILTER_IGNORE
    U.txt(marker,words,U.MICRO,fg,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    U.anchor(marker,anchor,Vector2.ZERO,Vector2(0,-2))
    return marker

func _press(id: int) -> void:
    dismiss()
    if space.showing and id == space.desk.selected: space.minimize(id)
    else: space.desk.focus_screen(id)

func _task_menu(event: InputEvent, id: int) -> void:
    if not space.app_keys.context_event(event): return
    _tasks[id].accept_event()
    if not _menu("WindowActions%d" % id): return
    var state := _task_state(id)
    menu.set_meta("task_slot", id)
    menu.set_meta("task_state", state)
    var list := U.col(menu,U.XS)
    list.custom_minimum_size.x = 224.
    var keys = space.keys
    if state.minimized:
        _option(list,"RestoreApp","up","Restore", "", _window_action.bind(space.desk.focus_screen.bind(id)))
    else:
        _option(list,"MaximizeApp","collapse" if state.maximized else "full","Restore layout" if state.maximized else "Maximize",
            keys.hint("maximize",""),_window_action.bind(space.zoom.bind(id)))
        _option(list,"MinimizeApp","minus","Minimize",keys.hint("minimize",""),_window_action.bind(space.minimize.bind(id)))
        if space.desk.spatial_available():
            _option(list,"ShowInWorld","island","View on the island","",_window_action.bind(space.desk.show_in_world.bind(id)))
    _option(list,"CloseApp","close","Close app",keys.hint("close",""),_window_action.bind(space.close_app.bind(id)))
    var kind: String = space.feeds.info(id).kind
    if Apps.available(kind):
        _option(list,"EditAppShortcut","keyboard","App keyboard shortcut",_tasks[id].get_meta("app_key",""),
            _window_action.bind(space.app_keys.edit.bind(kind)))
    _position_menu(_tasks[id])

func _task_state(id: int) -> Dictionary:
    return {
        "token": space.feeds.info(id).get("token", ""),
        "minimized": space.hidden(id),
        "maximized": space.zoomed == id and not space.compact_agent(id),
        "spatial": space.desk.spatial_available(),
    }

func _task_menu_matches() -> bool:
    var id: int = menu.get_meta("task_slot")
    return space.belongs(space.feeds.info(id), space.computer) and menu.get_meta("task_state") == _task_state(id)

func _window_action(action: Callable) -> void:
    var matches := is_instance_valid(menu) and menu.has_meta("task_slot") and _task_menu_matches()
    dismiss()
    if matches: action.call()

func _menu(which: String) -> bool:
    var same := is_instance_valid(menu) and menu.name == which
    dismiss()
    if same: return false
    menu = U.sheet(self,U.PAPER,U.R_GROUP,U.LG,U.LG)
    menu.name = which
    space.desk.app.ui.open_popup(menu,menu)
    return true

func _align_menu() -> void:
    if not is_instance_valid(menu) or not menu.has_meta("anchor"): return
    var anchor: Control = bar.find_child(menu.get_meta("anchor"),true,false)
    if not anchor or (_scroll and not _scroll.get_global_rect().intersects(anchor.get_global_rect())):
        dismiss()
    else:
        _position_menu(anchor)

func _position_menu(parent: Control) -> void:
    if not is_instance_valid(parent) or not is_instance_valid(menu): return
    menu.set_meta("anchor", parent.name)
    var center := get_global_transform().affine_inverse() * parent.get_global_rect().get_center()
    var extent := menu.get_combined_minimum_size()
    var gap := U.px(U.MD)
    var y := bar.resting.y + bar.size.y + gap if edge == "top" else bar.resting.y - extent.y - gap
    _place(menu, Vector2(center.x - extent.x * .5, y))

func _computers(focus_name := "") -> void:
    if not _menu("Computers" if space.sessions.has_corners() else "Workspaces"): return
    var list := U.col(menu,U.GAP)
    U.min_width(list,U.LIMIT)
    _workspaces(list)
    space.desk.app.plugins.call_hook(&"dock_computers", [list])
    var quiet: bool = space.desk.app.work_focus.active
    var focus := _option(list,"WorkFocus","moon","Focus mode",space.keys.prefix_hint("focus","P"),_focus,quiet)
    focus.tooltip_text = "Resume the island and game audio" if quiet else "Pause the island and mute game audio"
    _option(list,"KeyboardShortcuts","keyboard","Keyboard shortcuts",space.keys.prefix_hint("keys","K","/"),space.palette.open)
    _option(list,"CustomizeDock","sliders","Customize dock","",space.desk.app.open.bind("dock_settings"))
    _option(list,"WindowSettings","settings","Window layout",space.default_layout().capitalize(),space.desk.app.open.bind("window_settings"))
    var available := size.y - bar.size.y - _edge_margin - U.px(U.SECTION)
    if menu.get_combined_minimum_size().y>available:
        var scroller := U.scroll(menu)
        scroller.custom_minimum_size = Vector2(list.get_combined_minimum_size().x+U.px(U.LG),
            maxf(U.px(U.ROW_SM),available-U.px(U.LG)*2))
        list.reparent(scroller,false)
        U.stretch(list)
    _position_menu(bar.find_child("SwitchComputer",true,false))
    var target := menu.find_child(focus_name,true,false) as Button if focus_name else null
    if not target or target.disabled:
        target = menu.find_child("Workspace%d" % space.pages.current(),true,false) as Button
    if target: target.grab_focus()

func _at_reveal_edge() -> bool:
    if not get_global_rect().has_point(_pointer): return false
    var y := (get_global_transform().affine_inverse() * _pointer).y
    return y < REVEAL_EDGE if edge == "top" else y >= size.y - REVEAL_EDGE

func _keeps_dock_open() -> bool:
    if _captured or is_instance_valid(menu) or _at_reveal_edge(): return true
    if not get_global_rect().has_point(_pointer): return false
    # Use the resting bounds so the pointer can cross the space between
    # the window edge and the shelf while it slides into view.
    var at := get_global_transform().affine_inverse() * _pointer
    if at.x < bar.resting.x or at.x >= bar.resting.x + bar.size.x: return false
    if edge == "top": return at.y >= 0. and at.y < bar.resting.y + bar.size.y
    return at.y >= bar.resting.y and at.y < size.y

func _schedule_hide() -> void:
    if not _auto_hide or not _shown or _keeps_dock_open(): _hide_at = 0
    elif not _hide_at: _hide_at = Time.get_ticks_msec() + HIDE_DELAY_MS

func _pointer_left() -> void:
    _pointer = Vector2.INF
    _schedule_hide()

func accepts(event: InputEventMouse) -> bool:
    _pointer = event.position
    if _auto_hide and _at_reveal_edge(): _set_present(true)
    if not _shown or not visible or bar.phase == 1.:
        _captured = false
        return false
    var over := bar.get_global_rect().has_point(event.position) or (is_instance_valid(menu) and menu.get_global_rect().has_point(event.position))
    var captured := _captured
    if event is InputEventMouseMotion and not event.button_mask & MOUSE_BUTTON_MASK_LEFT: _captured = false
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        _captured = event.pressed and over
    if not over and event is InputEventMouseButton and event.pressed: dismiss()
    _schedule_hide()
    return over or captured
