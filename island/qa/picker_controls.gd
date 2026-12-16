extends RefCounted
## Real keyboard edges through the game's viewport. The private Wayland seat
## derives modifiers from those edges, independently of Godot's event flags.
const Picker = preload("res://desktop/file_picker.gd")


# A mapped GTK window can still be animating in a directory. In that
# interval it draws hover feedback but silently ignores selection clicks.
const LISTING_DELAY := 1.15


static func ready(test) -> bool:
    var picker = test.game.file_picker
    var until := Time.get_ticks_msec() + 21000
    while is_instance_valid(picker) and picker is Picker and picker.visible and Time.get_ticks_msec() < until:
        if picker.ready_for_input():
            await test.pause(LISTING_DELAY)
            if _active(test,picker):
                test.check(picker.surface.texture != null and picker.pixels == Vector2i(picker.surface.texture.get_size()),
                    "GNOME Files renders its native client inside the game")
                return true
        if not is_instance_valid(picker) or not picker._pending: break
        await test.pause(.05)
    test.check(false,"GNOME Files opened and accepted input")
    return false


static func closed(test) -> bool:
    var until := Time.get_ticks_msec() + 5000
    while is_instance_valid(test.game.file_picker) and test.game.file_picker.visible:
        if Time.get_ticks_msec() >= until:
            test.check(false,"File chooser returned control to the game")
            return false
        await test.pause(.05)
    await test.process_frame
    return true


static func confirm(test, picker) -> void:
    # Select, Open and Save keep the same client-relative anchor across DPI.
    await test.hit(picker.point_for(Vector2(picker.pixels)-Vector2(60,34)))


static func _active(test, picker) -> bool:
    return is_instance_valid(picker) and test.game.file_picker == picker and picker.visible and picker.ready_for_input()


static func _edge(test, code: int, down: bool, ctrl := false, shift := false, letter := 0) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.physical_keycode = code
    event.ctrl_pressed = ctrl
    event.shift_pressed = shift
    event.pressed = down
    event.unicode = letter if down else 0
    test.root.push_input(event,true)


static func control(test, code: int) -> void:
    _edge(test,KEY_CTRL,true,true)
    _edge(test,code,true,true)
    _edge(test,code,false,true)
    _edge(test,KEY_CTRL,false)
    await test.pause(.16)


static func choose_path(test, path: String) -> bool:
    var picker = test.game.file_picker
    if not _active(test,picker):
        test.check(false,"Chooser ready for a location")
        return false
    await control(test,KEY_L)
    if _active(test,picker): await control(test,KEY_A)
    # QA paths use the US physical keys provided by the private compositor.
    # Preserve the mixed-case random suffix of the disposable workspace.
    for i in path.length():
        if not _active(test,picker):
            test.check(false,"Chooser kept focus while entering a path")
            return false
        var c: String = path[i]
        var shift := c != c.to_lower() or c == "_"
        var code: int = KEY_MINUS if c == "_" else c.to_upper().unicode_at(0)
        if shift: _edge(test,KEY_SHIFT,true,false,true)
        _edge(test,code,true,false,shift,c.unicode_at(0))
        _edge(test,code,false,false,shift)
        if shift: _edge(test,KEY_SHIFT,false)
        if i % 6 == 5: await test.process_frame
    await test.pause(.25)
    if not _active(test,picker):
        test.check(false,"Chooser kept focus until Enter")
        return false
    await test.keyboard(KEY_ENTER)
    # Nautilus resolves an absolute path to its containing directory and
    # highlights that file. Open confirms the highlighted item separately.
    await test.pause(LISTING_DELAY)
    if _active(test,picker):
        await confirm(test,picker)
    return await closed(test)
