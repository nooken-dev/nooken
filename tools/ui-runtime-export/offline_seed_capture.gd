extends "res://qa/ui_test.gd"

const Config := preload("res://config/game_config.gd")
const Stock := preload("res://options/stock_data.gd")
const Viewers := preload("res://qa/asset_viewer_sample.gd")
const PixelCapture := preload("res://qa/ui_pixel_capture.gd")
const WELCOME := ["gift_picture", "gift_tape", "gift_record", "gift_snap",
    "gift_letter", "gift_table", "gift_code"]


func exercise() -> void:
    var arguments := OS.get_cmdline_user_args()
    if arguments.size() != 1 or not arguments[0].is_absolute_path():
        printerr("Supply the absolute disposable output directory after --.")
        quit(2)
        return
    var output: String = arguments[0]
    var folder := output.path_join("native-seed-profile")
    if DirAccess.dir_exists_absolute(folder):
        printerr("The separate native seed profile already exists.")
        quit(2)
        return
    await boot(folder)
    var deadline := Time.get_ticks_msec() + 18000
    while game.service.first_install and Time.get_ticks_msec() < deadline:
        await create_timer(.1).timeout
    var native: Object = db.native
    var save: Dictionary = JSON.parse_string(native.load_island())
    var values := Config.bundled_values()
    var catalog: Dictionary = JSON.parse_string(native.catalog())
    var incomplete := WELCOME.any(func(id: String) -> bool: return not save.objects.has(id))
    if save.get("revision", 0) <= 0 or values.is_empty() or catalog.is_empty() or incomplete:
        printerr("The disposable native island did not include the full starter delivery.")
        game.quittable = true
        await game.shutdown()
        quit(2)
        return
    var stock := Stock.new()
    stock.load_profile()
    if stock.problem or stock.fields.is_empty() or stock.names.is_empty():
        printerr("Could not seed the native Stock settings catalog. " + stock.problem)
        game.quittable = true
        await game.shutdown()
        quit(2)
        return
    var preferences := {}
    for group in ["settings", "projects", "browser", "devices", "tasks", "journal"]:
        preferences[group] = db.prefs(group)
    for entry: Dictionary in preferences.projects.values():
        var path: String = entry.get("path", "")
        entry.path = "@sample/" + path.get_file()
    # The isolated examples do not alter the starting island or Pockets.
    var viewers := {}
    var viewer_bytes := {}
    for route: String in Viewers.FILES:
        var fixture := await Viewers.bake(game, route, output.path_join("asset-sample-sources"))
        if fixture.is_empty():
            printerr("Could not seed the native " + route + " sample.")
            game.quittable = true
            await game.shutdown()
            quit(2)
            return
        viewers[route] = fixture
        viewer_bytes[route] = fixture.geometry.size()
    var bundle := FileAccess.open(output.path_join("island/offline_sample.dat"), FileAccess.WRITE)
    if not bundle:
        printerr("Could not write the disposable sample PCK data.")
        quit(2)
        return
    bundle.store_var({"config":values, "island":save, "catalog":catalog,
        "preferences":preferences, "stock":{"fields":stock.fields, "names":stock.names},
        "asset_viewers":viewers,
        "update":{"revision":PixelCapture.UPDATE_SOURCE, "target":PixelCapture.UPDATE_TARGET,
            "problem":PixelCapture.UPDATE_FAILURE}})
    bundle.close()
    print("OFFLINE SAMPLE ", JSON.stringify({"revision":save.revision, "objects":save.objects.size(),
        "tiles":save.tiles.size(), "starter_items":WELCOME, "config_roots":values.keys(), "stock_fields":stock.fields.size(),
        "welcome_completed":not game.service.first_install, "asset_viewer_bytes":viewer_bytes}))
    game.quittable = true
    await game.shutdown()
    quit()
