extends "res://qa/managed_windows.gd"
## Disposable local pages. Send motion through the game, never the host mouse.
var pointer

func point(view, fraction: float) -> Vector2:
    return view.point_for(Vector2(view.source.size) * Vector2(fraction,.60))

func hover(at: Vector2) -> void:
    var e := InputEventMouseMotion.new()
    e.position = at
    e.global_position = at
    root.push_input(e,true)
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

func run_desks():
    pointer = feeds.cursor
    check(pointer.enabled, "Wayland cursor feedback installed")
    if not pointer.enabled: return
    print("CURSOR hardware=",pointer._hardware," size=",root.size)
    game.open("settings")
    if not await tap_named(game.ui, "cursor1"): return
    check(db.prefs("settings").get("glove_cursor",false), "Selecting Glove saves the pointer preference")
    await shot("glove-settings")
    if not await tap_named(game.ui, "DoneSettings"): return
    game.open("computer",{"id":"shore"})
    await pause(.35)
    if not await tap_named(game.ui,"DeskBrowser"): return
    var web := await ready_slot("firefox","shore")
    if web < 0: return
    check(await title_has(web,"Puffin ready"),"Firefox opens the local cursor page")
    var a = space.views[web]
    space.set_layout("floating")
    await pause(.6)
    print("CURSOR header=",a._header," density=",a.density)
    check(a._header >= 28 and a._header <= 32 and a._close.size.y <= a._header, "Compact bar fits all controls")
    check(space.sessions.window_title({"kind":"t3","title":"T3 Code (Nightly)","computer":"shore"}) == "T3 Code (Nightly)", "One T3 Code title")
    check(space.sessions.window_title({"kind":"t3","title":"T3 Code (Nightly)","computer":"shore","instance":1}) == "T3 Code 2 (Nightly)", "Numbered T3 Code title keeps its instance")
    # Firefox can use native shape requests or submit its own cursor images.
    await verify_shape(a,.25,9,"Firefox text",true)
    var caret := Vector2i(pointer.shape,bitmap_hash())
    await verify_shape(a,.46,4,"Firefox hand",true)
    var link := Vector2i(pointer.shape,bitmap_hash())
    check(caret != Vector2i.ZERO and link != Vector2i.ZERO and caret != link, "Link and text supply distinct cursors")
    await verify_shape(a,.58,-1,"Firefox hidden")
    await hover((a.bounds.position + Vector2(100,a._header * .5)) / a.density)
    check(pointer.slot == -1 and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and DisplayServer.cursor_get_shape() == DisplayServer.CURSOR_MOVE, "Title restores move cursor")
    await hover((a.bounds.position + Vector2(-3,a.bounds.size.y * .5)) / a.density)
    check(DisplayServer.cursor_get_shape() == DisplayServer.CURSOR_HSIZE, "Resize cursor on the outside grip")
    await hover(a._close.get_global_rect().get_center())
    check(DisplayServer.cursor_get_shape() == DisplayServer.CURSOR_POINTING_HAND, "Title button hover")
    await verify_shape(a,.94,0,"Custom SVG")
    check(not a._close.is_hovered(),"Close hover clears on entry to the app")
    check(pointer.hotspot == Vector2i(3,5),"App supplies the exact hotspot")
    await hit(point(a,.94))
    await pause(.22)
    check(pointer.hotspot == Vector2i(8,9),"Hotspot changes without further mouse motion")
    check(space.launch("chrome","shore"),"Launch Chrome beside Firefox")
    var chrome := await ready_slot("chrome","shore")
    if chrome < 0: return
    check(await title_has(chrome,"Puffin ready"),"Chrome opens the local cursor page")
    game.windows.fullscreen(true)
    await pause(.55)
    space.set_layout("tiled")
    await pause(.75)
    var b = space.views[chrome]
    print("CURSOR full=",root.size," header=",b._header," density=",b.density)
    check(b._header <= 32 and b.display_rect.size.y == b.bounds.size.y - b._header, "All remaining tile height goes to the app")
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
    check(b._header == 0 and not b._close.visible,"Fullscreen has no bar")
    print("CURSOR direct=",feeds.direct.slot)
    var direct: bool = feeds.direct.slot == chrome
    await verify_shape(b,.94,0,"Fullscreen custom")
    if direct:
        check((feeds.direct.slot == chrome) == pointer._hardware, "Native cursor leaves direct delivery active and the sprite uses the viewport")
    await verify_shape(b,.25,9,"Fullscreen text")
    await verify_shape(b,.58,-1,"Fullscreen hidden")
    await keyboard(KEY_ESCAPE)
    await pause(.25)
    check(pointer.slot == -1 and not pointer.needs_canvas() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Leaving fullscreen releases the hidden pointer")
    await pause(.4)
    await verify_shape(b,.58,-1,"Hidden in a tile")
    await keyboard(KEY_ESCAPE)
    await pause(.2)
    check(pointer.slot == -1 and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not space.showing, "Leave restores the game pointer")
    game.open("settings")
    if not await tap_named(game.ui, "cursor0"): return
    check(not db.prefs("settings").get("glove_cursor",true) and not pointer.needs_canvas(),
        "Switch back to the system pointer without an overlay")
