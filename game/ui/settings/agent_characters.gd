extends VBoxContainer
## Settings for the cast of working agents. Edits are saved as one profile preference.
signal editing_changed(enabled: bool)

const U := preload("res://ui/paint.gd")
const Rules := preload("res://world/character_rules.gd")
const Appearance := preload("res://world/worker_appearance.gd")
const Config := preload("res://config/game_config.gd")
const PORTRAITS := {
    "fox":preload("res://world/people/portraits/fox.webp"),
    "owl":preload("res://world/people/portraits/owl.webp"),
    "axolotl":preload("res://world/people/portraits/axolotl.webp"),
    "red_panda":preload("res://world/people/portraits/red_panda.webp"),
    "rabbit":preload("res://world/people/portraits/rabbit.webp"),
    "otter":preload("res://world/people/portraits/otter.webp"),
    "puffin":preload("res://world/people/portraits/puffin.webp"),
}

var _game
var _editing := false
var _original := []
var _return_focus := ""
var _selected: Array[String] = []
var _app: OptionButton
var _model: OptionButton
var _runtime: OptionButton
var _manual: LineEdit
var _manual_field: VBoxContainer
var _managed: Label
var _error: Label
var _save: Button
var _remove: Button
var _preview: Button
var _sample: HBoxContainer


func setup(game, target: Dictionary) -> void:
    _game = game
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.separation(self,U.MD)
    Config.watch(self,[Rules.SECTION,"profile"],_refresh)
    if target and Rules.APPS.has(target.app) and not Rules.managed():
        _open_target(target)
    else:
        _show_rules()


func cancel_edit() -> bool:
    if not _editing: return false
    _show_rules(_return_focus)
    return true


func _label(parent: Control, words: String, size := U.SMALL, role := U.INK) -> Label:
    var label := U.txt(parent,words,size,role)
    return U.wrap(label)


func _action(parent: Control, id: String, title: String, run: Callable, icon := "", fill := U.FACE,
        ink := U.INK) -> Button:
    var button := U.button(parent,title,run,fill,ink,icon,U.TOOL)
    button.name = id
    return button


