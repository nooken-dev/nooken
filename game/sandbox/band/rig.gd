extends RefCounted
## Rigid pivot chains with planted feet and joint bends solved in two segments.

const Art := preload("res://sandbox/band/mesh.gd")
const Wardrobe := preload("res://sandbox/band/wardrobe.gd")

const NAMES := ["Singer", "Drummer", "Guitarist", "Bassist"]
# Shoulders, torso height, depth, head width.
const BODY := [
    Vector4(.211, .461, .134, 1.00),
    Vector4(.289, .475, .182, 1.12),
    Vector4(.190, .391, .132, .96),
    Vector4(.218, .494, .140, 1.01),
]
# Upper segment, lower segment, breadth, footwear or shoulder adjustment.
const LEGS := [
    Vector4(.463, .442, .099, .285),
    Vector4(.317, .325, .113, .303),
    Vector4(.350, .343, .104, .270),
    Vector4(.490, .441, .099, .316),
]
const ARMS := [
    Vector4(.297, .295, .067, .036),
    Vector4(.319, .312, .097, .032),
    Vector4(.254, .244, .070, .019),
    Vector4(.298, .283, .076, .036),
]
const HIPS := [.968, .615, .647, .976]


class Chain:
    var upper: Node3D
    var lower: Node3D
    var tip: Node3D
    var first: float
    var second: float

    func _init(parent: Node3D, label: String, dimensions: Vector4) -> void:
        first = dimensions.x
        second = dimensions.y
        upper = Node3D.new()
        upper.name = label
        parent.add_child(upper)
        lower = Node3D.new()
        lower.name = "Joint"
        upper.add_child(lower)
        tip = Node3D.new()
        tip.name = "End"
        lower.add_child(tip)

    func reach(origin: Vector3, goal: Vector3, bend: Vector3, tip_basis: Basis) -> void:
        var span := goal - origin
        var distance := clampf(span.length(), absf(first - second) + .003, first + second - .003)
        var axis := span.normalized()
        var pole := bend.slide(axis).normalized()
        var along := (first * first - second * second + distance * distance) / (2. * distance)
        var offset := sqrt(maxf(0., first * first - along * along))
        var elbow := origin + axis * along + pole * offset
        var end := origin + axis * distance
        var hinge := axis.cross(pole).normalized()
        var upper_pose := _segment(origin, elbow, hinge)
        var lower_pose := _segment(elbow, end, hinge)
        upper.transform = upper_pose
        lower.transform = upper_pose.inverse() * lower_pose
        tip.transform = lower_pose.inverse() * Transform3D(tip_basis, end)

    func _segment(start: Vector3, end: Vector3, hinge: Vector3) -> Transform3D:
        var up := (start - end).normalized()
        return Transform3D(Basis(hinge, up, hinge.cross(up)), start)


var root: Node3D
var chest: Node3D
var head: Node3D
var mouth: Node3D
var guitar: Node3D
var shoulders: Vector2

var _arms: Array[Chain]
var _legs: Array[Chain]


func _init(parent: Node3D, art: Art, role: Wardrobe.Role) -> void:
    var outfit := Wardrobe.new(art, role)
    var trunk: Vector4 = BODY[role]
    var arm: Vector4 = ARMS[role]
    var leg: Vector4 = LEGS[role]
    shoulders = Vector2(trunk.x + .008, trunk.y - arm.w)
    root = pivot(parent, NAMES[role])
    chest = pivot(root, "Torso", Vector3(0, HIPS[role], 0))
    outfit.torso(chest, trunk.x, trunk.y, trunk.z)
    head = pivot(chest, "Head", Vector3(0, trunk.y + .068, .005))
    head.scale = Vector3(trunk.w, 1., trunk.w)
    mouth = outfit.head(head)
    for index in 2:
        var side := -1. if index == 0 else 1.
        var prefix := "Right" if side < 0. else "Left"
        var arm_chain := Chain.new(chest, prefix + "Arm", arm)
        outfit.upper_arm(arm_chain.upper, arm.x, arm.z)
        outfit.forearm(arm_chain.lower, arm.y, arm.z)
        outfit.hand(arm_chain.tip, arm.z * .81, side)
        _arms.append(arm_chain)
        var leg_chain := Chain.new(root, prefix + "Leg", leg)
        outfit.thigh(leg_chain.upper, leg.x, leg.z)
        outfit.shin(leg_chain.lower, leg.y, leg.z)
        outfit.shoe(leg_chain.tip, leg.z * 1.72, leg.w)
        _legs.append(leg_chain)


func stand(height: float, lean: Vector3, shift: Vector3, left_foot: Vector3,
        right_foot: Vector3, stance: float) -> void:
    chest.position = Vector3(0, height, 0) + shift
    chest.rotation = lean
    for index in 2:
        var side := -1. if index == 0 else 1.
        var foot := left_foot if index == 0 else right_foot
        var hip := chest.transform * Vector3(shoulders.x * side * .64, -.042, 0.)
        var shoe_angle := .16 * side
        _legs[index].reach(hip, foot, Vector3(side * stance, .0, 1.),
            Basis(Vector3.UP, shoe_angle))


func arm(index: int, hand: Vector3, bend: Vector3, grip := Basis.IDENTITY) -> void:
    var side := -1. if index == 0 else 1.
    var shoulder := Vector3(side * shoulders.x, shoulders.y, .001)
    _arms[index].reach(shoulder, hand, bend, grip)


static func pivot(parent: Node3D, label: String, offset := Vector3.ZERO) -> Node3D:
    var part := Node3D.new()
    part.name = label
    part.position = offset
    parent.add_child(part)
    return part
