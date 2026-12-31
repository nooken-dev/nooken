extends RefCounted
## Invoked only for a bridge-authenticated first-party ZIP after player approval.
## Resource packs cannot be unmounted. Retain a private snapshot for the life of
## the process and never let a replacement resolve scripts from an older mount.
static var _mounted: Dictionary[String, Dictionary] = {}


static func entry(id: String, digest: String, bytes: PackedByteArray) -> Dictionary:
    if _mounted.has(id):
        if _mounted[id].digest != digest:
            return {"error": L10n.text("Restart Nooken to load the updated native plugin.")}
        return _mounted[id]
    var prefix := "plugins/native/" + id.trim_prefix("nooken.") + "/"
    var failure := {"error": L10n.text("Could not load the verified native plugin.")}
    # Mount only the already verified in-memory payload, never the download or
    # the replaceable profile ZIP. FileAccess deletes its temporary file on close.
    var snapshot := FileAccess.create_temp(FileAccess.READ_WRITE, "nooken-plugin-", "zip")
    if not snapshot or not snapshot.store_buffer(bytes): return failure
    snapshot.flush()
    var path := snapshot.get_path_absolute()
    var pack := ZIPReader.new()
    if pack.open(path) != OK: return failure
    var files := pack.get_files()
    pack.close()
    var main := prefix + "plugin.gd"
    if not files.has(main): return failure
    for file: String in files:
        var relative := file.trim_prefix(prefix)
        if not file.begins_with(prefix) or relative.is_absolute_path() or "\\" in relative \
                or "." in relative.split("/") or ".." in relative.split("/") or "" in relative.split("/") \
                or FileAccess.file_exists("res://" + file):
            return failure
    if FileAccess.get_file_as_bytes(path) != bytes or not ProjectSettings.load_resource_pack(path, false):
        return failure
    var script := load("res://" + main) as GDScript
    if not script or not script.can_instantiate() or not ClassDB.is_parent_class(script.get_instance_base_type(), &"Node"):
        return failure
    _mounted[id] = {"digest": digest, "script": script, "snapshot": snapshot}
    return _mounted[id]
