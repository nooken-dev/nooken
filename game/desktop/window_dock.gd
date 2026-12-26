extends Control
## One dock follows the current computer across the island and flat app views.
const Apps = preload("res://desktop/linux_apps.gd")
const U = preload("res://ui/paint.gd")
const LayoutPicker = preload("res://desktop/layout_picker.gd")
const Motion = preload("res://ui/hud_motion.gd")
const Config = preload("res://config/game_config.gd")
const Items = preload("res://desktop/dock_items.gd")
const Kit = preload("res://ui/bars/kit.gd")
const DockView = preload("res://ui/bars/dock_view.gd")
const Fit = preload("res://desktop/dock_layout.gd")
const Status = preload("res://desktop/dock_status.gd")
const SECTION := "desktop.dock"
const EDGES := ["top", "bottom"]
const VISIBILITY_MODES := ["reserved", "overlay", "auto_hide"]
const APP_TITLE_MODES := ["show", "hide", "auto"]
const CHOICES := {"position":EDGES, "density":["standard","compact"], "width":["fit","full"],
    "visibility":VISIBILITY_MODES, "app_titles":APP_TITLE_MODES}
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
var status := Status.new()
var layout := Fit.new()
var config_revision := 0
var source_config := -1
var item_size := 42
var caption_size := U.CAPTION
var edge := "top"
var visibility_mode := "reserved"
var app_titles := "auto"
var compact := false
var full_width := false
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
var _groups: HBoxContainer
var _reserved := 0.
var _reserved_edge := ""
var _active_task := -1
var _next_audio := 0
var _captured := false
var _activating: Button
var _last := ""
var _clients := {}
var _fitted_tasks := {}
var _tasks := {}
var _minimized: Array[int] = []
var _needs_fit := false

func setup(manager, display = null) -> void:
    space = manager
    companion = display
    apply_config()
    audio.setup(self)
    status.setup(self)
    layout.setup(self)
    space.desk.app.locations.changed.connect(_locations_changed)
    name = "WindowDock"
    hide()
    U.fill(self)
    _setup_shelf()
    if not companion: U.watch_palette(self,_invalidate_task_fit)
    bar.minimum_size_changed.connect(_arrange.call_deferred)
    resized.connect(_resized)
    get_viewport().size_changed.connect(_canvas_resized)
    _canvas_resized()
    get_window().mouse_exited.connect(_pointer_left)

func _setup_shelf() -> void:
    mouse_filter = MOUSE_FILTER_IGNORE
    bar.name = "Shelf"
    bar.mouse_filter = MOUSE_FILTER_IGNORE
    bar.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
    add_child(bar)

func preference(key: String) -> String:
    match key:
        "position": return edge
        "density": return "compact" if compact else "standard"
        "width": return "full" if full_width else "fit"
        "visibility": return visibility_mode
    return app_titles

func _setting(settings: Dictionary, key: String, fallback: String) -> String:
    var saved: Variant = settings.get("dock_"+key)
    return Config.preferred({key: saved if saved in CHOICES[key] else null},SECTION,key,fallback,CHOICES[key])

func apply_config() -> void:
    var settings: Dictionary = space.desk.app.db.settings
    config_revision += 1
    if companion: source_config = space.dock.config_revision
    edge = _setting(settings,"position","top")
    compact = _setting(settings,"density","standard") == "compact"
    full_width = _setting(settings,"width","fit") == "full"
    visibility_mode = _setting(settings,"visibility","reserved")
    app_titles = _setting(settings,"app_titles","auto")
    var saved_items: Variant = settings.get("dock_items")
    items = Items.clean(Config.preferred({"items": saved_items if saved_items is Array else null}, SECTION, "items", Items.DEFAULT))
    item_size = Config.integer(SECTION, "item_size_px", 42, 28, 64)
    _pad = Config.integer(SECTION, "vertical_padding_px", 7, 0, 18)
    _edge_margin = Config.number(SECTION,"edge_margin_px",-1.,-1.,96.)
    _app_margin = Config.number(SECTION,"app_edge_margin_px",6.,0.,96.)
    _gap = Config.integer(SECTION, "item_gap_px", 4, 0, 14)
    if compact:
        item_size = mini(item_size,U.metric(U.MINI))
        _pad = mini(_pad,U.metric(U.XS))
        _gap = mini(_gap,U.metric(U.XXS))
    _tool_icon = mini(item_size - 4, Config.integer(SECTION, "tool_icon_px", 24, 10, 40))
    _app_icon = minf(item_size - 4., Config.number(SECTION, "app_icon_px", 32., 12., 44.))
    if compact:
        _tool_icon = mini(_tool_icon,U.metric(U.ICON_MD))
        _app_icon = minf(_app_icon,U.metric(U.ICON_MD))
    _last = ""

func reserved_height() -> float:
    if visibility_mode != "reserved" or not _has_items: return 0.
    if _bars_mode():
        # Bars on a side keep the full height for windows.
        if _bars().dock_vertical(): return 0.
        return (bar.get_combined_minimum_size().y * bar.scale.y + 2. * Kit.n("edge_px")) / Kit.density
    var spacing := Config.number("ui.sizing", "spacing_scale", 1., .6, 1.35)
    var cell_height := U.control_size(item_size) + 2. * _pad * spacing
    return maxf(cell_height, bar.get_combined_minimum_size().y) + _app_margin + _edge_reserve

