extends RefCounted
## Dashboard metadata only. The Rust registry validates and executes
## desktop entries, including Xwayland and DBus handoff restrictions.
const BUILTINS := {
    "chrome":["Google Chrome","Web browser","/usr/bin/google-chrome-stable"],
    "firefox":["Firefox","Web browser","~/.local/bin/puffin-firefox"],
    "terminal":["Terminal","Linux shell","/usr/bin/xfce4-terminal","/usr/bin/foot","~/.local/opt/puffin/foot/launch"],
    "nautilus":["Files","File manager","~/.local/bin/puffin-nautilus","/usr/bin/nautilus"],
    "editor":["Mousepad","Text editor","/usr/bin/mousepad"],
    "calculator":["Calculator","Arithmetic","/usr/bin/galculator"],
    "t3":["T3 Code","Coding workspace","~/.local/bin/puffin-t3"],
    "codex":["Codex","Coding agent","~/.local/bin/codex","/usr/bin/codex","/usr/local/bin/codex"],
    "opencode":["OpenCode","Coding agent","~/.local/bin/opencode","/usr/bin/opencode","/usr/local/bin/opencode"]
}

var names := {}
var revision := ""
var _encoded := {}
var _icons := {}

func update(result: Dictionary) -> Array:
    revision = str(int(result.revision))
    var rows := {}
    names.clear()
    _encoded.clear()
    _icons.clear()
    for kind: String in BUILTINS:
        var item: Array = BUILTINS[kind]
        for path: String in item.slice(2):
            if FileAccess.file_exists(path.replace("~",OS.get_environment("HOME"))):
                rows[kind] = {"name":item[0],"kind":kind,"comment":item[1],"keywords":kind+" "+item[1]}
                break
    for entry: Dictionary in result.apps:
        var kind: String = entry.kind
        if rows.has(kind):
            rows[kind].keywords += " "+entry.terms
        else:
            rows[kind] = {"name":entry.name,"kind":kind,"comment":"Linux app","keywords":entry.terms}
        if entry.get("icon",""): _encoded[kind] = entry.icon
    for kind: String in rows: names[kind] = rows[kind].name
    return rows.values()

func icon(kind: String) -> Texture2D:
    if _icons.has(kind): return _icons[kind]
    var png: String = _encoded.get(kind,"")
    if not png or png.length() > 65536: return null
    var image := Image.new()
    if image.load_png_from_buffer(Marshalls.base64_to_raw(png)) != OK: return null
    if image.get_width() > 128 or image.get_height() > 128: return null
    _icons[kind] = ImageTexture.create_from_image(image)
    return _icons[kind]
