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
const APP_TITLE_MODES := ["show", "hide"]
const MAX_WIDTH_FRACTION := .56
const REVEAL_EDGE := 8.
const HIDE_DELAY_MS := 450

class Shelf extends PanelContainer:
    var resting := Vector2.ZERO
    var phase := 1.
    var slides := true
    var tween: Tween

var space
var companion
var source_revision := -1
var bar := Shelf.new()
var menu: PanelContainer
var audio := preload("res://desktop/sound_sources.gd").new()
var item_size := 42
var edge := "top"
var visibility_mode := "reserved"
var app_titles := "show"
var items: Array[String] = []
var _pad := 7
var _edge_margin := -1.
var _app_margin := 6.
var _at_app_edge := false
var _edge_offset := 0.
var _edge_reserve := 0.
var _edge_tween: Tween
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
var _scroll: ScrollContainer
var _groups: HBoxContainer
var _reserved := 0.
var _active_task := -1
var _next_audio := 0
var _captured := false
var _last := ""
var _tasks := {}

func setup(manager, display = null) -> void:
    space = manager
    companion = display
    apply_config()
    audio.setup(self)
    space.desk.app.locations.changed.connect(_locations_changed)
    name = "WindowDock"
    hide()
    U.fill(self)
    _setup_shelf()
    bar.minimum_size_changed.connect(_arrange.call_deferred)
    resized.connect(_resized)
    get_window().mouse_exited.connect(_pointer_left)

func _setup_shelf() -> void:
    mouse_filter = MOUSE_FILTER_IGNORE
    bar.name = "Shelf"
    bar.mouse_filter = MOUSE_FILTER_IGNORE
    bar.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
    add_child(bar)

func apply_config() -> void:
    var settings: Dictionary = space.desk.app.db.settings
    var saved: Variant = settings.get("dock_position")
    edge = Config.preferred({"position": saved if saved in EDGES else null}, SECTION, "position", "top", EDGES)
    var saved_visibility: Variant = settings.get("dock_visibility")
    visibility_mode = Config.preferred({"visibility": saved_visibility if saved_visibility in VISIBILITY_MODES else null},
        SECTION, "visibility", "reserved", VISIBILITY_MODES)
    var saved_titles: Variant = settings.get("dock_app_titles")
    app_titles = Config.preferred({"app_titles": saved_titles if saved_titles in APP_TITLE_MODES else null},
        SECTION, "app_titles", "show", APP_TITLE_MODES)
    var saved_items: Variant = settings.get("dock_items")
    items = Items.clean(Config.preferred({"items": saved_items if saved_items is Array else null}, SECTION, "items", Items.DEFAULT))
    item_size = Config.integer(SECTION, "item_size_px", 42, 28, 64)
    _pad = Config.integer(SECTION, "vertical_padding_px", 7, 0, 18)
    _edge_margin = Config.number(SECTION,"edge_margin_px",-1.,-1.,96.)
    _app_margin = Config.number(SECTION,"app_edge_margin_px",6.,0.,96.)
    _gap = Config.integer(SECTION, "item_gap_px", 4, 0, 14)
    _tool_icon = mini(item_size - 4, Config.integer(SECTION, "tool_icon_px", 24, 10, 40))
    _app_icon = minf(item_size - 4., Config.number(SECTION, "app_icon_px", 32., 12., 44.))
    _last = ""

func reserved_height() -> float:
    if visibility_mode != "reserved" or not _has_items: return 0.
    var spacing := Config.number("ui.sizing", "spacing_scale", 1., .6, 1.35)
    var cell_height := U.control_size(item_size) + 2. * _pad * spacing
    return maxf(cell_height, bar.get_combined_minimum_size().y) + _app_margin + _edge_reserve

# Local playback can start before the first app or monitor is created.
func _process(_dt: float) -> void:
    if companion and not companion.visible: return
    var now := Time.get_ticks_msec()
    if _hide_at and now >= _hide_at:
        _hide_at = 0
        if _auto_hide and not _keeps_dock_open(): _set_present(false)
    if now<_next_audio or not space.desk.app.initialized: return
    _next_audio = now+74
    audio.poll(now)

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
    if not is_instance_valid(menu): return
    var trigger := bar.find_child(menu.get_meta("anchor"),true,false) as Button if menu.has_meta("anchor") else null
    dismiss()
    if trigger and trigger.is_visible_in_tree(): trigger.grab_focus()

func _focus_menu(initial: Button = null) -> void:
    var choices: Array[Button] = []
    for button: Button in menu.find_children("*","Button",true,false):
        if not button.disabled and button.is_visible_in_tree(): choices.append(button)
    if choices.is_empty(): return
    # Keep navigation local while the hosted app retains its keyboard seat.
    for i in choices.size():
        var button := choices[i]
        button.focus_previous = button.get_path_to(choices[i - 1])
        button.focus_next = button.get_path_to(choices[(i + 1) % choices.size()])
        button.focus_neighbor_top = button.focus_previous
        button.focus_neighbor_bottom = button.focus_next
    if initial in choices: initial.grab_focus()
    else: choices[0].grab_focus()

