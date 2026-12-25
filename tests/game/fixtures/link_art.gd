extends RefCounted
## Fictional sites keep rendering and clipboard tests independent of the network.
const SITE := "https://lightstation.example"
const OTHER := "https://ferry.example"
const FALLBACK := "https://unavailable.example"
const ITEM := "lightstation_compass"
const TITLE := "Lightstation"
const Icons := preload("res://features/objects/link_icons.gd")


static func favicon(site: String) -> Image:
    var image := Image.new()
    var mark := '<path fill="#ffdb85" d="M32 10l8 9H24zm-7 13h14l4 25H21zm-9 29h32v5H16z"/>'
    var color := "#a52b43"
    if site == OTHER:
        mark = '<path fill="#fff6ca" d="M31 12l16 26H31zm-3 9v17H17zm-13 21h34l-6 9H22z"/>'
        color = "#246ac4"
    image.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">' +
        '<rect width="64" height="64" rx="13" fill="' + color + '"/>' + mark + '</svg>')
    return image


static func save_art(icons: Icons, site: String) -> void:
    DirAccess.make_dir_recursive_absolute(icons.directory)
    favicon(site).save_png(icons.directory.path_join(site.sha256_text() + ".png"))


static func seed(game) -> String:
    var db = game.db
    save_art(db.link_icons, SITE)
    save_art(db.link_icons, OTHER)
    if not db.objects.has(ITEM):
        var item: Dictionary = db.create("link", ITEM)
        item.name = TITLE
        item.url = SITE + "/log"
        item = db.at_slot(item, db.UNNUMBERED_POCKETS, db.next_slot(db.UNNUMBERED_POCKETS))
        if db.change({"put": [item]}):
            return ""
    var board = game.modules.board
    var data := board.Data.read(db, db.active).duplicate(true) as Dictionary
    for card: Dictionary in data.cards:
        if card.get("item") == ITEM:
            return card.uid
    var compass: Dictionary = board.Data.source_item(db, ITEM)
    board.Data.place(data, compass, 0)
    var web: Dictionary = board.Data.source_web(db, OTHER + "/crossings", "Ferry crossings", "")
    board.Data.place(data, web, 0)
    return compass.uid if board._store(db.active, data, compass.uid, false) else ""
