extends "res://qa/ui_test.gd"
## Exercise the nested desktop without launching apps or attaching a live keyboard seat.
const U := preload("res://ui/paint.gd")
var desk
var space
var dock


func exercise() -> void:
    await boot("",func(app):
        app.feeds.nested = true
        app.feeds.desktop_command_override = _command
        app.monitors.controls.nested = true)
    desk = game.monitors
    space = desk.workspace
    dock = space.dock
    game.force_input = true
    game.set_process(false)
    game.feeds.set_process(false)
    db.settings.hud_animation = {"style":"instant"}
    db.settings.app_key_shortcuts = {"editor":"Ctrl+Shift+E","terminal":"Alt+T"}
    desk.prepare_screens()
    var image := ImageTexture.create_from_image(Image.create_empty(320,240,false,Image.FORMAT_RGB8))
    for id in 5:
        if not desk.screens.has(id): desk.add_screen()
        var client := {"id":id,"token":"dock-%d" % id,"state":"live","computer":space.computer,
            "kind":"terminal" if id == 1 else "editor","instance":id,"title":"Notes %d" % id,
            "width":320,"height":240,"resizable":false}
        game.feeds.clients[id] = client
        game.feeds.images[id] = image
        desk.screens[id].present(client,image)
        space.pages.bind(id,space.computer)
        if id >= 3: space.pages.place(id,2,space.computer)
    desk.set_process(false)
    dock.set_process(false)
    space.set_dock_items(["workspace","divider","applications","layout"])
    space.set_dock_app_titles("show")
    space.set_layout("tiled")
    space.open_view(0)
    await _settle()
    _check_order([0,1,2])
    var strip := _strip()
    var buttons: Dictionary = dock._tasks.duplicate()
    var workspace: Button = dock.active_workspace_button()
    var bounds := strip.get_global_rect()
    var selected: StyleBox = buttons[0].get_theme_stylebox("normal")
    await _swap(0,2)
    _check_order([2,1,0])
    check(_strip() == strip and dock._tasks == buttons and dock.active_workspace_button() == workspace,
        "An order-only drop reuses the task strip, its buttons and the workspace controls")
    check(_strip().get_global_rect() == bounds and dock._tasks[0].get_theme_stylebox("normal") == selected
        and dock._active_task == 0 and game.feeds.active == 0,"Moving the selected window keeps its highlight and seat")
    await keyboard(KEY_RIGHT,false,false,true)
    check(game.feeds.active == 2 and dock._active_task == 2,"Super + Right wraps to the new first button")
    await keyboard(KEY_LEFT,false,false,true)
    check(game.feeds.active == 0 and dock._active_task == 0,"Super + Left wraps to the new last button")
    await _swap(0,2)
    _check_order([0,1,2])
    check(_strip() == strip and dock._tasks == buttons,"Swapping back restores the same controls")
    space.pages.go(2)
    await _settle()
    _check_order([3,4])
    var other := _strip()
    await _swap(3,4)
    _check_order([4,3])
    check(other == _strip() and other != strip,"A new workspace gets its own reusable strip")
    space.pages.go(1)
    await _settle()
    _check_order([0,1,2])
    await _interactions()
    await _workspace_hover()
    await _workspace_slide()
    await _fallbacks()
    desk.leave()
    for id: int in game.feeds.clients.keys():
        space.forget(id)
        game.feeds.clients.erase(id)
        game.feeds.images.erase(id)
    await done()


func _interactions() -> void:
    await _swap(0,1)
    var strip := _strip()
    await click(strip.get_child(0))
    check(game.feeds.active == 1 and dock._active_task == 1,"Clicking the moved button focuses its own client")
    await _swap(0,1)
    check(strip != _strip() and dock._active_task == 1,"A hovered task takes the full layout path")
    dock._tasks[1].grab_focus()
    await keyboard(KEY_F10,false,true)
    check(dock.menu_has_focus() and dock.menu.get_meta("task_slot") == 1,"Shift + F10 opens actions for the focused task")
    var menu: Control = dock.menu
    strip = _strip()
    await _swap(0,1)
    check(_strip() != strip and is_instance_valid(menu) and dock.menu == menu and menu.get_meta("anchor") == &"Window1",
        "Reordering with an open menu rebuilds its anchor and preserves the menu")
    await keyboard(KEY_ESCAPE)
    check(not dock.menu and dock._tasks[1].has_focus(),"Escape returns focus to the moved task")
    _point_at(Vector2.ZERO)
    await _settle()
    strip = _strip()
    await _swap(0,1)
    check(strip != _strip() and dock._tasks[1].has_focus(),"Rebuilding restores task keyboard focus by window ID")
    dock._tasks[1].release_focus()
    desk.focus_screen(0)


func _point_at(point: Vector2) -> void:
    var motion := InputEventMouseMotion.new()
    motion.position = point
    motion.global_position = point
    root.push_input(motion,true)


func _workspace_hover() -> void:
    var tab: Button = dock.bar.find_child("Workspace2",true,false)
    _point_at(tab.get_global_rect().get_center())
    await create_timer(.2).timeout
    check(tab.get_node("WorkspaceMark").modulate.a > 0.,"Hover reveals the inactive workspace underline")
    var strip := _strip()
    _point_at(Vector2.ZERO)
    await _swap(0,1)
    tab = dock.bar.find_child("Workspace2",true,false)
    check(_strip() != strip and tab.get_node("WorkspaceMark").modulate.a == 0.,
        "A pending workspace hover fade is cleared like a full rebuild")
    await _swap(0,1)


