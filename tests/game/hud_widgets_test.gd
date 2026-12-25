extends "res://qa/devices_test.gd"
## Real HUD, plugin registrations, pointer gestures and persisted profile.
## Reuse only the loopback printer fixture. No hardware, camera or live profile.
var widgets


func run() -> void:
    actual = false
    root.size = Vector2i(1920,1080)
    DirAccess.make_dir_recursive_absolute(path)
    await boot()
    game.modules.options.set_theme_index(1)
    check(not U.Palette.dark,"Start in light appearance")
    widgets = game.ui.widgets
    fixture = fake_reading()
    game.service.answer = fixture
    simulate(fixture)
    game.plugins.plugin("puffin.watch").equip(true)
    await settle()
    check(widgets._visible_ids() == ["printer","watch","clock"],"Paired printer, worn watch and stock clock appear together")
    check(not widgets.find_child("WidgetGrip",true,false),"Widget faces have no drag icons")
    var monitor: Button = widgets._cards.watch
    var stock_metrics := {"cpu": "CPU", "gpu": "GPU", "ram": "MEMORY"}
    for id: String in stock_metrics:
        var glyph := monitor.find_child("MetricGlyph_" + id, true, false) as TextureRect
        var label := monitor.find_child("MetricLabel_" + id, true, false) as Label
        var bar := monitor.find_child("MetricBar_" + id, true, false) as ProgressBar
        check(glyph and glyph.texture and label and label.text == stock_metrics[id] and bar,
            "The HUD shows a labeled hardware icon and usage bar for " + id)
    check(monitor.find_child("MemoryCapacity", true, false) != null, "The memory row includes a capacity line")
    check(monitor.accessibility_name.contains("CPU usage") and monitor.tooltip_text.contains("RAM usage"),
        "The monitor retains full metric names for tooltips and accessibility")
    _watch_motion()
    await _sizes()
    await _gestures()
    await _collapse("desktop-light")
    await _transition_states()
    await _edit_hud()
    game.modules.options.set_theme_index(0)
    check(U.Palette.dark,"Switch the same column to dark appearance")
    await settle()
    _verify_column("dark game theme")
    var printer_state := widgets.find_child("PrinterWidgetState",true,false) as Label
    var printer_meter := widgets.find_child("PrinterWidgetProgressBar",true,false) as ProgressBar
    var printer_fill := printer_meter.get_theme_stylebox("fill") as StyleBoxFlat
    check(printer_fill.bg_color == printer_state.get_theme_color("font_color"),
        "The print progress fill stays as legible as the status in the dark game theme")
    await _snap("dark")
    await _collapse("desktop-dark", true)
    await _compact()
    await _clock_without_plugins()
    game.quittable = true
    await game.shutdown()
    print("WIDGET QA: ",checked," checks, ",bad," failures")
    quit(1 if bad else 0)


func settle() -> void:
    await create_timer(.28).timeout


func _snap(tag: String) -> void:
    if DisplayServer.get_name() == "headless" or "--capture-reference" not in OS.get_cmdline_user_args(): return
    await RenderingServer.frame_post_draw
    var folder := ProjectSettings.globalize_path("res://../target/godot").simplify_path()
    DirAccess.make_dir_recursive_absolute(folder)
    var image := root.get_texture().get_image()
    check(image.save_png(folder.path_join("reference-widgets-%s.png" % tag)) == OK, "Capture widgets " + tag)


func _verify_column(label: String) -> void:
    var space: Rect2 = game.ui.widget_space()
    var last := space.position.y
    var ids: Array[String] = widgets._visible_ids()
    check(space.grow(1.).encloses(widgets.get_rect()),"Column stays inside the HUD reserved space " + label)
    for id in ids:
        var card: Button = widgets._cards[id]
        var rect := card.get_global_rect()
        check(card.size.x == widgets.actual_width and rect.position.y >= last,
            "%s fills the column without overlap %s" % [id,label])
        last = rect.end.y
        for child: Control in card.find_children("*","Control",true,false):
            if not child.is_visible_in_tree() or not child is Label: continue
            var fits := rect.grow(1.).encloses(child.get_global_rect())
            if not fits: print("Overflow ",child.name," ",child.get_global_rect()," outside ",rect)
            check(fits, "Visible label fits %s %s" % [id,label])


