extends RefCounted
## Where each bar sits. A bar either keeps a named place (the presets use the eight
## places around the screen edge) or is placed freely: an anchor point, an offset
## from it as a fraction of the screen, and a size in reference pixels. A free
## layout made on one screen keeps its shape on another. Saved in the profile as
## `bars_layout`, version 2. Version 1 (places only) is read and upgraded.
const VERSION := 2
const ZONES := ["top_left", "top_centre", "top_right", "left_side", "right_side",
    "bottom_left", "bottom_centre", "bottom_right"]
const ZONE_NAMES := {"top_left": "Top left", "top_centre": "Top centre", "top_right": "Top right",
    "left_side": "Left side", "right_side": "Right side", "bottom_left": "Bottom left",
    "bottom_centre": "Bottom centre", "bottom_right": "Bottom right"}
## Free bars hang from one of nine points: the eight places and the screen centre.
## Each point is a fraction of the screen, and the bar's matching point sits on it.
const ANCHORS := {"top_left": Vector2(0, 0), "top_centre": Vector2(.5, 0), "top_right": Vector2(1, 0),
    "left_side": Vector2(0, .5), "centre": Vector2(.5, .5), "right_side": Vector2(1, .5),
    "bottom_left": Vector2(0, 1), "bottom_centre": Vector2(.5, 1), "bottom_right": Vector2(1, 1)}
# Bars in the order they claim space inside a shared place.
const BARS := ["context", "dock", "status", "pockets", "focus", "widgets"]
const TITLES := {
    "context": ["Context bar", "Menu, place and character", "menu", "k"],
    "status": ["Status bar", "Search, alerts, clock, Settings", "bell", "n"],
    "dock": ["Dock", "Desks and apps", "grid", "k"],
    "pockets": ["Pockets", "One-click items on number keys", "bag", "w"],
    "focus": ["Focus bar", "Hide the island", "eye", "n"],
    "widgets": ["Widgets", "Agents, printer and plugin cards", "printer", "m"],
}
# Icon bars may run down a side. Bars with names stay across.
const CAN_TURN := ["dock", "pockets", "focus"]
# Icon bars whose cells reflow into rows or columns when they are resized.
const REFLOW := ["dock", "pockets"]
const PRESETS := {
    "default": {"context": ["top_left", "across", true], "status": ["top_right", "across", true],
        "dock": ["bottom_centre", "across", true], "pockets": ["bottom_left", "across", true],
        "focus": ["bottom_right", "across", true], "widgets": ["right_side", "down", true]},
    "dock_top": {"context": ["top_left", "across", true], "status": ["top_right", "across", true],
        "dock": ["top_centre", "across", true], "pockets": ["bottom_left", "across", true],
        "focus": ["bottom_right", "across", true], "widgets": ["right_side", "down", true]},
    "dock_left": {"context": ["top_left", "across", true], "status": ["top_right", "across", true],
        "dock": ["left_side", "down", true], "pockets": ["bottom_centre", "across", true],
        "focus": ["bottom_right", "across", true], "widgets": ["right_side", "down", true]},
    "minimal": {"context": ["top_left", "across", true], "status": ["top_right", "across", true],
        "dock": ["bottom_centre", "across", true], "pockets": ["bottom_left", "across", false],
        "focus": ["bottom_right", "across", false], "widgets": ["right_side", "down", false]},
}
const PRESET_NAMES := {"default": "Default", "dock_top": "Dock on top", "dock_left": "Dock on the left", "minimal": "Minimal"}
## Presets the player saves are kept by name, up to this many.
const SAVED_LIMIT := 4
const DOCK_OPTIONS := {"desks": ["Desks", true], "dots": ["Running dots under open apps", true], "names": ["Show names on hover", true]}

var db
var bars := {}
## A built-in preset id, a saved preset's name, or "custom".
var preset := "default"
var options := {}
## Presets the player saved: name → {id: bar entry}.
var saved := {}


func _init(state = null) -> void:
    db = state
    read()


