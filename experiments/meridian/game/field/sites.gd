extends Node3D
## Landmark order is shared with the three desk buttons in the title bar.
const Terrain := preload("res://field/terrain.gd")
const Station := preload("res://atelier/station.gd")
const TreeModel := preload("res://canopy/tree.gd")
const SPACE_NAMES := ["Studio", "Archive", "Lookout"]
const DESKS := [
	Vector3(5.62, -0.73, 5.40),
	Vector3(17.35, -0.48, -25.2),
	Vector3(-40.0, 0.91, -42.0),
]
const TINTS := [Color("197772"), Color("b74e36"), Color("db8a25")]

var stations: Array[Station] = []


func build(hill: Terrain) -> void:
	name = "Waystations"
	for i in DESKS.size():
		var p: Vector3 = DESKS[i]
		var station := Station.new()
		station.tint = TINTS[i]
		station.name = SPACE_NAMES[i]
		station.position = hill.point(p.x,p.z)
		if i == 2:
			station.position.y = -1.25
		station.rotation.y = p.y
		add_child(station)
		station.display.set_meta("private",true)
		stations.append(station)
	# x, z, size, rotation. A negative scale selects the saffron palette.
	var trees: Array[Vector4] = [
		Vector4(11.4,4.56,-1.28,0.32), Vector4(-6.3,9.45,1.07,4.32),
		Vector4(12.85,-8.6,0.95,2.33), Vector4(15.6,-9.35,0.68,1.43),
		Vector4(1.51,-17.4,-0.71,0.60), Vector4(20.8,-25.9,-1.14,0.12),
		Vector4(23.2,-29.1,0.74,4.7), Vector4(6.32,-39.3,0.94,1.97),
		Vector4(30.3,-8.4,1.2,1.2), Vector4(32.1,13.5,-1.55,0.0),
		Vector4(24.3,27.6,1.21,1.6), Vector4(10.0,17.5,0.96,2.72),
		Vector4(-9.5,25.7,-1.1,2.0), Vector4(-6.6,29.2,0.85,1.8),
		Vector4(-4.4,19.45,0.92,0.35),Vector4(-41.85,-43.3,-1.06,0.6)
	]
	for i in trees.size():
		var p := trees[i]
		var tree := TreeModel.new()
		tree.position = hill.point(p.x, p.y,-0.03)
		if i == trees.size()-1:
			tree.position.y = -1.28
		tree.rotation.y = p.w
		tree.variant = int(i%3 != 2)
		tree.autumn = p.z < 0.0
		tree.scale = Vector3.ONE * absf(p.z)
		add_child(tree)
		var trunk := StaticBody3D.new()
		var collision := CollisionShape3D.new()
		var wood := CylinderShape3D.new()
		wood.height = 3.6
		wood.radius = 0.32*absf(p.z)
		collision.shape = wood
		collision.position.y = 1.15
		trunk.position = tree.position
		trunk.add_child(collision)
		add_child(trunk)


func close_to(p: Vector3, radius := 3.0) -> int:
	for i in stations.size():
		if stations[i].global_position.distance_to(p) <= radius:
			return i
	return -1


func hit(camera: Camera3D, mouse: Vector2) -> int:
	var start := camera.project_ray_origin(mouse)
	var direction := camera.project_ray_normal(mouse)
	for i in stations.size():
		var panel := stations[i].display
		var normal := panel.global_basis.z
		if direction.dot(normal) > -0.01:
			continue
		var crossing: Variant = Plane(normal,panel.global_position).intersects_ray(start,direction)
		if crossing == null:
			continue
		var point := panel.to_local(crossing)
		if absf(point.x) <= 0.72 and absf(point.y) <= 0.45:
			var cast := PhysicsRayQueryParameters3D.create(start,crossing+normal*0.04,1)
			if get_world_3d().direct_space_state.intersect_ray(cast).is_empty():
				return i
	return -1