func _workspace_slide() -> void:
    if DisplayServer.get_name() == "headless": return
    db.settings.hud_animation = {"style":"slide","return_ms":600}
    space.pages.go(2)
    await RenderingServer.frame_post_draw
    var strip := _strip()
    await _swap(3,4)
    check(_strip() != strip and dock._tasks.keys() == [3,4],
        "A moving workspace indicator finishes at the current tab when the order changes")
    db.settings.hud_animation = {"style":"instant"}
    space.pages.go(1)
    await _settle()


func _fallbacks() -> void:
    var strip := _strip()
    var width: float = dock._tasks[0].custom_minimum_size.x
    game.feeds.clients[0].title = "An unusually wide live window title"
    dock.refresh()
    await _swap(0,1)
    check(_strip() != strip and dock._tasks[0].custom_minimum_size.x > width
        and dock._tasks[0].get_meta("window_label").text == game.feeds.clients[0].title,
        "A live title updated before the drop gets remeasured")
    strip = _strip()
    game.feeds.clients[2].token = "new-client"
    await _swap(0,1)
    check(_strip() != strip,"A reused slot with a new client invalidates the strip")
    strip = _strip()
    db.settings.app_key_shortcuts.terminal = "Ctrl+Shift+Q"
    await _swap(0,1)
    check(_strip() != strip and dock._tasks[1].accessibility_name.ends_with("Ctrl + Shift + Q"),
        "A changed launch shortcut is rebound on the next drop")
    strip = _strip()
    var natural: Vector2 = dock._tasks[1].custom_minimum_size
    dock._tasks[1].custom_minimum_size.x += U.px(U.GAP)
    await _swap(0,1)
    check(_strip() != strip and dock._tasks[1].custom_minimum_size == natural,
        "A changed cell width is measured again")
    for hidden in [true,false]:
        strip = _strip()
        game.feeds.clients[2].suspended = hidden
        await _swap(0,1)
        check(_strip() != strip and dock._tasks[2].accessibility_name.begins_with("Restore" if hidden else "Focus"),
            "A simultaneous minimize or restore still updates the window action")
    strip = _strip()
    space.pages.place(2,2)
    await _swap(0,1)
    check(_strip() != strip and dock._tasks.keys() == [1,0],"Moving a client to another workspace rebuilds membership")
    space.pages.place(2,1)
    space.reflow()
    space.set_dock_preference("density","compact")
    strip = _strip()
    await _swap(0,1)
    check(_strip() != strip and dock._tasks[0].has_node("TaskMark"),"Compact selection marks use the full layout path")
    space.set_dock_preference("density","standard")
    space.set_dock_items(["workspace","splitter","applications","divider","layout"])
    strip = _strip()
    await _swap(0,1)
    check(_strip() != strip and dock.bar.find_child("DockGroup2",true,false).is_ancestor_of(_strip()),
        "Split dock groups retain the task strip on the right plate")
    space.set_dock_items(["workspace","divider","applications","layout"])
    dock.size.x = U.px(U.PICKER)
    await _settle()
    strip = _strip()
    await _swap(0,1)
    check(_strip() != strip and dock.layout.more and dock._tasks.keys() == [0,1,2],
        "Overflow refits task slots and More in the new order")


func _command(action: String, id: int, _argument: String) -> Dictionary:
    match action:
        "catalog": return {"apps":[],"stock":["editor","terminal"]}
        "focus": return {"active":id}
        "list": return {"windows":game.feeds.clients.values()}
        "info": return {"monitors":game.feeds.clients.values(),"active":game.feeds.active}
    return {}


func _strip() -> HBoxContainer:
    return dock.bar.find_child("TaskStrip",true,false)


func _settle() -> void:
    await process_frame
    await process_frame


func _swap(first: int, second: int) -> void:
    var origin: Rect2 = space.tiles.frames[first]
    var target: Rect2 = space.tiles.frames[second]
    space.drop_title(first,target.get_center(),true,origin.position)
    await _settle()


func _check_order(expected: Array) -> void:
    var actual := []
    var end := 0.
    var correct := true
    for button: Button in _strip().get_children():
        var id: int = button.get_meta("task_slot")
        actual.append(id)
        var label: Label = button.get_meta("window_label")
        var key := "Alt + T" if id == 1 else "Ctrl + Shift + E"
        correct = correct and button.is_visible_in_tree() and button.get_global_rect().position.x >= end \
            and button == dock._tasks[id] and label.text == ("Terminal" if id == 1 else "Notes %d" % id) \
            and button.accessibility_name.contains("Notes %d" % id) and button.accessibility_name.ends_with(key) \
            and button.tooltip_text.begins_with(button.accessibility_name)
        end = button.get_global_rect().end.x
    check(actual == expected and dock._tasks.keys() == expected and dock.window_order() == expected,
        "Child order, task iteration and keyboard cycling agree on %s" % [expected])
    check(correct,"Task positions, same-app labels, names, shortcut keys and tooltips follow %s" % [expected])