# Local playback can start before the first app or monitor is created.
func _process(dt: float) -> void:
    if companion and not companion.visible: return
    # A dock containing only device controls starts empty until its first reading.
    if (_shown or not _has_items) and space.desk.app.initialized: status.tick(dt)
    var now := Time.get_ticks_msec()
    if _hide_at and now >= _hide_at:
        _hide_at = 0
        if _auto_hide and not _keeps_dock_open(): _set_present(false)
    if now<_next_audio or not space.desk.app.initialized: return
    _next_audio = now+74
    audio.poll(now)

func dismiss() -> bool:
    if not is_instance_valid(menu): return false
    status.close()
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
    var return_focus: bool = not _auto_hide or menu.get_meta(&"keyboard_origin",false) or _over_groups(_pointer)
    dismiss()
    if not return_focus: return
    if trigger and not trigger.is_visible_in_tree(): trigger = layout.more
    if trigger and trigger.is_visible_in_tree(): trigger.grab_focus()

func _focus_menu(initial: Control = null) -> void:
    var choices: Array[Control] = []
    for control: Control in menu.find_children("*","Control",true,false):
        if not control.is_visible_in_tree() or control.focus_mode != Control.FOCUS_ALL: continue
        # A device reading briefly disables its mute action and slider. Keep
        # those controls in the traversal order once the first reply arrives.
        if (control is Button and (not control.disabled or menu.has_meta(&"device"))) \
                or (control is Slider and (control.editable or control == initial)):
            choices.append(control)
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

func _place(panel: Control, at: Vector2) -> void:
    panel.size = panel.get_combined_minimum_size()
    var margin := Vector2.ONE * U.px(U.SM)
    panel.position = at.round().clamp(margin, (size - panel.size - margin).max(margin))

func _canvas_resized() -> void:
    # A companion window can emit a last resize after detaching its dock.
    if not is_inside_tree(): return
    # A small window can shrink a 1600-wide canvas without changing the
    # logical dock width. Keep numerals readable at the new display scale.
    var scale_y := get_viewport().get_final_transform().get_scale().y
    var next := U.SMALL if U.px(U.CAPTION) * scale_y < U.px(U.MICRO) else U.CAPTION
    if next == caption_size: return
    caption_size = next
    _last = ""
    if _shown: refresh.call_deferred()

func _resized() -> void:
    _arrange()
    if _shown: refresh.call_deferred()

## The bar HUD from the interface recipe places this dock among its bars.
func _bars() -> Object:
    return space.desk.app.ui.get("bars")

func _bars_mode() -> bool:
    # Docks on other displays keep the stock shelf; the bars belong to the main screen.
    if companion: return false
    var bars = _bars()
    return bars != null and bars.enabled

func _arrange() -> void:
    if _bars_mode():
        _arrange_bars()
        return
    bar.scale = Vector2.ONE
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
    layout.center_title()
    if not companion: _reserve_hud_space()
    _align_menu()
    var height := reserved_height()
    if not is_equal_approx(_reserved,height) or _reserved_edge != edge:
        _reserved_edge = edge
        _reserved = height
        if companion: companion.apps._resize_views.call_deferred()
        elif space.showing: space.reflow.call_deferred()

func shelf_inset(height: float, app_edge: bool) -> float:
    if _previewing: return U.px(U.SM)
    var inset := _app_margin if app_edge else _edge_margin
    if inset >= 0.: return inset
    if full_width: return U.px(U.SM)
    var top := edge == "top"
    var hud = space.desk.app.ui
    return maxf(0., hud.shortcut_margin(top).y + (U.control_size(hud.shortcut_side(top)) - height) * .5)

func _arrange_bars() -> void:
    var bars = _bars()
    if not bars.placed.is_connected(_arrange): bars.placed.connect(_arrange)
    bar.scale = Vector2.ONE / Kit.density
    var extent := bar.get_combined_minimum_size()
    var rect: Rect2 = bars.dock_rect(extent)
    edge = "top" if rect.get_center().y < Kit.screen.y * .5 else "bottom"
    bar.size = extent
    # The dock and the HUD share one canvas; the root offsets by the play area.
    var origin := get_global_rect().position
    bar.resting = (rect.position / Kit.density - origin).round()
    _at_app_edge = space.showing
    _edge_offset = 0.
    _pose_shelf(bar.phase)
    space.desk.app.ui.reserve_dock(Rect2(),edge == "top",false)
    _align_menu()
    var height := reserved_height()
    if not is_equal_approx(_reserved,height):
        _reserved = height
        if space.showing: space.reflow.call_deferred()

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
    # A fullscreen app and a flight both cover the island. Keep the shelf's
    # resting area so hiding it does not rebuild every shortcut twice.
    var covered: bool = space.fullscreen_id >= 0 and _has_items and visibility_mode != "auto_hide"
    var reserved: bool = _shown or covered or space.desk.app.stage.travel_director != null
    var bounds := resting_rect() if reserved else Rect2()
    # An auto-hidden dock still owns its edge, so Auto pockets don't jump while it slides.
    space.desk.app.ui.reserve_dock(bounds,top,_has_items)


func resting_rect() -> Rect2:
    return Rect2(bar.resting,bar.size) if not _previewing else Rect2()