## Upgrade a version 1 layout (a place, direction and switch per bar) to version 2.
## Unknown or broken entries fall back to the preset the layout started from.
static func migrate(old: Variant) -> Dictionary:
    if not old is Dictionary: return {"version": VERSION, "preset": "default", "bars": {}, "dock": {}, "saved": {}}
    if int(old.get("version", 1)) >= VERSION: return old
    var name := str(old.get("preset", "default"))
    var base: Dictionary = PRESETS.get(name, PRESETS.default)
    var out := {}
    var custom: Variant = old.get("bars", {})
    for id: String in BARS:
        var entry: Array = base[id]
        if custom is Dictionary and custom.get(id) is Array and custom[id].size() == 3:
            var c: Array = custom[id]
            if c[0] in ZONES and c[1] in ["across", "down"] and c[2] is bool: entry = c
        out[id] = {"zone": entry[0], "dir": entry[1], "on": entry[2]}
    var dock: Variant = old.get("dock", {})
    return {"version": VERSION, "preset": name if name in PRESETS else "custom", "bars": out,
        "dock": dock if dock is Dictionary else {}, "saved": {}}


## A checked bar entry, or an empty one when it cannot be used.
static func _entry(value: Variant, fallback: Array) -> Dictionary:
    var out := {"zone": fallback[0], "dir": fallback[1], "on": fallback[2]}
    if not value is Dictionary: return out
    if value.get("zone") in ZONES: out.zone = value.zone
    if value.get("dir") in ["across", "down"]: out.dir = value.dir
    if value.get("on") is bool: out.on = value.on
    var spot: Variant = value.get("free")
    if spot is Dictionary and spot.get("anchor") in ANCHORS:
        var ok := true
        for key in ["x", "y", "w", "h"]:
            var v: Variant = spot.get(key)
            if not (v is float or v is int) or not is_finite(float(v)): ok = false
        if ok and absf(spot.x) <= 1. and absf(spot.y) <= 1. and spot.w >= 0. and spot.h >= 0. and spot.w < 8000. and spot.h < 8000.:
            out.free = {"anchor": spot.anchor, "x": float(spot.x), "y": float(spot.y), "w": float(spot.w), "h": float(spot.h)}
    return out


func read() -> void:
    var stored: Variant = db.settings.get("bars_layout", {}) if db else {}
    var data := migrate(stored)
    preset = str(data.get("preset", "default"))
    saved = {}
    var keep: Variant = data.get("saved", {})
    if keep is Dictionary:
        for name: Variant in keep:
            if not (name is String and name.strip_edges() and keep[name] is Dictionary): continue
            if saved.size() >= SAVED_LIMIT: break
            var entries := {}
            for id: String in BARS: entries[id] = _entry(keep[name].get(id), PRESETS.default[id])
            saved[name] = entries
    if preset not in PRESETS and preset not in saved and preset != "custom": preset = "default"
    var base: Dictionary = PRESETS.get(preset, PRESETS.default)
    var custom: Variant = data.get("bars", {})
    bars = {}
    for id: String in BARS:
        bars[id] = _entry(custom.get(id) if custom is Dictionary else null, base[id])
        if id not in CAN_TURN and id != "widgets": bars[id].dir = "across"
    options = {}
    var opts: Variant = data.get("dock", {})
    for key: String in DOCK_OPTIONS:
        options[key] = opts.get(key, DOCK_OPTIONS[key][1]) if opts is Dictionary else DOCK_OPTIONS[key][1]
    if not opts is Dictionary: return
    for key: String in DOCK_OPTIONS:
        if not options[key] is bool: options[key] = DOCK_OPTIONS[key][1]


func to_data() -> Dictionary:
    return {"version": VERSION, "preset": preset, "bars": bars.duplicate(true), "dock": options.duplicate(),
        "saved": saved.duplicate(true)}


func save() -> void:
    if not db: return
    db.settings.bars_layout = to_data()
    db.remember()


## Built-in preset ids and saved preset names, in menu order, each with its title.
func preset_list() -> Array:
    var out := []
    for id: String in PRESET_NAMES: out.append([id, L10n.text(PRESET_NAMES[id])])
    for name: String in saved: out.append([name, name])
    return out


