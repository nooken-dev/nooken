extends SceneTree
## Run after importing the meadow with Godot 4.8. See README.md.

const Pieces := preload("res://world/scenery/pieces.gd")
const OUTPUT := "res://world/scenery/grass_coast.res"


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	if not Pieces.mesh_for("coast/meadow"):
		push_error("Import the meadow with Godot before baking the grass shoreline.")
		quit(1)
		return
	# Bay preloads the result through Grass. Satisfy that dependency in memory
	# before loading Bay so we can regenerate even with no previous bake.
	var blank := Image.create_empty(1, 1, false, Image.FORMAT_R8)
	blank.take_over_path(OUTPUT)
	var bay := load("res://world/scenery/bay.gd").new() as Node3D
	root.add_child(bay)
	bay.setup()
	var ppm: int = bay.grass.PPM
	var size: Vector2i = bay.grass.FIELD * ppm
	var coast := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	coast.fill(Color.WHITE)
	# The beach slopes down to the lip. grass.gdshader decodes this drop
	# from the same channel that clips blades at the water's edge.
	for y in size.y:
		for x in size.x:
			var p := (Vector2(x, y) + Vector2(.5, .5) - Vector2(size) * .5) / ppm
			if absf(p.x) < bay.FLAT.x and absf(p.y) < bay.FLAT.y:
				continue
			var level: float = bay.ground_height(p)
			coast.set_pixel(x, y, Color(clampf(1. + level * 7., 0., 1.), 0., 0.))
	bay.free()
	quit(ResourceSaver.save(coast, OUTPUT, ResourceSaver.FLAG_COMPRESS))
