extends RefCounted
## Linux desktop shortcuts. A binding is a key plus Godot modifier bits, in
## logical Super coordinates. Translate once when reading input or drawing a
## label, so saved custom shortcuts follow a later change of Super.
const Config := preload("res://config/game_config.gd")
const WIN := KEY_MASK_META
const CTRL := KEY_MASK_CTRL
const ALT := KEY_MASK_ALT
const SHIFT := KEY_MASK_SHIFT
const MODS := WIN | CTRL | ALT | SHIFT
const PREFIXES := {WIN:"Windows", ALT:"Alt", CTRL:"Ctrl", CTRL | ALT:"Ctrl + Alt"}
const SAVE := "linux_keybindings"
const FILE_PREFIXES := {"windows": WIN, "alt": ALT, "ctrl": CTRL, "ctrl_alt": CTRL | ALT}
const FILE_MODIFIERS := {"super": WIN, "win": WIN, "meta": WIN, "windows": WIN,
    "ctrl": CTRL, "control": CTRL, "alt": ALT, "shift": SHIFT}
# Private values between Unicode and Godot special key codes.
const MOUSE := 0x300000
const BUTTONS := {MOUSE_BUTTON_LEFT:"Left drag", MOUSE_BUTTON_RIGHT:"Right drag",
    MOUSE_BUTTON_WHEEL_UP:"Wheel up", MOUSE_BUTTON_WHEEL_DOWN:"Wheel down"}
const LABELS := {KEY_ESCAPE:"Esc", KEY_ENTER:"Enter", KEY_TAB:"Tab", KEY_LEFT:"Left", KEY_RIGHT:"Right",
    KEY_UP:"Up", KEY_DOWN:"Down", KEY_MINUS:"−", KEY_EQUAL:"=", KEY_BRACKETLEFT:"[", KEY_BRACKETRIGHT:"]"}
const GROUPS := {"Desktop":"grid", "Apps":"laptop", "Windows":"split", "Resize":"full",
    "Workspaces":"dwindle", "System":"settings", "Island":"location", "Movement":"move",
    "Build":"build", "Customized":"edit"}
var rows := {}
var prefix := WIN
var bindings := {}
var _index := {}
var _build := {}
var _db
var _group := "Desktop"
var _defaults := {}
var _changes := {}
var app_reservations := {}
var _saved_prefix := 0
var _resolved_prefix := WIN


func _add(id: String, title: String, code: int, scope := "desktop") -> void:
    rows[id] = {"id":id, "title":title, "group":_group, "code":code, "scope":scope}


