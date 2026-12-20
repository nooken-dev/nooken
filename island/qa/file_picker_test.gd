extends "res://qa/managed_windows.gd"
## Exercise game and browser requests through the desktop portal. Every
## selection and export stays in the disposable workspace created by run.sh.
const Apps = preload("res://desktop/linux_apps.gd")
const Picker = preload("res://qa/picker_controls.gd")
const View = preload("res://desktop/flat_window.gd")
const LETTER := "Meet at the pier at noon.\n"
const SINGLE := "Postcard #1 雪.txt"
const EXPORT := "Letter from the pier.txt"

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


func _single() -> bool:
    var search: LineEdit = game.modules.pockets.search_bar
    search.grab_focus()
    await process_frame
    if not await _open(FileDialog.FILE_MODE_OPEN_FILE,"Choose a postcard","Postcards"): return false
    var request := Picker.request(self)
    var folder := _folder.path_join("Postcards")
    check(request.title == "Choose a postcard" and request.method == "OpenFile"
        and request.options.current_folder == folder, "The desktop opens at the requested folder")
    var view = game.file_picker._view
    check(view is View and view.get_window() == root
        and root.get_visible_rect().encloses(view.get_global_rect()) and feeds.windows().is_empty(),
        "The Linux chooser uses the shared window frame inside the game without taking an app slot")
    check(not search.has_focus() and game.mode == "bag","The modal chooser holds the game input")
    if not await Picker.respond(self,[folder.path_join(SINGLE)]): return false
    check(_calls == [folder.path_join(SINGLE)],"The portal preserves spaces, # and Unicode in a local path")
    check(is_instance_valid(search) and search.has_focus() and search.text.is_empty(),
        "The original text field regains focus without receiving picker input")
    return true


func _multiple() -> bool:
    var filter := PackedStringArray(["*.zip ; Portable drive"])
    if not await _open(FileDialog.FILE_MODE_OPEN_FILES,"Choose portable drives","Portable drives",filter): return false
    var options: Dictionary = Picker.request(self).options
    check(options.multiple and options.filters.size() == 1
        and options.filters[0][0] == "Portable drive" and int(options.filters[0][1][0][0]) == 0
        and options.filters[0][1][0][1] == "*.zip",
        "The desktop receives the multiple selection mode and ZIP filter")
    var base := _folder.path_join("Portable drives")
    var paths := [base.path_join("Bay.zip"),base.path_join("Cove.zip")]
    if not await Picker.respond(self,paths): return false
    check(_calls.size() == 1 and _calls[0] is PackedStringArray and _calls[0] == PackedStringArray(paths),
        "Multiple selection returns both local paths in one callback")
    return true


func _directory() -> bool:
    if not await _open(FileDialog.FILE_MODE_OPEN_DIR,"Choose a project folder","Projects"): return false
    check(Picker.request(self).options.directory,"The desktop receives the folder selection mode")
    var path := _folder.path_join("Projects/Ferry")
    if not await Picker.respond(self,[path]): return false
    check(_calls == [path],"Folder mode returns the selected directory as a string")
    return true


func _corner_picker() -> bool:
    if not await tap_named(game.ui,"BrowseCornerFolder"): return false
    return await Picker.ready(self)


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
    if not await _corner_picker(): return false
    var options: Dictionary = Picker.request(self).options
    check(options.directory and options.current_folder == original,
        "Edit opens the folder picker at the current project")
    if not await Picker.respond(self,[],1): return false
    var studio = game.work_corners()
    check(game.mode == "corner_form" and studio.path_box.text == original,
        "Cancel returns to the editor with the original path")
    if not await _corner_picker(): return false
    if not await Picker.respond(self,[selected]): return false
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
    check(Picker.request(self).options.current_folder == output.path_join("home"),"Bring files starts in the private QA home")
    if not await Picker.respond(self,[_folder.path_join("picker-letter.txt")]): return false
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
    var request := Picker.request(self)
    check(request.method == "SaveFile" and request.options.current_folder == folder
        and request.options.current_name == EXPORT,"The desktop receives the save folder and filename")
    if not await Picker.respond(self,[target]): return false
    check(_calls == [target],"Save accepts the prefilled filename in the requested directory")
    if _calls != [target]: return false
    var until := Time.get_ticks_msec()+6000
    while game.service.active_transfer and Time.get_ticks_msec()<until: await pause(.05)
    check(FileAccess.file_exists(target) and FileAccess.get_file_as_string(target) == LETTER,
        "Export preserves the imported file's contents")
    return true


