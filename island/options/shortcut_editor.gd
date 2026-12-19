extends RefCounted
## The editor also opens from Settings, so neither corner needs a permanent button.
const U := preload("res://ui/paint.gd")
const LABELS := {"top":"Top right","bottom":"Bottom right"}
const PAGE := 16
const RED := &"settings.destructive_text"
var options
var hud
var _corner := "top"
var _page := 0
var _tabs: HBoxContainer
var _scroll: ScrollContainer
var _pins: VBoxContainer
var _query: LineEdit
var _grid: GridContainer
var _heading: Label
var _pages: HBoxContainer
var _clear: Button
var _count: Label


func setup(owner) -> void:
    options = owner
    hud = options.ui.shortcuts


func draw(args: Dictionary) -> void:
    _corner = "bottom" if args.get("corner") == "bottom" else "top"
    _page = 0
    var box: VBoxContainer = options._page("HUD shortcuts",
        "Choose a corner and add shortcuts. Right-click any shortcut on the island to edit it.", "grid", 1060, 716)
    var body := U.row(box,14)
    U.stretch(body,true)
    var left := U.sheet(body,U.WHITE,23,16,15,0)
    left.custom_minimum_size.x = 404
    var list := U.col(left,12)
    _tabs = U.row(list,6)
    _scroll = U.scroll(list)
    _pins = U.col(_scroll,6)
    U.stretch(_pins)
    var summary := U.row(list,8)
    _count = U.txt(summary,"",16,U.SOFT,760)
    U.gap(summary)
    _clear = U.button(summary,"Clear corner",_clear_corner,U.FOG,RED,"minus",39,12,16,16)
    _clear.name = "HudClearCorner"
    var right := U.stretch(U.sheet(body,U.WHITE,23,16,15,0))
    var library := U.col(right,10)
    var title := U.row(library,8)
    _heading = U.txt(title,"",22,U.DARK,940)
    U.gap(title)
    _pages = U.row(title,8,BoxContainer.ALIGNMENT_END)
    _query = U.input(library,"Search shortcuts and apps")
    _query.name = "FindHudShortcut"
    _query.text_changed.connect(_search)
    _grid = U.grid(library,4,8)
    var footer := U.row(box,10)
    U.button(footer,"Restore defaults",_reset,U.FOG,U.INK,"undo",46,14,17,17).name = "HudDefaults"
    U.button(footer,"Remove all",_clear_all,U.FOG,RED,"trash",46,14,17,17).name = "HudClearAll"
    U.button(footer,"HUD animation",options.app.open.bind("hud_animation"),U.FOG,U.PINE,"play",46,14,17,17).name = "OpenHudAnimation"
    U.gap(footer)
    options._switch(footer,"fps","Show frame rate","Display frames per second below the top shortcuts.")
    U.gap(footer,12)
    U.button(footer,"Done",options.app.close_all,U.PINE,U.WHITE,"check",48,22,19).name = "HudDone"
    refresh(args.get("shortcut",""))


func refresh(focus := "") -> void:
    U.clear(_tabs)
    for corner: String in LABELS:
        var active := corner == _corner
        var tab := U.button(_tabs,LABELS[corner],_select.bind(corner),U.PINE if active else U.FOG,
            U.WHITE if active else U.INK,"",44,12,16,18)
        U.stretch(tab)
        tab.name = "HudTab_" + corner
        tab.accessibility_name = tab.text + (" selected" if active else "")
    var ids: Array = hud.pins[_corner]
    update_clear_button()
    _count.text = "%d of %d shortcuts" % [ids.size(),hud.capacity(_corner)]
    var scroll := _scroll.scroll_vertical
    U.clear(_pins)
    if ids.is_empty():
        U.gap(_pins,1,92)
        var icon := U.glyph(_pins,"plus",38,U.TEAL)
        icon.size_flags_horizontal = U.MID
        U.txt(_pins,"This corner is empty",20,U.INK,880,HORIZONTAL_ALIGNMENT_CENTER)
        U.txt(_pins,"Add a shortcut or leave it clear.",16,U.SOFT,730,HORIZONTAL_ALIGNMENT_CENTER)
    for i in ids.size():
        var id: String = ids[i]
        var entry: Array = hud.actions[id]
        var tile := U.sheet(_pins,U.MINT if id == focus else U.PAPER,17,10,7,0)
        var row := U.row(tile,7)
        U.texture(row,options.ui.badge(entry[1]),39)
        var label := U.trim(U.txt(row,entry[0],17,U.INK,850))
        label.tooltip_text = entry[0]
        var up := U.round_btn(row,"up","Move earlier",_shift.bind(id,-1),34,U.WHITE,U.PINE)
        up.name = "HudEarlier_" + id
        up.disabled = i == 0
        var down := U.round_btn(row,"down","Move later",_shift.bind(id,1),34,U.WHITE,U.PINE)
        down.name = "HudLater_" + id
        down.disabled = i + 1 == ids.size()
        U.round_btn(row,"close","Remove " + entry[0],_remove.bind(id),34,U.WHITE,RED).name = "HudRemove_" + id
        if id == focus: _scroll.ensure_control_visible.call_deferred(tile)
    if not focus: _scroll.set_deferred("scroll_vertical",scroll)
    _catalog()