func _init() -> void:
    _add("launcher",L10n.text("Open launcher"),WIN | KEY_SPACE)
    _add("keys",L10n.text("Keyboard shortcuts"),WIN | KEY_K)
    _add("app_library",L10n.text("Browse all apps"),WIN | ALT | KEY_SPACE)
    _add("all_apps",L10n.text("All apps · alternate"),CTRL | ALT | KEY_A)
    _add("quick_find",L10n.text("Launcher (alternate shortcut)"),CTRL | ALT | KEY_K)
    _add("focus",L10n.text("Toggle Focus mode"),WIN | KEY_P)
    _add("screens",L10n.text("Apps and screen layout · island"),KEY_F8,"game")
    _add("stats",L10n.text("Show desktop statistics · island"),KEY_F9,"game")
    _add("fullscreen",L10n.text("Full screen · island"),KEY_F11,"game")
    _add("desktop_screens",L10n.text("Apps and screen layout · desktop"),WIN | KEY_F8)
    _add("desktop_stats",L10n.text("Show desktop statistics · desktop"),WIN | KEY_F9)
    _add("desktop_fullscreen",L10n.text("Full screen · Nooken"),WIN | KEY_F11)
    _add("back",L10n.text("Leave the focused window"),WIN | SHIFT | KEY_ESCAPE)
    _add("escape",L10n.text("Send plain Escape to the app"),0)
    _group = "Apps"
    _add("terminal",L10n.text("Terminal"),WIN | KEY_ENTER)
    _add("browser",L10n.text("Web browser"),WIN | SHIFT | KEY_B)
    _add("browser_enter",L10n.text("Web browser · alternate"),WIN | SHIFT | KEY_ENTER)
    _add("files",L10n.text("File manager"),WIN | SHIFT | KEY_F)
    _add("editor",L10n.text("Text editor"),WIN | SHIFT | KEY_N)
    _add("calculator",L10n.text("Calculator"),WIN | SHIFT | KEY_Q)
    _add("agent",L10n.text("T3 Code"),WIN | SHIFT | KEY_A)
    _add("agent_enter",L10n.text("T3 Code · alternate"),WIN | CTRL | KEY_ENTER)
    _add("default_agent",L10n.text("Default agent · T3 Code"),WIN | CTRL | SHIFT | KEY_A)
    _add("select_all",L10n.text("Select all in app"),WIN | KEY_A)
    _add("copy",L10n.text("Copy in app"),WIN | KEY_C)
    _add("cut",L10n.text("Cut in app"),WIN | KEY_X)
    _add("paste",L10n.text("Paste in app"),WIN | KEY_V)
    _group = "Windows"
    _add("close",L10n.text("Close window"),WIN | KEY_W)
    _add("close_q",L10n.text("Close window · alternate"),WIN | KEY_Q)
    _add("minimize",L10n.text("Minimize to dock"),WIN | KEY_M)
    _add("fill",L10n.text("Full screen · window"),WIN | KEY_F)
    _add("maximize",L10n.text("Maximize with dock"),WIN | ALT | KEY_F)
    _add("app_fullscreen",L10n.text("Full screen inside app"),WIN | CTRL | KEY_F)
    _add("float",L10n.text("Toggle floating window"),WIN | KEY_T)
    _add("split",L10n.text("Flip split direction or stack in Niri"),WIN | KEY_J)
    _add("layout",L10n.text("Next layout"),WIN | KEY_L)
    _add("layout_prev",L10n.text("Previous layout"),WIN | ALT | KEY_L)
    _add("next",L10n.text("Next window in dock order"),ALT | KEY_TAB)
    _add("prev",L10n.text("Previous window in dock order"),ALT | SHIFT | KEY_TAB)
    _add("cycle",L10n.text("Next window in dock order · alternate"),CTRL | KEY_F8)
    _add("reverse",L10n.text("Previous window in dock order · alternate"),CTRL | SHIFT | KEY_F8)
    _add("drag",L10n.text("Move window"),WIN | (MOUSE + MOUSE_BUTTON_LEFT),"drag")
    _add("size",L10n.text("Resize window"),WIN | (MOUSE + MOUSE_BUTTON_RIGHT),"drag")
    for k in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]:
        var direction: String = LABELS[k].to_lower()
        var localized := L10n.text(direction)
        var title := L10n.text("Previous window in dock order") if k == KEY_LEFT else L10n.text("Next window in dock order") if k == KEY_RIGHT else L10n.text("Focus window ") + localized
        _add("focus_" + direction,title,WIN | k)
        _add("swap_" + direction,L10n.text("Swap or move ") + localized,WIN | SHIFT | k)
    _group = "Resize"
    _add("save_width",L10n.text("Save width"),WIN | ALT | KEY_HOME)
    _add("restore_width",L10n.text("Restore width"),WIN | KEY_HOME)
    for mod in [0, ALT, CTRL]:
        var step := "25" if mod == ALT else ("300" if mod == CTRL else "100")
        for axis in ["width","height"]:
            var mask: int = WIN | mod | (SHIFT if axis == "height" else 0)
            var dimension := L10n.text("width") if axis == "width" else L10n.text("height")
            _add("grow_" + axis + step,L10n.text("Increase %s · %s px") % [dimension,step],mask | KEY_EQUAL)
            _add("shrink_" + axis + step,L10n.text("Decrease %s · %s px") % [dimension,step],mask | KEY_MINUS)
    _group = "Workspaces"
    _add("page_next",L10n.text("Next workspace"),WIN | KEY_TAB)
    _add("page_prev",L10n.text("Previous workspace"),WIN | SHIFT | KEY_TAB)
    _add("page_last",L10n.text("Last used workspace"),WIN | CTRL | KEY_TAB)
    _add("wheel_next",L10n.text("Scroll to next workspace"),WIN | (MOUSE + MOUSE_BUTTON_WHEEL_DOWN),"wheel")
    _add("wheel_prev",L10n.text("Scroll to previous workspace"),WIN | (MOUSE + MOUSE_BUTTON_WHEEL_UP),"wheel")
    for n in range(1,11):
        var number := WIN | (KEY_0 + n % 10)
        _add("page%d" % n,L10n.text("Go to workspace %d") % n,number)
        _add("move%d" % n,L10n.text("Move to workspace %d") % n,number | SHIFT)
        _add("send%d" % n,L10n.text("Send to workspace %d and stay") % n,number | SHIFT | ALT)
    _group = "System"
    _add("system_panel",L10n.text("System and power menu"),WIN | KEY_ESCAPE)
    _add("lock",L10n.text("Lock this computer"),WIN | CTRL | KEY_L)
    _add("screenshot",L10n.text("Take a screenshot"),WIN | SHIFT | KEY_S)
    _add("sound",L10n.text("Audio controls"),WIN | CTRL | KEY_A)
    _add("bluetooth",L10n.text("Bluetooth"),WIN | CTRL | KEY_B)
    _add("wifi",L10n.text("Wi-Fi"),WIN | CTRL | KEY_N)
    _add("power",L10n.text("Power controls"),WIN | CTRL | KEY_P)
    _add("settings",L10n.text("Display and settings"),WIN | CTRL | KEY_D)
    _add("clock",L10n.text("Date and time"),WIN | CTRL | ALT | KEY_E)
    _group = "Island"
    for item in [
        ["watch",L10n.text("Watch"),KEY_H], ["visor",L10n.text("VR headset"),KEY_V],
        ["bag",L10n.text("Pockets"),KEY_I], ["build",L10n.text("Build"),KEY_B],
        ["help",L10n.text("Controls"),KEY_F1], ["interact",L10n.text("Interact"),KEY_E], ["inspect",L10n.text("Inspect item"),KEY_F],
        ["spatial_focus",L10n.text("Focus a screen in 3D"),SHIFT | KEY_E],
        ["place",L10n.text("Place item"),KEY_X], ["use",L10n.text("Use held item or interact"),KEY_SPACE],
        ["home",L10n.text("Return home"),KEY_HOME], ["islands",L10n.text("Islands"),KEY_T],
        ["character",L10n.text("Switch character"),KEY_Z],
        ["atrium_piano",L10n.text("Go to the piano and sit (Atrium)"),KEY_P], ["atrium_sword",L10n.text("Draw or sheathe the practice sword (Atrium)"),KEY_K],
        ["t3",L10n.text("T3 Code on the island"),CTRL | KEY_T],
        ["address",L10n.text("Open web browser"),CTRL | KEY_L], ["code",L10n.text("Code editor"),CTRL | KEY_K],
        ["import",L10n.text("Import files"),CTRL | KEY_O], ["search",L10n.text("Locate"),CTRL | KEY_F],
        ["paste_note",L10n.text("Paste onto island or into storage"),CTRL | KEY_V],
        ["undo",L10n.text("Undo item move"),CTRL | KEY_Z],
        ["redo",L10n.text("Redo item move"),CTRL | KEY_Y], ["redo_alt",L10n.text("Redo item move · alternate"),CTRL | SHIFT | KEY_Z]]:
        _add(item[0],item[1],item[2],"island")
    for n in range(1,11):
        _add("slot%d" % n,L10n.text("Select pocket %d") % n,KEY_0 + n%10,"island")
    _group = "Movement"
    for item in [["left",KEY_A,KEY_LEFT,L10n.text("left")],["right",KEY_D,KEY_RIGHT,L10n.text("right")],
            ["forward",KEY_W,KEY_UP,L10n.text("forward")],["backward",KEY_S,KEY_DOWN,L10n.text("backward")]]:
        _add("walk_" + item[0],L10n.text("Walk ") + item[3],item[1],"motion")
        _add("arrow_" + item[0],L10n.text("Walk ") + item[3] + L10n.text(" · alternate"),item[2],"motion")
    _add("orbit_left",L10n.text("Rotate view left"),KEY_Q,"motion")
    _add("orbit_right",L10n.text("Rotate view right"),KEY_R,"motion")
    _group = "Build"
    for item in [["exit",L10n.text("Leave build mode"),KEY_B], ["grid",L10n.text("Cycle grid"),KEY_G], ["roofs",L10n.text("Cycle roofs"),KEY_H],
        ["move",L10n.text("Move selection"),KEY_M], ["rotate",L10n.text("Rotate"),KEY_R], ["reverse_rotate",L10n.text("Fine rotation"),SHIFT | KEY_R],
        ["delete",L10n.text("Erase selection"),KEY_DELETE], ["lower",L10n.text("Lower selection"),KEY_BRACKETLEFT],
        ["raise",L10n.text("Raise selection"),KEY_BRACKETRIGHT], ["tint",L10n.text("Change tint"),KEY_C],
        ["find",L10n.text("Find an item"),CTRL | KEY_F], ["select_all",L10n.text("Select all in Builder"),CTRL | KEY_A],
        ["copy",L10n.text("Duplicate selection"),CTRL | KEY_D],
        ["save",L10n.text("Save selection"),CTRL | KEY_S], ["undo",L10n.text("Undo"),CTRL | KEY_Z],
        ["redo",L10n.text("Redo"),CTRL | KEY_Y], ["redo_alt",L10n.text("Redo · alternate"),CTRL | SHIFT | KEY_Z]]:
        _add("build_" + item[0],item[1],item[2],"build")
