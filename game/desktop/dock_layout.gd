extends RefCounted
## Fit complete controls, in the player's order, before committing a shelf to the HUD.
const U = preload("res://ui/paint.gd")
const Items = preload("res://desktop/dock_items.gd")
const Status = preload("res://desktop/dock_status.gd")
const Motion = preload("res://ui/hud_motion.gd")

var more: Button
var _dock
var _parked: Array[Button] = []
var _title: Label
var _spring: Control
var _stretch: Tween
var _shape := []
var _visible := {}
var _current_workspace := &""
var _workspace_motion: Tween


func setup(dock) -> void:
    _dock = dock


func room() -> float:
    var width: float = _dock.size.x
    var available := maxf(0.,floorf(width - U.px(U.SM) * 2.))
    # Only the island needs to keep both HUD corners clear. In app view the
    # centered shelf can use those pixels before moving a window to More.
    if _dock.full_width or _dock.space.showing or _dock.companion: return available
    return minf(available,floorf(width * _dock.MAX_WIDTH_FRACTION))


## Forget the controls of the last shelf before it is built again.
func reset() -> void:
    if _stretch: _stretch.kill()
    _spring = null
    more = null
    _title = null
    _shape = []
    _parked.clear()
    _dock.bar.custom_minimum_size = Vector2.ZERO


func fit() -> bool:
    var before: Vector2 = _dock.bar.size
    var previous := _shape
    reset()
    _shape = [_dock.full_width,_dock.compact,_dock.edge]
    _separate(true)
    if not _dock._groups.get_child_count():
        _visible.clear()
        _current_workspace = &""
        return false
    var limit := room()
    if _dock.full_width:
        # Account for the extra gap around the expanding center before fitting.
        var row: Control = _dock._groups.get_child(0).get_child(0)
        var gap := row.get_theme_constant("separation")
        if _dock._groups.get_child_count() > 1: gap = maxi(gap,_dock._groups.get_theme_constant("separation"))
        limit -= gap
    var buttons: Array[Button] = []
    buttons.assign(_dock._groups.find_children("*","Button",true,false))
    var location := _dock.bar.find_child("ReturnIsland",true,false) as Button
    if _dock.compact and location: icon_only(location)
    var title_limit := minf(limit,floorf(_dock.size.x * _dock.MAX_WIDTH_FRACTION))
    if _dock.app_titles == "auto" and _width() > title_limit:
        for task: Button in _dock._tasks.values(): icon_only(task)
    if location and _width() > limit: icon_only(location)
    if _width() > limit:
        for button in buttons:
            if not button.has_meta(&"number"): continue
            button.icon = null
            button.text = button.get_meta(&"number")
            button.custom_minimum_size.x = U.px(U.MINI)
    if _width() > limit: _overflow(buttons,limit)
    var changing: bool = _dock._shown and _dock._previewing and not previous.is_empty() and _shape != previous
    var goal := room() if _dock.full_width else _width()
    if _dock.full_width or (changing and previous[0]): _expand()
    if changing: _transition(before,goal,previous)
    else: _dock.bar.custom_minimum_size.x = goal if _dock.full_width else 0.
    _sync_entries(buttons,changing)
    return true


func _sync_entries(buttons: Array[Button], changing: bool) -> void:
    # The shelf is rebuilt when an app opens or a device appears. Preserve
    # everything already visible and introduce only the new controls.
    var last := _visible
    var source := _current_workspace
    _visible = {}
    _current_workspace = &""
    if more: buttons.append(more)
    for button in buttons:
        if not button.visible: continue
        _visible[button.name] = button
        if button.get_meta(&"current",false) and (_dock.companion or _dock.space.showing):
            _current_workspace = button.name
    if changing or last.is_empty() or not _dock._shown or U.reduced_motion: return
    var values := Motion.preferences(_dock.space.desk.app.db.settings.get("hud_animation"))
    if values.style == "instant": return
    var duration := Motion.seconds(values,true,false)
    for key in _visible:
        if last.has(key): continue
        var entry: Button = _visible[key]
        entry.modulate.a = 0.
        U.motion(entry,func(alpha: float): entry.modulate.a = alpha,0.,1.,duration)
    if source != _current_workspace and _visible.has(source) and _visible.has(_current_workspace):
        # Wait until the row is laid out. The indicator moves independently
        # of the hit areas, even when switching between unequal names.
        RenderingServer.frame_pre_draw.connect(_slide_mark.bind(source,_current_workspace,values.style,duration),CONNECT_ONE_SHOT)


