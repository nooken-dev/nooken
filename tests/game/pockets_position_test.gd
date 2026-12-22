extends "res://qa/ui_test.gd"
## Place the numbered pockets with Auto, Top and Bottom against a top or bottom
## dock. Hosted desktops move their live dock. Other hosts report the same
## reservation through the HUD so every platform checks one layout.
const U := preload("res://ui/paint.gd")
var _config: String


func capture(tag: String):
    if DisplayServer.get_name() == "headless":
        await create_timer(.28).timeout
    else:
        await super.capture(tag)


func _control(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func _press(id: String) -> bool:
    var control := _control(id) as BaseButton
    if not control or not control.is_visible_in_tree() or control.disabled:
        check(false, "Missing or inactive " + id + " in " + game.mode)
        return false
    var target: Control = control
    var parent := control.get_parent()
    while parent:
        if parent is ScrollContainer:
            parent.ensure_control_visible(target)
            target = parent
            await process_frame
        parent = parent.get_parent()
    await click(control)
    await process_frame
    await process_frame
    return true


func _settle() -> void:
    for i in 4: await process_frame
    await create_timer(.45).timeout


# The island shelf is centred on its edge and aligned with the HUD shortcut row.
func _move_dock(edge: String) -> void:
    if game.feeds.nested:
        game.monitors.workspace.set_dock_position(edge)
    else:
        var ui = game.ui
        var size := Vector2(560., 56.)
        var y: float = 24. if edge == "top" else ui.play.size.y - 24. - size.y
        ui.reserve_dock(Rect2(Vector2((ui.play.size.x - size.x) * .5, y), size), edge == "top", true)
    await _settle()


func _dock_rect() -> Rect2:
    var ui = game.ui
    var dock: Rect2 = ui._dock_bounds
    return Rect2(ui.play.get_global_rect().position + dock.position, dock.size) if dock.has_area() else Rect2()


func _pockets() -> Rect2:
    var ui = game.ui
    var bounds: Rect2 = ui.quickbar.get_global_rect()
    if ui._held.visible: bounds = bounds.merge(ui._held.get_global_rect())
    return bounds


func _on_top() -> bool:
    var ui = game.ui
    return ui.quickbar.get_parent() == ui.play_top and ui._held.get_parent() == ui.play_top \
        and _pockets().get_center().y < ui.play.get_global_rect().get_center().y


func _on_bottom() -> bool:
    var ui = game.ui
    return ui.quickbar.get_parent() == ui.play_bottom and ui._held.get_parent() == ui.play_bottom \
        and _pockets().get_center().y > ui.play.get_global_rect().get_center().y


func _clear(tag: String) -> void:
    var ui = game.ui
    var pockets := _pockets()
    check(ui.play.get_global_rect().encloses(pockets), "Pockets stay on screen with " + tag)
    var blocked: Array[String] = []
    var controls := {
        "Settings": ui.settings_btn, "phone and work corner": ui._left, "task bar": ui.task_bar, "widgets": ui.widgets,
        "top shortcuts": ui.play.find_child("HudTop", true, false), "bottom shortcuts": ui.play.find_child("HudBottom", true, false),
    }
    for name: String in controls:
        var control: Control = controls[name]
        if control and control.is_visible_in_tree() and control.get_global_rect().intersects(pockets): blocked.append(name)
    if _dock_rect().intersects(pockets): blocked.append("dock")
    check(blocked.is_empty(), "Pockets clear the HUD with %s %s" % [tag, blocked])


func _write_config(extra := "") -> void:
    var file := FileAccess.open(_config, FileAccess.WRITE)
    file.store_string("[game.session]\ntutorial_enabled = false\nagent_tools_enabled = false\n" + extra)
    file.close()


func exercise() -> void:
    var folder := profile_root().path_join("pockets-position-%d-%d" % [Time.get_ticks_usec(), randi()])
    DirAccess.make_dir_recursive_absolute(folder)
    _config = folder.path_join("qa.toml")
    _write_config()
    OS.set_environment("PUFFIN_GAME_CONFIG", _config)
    root.size = Vector2i(1920, 1080)
    await boot(folder.path_join("island"))
    game.force_input = true
    var ui = game.ui
    check(ui.pockets_position() == "auto" and not db.settings.has("pockets_position"), "A new profile uses Auto pockets")

    await _move_dock("top")
    var corner: Rect2 = ui.settings_btn.get_global_rect()
    check(_on_bottom(), "Auto keeps the pockets at the bottom below a top dock")
    _clear("a top dock")
    await capture("pockets-dock-top-auto")

    await _move_dock("bottom")
    check(_on_top(), "Auto moves the pockets to the top while the dock is at the bottom")
    _clear("a bottom dock")
    check(ui.settings_btn.get_global_rect() == corner, "Top pockets leave Settings in place")
    await capture("pockets-dock-bottom-auto")

    await keyboard(KEY_1)
    await _settle()
    check(db.hand != "" and ui._held.visible and ui._held.get_global_rect().position.y >= ui.quickbar.get_global_rect().end.y,
        "The held item sits just below top pockets")
    check(ui.quick_slot(0).global_position.y > ui.quick_slot(1).global_position.y,
        "A held top pocket drops toward the island")
    _clear("a held item and a bottom dock")
    var original_size := root.size
    for viewport: Vector2i in [Vector2i(1920, 1080), Vector2i(1000, 654)]:
        root.size = viewport
        for appearance: String in ["light", "dark"]:
            U.apply_theme(appearance)
            await _settle()
            _clear("%s pockets at %s" % [appearance, viewport])
            await capture("pockets-%d-%s" % [viewport.x, appearance])
    root.size = original_size
    U.apply_theme(U.theme_mode(db.settings))
    game.equip("")
    await _settle()

    game.open("settings", {"category": "desktop"})
    await create_timer(.3).timeout
    for i in 3:
        var choice := _control("pockets_position%d" % i) as Button
        check(choice != null and choice.is_visible_in_tree() and not choice.tooltip_text.is_empty(),
            "Settings offers pockets choice %d with an explanation" % i)
    check(_control("pockets_position0") and _control("pockets_position0").accessibility_name == "Auto, selected",
        "Auto is selected on a new profile")
    if not await _press("pockets_position2"): await done(); return
    check(_control("pockets_position2").accessibility_name == "Bottom, selected", "Bottom shows as selected")
    check(db.settings.get("pockets_position") == "bottom" and ui.quickbar.get_parent() == ui.play_bottom,
        "Bottom moves the pockets immediately and saves the choice")
    await capture("pockets-settings")
    game.close_all()
    await _settle()
    check(_on_bottom(), "Bottom keeps the pockets at the bottom with a bottom dock")
    _clear("Bottom and a bottom dock")

    game.open("settings", {"category": "desktop"})
    await create_timer(.3).timeout
    if not await _press("pockets_position1"): await done(); return
    game.close_all()
    await _move_dock("top")
    check(_on_top() and ui.quickbar.get_global_rect().position.y >= _dock_rect().end.y,
        "Top places the pockets below a top dock that would overlap them")
    check(ui.settings_btn.get_global_rect() == corner, "Top pockets below the dock leave Settings in place")
    _clear("Top and a top dock")
    await capture("pockets-dock-top-forced")

    await _move_dock("bottom")
    check(_on_top(), "Top stays at the top when the dock moves to the bottom")
    _clear("Top and a bottom dock")

    _write_config("[profile]\noverride_saved_preferences = true\n[preferences.hud]\npockets_position = \"bottom\"\n")
    for i in 120:
        if ui.pockets_position() == "bottom": break
        await create_timer(.05).timeout
    await _settle()
    check(ui.pockets_position() == "bottom" and _on_bottom(), "A managed pockets position applies on save")
    game.open("settings", {"category": "desktop"})
    await create_timer(.3).timeout
    var managed := _control("pockets_position1") as Button
    check(managed != null and managed.disabled and managed.tooltip_text.contains("managed"),
        "Settings explains a managed pockets position")
    game.close_all()
    _write_config()
    for i in 120:
        if ui.pockets_position() == "top": break
        await create_timer(.05).timeout
    await _settle()
    check(_on_top(), "Removing the managed value restores the saved choice")

    await game.shutdown()
    game.queue_free()
    db = null
    await process_frame
    await process_frame
    await boot(folder.path_join("island"))
    ui = game.ui
    check(db.settings.get("pockets_position") == "top" and ui.pockets_position() == "top", "The pockets position survives a new process")
    await _move_dock("bottom")
    check(_on_top(), "Saved Top pockets return to the top")
    _clear("a restored profile")
    await done()
