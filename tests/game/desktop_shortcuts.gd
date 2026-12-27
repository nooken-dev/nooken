extends "res://qa/managed_windows.gd"
## The Wayland clients run on private displays. Send keys only to this test
## viewport, never to a desktop application outside the disposable island.
const Apps = preload("res://desktop/linux_apps.gd")
const SUPER := KEY_MASK_META
const SHIFT := KEY_MASK_SHIFT
const CTRL := KEY_MASK_CTRL
const ALT := KEY_MASK_ALT
const ALIAS := CTRL | ALT
var _draw_gpu := PackedFloat64Array()
var _viewport: RID
var prefix := SUPER


func chord(code: int, mask := SUPER) -> void:
    var mods := {SUPER:KEY_META, CTRL:KEY_CTRL, ALT:KEY_ALT, SHIFT:KEY_SHIFT}
    var held := 0
    for flag in mods:
        if mask & flag:
            held |= flag
            _event(mods[flag],true,held,0,KEY_LOCATION_LEFT)
    _event(code,true,held)
    await process_frame
    _event(code,false,held)
    var order := mods.keys()
    order.reverse()
    for flag in order:
        if mask & flag:
            held &= ~flag
            _event(mods[flag],false,held,0,KEY_LOCATION_LEFT)
    await process_frame
    await pause(.09)


func _button(at: Vector2, button: MouseButton, down: bool, with_super := false) -> void:
    var event := InputEventMouseButton.new()
    event.pressed = down
    event.button_index = button
    event.meta_pressed = with_super
    event.position = at
    event.global_position = at
    root.push_input(event,true)
    await process_frame


func _cycle_wheel(button: MouseButton) -> void:
    for down in [true,false]:
        await _button(root.get_visible_rect().get_center(),button,down,true)
    await pause(.18)


