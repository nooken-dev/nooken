extends "res://qa/ui_test.gd"
## Free Edit layout for the bar HUD, with real mouse and keyboard input: drag and
## resize every bar, snapping with and without Shift, neighbours stepping aside,
## the keyboard path, Esc, presets, then a reload of the island.
## Needs the Clearline skin: SKIN_ZIP=<zip>. SHOT_OUT=<folder> for screenshots,
## SHOT_THEME=light|dark, SHOT_W/SHOT_H for the window. LAYOUT_PHASE=check only
## reopens an island saved by an earlier run (LAYOUT_ISLAND) and checks it fits.
const Layout := preload("res://ui/bars/layout.gd")
var bars
var island := ""


func step(words: String) -> void:
    print("STEP ", words)


func _shot(tag: String) -> void:
    await create_timer(.5).timeout
    _panel_fits(tag)
    await capture(tag)


## While editing, the whole Edit layout panel sits inside the safe area and off the picked bar.
func _panel_fits(where: String) -> void:
    if not bars.editing: return
    var panel: Rect2 = bars.panel_rect()
    var safe: Rect2 = bars.safe_rect()
    check(panel.size.x > 0 and safe.encloses(panel), "The Edit layout panel is fully on screen at %s (%s in %s)" % [where, panel, safe])
    var picked: Rect2 = _rects().get(bars._picked, Rect2())
    if bars._picked: check(not panel.intersects(picked), "The panel keeps off the picked %s at %s" % [bars._picked, where])


func _skin() -> void:
    var zip := OS.get_environment("SKIN_ZIP")
    var id := ""
    for entry: Dictionary in game.plugins.list_plugins():
        if str(entry.get("id", "")) == "qvmarketing.clearline" or str(entry.get("name", "")) == "Clearline": id = entry.id
    if zip:
        # Install every run, so the profile carries the skin version under test.
        var result: String = game.plugins.install_package(zip)
        check(result.is_empty() or id != "", "Install the Clearline skin " + result)
        for entry: Dictionary in game.plugins.list_plugins():
            if str(entry.get("id", "")) == "qvmarketing.clearline" or str(entry.get("name", "")) == "Clearline": id = entry.id
    if id: game.plugins.set_enabled(id, true)
    await create_timer(1.5).timeout
    if OS.get_environment("SHOT_THEME"):
        var options = game.modules.get("options")
        if options: options.set_theme_index(options.APP_MODES.find(OS.get_environment("SHOT_THEME")))
        await create_timer(1.).timeout
    game.close_all()
    bars = game.ui.bars
    await create_timer(.6).timeout


func _size_window() -> void:
    var w := int(OS.get_environment("SHOT_W")) if OS.get_environment("SHOT_W") else 1920
    var h := int(OS.get_environment("SHOT_H")) if OS.get_environment("SHOT_H") else 1200
    DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
    DisplayServer.window_set_size(Vector2i(w, h))
    root.size = Vector2i(w, h)
    await create_timer(.5).timeout


## Screen pixels in the bars' space to viewport pointer positions.
func _to_view(p: Vector2) -> Vector2:
    return bars.edit_root.get_global_transform() * p


func _rects() -> Dictionary:
    return bars._edit_rects()


func _overlaps(r: Dictionary) -> Array:
    var out := []
    var ids := r.keys()
    for i in ids.size():
        for j in range(i + 1, ids.size()):
            if (r[ids[i]] as Rect2).grow(-1.).intersects((r[ids[j]] as Rect2).grow(-1.)): out.append("%s/%s" % [ids[i], ids[j]])
    return out


func _on_screen(r: Dictionary) -> bool:
    var screen := Rect2(Vector2.ZERO, bars.Kit.screen).grow(.5)
    for id in r:
        if not screen.encloses(r[id]): return false
    return true


func _mouse(kind: String, at: Vector2, shift := false, held := true) -> void:
    var p := _to_view(at)
    var e: InputEventMouse
    if kind == "move":
        e = InputEventMouseMotion.new()
        if held: e.button_mask = MOUSE_BUTTON_MASK_LEFT
    else:
        e = InputEventMouseButton.new()
        e.button_index = MOUSE_BUTTON_LEFT
        e.pressed = kind == "down"
        if kind == "down": e.button_mask = MOUSE_BUTTON_MASK_LEFT
    e.position = p
    e.global_position = p
    e.shift_pressed = shift
    root.push_input(e, true)
    await process_frame


## Drag from one point to another the way a hand does: press, glide, release.
func _drag(from: Vector2, to: Vector2, shift := false, steps := 14) -> void:
    await _mouse("move", from, false, false)
    await _mouse("down", from)
    for i in steps:
        await _mouse("move", from.lerp(to, (i + 1.) / steps), shift)
        await create_timer(.05).timeout
    await create_timer(.15).timeout
    await _mouse("up", to, shift)
    await create_timer(.35).timeout