func _catalog() -> void:
    U.clear(_grid)
    U.clear(_pages)
    _heading.text = "Add to " + LABELS[_corner].to_lower()
    var ids: Array = hud.pins[_corner]
    var other: Array = hud.pins.bottom if _corner == "top" else hud.pins.top
    var query := _query.text.strip_edges()
    var choices := []
    for id: String in hud.actions:
        if id in ids: continue
        var title: String = hud.actions[id][0]
        if query.is_empty() or title.containsn(query) or id.containsn(query): choices.append(id)
    if choices.is_empty():
        U.txt(_grid,"No matches",17,U.SOFT)
        return
    _page = clampi(_page,0,ceili(float(choices.size()) / PAGE) - 1)
    var first := _page * PAGE
    if choices.size() > PAGE:
        U.round_btn(_pages,"left","Previous",_turn.bind(-1),35,U.FOG,U.PINE).disabled = first == 0
        U.txt(_pages,"%d / %d" % [_page+1,ceili(float(choices.size()) / PAGE)],16,U.SOFT)
        U.round_btn(_pages,"right","Next",_turn.bind(1),35,U.FOG,U.PINE).disabled = first + PAGE >= choices.size()
    for i in range(first,mini(first+PAGE,choices.size())):
        var id: String = choices[i]
        var entry: Array = hud.actions[id]
        var move := id in other
        var card := U.button(_grid,"",_add.bind(id),U.FOG if move else U.PAPER,U.PINE,"",89,0,17)
        U.stretch(card)
        card.name = "HudAdd_" + id
        card.tooltip_text = ("Move " if move else "Add ") + entry[0] + " to " + LABELS[_corner].to_lower()
        card.accessibility_name = card.tooltip_text
        card.disabled = ids.size() >= hud.capacity(_corner)
        if card.disabled: card.tooltip_text = "Remove a shortcut to make room."
        var content := U.col(card,3,BoxContainer.ALIGNMENT_CENTER)
        U.fill(content,5)
        U.texture(content,options.ui.badge(entry[1]),43).size_flags_horizontal = U.MID
        var font_size := 13 if str(entry[0]).length() > 14 else 15
        U.trim(U.txt(content,entry[0],font_size,U.INK,840,HORIZONTAL_ALIGNMENT_CENTER))
        var mark := ("up" if _corner == "top" else "down") if move else "plus"
        U.anchor(U.glyph(card,mark,17,U.PINE),Control.PRESET_TOP_RIGHT,Vector2(17,17),Vector2(-7,7))


func _turn(step: int) -> void:
    _page += step
    _catalog()


func _search(_text: String) -> void:
    _page = 0
    _catalog()


func _select(corner: String) -> void:
    _corner = corner
    options.app.args.corner = corner
    _page = 0
    _scroll.scroll_vertical = 0
    _query.clear()
    refresh()


func _add(id: String) -> void:
    if hud.pins[_corner].size() >= hud.capacity(_corner): return
    hud.pins.top.erase(id)
    hud.pins.bottom.erase(id)
    hud.pins[_corner].append(id)
    _query.clear()
    hud.save()
    refresh(id)


func _remove(id: String) -> void:
    hud.pins[_corner].erase(id)
    hud.save()
    refresh()


func _shift(id: String, delta: int) -> void:
    var ids: Array = hud.pins[_corner]
    var target := ids.find(id) + delta
    if target < 0 or target >= ids.size(): return
    ids.erase(id)
    ids.insert(target,id)
    hud.save()
    refresh(id)


func update_clear_button() -> void:
    _clear.disabled = hud.pins[_corner].is_empty() and not (_corner == "top" and options._fps.visible)


func _clear_corner() -> void:
    hud.pins[_corner].clear()
    if _corner == "top": options.set_frame_rate_visible(false)
    hud.save()
    refresh()


func _clear_all() -> void:
    hud.pins = {"top":[], "bottom":[]}
    options.set_frame_rate_visible(false)
    hud.save()
    refresh()


func _reset() -> void:
    hud.pins = hud.defaults()
    options.set_frame_rate_visible(false)
    hud.save()
    _select("top")