func modified_drag(start: Vector2, end: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
    for down in [true,false]:
        var event := InputEventMouseButton.new()
        event.pressed = down
        event.button_index = button
        event.meta_pressed = down
        event.position = start if down else end
        event.global_position = event.position
        root.push_input(event,true)
        await process_frame
        if down:
            var move := InputEventMouseMotion.new()
            move.position = end
            move.global_position = end
            move.relative = end-start
            move.button_mask = MOUSE_BUTTON_MASK_LEFT if button==MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT
            move.meta_pressed = true
            root.push_input(move,true)
            await process_frame
    await pause(.4)


func _launcher_field_color(query: LineEdit) -> Color:
    await RenderingServer.frame_post_draw
    var frame := root.get_texture().get_image()
    var point := query.get_global_rect().position + query.size * Vector2(.9,.5)
    var pixel := point * Vector2(frame.get_size()) / root.get_visible_rect().size
    return frame.get_pixelv(Vector2i(pixel))


func _check_launcher_over(web: int, reference: Color, source: String) -> bool:
    var query: LineEdit = game.modules.quick_find.query
    var opened: bool = game.mode == "quick_find" and is_instance_valid(query) and query.has_focus()
    check(opened, source + " opens the Launcher with search focused")
    if not opened: return false
    var point := query.get_global_rect().position + query.size * Vector2(.9,.5)
    check(space.hit(point).get("id", -1) == web, source + " keeps the live browser behind the search field")
    var color := await _launcher_field_color(query)
    check(absf(color.r-reference.r) + absf(color.g-reference.g) + absf(color.b-reference.b) < .04,
        source + " paints the search field above the browser")
    query.release_focus()
    await click(query)
    check(query.has_focus(), source + " lets the pointer focus the search field")
    return true


func run_desks():
    var owner: String = space.computer
    if "--work-ultra" in OS.get_cmdline_user_args():
        db.settings.quality = 3
        game.apply_settings()
        game.set_vsync(false)
        check(root.msaa_3d==Viewport.MSAA_8X,"Ultra uses 8x MSAA")
    _viewport = root.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(_viewport,true)
    var legacy: bool = space.keys.bindings == null
    prefix = ALIAS if legacy else SUPER
    if legacy and not space.keys.alternate(): space.keys.toggle_alternate()
    check(space.layout_name=="dwindle" and space.pages.current()==1,"New desktop starts on Dwindle workspace 1")
    check(not space.dock.bar.find_child("WorkspaceStrip",true,false),"The dock starts without a workspace strip")
    if not await tap_named(game.ui,"HudLauncher"):return
    await type_query("finder")
    var until := Time.get_ticks_msec()+10000
    while game.modules.app_library.pending and Time.get_ticks_msec()<until: await pause(.05)
    var rows: Array = game.modules.quick_find.results
    if Apps.available("nautilus"):
        check(Apps.file_manager()=="nautilus" and rows and rows[0].get("kind")=="nautilus"
            and not rows.any(func(row):return row.get("command")=="files"),
            "Finder prefers GNOME Files without a duplicate launcher action")
    else:
        check(rows and rows[0].get("command")=="files","Finder keeps the Files action without Nautilus")
    await keyboard(KEY_ESCAPE)
    check(space.tiles.saved_mode({"tiled":false})=="floating" and space.tiles.saved_mode({"tiled":true})=="tiled","Legacy layout choices survive migration")
    _event(KEY_ALT,true,ALIAS,0,KEY_LOCATION_RIGHT)
    _event(KEY_P,true,ALIAS,0x40)
    _event(KEY_P,false,ALIAS)
    _event(KEY_ALT,false,0,0,KEY_LOCATION_RIGHT)
    check(not game.work_focus.active and not space.palette.visible,"AltGr text does not invoke a desktop shortcut")
    await chord(KEY_SPACE)
    var palette = space.palette
    var finder = game.modules.quick_find
    check(game.mode=="quick_find" and finder.query.has_focus(),"Super+Space opens the keyboard launcher from the island")
    if game.mode!="quick_find": return
    await pause(.4)
    await shot("launcher")
    var launcher_field := await _launcher_field_color(finder.query)
    await type_query("firefox")
    check(finder.query.text=="firefox" and finder.results and finder.results[0].get("kind")=="firefox","Typing filters the installed app list")
    await keyboard(KEY_ENTER)
    var web := await ready_slot("firefox",owner)
    if web < 0: return
    check(space.dock.active_workspace_button()!=null,"The first app creates a workspace button")
    check(await title_has(web,"Puffin ready"),"Launcher starts real Firefox with the local test page")
    var appearance := preload("res://desktop/window_appearance.gd").settings()
    var browser = space.views[web]
    check(not appearance.show_title_bar and browser._header == 0. and not browser._caption.visible,
        "The default browser frame leaves the title bar hidden")
    check(appearance.corner_radius_px == 12. and browser._radius == appearance.corner_radius_px,
        "The default browser frame uses the configured twelve-pixel radius")
    check(finder.usage.scores().get("app:firefox",0.)>0.,"Opening a live hosted app teaches the Launcher")
    await hit(desk.point_for(web,Vector2(desk.screens[web].pixels)*.5))
    await keyboard(KEY_B)
    check(await title_has(web,"Puffin input b",3.),"Keyboard goes to browser text field")
    await chord(KEY_K)
    check(palette.visible and feeds.active<0,"Super+K pauses app input while looking up bindings")
    if not palette.visible: return
    await shot("shortcuts")
    await keyboard(KEY_PAGEDOWN)
    check((palette._selected==7 and palette._offset>0) if legacy else palette.editor._selected==8,"Page down scrolls shortcut results")
    await hit(palette._panel.get_global_rect().get_center(),MOUSE_BUTTON_WHEEL_DOWN)
    check(palette._selected==8 if legacy else palette.editor._selected==16,"Mouse wheel scrolls the shortcut guide")
    await type_query("split")
    check((palette._entries.size()>0 and "Super + J"==palette._entries[0].tag) if legacy else "split" in palette.editor._matches,"Search finds the split shortcut")
    await keyboard(KEY_ESCAPE)
    check(not palette.visible and feeds.active==web,"Escape returns the keyboard to the original client")
    if legacy:
        await chord(KEY_SLASH,ALIAS)
        check(palette.visible,"Ctrl+Alt+/ works when the host reserves Super")
    else:
        await chord(KEY_K)
        check(palette.visible and palette.editor != null,"Win + K reopens the binding editor")
    if palette.visible: await keyboard(KEY_ESCAPE)
    await keyboard(KEY_C)
    check(await title_has(web,"Puffin input bc",3.),"No launcher text or stray modifiers reach Firefox")
    await _app_shortcuts(web)
    var center: Vector2 = desk.point_for(web,Vector2(desk.screens[web].pixels)*.5)
    var before_selection: String = feeds.info(web).title
    await _button(center,MOUSE_BUTTON_LEFT,true)
    check(desk._held!=0,"Firefox holds the pointer during a text selection")
    await chord(KEY_C)
    await _button(center,MOUSE_BUTTON_LEFT,false)
    await pause(.2)
    check(desk._held==0 and feeds.info(web).title==before_selection,"A desktop chord during selection never types a stray C")
    await chord(KEY_A)
    await chord(KEY_C)
    await keyboard(KEY_H)
    check(await title_has(web,"Puffin input h",3.),"Super+A selects browser contents without typing a letter")
    await chord(KEY_A)
    await chord(KEY_V)
    check(await title_has(web,"Puffin input bc",3.),"Super+C and Super+V use the app’s private clipboard")
    if not legacy and "--screenshot-paste" in OS.get_cmdline_user_args():
        await _paste_screenshot(web, center)
    check(not space.dock.bar.find_child("NewWindow",true,false),"Opening the first app hides the dock Launcher button")
    await chord(KEY_SPACE)
    if not await _check_launcher_over(web,launcher_field,"Keyboard Launcher"): return
    await type_query("mousepad")
    var found_editor: bool = not finder.results.is_empty() and finder.results[0].get("kind")=="editor"
    check(found_editor,"Searching over the browser finds another app")
    if not found_editor: return
    await click(finder.buttons[0])
    check(game.mode.is_empty(),"Clicking a Launcher result opens another app")
    var edit := await ready_slot("editor",owner)
    if edit < 0: return
    var a = space.views[web]
    var b = space.views[edit]
    var original: Rect2 = a.bounds
    check(original.end.x<b.bounds.position.x and original.size.y==b.bounds.size.y,"New editor splits Firefox along the long axis")
    await chord(KEY_LEFT,prefix)
    check(feeds.active==web,"Move the Wayland keyboard focus left")
    await chord(KEY_Q,SUPER|SHIFT)
    var calc := await ready_slot("calculator",owner)
    if calc < 0: return
    var c = space.views[calc]
    check(a.bounds.end.y<c.bounds.position.y and a.bounds.position.x==c.bounds.position.x and b.bounds.size.y==original.size.y,"Third app splits only the previously focused pane")
    check(space.tiles._bars.size()==2 and root.get_visible_rect().encloses(space.dock.bar.get_global_rect()),"Both nested dividers and all dock controls fit")
    await shot("dwindle")
    space.set_dock_items(["workspace","app:calculator","splitter","hide:editor","windows","island"])
    check(space.dock.items==["workspace","applications","splitter","island"]
        and space.dock._tasks.keys()==[web,edit,calc],"A legacy layout places all app windows together at the first app entry")
    var focused: Array[int] = []
    for key in [KEY_RIGHT,KEY_RIGHT,KEY_RIGHT,KEY_LEFT,KEY_LEFT,KEY_LEFT]:
        await chord(key,prefix)
        focused.append(feeds.active)
    check(focused==[web,edit,calc,edit,web,calc],"Left and right wrap through every window in the displayed dock order")
    await chord(KEY_F8,CTRL)
    check(feeds.active==web,"Ctrl+F8 follows the same dock order")
    await chord(KEY_F8,CTRL|SHIFT)
    check(feeds.active==calc,"The reverse window shortcut follows the dock backwards")
    space.set_dock_items(null)
    var first: Rect2 = a.bounds
    var second: Rect2 = c.bounds
    await chord(KEY_UP,prefix|SHIFT)
    check(c.bounds==first and a.bounds==second and feeds.active==calc,"Shift+arrow swaps panes and keeps keyboard focus")
    await chord(KEY_DOWN)
    check(feeds.active==web,"Super+Down selects the lower pane")
    await chord(KEY_J)
    check(a.bounds.position.x>c.bounds.position.x and a.bounds.size.y==b.bounds.size.y,"Super+J flips the closest split")
    await chord(KEY_J)
    var h: float = a.bounds.size.y
    await chord(KEY_EQUAL,SUPER|SHIFT)
    check(a.bounds.size.y>h and c.bounds.size.y<second.size.y,"Shift+Equal grows the focused row")
    var w: float = a.bounds.size.x
    await chord(KEY_HOME,SUPER|ALT)
    await chord(KEY_EQUAL)
    check(a.bounds.size.x==w+100,"Equal grows the focused column by 100 pixels")
    await chord(KEY_HOME)
    check(a.bounds.size.x==w,"Home restores the stored width")
    var split: Vector2 = Vector2(a.bounds.get_center().x,(c.bounds.end.y+a.bounds.position.y)*.5)/a.density
    h = a.bounds.size.y
    await drag(split,split + Vector2(0,36))
    await pause(.45)
    check(a.bounds.size.y<h and b.bounds.size.y==original.size.y,"A nested divider resizes only its two children")
    var from: Vector2 = a.bounds.get_center()/a.density
    await modified_drag(from,b.bounds.get_center()/b.density)
    check(a.bounds.size.y==original.size.y and b.bounds.size.y<original.size.y and feeds.active==web,"Super+left drag swaps the leaf under the pointer")
    from = (a.bounds.position+Vector2(65,81))/a.density
    w = a.bounds.size.x
    await modified_drag(from,from-Vector2(35,0),MOUSE_BUTTON_RIGHT)
    check(a.bounds.size.x>w and not space._split,"Super+right drag adjusts the divider and releases the pointer")
    await _floating_and_pages(web,edit,calc,launcher_field)
    await _work(web,edit,calc)
    await _visor_and_focus(web)
    await _palette_actions(web,owner)


func _click_before_draw(center: Vector2) -> void:
    _event(KEY_S, true, SUPER | SHIFT)
    for down in [true, false]:
        var click := InputEventMouseButton.new()
        click.button_index = MOUSE_BUTTON_LEFT
        click.position = center
        click.global_position = center
        click.pressed = down
        root.push_input(click, true)
    _event(KEY_S, false, 0)


func _paste_screenshot(web: int, center: Vector2) -> void:
    var picker = game.screenshots()
    var destination: String = output.path_join("captures")
    if picker.folder() != destination:
        check(false, "Screenshot paste requires an isolated output folder")
        return
    # Cancel before the first draw. A pending capture must not restore the shade.
    _click_before_draw(center)
    _event(KEY_ESCAPE, true, 0)
    _event(KEY_ESCAPE, false, 0)
    await RenderingServer.frame_post_draw
    await process_frame
    check(not picker.busy() and not picker._shade.visible and not picker._freeze.visible and not picker._preview.visible,
        "Cancelling a pending screenshot keeps the app visible")
    await chord(KEY_S, SUPER | SHIFT)
    check(picker.busy() and picker._shade.visible, "The native screenshot shortcut freezes the current viewport")
    for code in [KEY_S, KEY_SHIFT, KEY_META]:
        check(not space.keys._commands.claimed(code), "The screenshot picker releases %s" % OS.get_keycode_string(code))
    if not picker.busy() or not picker._shade.visible: return
    var extent := Vector2(224, 112)
    var pixels := Vector2i((extent * Vector2(picker._frozen.get_size()) / picker._shade.size).round())
    await drag(center - extent * .5, center + extent * .5)
    await _drop_png(web, center, pixels, destination)
    _click_before_draw(center)
    await RenderingServer.frame_post_draw
    await process_frame
    await _drop_png(web, center, Vector2i(root.get_texture().get_size()), destination)


func _drop_png(web: int, center: Vector2, pixels: Vector2i, destination: String) -> void:
    var picker = game.screenshots()
    var deadline := Time.get_ticks_msec() + 3000
    while picker._motion and picker._motion.is_running() and Time.get_ticks_msec() < deadline:
        await process_frame
    check(picker._preview.visible and picker._path.get_base_dir() == destination,
        "A %s screenshot creates a draggable preview in the test profile" % pixels)
    if not picker._preview.visible: return
    await drag(picker._preview.get_global_rect().get_center(), center)
    check(await title_has(web, "Puffin PNG %dx%d" % [pixels.x, pixels.y], 5.),
        "Firefox decodes the PNG at the captured size of %s" % pixels)
    check(not picker.busy() and not picker._preview.visible and picker._frozen == null and feeds.active == web,
        "Dropping a screenshot clears the preview and keeps the target focused")


func _app_shortcuts(web: int) -> void:
    await keyboard(KEY_F8)
    check(await title_has(web,"Puffin preview open",3.) and feeds.active==web,"F8 opens the app's image preview with focus")
    var old_fullscreen: bool = game.windows.is_fullscreen()
    var old_stats: bool = feeds.stats.enabled
    await keyboard(KEY_F9)
    check(await title_has(web,"Puffin app F9",3.) and feeds.stats.enabled==old_stats,"The app gets F9 without toggling game statistics")
    await keyboard(KEY_F11)
    check(await title_has(web,"Puffin app F11",3.) and game.windows.is_fullscreen()==old_fullscreen,"The app gets F11 without toggling game fullscreen")
    await keyboard(KEY_ESCAPE)
    check(await title_has(web,"Puffin preview closed",3.) and feeds.active==web and space.showing,"Escape closes the app's image preview and keeps its keyboard focus")
    await keyboard(KEY_ESCAPE)
    check(await title_has(web,"Puffin escaped",3.) and feeds.active==web,"Escape stays with the app when it has no open preview")
    await chord(KEY_F9,prefix)
    check(feeds.stats.enabled!=old_stats,"The desktop F9 chord toggles game statistics")
    await chord(KEY_F9,prefix)
    await chord(KEY_F8,prefix)
    check(desk.mode==desk.Mode.PICK,"The desktop F8 chord opens the game picker from an app")
    await keyboard(KEY_ESCAPE)
    desk.focus_screen(web)
    await pause(.25)
    check(feeds.active==web,"The browser can resume after the game picker closes")


func _travel_over_browser(web: int, close_with_escape: bool) -> bool:
    var badge := space.dock.bar.find_child("ReturnIsland",true,false) as Button
    if not badge:
        check(false,"The dock shows a location badge over the live app")
        return false
    if close_with_escape:
        badge.grab_focus()
        await chord(KEY_F10,SHIFT)
    else:
        await hit(badge.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
    check(feeds.active==web and space.showing and not game.mode and space.dock.menu_has_focus(),
        "The quick switcher opens over the focused browser")
    var token: String = feeds.info(web).token
    if not await tap_named(space.dock,"DockAllLocations"): return false
    var search := game.ui.overlay.find_child("TravelSearch",true,false) as LineEdit
    var searching: bool = game.mode=="islands" and search and search.has_focus()
    check(searching and space.showing and space.views[web].visible and feeds.info(web).get("state")=="live"
        and feeds.info(web).get("token")==token and feeds.active<0 and not desk.app_has_keyboard(),
        "Travel search takes keyboard focus while the same live browser stays visible")
    if not searching: return false
    await type_query("office")
    check(search.text=="office" and feeds.active<0,"Typing in Travel stays out of the browser")
    if close_with_escape:
        await keyboard(KEY_ESCAPE)
    elif not await tap_named(game.ui.overlay,"WindowClose"):
        return false
    var deadline := Time.get_ticks_msec()+3000
    while not desk.app_has_keyboard() and Time.get_ticks_msec()<deadline: await process_frame
    var restored: bool = not game.mode and space.showing and space.zoomed==web and feeds.active==web \
        and desk.app_has_keyboard() and feeds.info(web).get("token")==token
    check(restored,"Closing Travel returns keyboard focus to the same maximized browser")
    return restored


# A keyboard action updates its target immediately. Background tiles and the
# island remain visible until the client actually covers them on screen.
func _await_presentation(slot: int) -> void:
    var deadline := Time.get_ticks_msec() + 4000
    while Time.get_ticks_msec() < deadline:
        var view = space.views.get(slot)
        if view and view.visible and view.presented_frame() == view.bounds:
            return
        await process_frame
    check(false, "The requested window reached its target before the visibility checks")


func _floating_and_pages(web: int, edit: int, calc: int, launcher_field: Color) -> void:
    var a = space.views[web]
    var b = space.views[edit]
    var c = space.views[calc]
    desk.focus_screen(web)
    await chord(KEY_T)
    await pause(.35)
    check(not space.tiles.is_tile(web) and space.tiles.is_tile(edit) and c.visible,"Super+T floats just one pane")
    var origin: Vector2 = a.bounds.position
    var side := KEY_LEFT if origin.x>90. else KEY_RIGHT
    await chord(side,SUPER|SHIFT)
    await pause(.25)
    check(a.bounds.position.x!=origin.x and space.room().encloses(a.bounds),"Shift+arrow nudges a floating window within the usable area")
    await chord(KEY_T)
    check(space.tiles.is_tile(web) and not a.bounds.intersects(b.bounds),"Toggling back returns to the original split")
    await chord(KEY_F)
    await _await_presentation(web)
    check(space.fullscreen_id==web and a.bounds==Rect2(Vector2.ZERO,Vector2(root.size)) and not b.visible and not space.dock.visible,"Super+F gives the app the entire viewport")
    check(root.disable_3d and not game.work_focus.active and game.stage.can_process(),"Fullscreen app skips hidden 3D without pausing island life")
    space.set_focus(true)
    await chord(KEY_SPACE,prefix)
    await pause(.25)
    if not await _check_launcher_over(web,launcher_field,"Keyboard Launcher in fullscreen Focus"): return
    await keyboard(KEY_ESCAPE)
    await pause(.3)
    check(game.mode.is_empty() and space.fullscreen_id==web and feeds.active==web,
        "Dismissing the Launcher returns input to the fullscreen browser")
    await keyboard(KEY_ESCAPE)
    check(space.fullscreen_id==web and feeds.active==web,"Escape stays with the focused app even in desktop fullscreen")
    await chord(KEY_ESCAPE,prefix|SHIFT)
    check(root.disable_3d and game.work_focus.active, "Leaving fullscreen during Focus keeps 3D suspended")
    space.set_focus(false)
    check(not root.disable_3d,"Leaving Focus restores the world behind the tiles")
    check(space.fullscreen_id<0 and b.visible and space.dock.visible and feeds.active==web,"The desktop return chord leaves fullscreen before leaving the workspace")
    await chord(KEY_F,SUPER|ALT)
    await _await_presentation(web)
    check(a.bounds==space.room() and not b.visible and space.dock.visible,"Super+Alt+F maximizes with the dock")
    if game.locations.options().size() > 1:
        if not await _travel_over_browser(web,true): return
        if not await _travel_over_browser(web,false): return
    if not await tap_named(space.dock,"ReturnIsland"): return
    check(not space.showing and not space.dock.active_workspace_button().accessibility_name.contains(", active"),
        "Returning to the island clears the workspace highlight")
    if not await tap_named(space.dock,"Workspace1"): return
    check(space.showing and not space.dock.menu and space.zoomed==web and a.bounds==space.room() and not b.visible,
        "Clicking the last workspace reopens its maximized window")
    await chord(KEY_F,SUPER|ALT)
    await chord(KEY_M)
    check(space.hidden(web) and not a.visible and space.dock._tasks[web].is_visible_in_tree(),"Super+M leaves a visible restore target")
    await click(space.dock._tasks[web])
    await pause(.4)
    check(feeds.active==web and a.visible and not space.hidden(web),"A single dock click restores the minimized application")
    var token: String = feeds.info(web).token
    space.pages.rename(1,"Main desk")
    await chord(KEY_2,SUPER|SHIFT)
    check(space.pages.current()==2 and space.pages.number(web)==2 and a.visible and not b.visible and not c.visible,"Move and follow changes only one window’s workspace")
    check(space.pages.members()==[web] and feeds.active==web and feeds.info(web).token==token,"The live session survives a workspace move")
    var dock = space.dock
    if not await tap_named(dock,"Workspace2") or not await tap_named(dock,"NameWorkspace"): return
    var field := dock.menu.find_child("WorkspaceName",true,false) as LineEdit
    check(field.has_focus() and root.get_visible_rect().encloses(dock.menu.get_global_rect()),
        "The workspace name editor fits and focuses its field")
    field.text = "  Browser desk  "
    await keyboard(KEY_ENTER)
    await process_frame
    check(not dock.menu and db.prefs("settings").desktop_workspaces[space.computer][1] == "Browser desk",
        "Renaming saves the name separately from the workspace lifetime")
    check(dock._tasks.keys()==[web] and dock.active_workspace_button().text=="Browser desk" and
        dock.bar.find_child("Workspace1",true,false).text=="Main desk",
        "The dock shows this workspace's apps and keeps both saved workspace names visible")
    space.set_dock_app_titles("hide")
    check(not dock._tasks[web].has_meta("window_label"),"Always hide keeps the app icon without a title")
    space.set_dock_app_titles("show")
    check(dock._tasks[web].has_meta("window_label"),"Always show restores the app title")
    await chord(KEY_5,SUPER|SHIFT)
    check(space.pages.current()==5 and space.pages.number(web)==5 and feeds.active==web and feeds.info(web).token==token and
        space.pages.visible(space.ids(space.computer))==[1,5] and dock.active_workspace_button().text=="5" and
        not space.dock.bar.find_child("Workspace2",true,false),
        "Moving the live browser creates only workspace 5 and removes the empty source from the dock")
    await chord(KEY_2,SUPER|SHIFT)
    await chord(KEY_1)
    check(b.visible and c.visible and not a.visible,"Workspace 1 retains both remaining windows")
    check(dock.active_workspace_button().text=="Main desk" and not dock._tasks.has(web) and dock._tasks.size()==2,
        "Switching back updates the name and replaces the dock apps")
    check(dock.bar.find_child("Workspace2",true,false).text=="Browser desk",
        "Switching away keeps Browser desk visible by name")
    await chord(KEY_TAB,SUPER|CTRL)
    check(space.pages.current()==2 and feeds.active==web and dock.active_workspace_button().text=="Browser desk",
        "Returning to the former workspace restores its saved name")
    await chord(KEY_1,SUPER|ALT|SHIFT)
    check(space.pages.current()==2 and space.pages.number(web)==1 and space.showing and not game.mode,
        "Sending the last window keeps the active workspace empty and leaves the Launcher closed")
    check(not dock.bar.find_child("Workspace2",true,false) and dock.bar.find_child("Workspace1",true,false),
        "Sending the last window removes the empty workspace button immediately")
    await chord(KEY_1,prefix)
    check(a.visible and b.visible and c.visible and not game.mode and not space.dock.bar.find_child("Workspace2",true,false),
        "Workspace 1 restores the live windows and the vacated workspace disappears")
    await chord(KEY_0)
    check(space.pages.current()==10 and space.showing and not game.mode and not dock.active_workspace_button(),
        "Zero opens an empty workspace ten without adding a workspace button")
    await chord(KEY_ENTER)
    var term := await ready_slot("terminal",space.computer)
    check(term>=0 and space.pages.current()==10 and game.mode!="quick_find" and not a.visible and dock.active_workspace_button(),
        "Direct launch adds the workspace button when its first app opens")
    if term>=0:
        space.set_focus(true)
        await chord(KEY_W)
        var closed_by := Time.get_ticks_msec()+5000
        while (space.showing or space.pages.members()) and Time.get_ticks_msec()<closed_by: await pause(.1)
        check(space.pages.current()==10 and space.pages.members().is_empty() and not space.showing and not game.mode and
            not dock.active_workspace_button() and game.ui.play.visible and not game.work_focus.active,
            "Closing the last app resumes the island even while another workspace has windows")
    await chord(KEY_1)
    desk.focus_screen(web)
    await chord(KEY_L)
    check(space.layout_name=="floating","Cycle to floating windows")
    await chord(KEY_L,SUPER|ALT)
    check(space.layout_name=="dwindle","Reverse cycle to Dwindle")
    await _cycle_wheel(MOUSE_BUTTON_WHEEL_DOWN)
    var visible_pages: Array[int] = space.pages.visible(space.ids(space.computer))
    check(space.pages.current()==1 and not game.mode and visible_pages==[1] and not space.dock.bar.find_child("Workspace10",true,false),
        "Super+wheel skips inactive empty workspaces (%s)" % [visible_pages])
    await chord(KEY_7)
    await _cycle_wheel(MOUSE_BUTTON_WHEEL_UP)
    check(space.pages.current()==1 and not game.mode and feeds.active==web,"Super+wheel returns from an empty active workspace")
    await chord(KEY_L)
    await chord(KEY_T)
    check(space.tiles.is_tile(web) and not space.tiles.is_tile(edit) and not space.tiles.is_tile(calc),"Super+T tiles only the selected window on a floating desk")
    space.set_layout("dwindle")
    check(space.tiles.is_tile(edit) and space.tiles.is_tile(calc),"Choosing Dwindle in the dock tidies up the page")
    await chord(KEY_T)
    await chord(KEY_4,SUPER|SHIFT)
    check(space.pages.current()==4 and not space.tiles.is_tile(web),"Floating follows a window to its new workspace")
    await chord(KEY_1)
    space.set_layout("dwindle")
    await chord(KEY_4)
    check(not space.tiles.is_tile(web) and feeds.active==web,"Tidying another workspace preserves this window's layout")
    await chord(KEY_1,SUPER|SHIFT)
    await chord(KEY_T)
    await pause(.5)
    check(space.tiles.is_tile(web) and a.visible and b.visible and c.visible,"The three apps can be tiled together again")


func _usage() -> Array:
    # /proc includes every thread in this game process, excluding the clients.
    var stats: Array = []
    var probe := "import os,sys; p='/proc/'+sys.argv[1]; t=open(p+'/stat').read().rsplit(') ',1)[1].split(); print((int(t[11])+int(t[12]))/os.sysconf('SC_CLK_TCK'),int(open(p+'/statm').read().split()[1])*os.sysconf('SC_PAGE_SIZE'))"
    if OS.execute("/usr/bin/python3",["-I","-c",probe,str(OS.get_process_id())],stats)!=0: return [0.,0.]
    var values := str(stats[0]).strip_edges().split(" ")
    return [values[0].to_float(),values[1].to_float()]


func _draw_finished() -> void:
    var ms := RenderingServer.viewport_get_measured_render_time_gpu(_viewport)
    if is_finite(ms) and ms>0.: _draw_gpu.append(ms)


func _sample(label: String, web: int, seconds := 4.) -> Dictionary:
    await pause(.6)
    _draw_gpu.clear()
    var start := _usage()
    RenderingServer.frame_post_draw.connect(_draw_finished)
    var frame := Engine.get_frames_drawn()
    var serial := int(feeds.info(web).frames)
    var clock: float = game.stage.clock
    var time := Time.get_ticks_usec()
    var steps := 0
    while Time.get_ticks_usec()-time < 1000000.*seconds:
        await process_frame
        steps += 1
    var elapsed := .000001*float(Time.get_ticks_usec()-time)
    RenderingServer.frame_post_draw.disconnect(_draw_finished)
    var end := _usage()
    var data := {
        "condition":label,"duration":elapsed,"updates":steps/elapsed,
        "draws":(Engine.get_frames_drawn()-frame)/elapsed,
        "app_frames":(int(feeds.info(web).frames)-serial)/elapsed,
        "game_cpu_cores":(end[0]-start[0])/elapsed,"rss_mib":end[1]/1048576.,
        "render_mib":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)/1048576.,
        "gpu_draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
        "world_seconds":game.stage.clock-clock}
    if not _draw_gpu.is_empty():
        _draw_gpu.sort()
        data.gpu_ms_median = _draw_gpu[ceili(_draw_gpu.size()*.50)-1]
        data.gpu_ms_p95 = _draw_gpu[ceili(_draw_gpu.size()*.95)-1]
    print("FOCUS_SAMPLE ",JSON.stringify(data))
    return data


func _island_coverage(web: int) -> void:
    desk.leave()
    var frame: Texture2D = feeds.texture(web)
    var serial := int(feeds.info(web).frames)
    await pause(.5)
    check(web in space.covered_slots() and frame and feeds.texture(web) == frame
        and int(feeds.info(web).frames) == serial and not space.hidden(web),
        "An invisible scrolling browser keeps its last texture without uploads or suspension")
    for page: String in ["settings", "quick_find", "bag", "build"]:
        game.open(page)
        await pause(.35)
        check(game.mode == page and web in space.covered_slots() and not space.hidden(web)
            and feeds.texture(web) == frame and int(feeds.info(web).frames) == serial,
            "The scrolling browser stays covered without suspension in " + page)
    game.open("stock_settings", {"sections":["desktop.windows", "desktop.layout"]})
    await pause(.4)
    var preview = game.ui.overlay.find_child("WindowPreview", true, false)
    check(preview and web in preview._feed._ids and int(feeds.info(web).frames) > serial,
        "Window appearance previews the live browser with the desktop closed")
    game.close_all()
    if is_instance_valid(game.ui._leaving):
        check(web not in space.covered_slots(), "The window preview stays live during its exit animation")
    await pause(.3)
    check(web in space.covered_slots(), "The browser is covered again after the preview closes")
    serial = int(feeds.info(web).frames)
    desk.focus_screen(web)
    check(web not in space.covered_slots() and feeds.active == web,
        "Reopening the browser restores full polling and keyboard focus immediately")
    var deadline := Time.get_ticks_msec() + 1500
    while int(feeds.info(web).frames) == serial and Time.get_ticks_msec() < deadline:
        await process_frame
    check(int(feeds.info(web).frames) > serial, "Scrolling resumes on the same browser")


func _work(web: int, edit: int, calc: int) -> void:
    desk.focus_screen(web)
    var original_scale: float = root.scaling_3d_scale
    var muted := AudioServer.is_bus_mute(0)
    var eco := OS.low_processor_usage_mode
    print("FOCUS_DISPLAY ",root.size," ",DisplayServer.screen_get_refresh_rate()," ",RenderingServer.get_video_adapter_name(),
        " quality=",game.stage.light.quality," vsync=",DisplayServer.window_get_vsync_mode())
    var live := await _sample("island",web)
    await chord(KEY_P,prefix)
    check(game.work_focus.active and space._backdrop.visible and root.disable_3d and AudioServer.is_bus_mute(0),"Focus mutes the game and disables its 3D viewport")
    check(not PhysicsServer3D.space_is_active(root.find_world_3d().space) and not game.stage.can_process(),"Island physics and process callbacks stop")
    var quiet := await _sample("focus",web)
    check(quiet.world_seconds==0 and live.world_seconds>1.,"The world clock freezes while applications remain active")
    check(root.scaling_3d_scale<original_scale and space.views[edit].visible and space.views[calc].visible,"Only the 3D buffers shrink, other desktop windows remain visible")
    await hit(desk.point_for(web,Vector2(desk.screens[web].pixels)*.5))
    # The viewport click may land between the two centered letters.
    await keyboard(KEY_END)
    await keyboard(KEY_D)
    check(await title_has(web,"Puffin input bcd",2.),"The same Firefox text field accepts typing with the island paused")
    await keyboard(KEY_ENTER)
    if await title_has(web,"Puffin second",4.):
        await keyboard(KEY_S)
        check(await title_has(web,"Puffin moving",3.),"The focused browser navigates and animates")
        var moving := await _sample("focus_scroll",web)
        check(moving.app_frames>5 and moving.draws>5 and moving.world_seconds==0,"Changing browser frames render while the world is still")
        await chord(KEY_2,SUPER|SHIFT)
        var covered: Array[int] = space.covered_slots()
        check(game.work_focus.active and edit in covered and web not in covered,"Only the visible workspace receives full-rate updates")
        await chord(KEY_1,SUPER|SHIFT)
        await chord(KEY_P)
        var normal := await _sample("island_scroll",web)
        check(normal.app_frames>5 and normal.world_seconds>1.,"The world and browser both resume without reopening sessions")
        await _island_coverage(web)
        await keyboard(KEY_S)
        check(await title_has(web,"Puffin stopped",3.),"Keyboard input survives switching and unfreezing")
    else:
        check(false,"Navigate to second page in Focus mode")
        space.set_focus(false)
    check(not game.work_focus.active and not root.disable_3d and is_equal_approx(root.scaling_3d_scale,original_scale) and AudioServer.is_bus_mute(0)==muted and OS.low_processor_usage_mode==eco,"Previous rendering and audio state restored")
    await chord(KEY_P)
    await chord(KEY_L)
    await pause(.45)
    space.dock.bar.queue_redraw()
    await shot("focus")
    await chord(KEY_ESCAPE,prefix|SHIFT)
    check(not game.work_focus.active and not space.showing and not space._backdrop.visible,"The desktop return chord restores the running island")
    space.set_layout("dwindle")


func _visor_and_focus(web: int) -> void:
    if not desk.wearing_visor(): await keyboard(KEY_V)
    desk.focus_screen(web,false)
    await pause(.25)
    var screen = desk.screens[web]
    var cam := root.get_camera_3d()
    var before := cam.unproject_position(screen.global_position)
    var side := KEY_LEFT if before.x>root.get_visible_rect().get_center().x else KEY_RIGHT
    await chord(side,SUPER|SHIFT)
    var after := cam.unproject_position(screen.global_position)
    check(screen.visible and not space.showing and absf(before.x-after.x)>30.,"Shift+arrow nudges the focused 3D screen in camera space")
    await chord(KEY_F)
    await _await_presentation(web)
    check(space.fullscreen_id==web and space.showing and root.disable_3d and not screen.visible,"Super+F brings the visor app into flat fullscreen")
    await chord(KEY_ESCAPE,prefix|SHIFT)
    await chord(KEY_ESCAPE,prefix|SHIFT)
    if desk.wearing_visor(): await keyboard(KEY_V)
    desk.focus_screen(web)
    await chord(KEY_P)
    await chord(KEY_7,SUPER|SHIFT)
    await chord(KEY_M)
    check(space.hidden(web) and game.work_focus.active and game.mode=="quick_find" and root.disable_3d,"Minimizing the final window keeps the quiet desktop and launcher")
    await type_query("firefox")
    await keyboard(KEY_TAB)
    await keyboard(KEY_ENTER)
    await pause(.35)
    check(game.work_focus.active and feeds.active==web and not space.hidden(web),"Launcher restores a minimized app without resuming the island")
    await chord(KEY_1,SUPER|SHIFT)
    await chord(KEY_ESCAPE,prefix|SHIFT)
    check(not game.work_focus.active and not space.showing,"The desktop return chord explicitly exits Focus")


func _palette_actions(web: int, owner: String) -> void:
    await chord(KEY_SPACE,prefix)
    await type_query("firefox")
    var finder = game.modules.quick_find
    await keyboard(KEY_TAB)
    check(game.mode=="quick_find" and finder.filter=="Windows" and finder.results and finder.results[0].has("token"),"The Windows filter finds the running app")
    await keyboard(KEY_ENTER)
    check(feeds.active==web and space.ids(owner).size()==3,"Enter resumes the existing window without a duplicate")
    await chord(KEY_SPACE)
    await type_query("calculator")
    await keyboard(KEY_ENTER,false,true)
    var extra := await ready_slot("calculator",owner)
    if extra<0:return
    check(space.ids(owner).size()==4,"Shift+Enter opens a separate application instance")
    await chord(KEY_W)
    await pause(.9)
    check(extra not in space.ids(owner) and space.ids(owner).size()==3,"Super+W closes only the selected test window")
    await chord(KEY_SPACE,SUPER|ALT)
    check(game.mode=="app_library","Super+Alt+Space opens All apps")
    if game.mode: game.close_all()
    await chord(KEY_K,ALIAS)
    check(game.mode=="quick_find","Ctrl+Alt+K opens the same Launcher across computers")
    if game.mode: game.close_all()
    await chord(KEY_F,SUPER|SHIFT)
    var original := ""
    if Apps.available("nautilus"):
        var files := await ready_slot("nautilus",owner)
        if files<0:return
        original = feeds.info(files).token
        check(space.views[files].visible and space.ids(owner).size()==4 and not game._choosing_file(),
            "Super+Shift+F opens a real Files window in the current computer")
        await leave_hosted_app()
        await chord(KEY_SPACE)
        await type_query("finder")
        await keyboard(KEY_TAB)
        await keyboard(KEY_ENTER)
        check(feeds.active==files and feeds.info(files).get("token")==original and space.ids(owner).size()==4,
            "A Finder search in Windows restores the existing Files window")
        await leave_hosted_app()
    else:
        check(game.mode=="drawer" or space.ids(owner).size()>3,"Super+Shift+F keeps the file manager or drawer fallback")
        if game.mode: game.close_all()
    await chord(KEY_P)
    check(game.work_focus.active,"Focus is accessible without an app focused")
    if game.work_focus.active: space.set_focus(false)
    desk.focus_screen(web)
    await chord(KEY_P)
    await chord(KEY_F,prefix|SHIFT)
    if original:
        var second := await ready_slot("nautilus",owner)
        check(second>=0 and game.work_focus.active and feeds.info(second).get("token")!=original,
            "Open a second independent Files window in Focus")
    elif game.mode=="drawer":
        check(game.work_focus.active and game.args.return_window==feeds.info(web).token,"Files remembers the active app without waking the island")
        await keyboard(KEY_ESCAPE)
        await pause(.3)
        check(not game.mode and game.work_focus.active and feeds.active==web,"Esc from the project drawer restores keyboard input to the same app")
    else:
        check(game.work_focus.active and feeds.active!=web,"A Linux file manager starts on the quiet desktop")
    space.set_focus(false)
