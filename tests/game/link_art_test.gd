extends "res://qa/ui_test.gd"
## Exercise link creation, live artwork, pins and offline cache in one disposable save.
const Fixture := preload("res://qa/fixtures/link_art.gd")
const Props := preload("res://world/props.gd")
const Icons := preload("res://features/objects/link_icons.gd")
const BoardData := preload("res://features/board/cards.gd")

var requested: Array[String] = []
var callbacks: Dictionary[String, Callable] = {}


func exercise() -> void:
    await boot()
    DirAccess.make_dir_recursive_absolute(OUT)
    db.link_icons.start(_lookup)
    var url := Fixture.SITE + "/log?season=winter#north"
    var clipboard = game.modules.pockets.clipboard
    clipboard.receive_offer({"clipboard_text": url}, {"holder": "bag", "spot": {}})
    var links: Array = db.pocket_items().filter(func(item): return item.get("url") == url)
    check(links.size() == 1 and requested.count(Fixture.SITE) == 1, "Pasting a link saves its full URL and requests its site artwork once")
    if links.is_empty():
        await done()
        return
    var item: Dictionary = links[0]
    var model := Props.make_item(db, item)
    var glaze := model.get_node("FaviconGlaze") as MeshInstance3D
    check(not glaze.visible, "The stock geography is visible while the favicon loads")
    game.open("item", {"id": item.id})
    await process_frame
    _respond(Fixture.SITE)
    check(glaze.visible and glaze.mesh is ArrayMesh and glaze.material_override is ShaderMaterial,
        "The favicon prints onto the curved globe")
    var enamel: PackedVector3Array = glaze.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
    var fitted := enamel.size() > 100
    for point in enamel:
        fitted = fitted and absf(point.length() - .182) < .001
    check(fitted, "The enamel follows the globe between the raised land and the brass meridian")
    var native_art: Texture2D = glaze.material_override.get_shader_parameter("favicon")
    var fresh_cache := Icons.new()
    fresh_cache.directory = db.link_icons.directory
    check(fresh_cache.texture(Fixture.SITE).get_image().get_data() == native_art.get_image().get_data(),
        "A fresh session can load the cached artwork offline")
    if DisplayServer.get_name() != "headless":
        await RenderingServer.frame_post_draw
        await process_frame
        var portrait := game.ui.overlay.find_child("CompassPortrait", true, false) as TextureRect
        check(portrait and portrait.texture is ViewportTexture, "An already open Item details shows the branded model")
        if portrait and portrait.texture is ViewportTexture:
            portrait.texture.get_image().save_png(OUT.path_join("lightstation-compass.png"))
            Fixture.favicon(Fixture.SITE).save_png(OUT.path_join("lightstation-favicon.png"))
            Fixture.favicon(Fixture.OTHER).save_png(OUT.path_join("ferry-favicon.png"))
        await capture("link-art-details")
    var board = game.modules.board
    check(board.pin_item(item.id), "Pin the compass from Item details")
    check(board.pin_page(Fixture.OTHER + "/crossings", "Ferry crossings"), "Pin a website directly")
    var cards: Array = BoardData.read(db, db.active).cards
    var item_pin: String = cards[0].uid
    var web_pin: String = cards[1].uid
    game.close_all()
    game.open("board", {"card": item_pin})
    await process_frame
    _respond(Fixture.OTHER)
    check(board.canvas.prepared[item_pin].favicon == native_art and board.canvas.prepared[web_pin].favicon != native_art
        and board.canvas.prepared[web_pin].favicon != null, "Compass and standalone web pins show distinct icons and update live")
    var board_art := board.controls.inspector.find_child("BoardSiteArt", true, false) as TextureRect
    check(board_art and board_art.texture == native_art, "The board detail pane shows the full site icon")
    if DisplayServer.get_name() != "headless":
        await capture("link-art-board")
        var thread: Button = board.controls.thread
        check(thread.get_meta(&"paint_component") == "button", "Thread uses the raised secondary Paint preset")
        thread.grab_focus()
        await keyboard(KEY_ENTER)
        check(board.joining == item_pin and board.controls.thread.has_focus()
            and board.controls.thread.get_meta(&"paint_component") == "button.cancel", "Enter starts a thread and focuses the Paint Cancel action")
        await capture("link-art-thread")
        await keyboard(KEY_ENTER)
        check(board.joining.is_empty(), "Enter cancels the thread without opening the compass")
    var updated := item.duplicate()
    updated.url = Fixture.FALLBACK
    check(db.change({"put": [updated]}).is_empty(), "Save a different site for the same link")
    callbacks.get(Fixture.FALLBACK, Callable()).call({})
    await process_frame
    check(BoardData.address(db, cards[0]) == Fixture.FALLBACK and board.canvas.prepared[item_pin].favicon == null,
        "Changing the URL clears the previous site art from the existing pin")
    model.free()
    await done()


func _lookup(_job: String, args: Dictionary, callback: Callable) -> void:
    requested.append(args.origin)
    callbacks[args.origin] = callback


func _respond(site: String) -> void:
    var callback := callbacks.get(site, Callable()) as Callable
    check(callback.is_valid(), "Request " + site)
    if callback.is_valid():
        callback.call({"png": Marshalls.raw_to_base64(Fixture.favicon(site).save_png_to_buffer())})
