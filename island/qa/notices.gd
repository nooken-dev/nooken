extends SceneTree

# Preserve the engine's own attribution list from the exact binary exported.
func _initialize():
    var dest=ProjectSettings.globalize_path("res://../target/godot/Godot.txt")
    var out=FileAccess.open(dest,FileAccess.WRITE)
    if not out:
        push_error("Cannot write engine notices.")
        quit(1)
        return
    out.store_line(Engine.get_license_text())
    out.store_line("\nThird-party notices from Godot "+Engine.get_version_info().string+"\n")
    for component in Engine.get_copyright_info():
        out.store_line(component.name)
        for part in component.parts:
            out.store_line("  "+", ".join(part.files))
            for person in part.copyright:out.store_line("  "+person)
            out.store_line("  "+part.license+"\n")
    var licenses=Engine.get_license_info()
    var names=licenses.keys()
    names.sort()
    for key in names:
        out.store_line("\n"+key+"\n")
        out.store_line(licenses[key])
    print("Notices ",names.size()," licenses, ",out.get_position()," bytes")
    out.close()
    quit(0)