func _choice(kind: String) -> Array:
    return Apps.choice(kind)

func _place(panel: Control, at: Vector2) -> void:
    panel.size = panel.get_combined_minimum_size()
    var margin := Vector2.ONE * U.px(U.SM)
    panel.position = at.round().clamp(margin, (size - panel.size - margin).max(margin))

func _resized() -> void:
    _arrange()
    if _shown: refresh.call_deferred()

func _arrange() -> void:
    var extent := bar.get_combined_minimum_size()
    var top := edge == "top"
    var app_edge: bool = not companion.windows.is_empty() if companion else space.showing
    var inset := shelf_inset(extent.y, app_edge)
    var y := inset if top else size.y - extent.y - inset
    var previous_y := bar.resting.y
    bar.size = extent
    bar.resting = Vector2(maxf(0., (size.x - extent.x) * .5), y).round()
    if _at_app_edge != app_edge:
        _at_app_edge = app_edge
        _slide_to_edge(previous_y)
    _pose_shelf(bar.phase)
    if companion:
        _align_menu()
        return
    _reserve_hud_space()
    _align_menu()
    var height := reserved_height()
    if not is_equal_approx(_reserved,height):
        _reserved = height
        if space.showing: space.reflow.call_deferred()

func shelf_inset(height: float, app_edge: bool) -> float:
    var inset := _app_margin if app_edge else _edge_margin
    if inset >= 0.: return inset
    var top := edge == "top"
    var hud = space.desk.app.ui
    return maxf(0., hud.shortcut_margin(top).y + (U.control_size(hud.shortcut_side(top)) - height) * .5)

func _slide_to_edge(previous_y: float) -> void:
    if _edge_tween: _edge_tween.kill()
    _edge_reserve = 0.
    _edge_offset = 0. if not _shown or _previewing or bar.phase==1. else previous_y + _edge_offset - bar.resting.y
    var values := Motion.preferences(space.desk.app.db.settings.get("hud_animation"))
    var duration := U.seconds(Motion.seconds(values,not _at_app_edge,false))
    if U.reduced_motion or values.style in ["instant","fade"] or duration<=0. or is_zero_approx(_edge_offset):
        _edge_offset = 0.
        return
    if _at_app_edge: _edge_reserve = maxf(0.,_edge_offset if edge=="top" else -_edge_offset)
    _edge_tween = bar.create_tween().set_ignore_time_scale(true).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
    _edge_tween.tween_method(func(offset: float):
        _edge_offset = offset
        _pose_shelf(bar.phase),_edge_offset,0.,duration)
    _edge_tween.tween_callback(func():
        _edge_tween = null
        _edge_reserve = 0.
        _arrange())

func _reserve_hud_space() -> void:
    var top := edge == "top"
    # Retain the shelf's footprint during a flight. Releasing it forces
    # every pinned shortcut to be built again on the landing frame.
    var reserved: bool = _shown or space.desk.app.stage.travel_director != null
    var bounds := resting_rect() if reserved else Rect2()
    # An auto-hidden dock still owns its edge, so Auto pockets don't jump while it slides.
    space.desk.app.ui.reserve_dock(bounds,top,_has_items)


func resting_rect() -> Rect2:
    return Rect2(bar.resting,bar.size) if not _previewing else Rect2()


func _pose_shelf(phase: float) -> void:
    bar.phase = phase
    var offset := phase * phase
    var travel := -bar.resting.y - bar.size.y - 8. if edge == "top" else size.y - bar.resting.y + 8.
    bar.position = bar.resting + Vector2(0.,_edge_offset + (travel * offset if bar.slides else 0.))
    bar.modulate.a = 1. - offset

