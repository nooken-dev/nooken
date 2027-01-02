extends Node
## Use the main desktop's action definitions and native input seat with the
## sandbox profile. The optional Ctrl + left Alt alias uses active bindings.
const Bindings := preload("res://desktop/keybindings.gd")
const Config := preload("res://config/game_config.gd")
const ALIAS_EDIT := ["select_all", "copy", "cut", "paste"]

signal changed

var commands = ClassDB.instantiate(&"NookenDesktopCommands") if ClassDB.class_exists(&"NookenDesktopCommands") else null
var bindings: Bindings
var settings := {}
var _save: Callable


func setup(saved: Variant, save: Callable) -> void:
    settings[Bindings.SAVE] = saved
    _save = save
    bindings = Bindings.new()
    bindings.rows.screens.title = L10n.text("Show windows and workspaces")
    bindings.rows.stats.title = L10n.text("Show desktop statistics when the game owns the keyboard.")
    bindings.rows.fullscreen.title = L10n.text("Full screen")
    bindings.setup(self)
    Config.watch(self, ["input", "input.shortcuts"], _reload)


func remember() -> void:
    if _save.is_valid(): _save.call(settings[Bindings.SAVE])
    changed.emit()


func _reload() -> void:
    if bindings.reload_defaults(): changed.emit()


func track_alt(event: InputEventKey, physical: int) -> void:
    if commands and physical == KEY_ALT: commands.track_alt(physical, event.location, event.pressed)


func altgr(event: InputEventWithModifiers) -> bool:
    if not commands or not event.alt_pressed: return false
    if commands.right_alt(): return true
    return event is InputEventKey and commands.altgr(
        event.keycode | event.get_modifiers_mask(), event.unicode)


func alias_enabled() -> bool:
    var choice := Config.text("input", "ctrl_alt_alias", "auto", ["auto", "on", "off"])
    if choice != "auto": return choice == "on"
    return OS.get_environment("NOOKEN_WSLG") == "1" or OS.get_name() == "Windows"


func _alias(event: InputEventWithModifiers) -> bool:
    return not event.meta_pressed and event.ctrl_pressed and event.alt_pressed and not altgr(event) and alias_enabled()


func modifier(event: InputEventWithModifiers) -> bool:
    if commands and commands.right_alt(): return false
    return (bindings.translate(event.get_modifiers_mask()) & KEY_MASK_META) != 0 or _alias(event)


func lookup(event: InputEventWithModifiers) -> String:
    if altgr(event): return ""
    var id := bindings.lookup(event)
    if id or not _alias(event) or bindings.prefix == (KEY_MASK_CTRL | KEY_MASK_ALT): return id
    var logical := bindings.chord(event) & (KEY_CODE_MASK | KEY_MASK_SHIFT)
    id = bindings.lookup_chord(logical | KEY_MASK_META)
    if not id and logical == KEY_SLASH and bindings.active_code("keys") == (KEY_MASK_META | KEY_K):
        return "keys"
    return "" if id in ALIAS_EDIT else id


func pointer(event: InputEventMouseButton, desktop: bool, launcher: bool, busy: bool) -> String:
    if not commands: return "Ignore"
    var id := "" if commands.right_alt() else lookup(event)
    return commands.pointer(event.button_index, event.pressed, id, false, {
        "desktop":desktop, "launcher":launcher, "busy":busy,
    })