func _watch_motion() -> void:
    var watch = game.plugins.plugin("puffin.watch")
    var bar := watch._widget.find_child("MetricBar_cpu", true, false) as ProgressBar
    watch._timer.stop()
    watch.readings.reset()
    watch.updated.emit()
    var now := Time.get_ticks_msec()
    watch.readings.read({"serial": 1, "cpu_percent": 20.}, now)
    watch.updated.emit()
    check(is_equal_approx(bar.value, .2), "The first valid Watch sample renders without a sweep")

    watch.readings.read({"serial": 2, "cpu_percent": 80.}, now + 1000)
    watch.updated.emit()
    var movement: Tween = bar.get_meta(&"fill_transition", null)
    check(movement and is_equal_approx(bar.value, .2), "A fresh Watch sample animates from the previous level")
    if movement:
        movement.pause()
        movement.custom_step(.035)
        var midway := bar.value
        check(midway > .2 and midway < .8, "The animated meter passes through intermediate levels")
        watch.updated.emit()
        check(bar.get_meta(&"fill_transition") == movement, "A repeated reading leaves the transition running")
        watch.readings.read({"serial": 3, "cpu_percent": 10.}, now + 1200)
        watch.updated.emit()
        var reversal: Tween = bar.get_meta(&"fill_transition")
        check(reversal != movement and is_equal_approx(bar.value, midway),
            "A newer Watch sample retargets from the visible level")
        watch.readings.read({"serial": 4, "cpu_percent": null}, now + 1400)
        watch.updated.emit()
        check(is_zero_approx(bar.value) and not reversal.is_valid(), "An unavailable reading clears the meter immediately")

    watch.readings.read({"serial": 5, "cpu_percent": 10.}, now + 1600)
    watch.updated.emit()
    watch.readings.read({"serial": 6, "cpu_percent": 90.}, now + 1800)
    watch.updated.emit()
    db.settings.reduced_motion = true
    game.apply_settings()
    check(is_equal_approx(bar.value, .9), "Enabling reduced motion finishes the active Watch transition immediately")
    watch.readings.read({"serial": 7, "cpu_percent": 30.}, now + 2000)
    watch.updated.emit()
    check(is_equal_approx(bar.value, .3), "Watch meters update instantly with reduced motion")
    db.settings.reduced_motion = false
    game.apply_settings()
    watch.readings.reset()
    watch.updated.emit()
    watch._sync()


func _sizes() -> void:
    for width in [168,280,360,544]:
        widgets.set_width(width,false)
        await settle()
        _verify_column(str(width))
        var monitor: Button = widgets._cards.watch
        var dial := monitor.find_child("MonitorDial", true, false) as Control
        var has_dial: bool = width >= U.px(U.WIDGET_WIDTH)
        var divider := monitor.find_child("MonitorDivider", true, false) as Control
        check(dial.is_visible_in_tree() == has_dial and divider.is_visible_in_tree() == has_dial,
            "The monitor reserves the gauge and divider for wider cards")
        if has_dial:
            check(monitor.get_global_rect().grow(-U.px(U.SM)).encloses(dial.get_global_rect()),
                "The circular gauge has padding on every side")
        await _snap(str(width))
        var extra: Control = widgets.find_child("PrinterWidgetDetail",true,false)
        var camera: Control = widgets.find_child("PrinterWidgetCamera",true,false)
        var art: Control = widgets.find_child("PrinterDiagram",true,false)
        var job: Control = widgets.find_child("PrinterWidgetJob",true,false)
        var meter: ProgressBar = widgets.find_child("PrinterWidgetProgressBar",true,false)
        var printer: Button = widgets._cards.printer
        check(extra.is_visible_in_tree() == (width == 544) and camera.is_visible_in_tree()
            and art.is_visible_in_tree() == (width >= 360),
            "The camera stays available as the printer illustration and details adapt")
        check(job.is_visible_in_tree() and meter.is_visible_in_tree()
            and printer.get_global_rect().encloses(job.get_global_rect())
            and printer.get_global_rect().encloses(meter.get_global_rect()),
            "The job name and progress bar fit at width %d" % width)
    widgets.set_width(360)
    await settle()