func _set_present(present: bool) -> void:
    bar.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED if present and not _previewing else Control.FOCUS_BEHAVIOR_DISABLED
    # The editor preview sits over a dismissible backdrop and consumes its own clicks.
    bar.mouse_filter = MOUSE_FILTER_STOP if _previewing else MOUSE_FILTER_IGNORE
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
    var duration := U.seconds(Motion.seconds(values, present, false)) * absf(bar.phase - target)
    if U.reduced_motion or values.style == "instant" or is_zero_approx(duration):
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
    if companion:
        _refresh_display()
        return
    var desk = space.desk
    _previewing = desk.app.mode == "dock_settings"
    if _previewing: dismiss()
    var walking: bool = desk.mode == desk.Mode.WALK and not desk.app.mode and not desk.app.stage.flight.active \
        and not desk.app.stage.travel_director and not desk.app.ui.teaching()
    var ids: Array[int] = space.ids(space.computer)
    var pages: Array[int] = space.pages.visible(ids,false)
    var current: int = space.pages.current()
    var members := ids.filter(func(id: int) -> bool: return space.pages.number(id)==current)
    space.pages.prune(pages)
    if not _previewing and (space.fullscreen_id >= 0 or not (space.showing or walking)):
        _auto_hide = false
        _hide_at = 0
        _set_present(false)
        return
    if is_instance_valid(menu) and menu.has_meta("task_slot") and not _task_menu_matches(): dismiss()
    var contributions: Array = desk.app.plugins.call_hook(&"dock_state")
    var key := str([Apps.revision, size, contributions, space.computer, space.title(space.computer), space.layout_name,
        desk.app.work_focus.active,space.showing,current,pages.map(func(number: int) -> String: return space.pages.display_name(number)),
        ids,
        _previewing, audio.sources.is_empty()])
    for id in ids:
        var info: Dictionary = space.feeds.info(id)
        key += str([info.token, Apps.presentation_kind(info), space.pages.number(id), space.hidden(id), space.sessions.nickname(info), _waiting(info)])
        if is_instance_valid(_tasks.get(id)):
            var task: Button = _tasks[id]
            _task_tip(task, id)
            if task.has_meta("window_label"): task.get_meta("window_label").text = _label(info,members)
    var rebuilt := key != _last
    if rebuilt:
        _last = key
        _build(members,pages,not ids.is_empty())
        _arrange.call_deferred()
    elif _at_app_edge != space.showing:
        _arrange.call_deferred()
    _sync_selection(rebuilt)
    var was_auto := _auto_hide
    _auto_hide = _has_items and not _previewing and space.showing and visibility_mode == "auto_hide"
    if not _auto_hide:
        _set_present(_has_items)
    elif not was_auto:
        _set_present(_at_reveal_edge())
    _schedule_hide()

func _refresh_display() -> void:
    var ids: Array[int] = []
    for id: int in companion.windows: ids.append(id)
    var pages: Array[int] = []
    for index in companion.workspaces.size(): pages.append(index)
    source_revision = Apps.revision
    if is_instance_valid(menu) and menu.has_meta("task_slot") and not _task_menu_matches(): dismiss()
    var key := str([source_revision, size, companion.windows, companion.workspaces, audio.sources.is_empty(), space.dock.edge])
    var rebuilt := key != _last
    if rebuilt:
        apply_config()
        _last = key
        _build(ids, pages, not ids.is_empty())
        _arrange.call_deferred()
    _sync_selection(rebuilt)
    _set_present(_has_items)
    companion._repaint()

func window_order() -> Array[int]:
    if Items.APPLICATIONS not in items: return []
    return space.pages.members()

func _build(ids: Array[int], pages: Array[int], has_open_apps: bool) -> void:
    # Background app and activity changes can rebuild the controls while a
    # menu is open. Keep the menu when its actions still apply.
    if is_instance_valid(menu):
        var keep: bool = menu.has_meta("task_slot") \
            or menu.name == "LocationMenu" \
            or (menu.name == "SoundMenu" and not audio.sources.is_empty()) \
            or (menu.name == "RenameWorkspace" and menu.get_meta("owner", "") == space.computer) \
            or (menu.name == "WindowLauncher" and menu.get_meta("owner", "") == space.launch_owner())
        if not keep: dismiss()
    _tasks.clear()
    var scroll_at := _scroll.scroll_horizontal if _scroll else 0
    _scroll = null
    U.clear(bar)
    _groups = U.row(bar,U.GAP,BoxContainer.ALIGNMENT_CENTER)
    var row := _dock_group()
    var count := ids.size() if Items.APPLICATIONS in items else 0

    var keys: Dictionary = space.app_keys.assignments()
    var tools: Array[Button] = []
    for key in items:
        if key == Items.SPLITTER:
            row = _dock_group()
        elif key == Items.APPLICATIONS:
            if count:
                var task_row := U.row(row,_gap,BoxContainer.ALIGNMENT_CENTER)
                for id in ids: _task(task_row,id,ids,keys)
        elif key == "workspace":
            if pages: _workspace_strip(row,pages)
        elif key != "new" or not has_open_apps or companion:
            var tool := _add_item(row, key, count)
            if tool: tools.append(tool)

    # A divider only separates visible controls within its own group.
    for panel: PanelContainer in _groups.get_children():
        var divider: Control
        var has_item := false
        for child: Control in panel.get_child(0).get_children():
            if child.has_meta("divider"):
                child.hide()
                divider = child
            elif child.visible:
                if divider and has_item: divider.show()
                has_item = true
                divider = null
        if not has_item:
            _groups.remove_child(panel)
            panel.queue_free()
    _has_items = _groups.get_child_count() > 0
    # Keep the chosen app labels when the dock overflows.
    var cell := U.control_size(item_size)
    var room := maxf(cell,floorf(size.x * MAX_WIDTH_FRACTION))
    if _groups.get_combined_minimum_size().x > room:
        for button in tools: _compact_tool(button,cell)
    if _groups.get_combined_minimum_size().x > room:
        _scroll = U.scroll(bar,0.,true)
        _scroll.name = "DockScroll"
        _scroll.custom_minimum_size.x = room
        _groups.reparent(_scroll,false)
        _scroll.set_deferred("scroll_horizontal",scroll_at)
        _scroll.get_h_scroll_bar().value_changed.connect(func(_value): _align_menu.call_deferred())
    if _previewing:
        var content: Control = _scroll if _scroll else _groups
        content.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    if is_instance_valid(menu) and menu.has_meta("anchor") and not bar.find_child(menu.get_meta("anchor"), true, false):
        dismiss()

