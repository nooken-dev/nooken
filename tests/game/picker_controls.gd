extends RefCounted
## Interact with the desktop portal fixture through the normal chooser bridge.
const Picker = preload("res://desktop/file_picker.gd")


static func request(test) -> Dictionary:
    var path: String = test.output.path_join("file-picker-request.json")
    if not FileAccess.file_exists(path): return {}
    var value = JSON.parse_string(FileAccess.get_file_as_string(path))
    return value if value is Dictionary else {}


static func ready(test) -> bool:
    var until := Time.get_ticks_msec() + 6000
    while Time.get_ticks_msec() < until:
        if test.game.file_picker is Picker and request(test):
            var picker = test.game.file_picker
            if picker._focused and picker._view.source.has_area(): return true
        await test.pause(.05)
    var dialog = test.game.file_picker
    if not request(test):
        test.check(false,"The system file picker received the request")
    elif not dialog is Picker or not is_instance_valid(dialog._view) or not dialog._view.source.has_area():
        test.check(false,"The file picker presented a frame for the pending request")
    elif not dialog._foreground:
        test.check(false,"The game window has focus on the Wayland seat")
    else:
        test.check(false,"The file picker took keyboard focus on its private seat")
    return false


static func closed(test) -> bool:
    var until := Time.get_ticks_msec() + 5000
    while test.game._choosing_file() or request(test):
        if Time.get_ticks_msec() >= until:
            test.check(false,"The file picker returned control to the game")
            return false
        await test.pause(.05)
    await test.process_frame
    return true


static func respond(test, paths: Array, status := 0, uris := PackedStringArray()) -> bool:
    var pending := request(test)
    if not pending:
        test.check(false,"The desktop has a pending file picker request")
        return false
    var selection := {"handle":pending.handle,"status":status,"paths":paths}
    if uris: selection.uris = uris
    var file := FileAccess.open(test.output.path_join("file-picker-response.json"),FileAccess.WRITE)
    file.store_string(JSON.stringify(selection))
    file.close()
    return await closed(test)