func _show_rules(focus := "") -> void:
    _editing = false
    editing_changed.emit(false)
    U.clear(self)
    var intro := U.col(self,U.SNUG)
    _portraits(intro,Rules.CHARACTERS.keys(),true)
    U.txt(intro,L10n.text("Meet the crew"),U.LEAD,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    var subtitle := _label(intro,L10n.text("Choose who arrives for each app, model or runtime. Workers without a matching rule get an automatic appearance."),U.SMALL,U.SOFT)
    subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    var panel := U.col(U.sheet(self,U.WHITE,U.R_CARD,U.LG,U.LG),U.MD)
    U.txt(panel,L10n.text("Character rules"),U.LEAD,U.HEADING_INK,U.HEAVY)
    var locked := Rules.managed()
    var rules := Rules.active(_game.db.settings)
    if rules.is_empty(): _label(panel,L10n.text("Automatic appearance"),U.SMALL,U.SOFT)
    for i in rules.size(): _rule_row(panel,rules[i],i,locked)
    var add := _action(panel,"AddCharacterRule",L10n.text("Add rule"),_edit.bind({},{},"AddCharacterRule"),"plus",U.ACTIVE,U.ACTIVE_INK)
    add.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    add.disabled = locked
    if locked: _label(self,L10n.text("Character rules are managed in the game configuration."),U.SMALL,U.SOFT)
    _label(self,L10n.text("Rules with a matching model take priority over runtime-only rules. Changes apply when new workers arrive."),U.SMALL,U.SOFT)
    var control := find_child(focus,true,false) as Control if focus else null
    if control and not (control is Button and control.disabled): control.grab_focus.call_deferred()


func _portraits(parent: Control, kinds: Array, large := false) -> void:
    var band := Control.new()
    band.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(band)
    U.min_height(band,U.TILE_MD if large else U.HERO)
    if not large: U.min_width(band,U.ROW_LG)
    for kind: String in kinds:
        U.texture(band,PORTRAITS[kind],0.)
    # Portrait artwork overlaps at the shoulders. Keep each face visible as
    # the card narrows or the number of characters in a rule changes.
    band.resized.connect(func():
        var count := band.get_child_count()
        var stride := .82 if large else .48
        var extent := 1. + stride*(count-1)
        var side := minf(band.size.x/extent,band.size.y*.91)
        var origin := (band.size.x-side*extent)*.5
        for i in count:
            var child := band.get_child(i) as TextureRect
            child.size = Vector2.ONE*side
            child.position = Vector2(origin+i*stride*side,(band.size.y-side)*(1-i%2)))


func _rule_row(parent: VBoxContainer, rule: Dictionary, index: int, locked: bool) -> void:
    var id := "EditCharacterRule%d" % index
    var title: String = rule.model if rule.model else L10n.text("Any model")
    var card := U.sheet(parent,U.PAPER,U.R_CONTROL,0,0)
    var edit := U.button(card,"",_edit.bind(rule,rule,id),U.CLEAR,U.INK,"",U.ROW_SM)
    edit.name = id
    edit.size_flags_vertical = Control.SIZE_FILL
    edit.accessibility_name = L10n.text("Edit %s on %s") % [title,Rules.APPS[rule.app]]
    edit.disabled = locked
    var row := U.row(U.pad(card,U.MD,U.MD),U.MD)
    _portraits(row,rule.characters.slice(0,3))
    var details := U.col(row,U.XXS)
    U.stretch(details)
    U.interface_text(_label(details,title,U.BODY))
    var runtime := Appearance.harness_name(rule.runtime) if rule.runtime else "Any runtime"
    _label(details,Rules.APPS[rule.app] + " · " + runtime,U.SMALL,U.SOFT)
    var names := PackedStringArray()
    for kind: String in rule.characters: names.append(Rules.CHARACTERS[kind])
    _label(details,", ".join(names),U.SMALL,U.SOFT)
    U.glyph(row,"lock" if locked else "right",U.ICON_MD,U.INK)


func _open_target(target: Dictionary) -> void:
    var rule := Rules.match_rule(Rules.active(_game.db.settings),target)
    if rule and rule.model == target.model:
        _edit(rule,rule,"AddCharacterRule")
    else:
        _edit({},target,"AddCharacterRule")


func _edit(rule: Dictionary, target: Dictionary, return_focus: String) -> void:
    if Rules.managed(): return
    _editing = true
    editing_changed.emit(true)
    _original = Rules.key(rule) if rule else []
    _return_focus = return_focus
    _selected.assign(rule.get("characters",[]))
    U.clear(self)
    var fields := U.col(U.sheet(self,U.WHITE,U.R_CARD,U.LG,U.LG),U.MD)
    U.txt(fields,L10n.text("Edit rule") if rule else L10n.text("Add rule"),U.LEAD,U.HEADING_INK,U.HEAVY)
    _managed = _label(fields,L10n.text("Character rules are managed in the game configuration."),U.SMALL,U.SOFT)
    _app = _picker(fields,"CharacterApp",L10n.text("Agent app"))
    for id: String in Rules.APPS:
        _option(_app,Rules.APPS[id],id)
    _app.select(Rules.APPS.keys().find(target.get("app","t3")))
    _model = _picker(fields,"CharacterModel",L10n.text("Model"))
    _manual_field = U.col(fields,U.XS)
    _label(_manual_field,L10n.text("Full model ID"))
    _manual = U.input(_manual_field,"provider/model-id","",U.TOOL) # l10n: verbatim model identifier format
    _manual.name = "CharacterModelID"
    _manual.accessibility_name = L10n.text("Full model ID")
    U.interface_text(_manual)
    _manual.max_length = 128
    _runtime = _picker(fields,"CharacterRuntime",L10n.text("Runtime"))
    _app.item_selected.connect(func(_index: int): _target_options(null,""))
    _model.item_selected.connect(func(_index: int): _update_form())
    _runtime.item_selected.connect(func(_index: int): _update_form())
    _manual.text_changed.connect(func(_value: String): _update_form())

    U.txt(self,L10n.text("Characters"),U.LEAD,U.INK,U.HEAVY)
    _label(self,L10n.text("Choose one or more. New workers favor characters that are free."),U.SMALL,U.SOFT)
    var gallery := U.grid(self,4,U.MD)
    for kind: String in Rules.CHARACTERS: _tile(gallery,kind)
    gallery.resized.connect(func():
        gallery.columns = clampi(floori((gallery.size.x+U.px(U.MD))/(U.px(U.TILE_MD)+U.px(U.MD))),1,4))
    var sample_line := U.row(self,U.SM)
    _sample = U.row(sample_line,U.SM)
    U.stretch(_sample)
    _preview = _action(sample_line,"PreviewCharacterPick",L10n.text("Preview pick"),_preview_pick,"eye")
    _error = _label(self,"",U.SMALL,&"settings.destructive_text")
    var actions := _flow(self,U.SM)
    _remove = _action(actions,"RemoveCharacterRule",L10n.text("Remove rule"),_commit.bind(true),"trash",U.DANGER_FILL,U.ACTIVE_INK)
    _remove.visible = not _original.is_empty()
    _action(actions,"CancelCharacterRule",L10n.text("Cancel"),cancel_edit,"",U.CANCEL_FILL,U.INK)
    _save = _action(actions,"SaveCharacterRule",L10n.text("Save rule"),_commit.bind(false),"check",U.ACTIVE,U.ACTIVE_INK)
    _target_options(target.get("model"),rule.get("runtime",""))
    _app.grab_focus.call_deferred()


func _flow(parent: Control, gap: StringName) -> HFlowContainer:
    var flow := HFlowContainer.new()
    flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.separation(flow,gap,&"h_separation")
    U.separation(flow,gap,&"v_separation")
    parent.add_child(flow)
    return flow


func _picker(parent: Control, id: String, title: String) -> OptionButton:
    var field := U.row(parent,U.SM)
    U.wrap(U.txt(field,title,U.BODY,U.INK,U.HEAVY))
    var dropdown := U.dropdown(field,title)
    dropdown.name = id
    U.interface_text(dropdown)
    return dropdown


func _option(field: OptionButton, text: String, value: Variant) -> void:
    field.add_item(text)
    field.set_item_metadata(field.item_count-1,value)
    field.set_item_tooltip(field.item_count-1,text)


func _target_options(model: Variant, runtime: String) -> void:
    var app: String = _app.get_selected_metadata()
    var observed: Dictionary = _game.modules.crew.observed_characters.get(app,{})
    var models: Array = observed.get("models",{}).keys()
    var runtimes: Array = Rules.RUNTIMES.get(app,[app]).duplicate()
    for id: String in observed.get("runtimes",{}):
        if id not in runtimes: runtimes.append(id)
    for rule: Dictionary in Rules.active(_game.db.settings):
        if rule.app != app: continue
        if rule.model and rule.model not in models: models.append(rule.model)
        if rule.runtime and rule.runtime not in runtimes: runtimes.append(rule.runtime)
    if model and model not in models: models.append(model)
    models.sort()
    _model.clear()
    _option(_model,L10n.text("Choose a model"),null)
    _model.set_item_disabled(0,true)
    _option(_model,L10n.text("Any model"),"")
    for id: String in models: _option(_model,id,id)
    _option(_model,L10n.text("Enter model ID…"),true)
    _model.select(0 if model == null else (1 if model == "" else models.find(model)+2))
    _manual.clear()
    _runtime.clear()
    _option(_runtime,L10n.text("Any runtime"),"")
    for id: String in runtimes: _option(_runtime,Appearance.harness_name(id),id)
    _runtime.select(runtimes.find(runtime)+1)
    _update_form()


func _tile(parent: Control, kind: String) -> void:
    var card := U.sheet(parent,U.CLEAR,U.R_SMALL,0,0)
    U.stretch(card)
    var tile := U.button(card,"",Callable(),U.FACE,U.INK,"",U.TILE_MD)
    tile.name = "Character_" + kind
    tile.size_flags_vertical = Control.SIZE_FILL
    var content := U.col(U.pad(card,U.SM,U.XS),U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.texture(content,PORTRAITS[kind],U.EMBLEM)
    var title := _label(content,Rules.CHARACTERS[kind],U.SMALL)
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _set_tile(tile,title,kind)
    tile.pressed.connect(func():
        if kind in _selected: _selected.erase(kind)
        else: _selected.append(kind)
        _set_tile(tile,title,kind)
        U.clear(_sample)
        _update_form())


func _set_tile(tile: Button, title: Label, kind: String) -> void:
    var selected := kind in _selected
    U.set_choice(tile,selected)
    U.font_color(title,U.ACTIVE_INK if selected else U.INK)
    tile.accessibility_name = Rules.CHARACTERS[kind] + (L10n.text(", selected") if selected else "")


func _preview_pick() -> void:
    if _selected.is_empty(): return
    U.clear(_sample)
    var kind: String = _selected.pick_random()
    U.texture(_sample,PORTRAITS[kind],U.ICON_XL)
    _label(_sample,Rules.CHARACTERS[kind])


func _refresh() -> void:
    if _editing: _update_form()
    else: _show_rules()


func _update_form() -> void:
    var model: Variant = _model.get_selected_metadata()
    var locked := Rules.managed()
    _managed.visible = locked
    _manual_field.visible = model is bool
    _preview.disabled = _selected.is_empty()
    if _sample.get_child_count() == 0:
        _label(_sample,L10n.text("Select a character") if _selected.is_empty() else L10n.text("%d selected") % _selected.size(),U.SMALL,U.SOFT)
    _save.disabled = locked or _selected.is_empty() or model == null or (model is bool and _manual.text.strip_edges().is_empty())
    _remove.disabled = locked
    _error.hide()


func _commit(removing: bool) -> void:
    if Rules.managed(): return
    var rules := Rules.active(_game.db.settings)
    var index := -1
    for i in rules.size():
        if Rules.key(rules[i]) == _original:
            index = i
            break
    if removing:
        if index < 0: return
        rules.remove_at(index)
    else:
        if _save.disabled: return
        var model: Variant = _model.get_selected_metadata()
        if model is bool:
            model = Appearance.identifier(_manual.text)
            if not model:
                _show_error(L10n.text("Enter a model ID as reported by the app."))
                return
        var rule := {"app":_app.get_selected_metadata(),"model":model,
            "runtime":_runtime.get_selected_metadata(),"characters":_selected.duplicate()}
        var id := Rules.key(rule)
        for i in rules.size():
            if i != index and Rules.key(rules[i]) == id:
                _show_error(L10n.text("This app, model and runtime already have a rule. Edit that rule to change its characters."))
                return
        if index >= 0: rules[index] = rule
        else:
            index = rules.size()
            rules.append(rule)
    var saved: Dictionary = _game.db.settings.duplicate()
    saved[Rules.KEY] = rules
    if not _game.db.persist("settings",saved):
        _show_error(L10n.text("Couldn’t save character rules. Try again."))
        return
    _game.db.settings[Rules.KEY] = rules
    _show_rules("AddCharacterRule" if removing else "EditCharacterRule%d" % index)


func _show_error(message: String) -> void:
    _error.text = message
    _error.show()
