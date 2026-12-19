extends RefCounted
## Optional shortcuts for GUI programs without a Linux menu entry. The user
## selects one executable locally. No arguments, shell or executable copy.
const U = preload("res://ui/paint.gd")
const EXECUTE := FileAccess.UNIX_EXECUTE_OWNER | FileAccess.UNIX_EXECUTE_GROUP | FileAccess.UNIX_EXECUTE_OTHER
const PRIVATE := FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER
var app
var path := ""
var label: LineEdit
var target: Label
var add: Button

func setup(controller) -> void:
    app = controller
    app.pages.app_shortcuts = present

func _folder() -> String:
    return OS.get_data_dir().path_join("puffin-bay/shortcuts")

func _local_folder() -> bool:
    var data := DirAccess.open(OS.get_data_dir())
    if not data or data.is_link("puffin-bay"): return false
    var parent := DirAccess.open(_folder().get_base_dir())
    return not parent or not parent.is_link("shortcuts")

func present(_args: Dictionary) -> void:
    path = ""
    var body = app.ui.window("App shortcuts",716,630,"Add a Linux program that has no menu entry.")
    U.wrap(U.txt(body,"Choose a trusted graphical program. It will run with your Linux account’s file access when you open it from All apps.",18,U.INK,780))
    var card := U.col(U.sheet(body,U.WHITE,20,16,13,0),10)
    var line := U.row(card,10)
    target = U.trim(U.txt(line,"No program selected",17,U.SOFT,820))
    U.button(line,"Choose program",_pick,U.MINT,U.PINE,"folder",46,14,16,16).name = "SelectProgram"
    var footer := U.row(card,10)
    label = U.input(footer,"Name in All apps")
    label.max_length = 60
    label.name = "ShortcutName"
    add = U.button(footer,"Add shortcut",_add,U.PINE,U.WHITE,"plus",47,14,16,16)
    add.name = "AddShortcut"
    add.disabled = true
    U.txt(body,"My shortcuts",19,U.INK,930)
    var list := U.stretch(U.col(U.scroll(body,128),7))
    var folder := DirAccess.open(_folder()) if _local_folder() else null
    if folder:
        for file in folder.get_files():
            if file.begins_with(".") or not file.ends_with(".app") or not folder.is_link(file): continue
            var row := U.row(U.sheet(list,U.WHITE,15,12,9,0),10)
            var info := U.stretch(U.col(row,0))
            var program := folder.read_link(file)
            U.trim(U.txt(info,file.trim_suffix(".app"),17,U.INK,900))
            U.trim(U.txt(info,program if FileAccess.file_exists(program) else "Program unavailable",15,U.SOFT,730)).tooltip_text = program
            U.round_btn(row,"minus","Remove this shortcut only",_remove.bind(file),39,U.FOG,U.PINE).name = "RemoveShortcut"
    if not list.get_child_count():
        U.txt(list,"Shortcuts you add will appear here.",17,U.SOFT,750)
    U.button(body,"Back to all apps",app.back,U.MINT,U.PINE,"back",47).name = "BackToApps"

func _pick() -> void:
    if OS.get_name() == "Linux":
        app.file_dialog(FileDialog.FILE_MODE_OPEN_FILE,"Choose a trusted Linux program",_choose,
            "",PackedStringArray(),app.picker_home())
        return
    if is_instance_valid(app.file_picker):
        if app.file_picker.visible: return
        app.file_picker.queue_free()
    var box := FileDialog.new()
    app.file_picker = box
    box.theme = U.dialog_theme()
    box.title = "Choose a trusted Linux program"
    box.access = FileDialog.ACCESS_FILESYSTEM
    box.file_mode = FileDialog.FILE_MODE_OPEN_FILE
    box.current_dir = OS.get_environment("HOME")
    box.show_hidden_files = true
    box.file_selected.connect(_choose)
    app.add_child(box)
    box.popup_centered_ratio(.72)

func _choose(program: String) -> void:
    if app.mode!="app_shortcuts": return
    path = ""
    add.disabled = true
    if not program.begins_with("/") or not FileAccess.file_exists(program) or program!=program.strip_escapes() \
            or program.get_extension().to_lower() in ["exe","desktop"] or not (FileAccess.get_unix_permissions(program)&EXECUTE):
        app.toast("Choose a Linux executable with permission to run.","help")
        return
    path = program
    target.text = path
    target.tooltip_text = path
    label.text = path.get_file().trim_suffix(".AppImage").validate_filename().left(60)
    add.disabled = false

func _add() -> void:
    var title := label.text.strip_edges()
    if not title or title.begins_with(".") or not title.is_valid_filename() or title != title.strip_escapes():
        app.toast("Give this shortcut a name without slashes or special characters.","help")
        return
    if not path or not FileAccess.file_exists(path): return
    if not _local_folder():
        app.toast("The shortcuts folder must be a local directory.","help")
        return
    var base := _folder()
    if not DirAccess.dir_exists_absolute(base):
        if DirAccess.make_dir_recursive_absolute(base)!=OK or FileAccess.set_unix_permissions(base,PRIVATE)!=OK:
            app.toast("Could not create the shortcut folder.","help")
            return
    var folder := DirAccess.open(base)
    var file := title+".app"
    if not folder or folder.create_link(path,base.path_join(file))!=OK:
        app.toast("Could not add that shortcut. Check the folder or choose another name.","help")
        return
    app.modules.app_library.refresh(true)
    app.back()

func _remove(file: String) -> void:
    var folder := DirAccess.open(_folder()) if _local_folder() else null
    if not folder or file.get_file()!=file or not file.ends_with(".app") or not folder.is_link(file):return
    if folder.remove(file)!=OK:
        app.toast("Could not remove the shortcut.","help")
        return
    app.modules.app_library.refresh(true)
    app.redraw()