func _dock_group() -> HBoxContainer:
    return add_group(_groups, _ink, _pad, _gap)

static func add_group(parent: Control, ink: Variant, padding: Variant, gap: Variant) -> HBoxContainer:
    var panel := PanelContainer.new()
    panel.name = "DockGroup%d" % (parent.get_child_count()+1)
    var plate := U.raised_plate(ink,U.R_GROUP,U.SM,padding,U.XS)
    panel.add_theme_stylebox_override("panel",plate)
    U.bevel(panel,plate,U.BUTTON_LIP,U.SELECT)
    parent.add_child(panel)
    return U.row(panel,gap,BoxContainer.ALIGNMENT_CENTER)

func launcher_button(row: Control, hint: String, action: Callable) -> Button:
    var button := U.round_btn(row,"plus",hint,action,minf(item_size,U.metric(U.COMPACT)),U.ACTIVE,U.ACTIVE_INK)
    button.name = "NewWindow"
    return button

func workspace_button(row: Control, label: String, active: bool, jump := Callable()) -> Button:
    var button := U.button(row,label,jump,U.CLEAR,U.INK if active else U.SOFT,"",U.MINI,U.XS)
    # Measure every chip with the heavier face and reserve the same menu
    # affordance before switching workspaces or returning to the island.
    var width := button.get_minimum_size().x
    var arrow := 0 if companion else U.px(U.ICON_XS) + U.px(U.XS)
    button.custom_minimum_size.x = maxf(U.px(U.MINI),minf(width,U.px(U.SHORT)) + arrow)
    U.bind_appearance(button,^"theme_override_fonts/font",U.font.bind(U.HEAVY if active else U.REGULAR))
    if width > U.px(U.SHORT): button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    if active and not companion:
        U.glyph_icon(button,"down" if edge == "top" else "up",U.INK)
        U.icon_width(button,U.ICON_XS)
        U.separation(button,U.XS,&"h_separation")
        button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    return button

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
        "new":
            var open: Callable = companion.open_page.bind("launcher") if companion else desk.app.open.bind("launcher")
            launcher_button(row,L10n.text("Launcher    ")+space.keys.prefix_hint("launcher",L10n.text("Space")),open)
        "audio":
            if audio.sources: audio.button(row)
        "system":
            if preload("res://desktop/platform.gd").computer_settings():
                return _tool(row, "DockSystemTray", "sliders", "", L10n.text("Open the system tray and controls"), desk.app.open.bind("system_panel"))
        "focus":
            if desk.app.work_focus.active:
                _tool(row, "ExitFocus", "moon", "", L10n.text("Resume the game    ") + space.keys.prefix_hint("focus", "P"),
                    space.set_focus.bind(false), U.ACTIVE, U.ACTIVE_INK)
        "layout":
            if companion:
                return _tool(row,"WindowOptions","settings","",L10n.text("Display options"),_options)
            var hint: String = L10n.text("Window layout    ·    ") + LayoutPicker.label(space.layout_name) + "    " + space.keys.prefix_hint("layout", "L")
            return _tool(row, "WindowOptions", space.layout_name, "", hint, _options)
        "island":
            return _location_button(row)
        _:
            desk.app.plugins.call_hook(&"dock_item",[key,row,self,count > 3 or size.x < 1680.])
    return null

func _locations_changed() -> void:
    if is_instance_valid(menu) and menu.name == "LocationMenu": dismiss()
    # The hidden walking dock already has its workspace, app and task
    # controls. Replace just its location while the ship is in transit.
    if space.desk.app.stage.travel_director and not space.showing:
        var old := bar.find_child("ReturnIsland",true,false) as Button
        if old:
            var row := old.get_parent() as Control
            var index := old.get_index()
            var compact: bool = not old.get_meta("location_label").visible
            old.free()
            var replacement := _location_button(row)
            row.move_child(replacement,index)
            if compact: _compact_tool(replacement,U.control_size(item_size))
            if _groups.get_combined_minimum_size().x <= floorf(size.x*MAX_WIDTH_FRACTION):
                _arrange.call_deferred()
                return
    _last = ""
    if space.desk.app.initialized: refresh()

