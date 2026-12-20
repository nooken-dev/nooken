extends Node3D
## Shared timing and attachment points for ground routines. The worker owns
## the route. Each act controls only its own props and the visitor's pose.
signal sounded(cue: String)

const Art := preload("res://people/attention_art.gd")
const U := preload("res://ui/paint.gd")
var camera: Camera3D
var routine: int
var retiring := false
var hand := 0
var side := -1.
var duration: float
var elapsed := .0
var time := .0
var cycle := 0
var lift := .0
var crouch := .0
var dangle := .0
var gaze := Vector3.ZERO
var brows := .0
var palms := [Vector3.ZERO, Vector3.ZERO]
var head := Vector3.ZERO
var _previous := -.001

func _init(period: float) -> void:
    duration = period
    hide()

func advance(dt: float) -> void:
    elapsed += dt
    _previous = time
    time = fposmod(elapsed, duration)
    if time < _previous: cycle += 1
    _motion()
    if lift <= .0: retiring = false

func crossed(beat: float) -> bool:
    return (_previous < beat and time >= beat) if time >= _previous else (_previous < beat or time >= beat)

func window(start: float, up: float, down: float, end: float) -> float:
    return smoothstep(start, up, time) * (1. - smoothstep(down, end, time))

func _motion() -> void:
    pass

func gesture(_field, _body: Node3D) -> void:
    pass

func attach(actor) -> void:
    global_transform = actor.global_transform
    for i in 2:
        palms[i] = to_local(actor._model.to_global(actor._palms[i]))
    head = to_local(actor.head_center())
    _place()
    show()

func _place() -> void:
    pass

func finish_landing() -> bool:
    retiring = lift > .0
    return retiring

static func paint(key: String, glow := .0) -> StandardMaterial3D:
    return Art.paint(StringName("attention_acts." + key), glow)

static func group(parent: Node3D, title: String, at := Vector3.ZERO) -> Node3D:
    var node := Node3D.new()
    node.name = title
    node.position = at
    parent.add_child(node)
    return node

static func block(parent: Node3D, title: String, center: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
    var mesh := BoxMesh.new()
    mesh.size = size
    var part := Art.piece(parent, title, mesh, material)
    part.position = center
    return part

static func bead(parent: Node3D, title: String, center: Vector3, radius: float, material: Material) -> MeshInstance3D:
    var mesh := SphereMesh.new()
    mesh.radius = radius
    mesh.height = radius * 2.
    mesh.radial_segments = 18
    mesh.rings = 10
    var part := Art.piece(parent, title, mesh, material)
    part.position = center
    return part

static func ring(parent: Node3D, title: String, center: Vector3, radius: float, tube: float, material: Material) -> MeshInstance3D:
    var mesh := TorusMesh.new()
    mesh.inner_radius = radius - tube
    mesh.outer_radius = radius + tube
    mesh.rings = 28
    mesh.ring_segments = 8
    var part := Art.piece(parent, title, mesh, material)
    part.position = center
    return part
