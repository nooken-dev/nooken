extends SceneTree
## Free placement for the bar HUD layout: storage, migration from the slot layout,
## screen changes, snapping, overlap and keyboard steps. No game or profile needed.
const Layout := preload("res://ui/bars/layout.gd")
const WIDE := Vector2(1920, 1200)
const SMALL := Vector2(1366, 768)
const EDGE := 20.
const GAP := 12.
## Bar sizes at scale 1 (reference pixels), as the HUD measures them.
const SIZES := {"context": Vector2(608, 52), "status": Vector2(357, 52), "dock": Vector2(560, 64),
    "pockets": Vector2(534, 64), "focus": Vector2(138, 52)}
var checks := 0
var errors := 0


class FakeDb:
    var settings := {}
    var saves := 0

    func remember() -> void:
        saves += 1
        # Settings go to disk as JSON: keep only what survives that.
        settings = JSON.parse_string(JSON.stringify(settings))


func _initialize():
    exercise.call_deferred()


func check(ok: bool, title: String):
    checks += 1
    if ok: print("PASS ", title)
    else:
        printerr("FAIL ", title)
        errors += 1


func sized(scale: float) -> Dictionary:
    var out := {}
    for id: String in SIZES: out[id] = SIZES[id] * scale
    return out


func overlaps(r: Dictionary, gap := 0.) -> int:
    var ids := r.keys().filter(func(k): return not str(k).begins_with("_"))
    var n := 0
    for i in ids.size():
        for j in range(i + 1, ids.size()):
            if (r[ids[i]] as Rect2).grow(gap * .5 - .02).intersects((r[ids[j]] as Rect2).grow(gap * .5 - .02)): n += 1
    return n


func on_screen(r: Dictionary, screen: Vector2) -> bool:
    for id in r:
        if str(id).begins_with("_"): continue
        if not Rect2(Vector2.ZERO, screen).encloses(r[id]): return false
    return true


func place(layout, screen: Vector2, scale: float, fixed := "") -> Dictionary:
    var sizes := sized(scale)
    for id: String in sizes: sizes[id] = sizes[id].max(layout.wanted_size(id, scale))
    return layout.place(sizes, screen, EDGE * scale, GAP * scale, 16. * scale, fixed)


