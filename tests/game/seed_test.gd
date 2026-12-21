extends SceneTree
func _initialize():
    var db=preload("res://runtime/state.gd").new()
    var err=db.setup(ProjectSettings.globalize_path("res://../target/godot/cases").simplify_path().path_join(str(randi())).path_join(str(Time.get_ticks_usec())))
    print("Save revision ",db.revision," with ",db.objects.size()," objects, ",db.tiles.size()," tiles. ",err)
    if err:
        var f=FileAccess.open(ProjectSettings.globalize_path("res://../target/godot/seed-qa.json").simplify_path(),FileAccess.WRITE)
        f.store_string(JSON.stringify(load("res://runtime/seed.gd").make(db)))
        f.close()
    quit(0 if not err else 1)
