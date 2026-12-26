extends "res://qa/managed_windows.gd"
## Disposable local pages. Send motion through the game, never the host mouse.
var pointer
const BORDER_COLOR := "#eb834b"
const RECOLORED_BORDER := "#37acd3"
const WINDOW_PATCH := """[desktop.windows]
show_title_bar = false
show_border = %s
border_width_px = 5.0
border_color = "$outline_test"
corner_radius_px = 16.0
show_shadow = %s
shadow_quality = "high"
shadow_size_px = 18.0
shadow_opacity = 0.6
[ui.colors]
outline_test = "%s"
"""

func point(view, fraction: float) -> Vector2:
    return view.point_for(Vector2(view.source.size) * Vector2(fraction,.60))

func hover(at: Vector2) -> void:
    await move_pointer(at)
    await pause(.17)

func verify_shape(view, fraction: float, expected: int, name_: String, allow_bitmap := false) -> void:
    await hover(point(view,fraction))
    var until := Time.get_ticks_msec() + 1300
    var shapes := [expected, 0] if allow_bitmap else [expected]
    while (pointer.slot != view.id or pointer.shape not in shapes) and Time.get_ticks_msec() < until:
        await process_frame
    check(pointer.slot == view.id and pointer.shape in shapes,
        "%s on %s (seat %d, shape %d)" % [name_,view.id,pointer.slot,pointer.shape])
    if pointer.shape == -1:
        check(Input.mouse_mode == Input.MOUSE_MODE_HIDDEN, "App hides the outer pointer")
    elif pointer.shape == 0:
        if pointer._hardware:
            check(pointer._image != null and DisplayServer.cursor_get_shape() == pointer.CUSTOM
                and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Outer Wayland cursor image")
        else:
            check(pointer.needs_canvas() and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN, "Only the fallback pointer is visible")
    else:
        check(DisplayServer.cursor_get_shape() == pointer.SHAPES[expected] and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE,
            "%s reaches the outer pointer (shape %d)" % [name_,DisplayServer.cursor_get_shape()])

func bitmap_hash() -> int:
    if pointer._image: return hash(pointer._image.get_data())
    if pointer.needs_canvas(): return hash(pointer._sprite.texture.get_image().get_data())
    return 0

func save_window_config(contents: String) -> bool:
    var path: String = output.path_join("game.local.toml")
    if OS.get_environment("PUFFIN_GAME_CONFIG") != path:
        check(false,"Window appearance uses a disposable config patch")
        return false
    var error: Error
    if contents.is_empty():
        error = DirAccess.remove_absolute(path)
    else:
        var file := FileAccess.open(path+".new",FileAccess.WRITE)
        if not file:
            check(false,"Write the window appearance patch")
            return false
        file.store_string(contents)
        file.close()
        error = DirAccess.rename_absolute(path+".new",path)
    if error != OK:
        check(false,"Save the window appearance patch")
        return false
    var expected := [path, contents if contents else null]
    var deadline := Time.get_ticks_msec()+5000
    while expected not in game.game_config._attempted and Time.get_ticks_msec() < deadline:
        await pause(.05)
    var applied: bool = expected in game.game_config._attempted
    check(applied,"Reload the window appearance patch while the client is open")
    return applied

func change_window_appearance(view) -> bool:
    game.open("window_settings")
    check(game.pages.has("stock_settings") and game.ui.overlay.find_child("OpenWindowAppearance",true,false) != null,
        "Window layout links to the shared stock appearance editor")
    if not await tap_named(game.ui,"DoneWindowSettings"): return false
    if not await save_window_config(WINDOW_PATCH % ["true","true",BORDER_COLOR]): return false
    check(view._header == 0 and not view._caption.visible and view._border == 5. and view._radius == 16.
        and view._corners.get_shader_parameter("border_color") == Color(BORDER_COLOR)
        and view._shadow.visible and view._shadow_size == 18. and view._shadow_style.get_shader_parameter("quality") == 2
        and is_equal_approx(view._appearance.shadow_opacity,.6),
        "The existing app window uses the file's title, border, corners and shadow")
    await check_frame_pixels(view,Color(BORDER_COLOR))
    if not await save_window_config(WINDOW_PATCH % ["true","true",RECOLORED_BORDER]): return false
    check(view._corners.get_shader_parameter("border_color") == Color(RECOLORED_BORDER),
        "Changing only the palette variable recolors the open window")
    await check_frame_pixels(view,Color(RECOLORED_BORDER))
    return true

func check_frame_pixels(view, border: Color) -> void:
    var backing := ColorRect.new()
    backing.color = Color.WHITE
    backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
    backing.position = Vector2.ONE * (view._grip - 24.)
    backing.size = view.bounds.size + Vector2.ONE * 48.
    backing.show_behind_parent = true
    view.add_child(backing)
    view.move_child(backing,0)
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    var frame: Rect2 = view.bounds
    var all_sides := true
    for direction in [Vector2.LEFT,Vector2.UP,Vector2.RIGHT,Vector2.DOWN]:
        var point_: Vector2i = Vector2i(frame.get_center() + direction * (frame.size * .5 - Vector2.ONE * 2.))
        var seen := image.get_pixelv(point_)
        var error := absf(seen.r-border.r) + absf(seen.g-border.g) + absf(seen.b-border.b)
        all_sides = all_sides and error < .08
    check(all_sides,"The selected color is painted on all four borders")
    var outside := Vector2i(frame.end.x + 3.,frame.get_center().y)
    var beyond := Vector2i(frame.end.x + 20.,frame.get_center().y)
    check(image.get_pixelv(outside).r + .1 < image.get_pixelv(beyond).r,
        "The shadow falls off outside the window")
    backing.queue_free()

func check_snap_restore(view) -> void:
    var room: Rect2 = space.room()
    var scale_factor: Vector2 = view.density
    var original_size: Vector2 = view.bounds.size
    var top := Vector2(room.get_center().x, room.position.y + 2.) / scale_factor
    var middle := room.get_center() / scale_factor
    await drag(point(view, .55), top, true)
    check(space.zoomed == view.id and view.bounds == room, "Dropping at the top maximizes a floating window")
    check(view.viewport_bounds().size * scale_factor != view.bounds.size,
        "The snapped frame animates toward its new size")
    await pause(.4)
    check(view.viewport_bounds().size * scale_factor == room.size, "The animation settles on the snap target")
    var tab_strip: Vector2 = view.point_for(Vector2(view.source.position) + Vector2(view.source.size.x * .7, 17.))
    await drag(tab_strip, middle)
    await pause(.4)
    check(space.zoomed < 0 and view.bounds.size == original_size,
        "Chrome's own tab strip pulls the maximized window back to its previous size")
    if space.zoomed == view.id: space.zoom(view.id)
    await pause(.4)
    var floating_frame: Rect2 = view.bounds
    await drag(point(view, .55), top, true)
    await pause(.4)
    await leave_hosted_app()
    await pause(.4)
    check(space.showing and space.zoomed < 0 and view.bounds == floating_frame,
        "The desktop Back shortcut restores the previous size and position")
    if not space.showing: desk.focus_screen(view.id)
    await pause(.4)
    var side := Vector2(room.position.x + 2., room.get_center().y) / scale_factor
    await drag(point(view, .55), side, true)
    await pause(.4)
    check(space._snaps.has(view.id), "A side drop snaps the floating window to a half")
    await drag(point(view, .7), middle, true)
    await pause(.4)
    check(not space._snaps.has(view.id) and view.bounds.size == original_size,
        "Super-drag pulls a side-snapped window back to its previous size")
    space.toggle_fullscreen(view.id)
    await pause(.4)
    await drag(point(view, .55), middle, true)
    await pause(.4)
    check(space.fullscreen_id < 0 and view.bounds.size == original_size,
        "Super-drag restores a borderless fullscreen floating window")
    if space.fullscreen_id == view.id: space.toggle_fullscreen(view.id)
    await pause(.4)
    await drag(point(view, .55), top, true)
    await pause(.4)
    var resize_at := point(view, .7)
    await drag(resize_at, resize_at - Vector2(76., 54.) / scale_factor, true, MOUSE_BUTTON_RIGHT)
    await pause(.4)
    check(space.zoomed < 0 and view.bounds.size.x < original_size.x and view.bounds.size.y < original_size.y,
        "Super and right-drag restores and resizes a maximized floating window")
    if space.zoomed == view.id: space.zoom(view.id)
    await pause(.4)
    if not await save_window_config((WINDOW_PATCH % ["true","true",RECOLORED_BORDER]) + "\n[ui.motion]\nduration_scale = 0.0\n"):
        return
    await drag(point(view, .55), top, true)
    check(space.zoomed == view.id and view.viewport_bounds().size * scale_factor == room.size,
        "Zero motion duration applies a snap immediately")
    space.zoom(view.id)
    await save_window_config(WINDOW_PATCH % ["true","true",RECOLORED_BORDER])

func check_titleless_editor(computer: String) -> void:
    var settings_dir := OS.get_environment("XDG_CONFIG_HOME")
    check(settings_dir.begins_with(output + "/"), "File association uses the disposable QA profile")
    if not settings_dir.begins_with(output + "/"): return
    DirAccess.make_dir_recursive_absolute(settings_dir)
    var associations := FileAccess.open(settings_dir.path_join("mimeapps.list"), FileAccess.WRITE)
    var path: String = output.path_join("Titleless document.txt")
    var document := FileAccess.open(path, FileAccess.WRITE)
    if not associations or not document:
        check(false, "Create the Mousepad document fixture")
        return
    associations.store_string("[Default Applications]\ntext/plain=org.xfce.mousepad.desktop;\n")
    associations.close()
    document.store_string("Window controls regression")
    document.close()
    await pause(.1)
    check(space.open_path(path, computer), "Open a real file with its default editor")
    var slot := await ready_slot("default_app", computer)
    if slot < 0: return
    var view = space.views[slot]
    await pause(.2)
    var info: Dictionary = feeds.info(slot)
    var dock_button: Button = space.dock._tasks.get(slot)
    var icons := dock_button.find_children("*", "TextureRect", true, false) if dock_button else []
    check(info.get("app_kind") == "editor" and not icons.is_empty()
        and icons[0].texture == game.ui.badge("app_editor"), "A document opened in Mousepad uses its dock artwork")
    check(view._header == 0. and not view._close.visible, "The editor opens without a title bar")
    var rim: Vector2 = Vector2(view.bounds.end.x - 24., view.bounds.position.y + 2.) / view.density
    await hover(rim)
    check(view.edge_actions_visible() and view._minimize.visible and view._maximize.visible and view._close.visible,
        "Hovering the titleless window's corner reveals its controls")
    var source_pixel: Vector2 = Vector2(view.source.position) + Vector2(view.source.size) * .5
    await hover(view.point_for(source_pixel))
    check(not view.edge_actions_visible(), "The compact controls leave the document unobstructed")
    await hover(rim)
    if view._close.visible:
        await click(view._close)
    else:
        space.close_app(slot)
    var deadline := Time.get_ticks_msec() + 2500
    while feeds.info(slot).get("state") not in [null,"closed"] and Time.get_ticks_msec() < deadline:
        await process_frame
    check(feeds.info(slot).get("state") in [null,"closed"], "The titleless editor can close through its window controls")

func run_desks():
    pointer = feeds.cursor
    check(pointer.enabled, "Wayland cursor feedback installed")
    if not pointer.enabled: return
    print("CURSOR hardware=",pointer._hardware," size=",root.size)
    game.open("settings",{"category":"controls"})
    if not await tap_named(game.ui, "cursor1"): return
    check(db.prefs("settings").get("glove_cursor",false), "Selecting Glove saves the pointer preference")
    await shot("glove-settings")
    if not await tap_named(game.ui, "CloseOptions"): return
    game.open("computer",{"id":"shore"})
    await pause(.35)
    if not await tap_named(game.ui,"DeskBrowser"): return
    var web := await ready_slot("firefox",computer_profile("shore"))
    if web < 0: return
    check(await title_has(web,"Puffin ready"),"Firefox opens the local cursor page")
    var a = space.views[web]
    space.set_layout("floating")
    await pause(.6)
    check(a._header == 0 and not a._caption.visible and a._border == 4. and not a._shadow.visible,
        "The stock frame hides the title bar and uses a 4 px border with the shadow off")
    if not await save_window_config("[desktop.windows]\nshow_title_bar = true\n"): return
    check(a._header > 0 and a._caption.visible, "Enabling the title bar reveals the window caption")
    var origin: Vector2 = a.bounds.position
    var title := title_point(a)
    await hover(title)
    check(DisplayServer.cursor_get_shape() == DisplayServer.CURSOR_MOVE and not space._hovered_title.visible,
        "The restored title bar has a move cursor")
    # Enabling the title bar can leave less than one row below the window.
    var drag_delta := Vector2(48.,26.)
    if a.bounds.end.y + drag_delta.y > space.room().end.y: drag_delta.y *= -1.
    await drag(title,title + drag_delta / a.density)
    check(a.bounds.position == origin + drag_delta,"Dragging the title bar moves a floating app without Super")
    if not await save_window_config("[desktop.windows]\nshow_title_bar = true\ncorner_radius_px = 20.0\n"): return
    var close_rect: Rect2 = a._close.get_global_rect()
    var close_corner: Vector2 = Vector2(close_rect.end.x,close_rect.position.y) * a.density
    check(a.bounds.end.x - close_corner.x < a._radius and not a._cut_corner(close_corner,a._border),
        "Close sits near the edge while its hit target fits inside the rounded frame")
    await hover(close_rect.get_center())
    check(a._close.is_hovered(), "The close button still receives pointer hover")
    if not await change_window_appearance(a): return
    var bounds: Rect2 = a.bounds
    var content: Rect2 = a.display_rect
    check(a._header == 0 and content.position == bounds.position + Vector2.ONE * a._border and not space._hovered_title.visible,
        "Disabling the title bar leaves the border and restores the app's space")
    check(space.sessions.window_title({"kind":"t3","title":"T3 Code (Nightly)","computer":computer_profile("shore")}) == "T3 Code (Nightly)", "One T3 Code title")
    check(space.sessions.window_title({"kind":"t3","title":"T3 Code (Nightly)","computer":computer_profile("shore"),"instance":1}) == "T3 Code (Nightly)", "Duplicate T3 Code windows keep the channel without a counter")
    check(space.sessions.window_title({"kind":"firefox","title":"Report 2026 — Mozilla Firefox","instance":1}) == "Firefox  ·  Report 2026", "Actual numbers from window titles survive")
    # Firefox can use native shape requests or submit its own cursor images.
    await verify_shape(a,.25,9,"Firefox text",true)
    var caret := Vector2i(pointer.shape,bitmap_hash())
    await verify_shape(a,.46,4,"Firefox hand",true)
    var link := Vector2i(pointer.shape,bitmap_hash())
    check(caret != Vector2i.ZERO and link != Vector2i.ZERO and caret != link, "Link and text supply distinct cursors")
    await verify_shape(a,.58,-1,"Firefox hidden")
    var top_pixel := Vector2i(a.source.get_center().x, a.source.position.y + 1)
    var top: Vector2 = a.point_for(Vector2(top_pixel))
    await hover(top)
    check(space._hovered_title.visible and "Puffin" in space._hovered_title.text
        and pointer.slot == web, "The title appears at the top edge while the app keeps the pointer")
    check(a.bounds == bounds and a.display_rect == content, "Hovering leaves client geometry in place")
    await hit(top)
    check(desk._last_pixel == top_pixel and not a._drag, "A top-edge click goes to the app")
    await hover((a.bounds.position + Vector2(-3,a.bounds.size.y * .5)) / a.density)
    check(not space._hovered_title.visible and DisplayServer.cursor_get_shape() == DisplayServer.CURSOR_HSIZE,
        "Leaving the window hides its title and restores the resize cursor")
    await hover(top)
    await verify_shape(a,.94,0,"Custom SVG")
    check(not space._hovered_title.visible,"The title hides over app content")
    check(pointer.hotspot == Vector2i(3,5),"App supplies the exact hotspot")
    await hit(point(a,.94))
    await pause(.22)
    check(pointer.hotspot == Vector2i(8,9),"Hotspot changes without further mouse motion")
    await check_titleless_editor(computer_profile("shore"))
    desk.focus_screen(web)
    check(space.launch("chrome",computer_profile("shore")),"Launch Chrome beside Firefox")
    var chrome := await ready_slot("chrome",computer_profile("shore"))
    if chrome < 0: return
    check(await title_has(chrome,"Puffin ready"),"Chrome opens the local cursor page")
    var b = space.views[chrome]
    var chrome_origin: Vector2 = b.bounds.position
    var delta := Vector2(-44., -29.)
    var offset: Vector2 = delta / b.density
    var page := point(b, .25)
    await drag(page, page + offset)
    check(b.bounds.position == chrome_origin, "Dragging Chrome page content leaves the window in place")
    var tab_strip: Vector2 = b.point_for(Vector2(b.source.position) + Vector2(b.source.size.x * .7, 17.))
    await drag(tab_strip, tab_strip + offset)
    check(b._header == 0. and b.bounds.position == chrome_origin + delta,
        "Chrome moves from its empty tab strip with Landside's title bar hidden")
    check(not b._drag and desk._held == 0, "Releasing the pointer ends the client-requested move")
    await check_snap_restore(b)
    game.windows.fullscreen(true)
    await pause(.55)
    space.set_layout("tiled")
    await pause(.75)
    check(b._header == 0 and b.display_rect.size == b.content_area(b.bounds).size,
        "The app uses the available space inside the tile border")
    await shot("cursors")
    await verify_shape(b,.25,9,"Chrome I-beam")
    await verify_shape(b,.46,4,"Chrome hand")
    await verify_shape(a,.25,9,"Inactive Firefox",true)
    check(Vector2i(pointer.shape,bitmap_hash()) == caret, "Inactive Firefox restores the same caret")
    check(feeds.active == chrome and desk.selected == chrome,"Hover never takes keyboard focus")
    await verify_shape(b,.58,-1,"Chrome hidden")
    space.set_focus(true)
    check(Input.mouse_mode == Input.MOUSE_MODE_HIDDEN,"Focus keeps the current client hidden request")
    await verify_shape(b,.46,4,"Link after entering Focus with a hidden pointer")
    space.set_focus(false)
    check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Focus never restores a stale hidden cursor")
    await verify_shape(b,.70,26,"Chrome horizontal resize")
    await verify_shape(b,.82,8,"Chrome crosshair")
    await verify_shape(b,.94,0,"Chrome custom")
    await verify_shape(b,.46,4,"Return to named cursor")
    await hit(point(b,.46),MOUSE_BUTTON_WHEEL_UP)
    await pause(.15)
    check(pointer.slot == chrome and pointer.shape == 4,"Scroll keeps the pointer over the link")
    space.toggle_fullscreen(chrome)
    await pause(.75)
    await hover(b.point_for(Vector2(b.source.get_center().x, b.source.position.y + 1)))
    check(not space._hovered_title.visible and b._header == 0 and b._border == 0. and not b._shadow.visible,
        "Fullscreen fills the display without title, border or shadow")
    print("CURSOR direct=",feeds.direct.slot)
    var direct: bool = feeds.direct.slot == chrome
    await verify_shape(b,.94,0,"Fullscreen custom")
    if direct:
        check((feeds.direct.slot == chrome) == pointer._hardware, "Native cursor leaves direct delivery active and the sprite uses the viewport")
    await verify_shape(b,.25,9,"Fullscreen text")
    await verify_shape(b,.58,-1,"Fullscreen hidden")
    await leave_hosted_app()
    await pause(.25)
    check(pointer.slot == -1 and not pointer.needs_canvas() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Leaving fullscreen releases the hidden pointer")
    await pause(.4)
    if not await save_window_config(WINDOW_PATCH % ["false","false",RECOLORED_BORDER]): return
    check(b._border == 0. and not b._shadow.visible and b._radius == 16.,
        "Turning off the border and shadow keeps the independently chosen corners")
    await verify_shape(b,.58,-1,"Hidden in a tile")
    if not await save_window_config(""): return
    check(b._header == 0 and not b._caption.visible and b._border == 4. and not b._shadow.visible and b._radius == 12.,
        "Removing the patch restores the stock appearance while the window stays open")
    await leave_hosted_app()
    await pause(.2)
    check(pointer.slot == -1 and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not space.showing, "Leave restores the game pointer")
    game.open("settings",{"category":"controls"})
    if not await tap_named(game.ui, "cursor0"): return
    check(not db.prefs("settings").get("glove_cursor",true) and not pointer.needs_canvas(),
        "Switch back to the system pointer without an overlay")
