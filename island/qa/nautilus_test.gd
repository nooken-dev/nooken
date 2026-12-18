extends "res://qa/managed_windows.gd"
## Exercise game and browser requests through the private Files surface. Every
## selection and export stays in the disposable workspace created by run.sh.
const Apps = preload("res://desktop/linux_apps.gd")
const Picker = preload("res://qa/picker_controls.gd")
const LETTER := "Meet at the pier at noon.\n"
const SINGLE := "Postcard #1 雪.txt"
const EXPORT := "Letter from the pier.txt"
const FIRST_ICON := Vector2(340,118)

var _folder: String
var _calls := []
var _imported := ""
var _completed := false


func _fixtures() -> bool:
    var scratch := DirAccess.open(output)
    if OS.get_name() != "Linux" or OS.get_data_dir() != output.path_join("data") \
            or not scratch or scratch.is_link("home"): return false
    _folder = output.path_join("home/Seaside")
    if DirAccess.dir_exists_absolute(_folder): return false
    for folder in ["Postcards","Portable drives","Projects/Ferry","Exports"]:
        if DirAccess.make_dir_recursive_absolute(_folder.path_join(folder)) != OK: return false
    for file in ["Postcards/"+SINGLE,"Portable drives/Notes.txt","picker-letter.txt"]:
        var handle := FileAccess.open(_folder.path_join(file),FileAccess.WRITE)
        if not handle: return false
        handle.store_string(LETTER)
        handle.close()
    for name in ["Bay.zip","Cove.zip"]:
        var archive := ZIPPacker.new()
        if archive.open(_folder.path_join("Portable drives/"+name)) != OK: return false
        archive.start_file("sample.txt")
        archive.write_file(LETTER.to_utf8_buffer())
        archive.close_file()
        if archive.close() != OK: return false
    return true


func _received(value) -> void:
    check(not game._choosing_file(),"Selection callback runs after the modal closes")
    _calls.append(value)


func _open(action: int, title: String, folder: String, filters := PackedStringArray()) -> bool:
    _calls.clear()
    game.file_dialog(action,title,_received,"",filters,_folder.path_join(folder))
    return await Picker.ready(self)


func _confirm() -> bool:
    var picker = game.file_picker
    if is_instance_valid(picker) and picker.ready_for_input():
        await Picker.confirm(self,picker)
    return await Picker.closed(self)


func _single() -> bool:
    var search: LineEdit = game.modules.pockets.search_bar
    search.grab_focus()
    await process_frame
    if not await _open(FileDialog.FILE_MODE_OPEN_FILE,"Choose a postcard","Postcards"): return false
    var picker = game.file_picker
    var client: Rect2 = picker.surface.get_global_rect()
    check(root.get_visible_rect().encloses(client) and not feeds.clients.has(10)
        and feeds.windows().is_empty(),"Files stays inside the viewport and outside the app list")
    check(not search.has_focus() and game.mode == "bag","The chooser owns input above Pockets")
    # Refuse to capture anything except the freshly created fixture directory.
    if picker._request.folder != _folder.path_join("Postcards"):
        check(false,"Chooser starts in the disposable postcard folder")
        return false
    await hit(picker.point_for(FIRST_ICON))
    await pause(.20)
    if not is_instance_valid(picker) or not picker.ready_for_input():
        check(false,"A single click selects the file without leaving the chooser")
        return false
    await shot("nautilus")
    if not await _confirm(): return false
    check(_calls == [_folder.path_join("Postcards/"+SINGLE)],"Mouse selection preserves spaces, # and Unicode in one local path")
    check(is_instance_valid(search) and search.has_focus() and search.text.is_empty(),
        "The original text field regains focus without receiving picker input")
    return true


func _multiple() -> bool:
    var filter := PackedStringArray(["*.zip ; Portable drive"])
    if not await _open(FileDialog.FILE_MODE_OPEN_FILES,"Choose portable drives","Portable drives",filter): return false
    await hit(game.file_picker.point_for(FIRST_ICON))
    await pause(.10)
    if not game._choosing_file(): return false
    await Picker.control(self,KEY_A)
    if not await _confirm(): return false
    if _calls.size() != 1 or not _calls[0] is PackedStringArray:
        check(false,"Multi-select returns one PackedStringArray")
        return false
    var files: PackedStringArray = _calls[0]
    files.sort()
    var base := _folder.path_join("Portable drives")
    check(files == PackedStringArray([base.path_join("Bay.zip"),base.path_join("Cove.zip")]),
        "Select all includes both ZIPs and excludes the adjacent text file")
    return true


func _directory() -> bool:
    if not await _open(FileDialog.FILE_MODE_OPEN_DIR,"Choose a project folder","Projects"): return false
    await hit(game.file_picker.point_for(FIRST_ICON))
    await pause(.12)
    if not await _confirm(): return false
    check(_calls == [_folder.path_join("Projects/Ferry")],"Folder mode returns the selected directory as a string")
    return true


