extends RefCounted
## The game parser owns types. The adjacent comments provide help and units.
## Only the editor's own profile patch is writable, and only on explicit Apply.
const Config := preload("res://config/game_config.gd")
const Metrics := preload("res://ui/metrics.gd")
const Paint := preload("res://ui/paint.gd")
const HEADER := "# Puffin Bay · Stock settings. Managed by the in-game editor.\n"
const ON_OFF := ["auto","on","off"]
const DIRECTIONS := ["horizontal","vertical","both"]
const CHOICES := {
    "preferences.display.vsync":ON_OFF, "preferences.display.host_vsync":ON_OFF,
    "preferences.language.language":L10n.MODES,
    "preferences.display.app_theme":["dark","light","system"],
    "preferences.world.lighting":["saved","Day","Sunset","Night","Local time"],
    "preferences.world.weather":["Clear","Rain","Snow"],
    "preferences.hud.pockets_position":["auto","top","bottom"],
    "preferences.hud.sharing_position":["auto","top","bottom"],
    "preferences.hud_animation.style":["slide","center","edges","fade","instant"],
    "preferences.hud_shortcuts.top_direction":DIRECTIONS, "preferences.hud_shortcuts.bottom_direction":DIRECTIONS,
    "display.window.fullscreen_at_start":ON_OFF, "ui.phone.opening_tab":["controls","island","updates"],
    "input.super_key":["windows","alt","ctrl","ctrl_alt"], "input.ctrl_alt_alias":ON_OFF,
    "desktop.layout.default_window_layout":["dwindle","tiled","floating","niri"],
    "desktop.layout.default_browser":["firefox","chrome"],
    "desktop.windows.shadow_quality":["low","medium","high"],
    "desktop.dock.position":["top","bottom"], "desktop.dock.visibility":["reserved","overlay","auto_hide"],
    "audio.radio.station":["island","sun","jazz","studio","quiet"],
}
const INDICES := {
    "preferences.display.quality":["Auto","Low","Balanced","High","Ultra"],
    "preferences.builder.snap":["Coarse","Normal","Fine"],
    "preferences.appearance.outfit":["Citrus Post","Blueberry","Lemon Soda","Tidepool"],
    "preferences.appearance.hair":["Auto","Chestnut","Espresso","Strawberry","Honey","Midnight","Ash","Lilac"],
    "preferences.appearance.skin":["Auto","Pearl","Peach","Warm","Caramel","Umber","Cocoa"],
    "preferences.appearance.hat":["Auto","Post cap","Buns","Sprout","Sun hat","Natural"],
    "preferences.appearance.watch_band":["Lagoon","Mandarin","Blueberry","Graphite"],
}
const VARIABLE := "ui.colors."
const CHARACTERS := "preferences.agents.agent_characters"
const BORDER := "desktop.windows.border_color"

var fields: Dictionary = {}
var names := PackedStringArray()
var draft: Dictionary = {}
var applied: Dictionary = {}
var manual: Dictionary = {}
var problem := ""
var _source := ""
var _file := ""
var _manual_source := ""
var _bounds := RegEx.create_from_string("(-?\\d+(?:\\.\\d+)?)\\s*(?:–| to )\\s*(-?\\d+(?:\\.\\d+)?)")
var _hex := RegEx.create_from_string("^#?[a-fA-F0-9]{6}(?:[a-fA-F0-9]{2})?$")


func load_profile() -> void:
    var config := Config.active()
    if not config or not config.profile_patch:
        problem = L10n.text("The stock editor needs a writable game profile.")
        return
    _file = config.profile_patch
    for source: Array in Config.stock_sources():
        if source[1] is String: _catalog(source[0],source[1],config)
    if fields.is_empty():
        problem = L10n.text("Couldn’t read the bundled settings.")
        return
    names.sort()
    var manual_file := config.paths[-1]
    if FileAccess.file_exists(manual_file):
        _manual_source = FileAccess.get_file_as_string(manual_file)
        var local: Variant = config.patch_sections(_manual_source)
        if local == null:
            problem = L10n.text("Fix the error in %s before applying changes.") % manual_file.get_file()
            return
        manual = _flat(local)
    if FileAccess.file_exists(_file):
        _source = FileAccess.get_file_as_string(_file)
        var parsed: Variant = config.patch_sections(_source)
        if not _source.begins_with(HEADER) or parsed == null:
            problem = L10n.text("Can’t safely edit %s. Review the file in this save’s folder.") % Config.STOCK_PATCH
            return
        applied = _flat(parsed)
        for path: String in applied:
            if fields.has(path) and not _can_edit(fields[path],applied[path]):
                problem = L10n.text("Review %s in %s before editing.") % [path,Config.STOCK_PATCH]
                return
    draft = applied.duplicate(true)