func _pose_shelf(phase: float) -> void:
    bar.phase = phase
    var offset := phase * phase
    var travel := -bar.resting.y - bar.size.y * bar.scale.y - 8. if edge == "top" else size.y - bar.resting.y + 8.
    bar.position = bar.resting + Vector2(0.,_edge_offset + (travel * offset if bar.slides else 0.))
    bar.modulate.a = 1. - offset
    if companion: companion.request_frame()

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
        if not companion: _reserve_hud_space()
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

func _invalidate_task_fit() -> void:
    _needs_fit = true
    _fitted_tasks.clear()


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
        _previewing, audio.sources.is_empty(), _bars_mode(), Kit.screen if _bars_mode() else Vector2.ZERO,
        [_bars().layout.bars, _bars().layout.options] if _bars_mode() else [], str(desk.app.ui.shortcuts.pins) if _bars_mode() else "", Kit.Palette.dark])
    var clients := {}
    var minimized: Array[int] = []
    for id in ids:
        var info: Dictionary = space.feeds.info(id)
        clients[id] = [info.token, info.get("kind",""), Apps.presentation_kind(info), space.pages.number(id), space.sessions.nickname(info), _waiting(info)]
        if space.hidden(id): minimized.append(id)
        if is_instance_valid(_tasks.get(id)):
            var task: Button = _tasks[id]
            _task_tip(task, id)
            if task.has_meta("window_label"):
                var label: Label = task.get_meta("window_label")
                var text := _label(info,members)
                if label.text != text:
                    label.text = text
                    _needs_fit = true
    var minimized_changed := minimized != _minimized
    var rebuilt := key != _last or clients != _clients
    if not rebuilt and ids != _clients.keys():
        rebuilt = minimized_changed or not _reorder_tasks(members,contributions)
    elif not rebuilt and minimized_changed:
        rebuilt = not _sync_minimized(minimized)
    _clients = clients
    _minimized = minimized
    if rebuilt:
        _last = key
        _needs_fit = false
        _build(members,pages,not ids.is_empty())
        _fitted_tasks = _task_measurements()
        _arrange.call_deferred()
    elif _at_app_edge != space.showing:
        _arrange.call_deferred()
    _sync_selection(rebuilt,minimized_changed)
    _sync_visibility(space.showing)

func _sync_minimized(minimized: Array[int]) -> bool:
    # A full fit remeasures changed labels and restores the original slots before
    # promoting a task from More. Keep menu and in-progress input handling there.
    if _needs_fit or layout.more or _previewing or _captured or is_instance_valid(menu): return false
    if not layout.settled() or not status.refresh_existing(): return false
    var hovered := get_viewport().gui_get_hovered_control()
    if hovered and bar.is_ancestor_of(hovered):
        if not hovered.has_meta(&"task_slot"): return false
        # Release the old hover and tooltip until the next motion, as replacing
        # the button did, without losing keyboard or pointer focus.
        var filter := hovered.mouse_filter
        hovered.mouse_filter = MOUSE_FILTER_IGNORE
        hovered.mouse_filter = filter
        var face := hovered.get_theme_stylebox("normal") as U.Surface
        if face: face.finish_tint()
    for id: int in _tasks:
        if (id in minimized) != (id in _minimized):
            _set_minimized(_tasks[id],id in minimized)
    return true


# A title-only refresh updates the text without remeasuring its button. Compare
# with the inputs at the last fit, even if the text was updated several frames ago.
func _task_measurements() -> Dictionary:
    var fitted := {}
    for id: int in _tasks:
        var info: Dictionary = space.feeds.info(id)
        fitted[id] = [info.kind,info.get("title",""),info.get("exe",""),_tasks[id].custom_minimum_size]
    return fitted


func _shelf_settled() -> bool:
    if is_instance_valid(menu) or _captured or _over_groups(_pointer) or bar.tween or _edge_tween: return false
    for button: Button in bar.find_children("*","Button",true,false):
        if button.has_focus() or button.get_draw_mode() != BaseButton.DRAW_NORMAL or button.modulate.a != 1.: return false
        var face := button.get_theme_stylebox("normal") as U.Surface
        if face and face.transition and face.transition.get_ref(): return false
        # Workspace underlines can still be fading after the pointer has left.
        if button.has_meta(&"number"):
            var mark := button.get_node("WorkspaceMark") as Control
            if mark.modulate.a != float(button.get_meta(&"current")) or not is_zero_approx(mark.offset_left + mark.offset_right):
                return false
    return true


func _reorder_tasks(members: Array[int], contributions: Array) -> bool:
    if not space.showing or space.layout_name != "tiled" or space.desk.mode != space.desk.Mode.USE \
            or space.desk.selected != _active_task or not _shown or _previewing or _auto_hide: return false
    if compact or full_width or Items.SPLITTER in items or layout.more or audio.sources: return false
    # The bundled watch reports false while it contributes no control.
    if contributions and contributions != [false]: return false
    if members.size() != _tasks.size() or members == _tasks.keys() or not _tasks.has_all(members): return false
    var strip := bar.find_child("TaskStrip",true,false) as HBoxContainer
    if not strip or strip.get_child_count() != members.size() or not _shelf_settled(): return false
    var keys: Dictionary = space.app_keys.assignments()
    var ordered := {}
    for id in members:
        var button: Button = _tasks[id]
        var info: Dictionary = space.feeds.info(id)
        if not is_instance_valid(button) or button.get_parent() != strip or not button.visible \
                or _waiting(info) or button.get_meta("app_key") != keys.get(info.kind,""): return false
        ordered[id] = button
    if _fitted_tasks != _task_measurements(): return false
    # move_child queues the HBox sort. Keep iteration and keyboard order in sync.
    for index in members.size():
        var button: Button = ordered[members[index]]
        if button.get_index() != index: strip.move_child(button,index)
    _tasks = ordered
    return true


