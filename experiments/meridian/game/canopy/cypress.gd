extends "res://canopy/sprig.gd"


func _ready() -> void:
	_start(&"Cypress")


static func plant(parent: Node3D, transforms: Array[Transform3D]) -> MultiMeshInstance3D:
	return _plant(parent, transforms, &"Cypress")
