extends RefCounted
## Keep the seat protocol identical to desktop/feeds.gd in the main game.
# Extra information for the nested Wayland keyboard (platform/linux/bridge/src/desktop.rs).
const VK_KP_ENTER := 0x10d
const MOD_KP_NAV := 1 << 4
const VK={
    KEY_ESCAPE:27,KEY_TAB:9,KEY_BACKSPACE:8,KEY_ENTER:13,KEY_KP_ENTER:13,
    KEY_INSERT:45,KEY_DELETE:46,KEY_HOME:36,KEY_END:35,KEY_PAGEUP:33,KEY_PAGEDOWN:34,
    KEY_LEFT:37,KEY_UP:38,KEY_RIGHT:39,KEY_DOWN:40,KEY_CAPSLOCK:20,KEY_NUMLOCK:144,
    KEY_SHIFT:16,KEY_CTRL:17,KEY_ALT:18,KEY_META:91,KEY_MENU:93,KEY_SPACE:32,
    KEY_KP_MULTIPLY:106,KEY_KP_ADD:107,KEY_KP_SUBTRACT:109,KEY_KP_PERIOD:110,KEY_KP_DIVIDE:111,
    KEY_SEMICOLON:186,KEY_EQUAL:187,KEY_PLUS:187,KEY_COMMA:188,KEY_MINUS:189,KEY_PERIOD:190,
    KEY_SLASH:191,KEY_QUOTELEFT:192,KEY_BRACKETLEFT:219,KEY_BACKSLASH:220,KEY_BRACKETRIGHT:221,KEY_APOSTROPHE:222
}

static func pointer(native,cursor,id:int,event:InputEventMouse,pixel:Vector2i)->bool:
    var code:=0
    if event is InputEventMouseButton:
        code=event.button_index
        if not event.pressed:
            if code in [4,5,6,7]:return true
            code=-code
        elif event.double_click and code<=3:code+=10
    elif not event is InputEventMouseMotion:return false
    var buttons:=(4 if event.shift_pressed else 0)|(8 if event.ctrl_pressed else 0)
    if event.button_mask&MOUSE_BUTTON_MASK_LEFT or code in [1,11]:buttons|=1
    if event.button_mask&MOUSE_BUTTON_MASK_RIGHT or code in [2,12]:buttons|=2
    if event.button_mask&MOUSE_BUTTON_MASK_MIDDLE or code in [3,13]:buttons|=16
    if event.button_mask&(1 << (MOUSE_BUTTON_XBUTTON1-1)):buttons|=32
    if event.button_mask&(1 << (MOUSE_BUTTON_XBUTTON2-1)):buttons|=64
    var sent:bool = native.desktop_pointer(id,code,pixel,buttons)
    if sent: cursor.track(id)
    return sent


static func virtual_key(keycode:int)->int:
    if (keycode>=KEY_0 and keycode<=KEY_9) or (keycode>=KEY_A and keycode<=KEY_Z):return keycode
    if keycode>=KEY_F1 and keycode<=KEY_F24:return keycode-KEY_F1+112
    if keycode>=KEY_KP_0 and keycode<=KEY_KP_9:return keycode-KEY_KP_0+96
    return VK.get(keycode,0)


static func send(native,id:int,event:InputEventKey)->bool:
    var keycode:=virtual_key(event.keycode)
    if not keycode:keycode=virtual_key(event.physical_keycode)
    var mods:=(1 if event.shift_pressed else 0)|(2 if event.ctrl_pressed else 0)|(4 if event.alt_pressed else 0)|(8 if event.meta_pressed else 0)
    # Godot reports the actual keypad switch separately from the logical
    # symbol. Keep the switch stable if Num Lock changes before key-up.
    var physical: int = event.physical_keycode if event.physical_keycode else event.keycode
    if physical == KEY_KP_ENTER:
        keycode = VK_KP_ENTER
    elif (physical >= KEY_KP_0 and physical <= KEY_KP_9) or physical == KEY_KP_PERIOD:
        keycode = virtual_key(physical)
        if event.keycode in [KEY_INSERT, KEY_END, KEY_DOWN, KEY_PAGEDOWN, KEY_LEFT, KEY_CLEAR,
                KEY_RIGHT, KEY_HOME, KEY_UP, KEY_PAGEUP, KEY_DELETE]:
            mods |= MOD_KP_NAV
    return native.desktop_key(id,keycode,event.unicode,event.pressed,mods,event.echo)


# The nested compositor consumes evdev, not strings. For deliberate text
# insertion, validate before pressing any keys and leave the clipboard alone.
const PLAIN := "1234567890-=[]\\;',./\u0060abcdefghijklmnopqrstuvwxyz"
const SHIFT := "!@#$%^&*()_+{}|:\"<>?~ABCDEFGHIJKLMNOPQRSTUVWXYZ"

static func text(native, id: int, value: String) -> bool:
    if native.desktop_text(id, value): return true
    var keys := PackedInt32Array()
    for ch in value.replace("\r\n", "\n"):
        var shifted := SHIFT.find(ch)
        var base: String = PLAIN[shifted] if shifted >= 0 else ch
        var vk: int
        match base:
            "\r", "\n": vk = 13
            "\t": vk = 9
            "\b": vk = 8
            _: vk = virtual_key(base.to_upper().unicode_at(0))
        if not vk or base.unicode_at(0) > 127: return false
        keys.append(-vk if shifted >= 0 else vk)
    for code in keys:
        var mod := int(code < 0)
        if mod: native.desktop_key(id,16,0,true,1,false)
        var sent: bool = native.desktop_key(id,absi(code),0,true,mod,false)
        native.desktop_key(id,absi(code),0,false,mod,false)
        if mod: native.desktop_key(id,16,0,false,0,false)
        if not sent: return false
    return true