func _sync_visibility(in_apps: bool) -> void:
    var was_auto := _auto_hide
    _auto_hide = _has_items and not _previewing and in_apps and visibility_mode == "auto_hide"
    if not _auto_hide:
        _set_present(_has_items)
    elif not was_auto:
        _set_present(_at_reveal_edge())
    _schedule_hide()

func _refresh_display() -> void:
    if companion.apps.fullscreen_id >= 0:
        _auto_hide = false
        _hide_at = 0
        _set_present(false)
        return
    var ids: Array[int] = []
    for id: int in companion.windows: ids.append(id)
    var pages: Array[int] = []
    for index in companion.workspaces.size(): pages.append(index)
    source_revision = Apps.revision
    if is_instance_valid(menu) and menu.has_meta("task_slot") and not _task_menu_matches(): dismiss()
    var key := str([source_revision, size, companion.workspaces, companion.active_workspace, audio.sources.is_empty(), space.dock.config_revision])
    for id in ids:
        var info := _task_info(id)
        key += str([id,info.token,Apps.presentation_kind(info),companion.windows[id].hidden,space.sessions.nickname(info)])
        if is_instance_valid(_tasks.get(id)):
            var task: Button = _tasks[id]
            _task_tip(task,id)
            if task.has_meta("window_label"): task.get_meta("window_label").text = _label(info,ids)
    var rebuilt := key != _last
    if rebuilt:
        apply_config()
        _last = key
        _build(ids, pages, not ids.is_empty())
        _arrange.call_deferred()
    _sync_selection(rebuilt)
    _sync_visibility(not companion.windows.is_empty())
    companion._repaint()

func window_order() -> Array[int]:
    if Items.APPLICATIONS not in items and not _bars_mode(): return []
    return space.pages.members()

func _build(ids: Array[int], pages: Array[int], has_open_apps: bool) -> void:
    # Background app and activity changes can rebuild the controls while a
    # menu is open. Keep the menu when its actions still apply.
    if is_instance_valid(menu):
        var keep: bool = menu.has_meta("task_slot") \
            or status.keep_menu(menu) \
            or menu.name == "LocationMenu" \
            or (menu.name == "SoundMenu" and not audio.sources.is_empty()) \
            or (menu.name == "RenameWorkspace" and menu.get_meta("owner", "") == space.computer) \
            or (menu.name == "WindowLauncher" and menu.get_meta("owner", "") == space.launch_owner())
        if not keep: dismiss()
    var focused := get_viewport().gui_get_focus_owner()
    var restore := focused.name if focused and bar.is_ancestor_of(focused) else &""
    var pointer_focus := focused != null and not focused.has_focus(true)
    _tasks.clear()
    status.begin()
    if _bars_mode():
        _build_bars(ids, pages)
        return
    bar.scale = Vector2.ONE
    U.clear(bar)
    _groups = U.row(bar,U.GAP,BoxContainer.ALIGNMENT_CENTER)
    var row := _dock_group()
    var count := ids.size() if Items.APPLICATIONS in items else 0
    var keys: Dictionary = space.app_keys.assignments()
    for key in items:
        if key == Items.SPLITTER:
            row = _dock_group()
            continue
        var before := row.get_child_count()
        if key == Items.APPLICATIONS:
            if count:
                var strip := U.row(row,_gap,BoxContainer.ALIGNMENT_CENTER)
                strip.name = "TaskStrip"
                for id in ids: _task(strip,id,ids,keys)
        elif key == "workspace":
            if pages: _workspace_strip(row,pages)
        elif key != "new" or not has_open_apps or companion:
            _add_item(row,key,count)
        if row.get_child_count() > before:
            row.get_child(-1).set_meta(&"dock_item",key)

    _has_items = layout.fit()
    for control: Button in bar.find_children("*","Button",true,false):
        control.focus_exited.connect(_schedule_hide.call_deferred)
    if _previewing:
        _groups.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    elif restore:
        var next := bar.find_child(restore,true,false) as Button
        if next and not next.visible: next = layout.more
        if next and next.is_visible_in_tree(): next.grab_focus(pointer_focus)
    if is_instance_valid(menu) and menu.has_meta("anchor") and not bar.find_child(menu.get_meta("anchor"), true, false):
        dismiss()

