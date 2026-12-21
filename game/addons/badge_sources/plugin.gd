@tool
extends EditorPlugin

class BadgeExport extends EditorExportPlugin:
    func _get_name() -> String:
        return "Badge sources"

    func _export_begin(_features: PackedStringArray, _debug: bool, _path: String, _flags: int) -> void:
        for file in DirAccess.get_files_at("res://assets/badges"):
            if file.get_extension() != "svg": continue
            # Godot remaps SVG paths to imported textures. Keep source beside those textures.
            var path := "res://assets/badges/"+file
            add_file(path+".source",FileAccess.get_file_as_bytes(path),false)


var _exporter: BadgeExport


func _enter_tree() -> void:
    _exporter = BadgeExport.new()
    add_export_plugin(_exporter)


func _exit_tree() -> void:
    remove_export_plugin(_exporter)