func _location_bevel(button: Button, place: Dictionary) -> void:
    var face := button.get_theme_stylebox("disabled" if button.disabled else "normal")
    U.bevel(button,face,place.get("edge",U.RIBBON_EDGE),U.RULE)

func _location_button(row: Control) -> Button:
    var locations = space.desk.app.locations
    var current: Dictionary = locations.destination(locations.current_instance())
    if current.is_empty(): current = locations.current_entry()
    var can_choose: bool = not companion
    var hint: String = L10n.text("Choose location · ") + current.name
    var action: Callable = companion.play_here if companion else (space.desk.leave if space.showing else _location_menu)
    var ribbon: StringName = current.get("ribbon",U.RIBBON)
    var button := U.button(row,"",action,ribbon,U.KEYCAP,"",item_size,0,U.R_CONTROL)
    button.name = "ReturnIsland"
    _location_bevel(button,current)
    var group := U.row(button,U.SNUG,BoxContainer.ALIGNMENT_CENTER)
    U.fill(group)
    var art := U.texture(group,null,U.control_size(item_size))
    U.bind_icon(art,space.desk.app.ui.location_badge.bind(current))
    art.name = current.get("kind", current.id).capitalize() + "Art"
    var caption: String = L10n.text("Play here") if companion else current.name
    var label := U.txt(group,caption,U.LEAD,U.KEYCAP,U.HEAVY)
    button.set_meta("location_label",label)
    if can_choose:
        button.gui_input.connect(_location_context.bind(button))
    button.custom_minimum_size.x = group.get_combined_minimum_size().x + U.px(U.XL)
    if button.custom_minimum_size.x > U.px(U.LIMIT):
        button.custom_minimum_size.x = U.px(U.LIMIT)
        U.inset_x(group,U.SM)
        U.trim(label)
    if space.showing:
        var key: String = space.keys.prefix_hint("back","Shift + Esc")
        hint = L10n.text("Return to ") + current.name + ("    " + key if key else "")
    if companion: hint = L10n.text("Play here")
    button.tooltip_text = hint
    button.accessibility_name = hint
    if space.showing and can_choose:
        button.accessibility_description = L10n.text("Right-click or press Shift + F10 to choose a location")
        button.tooltip_text += "\n" + button.accessibility_description
    return button

func _location_context(event: InputEvent, button: Button) -> void:
    if not space.app_keys.context_event(event): return
    button.accept_event()
    _location_menu()

func context_key(event: InputEventKey) -> bool:
    if not space.app_keys.context_event(event): return false
    var button := get_viewport().gui_get_focus_owner() as Button
    if not button or not bar.is_ancestor_of(button): return false
    if button.name == &"ReturnIsland" and not companion: _location_menu()
    elif button in _tasks.values(): _task_menu(event,_tasks.find_key(button))
    else: return false
    return true

func _location_menu() -> void:
    if not _menu("LocationMenu"): return
    menu.accessibility_name = L10n.text("Choose location")
    var locations = space.desk.app.locations
    var here: String = locations.current_instance()
    var current: Dictionary = locations.destination(here)
    var places: Array[Dictionary] = []
    if current: places.append(current)
    var kinds := {}
    for place: Dictionary in locations.destinations():
        if kinds.has(place.kind): continue
        kinds[place.kind] = true
        if place.id != here: places.append(place)

    var body := U.col(menu,U.SM)
    U.min_width(body,U.PICKER)
    var list := U.col(body,U.SM)
    var selected: Button
    for place: Dictionary in places:
        var ribbon: StringName = place.get("ribbon",U.RIBBON)
        var button := U.button(list,place.name,_choose_location.bind(place.id),ribbon,U.KEYCAP,"",U.LARGE,U.MD,U.R_CONTROL,U.BODY)
        button.name = "DockDestination_" + place.id
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        button.tooltip_text = place.name
        if place.id == here: U.set_choice(button,true,true,ribbon)
        _location_bevel(button,place)
        U.bind_icon(button,space.desk.app.ui.location_badge.bind(place))
        U.icon_width(button,U.ICON_XL)
        if place.id == here: selected = button
    var browse := U.button(body,L10n.text("All locations"),_open_travel,U.FACE,U.INK,"location",U.ACTION,U.MD)
    browse.name = "DockAllLocations"
    browse.alignment = HORIZONTAL_ALIGNMENT_LEFT
    U.icon_width(browse,U.ICON_XL)
    var dock_rect := bar.get_rect()
    var available := size.y - dock_rect.end.y if edge == "top" else dock_rect.position.y
    available -= U.px(U.SECTION)
    var full_height := menu.get_combined_minimum_size().y
    if full_height > available:
        var scroll := U.scroll(body)
        scroll.name = "LocationChoices"
        var chrome := full_height - list.get_combined_minimum_size().y
        scroll.custom_minimum_size.y = maxf(U.px(U.ROW_SM), available - chrome)
        body.move_child(scroll,0)
        list.reparent(scroll,false)
        U.stretch(list)
    _position_menu(bar.find_child("ReturnIsland",true,false))
    _focus_menu(selected if selected else browse)

