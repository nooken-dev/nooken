extends Node3D
## Nooken's agents (the crew base Nooken shows at its computers) as penguins in the
## office, as in the original Atrium. They only show what each agent is doing:
## - "Needs you": waves; the first two come over and wait beside the player.
## - "Working": sits at a desk readout with a laptop, typing.
## - "Ready": stands at its own spot facing the room.
## Dismissed agents leave.

const TINTS := [Color("#e5a638"), Color("#36a592"), Color("#9a84bd"), Color("#e1845f"), Color("#6e94bd"), Color("#97b343")]
const BLACK := Color("#232d3a")
const WHITE := Color("#fff8df")
const WALK := 2.12
const HURRY := 3.12
const NEAR := 6.3
const FOLLOW := 12.

## id → {"root", "body", "wings", "feet", "folder", "laptop", "label", "home", "seed", "person", "appear"}
var crew := {}
var homes: Array[Vector3] = []
var work: Array[Vector3] = []
## Where the player is, or Vector3.INF when they're not in the office.
var player_at := Callable()
## func(from: Vector3, step: Vector3) -> Vector3, the walkable end of a step.
var walk := Callable()
## func(at: Vector3) -> float, the floor height there.
var floor_at := Callable()
var clock := 0.
var _materials := {}


## Spots in an arc in front of the board, and work spots by the desks.
func arrange(gather: Dictionary, desks: Array[Vector3]) -> void:
	homes.clear()
	work = desks
	if gather.is_empty(): return
	var center: Vector3 = gather.center
	var normal: Vector3 = gather.normal
	var side := normal.cross(Vector3.UP).normalized()
	for i in 8:
		var across := (-1. if i % 2 else 1.) * (1.6 + 1.25 * (i / 2))
		var out := 4.6 + .7 * (i % 3)
		var at := center + normal * out + side * across
		homes.append(Vector3(at.x, 0., at.z))
	for c: Dictionary in crew.values():
		c.home = homes[c.seed % homes.size()]


## Match the penguins to Nooken's agents.
func sync(people: Array) -> void:
	var shown := people.filter(func(p): return p is Dictionary and p.get("state") != "Offline")
	var ids := {}
	for p: Dictionary in shown: ids[str(p.id)] = true
	for id: String in crew.keys():
		if not ids.has(id):
			crew[id].root.queue_free()
			crew.erase(id)
	for i in shown.size():
		var p: Dictionary = shown[i]
		var id := str(p.id)
		if not crew.has(id):
			var seed := _free_seed()
			var c := _penguin(TINTS[seed % TINTS.size()])
			c.seed = seed
			c.home = homes[seed % homes.size()] if homes else Vector3.ZERO
			c.appear = clock
			c.root.name = "Penguin_" + id.validate_node_name()
			add_child(c.root)
			c.root.position = c.home
			crew[id] = c
		crew[id].person = p
		crew[id].label.text = str(p.get("name", "Agent")) + "\n" + _words(str(p.get("state", "")))
		crew[id].label.modulate = Color("#ffdd86") if p.get("state") == "Needs you" else Color("#fff9e9")


func _free_seed() -> int:
	var used := {}
	for c: Dictionary in crew.values(): used[c.seed] = true
	for i in 64:
		if not used.has(i): return i
	return crew.size()


## A state as its label shows it. The states themselves stay fixed names.
func _words(state: String) -> String:
	match state:
		"Needs you": return L10n.text("Needs you")
		"Working": return L10n.text("Working")
		"Ready": return L10n.text("Ready")
	return state


func state_of(id: String) -> String:
	return str(crew.get(id, {}).get("person", {}).get("state", ""))


## Where a penguin is headed now: beside the player, a desk, or its home.
func goal(c: Dictionary) -> Vector3:
	var state := str(c.person.get("state", ""))
	var me: Vector3 = player_at.call() if player_at.is_valid() else Vector3.INF
	var ready: bool = state == "Needs you" and c.seed < 2
	if ready and me.is_finite() and me.distance_to(c.root.position) < FOLLOW * 2. and _in_office(me):
		return me
	if state == "Working" and work: return work[c.seed % work.size()]
	return c.home


func _in_office(at: Vector3) -> bool:
	if homes.is_empty(): return true
	return Vector2(at.x - homes[0].x, at.z - homes[0].z).length() < FOLLOW


func _process(delta: float) -> void:
	clock += delta
	var me: Vector3 = player_at.call() if player_at.is_valid() else Vector3.INF
	for c: Dictionary in crew.values():
		var p: Vector3 = c.root.position
		var state := str(c.person.get("state", ""))
		var ready := state == "Needs you"
		var working := state == "Working"
		var target := goal(c)
		var following := target == me and me.is_finite()
		var to := Vector3(target.x - p.x, 0., target.z - p.z)
		var stop: float = (1.57 + c.seed * .14) if following else .17
		var moving := to.length() > stop
		if moving:
			var step := to.normalized() * minf(to.length() - stop * .5, delta * (HURRY if ready else WALK))
			var next: Vector3 = walk.call(p, step) if walk.is_valid() else p + step
			moving = next.distance_to(p) > .0001
			p = next
		var face := (me - p) if (following or not moving) and me.is_finite() and ready else to
		if face.length() > .01:
			var yaw := atan2(face.x, face.z)
			c.root.rotation.y = lerp_angle(c.root.rotation.y, yaw, 1. - exp(-delta * 6.7))
		p.y = floor_at.call(p) if floor_at.is_valid() else p.y
		c.root.position = p
		var birth := clampf((clock - c.appear) * 2.6, 0., 1.)
		c.root.scale = Vector3.ONE * .93 * (1. - pow(1. - birth, 3.) + sin(birth * PI) * .119)
		pose(c, clock + c.seed * .91, moving, ready, working and not moving)
		c.label.visible = ready or working or (me.is_finite() and me.distance_to(p) < NEAR)


