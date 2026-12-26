extends Node3D
## A ZIP character can play its own clips or bind rigid artwork to the host rig.

const Courier := preload("res://world/people/courier.gd")
const CharacterAnimation := preload("res://world/people/character_animation.gd")
const JOINTS := [&"Head", &"ArmL", &"ForearmL", &"HandL", &"ArmR", &"ForearmR", &"HandR",
    &"ThighL", &"CalfL", &"FootL", &"ThighR", &"CalfR", &"FootR"]
const MAX_HEIGHT := 1.6
const MAX_RADIUS := .5

class Part:
    var node: Node3D
    var bone: int
    var offset: Transform3D

var _skeleton: Skeleton3D
var _parts: Array[Part] = []
var animation: CharacterAnimation


static func pack(scene: Node3D, bounds: AABB) -> PackedScene:
    var center := bounds.get_center()
    var radius := Vector2(bounds.size.x, bounds.size.z).length() * .5
    var factor := 1. / maxf(1., maxf(bounds.size.y / MAX_HEIGHT, radius / MAX_RADIUS))
    var root := Node3D.new()
    root.name = "CharacterArt"
    root.add_child(scene)
    root.transform = Transform3D(Basis.from_scale(Vector3.ONE * factor),
        -Vector3(center.x, bounds.position.y, center.z) * factor)
    scene.owner = root
    for child: Node in scene.find_children("*", "", true, false):
        child.owner = root
    var artwork := PackedScene.new()
    var result := artwork.pack(root)
    root.free()
    return artwork if result == OK else null


func setup(artwork: PackedScene, skeleton: Skeleton3D) -> void:
    _skeleton = skeleton
    var art := artwork.instantiate() as Node3D
    add_child(art)
    var mixers := art.find_children("*", "AnimationPlayer", true, false)
    if not mixers.is_empty():
        animation = CharacterAnimation.new()
        animation.setup(art, mixers[0])
        return
    var from_world := skeleton.global_transform.affine_inverse()
    # The unbound artwork rides with the torso. Bind each named part directly
    # so a parent's squash or stretch never compounds on a separately posed joint.
    _bind(art, &"Body", from_world)
    for child: Node3D in art.find_children("*", "Node3D", true, false):
        if child.name in JOINTS:
            _bind(child, child.name, from_world)
            child.reparent(self)
    pose()


func _bind(node: Node3D, joint: StringName, from_world: Transform3D) -> void:
    var part := Part.new()
    part.node = node
    part.bone = _skeleton.find_bone(joint)
    part.offset = Courier.controller_rest(_skeleton, joint).affine_inverse() * from_world * node.global_transform
    _parts.append(part)


func pose() -> void:
    var to_world := _skeleton.global_transform
    for part in _parts:
        part.node.global_transform = to_world * _skeleton.get_bone_global_pose(part.bone) * part.offset


func travel(progress: float) -> void:
    if animation: animation.sample(&"travel", progress)
    else: pose()