func _drag(from: Vector2, to: Vector2, reorder := false) -> void:
    var motion := InputEventMouseMotion.new()
    motion.position = from
    motion.global_position = from
    root.push_input(motion,true)
    var down := InputEventMouseButton.new()
    down.button_index = MOUSE_BUTTON_LEFT
    down.position = from
    down.global_position = from
    down.pressed = true
    root.push_input(down,true)
    await process_frame
    var previous := from
    for step in range(1,12):
        var point := from.lerp(to,float(step)/11.)
        motion = InputEventMouseMotion.new()
        motion.button_mask = MOUSE_BUTTON_MASK_LEFT
        motion.position = point
        motion.global_position = point
        motion.relative = point - previous
        root.push_input(motion,true)
        previous = point
        await process_frame
    await process_frame
    var handle = widgets.get_node("WidgetWidthHandle")
    if handle._drag:
        var readout: Rect2 = handle._readout.get_global_rect()
        check(handle._readout.is_visible_in_tree() and root.get_visible_rect().encloses(readout)
            and not widgets.get_global_rect().intersects(readout) and not readout.has_point(to),
            "The width stays clear of the widget stack and pointer")
        await _snap("resize")
    elif reorder:
        check(widgets._dragged == "watch" and widgets._ghost.position.y == 0.,
            "Dragging the face shows its ghost at the destination")
        check(widgets._cards.printer.position.y > 0.,"Printer slides away before release")
        await _snap("reorder")
    var up := InputEventMouseButton.new()
    up.button_index = MOUSE_BUTTON_LEFT
    up.position = to
    up.global_position = to
    root.push_input(up,true)
    await settle()


func _key(key: Key, alt := false, shift := false) -> void:
    for down in [true,false]:
        var event := InputEventKey.new()
        event.keycode = key
        event.physical_keycode = key
        event.alt_pressed = alt
        event.shift_pressed = shift
        event.pressed = down
        root.push_input(event,true)
        await process_frame


func _gestures() -> void:
    var handle: Control = widgets.get_node("WidgetWidthHandle")
    handle.grab_focus()
    await _key(KEY_HOME)
    check(widgets.width_px == widgets.WIDTH_LIMITS.x,"Home selects the minimum widget width")
    await _key(KEY_END)
    check(widgets.width_px == widgets.WIDTH_LIMITS.y,"End selects the maximum widget width")
    widgets.set_width(360)
    await settle()
    var edge := handle.get_global_rect().get_center()
    await _drag(edge,edge+Vector2.RIGHT*80.)
    check(widgets.width_px == 440 and db.prefs("settings").get("hud_widgets",{}).get("width_px") == 440,
        "Right edge drag resizes the whole stack and persists on release")
    check(not handle.has_focus() and not handle._readout.visible and handle._hover.x==0.,
        "Release over the edge returns it to idle without stealing arrow keys")
    edge = handle.get_global_rect().get_center()
    await _drag(edge,edge + Vector2.RIGHT*500.)
    check(not handle.has_focus() and not handle._drag and not handle._readout.visible and handle._hover.x==0.,
        "Release outside the column clears resize feedback")
    widgets.set_width(440)
    await settle()
    _verify_column("after resize")
    var watch: Button = widgets._cards.watch
    var printer: Button = widgets._cards.printer
    await _drag(watch.get_global_rect().get_center(),printer.get_global_rect().get_center(),true)
    check(widgets._visible_ids() == ["watch","printer","clock"] and not game.mode and widgets._dragged.is_empty(),
        "Release reorders the column without opening the device")
    check(db.prefs("settings").get("hud_widget_order") == ["tailscale","watch","printer","clock"],
        "Saved order keeps unavailable devices in their slots")
    watch.grab_focus()
    await _key(KEY_DOWN,true)
    await settle()
    check(widgets._visible_ids() == ["printer","watch","clock"],"Alt + Down reorders the focused widget")
    var start := watch.get_global_rect().get_center()
    await _drag(start,start + Vector2(widgets.size.x,-watch.size.y))
    check(widgets._dragged.is_empty() and widgets._visible_ids() == ["printer","watch","clock"]
        and watch.position.x == 0., "Dropping outside the column cancels the drag")
    await press(watch)
    await settle()
    check(game.mode == "watch","Click opens the wearable after dragging")
    game.close_all()
    await settle()