func _corner_picker(embedded: bool) -> bool:
    if not await tap_named(game.ui, "BrowseCornerFolder"): return false
    if not embedded: return await Picker.ready(self)
    if not await tap_named(game.file_picker, "EmbeddedPicker"): return false
    var box: FileDialog = game.file_picker._box
    check(is_instance_valid(box) and box.visible and box.is_embedded(), "Open the in-game folder picker")
    return is_instance_valid(box) and box.visible


func _corner_folder() -> bool:
    const KEY := "folder_picker_fixture"
    var original: String = _folder.path_join("Projects")
    var selected: String = original.path_join("Ferry")
    var before: Dictionary = db.project_entry("Ferry desk", original)
    before.notes = "Keep these notes"
    before.thread = "fixture-history"
    before.style = 3
    db.projects[KEY] = before.duplicate(true)
    game.open("corner_form", {"key":KEY})
    var embedded := OS.get_environment("PUFFIN_DISABLE_NAUTILUS") == "1"
    if not await _corner_picker(embedded): return false
    var picker = game.file_picker
    var correct: bool = picker._request.mode == "folder" and picker._request.folder == original
    check(correct, "Edit opens the folder picker at the current project")
    if not correct: return false
    await keyboard(KEY_ESCAPE)
    if not await Picker.closed(self): return false
    var studio = game.modules.studio
    check(game.mode == "corner_form" and studio.path_box.text == original,
        "Cancel returns to the editor with the original path")
    if not await _corner_picker(embedded): return false
    if embedded:
        var box: FileDialog = game.file_picker._box
        check(box.current_dir == original, "In-game chooser starts at the linked folder")
        box.current_dir = selected
        await process_frame
        box.get_ok_button().pressed.emit()
    else:
        await hit(game.file_picker.point_for(FIRST_ICON))
        await pause(.12)
    if not await _confirm(): return false
    var picked: bool = studio.path_box.text == selected and db.projects[KEY] == before
    check(picked, "Choosing a directory changes the draft path only")
    if not picked:
        print("Displayed ", studio.path_box.text, " expected ", selected, " saved ", db.projects[KEY].path)
        return false
    await shot("corner-folder")
    if not await tap_named(game.ui, "SaveCorner"): return false
    before.path = selected
    check(db.projects[KEY] == before, "Save relinks the same corner with its original name, notes, colour and history")
    check(db.prefs("projects")[KEY] == JSON.parse_string(JSON.stringify(before)), "The new folder persists on disk")
    game.open("corner_form", {"key":KEY})
    await pause(.32)
    check(studio.path_box.text == selected and DirAccess.dir_exists_absolute(original),
        "Reopening shows the saved path and the original directory still exists")
    game.close_all()
    return true


func _pockets() -> bool:
    var bring: Button
    for button: Button in game.ui.overlay.find_children("*","Button",true,false):
        if button.is_visible_in_tree() and button.text == "Bring files":
            bring = button
            break
    if not bring:
        check(false,"Pockets has a Bring files button")
        return false
    await click(bring)
    if not await Picker.ready(self): return false
    check(game.file_picker._request.folder == output.path_join("home"),"Bring files starts in the private QA home")
    if not await Picker.choose_path(self,_folder.path_join("picker-letter.txt")): return false
    var until := Time.get_ticks_msec()+6000
    while not _imported and Time.get_ticks_msec()<until:
        for item: Dictionary in db.inside("bag"):
            if item.get("filename") == "picker-letter.txt" and item.has("asset"):
                _imported = item.id
                break
        await pause(.06)
    check(game.mode == "bag" and _imported != "" and game.modules.pockets.item_buttons.has(_imported),
        "Bring files imports a real copy and refreshes the open Pockets page")
    return not _imported.is_empty()


func _export(path: String, expected: String) -> void:
    _received(path)
    # A bad prefill or folder must never write outside this exact destination.
    if path == expected and not FileAccess.file_exists(path):
        game.service.export_item(_imported,path)


func _save_copy() -> bool:
    _calls.clear()
    var folder := _folder.path_join("Exports")
    var target := folder.path_join(EXPORT)
    game.file_dialog(FileDialog.FILE_MODE_SAVE_FILE,"Export a copy",_export.bind(target),
        EXPORT,PackedStringArray(["*.txt ; Letters"]),folder)
    if not await Picker.ready(self): return false
    if not await _confirm(): return false
    check(_calls == [target],"Save accepts the prefilled filename in the requested directory")
    if _calls != [target]: return false
    var until := Time.get_ticks_msec()+6000
    while game.service.active_transfer and Time.get_ticks_msec()<until: await pause(.05)
    check(FileAccess.file_exists(target) and FileAccess.get_file_as_string(target) == LETTER,
        "Export preserves the imported file's contents")
    return true


func _fallback() -> bool:
    var key := "PUFFIN_DISABLE_NAUTILUS"
    var previous := OS.get_environment(key)
    var present := OS.has_environment(key)
    OS.set_environment(key,"1")
    var ok = await _embedded()
    if present: OS.set_environment(key,previous)
    else: OS.unset_environment(key)
    return ok == true


