extends VBoxContainer
## Settings for the cast of working agents. Edits are saved as one profile preference.
const U := preload("res://ui/paint.gd")
const Rules := preload("res://world/character_rules.gd")
const Appearance := preload("res://world/worker_appearance.gd")
const Config := preload("res://config/game_config.gd")
const PORTRAITS := {
    "fox":preload("res://people/portraits/fox.webp"),
    "owl":preload("res://people/portraits/owl.webp"),
    "axolotl":preload("res://people/portraits/axolotl.webp"),
    "red_panda":preload("res://people/portraits/red_panda.webp"),
    "rabbit":preload("res://people/portraits/rabbit.webp"),
    "otter":preload("res://people/portraits/otter.webp"),
    "puffin":preload("res://people/portraits/puffin.webp"),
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
    U.interface_text(label)
    return U.wrap(label)


func _action(parent: Control, id: String, title: String, run: Callable, icon := "", fill := U.FOG,
        ink := U.INK) -> Button:
    var button := U.button(parent,title,run,fill,ink,icon,U.TOOL)
    button.name = id
    U.interface_text(button)
    return button


func _show_rules(focus := "") -> void:
    _editing = false
    U.clear(self)
    var header := U.row(self,U.SM)
    _label(header,"Choose how agents appear on the island.",U.BODY)
    var add := _action(header,"AddCharacterRule","Add rule",_edit.bind({},{},"AddCharacterRule"),"plus",U.PINE,U.WHITE)
    add.disabled = Rules.managed()
    if add.disabled: _label(self,"Character rules are managed in the game configuration.",U.SMALL,U.SOFT)
    var rules := Rules.active(_game.db.settings)
    if rules.is_empty():
        _label(self,"Agents use their automatic appearance until you add a rule.",U.SMALL,U.SOFT)
    else:
        for app: String in Rules.APPS:
            var group: VBoxContainer
            for i in rules.size():
                var rule := rules[i]
                if rule.app != app: continue
                if not group:
                    group = U.col(self,U.SM)
                    U.txt(group,Rules.APPS[app],U.LEAD,U.INK,U.HEAVY)
                _rule_row(group,rule,i,add.disabled)
        _label(self,"Agents without a matching rule use their automatic appearance.",U.SMALL,U.SOFT)
    var control := find_child(focus,true,false) as Control if focus else null
    if control and not (control is Button and control.disabled): control.grab_focus.call_deferred()


func _rule_row(parent: VBoxContainer, rule: Dictionary, index: int, locked: bool) -> void:
    var row := U.row(U.sheet(parent,U.PAPER,U.R_CARD,U.MD,U.MD),U.MD)
    U.texture(row,PORTRAITS[rule.characters[0]],U.ICON_HERO)
    var details := U.col(row,U.XXS)
    U.stretch(details)
    var title: String = rule.model if rule.model else "Any model"
    _label(details,title,U.BODY)
    var names := PackedStringArray()
    for kind: String in rule.characters: names.append(Rules.CHARACTERS[kind])
    var summary := ", ".join(names)
    if names.size() > 1: summary += " · Random"
    if rule.runtime: summary += " · " + Appearance.harness_name(rule.runtime)
    _label(details,summary,U.CAPTION,U.SOFT)
    var id := "EditCharacterRule%d" % index
    var edit := U.round_btn(row,"edit","Edit %s on %s" % [title,Rules.APPS[rule.app]],
        _edit.bind(rule,rule,id),U.TOOL,U.FOG,U.INK)
    edit.name = id
    edit.disabled = locked


func _open_target(target: Dictionary) -> void:
    var rule := Rules.match_rule(Rules.active(_game.db.settings),target)
    if rule and rule.model == target.model:
        _edit(rule,rule,"AddCharacterRule")
    else:
        _edit({},target,"AddCharacterRule")


func _edit(rule: Dictionary, target: Dictionary, return_focus: String) -> void:
    if Rules.managed(): return
    _editing = true
    _original = Rules.key(rule) if rule else []
    _return_focus = return_focus
    _selected.assign(rule.get("characters",[]))
    U.clear(self)
    U.txt(self,"Edit rule" if rule else "Add rule",U.LEAD,U.INK,U.HEAVY)
    _label(self,"Changes apply when new workers arrive.",U.SMALL,U.SOFT)
    _managed = _label(self,"Character rules are managed in the game configuration.",U.SMALL,U.SOFT)
    var fields := _flow(self,U.MD)
    _app = _picker(fields,"CharacterApp","Agent app")
    for id: String in Rules.APPS:
        _option(_app,Rules.APPS[id],id)
    _app.select(Rules.APPS.keys().find(target.get("app","t3")))
    _model = _picker(fields,"CharacterModel","Model")
    _runtime = _picker(fields,"CharacterRuntime","Runtime")
    _manual_field = U.col(self,U.XS)
    _label(_manual_field,"Full model ID")
    _manual = U.input(_manual_field,"provider/model-id","",U.TOOL)
    _manual.name = "CharacterModelID"
    _manual.accessibility_name = "Full model ID"
    U.interface_text(_manual)
    _manual.max_length = 128
    _app.item_selected.connect(func(_index: int): _target_options(null,""))
    _model.item_selected.connect(func(_index: int): _update_form())
    _runtime.item_selected.connect(func(_index: int): _update_form())
    _manual.text_changed.connect(func(_value: String): _update_form())

    U.txt(self,"Characters",U.LEAD,U.INK,U.HEAVY)
    _label(self,"Select several to randomly pick one for each visit.",U.SMALL,U.SOFT)
    var gallery := _flow(self,U.SM)
    for kind: String in Rules.CHARACTERS: _tile(gallery,kind)
    var sample_line := U.row(self,U.SM)
    _preview = _action(sample_line,"PreviewCharacterPick","Preview pick",_preview_pick,"eye")
    _sample = U.row(sample_line,U.SM)
    U.stretch(_sample)
    _error = _label(self,"",U.SMALL,&"settings.destructive_text")
    var actions := _flow(self,U.SM)
    _remove = _action(actions,"RemoveCharacterRule","Remove rule",_commit.bind(true),"trash",U.CLEAR,&"settings.destructive_text")
    _remove.visible = not _original.is_empty()
    _action(actions,"CancelCharacterRule","Cancel",cancel_edit)
    _save = _action(actions,"SaveCharacterRule","Save rule",_commit.bind(false),"check",U.PINE,U.WHITE)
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
    var field := U.col(parent,U.XS)
    U.stretch(field)
    _label(field,title)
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
    _option(_model,"Choose a model",null)
    _model.set_item_disabled(0,true)
    _option(_model,"Any model","")
    for id: String in models: _option(_model,id,id)
    _option(_model,"Enter model ID…",true)
    _model.select(0 if model == null else (1 if model == "" else models.find(model)+2))
    _manual.clear()
    _runtime.clear()
    _option(_runtime,"Any runtime","")
    for id: String in runtimes: _option(_runtime,Appearance.harness_name(id),id)
    _runtime.select(runtimes.find(runtime)+1)
    _update_form()


func _tile(parent: Control, kind: String) -> void:
    var card := U.sheet(parent,U.CLEAR,U.R_SMALL,0,0)
    U.min_width(card,U.NORMAL)
    var tile := U.button(card,"",Callable(),U.FOG,U.INK,"",U.TILE_SM,0,U.R_SMALL)
    tile.name = "Character_" + kind
    tile.size_flags_vertical = Control.SIZE_FILL
    var content := U.col(U.pad(card,U.SM,U.XS),U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.texture(content,PORTRAITS[kind],U.BADGE)
    var title := _label(content,Rules.CHARACTERS[kind],U.CAPTION)
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    var corner := U.pad(card,U.SM,U.XS)
    corner.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
    var mark := U.glyph(U.row(corner,U.XXS,BoxContainer.ALIGNMENT_END),"check",U.ICON_SM,U.PINE)
    _set_tile(tile,mark,kind)
    tile.pressed.connect(func():
        if kind in _selected: _selected.erase(kind)
        else: _selected.append(kind)
        _set_tile(tile,mark,kind)
        U.clear(_sample)
        _update_form())


func _set_tile(tile: Button, mark: Control, kind: String) -> void:
    var selected := kind in _selected
    U.set_choice(tile,selected,false)
    mark.visible = selected
    tile.accessibility_name = Rules.CHARACTERS[kind] + (", selected" if selected else "")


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
                _show_error("Enter a model ID as reported by the app.")
                return
        var rule := {"app":_app.get_selected_metadata(),"model":model,
            "runtime":_runtime.get_selected_metadata(),"characters":_selected.duplicate()}
        var id := Rules.key(rule)
        for i in rules.size():
            if i != index and Rules.key(rules[i]) == id:
                _show_error("This app, model and runtime already have a rule. Edit that rule to change its characters.")
                return
        if index >= 0: rules[index] = rule
        else:
            index = rules.size()
            rules.append(rule)
    var saved: Dictionary = _game.db.settings.duplicate()
    saved[Rules.KEY] = rules
    if not _game.db.persist("settings",saved):
        _show_error("Couldn’t save character rules. Try again.")
        return
    _game.db.settings[Rules.KEY] = rules
    _show_rules("AddCharacterRule" if removing else "EditCharacterRule%d" % index)


func _show_error(message: String) -> void:
    _error.text = message
    _error.show()
