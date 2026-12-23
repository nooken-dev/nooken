extends VBoxContainer
## The System editor and scoped desktop/shortcut pages share an island's draft.
## Build one page of controls at a time so palette size doesn't affect layout work.
const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Data := preload("res://ui/settings/stock_data.gd")
const Picker := preload("res://ui/settings/stock_color.gd")
const LayoutPicker := preload("res://desktop/layout_picker.gd")
const Rules := preload("res://world/character_rules.gd")
const WindowPreview := preload("res://ui/settings/window_preview.gd")
const WINDOW_GROUPS := {
    "Frame":["show_title_bar","show_border","border_width_px","corner_radius_px","border_color"],
    "Shadows":["show_shadow","shadow_quality","shadow_size_px","shadow_opacity"],
    "Tiling":["snap_windows","snap_distance_px","tile_gap_px","margin_px"]
}
const WINDOW_SECTIONS := {"desktop.layout":"Desktop layout", "desktop.windows":"Window sizing"}
const WINDOW_LABELS := {
    "show_title_bar":"Show title bar", "show_border":"Show border", "border_width_px":"Border width (px)",
    "corner_radius_px":"Corner radius (px)", "border_color":"Border color", "show_shadow":"Show shadow",
    "shadow_quality":"Shadow quality", "shadow_size_px":"Shadow size (px)", "shadow_opacity":"Shadow opacity",
    "snap_windows":"Snap windows", "snap_distance_px":"Snap distance (px)", "tile_gap_px":"Tile gap (px)",
    "margin_px":"Margin (px)", "default_window_layout":"Default window layout", "default_browser":"Default browser",
    "preferred_tile_size_px":"Preferred tile size (px)", "initial_split_fraction":"Initial split fraction",
    "agent_window_fraction":"Agent window fraction", "title_height_px":"Title height (px)",
    "max_title_height_px":"Max title height (px)", "resize_grip_px":"Resize grip (px)",
    "button_width_px":"Button width (px)", "button_inset_px":"Button inset (px)",
    "button_face_px":"Button face (px)", "button_gap_px":"Button gap (px)",
    "corner_radius_fraction":"Corner radius fraction", "title_text_px":"Title text size (px)",
    "button_icon_px":"Button icon size (px)",
}
const WINDOW_ENUM_LABELS := {
    "desktop.windows.shadow_quality": {"low":"Low", "medium":"Medium", "high":"High"},
    "desktop.layout.default_browser": {"system":"System default", "firefox":"Firefox", "chrome":"Chrome"},
}
const PAGE := 24

signal open_characters

var _game
var preview: WindowPreview
var preview_key := ""
var _data: Data
var _args := {}
var _scopes := []
var _paths := []
var _filtered := []
var _page := 0
var _search: LineEdit
var _scroll: ScrollContainer
var _rows: VBoxContainer
var _status: Label
var _paging: Label
var _apply: Button
var _reset: Button
var _reload: Button
var _prev: Button
var _next: Button
var _compact := false
var _dirty := {}
var _errors := {}
var _visible_rows := {}
var _palette: Picker
var _suggestion_popup: Picker.Popover
var _suggestions: VBoxContainer
var _suggestion_field: LineEdit
var _highlight := 0