func setup(db) -> void:
    _db = db
    var saved: Variant = db.settings.get(SAVE)
    if saved is Dictionary:
        var mod: Variant = saved.get("prefix")
        if (mod is int or mod is float) and PREFIXES.has(int(mod)): _saved_prefix = int(mod)
        var changes: Variant = saved.get("changes")
        if changes is Dictionary:
            for id: String in rows:
                var code: Variant = changes.get(id)
                if (code is int or code is float) and valid(id,int(code)): _changes[id] = int(code)
    reload_defaults()


func reload_defaults() -> bool:
    var previous := bindings.duplicate()
    var previous_defaults := _defaults.duplicate()
    var previous_prefix := prefix
    var key := Config.text("input","super_key","windows",FILE_PREFIXES.keys())
    prefix = _saved_prefix if _saved_prefix else FILE_PREFIXES[key]
    _resolved_prefix = prefix
    _index.clear()
    _build.clear()
    bindings.clear()
    for id: String in rows:
        var raw: int = rows[id].code
        var chord := _file_chord(Config.text("input.shortcuts",id,""))
        _defaults[id] = chord if chord >= 0 and valid(id,chord) else raw
    # Explicit profile choices keep their priority. Edited file defaults come
    # before built-ins so a new default can replace another stock chord.
    for id: String in _changes:
        if not conflicts(id,_changes[id]): _put(id,_changes[id])
    for id: String in rows:
        if not bindings.has(id) and _defaults[id] != rows[id].code: _put_default(id)
    for id: String in rows:
        if not bindings.has(id): _put_default(id)
    return prefix != previous_prefix or bindings != previous or _defaults != previous_defaults