## The original penguin's animation: bob, waddle, wave while waiting, type while working.
static func pose(c: Dictionary, t: float, moving: bool, waiting: bool, working: bool) -> void:
	var k := t * 9.
	var body: Node3D = c.body
	body.position.y = .055 + sin(t * 2.8) * .014 + (absf(sin(k)) * .059 if moving else 0.)
	body.rotation.z = .105 * sin(k) if moving else sin(t * 1.5) * .028
	body.rotation.y = sin(t * 1.2) * .046
	for foot: Array in c.feet:
		foot[0].rotation.x = sin(k) * foot[1] * .51 if moving else 0.
		foot[0].position.y = .073 + (.135 * maxf(0., sin(k) * foot[1]) if moving else 0.)
	for wing: Array in c.wings:
		var side: float = wing[1]
		wing[0].rotation.z = side * ((1.53 + .5 * sin(t * 7.)) if waiting and side < 0 else
			(.18 + (.3 * sin(k) if moving else .03 * sin(t * 3.))))
		wing[0].rotation.x = 0.
	c.folder.visible = not moving and not working
	c.laptop.visible = working
	body.rotation.x = .108 if working else 0.
	if working:
		for wing: Array in c.wings:
			wing[0].rotation.x = -1.102 + sin(13. * t + wing[1] * 2.) * .106
			wing[0].rotation.z = wing[1] * .25


func _material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = .78
		_materials[color] = material
	return _materials[color]


func _puff(parent: Node3D, color: Color, at: Vector3, radii: Vector3, roll := 0.) -> MeshInstance3D:
	var shape := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.
	sphere.height = 2.
	sphere.radial_segments = 16
	sphere.rings = 8
	shape.mesh = sphere
	shape.material_override = _material(color)
	shape.position = at
	shape.scale = radii
	shape.rotation.z = roll
	parent.add_child(shape)
	return shape


func _box(parent: Node3D, color: Color, at: Vector3, size: Vector3) -> MeshInstance3D:
	var shape := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	shape.mesh = box
	shape.material_override = _material(color)
	shape.position = at
	parent.add_child(shape)
	return shape


func _group(parent: Node3D, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.position = at
	parent.add_child(node)
	return node


## A penguin built like the original's: dark body, cream front, beak, feet,
## headphones and scarf in the agent's colour, a folder or a laptop.
func _penguin(tint: Color) -> Dictionary:
	var root := Node3D.new()
	var body := _group(root, Vector3(0, .06, 0))
	var wings := []
	var feet := []
	_puff(body, BLACK, Vector3(0, .454, 0), Vector3(.348, .434, .294))
	_puff(body, WHITE, Vector3(0, .409, .111), Vector3(.297, .361, .239))
	_puff(body, BLACK, Vector3(0, .841, -.006), Vector3(.378, .359, .336))
	for side: float in [-1., 1.]:
		_puff(body, WHITE, Vector3(side * .122, .805, .202), Vector3(.187, .239, .117), -side * .1)
		_puff(body, Color("#2c2631"), Vector3(side * .127, .855, .311), Vector3(.044, .064, .027))
		_puff(body, Color.WHITE, Vector3(side * .127 - .009, .877, .335), Vector3(.013, .016, .008))
		var wing := _group(body, Vector3(side * .293, .615, 0))
		_puff(wing, BLACK, Vector3(0, -.148, .026), Vector3(.084, .229, .109), side * .22)
		wings.append([wing, side])
		var foot := _group(root, Vector3(side * .141, .075, .046))
		_puff(foot, Color("#eb9a33"), Vector3(0, .003, .041), Vector3(.119, .071, .185))
		feet.append([foot, side])
		var cup := _group(body, Vector3(side * .355, .87, -.007))
		_puff(cup, Color("#4a4a4a"), Vector3.ZERO, Vector3(.085, .15, .139))
		_puff(cup, tint, Vector3(side * .038, 0, 0), Vector3(.073, .138, .128))
	_puff(body, Color("#f7ae3c"), Vector3(0, .739, .338), Vector3(.101, .05, .086))
	_puff(body, Color("#e5862b"), Vector3(0, .704, .33), Vector3(.079, .028, .065))
	var scarf := _puff(body, tint, Vector3(0, .642, .02), Vector3(.3, .045, .27))
	scarf.name = "Scarf"
	_box(body, tint, Vector3(0, .438, -.277), Vector3(.377, .32, .144))
	var folder := _group(body, Vector3(.112, .391, .365))
	_box(folder, Color("#f3bc66"), Vector3.ZERO, Vector3(.31, .22, .051))
	folder.rotation.z = .14
	var laptop := _group(root, Vector3(0, .58, .42))
	_box(laptop, Color("#253d46"), Vector3.ZERO, Vector3(.42, .025, .3))
	var lid := _box(laptop, Color("#253d46"), Vector3(0, .14, -.15), Vector3(.42, .28, .02))
	lid.rotation.x = -.25
	_box(laptop, Color("#a4e0cc"), Vector3(0, .14, -.138), Vector3(.37, .23, .005)).rotation.x = -.25
	var label := Label3D.new()
	label.position = Vector3(0, 1.45, 0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = .0035
	label.font_size = 44
	label.outline_size = 10
	label.outline_modulate = Color("#123c3e")
	label.no_depth_test = false
	root.add_child(label)
	return {"root": root, "body": body, "wings": wings, "feet": feet, "folder": folder, "laptop": laptop, "label": label,
		"home": Vector3.ZERO, "seed": 0, "person": {}, "appear": 0.}