func current_profile() -> bool:
    var config := Config.active()
    if not config or config.profile_patch != _file: return false
    if draft!=applied: return true
    return _same_source(_file,_source) and _same_source(config.paths[-1],_manual_source)


func _same_source(path: String, source: String) -> bool:
    return FileAccess.get_file_as_string(path)==source if FileAccess.file_exists(path) else source.is_empty()


func _can_edit(field: Dictionary, data: Variant) -> bool:
    if typeof(data)!=typeof(field.initial): return false
    if field.kind=="rgb":
        if data.size()!=3: return false
        for n: Variant in data:
            if not (n is float or n is int): return false
    return true


func _catalog(file: String, source: String, config: Config) -> void:
    var parsed: Variant = config.patch_sections(source)
    if parsed == null: return
    var section := ""
    var help := PackedStringArray()
    for raw_line in source.split("\n"):
        var line := raw_line.strip_edges()
        if line.begins_with("#"):
            help.append(line.substr(1).strip_edges())
            continue
        if line.begins_with("["):
            section = line.get_slice("]",0).trim_prefix("[")
        elif "=" in line:
            var key := line.get_slice("=",0).strip_edges()
            var path := section+"."+key
            var value: Variant = parsed.get(section,{}).get(key)
            if value != null:
                var desc := " ".join(help)
                var filename := file.trim_prefix("res://")
                var kind := _kind(path,value)
                var search := " ".join([path,key.replace("_"," "),desc,filename,str(value)]).to_lower()
                fields[path] = {"path":path,"section":section,"key":key,"initial":value,
                    "kind":kind,"desc":desc,"file":filename,"search":search,"bounds":_limits(section,key,value,desc)}
                if section == "ui.colors" and not key in names: names.append(key)
        help.clear()


func _kind(path: String, value: Variant) -> String:
    if path == CHARACTERS: return "characters"
    if CHOICES.has(path) or INDICES.has(path): return "enum"
    if value is bool: return "bool"
    if value is int or value is float: return "number"
    if value is Array:
        return "rgb" if value.size()==3 and value[0] is float else "list"
    if path == BORDER or value.begins_with("$") or _hex.search(value): return "color"
    return "string"


func _limits(section: String, key: String, value: Variant, desc: String) -> Array:
    if section=="preferences.display" and key=="frame_limit": return [0,240]
    if section == Metrics.METRICS and Metrics.RULES.has(key):
        return Metrics.RULES[key].slice(1,3)
    if value is int or value is float or (value is Array and value and value[0] is float):
        var bounds := _bounds.search(desc)
        if bounds:
            var low := bounds.get_string(1).to_float()
            var high := bounds.get_string(2).to_float()
            if high > low:
                if value is Array:
                    if low<=value.min() and high>=value.max(): return [low,high]
                elif low<=value and value<=high: return [low,high]
    return []


func value(field: Dictionary) -> Variant:
    return manual.get(field.path,draft.get(field.path,field.initial))


func staged(field: Dictionary, next: Variant) -> void:
    if next == field.initial: draft.erase(field.path)
    else: draft[field.path] = next


func changed(path: String) -> bool:
    return draft.get(path) != applied.get(path)


func matches(section: String, scopes: Array) -> bool:
    if scopes.is_empty(): return true
    for scope: String in scopes:
        if section == scope or section.begins_with(scope+"."): return true
    return false


func selected(scopes: Array) -> Array:
    var result := []
    for path: String in fields:
        if matches(fields[path].section,scopes): result.append(path)
    return result