func _slide_mark(source: StringName, target: StringName, style: String, duration: float) -> void:
    if not is_instance_valid(_dock) or not _dock.is_inside_tree() or target != _current_workspace: return
    var previous := _visible.get(source) as Button
    var current := _visible.get(target) as Button
    if not previous or not current: return
    var mark := current.get_node("WorkspaceMark") as Control
    if style == "fade":
        mark.modulate.a = 0.
        _workspace_motion = U.motion(mark,func(alpha: float): mark.modulate.a = alpha,0.,1.,duration)
        return
    var goal := mark.position
    mark.position.x += roundf(previous.get_global_rect().get_center().x - current.get_global_rect().get_center().x)
    _workspace_motion = U.motion(mark,mark.set_position,mark.position,goal,duration)


# Replacing the shelf cancels held actions and finishes entry and hover animations.
func settled() -> bool:
    if _workspace_motion and _workspace_motion.is_valid(): return false
    for key in _visible:
        if not is_instance_valid(_visible[key]): return false
        var button: Button = _visible[key]
        if button.modulate.a != 1.: return false
        if button.button_pressed and (button != _dock._activating or not button.is_hovered()): return false
        if button.has_meta(&"number"):
            var mark := button.get_node_or_null("WorkspaceMark")
            if mark and mark.has_meta(&"fade") and mark.get_meta(&"fade").is_valid(): return false
        if button.has_meta(&"paint_state"):
            var face := button.get_theme_stylebox("normal") as U.Surface
            if face and face.transition and face.transition.get_ref(): return false
    return true


func _transition(before: Vector2, goal: float, previous: Array) -> void:
    var values := Motion.preferences(_dock.space.desk.app.db.settings.get("hud_animation"))
    var duration := Motion.seconds(values,true,false) if values.style != "instant" else 0.
    var group: Control = _dock._groups
    # Only the empty span grows. Buttons, text and corners retain their proportions.
    if previous[0] != _dock.full_width and values.style != "fade":
        _dock.bar.custom_minimum_size.x = before.x
        _stretch = U.motion(group,_stretch_to,before.x,goal,duration,U.QUART)
        if _stretch: _stretch.tween_callback(_finish_stretch)
        else: _finish_stretch()
    else:
        _finish_stretch()
        group.modulate.a = 0.
        U.motion(group,func(alpha: float): group.modulate.a = alpha,0.,1.,duration)


func _stretch_to(width: float) -> void:
    _dock.bar.custom_minimum_size.x = roundf(width)


func _finish_stretch() -> void:
    _stretch = null
    if _dock.full_width:
        _dock.bar.custom_minimum_size.x = room()
    else:
        _dock.bar.custom_minimum_size.x = 0.
        if _spring: _spring.hide()


func _width() -> float:
    return _dock._groups.get_combined_minimum_size().x


func icon_only(button: Button) -> void:
    if button.has_meta(&"window_label"): button.get_meta(&"window_label").hide()
    if button.has_meta(&"location_label"):
        var label: Label = button.get_meta(&"location_label")
        label.hide()
    var content := button.get_child(0) as HBoxContainer
    content.offset_left = 0.
    content.offset_right = 0.
    button.custom_minimum_size.x = U.control_size(_dock.item_size)


# Hide empty strips and show exactly one divider between neighboring items.
# A splitter never leaves behind an empty frame or a dangling rule.
func _separate(prune := false) -> void:
    for panel: PanelContainer in _dock._groups.get_children():
        var rule: Control
        var any := false
        for item: Control in panel.get_child(0).get_children():
            if item.has_meta(&"divider"):
                item.hide()
                rule = item
                continue
            if item is HBoxContainer:
                item.visible = item.get_children().any(func(child): return child.visible)
            if not item.visible: continue
            if rule and any: rule.show()
            rule = null
            any = true
        panel.visible = any
        if prune and not any:
            _dock._groups.remove_child(panel)
            panel.queue_free()


func _priority(button: Button) -> int:
    if button.has_meta(&"task_slot"):
        var index := button.get_index()
        return 80 if index == 0 else (55 if index < 3 else 0)
    if button.has_meta(&"number"): return 85 if button.get_meta(&"current") else 40
    match button.get_meta(&"dock_item",""):
        "island","focus","new": return 90
        "layout": return 75
        "clock": return 70
        "volume","wifi": return 60
        "audio","system": return 50
    return 30