func default_code(id: String) -> int:
    return _defaults[id]


func customized(id: String) -> bool:
    return _changes.has(id)


func _put_default(id: String) -> void:
    var code: int = _defaults[id]
    _put(id,0 if conflicts(id,code) else code)


static func _file_chord(source: String) -> int:
    var normalized := source.strip_edges()
    if normalized.to_lower() in ["off","unassigned"]: return 0
    var parts := normalized.split("+")
    var key_name := parts[parts.size()-1].strip_edges()
    if key_name.is_empty(): return -1
    var mask := 0
    for i in range(parts.size()-1):
        var flag: int = FILE_MODIFIERS.get(parts[i].strip_edges().to_lower(),0)
        if not flag or mask & flag: return -1
        mask |= flag
    var key := 0
    for button: int in BUTTONS:
        if key_name.nocasecmp_to(BUTTONS[button]) == 0:
            key = MOUSE + button
            break
    if not key:
        var aliases := {"esc":"Escape", "−":"Minus", "=":"Equal", "[":"BracketLeft", "]":"BracketRight"}
        key = OS.find_keycode_from_string(aliases.get(key_name.to_lower(),key_name))
        if key == KEY_KP_ENTER: key = KEY_ENTER
    return (mask | key) if key else -1


func _put(id: String, code: int) -> void:
    var lookup := _build if rows[id].scope == "build" else _index
    lookup.erase(bindings.get(id,0))
    bindings[id] = code
    if code: lookup[code] = id


func _in_build(id: String) -> bool:
    return id in ["fullscreen","desktop_fullscreen","quick_find","lock","screenshot","keys"] or id.begins_with("walk_") or id.begins_with("arrow_")


func conflicts(id: String, code: int) -> Array[String]:
    var result: Array[String] = []
    if not code: return result
    var build: bool = rows[id].scope == "build"
    var normal: String = _index.get(code,"")
    var tool: String = _build.get(code,"")
    if normal and normal != id and (not build or _in_build(normal)): result.append(normal)
    if tool and tool != id and (build or _in_build(id)): result.append(tool)
    return result


func valid(id: String, code: int) -> bool:
    if not code: return true
    if code < 0 or code & ~(MODS | KEY_CODE_MASK): return false
    var k := code & KEY_CODE_MASK
    var scope: String = rows[id].scope
    if scope in ["drag","wheel"]:
        var buttons := [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT] if scope=="drag" else [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]
        return k - MOUSE in buttons and (code & MODS) != 0
    if not k or k in [KEY_CTRL,KEY_SHIFT,KEY_META,KEY_ALT,KEY_UNKNOWN] or k >= MOUSE and k < KEY_SPECIAL: return false
    if OS.get_keycode_string(k).is_empty(): return false
    if code == KEY_ESCAPE and id != "back": return false
    return scope != "motion" or not (code & MODS)


