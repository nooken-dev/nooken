extends RefCounted
## Fit the existing arched glazing once at the end of Stage._interior().
## The room owns one observer and one material. The individual window panes
## retain their original mesh, cutaway logic, frame depth and visibility.

const WINDOW := preload("res://views/window.gdshader")
const HEDGE := preload("res://views/hedge.png")
const REGIONS := ["bay", "coral", "alpine", "autumn", "mist"]


class Observer extends Node:
    var stage
    var glass := ShaderMaterial.new()
    var last_mode := ""
    var last_time := -1.

    func _process(_dt:float) -> void:
        if stage.night != last_time:
            last_time = stage.night
            glass.set_shader_parameter("evening", last_time)
        if stage.weather.mode != last_mode:
            last_mode = stage.weather.mode
            glass.set_shader_parameter("weather", 2 if last_mode == "Snow" else int(last_mode == "Rain"))


static func fit(stage:Node3D, shell:Node3D = null) -> void:
    if shell == null: shell = stage.room_shell
    var watcher:Observer
    for wall:Node3D in shell.get_children():
        if wall.get_meta("section","") != "window":
            continue
        var pane := wall.get_node_or_null("Glass") as MeshInstance3D
        if not pane:
            continue
        if not watcher:
            var region:String = stage.db.region_style()
            if region not in REGIONS:
                region = "bay"
            watcher = Observer.new()
            watcher.stage = stage
            watcher.name = "WindowViews"
            watcher.glass.shader = WINDOW
            watcher.glass.set_shader_parameter("strokes",preload("res://world/scenery/strokes.res"))
            watcher.glass.set_shader_parameter("panorama", load("res://views/%s.jpg" % region))
            watcher.glass.set_shader_parameter("hedge", HEDGE)
            watcher.glass.set_shader_parameter("season", REGIONS.find(region))
            watcher._process(0.)
            pane.add_child(watcher)
        # Rear windows look over the regional headland. Side windows face
        # the village, with adjacent sashes looking down the same lane.
        var town := absf(wall.position.x) > 3.1
        var offset := wall.position.dot(wall.basis.x)
        var right := offset > 0. if absf(offset) > .01 else wall.position.x > 0.
        var center := (.70 if right else .30) if town else (.433 if right else .630)
        var hedge := (.602 if right else .405) if town else (.44 if right else .575)
        pane.material_override = watcher.glass
        pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        pane.set_instance_shader_parameter("outlook",Vector3(float(town),center,hedge))

