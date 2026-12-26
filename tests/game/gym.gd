extends SceneTree
## Run a staged QA build with --script res://qa/gym.gd.
const Workbench := preload("res://qa/gym/workbench.gd")
const Check := preload("res://qa/gym/check.gd")


func _initialize() -> void:
    root.title = "Landside  ·  Art Gym"
    root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
    root.min_size = Vector2i(1000, 654)
    root.gui_embed_subwindows = true
    Engine.max_fps = 60
    _start.call_deferred()


func _start() -> void:
    var art := Workbench.new()
    root.add_child(art)
    if "--gym-check" in OS.get_cmdline_user_args():
        var check := Check.new()
        var result := await check.run(art)
        quit(result)