func exercise():
    # ---- migration from the slot layout (version 1) ----
    var db := FakeDb.new()
    db.settings.bars_layout = {"preset": "custom", "bars": {"context": ["top_left", "across", true],
        "status": ["top_right", "across", true], "dock": ["left_side", "down", true], "pockets": ["bottom_centre", "across", true],
        "focus": ["bottom_right", "across", false], "widgets": ["right_side", "down", true]}, "dock": {"dots": false}}
    var layout = Layout.new(db)
    check(layout.zone("dock") == "left_side" and layout.down("dock") and not layout.shown("focus"), "A slot layout keeps every place, direction and switch")
    check(layout.preset == "custom" and layout.options.dots == false and layout.options.desks == true, "Its preset name and dock options carry over")
    layout.save()
    check(int(db.settings.bars_layout.version) == Layout.VERSION, "Saving writes version %d" % Layout.VERSION)
    var broken := Layout.migrate({"preset": "dock_top", "bars": {"dock": ["nowhere", "sideways", 3], "pockets": "x"}})
    check(broken.bars.dock.zone == "top_centre" and broken.bars.pockets.zone == "bottom_left" and broken.preset == "dock_top",
        "Broken slot entries fall back to their preset")
    check(Layout.migrate(null).preset == "default" and Layout.migrate("junk").bars.is_empty(), "No layout at all starts from Default")

    # ---- the presets still match the slot HUD exactly ----
    db = FakeDb.new()
    layout = Layout.new(db)
    var r := place(layout, WIDE, 1.)
    check(r.context.position == Vector2(20, 20) and r.status.end.x == 1900. and r.dock.get_center().x == 960. and r.pockets.position == Vector2(20, 1116),
        "Default preset puts the bars where the slot layout did")

    # ---- storage round trip ----
    layout.freeze(r, WIDE, 1.)
    layout.set_free("dock", Rect2(660, 520, 600, 140), WIDE, 1.)
    layout.set_free("pockets", Rect2(1500, 1000, 300, 130), WIDE, 1.)
    layout.save()
    var again = Layout.new(db)
    check(JSON.stringify(again.to_data()) == JSON.stringify(layout.to_data()) and again.preset == "custom", "A free layout survives a save and reload through JSON")
    var stored: Dictionary = db.settings.bars_layout.bars.dock.free
    check(stored.anchor == "centre" and is_equal_approx(stored.w, 600.) and is_equal_approx(stored.h, 140.),
        "Each bar is stored as an anchor, a fractional offset and a size in reference pixels")
    var r2 := place(again, WIDE, 1.)
    check(r2.dock.position.distance_to(Vector2(660, 520)) < .1 and r2.dock.size == Vector2(600, 140), "The reloaded dock is exactly where it was left")
    check(again.down("pockets") == false and Layout.lines_for(130., 48., 16., 8) == 2, "A 130 px tall Pockets bar runs its cells in two rows")
    check(again.down("dock") == false and Layout.lines_for(64., 48., 16., 8) == 1, "A 64 px dock keeps one row")
    var tall = Layout.new(db)
    tall.set_free("pockets", Rect2(20, 300, 130, 420), WIDE, 1.)
    check(tall.down("pockets") and Layout.lines_for(130., 48., 16., 8) == 2, "Resized taller than wide, Pockets runs down in two columns")
    var bad := FakeDb.new()
    bad.settings.bars_layout = {"version": 2, "preset": "custom", "bars": {"dock": {"zone": "top_left", "on": true, "dir": "across",
        "free": {"anchor": "moon", "x": 5, "y": "a", "w": -1, "h": INF}}}}
    var safe = Layout.new(bad)
    check(safe.spot("dock").is_empty() and safe.zone("dock") == "top_left", "A damaged free entry falls back to the bar's place")

    # ---- 1920 × 1200 to 1366 × 768 ----
    var scale := minf(SMALL.x / 1920., SMALL.y / 1080.)
    var small := place(again, SMALL, scale)
    check(on_screen(small, SMALL), "After a switch to 1366 × 768 every bar is still on screen")
    check(overlaps(small) == 0, "No two bars overlap at 1366 × 768")
    check(absf(small.dock.get_center().x - SMALL.x * .5) < 1. and absf(small.dock.get_center().y - SMALL.y * (r2.dock.get_center().y / WIDE.y)) < SMALL.y * .03,
        "The centred dock stays centred, at the same height on screen")
    check(small.pockets.position.x > SMALL.x * .6 and small.pockets.end.y > SMALL.y * .8, "Pockets keeps its bottom-right spot")
    check(small.context.position.is_equal_approx(Vector2(EDGE, EDGE) * Vector2(SMALL.x / WIDE.x, SMALL.y / WIDE.y)) or small.context.position.distance_to(Vector2(14, 13)) < 3.,
        "The context bar keeps its corner")

    # ---- snapping on and off ----
    var others := [Rect2(20, 20, 608, 52)]
    var near := Rect2(Vector2(640 - 5 + 4, 300), Vector2(200, 52))
    var snapped := Layout.snap(near, others, WIDE, EDGE, GAP, 12.)
    check(is_equal_approx(snapped.rect.position.x, 640.) and snapped.guides.size() >= 1, "A bar dropped 1 px from its neighbour's gap snaps to it and shows a guide")
    var centre := Layout.snap(Rect2(Vector2(955 - 100, 600), Vector2(200, 60)), [], WIDE, EDGE, GAP, 12.)
    check(is_equal_approx(centre.rect.get_center().x, 960.) and centre.guides.any(func(g): return g[0] == "x" and g[1] == 960.),
        "A bar near the middle snaps to the centre line")
    var edge := Layout.snap(Rect2(Vector2(27, 1200 - 64 - 26), Vector2(300, 64)), [], WIDE, EDGE, GAP, 12.)
    check(edge.rect.position == Vector2(20, 1116), "A bar near a corner snaps to the screen edges")
    var off := Layout.snap(near, others, WIDE, EDGE, GAP, -1.)
    check(off.rect == near and off.guides.is_empty(), "With Shift held nothing snaps and no guide shows")
    var grow := Layout.snap_size(Rect2(1500, 600, 395, 64), [], WIDE, EDGE, GAP, 12.)
    check(is_equal_approx(grow.rect.end.x, 1900.), "Resizing snaps the far edge to the screen edge")

    # ---- no overlap: neighbours step aside ----
    var crowd = Layout.new(FakeDb.new())
    var base := place(crowd, WIDE, 1.)
    crowd.freeze(base, WIDE, 1.)
    crowd.set_free("dock", Rect2(base.pockets.position + Vector2(40, -10), SIZES.dock), WIDE, 1.)
    var pushed := place(crowd, WIDE, 1., "dock")
    check(overlaps(pushed, GAP) == 0, "Dropping the dock on Pockets pushes Pockets aside")
    check(pushed.dock.position.distance_to(base.pockets.position + Vector2(40, -10)) < .1, "The dragged bar stays exactly where it was dropped")
    check(on_screen(pushed, WIDE), "The nudged bar stays on screen")
    var pile = Layout.new(FakeDb.new())
    for id: String in SIZES: pile.set_free(id, Rect2(Vector2(800, 500), SIZES[id]), WIDE, 1.)
    var spread := place(pile, WIDE, 1., "focus")
    check(overlaps(spread) == 0 and on_screen(spread, WIDE), "Five bars dropped on one spot spread out with no overlap")
    var tiny := place(pile, Vector2(1024, 640), 1024. / 1920.)
    check(overlaps(tiny) == 0 and on_screen(tiny, Vector2(1024, 640)), "The same pile still fits a 1024 × 640 screen")

    # ---- keyboard ----
    check(Layout.key_step(KEY_RIGHT, false, false, 8, 32) == [Vector2(8, 0), Vector2.ZERO], "Right arrow moves 8 px")
    check(Layout.key_step(KEY_UP, true, false, 8, 32) == [Vector2(0, -32), Vector2.ZERO], "Shift and Up moves 32 px")
    check(Layout.key_step(KEY_DOWN, false, true, 8, 32) == [Vector2.ZERO, Vector2(0, 8)], "Alt and Down makes the bar 8 px taller")
    check(Layout.key_step(KEY_A, false, false, 8, 32).is_empty(), "Other keys are left alone")
    var keys = Layout.new(FakeDb.new())
    var k0 := place(keys, WIDE, 1.)
    keys.freeze(k0, WIDE, 1.)
    var moved: Rect2 = k0.focus
    moved.position += Layout.key_step(KEY_LEFT, true, false, 8, 32)[0]
    keys.set_free("focus", moved, WIDE, 1., true)
    var k1 := place(keys, WIDE, 1., "focus")
    check(k1.focus.position.distance_to(k0.focus.position + Vector2(-32, 0)) < .1, "A keyboard step moves exactly that far")

    # ---- presets ----
    var p = Layout.new(FakeDb.new())
    p.freeze(place(p, WIDE, 1.), WIDE, 1.)
    p.set_free("dock", Rect2(100, 400, 560, 64), WIDE, 1.)
    check(p.save_preset("Coding") and p.preset == "Coding" and p.saved.has("Coding"), "Save as preset keeps the layout under its name")
    check(not p.save_preset("Default") and not p.save_preset("  ") and not p.save_preset("default"), "Built-in and empty names are refused")
    p.apply_preset("dock_top")
    check(p.spot("dock").is_empty() and p.zone("dock") == "top_centre", "A built-in preset puts every bar back in its place")
    p.apply_preset("Coding")
    var reread = Layout.new(p.db)
    check(reread.preset == "Coding" and reread.spot("dock").anchor == p.spot("dock").anchor, "A saved preset comes back after a reload")
    p.forget_preset("Coding")
    check(not p.saved.has("Coding") and p.preset == "custom", "A saved preset can be removed")
    var compat = Layout.new(FakeDb.new())
    compat.set_bar("pockets", "bottom_centre", "across", true)
    check(compat.zone("pockets") == "bottom_centre" and compat.spot("pockets").is_empty(), "Picking a place in Settings still snaps a bar there")

    print("QA checks ", checks, " issues ", errors)
    quit(1 if errors else 0)