func setup(game, args: Dictionary) -> void:
    _game = game
    _args = args
    _scopes = args.get("sections",[])
    U.separation(self,U.GAP)
    var search := U.row(self,U.SM)
    U.glyph(search,"find",U.ICON_MD,U.SOFT)
    _search = U.input(search,L10n.text("Find a field, value or file"),args.get("query",""),U.ACTION)
    _search.name = "StockSearch"
    _search.accessibility_name = L10n.text("Find a field, value or configuration file")
    U.interface_text(_search)
    _search.text_changed.connect(_filter)
    _reload = U.round_btn(search,"reload",L10n.text("Reload this island’s settings and discard the pending edits"),_load.bind(true),U.COMPACT)
    _reload.name = "StockReload"
    _reload.visible = false
    _status = U.wrap(U.txt(self,"",U.CAPTION,U.SOFT))
    _status.name = "StockStatus"
    _scroll = U.scroll(self)
    _scroll.name = "StockScroll"
    _rows = U.col(U.stretch(U.pad(_scroll,U.XS,U.XS)),U.MD)
    _rows.name = "StockResults"
    var footer := U.row(self,U.SM)
    _prev = U.round_btn(footer,"left",L10n.text("Previous page"),_turn.bind(-1),U.COMPACT)
    _prev.name = "StockPrevious"
    _paging = U.trim(U.txt(footer,"",U.CAPTION,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
    _next = U.round_btn(footer,"right",L10n.text("Next page"),_turn.bind(1),U.COMPACT)
    _next.name = "StockNext"
    var scope := "this section" if _scopes else "this island"
    _reset = U.round_btn(footer,"undo",L10n.text("Restore all defaults for ")+scope+L10n.text(" including filtered fields"),_reset_all,U.COMPACT)
    _reset.name = "StockResetAll"
    _apply = U.button(footer,L10n.text("Apply"),_save,U.PINE,U.WHITE,"check",U.TOOL)
    _apply.name = "StockApply"
    _apply.tooltip_text = L10n.text("Apply edited defaults to this island")
    _compact = size.x < U.px(U.LIMIT)+U.px(U.PICKER)
    resized.connect(_resize)
    _load()
    if args.has("scroll"): _restore_view.call_deferred()


func _open_rules() -> void:
    _args.query = _search.text
    _args.page = _page
    _args.scroll = _scroll.scroll_vertical
    open_characters.emit()


func _restore_view() -> void:
    var button := find_child("EditAgentRules",true,false) as Button
    if button: button.grab_focus()
    _scroll.scroll_vertical = _args.scroll
    _args.erase("scroll")


func _load(reload := false) -> void:
    if _game.has_meta("stock_draft"): _data = _game.get_meta("stock_draft")
    if reload or not _data or not _data.current_profile():
        if _game.has_meta("stock_draft"): _game.remove_meta("stock_draft")
        _data = Data.new()
        _data.load_profile()
        if not _data.problem: _game.set_meta("stock_draft",_data)
    _reload.visible = not _data.problem.is_empty()
    _paths = _data.selected(_scopes)
    var manager = _game.get("plugins")
    if _scopes.is_empty() and manager:
        var plugin_sections: Array = manager.settings_sections()
        _paths = _paths.filter(func(path: String): return _data.fields[path].section not in plugin_sections)
    if preview and _scopes[0]=="desktop.windows":
        var first: Array = []
        for group: Array in WINDOW_GROUPS.values():
            for key: String in group:
                var path := ("desktop.layout." if key in WINDOW_GROUPS.Tiling else "desktop.windows.")+key
                if path in _paths:
                    _paths.erase(path)
                    first.append(path)
        _paths = first+_paths
    _dirty.clear()
    for path: String in _paths:
        if _data.changed(path): _dirty[path] = true
    _filter(_search.text,_args.get("page",0))


func _filter(text: String, page := 0) -> void:
    var term := text.strip_edges().to_lower()
    _filtered = []
    for path: String in _paths:
        var field: Dictionary = _data.fields[path]
        if term.is_empty() or term in field.search or (_data.draft.has(path) and term in str(_data.draft[path]).to_lower()):
            _filtered.append(path)
    _page = clampi(page,0,maxi(0,ceili(_filtered.size()/float(PAGE))-1))
    _render()


func _resize() -> void:
    var compact := size.x < U.px(U.LIMIT)+U.px(U.PICKER)
    if compact == _compact or not _data: return
    _compact = compact
    _render.call_deferred(true)


func _turn(amount: int) -> void:
    _page += amount
    _render()


func _render(keep_scroll := false) -> void:
    if not is_inside_tree(): return
    _dismiss_suggestions()
    _close_picker()
    _errors.clear()
    _visible_rows.clear()
    U.clear(_rows)
    if not keep_scroll: _scroll.scroll_vertical = 0
    var start := _page*PAGE
    var finish := mini(start+PAGE,_filtered.size())
    _prev.disabled = start==0
    _next.disabled = finish==_filtered.size()
    _paging.text = "%d–%d / %d" % [start+1,finish,_filtered.size()] if finish else L10n.text("0 fields")
    _paging.tooltip_text = _paging.text
    if not finish: U.wrap(U.txt(_rows,L10n.text("No matching settings. Try a different field, file or value."),U.SMALL,U.SOFT))
    var section := ""
    var table: VBoxContainer
    for i in range(start,finish):
        var field: Dictionary = _data.fields[_filtered[i]]
        var group: String = field.section
        if preview:
            for name: String in WINDOW_GROUPS:
                if field.key in WINDOW_GROUPS[name]:
                    group = name
                    break
        if section != group:
            section = group
            table = U.col(U.sheet(_rows,U.WHITE,U.R_CARD,U.LG,U.MD),U.MD)
            var heading := U.row(table,U.SM)
            var title := L10n.text(WINDOW_SECTIONS.get(section, section)) if preview else section
            U.wrap(U.txt(heading,title,U.LEAD,U.PINE,U.HEAVY))
            U.trim(U.txt(heading,field.file,U.CAPTION,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_RIGHT))
        else:
            var divider := U.panel(table,U.DIVIDER,U.R_TRACK)
            U.min_height(divider,U.RULE)
        var row := U.col(table,U.SNUG)
        row.set_meta("stock_path",field.path)
        _visible_rows[field.path] = row
        _build_row(row,field)
    _summary()


func _field_label(field: Dictionary) -> String:
    return L10n.text(WINDOW_LABELS.get(field.key, field.key)) if preview else field.key


func _build_row(row: VBoxContainer, field: Dictionary) -> void:
    var title := U.row(row,U.SM)
    var name_group := U.row(title,U.SM)
    U.stretch(name_group)
    var caption := _field_label(field)
    var label := U.wrap(U.txt(name_group,caption,U.BODY,U.INK,U.HEAVY))
    # Keep the reset next to the last letter while allowing long keys to wrap.
    U.bind_appearance(label,^"custom_maximum_size:x",func():
        return ceilf(U.font(U.HEAVY).get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,U.px(U.BODY)).x))
    label.tooltip_text = field.path+("\n"+L10n.text(field.desc) if preview and field.desc else "")
    label.accessibility_name = caption if preview else field.path
    var reset := U.round_btn(name_group,"undo",L10n.text("Restore %s") % caption,_reset_field.bind(row,field),U.COMPACT,U.CLEAR,U.PINE)
    reset.name = "ResetField"
    reset.visible = _can_restore(field)
    var managed := _data.manual.has(field.path)
    if managed or _data.problem:
        var info := L10n.text("Overridden in %s") % Config.active().paths[-1].get_file() if managed else L10n.text("Editing unavailable")
        var read_only := U.wrap(U.txt(row,str(_data.value(field)),U.SMALL,U.PINE))
        U.interface_text(read_only)
        U.wrap(U.txt(row,info,U.CAPTION,U.SOFT))
    else:
        var separate: bool = field.kind in ["list","characters"] or (_compact and field.kind in ["rgb","color","string","enum"])
        var controls := U.row(row if separate else title,U.SM)
        var current: Variant = _data.value(field)
        match field.kind:
            "bool":
                var toggle := U.toggle(controls,caption,current,Callable())
                toggle.name = "StockToggle"
                toggle.pressed.connect(func():
                    var on := not bool(_data.value(field))
                    U.set_toggle(toggle,on)
                    _stage(row,field,on)
                )
            "enum": _dropdown(controls,row,field,current)
            "characters":
                var count := Rules.active(_game.db.settings).size()
                U.wrap(U.txt(controls,L10n.text("%d character rules") % count if count else L10n.text("Automatic appearance"),U.SMALL,U.SOFT))
                U.button(controls,L10n.text("Edit rules"),_open_rules,U.FOG,U.INK,"right",U.TOOL).name = "EditAgentRules"
            "color","rgb":
                var color: Variant = _data.resolved(field,current)
                var swatch_parent := title if _compact and field.kind=="rgb" else controls
                var button := Picker.swatch(swatch_parent,L10n.text("Pick color for %s") % caption,_pick.bind(row,field),
                        color if color is Color else Color.TRANSPARENT,U.ACTION)
                button.name = "ColorSwatch"
                if field.kind=="rgb":
                    if not separate: U.min_width(controls,U.LIMIT)
                    for j in 3:
                        var part := U.col(controls,U.XXS)
                        U.stretch(part)
                        U.txt(part,L10n.text("RGB")[j],U.CAPTION,U.SOFT,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
                        _field(part,row,field,current[j],j).name = "Channel"+"RGB"[j]
                else:
                    if not separate: U.min_width(controls,U.LIMIT)
                    _field(controls,row,field,current)
            "list": _list(controls,row,field,current)
            _:
                U.min_width(controls,U.NORMAL if field.kind=="number" else U.PICKER)
                var entry := _field(controls,row,field,current)
                if preview and field.kind=="number" and field.bounds:
                    var slider := HSlider.new()
                    slider.accessibility_name = caption
                    slider.min_value = field.bounds[0]
                    slider.max_value = field.bounds[1]
                    slider.step = .01 if slider.max_value<=1. else 1.
                    slider.value = current
                    U.style_slider(slider)
                    U.min_height(slider,U.DENSE)
                    row.add_child(slider)
                    slider.value_changed.connect(func(n: float):
                        entry.text = str(int(n)) if field.initial is int else str(n)
                        entry.text_changed.emit(entry.text))
                    entry.text_changed.connect(func(s: String):
                        if s.is_valid_float():slider.set_value_no_signal(s.to_float()))
    var error := U.wrap(U.txt(row,"",U.CAPTION,&"settings.destructive_text"))
    error.name = "FieldError"
    error.visible = false
    if field.desc and (not preview or not WINDOW_GROUPS.values().any(func(group):return field.key in group)):
        U.wrap(U.txt(row,L10n.text(field.desc),U.SMALL,U.SOFT,U.REGULAR))


func _dropdown(where: Control, row: Control, field: Dictionary, current: Variant) -> void:
    var control := U.dropdown(where,_field_label(field))
    control.name = "StockChoice_" + String(field.path).validate_node_name()
    U.interface_text(control)
    var indexed := Data.INDICES.has(field.path)
    var labels: Array = Data.INDICES.get(field.path,Data.CHOICES.get(field.path))
    for i in labels.size():
        var id: int = i-1 if field.path=="preferences.display.quality" else i
        var val: Variant = id if indexed else labels[i]
        var label: String = labels[i] if indexed else labels[i].capitalize()
        if field.path == "desktop.layout.default_window_layout":
            label = LayoutPicker.label(val)
        else:
            label = L10n.text(WINDOW_ENUM_LABELS.get(field.path, {}).get(val, label))
        control.add_item("%s · %s" % [val,label] if indexed else label)
        control.set_item_metadata(i,val)
        if current == val: control.select(i)
    control.item_selected.connect(func(i: int): _stage(row,field,control.get_item_metadata(i)))


func _list(where: Control, row: Control, field: Dictionary, items: Array) -> void:
    var rates: bool = field.path=="media.playback.rates"
    var movable: bool = rates or field.initial.is_empty() or field.initial[0] is String
    var count := 1 if _compact and movable else (2 if _compact or movable else 3)
    var grid := U.grid(where,mini(count,maxi(1,items.size())),U.SM)
    U.stretch(grid)
    for i in items.size():
        var cell := U.row(grid,U.XS)
        U.stretch(cell)
        U.txt(cell,str(i+1),U.CAPTION,U.SOFT)
        _field(cell,row,field,items[i],i)
        if movable:
            var remove := U.round_btn(cell,"minus",L10n.text("Remove item %d") % (i+1),_change_list.bind(row,field,i),U.COMPACT)
            remove.disabled = rates and items.size()==1
    if movable:
        var add := U.button(grid,L10n.text("Add item"),_change_list.bind(row,field,-1),U.FOG,U.INK,"plus",U.COMPACT)
        add.name = "StockAdd"
        if field.section=="preferences.hud_shortcuts": add.disabled = items.size()>=(16 if field.key=="top" else 24)
        if rates: add.disabled = items.size()>=16


func _change_list(row: Control, field: Dictionary, index: int) -> void:
    var items: Array = _data.value(field).duplicate()
    if index>=0: items.remove_at(index)
    elif field.path=="media.playback.rates":
        for quarter in range(1,49):
            var number := quarter/16.
            if number>=.25 and not number in items:
                items.append(number)
                break
    else:
        items.append("")
    _stage(row,field,items)
    _refresh_row(row,field)
    if index<0:
        var controls := row.find_children("*","LineEdit",true,false)
        if controls: _focus.call_deferred(controls.back())


func _focus(control: Control, reveal := true) -> void:
    if is_instance_valid(control) and control.is_inside_tree():
        control.grab_focus()
        if reveal: _scroll.ensure_control_visible(control)


func _field(parent: Control, row: Control, field: Dictionary, val: Variant, index := -1) -> LineEdit:
    var number := val is int or val is float
    var control := U.input(parent,"",str(val),U.TOOL)
    control.name = "StockValue"
    control.accessibility_name = _field_label(field)+(L10n.text(" item %d") % (index+1) if index>=0 else "")
    control.clear_button_enabled = false
    U.type_size(control,U.SMALL)
    U.interface_text(control)
    control.select_all_on_focus = true
    if number:
        control.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER if val is int else LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
        control.alignment = HORIZONTAL_ALIGNMENT_RIGHT
    if field.kind=="color" and _data.variable_allowed(field):
        control.tooltip_text = L10n.text("Type $ for a color variable, or enter #RRGGBB or #RRGGBBAA")
        control.set_meta("stock_path",field.path)
        control.gui_input.connect(_key.bind(control))
    control.text_changed.connect(_edited.bind(control,row,field,index))
    return control


func _edited(text: String, control: LineEdit, row: Control, field: Dictionary, index: int) -> void:
    var val: Variant = text
    var current: Variant = _data.value(field)
    var exemplar: Variant = current[index] if index>=0 else current
    var reason := ""
    if exemplar is float or exemplar is int:
        reason = _data.verify_number(field,text,exemplar)
        if not reason:
            if exemplar is int: val = text.to_int()
            else: val = text.to_float()
            if field.path=="media.playback.rates" and (val < .25 or val > 3. or (val != exemplar and val in current)):
                reason = L10n.text("Use distinct rates from 0.25 to 3.")
    elif field.kind=="color":
        val = text.strip_edges()
        if val.begins_with("$") and _data.variable_allowed(field):
            _suggest(control,field,val)
        elif control == _suggestion_field: _dismiss_suggestions()
        if _data.resolved(field,val)==null:
            reason = L10n.text("Choose a valid variable.") if val.begins_with("$") else L10n.text("Enter #RRGGBB or #RRGGBBAA.")
    if reason:
        _errors[control] = reason
    else:
        _errors.erase(control)
        if index>=0:
            var items: Array = current.duplicate()
            items[index] = val
            val = items
        _stage(row,field,val)
    var issue := row.get_node("FieldError") as Label
    issue.text = ""
    for input: LineEdit in _errors:
        if row.is_ancestor_of(input): issue.text = _errors[input]
    issue.visible = not issue.text.is_empty() and not _suggestions
    _summary()


func _stage(row: Control, field: Dictionary, next: Variant) -> void:
    _data.staged(field,next)
    if preview:preview_key = field.key
    if _data.changed(field.path): _dirty[field.path] = true
    else: _dirty.erase(field.path)
    row.find_child("ResetField",true,false).visible = _can_restore(field)
    if field.kind in ["color","rgb"]:
        for path: String in _visible_rows:
            var entry: Dictionary = _data.fields[path]
            if entry.kind not in ["color","rgb"]: continue
            var swatch := _visible_rows[path].find_child("Chip",true,false) as Picker.Swatch
            var update: Variant = _data.resolved(entry,_data.value(entry))
            if swatch and update is Color: swatch.color = update
    _summary()


func _can_restore(field: Dictionary) -> bool:
    return not _data.problem and not _data.manual.has(field.path) and _data.value(field) != field.initial


func _reset_field(row: Control, field: Dictionary) -> void:
    _stage(row,field,field.initial)
    _refresh_row(row,field)


func _refresh_row(row: Control, field: Dictionary) -> void:
    _dismiss_suggestions()
    for input: LineEdit in _errors.keys():
        if row.is_ancestor_of(input): _errors.erase(input)
    U.clear(row)
    _build_row(row,field)
    _summary()


func _reset_all() -> void:
    for path: String in _paths:
        if _data.manual.has(path): continue
        _data.draft.erase(path)
        if _data.changed(path): _dirty[path] = true
        else: _dirty.erase(path)
    _render(true)


func _summary() -> void:
    if preview:preview.reflect(_data,preview_key)
    _apply.disabled = _dirty.is_empty() or not _errors.is_empty() or not _data.problem.is_empty()
    _reset.disabled = not _data.draft.keys().any(func(path: String):
        return path in _paths and _can_restore(_data.fields[path]))
    if _data.problem: _status.text = _data.problem
    elif is_instance_valid(_suggestions): _status.text = L10n.text("Pick a color variable with ↑ or ↓ and Enter.")
    elif _errors: _status.text = L10n.text("Check the highlighted value before applying.")
    elif _dirty: _status.text = L10n.text("%d pending · Apply changes only to this island.") % _dirty.size()
    elif Config.flag("profile","override_saved_preferences",false):
        _status.text = L10n.text("Island defaults · TOML overrides saved choices for managed preferences.")
    else: _status.text = L10n.text("Island defaults · Saved preferences and manual overrides take priority.")


func _save() -> void:
    if _apply.disabled: return
    var problem := _data.apply_fields(_dirty.keys())
    if problem:
        _status.text = problem
        _reload.visible = true
        return
    _dirty.clear()
    _render(true)
    _status.text = L10n.text("Applied to this island. Some settings take effect on reopening.")


func _close_picker() -> void:
    if is_instance_valid(_palette):
        _palette.close()
        _palette = null


func _pick(row: Control, field: Dictionary) -> void:
    _dismiss_suggestions()
    if is_instance_valid(_palette):
        _close_picker()
        return
    var current: Variant = _data.value(field)
    var color: Variant = _data.resolved(field,current)
    if not color is Color: return
    _palette = Picker.new()
    _palette.name = "StockColor"
    var swatch := row.find_child("ColorSwatch",true,false) as Button
    _palette.present(self,swatch,field.key,current,color)
    _palette.picked.connect(func(val: Variant):
        _close_picker()
        _stage(row,field,val)
        _refresh_row(row,field)
        _focus.call_deferred(row.find_child("ColorSwatch",true,false),false)
    )
    _palette.dismissed.connect(func():
        _close_picker()
        _focus.call_deferred(swatch,false)
    )


func _suggest(control: LineEdit, field: Dictionary, raw: String) -> void:
    _dismiss_suggestions()
    var needle := raw.substr(1).to_lower()
    var matches := []
    for key in _data.names:
        if needle and not needle in key: continue
        var color: Variant = _data.resolved(field,"$"+key)
        if not color is Color: continue
        matches.append([key,color])
        if matches.size()>=6: break
    if not matches: return
    _suggestion_popup = Picker.Popover.new()
    _suggestions = U.col(null,U.SM)
    _suggestion_popup.open(self,control,_suggestions,false)
    _suggestion_field = control
    _highlight = 0
    for match_item: Array in matches:
        var variable := "$"+str(match_item[0])
        var choice := U.button(_suggestions,variable,_choose.bind(variable),U.FOG,U.INK,"",U.COMPACT)
        choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
        choice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        choice.tooltip_text = variable
        U.interface_text(choice)
        choice.set_meta("variable",variable)
        U.bind_appearance(choice,^"icon",Picker.Swatch.disc.bind(match_item[1]))
    _focus_option(0)


func _focus_option(change: int) -> void:
    _highlight = posmod(_highlight+change,_suggestions.get_child_count())
    for option: Button in _suggestions.get_children():
        U.set_choice(option,option.get_index()==_highlight,false)
    if change: _suggestion_popup.clip.ensure_control_visible(_suggestions.get_child(_highlight))


func _choose(variable: String) -> void:
    var control := _suggestion_field
    control.text = variable
    control.text_changed.emit(variable)
    _dismiss_suggestions()
    control.grab_focus()
    control.caret_column = variable.length()
    _summary()


func _dismiss_suggestions() -> void:
    if is_instance_valid(_suggestions):
        if _errors.has(_suggestion_field):
            var row: Control = _visible_rows[_suggestion_field.get_meta("stock_path")]
            row.get_node("FieldError").show()
        _suggestion_popup.close()
        _suggestion_popup = null
    _suggestions = null
    _suggestion_field = null


func _input(event: InputEvent) -> void:
    if not is_visible_in_tree(): return
    if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
        if is_instance_valid(_suggestions):
            var control := _suggestion_field
            var field: Dictionary = _data.fields[control.get_meta("stock_path")]
            control.text = _data.value(field)
            _errors.erase(control)
            _dismiss_suggestions()
            control.grab_focus()
            _summary()
        elif is_instance_valid(_palette):
            _palette.dismissed.emit()
        else: return
        get_viewport().set_input_as_handled()
    elif event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
        if not is_instance_valid(_suggestions): return
        if _suggestion_popup.panel.get_global_rect().has_point(event.position) or _suggestion_field.get_global_rect().has_point(event.position): return
        _dismiss_suggestions()
        _summary()


func _key(event: InputEvent, control: LineEdit) -> void:
    if not event is InputEventKey or not event.pressed: return
    if event.unicode==36:
        control.select_all()
        return
    if not _suggestions or _suggestion_field!=control: return
    match event.keycode:
        KEY_UP: _focus_option(-1)
        KEY_DOWN: _focus_option(1)
        KEY_ENTER,KEY_KP_ENTER: _choose(_suggestions.get_child(_highlight).get_meta("variable"))
        KEY_ESCAPE: _dismiss_suggestions()
        _: return
    control.accept_event()