## The spec dock: desks, the desk's apps and the Apps button on one 64 px bar.
func _build_bars(ids: Array[int], pages: Array[int]) -> void:
    layout.reset()
    U.clear(bar)
    var bars = _bars()
    var vertical: bool = bars.dock_vertical()
    _groups = HBoxContainer.new()
    _groups.name = "BarsDockHost"
    _groups.mouse_filter = MOUSE_FILTER_IGNORE
    bar.add_child(_groups)
    var desks := []
    var current: int = space.pages.current()
    var numbers: Array[int] = pages.duplicate()
    if current not in numbers: numbers.append(current)
    numbers.sort()
    for number in numbers:
        var title: String = space.pages.title(number)
        var key: String = space.keys.prefix_hint("page%d" % number, str(number % 10))
        desks.append({"number": number, "label": str(number), "current": number == current,
            "tip": title + ("    " + key if key else ""), "action": _jump.bind(number)})
    # Pinned apps first, as on the island; an open window lights its pin.
    var apps: Array = bars.pinned_apps()
    var pinned := {}
    for i in apps.size(): pinned[str(apps[i].pin)] = i
    var keys: Dictionary = space.app_keys.assignments()
    var windows := {}
    for id in ids:
        var info: Dictionary = space.feeds.info(id)
        var kind := Apps.presentation_kind(info)
        var entry := {"running": not space.hidden(id), "tip": _tip(id), "action": _press.bind(id), "context": _task_menu.bind(id),
            "held": space.showing and id == space.desk.selected and space.desk.mode == space.desk.Mode.USE}
        var slot: int = pinned.get(kind, pinned.get("app_" + kind, -1))
        if slot >= 0 and not apps[slot].has("window"):
            apps[slot].merge(entry, true)
            apps[slot].window = id
            continue
        var art := DockView.app_icon(kind)
        if art: entry.merge({"icon": art[0], "tone": art[1]})
        else: entry.texture = space.desk.controls.window_icon(info, U.INK)
        entry.window = id
        apps.append(entry)
    var view := DockView.dock(_groups, {"desks": desks, "apps": apps, "options": bars.layout.options,
        "apps_action": space.desk.app.open.bind("launcher"), "apps_key": space.keys.prefix_hint("launcher", "Space"),
        "lines": bars.dock_lines(apps.size())}, vertical)
    # Window buttons keep their ids for selection, menus and tests.
    var cells := view.find_child("DockApps", true, false)
    if cells:
        for index in apps.size():
            if not apps[index].has("window"): continue
            var id: int = apps[index].window
            var button: Button = cells.get_child(index)
            button.name = "Window%d" % id
            button.set_meta("app_key", keys.get(space.feeds.info(id).kind, ""))
            _tasks[id] = button
    _has_items = bars.dock_shown()
    _groups.visible = _has_items
    if _previewing: _groups.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    if is_instance_valid(menu) and menu.has_meta("anchor") and not bar.find_child(menu.get_meta("anchor"), true, false):
        dismiss()

func _dock_group() -> HBoxContainer:
    return add_group(_groups, _ink, _pad, _gap, compact)

static func add_group(parent: Control, ink: Variant, padding: Variant, gap: Variant, small := false) -> HBoxContainer:
    var panel := PanelContainer.new()
    panel.name = "DockGroup%d" % (parent.get_child_count()+1)
    var plate := U.plate(ink,U.R_SMALL,U.XS,padding,0,U.FRAME_RIM,U.RULE) if small else U.raised_plate(ink,U.R_GROUP,U.SM,padding,U.XS)
    panel.add_theme_stylebox_override("panel",plate)
    if not small: U.bevel(panel,plate,U.BUTTON_LIP,U.SELECT)
    parent.add_child(panel)
    return U.row(panel,gap,BoxContainer.ALIGNMENT_CENTER)

func launcher_button(row: Control, hint: String, action: Callable) -> Button:
    if compact: return _tool(row,"NewWindow","plus","",hint,action,U.SUN,U.ACTIVE_INK)
    var button := U.round_btn(row,"plus",hint,action,minf(item_size,U.metric(U.COMPACT)),U.ACTIVE,U.ACTIVE_INK)
    button.name = "NewWindow"
    return button

func workspace_button(row: Control, label: String, active: bool, jump := Callable()) -> Button:
    var button := U.button(row,label,jump,U.CLEAR,U.INK if active else U.SOFT,"",
        U.MINI if compact else U.COMPACT,U.XXS,U.R_CHIP,caption_size,true,"",true)
    # Measure the heavier, selected state so switching tabs never shifts the
    # next target. Paint may already have ellipsized a long workspace name.
    var face := U.font(U.HEAVY)
    var width := ceilf(face.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,button.get_theme_font_size("font_size")).x)
    width += button.get_theme_stylebox("normal").get_minimum_size().x
    button.custom_minimum_size.x = clampf(width,U.px(U.MINI),U.px(U.SHORT))
    U.bind_appearance(button,^"theme_override_fonts/font",U.font.bind(U.HEAVY if active else U.STRONG))
    if width > U.px(U.SHORT): button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    # Indicate the current workspace without painting another pill inside the shelf.
    for state in ["hover","pressed","hover_pressed"]:
        button.add_theme_stylebox_override(state,button.get_theme_stylebox("normal"))
    var mark := _selection_mark(button,"WorkspaceMark",U.PINE if active else U.SOFT)
    if not active:
        mark.modulate.a = 0.
        button.mouse_entered.connect(_fade_mark.bind(mark,true))
        button.mouse_exited.connect(_fade_mark.bind(mark,false))
    return button

func _selection_mark(button: Button, key: String, ink: StringName) -> Control:
    var mark := U.panel(button,U.CLEAR,U.R_TRACK)
    mark.name = key
    U.bind_appearance(mark.get_theme_stylebox("panel"),^"bg_color",U.foreground.bind(ink))
    U.anchor(mark,PRESET_CENTER_BOTTOM,Vector2(U.px(U.ICON_SM),U.px(U.FOCUS)),Vector2(0,-U.px(U.RULE if compact else U.XXS)))
    return mark

