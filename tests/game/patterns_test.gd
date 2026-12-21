extends "res://qa/ui_test.gd"
## Older islands retain printed decor and pattern library data after the editor was removed.
const Kit := preload("res://features/patterns/kit.gd")


func exercise() -> void:
    await boot()
    check(not game.pages.has("patterns") and not game.modules.has("patterns"),"Pattern Studio has no game entry point")

    var island: String = "bay_" + db.native.uid()
    var pattern: Dictionary = Kit.Design.Motifs.DESIGNS[2].duplicate(true)
    var library := {"library":[pattern],"drafts":{}}
    var fixtures := []
    for i in Kit.IDS.size():
        var item: Dictionary = db.create(Kit.IDS[i],"",Vector2((i-1)*3,0),0.,i,island)
        item.pattern = pattern.duplicate(true)
        fixtures.append(item)
    check(db.persist("patterns",library),"Keep the old pattern library on disk")
    check(not db.change({"islands":{island:{"name":"Textile test","style":"bay"}},"put":fixtures}),"Load existing patterned decor")
    game.stage.arrive(island,Vector2(0,3),0.)
    for item in fixtures:
        check(game.stage.nodes.has(item.id) and game.stage.nodes[item.id].has_meta("ink"),
            item.kind + " keeps the custom design in the world")
        check(Kit.pocket(db.objects[item.id]) != null,item.kind + " keeps its inventory thumbnail")
        game.use(item.id)
        check(game.mode == "item" and game.args.get("id") == item.id,item.kind + " opens item details")
        game.close_all()

    var folder: String = db.root
    game.quittable = true
    await game.shutdown()
    game.queue_free()
    db = null
    await process_frame
    await boot(folder)
    check(db.prefs("patterns") == library,"The old pattern library survives restart")
    for item in fixtures:
        check(db.objects.get(item.id,{}).get("pattern") == pattern,item.kind + " retains its saved design")
    await done()
