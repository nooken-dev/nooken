extends RefCounted
## Only Linux opens the MCP inbox. The request nonce and reply destination
## stay here, including when the renderer runs on the Windows host.
const PRIVATE := FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER
const PLUGINS := "plugins.json"
const PLUGINS_PENDING := "plugins.pending"
var inbox := ""
var _pending := ""

func open_inbox() -> bool:
    if inbox or OS.get_name() != "Linux":
        return false
    var runtime := OS.get_environment("XDG_RUNTIME_DIR")
    if not runtime.is_absolute_path() or FileAccess.get_unix_permissions(runtime) != PRIVATE:
        push_warning("Landside MCP requires a private XDG runtime directory.")
        return false
    var nonce := Crypto.new().generate_random_bytes(16).hex_encode()
    var folder := runtime.path_join("puffin-mcp-%d-%s" % [OS.get_process_id(),nonce])
    if DirAccess.make_dir_absolute(folder) != OK or FileAccess.set_unix_permissions(folder, PRIVATE) != OK:
        push_warning("Cannot open a private Landside MCP session.")
        return false
    inbox = folder
    return true

func close_inbox() -> void:
    if inbox:
        for name_ in DirAccess.get_files_at(inbox):
            if _known(name_) or name_ in [PLUGINS, PLUGINS_PENDING]:
                DirAccess.remove_absolute(inbox.path_join(name_))
        DirAccess.remove_absolute(inbox)
    inbox = ""
    _pending = ""

func _known(file: String) -> bool:
    return file.length() == 36 and file.left(32).is_valid_hex_number() and file.right(4) in [".req",".res",".tmp"]

func publish_plugins(ids: Array) -> void:
    if not inbox: return
    var temporary := inbox.path_join(PLUGINS_PENDING)
    var file := FileAccess.open(temporary, FileAccess.WRITE)
    if not file: return
    var written := file.store_string(JSON.stringify(ids))
    file.close()
    if written: DirAccess.rename_absolute(temporary, inbox.path_join(PLUGINS))

func take_request() -> Dictionary:
    if not inbox: return {}
    # Only process one command per interval, including failed commands.
    # A stalled game must never replay old placement requests.
    var dir := DirAccess.open(inbox)
    if not dir: return {}
    for file in dir.get_files():
        if not _known(file) or dir.is_link(file): continue
        if not file.ends_with(".req"):
            if Time.get_unix_time_from_system() - FileAccess.get_modified_time(inbox.path_join(file)) > 15:
                dir.remove(file)
            continue
        var f := FileAccess.open(inbox.path_join(file), FileAccess.READ)
        if not f: continue
        var body = JSON.parse_string(f.get_as_text()) if f.get_length() <= 131072 else null
        f.close()
        if dir.remove(file) != OK: continue
        if not body is Dictionary: continue
        var now_utc := Time.get_unix_time_from_system()
        var expiry = body.get("expiry")
        if not (expiry is float or expiry is int) or not is_finite(expiry) or expiry < now_utc or expiry > now_utc + 5.: continue
        _pending = file.left(32)
        return body
    return {}

func send_result(result: Dictionary) -> void:
    if not inbox or not _pending: return
    var target := _pending + ".res"
    _pending = ""
    var temp := Crypto.new().generate_random_bytes(16).hex_encode() + ".tmp"
    var output := FileAccess.open(inbox.path_join(temp),FileAccess.WRITE)
    if output:
        output.store_string(JSON.stringify(result))
        output.close()
        DirAccess.rename_absolute(inbox.path_join(temp), inbox.path_join(target))