func _fade_mark(mark: Control, on: bool) -> void:
    var previous: Tween = mark.get_meta(&"fade") if mark.has_meta(&"fade") else null
    if previous: previous.kill()
    var fade := U.motion(mark,func(alpha: float): mark.modulate.a = alpha,mark.modulate.a,1. if on else 0.,.12)
    if fade: mark.set_meta(&"fade",fade)

func _add_item(row: Control, key: String, count: int) -> Button:
    var desk = space.desk
    match key:
        Items.DIVIDER:
            var holder := U.pad(row,U.XS,0)
            holder.name = "Divider%d" % row.get_child_count()
            holder.set_meta("divider",true)
            var line := U.panel(holder, &"desktop.dock_divider", U.R_TRACK)
            U.min_width(line,U.RULE if compact else U.SELECT)
            U.min_height(line, U.ICON_SM if compact else U.ICON)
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
                    space.set_focus.bind(false),U.SUN if compact else U.ACTIVE,U.ACTIVE_INK)
        "layout":
            if companion:
                return _tool(row,"WindowOptions","settings","",L10n.text("Display options"),_options)
            var hint: String = L10n.text("Window layout    ·    ") + LayoutPicker.label(space.layout_name) + "    " + space.keys.prefix_hint("layout", "L")
            return _tool(row, "WindowOptions", space.layout_name, "", hint, _options)
        "island":
            return _location_button(row)
        _:
            if key in Status.ITEMS:
                status.button(row,key)
            else:
                desk.app.plugins.call_hook(&"dock_item",[key,row,self,compact or count > 3 or size.x < 1680.])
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
            var icon_only: bool = not old.get_meta("location_label").visible
            var parked := not old.visible
            old.queue_free()
            row.remove_child(old)
            var replacement := _location_button(row)
            row.move_child(replacement,index)
            replacement.set_meta(&"dock_item","island")
            if icon_only: layout.icon_only(replacement)
            if parked:
                layout.replace_parked(old,replacement)
            if _groups.get_combined_minimum_size().x <= layout.room():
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
    var button := U.button(row,"",action,U.CLEAR if compact else ribbon,U.KEYCAP,"",item_size,0,U.R_CHIP if compact else U.R_CONTROL,null,true,"",true)
    button.name = "ReturnIsland"
    if not compact: _location_bevel(button,current)
    var group := U.row(button,U.SNUG,BoxContainer.ALIGNMENT_CENTER)
    U.fill(group)
    var art := U.texture(group,null,U.ICON if compact else U.control_size(item_size))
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
    var button := U.button(row,title,action,bg,fg,icon,item_size,U.SM if title else 0,U.R_CHIP if compact else U.R_SMALL,caption_size,true,"",true)
    button.custom_minimum_size.x = U.control_size(item_size)
    button.add_theme_constant_override("icon_max_width", _tool_icon)
    button.name = key
    button.tooltip_text = hint
    button.accessibility_name = hint
    return button

func _sync_selection(rebuilt: bool, minimized_changed := false) -> void:
    var selected: int = space.desk.selected if space.showing and space.desk.mode == space.desk.Mode.USE else -1
    if companion: selected = companion.active_window
    var changed := selected != _active_task
    layout.set_title(selected)
    if compact and minimized_changed and not rebuilt:
        # A minimize/restore has always snapped the underline, even mid-fade.
        for id: int in _tasks: _highlight(_tasks[id],id == selected,false)
        _active_task = selected
        return
    if not changed and not rebuilt: return
    if not rebuilt: _highlight(_tasks.get(_active_task),false)
    _active_task = selected
    _highlight(_tasks.get(selected),true,not rebuilt)
    layout.selected(selected)

func _highlight(button: Button, active: bool, animate := true) -> void:
    if not is_instance_valid(button): return
    if _bars_mode(): return
    if compact:
        # Leave the artwork and its hover tint intact. Only keyboard focus
        # gets an outline inside this small target.
        var mark := button.get_node_or_null("TaskMark") as Control
        if not mark:
            if not active: return
            mark = _selection_mark(button,"TaskMark",U.PINE)
            mark.modulate.a = 0.
        if animate: _fade_mark(mark,active)
        else:
            if mark.has_meta(&"fade"): mark.get_meta(&"fade").kill()
            mark.modulate.a = 1. if active else 0.
        return
    var bg := U.ACTIVE if active else U.CLEAR
    var fg := U.ACTIVE_INK if active else U.INK
    U.style_button(button,bg,fg,U.R_CONTROL)
    if active:
        for state in ["normal","hover"]:
            U.bevel(button,button.get_theme_stylebox(state),U.ACTIVE_LIP,U.RULE)
    if button.has_meta("update_glyph"): button.get_meta("update_glyph").call(fg)
    if button.has_meta("window_label"): U.font_color(button.get_meta("window_label"),fg)