func _overflow(buttons: Array[Button], limit: float) -> void:
    var parent := _dock.bar.find_child("TaskStrip",true,false) as Control
    if not parent: parent = _dock._groups.get_child(-1).get_child(0)
    more = _dock._tool(parent,"DockMore","more","",L10n.text("More dock items"),_open)
    # Equal slots can swap in a window with a longer title without moving
    # any of the surrounding controls.
    var width := 0.
    for task: Button in _dock._tasks.values():
        width = maxf(width,task.get_combined_minimum_size().x)
    for task: Button in _dock._tasks.values():
        task.custom_minimum_size.x = width
    var candidates := buttons.duplicate()
    candidates.sort_custom(func(a: Button,b: Button) -> bool:
        var rank := _priority(a) - _priority(b)
        return a.is_greater_than(b) if rank == 0 else rank < 0)
    for button in candidates:
        if _width() <= limit: break
        button.hide()
        _separate()
    for button in buttons:
        if not button.visible: _parked.append(button)
    more.accessibility_name = L10n.text("More dock items") + " (%d)" % _parked.size()
    more.tooltip_text = more.accessibility_name


func replace_parked(old: Button, replacement: Button) -> void:
    var index := _parked.find(old)
    if index >= 0:
        _parked[index] = replacement
        replacement.hide()


func selected(id: int) -> void:
    if not more: return
    var active := _dock._tasks.get(id) as Button
    var hidden := active and not active.visible
    # Equal-size task slots can follow the active window without moving a neighbor.
    if hidden:
        for index in range(active.get_parent().get_child_count()-1,-1,-1):
            var slot := active.get_parent().get_child(index) as Button
            if not slot.visible or not slot.has_meta(&"task_slot"): continue
            if slot.get_combined_minimum_size().x != active.get_combined_minimum_size().x: continue
            if slot.has_focus(): more.grab_focus()
            slot.hide()
            active.show()
            _visible.erase(slot.name)
            _visible[active.name] = active
            _parked[_parked.find(active)] = slot
            _parked.sort_custom(func(a: Button,b: Button): return b.is_greater_than(a))
            hidden = false
            break
    _dock._highlight(more,hidden)
    U.glyph_icon(more,"more",U.ACTIVE_INK if hidden and not _dock.compact else U.INK)
    more.tooltip_text = more.accessibility_name + ("\n"+active.accessibility_name if hidden else "")


