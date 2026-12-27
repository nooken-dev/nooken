extends "res://qa/ui_test.gd"
## Exercise the real workspace and dock with three private clients and no host commands.
const Catalog := preload("res://desktop/app_catalog_sample.gd")
var desk
var space
var dock


func _prepare(app) -> void:
    app.feeds.nested = true
    app.monitors.controls.nested = true
    app.feeds.desktop_command_override = _command


func _command(action: String, id: int, argument: String) -> Dictionary:
    match action:
        "catalog", "catalog_poll": return Catalog.respond(action,id,argument)
        "list": return {"windows":game.feeds.clients.values()}
        "info": return {"active":game.feeds.active,"monitors":game.feeds.clients.values()}
        "focus": return {"active":id}
        "blur": return {"active":-1}
    return {}


func _mount() -> void:
    await boot("",_prepare)
    game.force_input = true
    game.feeds.set_process(false)
    desk = game.monitors
    space = desk.workspace
    dock = space.dock
    desk.prepare_screens()
    db.settings.app_key_shortcuts = {"editor":"Ctrl+Shift+E"}
    var texture := ImageTexture.create_from_image(Image.create(640,384,false,Image.FORMAT_RGBA8))
    for id in 3:
        var info := {"id":id,"token":"dock-%d" % id,"computer":space.computer,"instance":id,
            "kind":"editor" if id < 2 else "t3","title":["Notes","Draft","Work"][id],"exe":"sample",
            "state":"live","width":640,"height":384,"frames":1,"suspended":false,"minimized":false}
        game.feeds.clients[id] = info
        game.feeds.images[id] = texture
        space.pages.bind(id,space.computer)
        desk.screens[id].present(info,texture)
    space.set_layout("floating")
    space.set_dock_items(["workspace","divider","applications","splitter","layout","island","clock"])
    space.set_dock_app_titles("show")
    desk.focus_screen(0)
    await create_timer(.5).timeout


func _point(at: Vector2) -> void:
    var move := InputEventMouseMotion.new()
    move.position = at
    move.global_position = at
    root.push_input(move,true)


func _check_task() -> void:
    var task: Button = dock._tasks[1]
    var neighbor: Button = dock._tasks[0]
    var clock: Button = dock.bar.find_child("DockClock",true,false)
    var bounds := task.get_global_rect()
    var order: Array[int] = dock.window_order()
    var resting: Color = neighbor.get_theme_stylebox("normal").bg_color
    var now := Time.get_datetime_dict_from_datetime_string("2026-12-20T12:45:00",true)
    game.ui.clock_source = func(): return now
    _point(neighbor.get_global_rect().get_center())
    await process_frame
    check(neighbor.is_hovered(),"The pointer starts over another task")
    task.grab_focus()
    now.minute = 46
    space.minimize(1)
    check(dock.bar.find_child("DockClock",true,false).text == "12:46",
        "Minimize refreshes the clock before the next device poll")
    await process_frame
    var hidden: Button = dock._tasks[1]
    check(hidden == task and dock._tasks[0] == neighbor and dock.bar.find_child("DockClock",true,false) == clock,
        "Minimizing a background window keeps the task, its neighbor and the device controls")
    check(hidden.has_focus(true) and hidden.get_global_rect().is_equal_approx(bounds) and dock.window_order() == order,
        "Keyboard focus, task bounds and cycling order stay put")
    var active: Button = dock._tasks[0]
    check(not active.is_hovered() and active.get_theme_stylebox("normal").bg_color == resting,
        "A stationary pointer releases the old hover tint immediately on minimize")
    check(hidden.accessibility_name.begins_with(L10n.text("Restore")+" ") and hidden.accessibility_name.contains("Draft")
        and hidden.accessibility_name.contains("Ctrl + Shift + E") and hidden.tooltip_text.begins_with(hidden.accessibility_name),
        "Restore describes the right document and its launch shortcut")
    var marks := hidden.find_children("*","Panel",false,false)
    check(marks.size() == 1 and marks[0].visible and marks[0].mouse_filter == Control.MOUSE_FILTER_IGNORE,
        "A minimized task has one visible, click-through dash")
    await keyboard(KEY_F10,false,true)
    check(dock.menu_has_focus() and dock.menu.find_child("RestoreApp",true,false) != null,
        "Shift+F10 on the retained button offers Restore")
    await keyboard(KEY_ESCAPE)
    check(not dock.menu and hidden.has_focus(true),"Escape returns to the same task")
    now.assign(Time.get_datetime_dict_from_datetime_string("2026-12-21T12:46:00",true))
    await click(hidden)
    var restored: Button = dock._tasks[1]
    check(dock.bar.find_child("DockClock",true,false).tooltip_text.begins_with(L10n.date_label(now,true)),
        "Restoring refreshes the date even if the minute stayed the same")
    check(restored == hidden,"Restoring keeps the minimized task button")
    check(not restored.is_hovered() and restored.has_focus() and not restored.has_focus(true),
        "A click keeps pointer focus without carrying the Restore hover state forward")
    check(not space.hidden(1) and game.feeds.active == 1 and dock._active_task == 1,
        "A click restores and selects the correct task")
    check(restored.accessibility_name.begins_with(L10n.text("Minimize")+" ") and dock._tasks[0].accessibility_name.begins_with(L10n.text("Focus")+" ")
        and restored.find_children("*","Panel",false,false).all(func(mark): return not mark.visible),
        "Restoring clears the dash and updates both window actions")


