extends "res://world/people/actor.gd"
## Bind a ZIP visitor's rigid model to the shared crew rig.
const JOINTS := [&"Head", &"ArmL", &"ForearmL", &"HandL", &"ArmR", &"ForearmR", &"HandR",
    &"ThighL", &"CalfL", &"FootL", &"ThighR", &"CalfR", &"FootR"]

var artwork: PackedScene


func setup(_which := "", outfit := 0) -> void:
    super.setup("otter", outfit)


func _prepare_appearance() -> void:
    _model.scale = Vector3.ONE
    _upright_model = _model.transform
    for part: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
        if part in [_part.Notebook, _part.Pencil]: continue
        part.layers = 0
        part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var art := artwork.instantiate() as Node3D
    _model.add_child(art)
    for node: Node3D in art.find_children("*", "Node3D", true, false):
        if node.name in JOINTS: node.reparent(_part[node.name])
    art.reparent(_part.Body)
