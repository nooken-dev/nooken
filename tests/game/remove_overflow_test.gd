extends "res://qa/ui_test.gd"
## Builder Remove on several desks whose tabletop items don't fit in Pockets.

func _fill_pockets(prefix: String, count: int) -> Array:
    var put := []
    for i in count:
        var slot: int = db.next_slot("bag") + i
        put.append(db.at_slot(db.create("paper", prefix + str(i)), "bag", slot))
    var problem: String = db.change({"put":put})
    check(not problem, "Put %d notes in Pockets %s" % [count, problem])
    return put.map(func(item): return item.id)


func exercise():
    await boot()
    var land: String = "bay_" + db.native.uid()
    var problem: String = db.change({"islands":{land:{"name":"Desks","style":"coral"}}})
    check(problem.is_empty(), "Create an empty island " + problem)
    if problem:
        await done()
        return
    var set_up = preload("res://runtime/seed.gd").new()
    set_up.db = db
    set_up.where = land
    var desks := []
    for i in 3:
        var id := "overflow_%d" % i
        set_up.station(id, -6. + 6. * i, 0., 0., 0, db.active)
        desks.append(id + "_desk")
    # Each stock desk has four items. Add a spare drive for the fifth
    # tabletop slot so the overflow exercise still stores fifteen items.
    for item: Dictionary in set_up.items.duplicate():
        if item.id in desks:
            set_up.top(item.id + "_spare", "usb", item, -.956, .267)
    var tops := []
    for item: Dictionary in set_up.items:
        if item.on: tops.append(item.id)
    problem = db.change({"put":set_up.items})
    check(not problem and tops.size() == 15, "Set up three desks with five tabletop items each " + problem)
    if problem:
        await done()
        return
    game.stage.arrive(land, Vector2(0., 4.), 0.)
    await process_frame

    # Six pockets, two already used, so only four of the fifteen items fit.
    prepare_pockets([], 6)
    for o in db.inside("bag"):
        check(not db.transfer(o.id, db.UNNUMBERED_POCKETS), "Clear the numbered slots")
    var held := _fill_pockets("held_", 2)
    var unnumbered_before := {}
    var unnumbered_end := 0
    for o: Dictionary in db.inside(db.UNNUMBERED_POCKETS):
        unnumbered_before[o.id] = int(o.slot)
        unnumbered_end = maxi(unnumbered_end, int(o.slot) + 1)
    var pockets_before: Array = db.pocket_bar()
    var snapshot := {}
    for id in desks + tops: snapshot[id] = db.objects[id].duplicate(true)

    game.open("build")
    var b = game.builder
    var revision: int = db.revision
    b.selected = desks.duplicate()
    b.erase_selected()
    check(desks.all(func(id): return not db.objects.has(id)) and db.revision == revision + 1,
        "Remove three desks in one edit although Pockets can't hold their items")
    check(tops.all(func(id): return db.objects.has(id)), "No tabletop item is lost")
    var in_bag := tops.filter(func(id): return db.parent(id) == "bag")
    var unnumbered := tops.filter(func(id): return db.parent(id) == db.UNNUMBERED_POCKETS)
    check(in_bag.size() == 4 and not db.pocket_bar().has(""), "Fill every free pocket first")
    check(held.all(func(id): return db.pocket_bar().find(id) == pockets_before.find(id)),
        "Keep the items already in Pockets in their slots")
    check(unnumbered.size() == 11, "Keep the other eleven items in Pockets without numbers")
    check(unnumbered_before.keys().all(func(id): return int(db.objects[id].slot) == unnumbered_before[id]),
        "Keep existing unnumbered items in place")
    var slots := {}
    for id in unnumbered:
        var slot := int(db.objects[id].slot)
        check(slot >= unnumbered_end and not slots.has(slot), "Append " + id + " after earlier items")
        slots[slot] = true
    var saved: Dictionary = JSON.parse_string(db.native.load_island())
    check(tops.all(func(id): return saved.objects[id].holder in ["bag", db.UNNUMBERED_POCKETS]),
        "Reload sees every tabletop item stored")

    b.history(true)
    check(desks.all(func(id): return db.objects.has(id)) and db.pocket_bar() == pockets_before,
        "Undo restores the desks and Pockets")
    check((desks + tops).all(func(id): return db.objects[id] == snapshot[id]),
        "Undo restores every tabletop arrangement exactly")
    check(db.inside(db.UNNUMBERED_POCKETS).size() == unnumbered_before.size(), "Undo restores the unnumbered list")

    # The Pocket tool keeps refusing when the items don't fit.
    _fill_pockets("full_", db.pocket_slots - db.inside("bag").size())
    check(not db.pocket_bar().has(""), "Fill every pocket")
    revision = db.revision
    b.selected = [desks[0]]
    b.store_selected()
    check(db.objects[desks[0]].holder == "" and db.revision == revision
        and tops.all(func(id): return db.objects[id] == snapshot[id]),
        "Pocket still refuses a desk when Pockets are full")
    check(db.change({"put":b._pack([desks[0]], true)}, false, true) == db.POCKET_FULL,
        "Packing into full Pockets reports the Pockets full message")
    game.close_all()
    await done()