func _check_interrupted() -> void:
    dock._tasks[0].grab_focus()
    var accept := InputEventAction.new()
    accept.action = &"ui_accept"
    accept.pressed = true
    root.push_input(accept,true)
    check(dock._tasks[0].button_pressed,"Accept is held on a background task")
    space.minimize(2)
    accept.pressed = false
    root.push_input(accept,true)
    check(game.feeds.active == 1 and not dock._tasks[0].button_pressed,
        "A minimize during a press cancels its pending activation")
    desk.focus_screen(2)
    desk.focus_screen(1)
    var task: Button = dock._tasks[1]
    var normal: Color = task.get_theme_stylebox("normal").bg_color
    _point(task.get_global_rect().get_center())
    await create_timer(.2).timeout
    _point(dock.size * .5)
    space.minimize(2)
    check(dock._tasks[1].get_theme_stylebox("normal").bg_color == normal,
        "A minimize during hover exit restores the resting color immediately")
    desk.focus_screen(2)
    desk.focus_screen(1)
    var previous: Array = dock.items.duplicate()
    space.set_dock_items(["workspace","applications","layout","island"])
    space.set_dock_items(previous)
    space.minimize(2)
    check(dock.bar.find_child("DockClock",true,false).modulate.a == 1.,
        "A minimize finishes the arrival of a new control")
    desk.focus_screen(2)
    desk.focus_screen(1)


func _check_labels() -> void:
    var task: Button = dock._tasks[1]
    var width := task.custom_minimum_size.x
    game.feeds.clients[1].exe = "Draft"
    dock.refresh()
    check(task.get_meta("window_label").text == "Mousepad" and not task.tooltip_text.contains("Draft"),
        "A document caption equal to its executable falls back to the app name")
    game.feeds.clients[1].title = "A substantially longer document title"
    dock.refresh()
    check(dock._tasks[1] == task and task.get_meta("window_label").text == game.feeds.clients[1].title
        and task.tooltip_text.contains(game.feeds.clients[1].title),"Live document names change in place")
    space.minimize(0)
    check(dock._tasks[1].custom_minimum_size.x > width,"The next minimize remeasures changed labels")
    game.modules.crew.external(game.feeds.clients[2],"question",true)
    space.minimize(2)
    check(dock._tasks[2].accessibility_name.contains(L10n.text("Needs your input")) and dock._tasks[2].tooltip_text.begins_with(L10n.text("Restore")+" "),
        "A waiting app keeps its attention cue when minimized")
    game.modules.crew.external(game.feeds.clients[2],"idle",true)
    dock.refresh()
    check(not dock._tasks[2].tooltip_text.contains(L10n.text("Needs your input")),"Clearing a question removes its cue")


func _check_compact() -> void:
    space.set_dock_items(["workspace","applications","layout","island","clock"])
    space.set_dock_preference("density","compact")
    space.set_dock_preference("width","full")
    space.set_dock_app_titles("auto")
    var task: Button = dock._tasks[0]
    desk.focus_screen(0)
    desk.focus_screen(1)
    # Interrupt a normal focus fade by minimizing the newly selected task.
    space.minimize(1)
    check(dock._tasks[0] == task and game.feeds.active == 0,"Compact tasks survive a rapid focus and minimize")
    for i in 2:
        var current := dock._tasks[0].get_node_or_null("TaskMark") as Control
        var other := dock._tasks[1].get_node_or_null("TaskMark") as Control
        check(current and current.modulate.a == 1. and (not other or other.modulate.a == 0.),
            "Only the restored app has a selection mark " + ("immediately" if i == 0 else "after the fade"))
        if not i: await create_timer(.2).timeout
    var title := dock.bar.find_child("FocusedWindowTitle",true,false) as Label
    check(title and title.text.contains("Notes"),"The full dock follows the restored document")


func exercise() -> void:
    await _mount()
    await _check_task()
    await _check_interrupted()
    _check_labels()
    await _check_compact()
    desk.leave()
    game.feeds.clients.clear()
    game.feeds.images.clear()
    await done()