func _action(id: String) -> void:
    var button := game.ui.screen.find_child(id,true,false) as Button
    if not button or not button.is_visible_in_tree():
        check(false,"Find visible control " + id)
        return
    await press(button)
    await settle()


func _collapse(tag: String, keyboard := false) -> void:
    var toggle := widgets.get_node("ToggleWidgets") as Button
    var restore := widgets.get_node("RestoreWidgets") as Button
    var edge: Control = widgets.get_node("WidgetWidthHandle")
    var clock: Button = widgets._cards.clock
    var expanded: Rect2 = widgets.get_rect()
    var order: Array[String] = widgets._visible_ids()
    var width: int = widgets.width_px
    var hover := InputEventMouseMotion.new()
    hover.position = clock.get_global_rect().get_center()
    hover.global_position = hover.position
    root.push_input(hover, true)
    await settle()
    check(toggle.accessibility_name == "Collapse widgets" and is_equal_approx(toggle.modulate.a, 1.),
        "Hover reveals the collapse action " + tag)
    await _snap("collapse-" + tag)
    await create_timer(.62).timeout
    var hint: PopupPanel
    for child in clock.get_children():
        if child is PopupPanel and child.visible:
            hint = child
            break
    if DisplayServer.get_name() != "headless":
        var controls: Rect2 = widgets.get_global_rect().merge(toggle.get_global_rect()).merge(edge.get_global_rect())
        check(hint and not Rect2(hint.position, hint.size).intersects(controls),
            "Clock hint leaves the path to Collapse and resize clear " + tag)
    hover.position = toggle.get_global_rect().get_center()
    hover.global_position = hover.position
    root.push_input(hover, true)
    await settle()
    check(toggle.is_hovered() and is_equal_approx(toggle.modulate.a, 1.),
        "The pointer can reach Collapse after reading the clock hint " + tag)
    await press(toggle)
    await settle()
    check(restore.is_visible_in_tree() and restore.accessibility_name == "Expand widgets"
        and not toggle.is_visible_in_tree() and not edge.is_visible_in_tree() and not clock.is_visible_in_tree(),
        "Collapse leaves the restore icon visible " + tag)
    var collapsed: Rect2 = widgets.get_rect()
    var side := roundi(U.control_size(game.ui.shortcut_side(false)))
    check(collapsed.size == restore.size and restore.size == Vector2.ONE * side
        and collapsed.position.x == expanded.position.x
        and is_equal_approx(collapsed.end.y, expanded.end.y), "Restore icon sits in the same HUD corner " + tag)
    await _snap("collapsed-" + tag)
    if keyboard:
        restore.grab_focus()
        await _key(KEY_ENTER)
    else:
        await press(restore)
    await settle()
    check((not keyboard or toggle.has_focus()) and clock.is_visible_in_tree() and widgets.get_rect().is_equal_approx(expanded)
        and widgets.width_px == width and widgets._visible_ids() == order,
        "Restoring keeps the widget width and order " + tag)
    toggle.release_focus()