func _key(k: Key, shift := false, alt := false) -> void:
    for down in [true, false]:
        var e := InputEventKey.new()
        e.pressed = down
        e.keycode = k
        e.physical_keycode = k
        e.shift_pressed = shift
        e.alt_pressed = alt
        root.push_input(e, true)
        await process_frame
    await create_timer(.25).timeout


func _handle(id: String, kind := "Move") -> Control:
    return bars.edit_root.find_child("%s_%s" % [kind, id], true, false)


## Move a bar by dragging its handle so its top-left lands on `to` (screen pixels).
func _move_bar(id: String, to: Vector2, shift := false) -> void:
    var r: Rect2 = _rects()[id]
    var grab := r.position + Vector2(minf(r.size.x * .3, 60.), r.size.y * .5)
    await _drag(grab, grab + (to - r.position), shift)
    await create_timer(.2).timeout
    _panel_fits("after moving " + id)


func _resize_bar(id: String, by: Vector2, shift := true) -> void:
    var grip := _handle(id, "Size")
    var from: Vector2 = grip.position + grip.size * .5
    await _drag(from, from + by, shift)
    await create_timer(.2).timeout
    _panel_fits("after resizing " + id)


func exercise():
    OUT = OS.get_environment("SHOT_OUT").path_join("") if OS.get_environment("SHOT_OUT") else OUT
    island = OS.get_environment("LAYOUT_ISLAND") if OS.get_environment("LAYOUT_ISLAND") else OUT.path_join("island")
    await _size_window()
    await boot(island)
    await _size_window()
    await _skin()
    check(bars.enabled, "The bars HUD is on with the Clearline skin")
    if OS.get_environment("LAYOUT_PHASE") == "check":
        await _check_saved()
        _finish()
        return
    bars.layout.apply_preset("default")
    bars.queue()
    await create_timer(.6).timeout
    await _shot("01-default")
    await _cancel()
    await _drag_every_bar()
    await _snapping()
    await _neighbours()
    await _keyboard()
    await _presets()
    await _reload()
    _finish()


func _finish() -> void:
    print("QA checks ", checks, " issues ", failures)
    OS.kill(OS.get_process_id())