func _choose_location(id: String) -> void:
    dismiss()
    space.desk.app.locations.choose_instance(id)

func _open_travel() -> void:
    dismiss()
    space.desk.app.open("islands")

func _tool(row: Control, key: String, icon: String, title: String, hint: String, action: Callable, bg := U.CLEAR, fg := U.INK) -> Button:
    var button := U.button(row, title, action, bg, fg, icon, item_size, U.SM if title else 0, U.R_SMALL, U.CAPTION)
    button.custom_minimum_size.x = U.control_size(item_size)
    button.add_theme_constant_override("icon_max_width", _tool_icon)
    button.name = key
    button.tooltip_text = hint
    button.accessibility_name = hint
    return button

func _compact_tool(button: Button, cell: float) -> void:
    if button.has_meta("location_label"):
        var label: Label = button.get_meta("location_label")
        label.hide()
        button.custom_minimum_size.x = maxf(cell,label.get_parent().get_combined_minimum_size().x)
    else:
        button.text = ""
        button.expand_icon = true
        button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _sync_selection(rebuilt: bool) -> void:
    var selected: int = space.desk.selected if space.showing and space.desk.mode == space.desk.Mode.USE else -1
    if companion: selected = companion.active_window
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
    if active:
        for state in ["normal","hover"]:
            U.bevel(button,button.get_theme_stylebox(state),U.RIBBON_EDGE,U.RULE)
    if button.has_meta("update_glyph"): button.get_meta("update_glyph").call(fg)
    for label: Label in button.get_meta("labels", []): U.font_color(label, fg)

func _workspace_strip(row: Control, numbers: Array[int]) -> void:
    var group := U.row(row,U.XXS)
    group.name = "WorkspaceStrip"
    group.accessibility_name = L10n.text("Workspaces")
    var pages = space.pages
    var current: int = pages.current()
    for number in numbers:
        var active: bool = number == companion.active_workspace if companion else space.showing and number == current
        var label: String = companion.workspaces[number].name if companion else pages.display_name(number)
        var button := workspace_button(group,label,active,_jump.bind(number))
        button.name = "Workspace%d" % number
        if companion:
            button.tooltip_text = label
            button.accessibility_name = label + (L10n.text(", active") if active else "")
            continue
        var title: String = pages.title(number)
        button.accessibility_name = title + (L10n.text(", active") if active else "")
        var key: String = space.keys.prefix_hint("page%d"%number,str(number%10))
        button.tooltip_text = title + ("    ·    " + key if key else "")
        if active:
            button.tooltip_text += L10n.text("\nClick for workspace options")
            button.accessibility_name += L10n.text(", open workspace options")

func _options() -> void:
    if not _menu("WindowOptionsMenu"): return
    var list := U.col(menu,U.SNUG)
    var current: Button
    if companion:
        _option(list,"DisplaySettings","desktop",L10n.text("Display settings"),"",func():
            dismiss()
            companion.open_page("displays", {"display": companion.connector}))
        _option(list,"MoveHere","move",L10n.text("Move here"),"",func():
            dismiss()
            companion.move_here())
    else:
        LayoutPicker.draw(list,space.layout_name,_select_layout)
        current = list.get_node(LayoutPicker.CHOICES[space.layout_name][0])
    _position_menu(bar.find_child("WindowOptions",true,false))
    _focus_menu(current)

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

func _rename_workspace() -> void:
    if not _menu("RenameWorkspace"): return
    menu.set_meta("owner",space.computer)
    var list := U.col(menu,U.GAP)
    U.min_width(list,U.LIMIT)
    var index: int = space.pages.current()
    U.txt(list,L10n.text("Rename workspace"),U.BODY,U.INK,U.HEAVY)
    var field := U.input(list,space.pages.default_name(index),space.pages.custom_name(index),U.ACTION)
    field.name = "WorkspaceName"
    field.accessibility_name = L10n.text("Workspace name")
    field.max_length = space.pages.MAX_NAME_LENGTH
    var save := func():
        if not space.pages.rename(index,field.text): return
        dismiss()
        refresh()
        _focus_switcher()
    var footer := U.row(list,U.SM,BoxContainer.ALIGNMENT_END)
    U.button(footer,L10n.text("Cancel"),close_focused_menu,U.FACE,U.INK,"",U.COMPACT)
    U.button(footer,L10n.text("Save"),save,U.ACTIVE,U.ACTIVE_INK,"check",U.COMPACT).name = "SaveWorkspaceName"
    field.text_submitted.connect(func(_text): save.call())
    _position_menu(active_workspace_button())
    field.grab_focus()
    field.select_all()

func _focus_switcher() -> void:
    var switcher := active_workspace_button()
    if switcher: switcher.grab_focus()

func active_workspace_button() -> Button:
    return bar.find_child("Workspace%d" % space.pages.current(),true,false) as Button