func apply_preset(name: String) -> void:
    if name in PRESETS:
        preset = name
        for id: String in BARS:
            var entry: Array = PRESETS[name][id]
            bars[id] = {"zone": entry[0], "dir": entry[1], "on": entry[2]}
    elif name in saved:
        preset = name
        bars = saved[name].duplicate(true)
    else: return
    save()


## Keep the current layout as a preset of its own. Returns false for an empty name,
## a built-in name, or when the list is full.
func save_preset(name: String) -> bool:
    name = name.strip_edges().left(40)
    if not name or name in PRESETS or name.to_lower() in PRESET_NAMES.values().map(func(t): return t.to_lower()) or name == "custom":
        return false
    if name not in saved and saved.size() >= SAVED_LIMIT: return false
    saved[name] = bars.duplicate(true)
    preset = name
    save()
    return true


func forget_preset(name: String) -> void:
    if not saved.erase(name): return
    if preset == name: preset = "custom"
    save()


func set_bar(id: String, zone := "", dir := "", on: Variant = null) -> void:
    if not bars.has(id): return
    if zone in ZONES:
        bars[id].zone = zone
        bars[id].erase("free")
    if dir in ["across", "down"] and (id in CAN_TURN):
        bars[id].dir = dir
        # A free bar keeps its place and takes its natural size the new way round.
        if bars[id].has("free"):
            bars[id].free.w = 0.
            bars[id].free.h = 0.
    if on is bool: bars[id].on = on
    # A side place turns an icon bar to run down it; named bars cannot sit on a side.
    if bars[id].zone in ["left_side", "right_side"] and not bars[id].has("free"):
        if id in CAN_TURN and zone: bars[id].dir = "down"
        elif id in ["context", "status"]: bars[id].zone = "top_left" if bars[id].zone == "left_side" else "top_right"
    preset = _matching_preset()
    save()


func set_option(key: String, on: bool) -> void:
    options[key] = on
    save()


func _matching_preset() -> String:
    if preset in saved and bars == saved[preset]: return preset
    for name: String in PRESETS:
        var same := true
        for id: String in BARS:
            if bars[id].has("free") or [bars[id].zone, bars[id].dir, bars[id].on] != PRESETS[name][id]: same = false
        if same: return name
    return "custom"


func shown(id: String) -> bool:
    return bars.get(id, {}).get("on", false)


func spot(id: String) -> Dictionary:
    return bars.get(id, {}).get("free", {})


## The place a bar is in: its named place, or for a free bar the anchor it hangs from.
func zone(id: String) -> String:
    var f := spot(id)
    if f: return f.anchor
    return bars.get(id, {}).get("zone", "")


func down(id: String) -> bool:
    if id not in CAN_TURN: return false
    var f := spot(id)
    if f and f.w > 0. and f.h > 0.: return f.h > f.w
    return bars.get(id, {}).get("dir", "across") == "down"


## The anchor a rectangle hangs from: the screen's thirds pick its column and row.
static func anchor_for(rect: Rect2, screen: Vector2) -> String:
    var c := rect.get_center()
    var col := 0 if c.x < screen.x / 3. else (2 if c.x > screen.x * 2. / 3. else 1)
    var row := 0 if c.y < screen.y / 3. else (2 if c.y > screen.y * 2. / 3. else 1)
    for name: String in ANCHORS:
        if ANCHORS[name] == Vector2(col * .5, row * .5): return name
    return "centre"


## Store a bar at this rectangle (screen pixels). `scale` is screen pixels per reference
## pixel. With `natural`, the size is left to the bar.
func set_free(id: String, rect: Rect2, screen: Vector2, scale: float, natural := false) -> void:
    if not bars.has(id): return
    var anchor := anchor_for(rect, screen)
    var k: Vector2 = ANCHORS[anchor]
    var point := rect.position + rect.size * k
    var size := Vector2.ZERO if natural else rect.size / maxf(.01, scale)
    if natural and bars[id].has("free"): size = Vector2(bars[id].free.w, bars[id].free.h)
    bars[id].free = {"anchor": anchor, "x": snappedf((point.x - screen.x * k.x) / screen.x, .00001),
        "y": snappedf((point.y - screen.y * k.y) / screen.y, .00001), "w": snappedf(size.x, .1), "h": snappedf(size.y, .1)}
    bars[id].on = true
    if id in CAN_TURN and size.x > 0. and size.y > 0.: bars[id].dir = "down" if size.y > size.x else "across"