func _embedded() -> bool:
    _calls.clear()
    var folder := _folder.path_join("Exports")
    game.file_dialog(FileDialog.FILE_MODE_SAVE_FILE,"Save a test copy",_received,
        "fallback.txt",PackedStringArray(),folder)
    var picker = game.file_picker
    var until := Time.get_ticks_msec()+2500
    while is_instance_valid(picker) and picker._pending and Time.get_ticks_msec()<until:
        await pause(.05)
    if not is_instance_valid(picker) or not picker.visible: return false
    if not await tap_named(picker,"EmbeddedPicker"): return false
    if not is_instance_valid(picker): return false
    var box: FileDialog = picker._box
    if not is_instance_valid(box) or not box.visible or not box.is_embedded() or box.force_native or box.use_native_dialog:
        check(false,"Fallback can only open an embedded Godot chooser")
        return false
    check(game._choosing_file() and box.current_dir == folder and box.current_file == "fallback.txt",
        "The in-game fallback keeps the modal guard, directory and filename")
    box.get_line_edit().grab_focus()
    await keyboard(KEY_ENTER)
    if not await Picker.closed(self): return false
    check(_calls == [folder.path_join("fallback.txt")],"The embedded chooser honors the same callback contract")
    return true


func _cancel() -> bool:
    game.close_all()
    var owner: String = space.computer
    if not space.launch("calculator",owner):
        check(false,"Open a private calculator to check keyboard ownership")
        return false
    var id := await ready_slot("calculator",owner)
    if id < 0: return false
    var token: String = feeds.info(id).token
    space.set_focus(true)
    if not await _open(FileDialog.FILE_MODE_OPEN_FILE,"Cancel this choice","Postcards"): return false
    check(feeds.active == -1 and game.work_focus.active and feeds.windows().size() == 1,
        "A modal chooser releases the app keyboard without leaving Focus or using an app slot")
    await keyboard(KEY_ESCAPE)
    if not await Picker.closed(self): return false
    check(_calls.is_empty() and game.work_focus.active and feeds.active == id and feeds.info(id).token == token,
        "Escape cancels without a callback and restores the same Wayland client in Focus")
    space.set_focus(false)
    return true


func _upload_prompt(id: int, kind: String, token: String) -> bool:
    if feeds.active != id or desk.selected != id or feeds.info(id).get("token") != token:
        check(false,kind+" owns the keyboard before choosing a file")
        return false
    var count: int = feeds.windows().size()
    await hit(desk.point_for(id,Vector2(desk.screens[id].pixels)*.5))
    var until := Time.get_ticks_msec()+8000
    while not game._choosing_file() and Time.get_ticks_msec()<until: await pause(.05)
    if not game._choosing_file():
        check(false,kind+" opens Files from the local upload field")
        return false
    if not await Picker.ready(self): return false
    var picker = game.file_picker
    var owner: Dictionary = picker._portal
    var correct: bool = (owner.get("token") == token and owner.get("slot") == id and owner.has("id")
        and picker._request.mode == "open" and picker._title.text.contains(Apps.display_name(kind))
        and feeds.active == -1 and feeds.windows().size() == count)
    check(correct,kind+" owns the in-game chooser without a new desktop window")
    return correct


func _browser(kind: String) -> bool:
    var owner: String = space.computer
    if not space.launch(kind,owner):
        check(false,"Open the private "+kind+" profile")
        return false
    var id := await ready_slot(kind,owner)
    if id < 0: return false
    var token: String = feeds.info(id).token
    if not await title_has(id,"Puffin upload ready"):
        check(false,kind+" loaded the disposable local upload page")
        return false
    if space.zoomed != id: space.zoom(id)
    await pause(.6)
    if not await _upload_prompt(id,kind,token): return false
    await keyboard(KEY_ESCAPE)
    if not await Picker.closed(self): return false
    var cancelled := await title_has(id,"Puffin upload cancelled",5.)
    check(cancelled and feeds.active == id,kind+" receives cancellation and regains focus")
    if not cancelled or not await _upload_prompt(id,kind,token): return false
    if not await Picker.choose_path(self,_folder.path_join("picker-letter.txt")): return false
    var received := await title_has(id,"Puffin upload received",5.)
    check(received and feeds.active == id and feeds.info(id).get("token") == token,
        kind+" reads the selected fixture bytes on the original page and regains focus")
    return received


func run_desks():
    if not _fixtures():
        check(false,"Create fixtures only inside a fresh Linux workspace")
        return
    if "--corner-only" in OS.get_cmdline_user_args():
        _completed = await _corner_folder()
        return
    game.open("bag")
    await pause(.32)
    if not await _single(): return
    if not await _multiple(): return
    if not await _directory(): return
    if not await _pockets(): return
    if not await _save_copy(): return
    if not await _fallback(): return
    if not await _cancel(): return
    if not await _browser("firefox"): return
    if Apps.available("chrome") and not await _browser("chrome"): return
    _completed = true


func done():
    check(_completed,"All game and browser chooser scenarios completed")
    await super.done()
