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
    var body = app.ui.window(L10n.text("App shortcuts"),716,630,L10n.text("Add a Linux program that has no menu entry."))
    U.wrap(U.txt(body,L10n.text("Choose a trusted graphical program. It will run with your Linux account’s file access when you open it from All apps.")))
    var card := U.col(U.sheet(body,U.WHITE,U.R_CARD,U.LG,U.MD))
    var line := U.row(card,U.GAP)
    target = U.trim(U.txt(line,L10n.text("No program selected"),U.SMALL,U.SOFT))
    U.button(line,L10n.text("Choose program"),_pick,U.MINT,U.PINE,"folder", U.TOOL).name = "SelectProgram"
    var footer := U.row(card,U.GAP)
    label = U.input(footer,L10n.text("Name in All apps"))
    label.max_length = 60
    label.name = "ShortcutName"
    add = U.button(footer,L10n.text("Add shortcut"),_add,U.PINE,U.WHITE,"plus", U.ACTION)
    add.name = "AddShortcut"
    add.disabled = true
    U.txt(body,L10n.text("My shortcuts"),U.BODY,U.INK,U.HEAVY)
    var list := U.stretch(U.col(U.scroll(body,128),U.SNUG))
    var folder := DirAccess.open(_folder()) if _local_folder() else null
    if folder:
        for file in folder.get_files():
            if file.begins_with(".") or not file.ends_with(".app") or not folder.is_link(file): continue
            var row := U.row(U.sheet(list,U.WHITE,U.R_CONTROL,U.MD,U.SM),U.GAP)
            var info := U.stretch(U.col(row,0))
            var program := folder.read_link(file)
            U.trim(U.txt(info,file.trim_suffix(".app"),U.SMALL,U.INK,U.HEAVY))
            U.trim(U.txt(info,program if FileAccess.file_exists(program) else L10n.text("Program unavailable"),U.CAPTION,U.SOFT,U.REGULAR)).tooltip_text = program
            U.round_btn(row,"minus",L10n.text("Remove this shortcut only"),_remove.bind(file),U.TOOL,U.FOG,U.PINE).name = "RemoveShortcut"
    if not list.get_child_count():
        U.txt(list,L10n.text("Shortcuts you add will appear here."),U.SMALL,U.SOFT,U.REGULAR)

func _pick() -> void:
    app.file_dialog(FileDialog.FILE_MODE_OPEN_FILE,L10n.text("Choose a trusted Linux program"),_choose,
        "",PackedStringArray(),app.picker_home())

func _choose(program: String) -> void:
    if app.mode!="app_shortcuts": return
    path = ""
    add.disabled = true
    if not program.begins_with("/") or not FileAccess.file_exists(program) or program!=program.strip_escapes() \
            or program.get_extension().to_lower() in ["exe","desktop"] or not (FileAccess.get_unix_permissions(program)&EXECUTE):
        app.toast(L10n.text("Choose a Linux executable with permission to run."),"help")
        return
    path = program
    target.text = path
    target.tooltip_text = path
    label.text = path.get_file().trim_suffix(".AppImage").validate_filename().left(60)
    add.disabled = false

func _add() -> void:
    var title := label.text.strip_edges()
    if not title or title.begins_with(".") or not title.is_valid_filename() or title != title.strip_escapes():
        app.toast(L10n.text("Give this shortcut a name without slashes or special characters."),"help")
        return
    if not path or not FileAccess.file_exists(path): return
    if not _local_folder():
        app.toast(L10n.text("The shortcuts folder must be a local directory."),"help")
        return
    var base := _folder()
    if not DirAccess.dir_exists_absolute(base):
        if DirAccess.make_dir_recursive_absolute(base)!=OK or FileAccess.set_unix_permissions(base,PRIVATE)!=OK:
            app.toast(L10n.text("Could not create the shortcut folder."),"help")
            return
    var folder := DirAccess.open(base)
    var file := title+".app"
    if not folder or folder.create_link(path,base.path_join(file))!=OK:
        app.toast(L10n.text("Could not add that shortcut. Check the folder or choose another name."),"help")
        return
    app.modules.app_library.refresh(true)
    app.back()

func _remove(file: String) -> void:
    var folder := DirAccess.open(_folder()) if _local_folder() else null
    if not folder or file.get_file()!=file or not file.ends_with(".app") or not folder.is_link(file):return
    if folder.remove(file)!=OK:
        app.toast(L10n.text("Could not remove the shortcut."),"help")
        return
    app.modules.app_library.refresh(true)
    app.redraw()