## Turn every shown bar into a free one at the rectangle it has now.
func freeze(rects: Dictionary, screen: Vector2, scale: float) -> void:
    for id: String in BARS:
        if rects.has(id) and shown(id) and not bars[id].has("free"):
            set_free(id, rects[id], screen, scale, true)
            bars[id].free.w = 0.
            bars[id].free.h = 0.
    preset = _matching_preset()


## The size a free bar asks for in screen pixels, or zero for its natural size.
func wanted_size(id: String, scale: float) -> Vector2:
    var f := spot(id)
    if not f: return Vector2.ZERO
    return Vector2(f.w, f.h) * scale


## Where a free bar goes on this screen. `size` is the bar's final size.
func free_rect(id: String, size: Vector2, screen: Vector2) -> Rect2:
    var f := spot(id)
    var k: Vector2 = ANCHORS[f.anchor]
    var point := screen * k + Vector2(f.x, f.y) * screen
    return Rect2(point - size * k, size)


## Rectangles for every shown bar, in screen pixels. `sizes` maps id → Vector2: each
## bar's final size. Bars in a named place line up with the others there; free bars
## take their own place. Nothing leaves the screen and no two bars overlap: the bar
## named by `fixed` (the one being dragged) stays put and its neighbours step aside.
func place(sizes: Dictionary, screen: Vector2, edge: float, gap: float, dock_gap: float, fixed := "") -> Dictionary:
    var out := {}
    var groups := {}
    var any_free := false
    for id: String in BARS:
        if not sizes.has(id) or not shown(id): continue
        if spot(id):
            any_free = true
            continue
        if id == "widgets": continue
        groups.get_or_add(bars[id].zone, []).append(id)
    var top_band := 0.
    var bottom_band := 0.
    for z: String in groups:
        for id: String in groups[z]:
            if z.begins_with("top"): top_band = maxf(top_band, sizes[id].y)
            elif z.begins_with("bottom"): bottom_band = maxf(bottom_band, sizes[id].y)
    for z: String in groups:
        var ids: Array = groups[z]
        var spacing := func(a: String, b: String) -> float: return dock_gap if "dock" in [a, b] else gap
        if z in ["left_side", "right_side"]:
            var total := 0.
            for i in ids.size(): total += sizes[ids[i]].y + (spacing.call(ids[i - 1], ids[i]) if i else 0.)
            var y := (screen.y - total) * .5
            for i in ids.size():
                var s: Vector2 = sizes[ids[i]]
                if i: y += spacing.call(ids[i - 1], ids[i])
                var x := edge if z == "left_side" else screen.x - edge - s.x
                out[ids[i]] = Rect2(Vector2(x, y), s)
                y += s.y
            continue
        var top := z.begins_with("top")
        var band := top_band if top else bottom_band
        var width := 0.
        for i in ids.size(): width += sizes[ids[i]].x + (spacing.call(ids[i - 1], ids[i]) if i else 0.)
        var x: float
        if z.ends_with("left"): x = edge
        elif z.ends_with("right"): x = screen.x - edge - width
        else: x = (screen.x - width) * .5
        for i in ids.size():
            var s: Vector2 = sizes[ids[i]]
            if i: x += spacing.call(ids[i - 1], ids[i])
            # A tall bar running down from a corner starts at the band and grows inward.
            var y: float
            if s.y > band: y = edge if top else screen.y - edge - s.y
            elif top: y = edge + (band - s.y) * .5
            else: y = screen.y - edge - band + (band - s.y) * .5
            out[ids[i]] = Rect2(Vector2(x, y), s)
            x += s.x
    _resolve(out, screen, edge, gap)
    for id: String in BARS:
        if sizes.has(id) and shown(id) and spot(id):
            out[id] = _inside(free_rect(id, sizes[id], screen), screen, edge)
    if any_free: separate(out, screen, edge, gap, fixed)
    # The bands are what the top and bottom rows take, for the widget column and toasts.
    top_band = 0.
    bottom_band = 0.
    for id: String in out:
        var r: Rect2 = out[id]
        if r.size.y > screen.y * .5: continue
        if r.position.y < screen.y * .25: top_band = maxf(top_band, r.end.y - edge)
        elif r.end.y > screen.y * .75: bottom_band = maxf(bottom_band, screen.y - edge - r.position.y)
    out["_top_band"] = top_band
    out["_bottom_band"] = bottom_band
    return out