func _expand() -> void:
    var groups: HBoxContainer = _dock._groups
    var spring := Control.new()
    _spring = spring
    spring.name = "DockSpace"
    spring.mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.stretch(spring)
    # Explicit splitters keep their separate plates; stretch only the gap.
    var panels := groups.get_children().filter(func(panel): return panel.visible)
    if panels.size() > 1:
        groups.add_child(spring)
        groups.move_child(spring,panels[1].get_index())
        return
    var panel: PanelContainer = panels.front()
    U.stretch(panel)
    var row: HBoxContainer = panel.get_child(0)
    var at := 0
    for item: Control in row.get_children():
        if item.get_meta(&"dock_item","") in ["workspace",Items.APPLICATIONS,"new"]: at = item.get_index()+1
    row.add_child(spring)
    row.move_child(spring,at)
    if not _dock.full_width or _dock.app_titles != "auto" or _dock._tasks.is_empty(): return
    _title = U.trim(U.txt(spring,"",_dock.caption_size if _dock.compact else U.SMALL,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
    _title.name = "FocusedWindowTitle"
    _title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    spring.item_rect_changed.connect(center_title)
    center_title.call_deferred()


func center_title() -> void:
    if not is_instance_valid(_title) or not is_instance_valid(_spring): return
    # Center on the display, clipping symmetrically if the two sides differ.
    var midpoint: float = roundf(_dock.size.x * .5 - (_spring.global_position.x - _dock.global_position.x))
    var radius := minf(midpoint,_spring.size.x-midpoint) - U.px(U.SM)
    _title.visible = radius >= U.px(U.SHORT) * .5
    if not _title.visible: return
    _title.position = Vector2(midpoint-radius,0.)
    _title.size = Vector2(radius*2.,_spring.size.y)


func set_title(id: int) -> void:
    if _title: _title.text = _dock.task_title(id) if _dock._tasks.has(id) else ""


func _open() -> void:
    if not _dock._menu("DockOverflow",U.LIMIT): return
    var scroll := U.scroll(_dock.menu)
    scroll.name = "MoreItems"
    var list := U.col(scroll,U.XXS)
    U.stretch(list)
    var hints := _tile_hints()
    for button in _parked: _entry(list,button,hints)
    var margin := U.px(U.SM) * 2. + U.px(U.LG) * 2.
    var available: float = _dock.size.y - _dock.bar.size.y - _dock.shelf_inset(_dock.bar.size.y,_dock._at_app_edge) - margin - U.px(U.MD)
    var gap := list.get_theme_constant("separation")
    var step: float = list.get_child(0).get_combined_minimum_size().y + gap
    var rows := clampi(floori((available + gap)/step),1,list.get_child_count())
    scroll.custom_minimum_size.y = rows*step - gap
    scroll.get_v_scroll_bar().custom_step = step
    _dock._position_menu(more)
    _dock._focus_menu()


# Two windows can have the same app, profile and document title. Only in
# that case, show where each one is on the player's tiled desktop.
func _tile_hints() -> Dictionary:
    var space = _dock.space
    if _dock.companion or not space.showing or not space.tiled: return {}
    var area: Rect2 = space.room()
    var tiles := {}
    var names := {}
    for id: int in _dock._tasks:
        var view = space.views.get(id)
        if not view or not view.visible or not space.is_tile(id): continue
        var frame: Rect2 = view.bounds
        if not frame.has_area() or not area.encloses(frame): continue
        tiles[id] = Rect2((frame.position-area.position)/area.size,frame.size/area.size)
        if _dock._tasks[id] in _parked:
            names.get_or_add(_dock.task_title(id),[]).append(id)
    var hints := {}
    for group: Array in names.values():
        if group.size() > 1:
            for id: int in group: hints[id] = tiles
    return hints


static func _tile_hint(row: Control, tiles: Dictionary, id: int) -> void:
    var map := U.attach(row,Control.new())
    map.name = "WindowPosition"
    map.mouse_filter = Control.MOUSE_FILTER_IGNORE
    map.size_flags_vertical = U.MID
    U.bind_appearance(map,^"custom_minimum_size",func(): return Vector2(U.px(U.ICON_FEATURE),U.px(U.ICON)))
    U.watch_draw(map)
    map.draw.connect(func():
        var gap := Vector2.ONE * U.px(U.RULE)
        for slot: int in tiles:
            var frame: Rect2 = tiles[slot]
            var start := (frame.position*map.size).round()
            var end := (frame.end*map.size).round()
            var ink := U.foreground(U.PINE) if slot == id else U.background(&"desktop.dock_divider")
            map.draw_rect(Rect2(start,(end-start-gap).max(Vector2.ONE)),ink))


func _entry(list: Control, original: Button, hints: Dictionary) -> void:
    var id: int = original.get_meta(&"task_slot",-1)
    var label := ""
    var symbol := ""
    if id >= 0:
        label = _dock.task_title(id)
    elif original.has_meta(&"number"):
        label = original.tooltip_text.get_slice("    ·    ",0).get_slice("\n",0)
        symbol = "laptop"
    else:
        var key: String = original.get_meta(&"dock_item")
        label = Status.item_label(key)
        symbol = Items.CONTROLS[key][1]
    var button := U.button(list,"",_invoke.bind(original),U.CLEAR,U.INK,"",U.ACTION,0,U.R_SMALL,null,true,"",true)
    button.name = "More" + original.name
    button.accessibility_name = original.accessibility_name if original.accessibility_name else label
    button.tooltip_text = original.tooltip_text
    button.disabled = original.disabled
    var row := U.row(button,U.SM)
    U.fill(row)
    U.inset_x(row,U.GAP)
    if symbol: U.glyph(row,symbol,U.ICON,U.INK)
    else: U.texture(row,_dock._task_icon(_dock._task_info(id),U.INK),U.ICON)
    U.trim(U.txt(row,label,U.SMALL,U.INK,U.STRONG))
    if id >= 0:
        button.gui_input.connect(_dock._task_menu.bind(id))
        if hints.has(id): _tile_hint(row,hints[id],id)
        if id == _dock._active_task: U.glyph(row,"check",U.ICON_MD,U.PINE)
    elif original.has_meta(&"current") and original.get_meta(&"current"):
        U.glyph(row,"check",U.ICON_MD,U.PINE)
    elif original.name == "ReturnIsland":
        button.gui_input.connect(_dock._location_context.bind(button))


func _invoke(original: Button) -> void:
    _dock.dismiss()
    if is_instance_valid(original) and not original.disabled: original.pressed.emit()