func _workspace_strip(row: Control, numbers: Array[int]) -> void:
    var group := U.row(row,U.XXS)
    group.name = "WorkspaceStrip"
    group.accessibility_name = L10n.text("Workspaces")
    var pages = space.pages
    var current: int = pages.current()
    for number in numbers:
        var active: bool = number == companion.active_workspace if companion else space.showing and number == current
        var label: String = companion.workspaces[number].name if companion else pages.display_name(number)
        var digit := str(companion.workspaces[number].index if companion else number)
        var button := workspace_button(group,digit if compact else label,active,_jump.bind(number))
        button.set_meta(&"number",digit)
        button.set_meta(&"current",number == (companion.active_workspace if companion else current))
        if not compact and not companion:
            # Reserve the options chevron whether or not this tab is active.
            button.custom_minimum_size.x += U.px(U.ICON_XS) + U.px(U.XXS)
            if active:
                U.glyph_icon(button,"down" if edge == "top" else "up",U.INK)
                U.icon_width(button,U.ICON_XS)
                U.separation(button,U.XXS,&"h_separation")
                button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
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
    var button := U.choice_tile(list,action,active)
    button.name = key
    button.accessibility_name = title + ("    " + hint if hint else "")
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
    if not _menu("RenameWorkspace",U.LIMIT): return
    menu.set_meta("owner",space.computer)
    var list := U.col(menu,U.GAP)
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
    var current: int = companion.active_workspace if companion else space.pages.current()
    return bar.find_child(("Desk%d" if _bars_mode() else "Workspace%d") % current,true,false) as Button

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

func task_title(id: int) -> String:
    return space.sessions.window_title(_task_info(id))

func _tip(id: int) -> String:
    var info := _task_info(id)
    var minimized: bool = companion.windows[id].hidden if companion else space.hidden(id)
    var active: bool = id == companion.active_window if companion else space.showing and id == space.desk.selected
    var verb := L10n.text("Restore") if minimized else (L10n.text("Minimize") if active else L10n.text("Focus"))
    var title: String = verb + " " + task_title(id)
    if not companion: title += "    ·    " + space.pages.title(space.pages.number(id))
    if _waiting(info): title += "   ·   " + L10n.text("Needs your input")
    return title

func _task_tip(button: Button, id: int) -> void:
    button.accessibility_name = _tip(id)
    var key: String = button.get_meta("app_key","")
    if key: button.accessibility_name += L10n.text("    ·    Launch shortcut ") + key
    button.tooltip_text = button.accessibility_name + L10n.text("\nRight-click or Shift + F10 for window actions")

func _label(info: Dictionary, ids: Array[int]) -> String:
    if companion and info.kind.is_empty(): return info.title
    var alias: String = space.sessions.nickname(info)
    var title := Apps.caption(info)
    if not title: return alias if alias else Apps.name_of(info)
    for sibling in ids:
        var item := _task_info(sibling)
        if item.token != info.token and Apps.presentation_kind(item) == Apps.presentation_kind(info):
            if not alias or space.sessions.nickname(item) == alias: return title
    return alias if alias else Apps.name_of(info)


func _task_icon(info: Dictionary, color: StringName) -> Texture2D:
    if info.kind.is_empty(): return U.glyph_texture("grid",color)
    return space.desk.controls.window_icon(info,color)

func _task(row: Control, id: int, ids: Array[int], keys: Dictionary) -> void:
    var info := _task_info(id)
    var minimized: bool = companion.windows[id].get("hidden", false) if companion else space.hidden(id)
    var button := U.button(row,"",_press.bind(id),U.CLEAR,U.INK,"",item_size,0,U.R_CHIP if compact else U.R_CONTROL,null,true,"",true)
    button.set_meta(&"task_slot",id)
    button.name = "Window%d" % id
    var cell := U.control_size(item_size)
    button.custom_minimum_size.x = cell
    var key: String = keys.get(info.kind,"")
    button.set_meta("app_key",key)
    _task_tip(button,id)
    button.gui_input.connect(_task_menu.bind(id))
    _tasks[id] = button
    var named := app_titles == "show" or (app_titles == "auto" and not compact and not full_width)
    var group := U.row(button,U.XS if compact else U.SNUG,BoxContainer.ALIGNMENT_CENTER)
    U.fill(group)
    var art := U.texture(group,null,minf(_app_icon,cell - U.px(U.XS)))
    var update_glyph := func(color: StringName): U.bind_icon(art,_task_icon.bind(info,color))
    update_glyph.call(U.INK)
    # Only fallback symbols follow the selected task's text color.
    if art.texture and art.texture.has_meta(U.Ink.LINE_GLYPH): button.set_meta("update_glyph",update_glyph)
    if named:
        var title := U.txt(group,_label(info,ids),caption_size if compact else U.SMALL,U.INK,U.HEAVY)
        title.name = "AppTitle"
        var inset := U.XS if compact else U.SM
        U.inset_x(group,inset)
        button.custom_minimum_size.x = maxf(cell,minf(U.px(U.WIDE),ceilf(group.get_combined_minimum_size().x) + U.px(inset)*2))
        var content_width := group.get_combined_minimum_size().x
        var room := button.custom_minimum_size.x - U.px(inset)*2.
        U.trim(title,maxf(0.,title.get_combined_minimum_size().x - maxf(0.,content_width - room)))
        title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        button.set_meta("window_label",title)
    else:
        layout.icon_only(button)
    if minimized: _set_minimized(button,true)

func _set_minimized(button: Button, minimized: bool) -> void:
    var dash := button.get_node_or_null("Minimized") as Panel
    if dash:
        dash.visible = minimized
        return
    if not minimized: return
    dash = U.panel(button,U.GOLD,U.R_TRACK)
    dash.name = "Minimized"
    if compact:
        U.anchor(dash,PRESET_CENTER_BOTTOM,Vector2.ONE * U.px(U.SELECT),Vector2(0,-U.px(U.RULE)))
    else:
        U.anchor(dash,PRESET_CENTER_BOTTOM,Vector2(U.px(U.ICON_SM),U.px(U.SELECT)),Vector2(0,-U.px(U.XXS)))