func _transition_states() -> void:
    var toggle := widgets.get_node("ToggleWidgets") as Button
    var restore := widgets.get_node("RestoreWidgets") as Button
    var clock: Button = widgets._cards.clock
    toggle.pressed.emit()
    var closing: Tween = widgets._transition
    check(closing != null, "The widget stack animates when motion is enabled")
    if closing:
        closing.pause()
        closing.custom_step(.12)
        var alpha: float = widgets._stack.modulate.a
        check(alpha > 0. and alpha < 1. and clock.is_visible_in_tree() and restore.is_visible_in_tree(),
            "During collapse the widgets and shortcut tile crossfade")
        restore.pressed.emit()
        check(is_equal_approx(widgets._stack.modulate.a, alpha), "Reversing the transition keeps the current opacity")
        await settle()
        check(clock.is_visible_in_tree() and not restore.is_visible_in_tree(), "Reversing finishes with the widgets restored")
    else:
        restore.pressed.emit()
    db.settings.reduced_motion = true
    game.apply_settings()
    toggle.pressed.emit()
    check(widgets._transition == null and restore.is_visible_in_tree() and not clock.is_visible_in_tree(),
        "Reduced motion collapses the widgets immediately")
    restore.pressed.emit()
    check(widgets._transition == null and clock.is_visible_in_tree() and not restore.is_visible_in_tree(),
        "Reduced motion restores the widgets immediately")
    db.settings.reduced_motion = false
    game.apply_settings()


func _edit_hud() -> void:
    widgets._cards.watch.grab_focus()
    await _key(KEY_F10,false,true)
    check(game.mode == "hud_shortcuts" and game.args.get("corner") == "widgets",
        "Shift + F10 opens Edit HUD on the focused widget's tab")
    game.close_all()
    await settle()
    var cursor: Vector2 = widgets._cards.watch.get_global_rect().get_center()
    for down in [true,false]:
        var event := InputEventMouseButton.new()
        event.button_index = MOUSE_BUTTON_RIGHT
        event.pressed = down
        event.position = cursor
        event.global_position = cursor
        root.push_input(event,true)
        await process_frame
    await settle()
    check(game.mode == "hud_shortcuts" and game.args.get("corner") == "widgets",
        "Right-clicking a widget opens Edit HUD on the Widgets tab")
    await _snap("settings")
    await _action("HudTab_top")
    await _snap("shortcuts")
    await _action("HudTab_widgets")
    await _action("HudWidgetTheme")
    check(widgets.game_style,"Use game theme for all widgets")
    await _action("HudWidgetReset")
    check(widgets.width_px == widgets.DEFAULT_WIDTH,"Restore default width")
    await _action("HudShowWidgets")
    check(not widgets.show_widgets,"Temporarily hide the whole column")
    await _action("HudShowWidgets")
    await _action("HudWidget_show_clock")
    check(widgets.hidden_ids == ["clock"],"Hide a single card")
    await _action("HudWidget_up_watch")
    await _action("HudDone")
    widgets._read_preferences()
    await settle()
    check(widgets._visible_ids() == ["watch","printer"] and widgets.game_style,
        "Reloading preferences restores order, hidden cards and theme")
    widgets.set_hidden_card("clock",false)
    await settle()
    _verify_column("game theme")
    await _snap("light")


func _compact() -> void:
    root.size = Vector2i(1000,654)
    if "tailscale" in widgets.available_ids(): widgets.show_card("tailscale",true)
    widgets.set_width(544,false)
    await settle()
    _verify_column("small viewport")
    check(game.ui.date.is_visible_in_tree() and not game.ui.date.text.is_empty(),
        "The clock keeps its date on a narrow display")
    await _snap("compact")
    await _collapse("compact-dark")
    game.modules.options.set_theme_index(1)
    await settle()
    _verify_column("small viewport in light appearance")
    await _snap("compact-light")
    await _collapse("compact-light")
    check(widgets.width_px == 544 and widgets.actual_width < 544,
        "Small screens keep the preferred width but fit the usable area")
    root.size = Vector2i(1920,1080)
    await settle()
    check(widgets.actual_width == 544,"Returning to desktop restores the preferred width")


func _clock_without_plugins() -> void:
    var clock: Button = game.ui.clock
    for id in ["puffin.watch", "puffin.snapmaker", "puffin.tailscale"]:
        check(game.plugins.set_enabled(id, false).is_empty(), "Disable widget provider " + id)
    await settle()
    check(widgets._visible_ids() == ["clock"] and clock == game.ui.clock and clock.is_visible_in_tree(),
        "The same built-in clock remains when all widget plugins are disabled")
    await press(clock)
    await settle()
    check(game.mode == "settings" and game.args.get("category") == "environment",
        "The clock still opens Environment settings")
