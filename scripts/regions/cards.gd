extends SceneTree
## Render the five style cards from the real offshore compositions. Disable
## furnished rooms, player content, UI, paths, and generated garden visitors.
const Stage := preload("res://world/stage.gd")
const State := preload("res://runtime/state.gd")
const SHOTS := {
    "bay": [Vector3(1.791,1.421,-13.958),Vector3(1.284,1.89,-30.658),42.1,.016],
    "coral": [Vector3(-.576,1.518,-14.234),Vector3(-.10,1.497,-31.575),42.3,.0],
    "alpine": [Vector3(.23,1.428,-14.238),Vector3(.008,1.914,-31.575),41.67,.047],
    "autumn": [Vector3(-.812,1.712,-14.535),Vector3(.012,1.677,-31.575),42.43,.244],
    "mist": [Vector3(1.059,1.524,-14.616),Vector3(-.096,1.85,-31.575),42.36,.694]
}
var stage := Stage.new()
var db := State.new()
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")


func _initialize() -> void:
    render.call_deferred()


func render() -> void:
    if not output.ends_with("/target/regions"):
        printerr("Use an isolated copy under target/regions/island only.")
        stage.free()
        quit(1)
        return
    var issue := db.setup(output.path_join("qa-%s-%s" % [Time.get_ticks_usec(),randi()]))
    if issue:
        printerr(issue)
        stage.free()
        quit(1)
        return
    root.add_child(stage)
    stage.setup(db)
    stage.table.hide()
    stage.player.hide()
    stage.ground.hide()
    for actor in stage.visitors.values():
        actor.actor.hide()
    stage.ecology.set_process(false)
    for butterfly in stage.ecology.butterflies:
        butterfly.hide()
    stage.weather.set_weather("Clear")
    stage.light.set_quality(3)
    stage.light.focus(17.,false)
    root.scaling_3d_scale = 2.
    var folder := output.path_join("previews")
    DirAccess.make_dir_recursive_absolute(folder)
    var failed := 0
    for style: String in SHOTS:
        var shot: Array = SHOTS[style]
        stage.bay.set_region(style)
        stage.lighting(shot[3])
        stage.camera.position = shot[0]
        stage.camera.look_at(shot[1])
        stage.camera.fov = shot[2]
        for _k in 9:
            await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        if image.get_size()!=Vector2i(420,260):
            printerr("Expected 420x260 capture, got ", image.get_size())
            failed += 1
            break
        var code := image.save_jpg(folder.path_join(style+".jpg"),.968)
        if code!=OK:
            printerr(code)
            failed += 1
        print(style," ",image.get_size()," -> ",folder)
    await preload("res://release_stage.gd").finish(self, stage, db)
    quit(1 if failed else 0)