func verify_number(field: Dictionary, text: String, exemplar: Variant) -> String:
    if exemplar is int and not text.is_valid_int(): return L10n.text("Enter a whole number.")
    if not text.is_valid_float() or not is_finite(text.to_float()): return "Enter a number."
    var n := text.to_float()
    if field.kind == "rgb":
        var high := 2 if field.key=="marker_inlay" else 1
        if n < 0 or n > high: return L10n.text("Use a value from 0 to %d.") % high
    if field.bounds and (n < field.bounds[0] or n > field.bounds[1]):
        return L10n.text("Use a value from %s to %s.") % field.bounds
    return ""


func variable_allowed(field: Dictionary) -> bool:
    return field.section.begins_with("ui.") or field.path == BORDER


func resolved(field: Dictionary, raw: Variant) -> Variant:
    if field.kind == "rgb":
        return Color(raw[0],raw[1],raw[2]).linear_to_srgb().clamp()
    if field.path == BORDER:
        if raw == "accent": return Paint.color(Paint.ACTIVE)
        if raw == "palette": raw = value(fields["ui.palette.shared.desktop.window_border"])
    var seen := {field.path:true}
    while raw is String and raw.begins_with("$") and variable_allowed(field):
        var path: String = VARIABLE+raw.substr(1)
        if seen.has(path) or not fields.has(path): return null
        seen[path] = true
        raw = value(fields[path])
    return Color.html(raw) if raw is String and _hex.search(raw) else null


func _flat(sections: Dictionary) -> Dictionary:
    var result := {}
    for section: String in sections:
        for key: String in sections[section]:
            result[section+"."+key] = sections[section][key]
    return result


func _encode(data: Dictionary) -> String:
    var keys := data.keys()
    keys.sort()
    var previous := ""
    var result := HEADER
    for path: String in keys:
        var split := path.rfind(".")
        var section := path.left(split)
        if section != previous:
            result += "\n[%s]\n" % section
            previous = section
        # Strings, finite numbers, booleans and flat lists share JSON/TOML syntax.
        result += "%s = %s\n" % [path.substr(split+1),JSON.stringify(data[path],"",false,true)]
    return result


func apply_fields(paths: Array) -> String:
    var config := Config.active()
    if not config or config.profile_patch != _file or problem:
        return problem if problem else "Reopen the settings for this save."
    if not _same_source(config.paths[-1],_manual_source):
        return L10n.text("Your manual overrides changed. Reload before editing.")
    var next := applied.duplicate(true)
    for path: String in paths:
        if not fields.has(path) or not changed(path) or manual.has(path): continue
        if not draft.has(path):
            next.erase(path)
            continue
        var entry: Variant = draft[path]
        if entry is Array and entry and entry[0] is String:
            # The Add item button may have a fresh, still-blank editor.
            entry = entry.filter(func(item: String): return not item.strip_edges().is_empty())
        if entry==fields[path].initial: next.erase(path)
        else: next[path] = entry
    var source := _encode(next)
    var parsed: Variant = config.patch_sections(source)
    if parsed == null or _flat(parsed) != next:
        return L10n.text("These changes can’t be stored as TOML. Check the edited values.")
    if FileAccess.file_exists(_file):
        if _source.is_empty() or FileAccess.get_file_as_string(_file) != _source:
            return L10n.text("This save’s settings changed elsewhere. Reload them before editing.")
    elif not _source.is_empty():
        return L10n.text("This save’s settings were removed elsewhere. Reload them before editing.")
    var temp := _file+".%d.tmp" % Time.get_ticks_usec()
    var output := FileAccess.open(temp,FileAccess.WRITE)
    if not output: return L10n.text("Couldn’t create the settings file. Check folder permissions.")
    output.store_string(source)
    output.flush()
    var error := output.get_error()
    output.close()
    if error == OK: error = DirAccess.rename_absolute(temp,_file)
    if error != OK:
        DirAccess.remove_absolute(temp)
        return L10n.text("Couldn’t update settings. %s.") % error_string(error)
    applied = next
    for path: String in paths:
        if applied.has(path): draft[path] = applied[path]
        else: draft.erase(path)
    _source = source
    return ""