func assign(id: String, code: int) -> void:
    if not valid(id,code): return
    for other in conflicts(id,code):
        _put(other,0)
        _changes[other] = 0
    _put(id,code)
    if code == _defaults[id]: _changes.erase(id)
    else: _changes[id] = code
    save()


func recover_app_defaults(physical_codes: Array) -> Dictionary:
    # Older app replacements saved a zero in the same place as a manual
    # unassignment. Only recover defaults matching a still-assigned app key.
    var recovered := {}
    for id: String in _changes.keys():
        var code := translate(default_code(id))
        if _changes[id] != 0 or not code or code not in physical_codes: continue
        if rows[id].scope in ["build","drag","wheel"]: continue
        _changes.erase(id)
        recovered[id] = code
    if recovered: reload_defaults()
    return recovered


func restore() -> void:
    _saved_prefix = 0
    _changes.clear()
    reload_defaults()
    save()


func save() -> void:
    if prefix != _resolved_prefix:
        _saved_prefix = prefix
        _resolved_prefix = prefix
    var settings := {"changes":_changes.duplicate()}
    if _saved_prefix: settings.prefix = _saved_prefix
    _db.settings[SAVE] = settings
    _db.remember()


# Swap the two modifiers in both directions. This keeps every existing
# combination reachable, including shortcuts that already used Ctrl or Alt.
func translate(code: int) -> int:
    if prefix == WIN: return code
    if prefix == (CTRL | ALT) and (code & (CTRL | ALT)) in [CTRL,ALT]: return code
    var masked := code & (WIN | prefix)
    return code ^ (WIN | prefix) if masked == WIN or masked == prefix else code


func chord(event: InputEventWithModifiers) -> int:
    var key: int
    if event is InputEventMouseButton:
        key = MOUSE + event.button_index
    else:
        key = event.keycode if event.keycode else event.physical_keycode
        var physical: int = event.physical_keycode
        if physical in [KEY_MINUS,KEY_EQUAL] or physical >= KEY_0 and physical <= KEY_9: key = physical
        if key == KEY_KP_ENTER: key = KEY_ENTER
        if key == KEY_PLUS: key = KEY_EQUAL
    return translate(key | (event.get_modifiers_mask() & MODS))


func lookup(event: InputEventWithModifiers, building := false) -> String:
    var id: String = (_build if building else _index).get(chord(event),"")
    return id if active_code(id) else ""


func active_code(id: String) -> int:
    var code: int = bindings.get(id,0)
    return 0 if app_reservations.get(id,0) == translate(code) else code


func label(code: int) -> String:
    return physical_label(translate(code))


static func physical_label(physical: int, super_name := "Win") -> String:
    if not physical: return "Unassigned"
    var parts := PackedStringArray()
    for bit in [WIN,CTRL,ALT,SHIFT]:
        if physical & bit: parts.append(super_name if bit == WIN else ("Shift" if bit == SHIFT else PREFIXES[bit]))
    var key := physical & KEY_CODE_MASK
    if BUTTONS.has(key - MOUSE): parts.append(BUTTONS[key - MOUSE])
    else: parts.append(LABELS.get(key,OS.get_keycode_string(key)))
    return " + ".join(parts)


func hint(id: String) -> String:
    var code := active_code(id)
    return label(code) if code else ""


func held(id: String) -> bool:
    var code := active_code(id)
    return code != 0 and Input.is_key_pressed(code)


func walking(id: String) -> bool:
    return held("walk_" + id) or held("arrow_" + id)


# Only the island receives these canonical events. Native applications and
# LineEdits always receive the actual keys the user typed.
func canonical(id: String, event: InputEventKey) -> InputEventKey:
    var code: int = rows[id].code
    if code == (event.get_modifiers_mask() | event.keycode): return event
    var mapped: InputEventKey = event.duplicate()
    mapped.keycode = code & KEY_CODE_MASK
    mapped.physical_keycode = mapped.keycode
    mapped.shift_pressed = bool(code & SHIFT)
    mapped.alt_pressed = bool(code & ALT)
    mapped.ctrl_pressed = bool(code & CTRL)
    mapped.meta_pressed = bool(code & WIN)
    return mapped