## Keep a rectangle on screen, inside the edge margin where it fits.
static func _inside(r: Rect2, screen: Vector2, edge: float) -> Rect2:
    var room := screen - Vector2(edge, edge) * 2.
    r.size = r.size.min(room.max(Vector2.ONE))
    r.position = r.position.clamp(Vector2(edge, edge), Vector2(edge, edge) + room - r.size)
    return r


## Push overlapping bars apart. The fixed bar never moves and bars that overlap
## nothing stay put; every other bar, smallest last, takes the nearest spot beside
## the bars already settled, on screen.
static func separate(out: Dictionary, screen: Vector2, edge: float, gap: float, fixed := "") -> void:
    var ids: Array = out.keys().filter(func(k): return not str(k).begins_with("_"))
    var clear := func(r: Rect2, others: Array) -> bool:
        for o: Rect2 in others:
            if r.grow(gap * .5 - .01).intersects(o.grow(gap * .5 - .01)): return false
        return true
    var crowded := func(id) -> bool:
        return not clear.call(out[id], ids.filter(func(k): return k != id).map(func(k): return out[k]))
    var calm: Array = ids.filter(func(k): return k != fixed and not crowded.call(k))
    var busy: Array = ids.filter(func(k): return k != fixed and k not in calm)
    busy.sort_custom(func(a, b): return (out[a] as Rect2).get_area() > (out[b] as Rect2).get_area())
    var order: Array = ([fixed] if fixed in ids else []) + calm + busy
    var settled := []
    for id in order:
        var m: Rect2 = out[id]
        if not clear.call(m, settled): m = _nearest_spot(m, settled, screen, edge, gap, clear)
        out[id] = m
        settled.append(m)


## The free spot closest to `m`: beside, above or below any settled bar, or at a
## screen edge, in every combination of those lines.
static func _nearest_spot(m: Rect2, settled: Array, screen: Vector2, edge: float, gap: float, clear: Callable) -> Rect2:
    var xs := [m.position.x, edge, screen.x - edge - m.size.x]
    var ys := [m.position.y, edge, screen.y - edge - m.size.y]
    for o: Rect2 in settled:
        xs.append_array([o.position.x - gap - m.size.x, o.end.x + gap, o.position.x])
        ys.append_array([o.position.y - gap - m.size.y, o.end.y + gap, o.position.y])
    var best := m
    var best_cost := INF
    for x: float in xs:
        for y: float in ys:
            var r := _inside(Rect2(Vector2(x, y), m.size), screen, edge)
            if not clear.call(r, settled): continue
            var cost := r.position.distance_squared_to(m.position)
            if cost < best_cost:
                best_cost = cost
                best = r
    return best


## Snap a moving rectangle to the screen edges and centre lines and to the other
## bars' edges and centres, within `reach` pixels. Returns the snapped rectangle and
## the guide lines to draw: [axis ("x" or "y"), coordinate].
static func snap(r: Rect2, others: Array, screen: Vector2, edge: float, gap: float, reach: float) -> Dictionary:
    var guides := []
    var xs := [[edge, edge, "start"], [screen.x - edge, screen.x - edge, "end"], [screen.x * .5, screen.x * .5, "centre"]]
    var ys := [[edge, edge, "start"], [screen.y - edge, screen.y - edge, "end"], [screen.y * .5, screen.y * .5, "centre"]]
    for o: Rect2 in others:
        xs.append_array([[o.position.x, o.position.x, "start"], [o.end.x, o.end.x, "end"], [o.get_center().x, o.get_center().x, "centre"],
            [o.end.x + gap, o.end.x, "start"], [o.position.x - gap, o.position.x, "end"]])
        ys.append_array([[o.position.y, o.position.y, "start"], [o.end.y, o.end.y, "end"], [o.get_center().y, o.get_center().y, "centre"],
            [o.end.y + gap, o.end.y, "start"], [o.position.y - gap, o.position.y, "end"]])
    var dx := _nearest(r.position.x, r.size.x, xs, reach)
    if dx.size():
        r.position.x += dx[0]
        guides.append(["x", dx[1]])
    var dy := _nearest(r.position.y, r.size.y, ys, reach)
    if dy.size():
        r.position.y += dy[0]
        guides.append(["y", dy[1]])
    return {"rect": r, "guides": guides}