func _invalid_selection() -> bool:
    if not await _open(FileDialog.FILE_MODE_OPEN_FILES,"Choose a local file","Postcards"): return false
    if not await Picker.respond(self,[],0,PackedStringArray(["file://example.invalid/tmp/remote"])): return false
    check(_calls.is_empty(),"A remote URI never reaches the selection callback")
    return true


func _withdraw() -> bool:
    if not await _open(FileDialog.FILE_MODE_OPEN_FILE,"Withdraw this request","Postcards"): return false
    var handle: String = Picker.request(self).handle
    game.file_picker.withdraw()
    if not await Picker.closed(self): return false
    check(FileAccess.get_file_as_string(output.path_join("file-picker-closed")) == handle and _calls.is_empty(),
        "Withdrawing the game request closes the same desktop dialog without a callback")
    return true


func _recover_focus() -> bool:
    if not await _open(FileDialog.FILE_MODE_OPEN_FILE,"Keep this chooser in the game","Postcards"): return false
    var picker = game.file_picker
    await hit(Vector2(8,8))
    check(game.file_picker == picker and picker._focused,"Clicking outside keeps the chooser reachable")
    root.focus_exited.emit()
    check(not picker._focused and game.file_picker == picker,"Losing game focus releases the chooser’s seat")
    root.focus_entered.emit()
    check(picker._focused and picker._view.visible,"Returning to the game restores chooser input")
    await keyboard(KEY_ESCAPE)
    if not await Picker.closed(self): return false
    check(_calls.is_empty(),"Escape dismisses the chooser after a focus change")

    if not await _open(FileDialog.FILE_MODE_OPEN_FILE,"Open another chooser","Postcards"): return false
    await click(game.file_picker._view._close)
    if not await Picker.closed(self): return false
    check(_calls.is_empty(),"The standard close button dismisses the next chooser")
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
    if not await Picker.respond(self,[],1): return false
    check(_calls.is_empty() and game.work_focus.active and feeds.active == id and feeds.info(id).token == token,
        "Desktop cancellation leaves the callback idle and restores the same Wayland client in Focus")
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
        and Picker.request(self).method == "OpenFile" and picker._view.get_window() == root
        and feeds.active == -1 and feeds.windows().size() == count)
    check(correct,kind+" owns the in-game chooser request without using an app slot")
    return correct


func _browser(kind: String) -> bool:
    var owner: String = space.computer
    if not space.launch(kind,owner):
        check(false,"Open the private "+kind+" profile")
        return false
    var id := await ready_slot(kind,space.sessions.app_owner(kind,owner))
    if id < 0: return false
    var token: String = feeds.info(id).token
    if not await title_has(id,"Puffin upload ready"):
        check(false,kind+" loaded the disposable local upload page")
        return false
    if space.zoomed != id: space.zoom(id)
    await pause(.6)
    if not await _upload_prompt(id,kind,token): return false
    if not await Picker.respond(self,[],1): return false
    var cancelled := await title_has(id,"Puffin upload cancelled",5.)
    check(cancelled and feeds.active == id,kind+" receives cancellation and regains focus")
    if not cancelled or not await _upload_prompt(id,kind,token): return false
    if not await Picker.respond(self,[_folder.path_join("picker-letter.txt")]): return false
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
    prepare_pockets()
    game.open("bag")
    await pause(.32)
    if not await _single(): return
    if not await _multiple(): return
    if not await _directory(): return
    if not await _pockets(): return
    if not await _save_copy(): return
    if not await _invalid_selection(): return
    if not await _withdraw(): return
    if not await _recover_focus(): return
    if not await _corner_folder(): return
    if not await _cancel(): return
    if not await _browser("firefox"): return
    if Apps.available("chrome") and not await _browser("chrome"): return
    _completed = true


func done():
    check(_completed,"All game and browser chooser scenarios completed")
    await super.done()
