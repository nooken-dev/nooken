extends "res://qa/ui_test.gd"

const CSV := "Plant,Count\nLupine,8\nNasturtium,14\n"
const TSV := "Plant\tCount\nLupine\t8\nNasturtium\t14\n"
var opened: Array[String] = []


func import_spreadsheet(filename: String, contents: String) -> Dictionary:
    var path: String = db.root.path_join(filename)
    FileAccess.open(path, FileAccess.WRITE).store_string(contents)
    game.service.queue_import(PackedStringArray([path]))
    var until := Time.get_ticks_msec() + 6000
    while Time.get_ticks_msec() < until:
        for item: Dictionary in db.pocket_items():
            if item.get("filename") == filename:
                check(item.kind == "sheet", "Keep %s as a spreadsheet item" % filename)
                return item
        await process_frame
    check(false, "Import %s" % filename)
    return {}


func managed_path(item: Dictionary) -> String:
    return db.root.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)


func expect_open(path: String, message: String) -> void:
    var expected := path.replace("\\", "/")
    var until := Time.get_ticks_msec() + 3500
    while opened.is_empty() and Time.get_ticks_msec() < until:
        await process_frame
    if opened != [expected]: print("Expected system file ", expected, " but opened ", opened)
    check(opened == [expected], message)
    opened.clear()


func exercise():
    await boot()
    var csv := await import_spreadsheet("Nursery stock #3.CSV", CSV)
    var tsv := await import_spreadsheet("Seed count.tsv", TSV)
    if csv.is_empty() or tsv.is_empty():
        await done()
        return
    var csv_path := managed_path(csv)
    var tsv_path := managed_path(tsv)
    game.shell_open_file = func(path: String) -> int:
        opened.append(path.replace("\\", "/"))
        return OK

    check(not game.pages.has("table") and not game.modules.has("table"), "The island exposes no table editor")
    for extension in ["csv", "tsv", "xls", "xlsx", "xlsm", "ods", "numbers"]:
        check(game.opens_in_default_app("Ledger." + extension), "Use the system app for ." + extension)
    game.use_world(csv.id)
    await expect_open(csv_path, "Use the system association when opening a CSV on the island")

    game.open("bag")
    var pockets = game.modules.pockets
    pockets.item_buttons[tsv.id].pressed.emit()
    await expect_open(tsv_path, "Pressing a TSV in Pockets opens its managed copy")
    check(game.mode == "bag", "Opening a TSV leaves Pockets available")
    game.open("item", {"id": csv.id})
    game.ui.overlay.find_child("OpenFile", true, false).pressed.emit()
    await expect_open(csv_path, "File details opens the same CSV through its system association")

    game.close_all()
    check(db.transfer(tsv.id, "pocket_usb").is_empty(), "Store the TSV in a drive")
    game.open("storage", {"id": "pocket_usb"})
    pockets.item_buttons[tsv.id].pressed.emit()
    await expect_open(tsv_path, "Pressing a stored TSV opens the same file")

    var relative := "Project counts.csv"
    var project_path: String = db.project().path.path_join(relative)
    FileAccess.open(project_path, FileAccess.WRITE).store_string(CSV)
    game.open("editor", {"relative": relative})
    await expect_open(project_path, "Opening a linked CSV hands its original path to the system app")
    check(FileAccess.get_file_as_string(csv_path) == CSV and FileAccess.get_file_as_string(tsv_path) == TSV,
        "Opening preserves each managed spreadsheet's bytes")
    await done()