func _start_editing() -> void:
    var ctx: Control = bars.top_root.find_child("BarsMenu", true, false)
    if not ctx: ctx = bars._bars.get("context")
    await hit(ctx.get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
    await create_timer(.6).timeout
    if not bars.editing:
        bars.edit_layout()
        await create_timer(.6).timeout


func _cancel() -> void:
    step("Right-click a bar to edit the layout")
    await _start_editing()
    check(bars.editing, "Right-click on a bar starts Edit layout")
    check(bars.float_root.find_child("BarsZones", true, false) == null or bars._zone_layer.get_child_count() == 1,
        "No fixed places are drawn: bars go anywhere")
    var before: Dictionary = bars.layout.to_data()
    var was: Rect2 = _rects().dock
    step("Drag the dock, then press Esc to put it back")
    await _move_bar("dock", was.position + Vector2(-300, -400))
    check(_rects().dock.position.distance_to(was.position) > 100., "The dock follows the drag")
    await _key(KEY_ESCAPE)
    check(not bars.editing, "Esc leaves Edit layout")
    await create_timer(.4).timeout
    check(bars.layout.to_data().bars == before.bars and bars.rects.dock.position.distance_to(was.position) < 1.,
        "Esc puts every bar back where it was")


func _drag_every_bar() -> void:
    await _start_editing()
    var s: Vector2 = bars.Kit.screen
    var k: float = bars.Kit.scale
    # Where each bar goes: a full rearrangement a player could make in a minute.
    var plan := {
        "dock": [Vector2(s.x * .5 - 300 * k, s.y * .42), Vector2(0, 70 * k)],
        "pockets": [Vector2(24 * k, s.y * .3), Vector2(-320 * k, 260 * k)],
        "status": [Vector2(s.x * .5 + 40 * k, 20 * k), Vector2.ZERO],
        "context": [Vector2(s.x * .5 - 680 * k, 20 * k), Vector2.ZERO],
        "focus": [Vector2(s.x - 180 * k, s.y - 90 * k), Vector2(-70 * k, 110 * k)],
        "widgets": [Vector2(s.x - 360 * k, s.y * .25), Vector2(40 * k, 120 * k)],
    }
    for id: String in plan:
        if not _rects().has(id): continue
        var title: String = Layout.TITLES[id][0]
        step("Drag the %s to a new place" % title.to_lower())
        var target: Vector2 = plan[id][0]
        await _move_bar(id, target, true)
        var r: Dictionary = _rects()
        check(r[id].position.distance_to(target) < 4., "%s lands where it was dropped (%s)" % [title, r[id].position.round()])
        check(_overlaps(r).is_empty() and _on_screen(r), "%s: no bar overlaps another, all on screen %s" % [title, _overlaps(r)])
        await create_timer(.5).timeout
        if plan[id][1] == Vector2.ZERO:
            check(not _handle(id, "Size").visible, "%s keeps one shape: no resize dot" % title)
            await _shot("02-moved-" + id)
            continue
        var size_before: Vector2 = r[id].size
        var shape_before: Array = bars._shape(id)
        step("Resize the %s from its corner" % title.to_lower())
        await _resize_bar(id, plan[id][1])
        r = _rects()
        if id == "widgets":
            check(r[id].size.x > size_before.x + 10. * k, "Widgets take the new width (%s → %s)" % [size_before.round(), r[id].size.round()])
        else:
            check(bars._shape(id) != shape_before, "%s changes shape: %s → %s rows or columns, across/down" % [title, shape_before, bars._shape(id)])
            _hugs(id)
        check(_overlaps(r).is_empty() and _on_screen(r), "%s: still no overlap after resizing %s" % [title, _overlaps(r)])
        await _shot("02-moved-" + id)
        await create_timer(.5).timeout
    var dock: Control = bars._bars.get("dock")
    if not dock and game.monitors.workspace: dock = game.monitors.workspace.dock
    if dock:
        var apps := dock.find_child("DockApps", true, false)
        check(apps is GridContainer and bars._shape("dock")[0] == 2, "The taller dock runs its apps in two rows")
    check(bars.layout.down("focus") and _rects().focus.size.x < _rects().focus.size.y + 1., "Focus resized taller turns into its icon, running down")
    var pockets: Control = bars._bars.get("pockets")
    if pockets:
        check(bars.layout.down("pockets") and pockets.find_child("PocketSlots", true, false) is GridContainer,
            "Pockets resized taller than wide runs down in columns")


## A bar hugs its tiles: at most one tile plus padding of empty space either way.
func _hugs(id: String) -> void:
    var r: Rect2 = _rects()[id]
    var content: Vector2
    var bar: Control = bars._bars.get(id)
    if bar: content = bar.get_combined_minimum_size()
    elif id == "dock": content = bars.dock_size
    var slack: float = bars.Kit.n("cell_px") + bars.Kit.n("dock_padding_px") * 2
    var spare: Vector2 = r.size - content
    check(spare.x <= slack and spare.y <= slack and spare.x >= -1. and spare.y >= -1.,
        "%s hugs its content: %s px spare, at most %d" % [Layout.TITLES[id][0], spare.round(), slack])


func _snapping() -> void:
    var s: Vector2 = bars.Kit.screen
    var k: float = bars.Kit.scale
    var r: Rect2 = _rects().focus
    var aim := Vector2(s.x * .5 - r.size.x * .5 - 3 * k, s.y * .62)
    step("Drop Focus near the centre line: it snaps, with a guide")
    var grab := r.position + r.size * .5
    await _mouse("move", grab, false, false)
    await _mouse("down", grab)
    for i in 10:
        await _mouse("move", grab.lerp(grab + aim - r.position, (i + 1.) / 10.))
        await create_timer(.03).timeout
    var guides: Node = bars._edit_layer.find_child("Guides", true, false)
    check(guides and guides.get_child_count() > 0, "A guide line shows while the bar snaps")
    await create_timer(.3).timeout
    await _mouse("up", grab + aim - r.position)
    await create_timer(.4).timeout
    check(absf(_rects().focus.get_center().x - s.x * .5) < 1., "Focus snaps to the centre line (%.1f)" % _rects().focus.get_center().x)
    step("Hold Shift and drop it near the line again: no snapping")
    r = _rects().focus
    await _drag(r.position + r.size * .5, r.position + r.size * .5 + Vector2(6 * k, 0), true)
    check(absf(_rects().focus.get_center().x - s.x * .5 - 6 * k) < 1.5, "With Shift, Focus stays exactly where it was let go")


func _neighbours() -> void:
    var r := _rects()
    step("Drop Focus on top of the status bar: the status bar steps aside")
    await _move_bar("focus", r.status.position + Vector2(20, 4), true)
    var after := _rects()
    check(after.focus.position.distance_to(r.status.position + Vector2(20, 4)) < 2., "Focus stays where it was dropped")
    check(_overlaps(after).is_empty(), "The status bar moved out of the way %s" % [_overlaps(after)])
    await _shot("03-nudged")


func _keyboard() -> void:
    step("Keyboard: Tab picks a bar, arrows move it, Alt and arrows resize it")
    await _key(KEY_TAB)
    var first: String = bars._picked
    await _key(KEY_TAB)
    check(first != "" and bars._picked != "" and bars._picked != first, "Tab moves from %s to %s" % [first, bars._picked])
    await _key(KEY_TAB, true)
    check(bars._picked == first, "Shift+Tab goes back to %s" % first)
    var id: String = bars._picked
    var r: Rect2 = _rects()[id]
    var step_px: float = bars.Kit.n("nudge_px")
    await _key(KEY_DOWN)
    check(_rects()[id].position.distance_to(r.position + Vector2(0, step_px)) < 1., "Down arrow moves it %d px" % step_px)
    await _key(KEY_LEFT, true)
    check(_rects()[id].position.distance_to(r.position + Vector2(-bars.Kit.n("nudge_fast_px"), step_px)) < 1.,
        "Shift+Left moves it %d px" % bars.Kit.n("nudge_fast_px"))
    var size: Vector2 = _rects()[id].size
    await _key(KEY_RIGHT, false, true)
    check(_rects()[id].size.x >= size.x + step_px - 1., "Alt+Right makes it %d px wider" % step_px)
    check(not game.mode and bars.editing, "Arrow keys did not open anything or end editing")
    await _shot("04-keyboard")


func _presets() -> void:
    step("Save this layout as a preset")
    var save_as := _handle_named("LayoutSaveAs")
    check(save_as != null, "Edit layout offers Save as preset")
    if not save_as: return
    await click(save_as)
    await create_timer(.4).timeout
    var field: LineEdit = bars._edit_layer.find_child("PresetName", true, false)
    check(field != null, "A name field opens")
    if not field: return
    field.insert_text_at_caret("Desk")
    await click(_handle_named("PresetSave"))
    await create_timer(.4).timeout
    check(bars.layout.preset == "Desk" and bars.layout.saved.has("Desk"), "The layout is saved as “Desk” (%s)" % bars.layout.preset)
    var mine := _rects()
    await _shot("05-saved-preset")
    step("Reset to Default, then pick Desk again")
    await click(_handle_named("LayoutReset"))
    await create_timer(.5).timeout
    check(bars.layout.preset == "default" and bars.layout.spot("dock").is_empty(), "Reset puts the default layout back")
    var saved_row: Control = _handle_named("LayoutSaved")
    var desk: Control = null
    if saved_row:
        for b in saved_row.find_children("*", "Button", true, false): desk = b
    check(desk != null, "Desk is listed under the presets")
    if desk: await click(desk)
    await create_timer(.5).timeout
    check(bars.layout.preset == "Desk" and _rects().dock.position.distance_to(mine.dock.position) < 1., "Picking Desk brings the layout back")
    step("Done keeps the layout")
    await click(_handle_named("LayoutDone"))
    await create_timer(.4).timeout
    check(not bars.editing, "Done leaves Edit layout")


func _handle_named(node_name: String) -> Control:
    return bars.edit_root.find_child(node_name, true, false) if is_instance_valid(bars._edit_layer) else null


func _reload() -> void:
    var before: Dictionary = bars.rects.duplicate()
    step("Close and reopen the island")
    await _shot("06-before-reload")
    await game.shutdown()
    game.queue_free()
    db = null
    await process_frame
    await process_frame
    await boot(island)
    await _size_window()
    await _skin()
    await create_timer(.8).timeout
    var same := true
    for id: String in before:
        if id.begins_with("_"): continue
        if not bars.rects.has(id) or (bars.rects[id] as Rect2).position.distance_to(before[id].position) > 1. or (bars.rects[id] as Rect2).size.distance_to(before[id].size) > 1.:
            same = false
            print("T moved ", id, " ", before[id], " -> ", bars.rects.get(id))
    check(same, "After a reload every bar is exactly where it was left")
    check(bars.layout.preset == "Desk", "The Desk preset is still picked")
    for id: String in ["dock", "pockets", "focus"]:
        if _rects().has(id): _hugs(id)
    await _shot("07-after-reload")


## A later run on a smaller (or larger) screen: the saved free layout must still fit.
func _check_saved() -> void:
    step("Reopen the saved layout on a %dx%d screen" % [bars.Kit.screen.x, bars.Kit.screen.y])
    var r := _rects()
    check(bars.layout.spot("dock").size() > 0, "The free layout from the earlier run is loaded")
    check(_on_screen(r), "Every bar is on screen")
    check(_overlaps(r).is_empty(), "No bar overlaps another %s" % [_overlaps(r)])
    for id: String in ["dock", "pockets", "focus"]:
        if r.has(id): _hugs(id)
    await _shot("08-saved-layout")
    bars.edit_layout()
    await create_timer(.6).timeout
    await _shot("09-saved-layout-editing")
    step("Open Save as preset, the tallest panel, on this screen")
    var save_as := _handle_named("LayoutSaveAs")
    if save_as:
        await click(save_as)
        await create_timer(.5).timeout
        await _shot("10-saved-layout-naming")
    bars.stop_editing()