## Snap a resized rectangle's far edges (right and bottom) to the same lines.
static func snap_size(r: Rect2, others: Array, screen: Vector2, edge: float, gap: float, reach: float) -> Dictionary:
    var guides := []
    var xs := [screen.x - edge, screen.x * .5]
    var ys := [screen.y - edge, screen.y * .5]
    for o: Rect2 in others:
        xs.append_array([o.position.x - gap, o.end.x, o.position.x])
        ys.append_array([o.position.y - gap, o.end.y, o.position.y])
    for axis in [0, 1]:
        var best := reach + 1.
        var to := 0.
        for line: float in (xs if axis == 0 else ys):
            var d := line - r.end[axis]
            if absf(d) < absf(best):
                best = d
                to = line
        if absf(best) <= reach:
            r.size[axis] += best
            guides.append(["x" if axis == 0 else "y", to])
    return {"rect": r, "guides": guides}


# Candidates are [where the bar's matching side would go, where the guide is, side].
static func _nearest(start: float, length: float, lines: Array, reach: float) -> Array:
    var best := []
    var best_d := reach + 1.
    for line: Array in lines:
        var at: float = start + (length * .5 if line[2] == "centre" else (length if line[2] == "end" else 0.))
        var d: float = line[0] - at
        if absf(d) < best_d:
            best_d = absf(d)
            best = [d, line[1]]
    return best


## What an arrow key does while editing: [move, grow] in screen pixels. Alt resizes
## instead of moving; Shift takes the bigger step. Empty for any other key.
static func key_step(key: int, shift: bool, alt: bool, step: float, big: float) -> Array:
    var dirs := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}
    if not dirs.has(key): return []
    var d: Vector2 = dirs[key] * (big if shift else step)
    return [Vector2.ZERO, d] if alt else [d, Vector2.ZERO]


## How many lines of cells an icon bar of `count` cells needs to fill a free size.
## `extent` is the bar's thickness across its run (height across, width down),
## `cell` one cell's side and `chrome` the padding around them.
static func lines_for(extent: float, cell: float, chrome: float, count: int) -> int:
    if extent <= 0. or cell <= 0.: return 1
    return clampi(floori((extent - chrome) / cell + .001), 1, maxi(1, count))


# A centred bar that meets a corner bar slides into the free span between them.
# If it still cannot fit, the corner bar steps inward by one band.
func _resolve(out: Dictionary, screen: Vector2, edge: float, gap: float) -> void:
    for pass_index in 3:
        var moved := false
        var ids := out.keys()
        for i in ids.size():
            for j in range(i + 1, ids.size()):
                var a: Rect2 = out[ids[i]]
                var b: Rect2 = out[ids[j]]
                if not a.grow(gap * .5).intersects(b.grow(gap * .5)): continue
                var centre_id: String = ids[i] if zone(ids[i]).ends_with("centre") else (ids[j] if zone(ids[j]).ends_with("centre") else "")
                if centre_id:
                    var other_id: String = ids[j] if centre_id == ids[i] else ids[i]
                    var c: Rect2 = out[centre_id]
                    var o: Rect2 = out[other_id]
                    var x := o.end.x + gap if o.get_center().x < c.get_center().x else o.position.x - gap - c.size.x
                    if x >= edge and x + c.size.x <= screen.x - edge:
                        c.position.x = x
                        out[centre_id] = c
                        moved = true
                        continue
                var mover: String = ids[j]
                var m: Rect2 = out[mover]
                var anchor: Rect2 = out[ids[i]]
                m.position.y = anchor.end.y + gap if m.get_center().y < screen.y * .5 else anchor.position.y - gap - m.size.y
                out[mover] = m
                moved = true
        if not moved: return
