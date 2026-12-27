extends "res://qa/ui_test.gd"
## Exercise the same routes as the HTML reference through real viewport input.
## Add -- --capture-reference on a rendered run for screenshots under target/godot.
const U := preload("res://ui/paint.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const Settings := preload("res://ui/settings/settings_view.gd")
const DESKTOP := Vector2i(1920,1080)
const SMALL := Vector2i(1000,654)
var _sheet_rect: Rect2


func _find(id: String) -> Control:
    return game.ui.screen.find_child(id,true,false)


func _snap(tag: String) -> void:
    if DisplayServer.get_name() != "headless" and "--capture-reference" in OS.get_cmdline_user_args():
        await capture("reference-%d-%s" % [root.size.x,tag])


func _launcher() -> void:
    var finder = game.modules.quick_find
    for appearance in ["light","dark"]:
        U.apply_theme(appearance)
        game.open("launcher")
        await create_timer(.3).timeout
        var sheet := _find("Launcher")
        check(sheet and root.get_visible_rect().encloses(sheet.get_global_rect()) and finder.query.has_focus(),
            "Launcher fits at %s in %s appearance and opens with search focused" % [root.size,appearance])
        if not sheet: break
        check(finder.results and finder.results[0].type in ["launcher","app","window"], "Empty search starts with apps")
        var accent := U.Palette.resolve(U.PINE,"border")
        check(sheet.get_theme_stylebox("panel").border_color == accent,"The Launcher frame uses the theme accent")
        if not finder.buttons.is_empty():
            var selected: Button = finder.buttons[0]
            check(["normal","hover","pressed","hover_pressed"].all(func(state):
                return selected.get_theme_stylebox(state).border_color == accent),
                "The selected Launcher row keeps the accent through hover and press")
        var centered: bool = not finder.buttons.is_empty()
        var inset := Vector2(U.px(U.MD),U.px(U.SM)) - Vector2.ONE
        for button: Button in finder.buttons:
            var contents := button.get_parent().find_child("Contents",true,false)
            if not contents:
                centered = false
                break
            var bounds := button.get_global_rect()
            var padded := Rect2(bounds.position + inset,bounds.size - 2. * inset)
            for child: Control in contents.get_children():
                var rect := child.get_global_rect()
                centered = centered and padded.encloses(rect) and absf(rect.get_center().y - bounds.get_center().y) <= 1.
        check(centered,"Launcher icons, text and badges share the padded row center")
        await _snap("launcher-"+appearance)
        await keyboard(KEY_TAB)
        check(finder.filter!="All" and finder.picker.selected==1 and finder.query.has_focus(),"Tab cycles the Launcher filter")
        await keyboard(KEY_TAB,false,true)
        check(finder.filter=="All" and finder.picker.selected==0 and finder.query.has_focus(),"Shift + Tab returns to All without moving Launcher focus")
        await keyboard(KEY_ESCAPE)
    U.apply_theme(U.theme_mode(db.settings))


func _performance() -> void:
    var stats = game.feeds.stats
    var previous:=Vector2.INF
    for appearance in ["light","dark"]:
        U.apply_theme(appearance)
        await keyboard(KEY_F9,false,false,game.feeds.nested)
        check(stats.enabled and stats.visible,"Open Performance with the game statistics shortcut")
        if not stats.enabled: break
        var deadline:=Time.get_ticks_msec()+4500
        while stats._readings.fps.text=="—" and Time.get_ticks_msec()<deadline: await process_frame
        check(root.get_visible_rect().encloses(stats.box.get_global_rect()) and stats.box.size.y>0,
            "Performance fits at %s in %s appearance" % [root.size,appearance])
        check(stats._readings.fps.text.is_valid_int() and stats._readings.frame.text.ends_with(" ms")
            and stats._empty.visible,"Show sampled frame readings and the empty screens state")
        if previous.is_finite():
            check(stats.box.position.is_equal_approx(previous),"Reopening Performance keeps its moved position")
        var start: Vector2=stats._title_bar.get_global_rect().get_center()
        var target:=root.get_visible_rect().end-Vector2.ONE
        if start.x>target.x*.5: target=Vector2.ONE
        var motion:=InputEventMouseMotion.new()
        motion.position=start
        motion.global_position=start
        root.push_input(motion,true)
        var button:=InputEventMouseButton.new()
        button.button_index=MOUSE_BUTTON_LEFT
        button.pressed=true
        button.position=start
        button.global_position=start
        root.push_input(button,true)
        await process_frame
        motion=InputEventMouseMotion.new()
        motion.position=target
        motion.global_position=target
        motion.relative=target-start
        motion.button_mask=MOUSE_BUTTON_MASK_LEFT
        root.push_input(motion,true)
        await process_frame
        button=InputEventMouseButton.new()
        button.button_index=MOUSE_BUTTON_LEFT
        button.position=target
        button.global_position=target
        root.push_input(button,true)
        check(not stats._title_bar.get_global_rect().get_center().is_equal_approx(start) and
            root.get_visible_rect().encloses(stats.box.get_global_rect()),"Drag Performance by the title and keep it on screen")
        previous=stats.box.position
        await _snap("performance-"+appearance)
        await keyboard(KEY_F9,false,false,game.feeds.nested)
        check(not stats.enabled and not stats.visible,"The statistics shortcut hides Performance")
    U.apply_theme(U.theme_mode(db.settings))


func _launcher_ranking() -> void:
    var finder = game.modules.quick_find
    for attempt in 3:
        game.open("launcher",{"query":"island archive","filter":"Tools"})
        if attempt == 0:
            await create_timer(.3).timeout
            await click(finder.buttons[0])
        else:
            await keyboard(KEY_ENTER)
        check(game.mode=="archive","Launcher opens the exact tool on use %d" % (attempt+1))
        game.close_all()
    game.open("quick_find")
    await process_frame
    check(finder.results and finder.results[0].get("page")=="archive","Both routes show the most-used tool at the top")
    game.close_all()
    game.open("quick_find",{"query":"pockets","filter":"Tools"})
    await process_frame
    check(finder.results and finder.results[0].get("page")=="bag","A clear tool name match wins over usage")
    await keyboard(KEY_ESCAPE)
    var until := Time.get_ticks_msec()+3000
    while "settings" in db._preference_jobs and Time.get_ticks_msec()<until:
        await process_frame
    var saved: Dictionary = db.prefs("settings").get(finder.usage.GROUP,{})
    var archive: Dictionary = saved.get("tool:archive",{})
    check(saved.size()==1 and archive.get("weight",0.)>2.9 and archive.size()==2,
        "Launcher usage saves the app ID, weight and time")
    if archive:
        var restored := preload("res://runtime/launcher_usage.gd").new()
        restored.setup(db)
        var after := restored.scores(archive.at+14.*86400.)
        check(is_equal_approx(after.get("tool:archive",0.),archive.weight*.5),"Older use contributes half after the configured time")


func _check_app_badge(result: Control, layout: String) -> void:
    if not result:
        check(false,"Missing app result in " + layout)
        return
    var badge := result.find_child("AppShortcutBadge",true,false) as Control
    var icons := result.find_children("*","TextureRect",true,false)
    check(badge and icons.size() == 1 and result.get_global_rect().encloses(badge.get_global_rect())
        and icons[0].get_global_rect().end.x < badge.get_global_rect().position.x,
        "The shortcut fits beside the app icon in " + layout)


func _app_library() -> void:
    if not game.feeds.nested: return
    var overlay: Control = game.ui.overlay
    var full := overlay.size
    var library = game.modules.app_library
    for appearance in ["light","dark"]:
        U.apply_theme(appearance)
        game.open("app_library")
        await create_timer(.3).timeout
        var query := _find("SearchApps") as LineEdit
        var grid := _find("InstalledApps") as GridContainer
        check(query and grid and query.has_focus(),"All apps opens with search focused")
        if not query or not grid: break
        if not await _press("LibraryGrid"): break
        var wide_columns := grid.columns
        check(wide_columns > 1 and overlay.get_global_rect().encloses(_find("AppLibrary").get_global_rect()),
            "The app grid fits the full canvas in " + appearance)
        await _snap("app-grid-"+appearance)
        var card: Button = library._cards.front()
        var kind: String = card.get_meta("app_id")
        check(not card.find_child("AppShortcutBadge",true,false),"Unassigned app icons have no shortcut badge")
        await hit(card.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
        await create_timer(.3).timeout
        var field := _find("AppShortcutLetter") as LineEdit
        if not field:
            check(false,"Right-click on an app opens its shortcut editor")
            break
        check(game.args.kind == kind and field.has_focus(),"Shortcut editor opens for the right-clicked app")
        await _snap("app-shortcut-"+appearance)
        var shortcut_key := "J" if appearance == "light" else "Super + Ctrl + Alt + Shift + W"
        field.text = shortcut_key
        field.text_changed.emit(field.text)
        await keyboard(KEY_ENTER)
        await create_timer(.3).timeout
        var returned := _find("App_"+kind)
        var badge := returned.find_child("AppShortcutBadge",true,false) if returned else null
        check(game.mode == "app_library" and badge and badge.get_child(0).text == ("J" if appearance == "light" else "⊞⌃⌥⇧W"),
            "Saving a shortcut returns to All apps and adds the badge immediately")
        _check_app_badge(returned,"Grid")
        check(db.settings.get("app_key_shortcuts",{}).get(kind) == shortcut_key,"The launch shortcut is stored by app ID")
        grid = _find("InstalledApps") as GridContainer
        overlay.size = Vector2(390,580)
        await process_frame
        await process_frame
        check(grid.columns >= 1 and grid.columns < wide_columns and overlay.get_global_rect().encloses(_find("AppLibrary").get_global_rect()),
            "App tiles reflow within the narrow canvas in " + appearance)
        _check_app_badge(library._cards.front(),"narrow Grid")
        await _snap("app-grid-narrow-"+appearance)
        if not await _press("LibraryList"): break
        _check_app_badge(library._cards.front(),"narrow List")
        if not await _press("LibraryGrid"): break
        var narrow_card: Button = library._cards.front()
        await hit(narrow_card.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
        await create_timer(.3).timeout
        var shortcut := _find("AppKeyShortcut")
        check(shortcut and overlay.get_global_rect().encloses(shortcut.get_global_rect()),
            "The shortcut editor fits the narrow canvas in " + appearance)
        await _snap("app-shortcut-narrow-"+appearance)
        if not await _press("RemoveAppShortcut"): break
        await create_timer(.3).timeout
        check(not _find("AppShortcutBadge"),"Remove clears the letter badge")
        query = _find("SearchApps") as LineEdit
        grid = _find("InstalledApps") as GridContainer
        query.text = "browser"
        query.text_changed.emit(query.text)
        var result: Array = library._results.duplicate()
        check(result.size() >= 1,"Search matches app keywords")
        if not await _press("LibraryList"): break
        check(grid.columns == 1 and query.text == "browser" and library._results == result,
            "Switching to List keeps the search and results")
        check(db.prefs("settings").get("launcher_view") == "list","The launcher view is written to the profile")
        await keyboard(KEY_ESCAPE)
        game.open("app_library")
        await create_timer(.3).timeout
        grid = _find("InstalledApps") as GridContainer
        check(grid and grid.columns == 1,"Reopening All apps restores List")
        await keyboard(KEY_DOWN)
        check(library._selected == 1,"Down moves one app in List")
        await _snap("app-list-narrow-"+appearance)
        overlay.size = full
        await process_frame
        await _snap("app-list-"+appearance)
        game.close_all()
    overlay.size = full
    game.close_all()
    U.apply_theme(U.theme_mode(db.settings))


func _app_shortcut_conflicts() -> void:
    if not game.feeds.nested: return
    var keys = game.monitors.workspace.app_keys
    var hud = game.ui.shortcuts
    var pins: Dictionary = hud.pins.duplicate(true)
    var choices := Apps.entries().map(func(item): return item[0])
    choices.erase("t3")
    if choices.size() < 2: return
    var primary: String = "calculator" if Apps.available("calculator") else choices.front()
    choices.erase(primary)
    var secondary: String = "terminal" if primary != "terminal" and Apps.available("terminal") else choices.front()
    var pin := "app_" + primary
    var absent := "app_xdg-00000000000000000000000000000000"
    for id in ["bag",pin,absent]:
        hud.pins.top.erase(id)
        hud.pins.bottom.erase(id)
        hud.pins.bottom.push_front(id)
    hud.rebuild()
    await create_timer(.3).timeout
    check(not hud._buttons.has(absent),"A saved pin for an unavailable app is hidden")
    var pinned: Button = hud._buttons.get(pin)
    var pockets: Button = hud._buttons.get("bag")
    if not pinned:
        check(false,"The island HUD has the pinned installed app")
        return
    var stock_cap := pockets.find_child("Hotkey",true,false) as PanelContainer if pockets else null
    var stock_paint := stock_cap.get_theme_stylebox("panel") as StyleBoxFlat if stock_cap else null
    var stock_offset := stock_cap.position + stock_cap.size - pockets.size if stock_cap else Vector2.ZERO
    await hit(pinned.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
    await create_timer(.3).timeout
    var field := _find("AppShortcutLetter") as LineEdit
    if not field:
        check(false,"Right-click edits the pinned installed app keyboard shortcut")
        return
    var prior_chord: String = keys.assignments().get(primary,"")
    field.text = "I"
    field.text_changed.emit(field.text)
    check(_find("AppShortcutStatus").text.contains("Pockets") and _find("SaveAppShortcut").text == "Replace shortcut",
        "The editor identifies Pockets's existing I shortcut")
    await keyboard(KEY_ENTER)
    check(game.mode=="app_key_shortcut" and keys.assignments().get(primary,"") == prior_chord,
        "Typing a conflict and pressing Enter leaves the existing shortcut in place")
    if not await _press("SaveAppShortcut"): return
    await create_timer(.3).timeout
    pinned = hud._buttons.get(pin)
    pockets = hud._buttons.get("bag")
    var badge := pinned.find_child("AppShortcutBadge",true,false) as PanelContainer if pinned else null
    check(pockets and not pockets.find_child("Hotkey",true,false) and not pockets.tooltip_text.contains("    I"),
        "Replacing I clears Pockets's badge and shortcut hint")
    check(badge and badge.get_child(0).text == "I","Replacing I adds the badge to the pinned installed app")
    var app_paint := badge.get_theme_stylebox("panel") as StyleBoxFlat if badge else null
    check(stock_paint and app_paint and stock_paint.bg_color == app_paint.bg_color and
        stock_paint.border_color == app_paint.border_color and badge.get_parent() == pinned and
        (badge.position + badge.size - pinned.size).is_equal_approx(stock_offset),
        "The pinned app and Pockets use the same keycap paint and lower-right offset")
    await _snap("app-shortcut-hud")
    keys.edit(secondary)
    await create_timer(.3).timeout
    field = _find("AppShortcutLetter") as LineEdit
    field.text = "I"
    field.text_changed.emit(field.text)
    check(_find("AppShortcutStatus").text.contains(Apps.display_name(primary)),"The editor also identifies app-to-app conflicts")
    if not await _press("SaveAppShortcut"): return
    check(not keys.assignments().has(primary) and keys.assignments().get(secondary) == "I",
        "Replacing an app assignment keeps the chord on only the new app")
    check(not game.ui.key_hint("bag","I"),"A game binding stays borrowed when the chord moves between apps")
    keys.edit(secondary)
    await create_timer(.3).timeout
    if not await _press("RemoveAppShortcut"): return
    await create_timer(.3).timeout
    pockets = hud._buttons.get("bag")
    check(game.ui.key_hint("bag","I") == "I" and pockets and pockets.find_child("Hotkey",true,false),
        "Removing the app shortcut restores Pockets’s binding and badge")
    await keyboard(KEY_I)
    check(game.mode=="bag","The restored I key opens Pockets from the island")
    game.close_all()
    var bindings = game.monitors.workspace.keys.bindings
    if not bindings:
        game.db.settings.app_shortcut_overrides = {"bag":"I"}
        keys._refresh(false)
        check(game.ui.key_hint("bag","I") == "I","An orphaned shortcut override from an older profile restores Pockets")
    else:
        bindings.assign("bag",0)
        game.db.settings.app_key_shortcuts = {primary:"I"}
        game.db.settings.erase("app_shortcut_overrides")
        keys._recover_legacy_defaults()
        keys._refresh(false)
        check(not game.ui.key_hint("bag","I") and keys.assignments().get(primary) == "I",
            "An older native app assignment still owns I after migration")
        keys.edit(primary)
        await create_timer(.3).timeout
        if not await _press("RemoveAppShortcut"): return
        check(game.ui.key_hint("bag","") == "I","Removing the upgraded native assignment restores Pockets")
    keys.edit(primary)
    await create_timer(.3).timeout
    if not await _press("RecordAppShortcut"): return
    await keyboard(KEY_Z,true)
    field = _find("AppShortcutLetter") as LineEdit
    check(field.text == "Ctrl + Z" and _find("AppShortcutStatus").text.contains("Undo item move"),
        "Recording Ctrl + Z detects the existing island undo binding")
    if not await _press("SaveAppShortcut"): return
    check(keys.assignments().get(primary) == "Ctrl + Z","Confirmed modifier combinations are saved")
    keys.edit(primary)
    await create_timer(.3).timeout
    field = _find("AppShortcutLetter") as LineEdit
    field.text = "Super + D"
    field.text_changed.emit(field.text)
    await keyboard(KEY_ENTER)
    check("undo" in keys.action_conflicts(KEY_MASK_CTRL | KEY_Z),"Changing the app chord restores the previous game binding")
    var chord := InputEventKey.new()
    chord.keycode = KEY_D
    chord.meta_pressed = true
    check(keys.app_for(chord) == primary,"A typed Super combination resolves to the assigned app")
    await _launcher_shortcuts(primary,secondary)
    var desktop_keys = game.monitors.workspace.keys
    if desktop_keys.alternate():
        chord.meta_pressed = false
        chord.ctrl_pressed = true
        chord.alt_pressed = true
        check(keys.app_for(chord) == primary,"WSLg also recognizes Ctrl + left Alt for an assigned Super combination")
    hud.pins = pins
    hud.rebuild()


func _launcher_shortcuts(primary: String, secondary: String) -> void:
    var finder = game.modules.quick_find
    for pointer in [true,false]:
        game.open("launcher",{"query":Apps.display_name(primary)})
        await create_timer(.3).timeout
        var first: Button = finder.buttons[0]
        _check_app_badge(first.get_parent(),"Launcher search")
        var cap := first.get_parent().find_child("AppShortcutBadge",true,false)
        check(cap and cap.get_child(0).text == "⊞D" and first.tooltip_text.contains("Super + D")
            and first.accessibility_description.contains("Super + D"),"The keycap and shortcut hints agree")
        var handlers := first.gui_input.get_connections().size()
        for words in ["footsteps",Apps.display_name(primary),Apps.display_name(secondary)]:
            finder.query.text = words
            finder.query.text_changed.emit(words)
            if words == "footsteps":
                check(not first.has_meta("app_id") and not first.accessibility_description
                    and not first.get_parent().find_child("AppShortcutBadge",true,false)
                    and first.gui_input.get_connections().size() == handlers - 1
                    and first.tooltip_text == finder.results[0].title + "\n" + finder.results[0].detail,
                    "A setting loses the previous app's shortcut hint, keycap and input handler")
        await process_frame
        check(is_instance_valid(first) and first == finder.buttons[0] and first.get_meta("app_id","") == secondary
            and first.gui_input.get_connections().size() == handlers and not first.tooltip_text.contains("Super + D")
            and not first.accessibility_description.contains("Super + D")
            and not first.get_parent().find_child("AppShortcutBadge",true,false),
            "Changing apps rebinds the shortcut once and clears the previous key")
        if pointer: await hit(finder.buttons[0].get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
        else:
            finder.buttons[0].grab_focus()
            await keyboard(KEY_F10,false,true)
        check(game.mode=="app_key_shortcut" and game.args.get("kind") == secondary,
            "%s edits the current Launcher app" % ("Right-click" if pointer else "Shift + F10"))
        game.close_all()


func _press(id: String) -> bool:
    var button := _find(id) as BaseButton
    if not button or not button.is_visible_in_tree() or button.disabled:
        check(false,"Missing or inactive " + id + " in " + game.mode)
        return false
    var parent := button.get_parent()
    while parent:
        if parent is ScrollContainer: parent.ensure_control_visible(button)
        parent = parent.get_parent()
    await process_frame
    await click(button)
    await process_frame
    await process_frame
    return true


func _hud() -> void:
    var bounds := root.get_visible_rect().grow(1.)
    var settings := _find("HudSettings")
    var clock := _find("IslandClock")
    var quick: Control = game.ui.quickbar
    var targets := [settings,clock,quick,game.ui.shortcuts.button_for("browser"),game.ui.pocket_btn]
    var issues := []
    for i in targets.size():
        var item: Control = targets[i]
        if not item or not item.is_visible_in_tree():
            issues.append("missing HUD control %d" % i)
            continue
        var box := item.get_global_rect()
        if not box.has_area() or not bounds.encloses(box): issues.append(item.name)
        for other: Control in targets.slice(i+1):
            if other and box.intersects(other.get_global_rect()):
                issues.append("%s overlaps %s" % [item.name,other.name])
    check(issues.is_empty(),"HUD stays on the island without overlaps at %s %s" % [root.size,issues])
    if not issues.is_empty(): return
    var middle := bounds.get_center()
    check(settings.global_position.x > middle.x and
        clock.global_position.y > middle.y and clock.global_position.x < middle.x,
        "Settings and the clock occupy their assigned corners")
    check(is_equal_approx(clock.size.x,game.ui.widgets.size.x) and not _find("WidgetGrip"),
        "The island clock fills its column without a drag icon")
    check(game.ui.quick_slot(0).has_node("Hotkey"),
        "The first pocket shows its keyboard shortcut")
    await _snap("hud")


func _toasts() -> void:
    var hud = game.ui
    var workspace = game.monitors.workspace
    var previous_edge: String = workspace.dock.edge if workspace else ""
    if workspace: workspace.set_dock_position("bottom")
    await create_timer(.32).timeout
    var held := _find("HudHeldItem")
    var message := "package.json   ·   Nooken   ·   Ctrl + Z"
    for appearance in ["light","dark"]:
        U.apply_theme(appearance)
        game.toast(message)
        await create_timer(.2).timeout
        var toast: Control = hud.toast_node
        var scene := "%s in %s appearance" % [root.size,appearance]
        var pocket_bounds: Rect2 = hud.quickbar.get_global_rect()
        var toast_bounds := toast.get_global_rect()
        var clears_pockets: bool = toast_bounds.position.y > pocket_bounds.end.y if hud.pockets_on_top() else \
            toast_bounds.end.y < pocket_bounds.position.y
        check(toast.is_visible_in_tree() and root.get_visible_rect().encloses(toast_bounds) and clears_pockets and
            (not workspace or not toast_bounds.intersects(workspace.dock.bar.get_global_rect())),
            "Toast clears the pockets and dock at " + scene)
        game.equip("pocket_usb")
        await create_timer(.15).timeout
        toast_bounds = toast.get_global_rect()
        var held_bounds := held.get_global_rect()
        var clears_held: bool = toast_bounds.position.y > held_bounds.end.y if hud.pockets_on_top() else \
            toast_bounds.end.y < held_bounds.position.y
        check(toast.is_visible_in_tree() and clears_held, "A visible toast clears the held item at " + scene)
        await _snap("toast-pockets-"+appearance)
        game.equip("")
        game.open("settings")
        await create_timer(.3).timeout
        game.toast("A longer island notification with enough text to wrap across more than one line in the toast.")
        await create_timer(.2).timeout
        toast = hud.toast_node
        check(toast.is_visible_in_tree() and root.get_visible_rect().encloses(toast.get_global_rect()) and
            not toast.get_global_rect().intersects(_find("OptionsPage").get_global_rect()),
            "A long toast fits beside Settings at " + scene)
        await _snap("toast-settings-"+appearance)
        game.close_all()
        await create_timer(.25).timeout
    var cover := U.sheet(hud.overlay)
    U.fill(cover)
    game.toast("Pending notice")
    await process_frame
    check(not hud.toast_node.is_visible_in_tree(),"A full viewport defers the notification")
    cover.free()
    await create_timer(.15).timeout
    check(hud.toast_node.is_visible_in_tree(),"A pending toast appears when the space clears")
    hud.dismiss_toast()
    if workspace: workspace.set_dock_position(previous_edge)
    U.apply_theme(U.theme_mode(db.settings))
    await create_timer(.3).timeout


func _usb_drives() -> void:
    var indicator = game.ui.removable_drives
    var button: Button = indicator._button
    var menu: PopupMenu = indicator._menu
    var first := {"id":"sample-1","label":"Tidepool","detail":"/dev/sdb1"}
    var second := {"id":"sample-2","label":"Field backup","detail":"/dev/sdc1"}
    var actions: Array[Dictionary] = []
    var replies: Array[Dictionary] = []
    var toast_text := func() -> String:
        if not is_instance_valid(game.ui.toast_node): return ""
        var messages: Array[Node] = game.ui.toast_node.find_children("*","Label",true,false)
        return (messages[0] as Label).text if not messages.is_empty() else ""
    indicator.request = func(job: String, args: Dictionary, complete: Callable) -> void:
        if job == "removable_drives": actions.append(args)
        complete.call({"opened":true} if args.action == "open" else replies.pop_front())
    indicator.observe([])
    check(not button.visible,"Hide the USB control when there are no drives")
    for appearance in ["light","dark"]:
        U.apply_theme(appearance)
        indicator.observe([first])
        await process_frame
        check(button.visible and button.accessibility_name == "USB drive · Tidepool"
            and root.get_visible_rect().encloses(button.get_global_rect()),"Fit the USB drive control in " + appearance)
        check(button.get_node_or_null("ShortcutIcon") is TextureRect,"Use the illustrated HUD shortcut for USB drives")
        check(is_instance_valid(game.ui.toast_node),"Announce the drive insertion")
        game.ui.dismiss_toast()
        check(button.visible,"Keep the USB drive reachable after the notification closes")
        await click(button)
        check(menu.visible and menu.item_count == 2 and menu.get_item_text(0) == "Open Tidepool"
            and menu.get_item_text(1) == "Eject Tidepool","Offer Open and Eject for a single drive")
        if menu.visible:
            menu.index_pressed.emit(0)
            menu.hide()
        check(actions.pop_back() == {"action":"open","id":first.id},"Open the selected drive")
        replies.append({"ejected":false,"reason":"failed"})
        await click(button)
        if menu.visible:
            menu.index_pressed.emit(1)
            menu.hide()
        check(actions.pop_back() == {"action":"eject","id":first.id} and button.visible
            and toast_text.call().begins_with("Couldn’t eject"),"Keep a busy drive reachable and explain the eject failure")
        indicator.observe([first,second])
        game.ui.dismiss_toast()
        replies.append({"ejected":true})
        await click(button)
        check(menu.visible and menu.item_count == 4 and menu.get_item_text(3).begins_with("Eject " + second.label),
            "Offer both actions for every connected drive")
        if menu.visible:
            menu.index_pressed.emit(3)
            menu.hide()
        check(actions.pop_back() == {"action":"eject","id":second.id}
            and toast_text.call() == "You can unplug Field backup.","Confirm only the selected successful eject")
        indicator.observe([first])
        check(button.visible,"Keep the other connected drive reachable")
        indicator.observe([])
        check(not button.visible and not menu.visible,"Remove the control and close its menu after unplugging")
        game.ui.dismiss_toast()
    indicator.request = Callable()
    U.apply_theme(U.theme_mode(db.settings))


func _island_actions() -> void:
    var slot: Button = game.ui.quick_slot(0)
    var item: String = slot.get_meta("carry_id","")
    if not item:
        check(false,"A new island starts with an item in pocket one")
        return
    await click(slot)
    await process_frame
    var held := _find("HudHeldItem")
    check(db.hand == item and held != null and held.is_visible_in_tree() and
        not held.get_global_rect().intersects(game.ui.quickbar.get_global_rect()),
        "Selecting a pocket shows the held item above the pocket bar")
    if not await _press("HudHeldItem"): return
    check(game.mode == "item" and game.args.get("id") == item,"Held item opens its details")
    await keyboard(KEY_ESCAPE)
    await keyboard(KEY_ESCAPE)
    await create_timer(.4).timeout
    check(not game.mode and not db.hand,"Escape closes the details, then puts the item away")


func _dock_press(dock: Control, id: String) -> bool:
    var button := dock.find_child(id,true,false) as Button
    if not button or not button.is_visible_in_tree() or button.disabled:
        check(false,"Missing workspace action " + id)
        return false
    var parent := button.get_parent()
    while parent:
        if parent is ScrollContainer: parent.ensure_control_visible(button)
        parent = parent.get_parent()
    await process_frame
    # A pending theme change can rebuild the entire dock during layout.
    button = dock.find_child(id,true,false) as Button
    if not button or not button.is_visible_in_tree() or button.disabled:
        check(false,"Workspace action unavailable after layout " + id)
        return false
    await click(button)
    await create_timer(.3).timeout
    return true


func _dock_controls() -> void:
    if not game.feeds.nested or not game.service.qa: return
    var space = game.monitors.workspace
    var dock = space.dock
    var original_height: float = dock.bar.size.y
    space.set_dock_items([])
    await create_timer(.35).timeout
    check(not dock.visible and dock.reserved_height() == 0. and dock.bar.find_children("*","Button",true,false).is_empty(),
        "Removing every dock item releases the shelf and its work area")
    space.set_dock_preference("density","compact")
    space.set_dock_preference("width","full")
    space.set_dock_items(["divider","applications","workspace","audio","divider"])
    await process_frame
    check(not dock._has_items and dock.reserved_height() == 0.,
        "Absent windows, playback and separators cannot create an empty full-width dock")
    var system = game.modules.options.system
    var transport: Callable = system.transport
    var levels: Dictionary = system.levels
    var sample := preload("res://qa/ui_pixel_system_fixture.gd").new()
    system.transport = func(job: String, request: Dictionary, callback: Callable):
        if callback.is_valid(): callback.call_deferred(sample.respond(job,request))
    if not dock.status.windows_host():
        system.levels = {}
        system._next_summary = 0
        space.set_dock_items(["volume"])
        await create_timer(.45).timeout
        check(dock.visible and dock.bar.find_child("DockVolume",true,false),
            "A device-only dock starts without a cached device reading")
    space.set_dock_items(["new","splitter","clock"])
    await create_timer(.35).timeout
    var gap := dock.bar.find_child("DockSpace",true,false) as Control
    var pointer := InputEventMouseMotion.new()
    if gap: pointer.position = gap.get_global_rect().get_center()
    check(gap and gap.size.x > 0 and not dock.accepts(pointer),
        "The transparent space between full-width dock groups passes clicks through")
    var motion := U.reduced_motion
    U.reduced_motion = true
    space.set_dock_items(null)
    await process_frame
    var added := dock.bar.find_child("WindowOptions",true,false) as Button
    check(added and added.is_visible_in_tree() and is_equal_approx(added.modulate.a,1.),
        "Reduced motion makes new dock controls immediately legible")
    U.reduced_motion = motion
    await create_timer(.5).timeout
    var bounds: Rect2 = dock.bar.get_global_rect()
    check(bounds.size.y < original_height and absf(dock.size.x - bounds.size.x - U.px(U.SM)*2) <= 1.,
        "Compact Full width fills the screen between its two gutters")
    var plate := dock.bar.find_child("DockGroup1",true,false).get_theme_stylebox("panel") as U.Surface
    check(plate and plate.border_width_top == U.px(U.RULE) and not plate.shadow_size and not plate.bevel,
        "The compact shelf has one thin outside edge")
    for key in ["ReturnIsland","NewWindow"]:
        var action := dock.bar.find_child(key,true,false) as Button
        var face := action.get_theme_stylebox("normal") as U.Surface if action else null
        check(face and not face.border_width_top and not face.shadow_size and not face.bevel,
            "Compact "+key+" has no nested frame or shadow")
    for control: Button in dock.bar.find_children("*","Button",true,false):
        if control.is_visible_in_tree():
            check(bounds.grow(.5).encloses(control.get_global_rect()) and control.accessibility_name,
                "Complete, named compact control " + control.name)
    var clock := dock.bar.find_child("DockClock",true,false) as Button
    var scale_y := root.get_final_transform().get_scale().y
    var minimum := U.SMALL if scale_y * U.px(U.CAPTION) < U.px(U.MICRO) else U.CAPTION
    check(clock and clock.get_theme_font_size("font_size") >= U.px(minimum),
        "A scaled-down dock keeps the clock legible")
    await _snap("dock-compact-full")
    if not dock.status.windows_host():
        check(dock.bar.find_child("DockBattery",true,false).tooltip_text.contains("82%"),
            "The battery reports the device reading")
        if await _dock_press(dock,"WindowOptions"):
            var picker: Control = dock.menu
            var selected := root.gui_get_focus_owner()
            var reading: Dictionary = system.levels.duplicate()
            var missing := reading.duplicate()
            missing.battery = -1
            system.levels = missing
            await process_frame
            await process_frame
            check(is_instance_valid(picker) and dock.menu == picker and selected == root.gui_get_focus_owner(),
                "A device update leaves the layout menu and keyboard focus in place")
            await keyboard(KEY_ESCAPE)
            await create_timer(.15).timeout
            check(not dock.bar.find_child("DockBattery",true,false),
                "A missing device leaves the dock after the menu closes")
            system.levels = reading
            await create_timer(.15).timeout
        for scenario in [["DockVolume","volume",KEY_RIGHT,66],["DockBrightness","brightness",KEY_LEFT,77]]:
            if not await _dock_press(dock,scenario[0]): break
            var slider := root.gui_get_focus_owner() as HSlider
            check(slider and dock.menu_has_focus() and root.get_visible_rect().encloses(dock.menu.get_global_rect()),
                "Opening %s focuses its slider" % scenario[0])
            var width: float = dock.size.x
            var preferred: float = dock.menu.size.x
            dock.size.x = U.px(U.LIMIT)
            await create_timer(.2).timeout
            check(dock.menu and dock.menu.position.x >= U.px(U.SM) and
                dock.menu.get_rect().end.x <= dock.size.x - U.px(U.SM) and slider.has_focus(),
                "A narrow dock keeps %s and its focused slider between both gutters" % scenario[0])
            dock.size.x = width
            await create_timer(.2).timeout
            check(dock.menu and dock.menu.size.x == preferred and slider.has_focus(),
                "Restoring the width keeps %s open at its preferred size" % scenario[0])
            if scenario[1] == "volume":
                await keyboard(KEY_TAB,false,true)
                check(root.gui_get_focus_owner() == dock.menu.find_child("DockMute",true,false),
                    "Mute joins keyboard navigation when the reading arrives")
                await keyboard(KEY_TAB)
                space.set_dock_items(["new","applications","volume","brightness","clock"])
                await process_frame
                check(is_instance_valid(slider) and slider.has_focus() and dock.menu_has_focus(),
                    "A dock refresh leaves the live slider and its focus intact")
                space.set_dock_items(null)
                await process_frame
            await _snap("dock-"+scenario[1])
            await keyboard(scenario[2])
            await keyboard(KEY_ESCAPE)
            await create_timer(.25).timeout
            check(system.levels.get(scenario[1]) == scenario[3] and not dock.menu and
                dock.bar.find_child(scenario[0],true,false).has_focus(),
                "Escape flushes the last %s change and returns focus" % scenario[1])
        var replies: Array[Callable] = []
        system.transport = func(_job: String, _request: Dictionary, callback: Callable): replies.append(callback)
        for action in ["summary","volume","lock_provider"]:
            system.request("controls",{"action":action},Callable())
        replies[1].call({"available":true,"volume":32})
        replies[0].call({"available":true,"volume":88})
        replies[2].call({"ok":true})
        check(system.levels.get("volume") == 32,
            "Late summaries and session replies cannot replace a newer volume reading")
        system.levels = sample.respond("controls",{"action":"summary"})
        if await _dock_press(dock,"DockWifi"):
            check(game.mode == "connections" and _find("WiFiTab"),"Wi-Fi opens its own Connections tab")
            game.close_all()
            await create_timer(.35).timeout
    else:
        check(not dock.bar.find_child("DockBattery",true,false) and dock.bar.find_child("DockVolume",true,false),
            "The Windows host offers settings links without claiming Linux sensor readings")
        var width: float = dock.size.x
        dock.size.x = U.px(U.PICKER)
        await create_timer(.2).timeout
        if await _dock_press(dock,"DockMore"):
            var link := dock.menu.find_child("MoreDockBrightness",true,false) as Button
            check(link and link.find_children("*","Label",true,false).any(func(label): return label.text == L10n.text("Display")),
                "More names the Windows Display shortcut just as the editor does")
            await keyboard(KEY_ESCAPE)
        dock.size.x = width
    system.transport = transport
    system.levels = levels
    space.set_dock_preference("density","standard")
    space.set_dock_preference("width","fit")
    await create_timer(.35).timeout


func _workspaces() -> void:
    if not game.feeds.nested: return
    var space = game.monitors.workspace
    var dock = space.dock
    var original := U.theme_mode(db.settings)
    for appearance in ["light","dark"]:
        U.apply_theme(appearance)
        await process_frame
        check(not dock.bar.find_child("WorkspaceStrip",true,false) and
            root.get_visible_rect().encloses(dock.bar.get_global_rect()),
            "An empty desktop has no workspace strip at %s in %s" % [root.size,appearance])
        check(dock.bar.find_child("NewWindow",true,false)!=null,"An empty computer offers the Launcher button")
        var separators: Array = dock.bar.find_children("Divider*","Control",true,false).filter(func(rule): return rule.is_visible_in_tree())
        check(separators.size() == 1 and dock.bar.find_child("DockClock",true,false) and dock.bar.find_child("DockWifi",true,false),
            "An empty computer keeps the clock and Wi-Fi, with only the divider before the system controls")
        var hud_y: float = game.ui.shortcut_margin(true).y + U.control_size(game.ui.shortcut_side())*.5
        check(absf(dock.bar.get_rect().get_center().y-hud_y)<=1.,"The top dock shares the HUD shortcut centerline")
        await _snap("workspace-strip-"+appearance)
        if game.locations.options().size() > 1:
            var badge := dock.bar.find_child("ReturnIsland",true,false) as Button
            var label := badge.get_meta("location_label") as Label if badge else null
            check(label and label.get_parent().get_child_count()==2 and not dock.bar.find_child("LocationPicker",true,false),
                "The dock location badge contains just its artwork and label")
            if not await _dock_press(dock,"ReturnIsland"): return
            check(dock.find_child("LocationMenu", true, false) and not game.mode,
                "The walking dock opens the quick switcher in place")
            await _snap("location-switcher-" + appearance)
            if not await _dock_press(dock,"DockAllLocations"): return
            var directory := _find("TravelDirectory")
            var search := _find("TravelSearch")
            var island := _find("TravelRow_bay")
            check(directory and island and island.get_index()==0 and island.find_child("TravelCurrent", true, false)
                and search and search.has_focus() and root.get_visible_rect().encloses(directory.get_global_rect()),
                "The Travel window fits and focuses search with the current location first")
            await _snap("travel-window-"+appearance)
            await keyboard(KEY_ESCAPE)
            check(not game.mode and game.locations.current_instance()=="bay",
                "Escape closes Travel without changing the current location")
        space.set_dock_position("bottom")
        await create_timer(.3).timeout
        hud_y = dock.size.y-game.ui.shortcut_margin(false).y-U.control_size(game.ui.shortcut_side(false))*.5
        check(absf(dock.bar.get_rect().get_center().y-hud_y)<=1. and
            game.ui.quickbar.get_rect().end.y<=dock.bar.position.y,"The bottom dock aligns with shortcuts and fits below the pockets")
        await _snap("workspace-bottom-"+appearance)
        space.set_dock_items(["splitter","workspace","splitter","applications","splitter","divider","new",
            "divider","divider","layout","divider","splitter","divider","island","divider","splitter"])
        await process_frame
        var first := dock.bar.find_child("DockGroup4",true,false) as Control
        var next := dock.bar.find_child("DockGroup5",true,false) as Control
        check(first and next and first.get_global_rect().end.x<next.get_global_rect().position.x and
            not dock.bar.find_child("DockGroup2",true,false) and not dock.bar.find_child("DockGroup3",true,false),
            "Splitters make separate contours and skip the empty workspace and windows groups")
        var rules: Array = dock.bar.find_children("Divider*","Control",true,false).filter(func(rule): return rule.is_visible_in_tree())
        check(first and rules.size()==1 and first.is_ancestor_of(rules[0]),
            "Only one divider remains between controls after hiding empty items and group edges")
        space.set_dock_items(null)
        await keyboard(KEY_5,false,false,true)
        await create_timer(.3).timeout
        check(absf(dock.size.y-dock.bar.get_rect().end.y-dock._app_margin)<=1.,"App views move the bottom dock to its configured inset")
        if game.locations.options().size() > 1:
            var badge := dock.bar.find_child("ReturnIsland",true,false) as Button
            check(badge and not dock.bar.find_child("LocationPicker",true,false),
                "The app view has one location badge")
            if not badge: return
            await hit(badge.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
            await create_timer(.3).timeout
            check(space.showing and not game.mode and dock.menu_has_focus(),
                "Right-click opens the quick switcher over the app view from the bottom dock")
            if not await _dock_press(dock,"DockAllLocations"): return
            check(space.showing and game.mode=="islands" and _find("TravelSearch").has_focus(),
                "All locations opens Travel over the app view from the bottom dock")
            await _snap("travel-window-bottom-app-"+appearance)
            await keyboard(KEY_ESCAPE)
            check(not game.mode and space.showing,"Escape returns to the app view")
        space.set_dock_position("top")
        await create_timer(.3).timeout
        check(absf(dock.bar.position.y-dock._app_margin)<=1.,"App views move the top dock to its configured inset")
        check(space.pages.current()==5 and space.showing and not game.mode and
            not dock.bar.find_child("WorkspaceStrip",true,false),
            "Opening an empty workspace by its shortcut leaves the strip hidden")
        if game.locations.options().size() > 1:
            var badge := dock.bar.find_child("ReturnIsland",true,false) as Button
            if not badge: return
            badge.grab_focus()
            await keyboard(KEY_F10,false,true)
            await create_timer(.3).timeout
            check(space.showing and not game.mode and dock.menu_has_focus(),
                "Shift + F10 opens the quick switcher over the app view from the top dock")
            if not await _dock_press(dock,"DockAllLocations"): return
            check(space.showing and game.mode=="islands" and _find("TravelSearch").has_focus(),
                "All locations opens Travel over the app view from the top dock")
            await _snap("travel-window-top-app-"+appearance)
            await keyboard(KEY_ESCAPE)
        if not await _dock_press(dock,"ReturnIsland"): return
        check(not space.showing and game.ui.play.visible,"The island button leaves an empty desktop")
    U.apply_theme(original)


func _settings_frame(id: String) -> bool:
    var sheet := _find("OptionsPage")
    var picker := _find("SettingsCategory") as OptionButton
    if not sheet or not picker:
        check(false,"Missing settings frame or picker on " + id)
        return false
    var active := _find("Settings" + id.capitalize()) as Button
    var ok: bool = game.mode == "settings" and game.args.get("category") == id and active != null and \
        active.accessibility_name.contains("selected") and picker.selected == Settings.CATEGORIES.keys().find(id)
    check(ok,"Tab and picker agree on " + id)
    check(sheet.get_global_rect().is_equal_approx(_sheet_rect),"Fixed sheet bounds on " + id +
        " (expected %s, got %s)" % [_sheet_rect,sheet.get_global_rect()])
    return ok


func _category(id: String) -> bool:
    if not await _press("Settings" + id.capitalize()): return false
    return _settings_frame(id)


func _hover() -> void:
    var sheet := _find("OptionsPage")
    var sidebar := _find("MenuSidebar")
    var ribbon := _find("MenuRibbon")
    var tip := _find("MenuTabHint")
    check(sidebar and sidebar.is_visible_in_tree() and ribbon,"Settings has a labeled sidebar and title badge")
    if not sidebar or not ribbon: return
    check(_find("MenuMark") == null and ribbon.get_global_rect().intersects(_sheet_rect),
        "The Settings badge sits by itself on the sheet")
    var bottom := sidebar.get_global_rect().position.y
    for key in Settings.CATEGORIES:
        var button := _find("Settings" + key.capitalize()) as Button
        check(button and button.text == Settings.CATEGORIES[key][0] and button.accessibility_name.begins_with(button.text)
            and button.get_meta(&"button_symbol",&"") == Settings.CATEGORIES[key][1]
            and button.get_global_rect().position.y >= bottom and sidebar.get_global_rect().encloses(button.get_global_rect()),
            "The %s category has a visible label, name, icon and its own row" % key)
        if button: bottom = button.get_global_rect().end.y
    var heading := _find("SettingsCategory")
    var start := heading.get_global_rect()
    var stable := true
    for id in ["SettingsControls","SettingsDesktop","SettingsGraphics","SettingsAppearance"]:
        var tab := _find(id)
        var event := InputEventMouseMotion.new()
        event.position = tab.get_global_rect().get_center()
        event.global_position = event.position
        root.push_input(event,true)
        for i in 4:
            await process_frame
            if not sheet.is_visible_in_tree() or not sheet.get_global_rect().is_equal_approx(_sheet_rect) or \
                    not heading.get_global_rect().is_equal_approx(start) or not sidebar.is_visible_in_tree():
                stable = false
            if tip and tip.is_visible_in_tree(): stable = false
    check(stable,"Rapid hovers keep the book and heading still without covering content with labels")


func _appearance() -> void:
    if not await _category("appearance"): return
    var sheet := _find("OptionsPage")
    for index in [1,0]:
        var dark: bool = index == 0
        var mode := "dark" if dark else "light"
        var key := "app_theme%d" % index
        if not await _press(key): return
        var option := _find(key) as Button
        var panel := sheet.get_theme_stylebox("panel") as StyleBoxFlat
        var selected := option.get_theme_stylebox("normal") as StyleBoxFlat
        var mark := option.find_child("ChoiceMark",true,false) as Control
        check(U.Palette.dark == dark and db.settings.get("app_theme") == mode and
            panel != null and panel.bg_color == U.background(U.PAPER) and panel.border_color == U.background(U.FRAME_RIM),
            "Switching to " + mode + " repaints the open sheet and its outline")
        check(selected != null and selected.bg_color == U.background(U.ACTIVE) and
            selected.border_width_top == U.px(U.BUTTON_TILE_OUTLINE) and selected.border_color == U.color(U.ACTIVE_OUTLINE) and
            mark != null and mark.is_visible_in_tree(),
            "The chosen appearance has the accent face, accent outline and checkmark in " + mode)
        await _snap("appearance-" + mode)
    var toggle := _find("reduced_motion") as Button
    if not await _press("reduced_motion"): return
    check(toggle.text == "On" and U.reduced_motion and db.settings.get("reduced_motion") == true,
        "The Reduce motion switch changes the live game setting")
    var probe := [0.]
    var tween := U.motion(toggle,func(value: float): probe[0] = value,0.,1.,.18)
    check(tween == null and probe[0] == 1.,"Reduced motion settles immediately at the final value")
    await _press("reduced_motion")
    check(not U.reduced_motion and toggle.text == "Off","Restore the default motion preference")


func _keyboard() -> void:
    var tab := _find("SettingsGraphics")
    tab.grab_focus()
    await keyboard(KEY_END)
    check(_find("SettingsSystem").has_focus(),"End reaches System in the sidebar")
    await keyboard(KEY_DOWN)
    check(_find("SettingsEnvironment").has_focus(),"Down wraps to the first category")
    await keyboard(KEY_UP)
    check(_find("SettingsSystem").has_focus(),"Up wraps to the last category")
    await keyboard(KEY_HOME)
    check(_find("SettingsEnvironment").has_focus(),"Home reaches Environment")
    check(game.args.get("category") == "appearance","Moving focus leaves the open page in place")
    tab.grab_focus()
    await keyboard(KEY_TAB)
    check(_find("SettingsAudio").has_focus(),"Tab focuses the next category")
    await keyboard(KEY_ENTER)
    await process_frame
    if not _settings_frame("audio"): return
    var master := _find("master") as HSlider
    if not master:
        check(false,"Missing master slider")
        return
    master.grab_focus()
    await keyboard(KEY_HOME)
    await keyboard(KEY_RIGHT)
    var fill := master.get_theme_stylebox("grabber_area") as StyleBoxFlat
    check(master.value == master.min_value + master.step and fill != null and fill.corner_radius_top_right == 0 and
        fill.corner_radius_bottom_right == 0,"The first slider step ends flush under the thumb")
    await _snap("audio-low")
    await keyboard(KEY_END)
    check(master.value == master.max_value,"End restores full master volume")


func _widgets() -> void:
    if not await _press("HudTab_widgets"): return
    check(game.args.get("catalog_query","").is_empty() and game.args.get("catalog_page",0) == 0,
        "Widgets clears the shortcut search before leaving the catalog")
    var width := _find("HudWidgetWidth") as HSlider
    if width:
        var reset := _find("HudWidgetReset")
        check(reset and absf(width.get_global_rect().get_center().y - reset.get_global_rect().get_center().y) <= 1.,
            "The widget width slider and its reset action share a centerline")
        var before := width.value
        width.grab_focus()
        await keyboard(KEY_LEFT)
        check(width.value < before and width.value == game.ui.widgets.width_px,"Widget width updates through the HUD editor")
        await keyboard(KEY_RIGHT)
    else: check(false,"Missing HUD width slider")
    await _snap("widget-editor")


func _submenus() -> void:
    if not await _category("hud"): return
    if not await _press("EditHud"): return
    await create_timer(.3).timeout
    check(game.mode == "hud_shortcuts" and _find("MenuBack") != null,"Island HUD opens the HUD editor with a Back action")
    var hud_category := _find("SettingsHud")
    var page := _find("OptionsPage")
    var available: float = game.ui.overlay.get_global_rect().end.x - _sheet_rect.position.x - U.px(U.LG)
    var expected_width := minf(_sheet_rect.size.x+U.px(U.BOOK_WIDE_WIDTH)-U.px(U.BOOK_WIDTH), available)
    # The tween can settle within a fraction of a logical pixel.
    var deadline := Time.get_ticks_msec() + 1000
    while is_instance_valid(page) and absf(page.get_global_rect().size.x - expected_width) > .5 \
            and Time.get_ticks_msec() < deadline:
        await process_frame
    var frame := page.get_global_rect() if is_instance_valid(page) else Rect2()
    check(hud_category != null and hud_category.accessibility_name.contains("selected") and
        frame.position.is_equal_approx(_sheet_rect.position) and is_equal_approx(frame.size.y,_sheet_rect.size.y) and
        absf(frame.size.x - expected_width) <= .5 and root.get_visible_rect().encloses(frame),
        "The HUD editor widens while keeping its category, anchor and height")
    var query := _find("FindHudShortcut") as LineEdit
    if not await _press("HudTab_bottom"): return
    query.text = "islands"
    query.text_changed.emit(query.text)
    if not await _press("HudTab_top"): return
    query.text = "browser"
    query.text_changed.emit(query.text)
    var depth: int = game.trail.size()
    if not await _press("OpenHudAnimation"): return
    if not await _press("HudMotionShortcuts"): return
    await create_timer(.3).timeout
    query = _find("FindHudShortcut") as LineEdit
    check(game.mode == "hud_shortcuts" and game.trail.size() == depth and query and query.text == "browser",
        "The link back from HUD animation restores the editor and its query without nesting another copy")
    if not await _press("HudTab_bottom"): return
    check(query.text == "islands","Returning through HUD animation retains each corner's own query")
    await _widgets()
    if not await _press("MenuBack"): return
    var returned := _find("OptionsPage")
    deadline = Time.get_ticks_msec() + 1000
    var shrinking := false
    while returned and returned.size.x > _sheet_rect.size.x and Time.get_ticks_msec() < deadline:
        if returned.size.x < frame.size.x: shrinking = true
        await process_frame
    check(shrinking,"Returning from Edit HUD animates the far edge back to its original width")
    if not _settings_frame("hud"): return
    for key in ["desktop","graphics","controls","connectivity","integrations"]:
        if not await _category(key): return
    if not await _press("OpenPlugins"): return
    check(game.mode == "plugins" and _find("InstallPlugin"),"Integrations opens the installed plugins")
    if not await _press("Plugin_" + "puffin.watch".validate_node_name()): return
    check(game.mode == "plugin_details" and game.args.get("plugin") == "puffin.watch" and _find("TogglePlugin"),
        "The Plugins list opens the selected plugin's controls")
    if not await _press("MenuBack"): return
    check(game.mode == "plugins","Back returns to Plugins")
    var list := _find("InstalledPlugins") as ScrollContainer
    var rows := list.find_children("Plugin_*","Button",true,false)
    if rows:
        var last := rows.back() as Button
        var id := last.name
        last.grab_focus()
        list.ensure_control_visible(last)
        await process_frame
        var offset := list.scroll_vertical
        await keyboard(KEY_ENTER)
        await process_frame
        check(game.mode == "plugin_details","Enter opens the focused plugin")
        await keyboard(KEY_ESCAPE)
        await create_timer(.3).timeout
        list = _find("InstalledPlugins") as ScrollContainer
        last = _find(id) as Button
        check(list and last and last.has_focus(true) and list.get_global_rect().encloses(last.get_global_rect())
            and abs(list.scroll_vertical-offset) <= 1,"Escape returns to the same visible plugin and list position")
    else: check(false,"The plugins list has keyboard destinations")
    if not await _press("MenuBack"): return
    var return_transition: Tween = game.ui._window_entry
    if return_transition and return_transition.is_running(): await return_transition.finished
    if not _settings_frame("integrations"): return
    if not await _category("agents"): return
    if not await _press("AddCharacterRule"): return
    check(_find("CharacterModel") != null and _find("OptionsPage").get_global_rect().is_equal_approx(_sheet_rect),
        "The agent character editor stays in the settings frame")
    if not await _press("MenuBack"): return
    if not _settings_frame("agents"): return
    check(not _find("CharacterModel"),"Back dismisses the character editor")
    if not await _category("system"): return
    if not await _press("OpenStockSettings"): return
    await create_timer(.3).timeout
    var search := _find("StockSearch") as LineEdit
    check(game.mode == "stock_settings" and search != null and search.is_visible_in_tree(),
        "Stock settings opens from System with an editable search field")
    if not search: return
    search.grab_focus()
    await keyboard(KEY_TAB)
    check(game.mode == "stock_settings" and not search.has_focus(),"Tab moves focus within the stock editor")
    await _snap("stock")
    await _color_popup(search)
    if not await _press("MenuBack"): return
    await create_timer(.3).timeout
    _settings_frame("system")


func _color_popup(search: LineEdit) -> void:
    search.text = "desktop.windows.border_color"
    search.text_changed.emit(search.text)
    for i in 4: await process_frame
    var swatch := _find("ColorSwatch") as Button
    var list := _find("StockScroll") as ScrollContainer
    var field := _find("StockValue") as LineEdit
    var original := field.text
    var before := swatch.get_global_rect()
    var offset := list.scroll_vertical
    await click(swatch)
    await create_timer(.25).timeout
    var picker := _find("StockColor")
    check(picker and not list.is_ancestor_of(picker) and root.get_visible_rect().encloses(picker.get_global_rect()),
        "The floating color editor fits without expanding the list")
    if not picker: return
    await click(_find("Alpha"))
    check(_find("ColorHex").text.length()==9,"Clicking the opacity rail updates RGBA")
    await _snap("stock-color")
    await click(_find("ColorCancel"))
    for i in 3: await process_frame
    check(not _find("StockColor") and field.text==original and swatch.has_focus()
        and swatch.get_global_rect()==before and list.scroll_vertical==offset,
        "Cancel preserves focus, the draft, list position and row bounds")
    await click(swatch)
    await process_frame
    await keyboard(KEY_ESCAPE)
    await process_frame
    check(game.mode=="stock_settings" and not _find("StockColor"),"Escape dismisses only the color popup")
    await click(swatch)
    await process_frame
    await hit(_find("CloseOptions").get_global_rect().get_center())
    await process_frame
    check(game.mode=="stock_settings" and not _find("StockColor"),"Clicking outside consumes the click")


func _compact() -> void:
    var overlay: Control = game.ui.overlay
    var full_size := overlay.size
    overlay.size = Vector2(580,510)
    await create_timer(.3).timeout
    var picker := _find("SettingsCategory") as OptionButton
    check(picker.is_visible_in_tree() and not _find("SettingsSystem").is_visible_in_tree() and
        picker.item_count == Settings.CATEGORIES.size(),"Narrow windows expose the same destinations in the heading")
    if await _press("SettingsCategory"):
        var menu := picker.get_popup()
        check(menu.visible,"A pointer click opens the compact dropdown")
        if menu.visible:
            check(menu.get_focused_item() == picker.selected,"Opening the category picker focuses the current choice")
            var index := Settings.CATEGORIES.keys().find("controls")
            menu.set_focused_item(index-1)
            await keyboard(KEY_DOWN)
            await keyboard(KEY_ENTER)
            await create_timer(.2).timeout
            check(not menu.visible and game.mode == "settings" and game.args.get("category") == "controls",
                "Enter opens the focused category without a second modal")
            if menu.visible: menu.hide()
    await _snap("compact")
    overlay.size = full_size
    await create_timer(.3).timeout


func exercise() -> void:
    var path := profile_root().path_join("reference-%d-%d" % [Time.get_ticks_usec(),randi()])
    OS.set_environment("NOOKEN_GAME_CONFIG",path.path_join("game.local.toml"))
    root.size = DESKTOP
    await boot(path)
    game.force_input = true
    for size in [DESKTOP,SMALL]:
        root.size = size
        await create_timer(.5).timeout
        print("Reference window ",root.size," canvas ",root.get_visible_rect().size)
        await _hud()
        await _performance()
        await _toasts()
        await _usb_drives()
        await _island_actions()
        await _launcher()
        await create_timer(.3).timeout
        await keyboard(KEY_I)
        await create_timer(.3).timeout
        check(game.mode == "bag" and _find("ImportFiles") and not _find("PocketOutfits") and
            not _find("PocketAddons") and not _find("LockerTab"),"Pockets opens with its item controls")
        await keyboard(KEY_ESCAPE)
        await create_timer(.4).timeout
        check(not game.mode,"Escape returns to play")
        if not await _press("HudSettings"): break
        await create_timer(.4).timeout
        var sheet := _find("OptionsPage")
        if not sheet:
            check(false,"Settings sheet missing")
            break
        _sheet_rect = sheet.get_global_rect()
        check(root.get_visible_rect().encloses(_sheet_rect) and
            _sheet_rect.get_center().x < root.get_visible_rect().get_center().x and
            is_equal_approx(_sheet_rect.size.x,U.px(U.BOOK_WIDTH)+U.px(U.BOOK_NAV_WIDTH)+U.px(U.LG)) and _sheet_rect.size.y <= U.px(U.BOOK_HEIGHT),
            "The menu opens at its fixed width on the left at %s" % root.size)
        if not _settings_frame("environment"): break
        await _snap("environment")
        await _hover()
        await _appearance()
        await _keyboard()
        await _submenus()
        if game.mode != "settings": break
        if size == SMALL: await _compact()
        if not await _press("CloseOptions"): break
        check(not game.mode,"Close returns to the island")
        await create_timer(.3).timeout
        await _workspaces()
        await _dock_controls()
    await _launcher_ranking()
    root.size = DESKTOP
    await create_timer(.5).timeout
    await _app_library()
    await _app_shortcut_conflicts()
    await done()