func _jump(index: int) -> void:
    if companion:
        dismiss()
        companion.choose_workspace(index)
    elif space.showing and index == space.pages.current():
        _computers()
    else:
        dismiss()
        space.pages.go(index)

func _waiting(info: Dictionary) -> bool:
    var crew = space.desk.app.modules.get("crew")
    return crew and crew.needs_attention(info.token)

func _tip(id: int) -> String:
    if companion: return companion.info(id).title
    var info: Dictionary = space.feeds.info(id)
    var verb := "Restore" if space.hidden(id) else ("Minimize" if space.showing and id == space.desk.selected else "Focus")
    return verb + " " + space.sessions.window_title(info) + "    ·    " + space.pages.title(space.pages.number(id)) + ("   ·   Needs your input" if _waiting(info) else "")

func _task_tip(button: Button, id: int) -> void:
    button.accessibility_name = _tip(id)
    var key: String = button.get_meta("app_key","")
    if key: button.accessibility_name += L10n.text("    ·    Launch shortcut ") + key
    button.tooltip_text = button.accessibility_name + L10n.text("\nRight-click or Shift + F10 for window actions")

func _label(info: Dictionary, ids: Array[int]) -> String:
    if companion and info.kind.is_empty(): return info.title
    var instance := int(info.get("instance",0))
    for sibling in ids:
        var item := _task_info(sibling)
        if item.token != info.token and item.kind == info.kind and int(item.instance) == instance:
            var title := Apps.caption(info)
            if title: return title
    var alias: String = space.sessions.nickname(info)
    if alias: return alias
    return str(_choice(Apps.presentation_kind(info))[1])


func _task_icon(info: Dictionary, color: StringName) -> Texture2D:
    if info.kind.is_empty(): return U.glyph_texture("grid",color)
    return space.desk.controls.window_icon(info,color)

func _task(row: Control, id: int, ids: Array[int], keys: Dictionary) -> void:
    var info := _task_info(id)
    var minimized: bool = companion.windows[id].get("hidden", false) if companion else space.hidden(id)
    var button := U.button(row,"",_press.bind(id),U.CLEAR,U.INK,"",item_size,0,U.R_CONTROL)
    button.name = "Window%d" % id
    var cell := U.control_size(item_size)
    button.custom_minimum_size.x = cell
    var key: String = keys.get(info.kind,"")
    button.set_meta("app_key",key)
    _task_tip(button,id)
    button.gui_input.connect(_task_menu.bind(id))
    _tasks[id] = button
    var named := app_titles == "show"
    var group := U.row(button,U.SM,BoxContainer.ALIGNMENT_CENTER)
    U.fill(group,U.XS if named else 0)
    var art := U.texture(group,null,minf(_app_icon,U.control_size(item_size) - 4.))
    var update_glyph := func(color: StringName): U.bind_icon(art,_task_icon.bind(info,color))
    update_glyph.call(U.INK)
    # Only fallback symbols follow the selected task's text color.
    if art.texture and art.texture.has_meta(U.Ink.LINE_GLYPH): button.set_meta("update_glyph",update_glyph)
    var instance := int(info.get("instance",0))
    if named:
        var label := U.txt(group,_label(info,ids),U.SMALL,U.INK,U.HEAVY)
        var labels: Array[Label] = [label]
        # A shortened app name must never hide which copy this button raises.
        if instance and not space.sessions.nickname(info):
            var number_label := U.txt(group,str(instance+1),U.SMALL,U.INK,U.HEAVY)
            number_label.name = "Instance"
            labels.append(number_label)
        button.custom_minimum_size.x = maxf(cell,minf(U.px(U.WIDE),ceilf(group.get_combined_minimum_size().x) + U.px(U.LG)))
        button.set_meta("window_label",U.trim(label))
        button.set_meta("labels",labels)
    if minimized:
        var dash := U.panel(button,U.GOLD,U.R_TRACK)
        U.anchor(dash,PRESET_CENTER_BOTTOM,Vector2(18,3),Vector2(0,-2))

func _press(id: int) -> void:
    dismiss()
    if companion: companion.task_action(id, "minimize" if companion.active_window == id else "focus")
    elif space.showing and id == space.desk.selected: space.minimize(id)
    else: space.desk.focus_screen(id)

