extends RefCounted
## One small mesh for all birds, including the tails, keel, wrist and flight
## feathers. UV.x identifies each bird and UV.y weights its two wing joints.
const Geometry := preload("res://field/geometry.gd")
const BLUE := Color("142e46")
const GREY := Color("304359")
const DOWN := Color("d4c2ab")


func build(parent: Node3D) -> void:
	var flock := Geometry.new()
	for bird in 9:
		var start := flock.points.size()
		var bill := Vector3(0.37,-0.003,0.0)
		var neck := Vector3(0.15,0.068,0.0)
		var breast := Vector3(0.12,-0.089,0.0)
		var tail := Vector3(-0.34,0,0.0)
		for side: float in [-1.0,1.0]:
			var joint := Vector3(0.055,0.005,0.087*side)
			flock.tri(bill,neck,joint,BLUE)
			flock.tri(bill,joint,breast,DOWN)
			flock.tri(joint,tail,breast,GREY)
			flock.tri(joint,neck,tail,BLUE)
			flock.tri(joint*0.32,Vector3(-0.51,0,0.143*side),tail,GREY)
			var wrist := Vector3(0.117,0.09,0.412*side)
			var elbow := Vector3(-0.129,0.046,0.39*side)
			var outer := Vector3(-0.164,0.02,0.74*side)
			flock.quad(Vector3(-0.118,0.012,0.041*side),joint+Vector3.RIGHT*0.094,wrist,elbow,GREY)
			flock.quad(wrist,elbow,outer,Vector3(0.055,0.065,0.625*side),BLUE)
			flock.tri(outer,Vector3(-0.266,-0.025,0.865*side),Vector3(0.055,0.065,0.625*side),BLUE)
		for i in range(start,flock.points.size()):
			var a := absf(flock.points[i].z)
			flock.tex[i] = Vector2(float(bird),smoothstep(0.15,0.73,a))
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://field/swifts.gdshader")
	var flock_mesh := flock.finish(parent,"Thermal",paint)
	flock_mesh.custom_aabb = AABB(Vector3(-66,2,-85),Vector3(94,21,67))
	flock_mesh.set_meta("animated_sky",true)