func _press(id: int) -> void:
    dismiss()
    if companion:
        companion.task_action(id, "minimize" if companion.active_window == id else "focus")
        return
    # Godot emits pressed before it clears the button's held state.
    _activating = _tasks.get(id)
    if space.showing and id == space.desk.selected: space.minimize(id)
    else: space.desk.focus_screen(id)
    _activating = null

func _task_menu(event: InputEvent, id: int) -> void:
    if not space.app_keys.context_event(event): return
    _tasks[id].accept_event()
    if not _menu("WindowActions%d" % id,U.LIMIT): return
    var state := _task_state(id)
    menu.set_meta("task_slot", id)
    menu.set_meta("task_state", state)
    var list := U.col(menu,U.XS)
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

func _menu(which: String, body_width: StringName = &"") -> bool:
    var same := is_instance_valid(menu) and menu.name == which
    var origin := get_viewport().gui_get_focus_owner()
    var keyboard_origin := origin != null and origin.has_focus(true)
    dismiss()
    if same: return false
    menu = U.sheet(self,U.PAPER,U.R_GROUP,U.LG,U.LG)
    menu.name = which
    if body_width: menu.set_meta(&"body_width",body_width)
    menu.set_meta(&"keyboard_origin",keyboard_origin)
    menu.minimum_size_changed.connect(_align_menu.call_deferred)
    space.desk.app.ui.open_popup(menu,menu)
    return true

func _align_menu() -> void:
    if not is_instance_valid(menu) or not menu.has_meta("anchor"): return
    var anchor: Control = bar.find_child(menu.get_meta("anchor"),true,false)
    if not anchor:
        dismiss()
    else:
        _position_menu(anchor)

func _position_menu(parent: Control) -> void:
    if not is_instance_valid(parent) or not is_instance_valid(menu): return
    menu.set_meta("anchor", parent.name)
    if not parent.is_visible_in_tree() and layout.more: parent = layout.more
    # A command opened from More has the same available width. Resize the
    # existing sheet so an active slider or text field keeps its focus.
    var width: StringName = menu.get_meta(&"body_width",&"")
    if width:
        var preferred := U.px(width) + menu.get_theme_stylebox("panel").get_minimum_size().x
        menu.custom_minimum_size.x = clampf(size.x - 2. * U.px(U.SM),0.,preferred)
    var center := get_global_transform().affine_inverse() * parent.get_global_rect().get_center()
    var extent := menu.get_combined_minimum_size()
    var gap := U.px(U.MD)
    var y := bar.resting.y + bar.size.y * bar.scale.y + gap if edge == "top" else bar.resting.y - extent.y - gap
    _place(menu, Vector2(center.x - extent.x * .5, y))

func _computers() -> void:
    if not _menu("Workspaces",U.LIMIT): return
    var list := U.col(menu,U.GAP)
    var rename := _option(list,"NameWorkspace","edit",L10n.text("Rename workspace"),"",_rename_workspace)
    var quiet: bool = space.desk.app.work_focus.active
    var focus := _option(list,"WorkFocus","moon",L10n.text("Focus mode"),space.keys.prefix_hint("focus","P"),_focus,quiet)
    focus.tooltip_text = L10n.text("Resume the game and audio") if quiet else L10n.text("Pause the game and mute its audio")
    _option(list,"KeyboardShortcuts","keyboard",L10n.text("Keyboard shortcuts"),space.keys.prefix_hint("keys","K","/"),space.palette.open)
    _option(list,"CustomizeDock","sliders",L10n.text("Customize dock"),"",space.desk.app.open.bind("dock_settings"))
    _option(list,"WindowSettings","settings",L10n.text("Window layout"),LayoutPicker.label(space.default_layout()),space.desk.app.open.bind("window_settings"))
    var others: Array[String] = []
    for window: Dictionary in space.all_windows():
        var owner: String = window.get("computer","")
        if owner == space.computer or owner in others or not space.belongs(window,owner): continue
        if others.is_empty(): U.txt(list,L10n.text("Switch computer"),U.CAPTION,U.SOFT,U.STRONG)
        others.append(owner)
        var target := _option(list,"SwitchComputer%d" % others.size(),"laptop",space.title(owner),"",space.switch_to.bind(owner))
        target.set_meta("computer",owner)
        target.tooltip_text = target.accessibility_name
    var available := size.y - bar.size.y - absf(bar.resting.y if edge == "top" else size.y-bar.get_rect().end.y) - U.px(U.SECTION)
    if menu.get_combined_minimum_size().y>available:
        var scroller := U.scroll(menu)
        scroller.custom_minimum_size.y = maxf(U.px(U.ROW_SM),available-U.px(U.LG)*2)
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
    var focus := get_viewport().gui_get_focus_owner()
    if focus and bar.is_ancestor_of(focus) and focus.has_focus(true): return true
    if not get_global_rect().has_point(_pointer): return false
    # Use the resting bounds so the pointer can cross the space between
    # the window edge and the shelf while it slides into view.
    var at := get_global_transform().affine_inverse() * _pointer
    if at.x < bar.resting.x or at.x >= bar.resting.x + bar.size.x * bar.scale.x: return false
    if edge == "top": return at.y >= 0. and at.y < bar.resting.y + bar.size.y * bar.scale.y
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
    for panel: Control in _groups.get_children():
        if panel is PanelContainer and panel.visible and panel.get_global_rect().has_point(at): return true
    return false