func _task_menu(event: InputEvent, id: int) -> void:
    if not space.app_keys.context_event(event): return
    _tasks[id].accept_event()
    if not _menu("WindowActions%d" % id): return
    var state := _task_state(id)
    menu.set_meta("task_slot", id)
    menu.set_meta("task_state", state)
    var list := U.col(menu,U.XS)
    U.min_width(list,U.LIMIT)
    var keys = space.keys
    var restore: Callable = companion.task_action.bind(id,"focus") if companion else space.desk.focus_screen.bind(id)
    var maximize: Callable = companion.task_action.bind(id,"maximize") if companion else space.zoom.bind(id)
    var minimize: Callable = companion.task_action.bind(id,"minimize") if companion else space.minimize.bind(id)
    var close: Callable = companion.task_action.bind(id,"close") if companion else space.close_app.bind(id)
    if state.minimized:
        _option(list,"RestoreApp","up",L10n.text("Restore"),"",_window_action.bind(restore))
    else:
        _option(list,"MaximizeApp","collapse" if state.maximized else "full",L10n.text("Restore layout") if state.maximized else L10n.text("Maximize"),
            "" if companion else keys.hint("maximize",""),_window_action.bind(maximize))
        _option(list,"MinimizeApp","minus",L10n.text("Minimize"),"" if companion else keys.hint("minimize",""),_window_action.bind(minimize))
        if state.get("spatial",false):
            var place: Dictionary = space.desk.app.locations.current_entry()
            var label: String = L10n.text("View on the island") if place.id == "island" else L10n.text("View in ") + place.name
            _option(list,"ShowInWorld",place.icon,label,"",_window_action.bind(space.desk.show_in_world.bind(id)))
    _option(list,"CloseApp","close",L10n.text("Close app"),"" if companion else keys.hint("close",""),_window_action.bind(close))
    var kind: String = _task_info(id).kind
    if not companion and Apps.available(kind):
        _option(list,"EditAppShortcut","keyboard",L10n.text("App keyboard shortcut"),_tasks[id].get_meta("app_key",""),
            _window_action.bind(space.app_keys.edit.bind(kind)))
    _position_menu(_tasks[id])
    _focus_menu()

func _task_state(id: int) -> Dictionary:
    if companion:
        var native: Dictionary = companion.windows.get(id, {})
        return {"token":str(id),"minimized":native.get("hidden",false),"maximized":native.get("fullscreen",false)}
    return {
        "token": space.feeds.info(id).get("token", ""),
        "minimized": space.hidden(id),
        "maximized": space.zoomed == id and not space.compact_agent(id),
        "spatial": space.desk.spatial_available(),
    }

func _task_menu_matches() -> bool:
    var id: int = menu.get_meta("task_slot")
    if companion: return companion.windows.has(id) and menu.get_meta("task_state") == _task_state(id)
    return space.belongs(space.feeds.info(id), space.computer) and menu.get_meta("task_state") == _task_state(id)

func _task_info(id: int) -> Dictionary:
    return companion.info(id) if companion else space.feeds.info(id)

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

func _computers() -> void:
    if not _menu("Workspaces"): return
    var list := U.col(menu,U.GAP)
    U.min_width(list,U.LIMIT)
    var rename := _option(list,"NameWorkspace","edit",L10n.text("Rename workspace"),"",_rename_workspace)
    var quiet: bool = space.desk.app.work_focus.active
    var focus := _option(list,"WorkFocus","moon",L10n.text("Focus mode"),space.keys.prefix_hint("focus","P"),_focus,quiet)
    focus.tooltip_text = L10n.text("Resume the game and audio") if quiet else L10n.text("Pause the game and mute its audio")
    _option(list,"KeyboardShortcuts","keyboard",L10n.text("Keyboard shortcuts"),space.keys.prefix_hint("keys","K","/"),space.palette.open)
    _option(list,"CustomizeDock","sliders",L10n.text("Customize dock"),"",space.desk.app.open.bind("dock_settings"))
    _option(list,"WindowSettings","settings",L10n.text("Window layout"),LayoutPicker.label(space.default_layout()),space.desk.app.open.bind("window_settings"))
    var available := size.y - bar.size.y - absf(bar.resting.y if edge == "top" else size.y-bar.get_rect().end.y) - U.px(U.SECTION)
    if menu.get_combined_minimum_size().y>available:
        var scroller := U.scroll(menu)
        scroller.custom_minimum_size = Vector2(list.get_combined_minimum_size().x+U.px(U.LG),
            maxf(U.px(U.ROW_SM),available-U.px(U.LG)*2))
        list.reparent(scroller,false)
        U.stretch(list)
    _position_menu(active_workspace_button())
    _focus_menu(rename)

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
    var over := _over_groups(event.position) or (is_instance_valid(menu) and menu.get_global_rect().has_point(event.position))
    var captured := _captured
    if event is InputEventMouseMotion and not event.button_mask & MOUSE_BUTTON_MASK_LEFT: _captured = false
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        _captured = event.pressed and over
    if not over and event is InputEventMouseButton and event.pressed: dismiss()
    _schedule_hide()
    return over or captured

func _over_groups(at: Vector2) -> bool:
    if _scroll:
        if not _scroll.get_global_rect().has_point(at): return false
        var scrollbar := _scroll.get_h_scroll_bar()
        if scrollbar.visible and scrollbar.get_global_rect().has_point(at): return true
    for panel: Control in _groups.get_children():
        if panel.get_global_rect().has_point(at): return true
    return false
