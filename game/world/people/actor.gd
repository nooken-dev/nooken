extends Node3D
## Pose-driven character. The owner supplies heading and distance per second.
## Local +Z points forward, +Y points up, (0,0,0) is centered on the ground.

const Config := preload("res://config/game_config.gd")
# The original cap remains teal. Other couriers use distinct caps, cuffs
# and apron panels even against an overcast sky. Leave faces and fur alone.
const _UNIFORM_SLOTS := [44, 45, 47, 38, 57, 63, 40]
const _UNIFORMS := [
	[],
	["7554b5", "ceb5ff", "3e315d", "ff9683", "d7786b", "a54551", "ffb08b"],
	["db573b", "ffce83", "763129", "9fd279", "67a96e", "307267", "fff29e"],
	["3373be", "83daf3", "213960", "f699c2", "d96c99", "983966", "ff9caa"]
]
const Courier = preload("res://world/people/courier.gd")
const Bramble = preload("res://world/people/bramble_rig.gd")
const PlayableModel := preload("res://world/people/playable_model.gd")
const _FABRIC := preload("res://world/people/fabric.gdshader")
const _FABRIC_CACHE_LIMIT := 128
const _SWATCHES := preload("res://world/people/palettes.gd").SWATCHES
const _COATS := preload("res://world/people/palettes.gd").COATS
const _WARDROBE := preload("res://world/people/agent_wardrobe.gd")
const AGENT_PALETTES := _WARDROBE.PALETTE_COUNT
const AGENT_ACCESSORIES := _WARDROBE.COUNT
const AGENT_ACCENTS := _WARDROBE.ACCENTS
const _MODELS := {
	"player": preload("res://world/people/player.glb"),
	"otter": preload("res://world/people/otter.glb"),
	# Bramble and Pip share contact targets, the notebook and the task props.
	"bramble": preload("res://world/people/otter.glb"),
	"fox": preload("res://world/people/fox.glb"),
	"red_panda": preload("res://world/people/red_panda.glb"),
	"rabbit": preload("res://world/people/rabbit.glb"),
	"auk": preload("res://world/people/auk.glb"),
	"owl": preload("res://world/people/owl.glb"),
	"axolotl": preload("res://world/people/axolotl.glb")
}
# Plugin characters registered at runtime. Each kind is "plugin.id:character" and maps to
# a Callable that builds a fresh Node3D whose "Root" child follows the crew's part names.
static var _plugin_models: Dictionary[String, Callable] = {}
static var _plugin_scales: Dictionary[String, float] = {}
const _SIDES := ["L", "R"]
const _GAIT := preload("res://world/people/gait.gd")
const _DAILY := preload("res://world/people/gestures.gd")
const _WALLS := preload("res://world/people/clearance.gd")
const _TASK := preload("res://world/people/task_pose.gd")
const _BARREL := Vector3(.136, .226, .101)
const _POSE_RATE := 16.5
# Arm proportions come from the rig. A plugin character may bring its own.
var _forearm_rest := Vector3(.0, -.163, .005)
var _hand_rest := Vector3(.0, -.117, -.005)
var _neck_rest := Vector3(.0, .424, .01)
## Standing height of the body above the feet, in metres, measured from its meshes once the rig is built.
var frame_height := 0.
# Measured palm positions on non-box shapes at carried scale. Each entry
# gives the depth adjustment, right palm and optional asymmetric left palm.
# Fit the actual surface without casting rays through a mesh during pickup.
const _BOX_GRIP := []
const _HOLDS := {
	&"basket": [.016, Vector3(.138, .006, -.263)],
	&"link": [.033, Vector3(.103, .013, -.205)],
	&"computer": [.018, Vector3(.164, -.024, -.189), Vector3(.136, -.008, -.137)],
	&"photo": [.080, Vector3(.162, -.024, -.046)],
	&"frame": [.080, Vector3(.165, -.024, -.043)],
	&"tape": [.032, Vector3(.16, -.018, -.105)],
	&"disc": [.053, Vector3(.148, -.022, -.072)],
	&"paper": [.041, Vector3(.15, -.012, -.086)],
	&"plant": [.052, Vector3(.128, .014, -.098), Vector3(.14, -.039, -.171)],
	&"lamp_desk": [.046, Vector3(.111, .043, -.130), Vector3(.08, .0, -.174)],
	&"fan": [.018, Vector3(.085, .011, -.198)],
	&"code_pin": [.044, Vector3(.124, -.01, -.13)],
}
const PHOTO_POSES := ["wave", "joy", "thinking", "sleepy"]
const _LENGTH := {
	"pickup": .53, "stow": .46, "place": .59, "tap": .36,
	"wave": 1.32, "joy": 1.42, "thinking": 1.92, "sleepy": 2.16
}

class RigSide:
	var upper: Node3D
	var lower: Node3D
	var hand: Node3D
	var eye: Node3D
	var lid: Node3D
	var brow: Node3D
	var arm_rest: Vector3
	var eye_rest: Vector3
	var brow_rest: Vector3

## Assign the stage's altitude(Vector2) function to stand on sloping ground.
var floor_height: Callable:
	set(value):
		floor_height = value
		flat_floor_height = Callable()
## Optional shared height for the three sole probes. Return NAN to sample each.
var flat_floor_height: Callable
var floor_in_parent_space := false
var footfall := false
## Width, height and depth in metres. Mount held props centered on hand_socket.
var held_size := Vector3(.222, .224, .18)
var _gait := _GAIT.new()
var _daily := _DAILY.new()
var _desk := preload("res://world/people/work_seat.gd").new()
var _walls: _WALLS
var assignment := ""
var _field: _TASK
var _point := Vector3.INF
var _goal := Vector3.INF
var _glance := Vector3.ZERO
var _eyes := Vector2.ZERO
var _interest := .0
var _task_follow := Vector4.ZERO
var _sit_follow := .0
var _photo_follow := Vector4.ZERO
var _gesture := ""
var _beat := .0
var _joy := .0
var _joy_time := .0
var _thinking := .0
var _sleepy := .0
var _pickup := .0
var _place := .0
var _tap := .0
var _stow := .0
var _remote := .0
var _motion := .0
var _seated := false
var _rig_sides: Array[RigSide] = []
var _resident_lids := Vector3.INF
var _resident_jaw := Vector3.INF
var _fright := .0
var _frame: Transform3D
var _floor_frame: Transform3D
var _look_point := Vector3.INF
var _lean := .0
var _focus := .0
var _device: Transform3D
var _parcel: Transform3D
var _hold: Array = _BOX_GRIP
var _props_stowed := false
var _book: Transform3D
var _nib: Transform3D
var _pen_rest: Transform3D
var _scribe_time := .0

## Center of a two-handed carry, and center of the phone (-Z is the display).
var hand_socket := Node3D.new()
var phone_socket := Node3D.new()
var kind := "player"
var style := 0
var agent_palette := -1
var agent_accessory := 0
var _checking := .0
var _wrist_follow := .0

var _model: Node3D
var _bramble: Bramble
var attention_offset := Vector3.ZERO
var _attention_model_offset := Vector3.ZERO
var _upright_model := Transform3D.IDENTITY
var _knockout := .0
var _knockout_bounds := AABB()
var _rig: Node3D
var _part: Dictionary[StringName, Node3D] = {}
var _accessories: Dictionary[StringName, Node3D] = {}
var _accessory_sockets: Dictionary[StringName, StringName] = {}
var _accessory_clearance: Dictionary[StringName, bool] = {}
static var _resident_fabrics: Dictionary[String, ShaderMaterial] = {}
static var _animation_revision := -1
static var _gesture_speed := 1.
var _paint: ShaderMaterial
var _wearable: Node3D
var _rabbit_sweater: ArrayMesh
var _courier: Courier
var playable_scene: PackedScene
var _playable: PlayableModel
var _show_device := true
var _rng := RandomNumberGenerator.new()
var _age := 0.0
var _blink := 0.0
var _wave := 0.0
var _phone := 0.0
var _work := 0.0
var _carry := 0.0
var _sit := 0.0
var _rise := 0.0
var _palms: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Riding a vehicle: palm targets in body space (x is mirrored per hand), how far to
## blend the hands onto the bars or wheel, and how far to lean over a saddle.
var ride_grip := Vector3.ZERO
var ride := 0.
var ride_lean := 0.


func setup(which: String = "player", outfit: int = 0) -> void:
	leave_desk()
	if _field:
		if _field.kit: _field.kit.free()
		if _field.umbrella: _field.umbrella.free()
		if _field.balloons: _field.balloons.free()
		if _field.knock: _field.knock.free()
		if _field.fairy: _field.fairy.free()
	_field = null
	assignment = ""
	attention_offset = Vector3.ZERO
	_attention_model_offset = Vector3.ZERO
	var watch = _walls.room.stage if _walls else null
	_walls = null
	if _model:
		remove_child(_model)
		_model.queue_free()
		playable_scene = null
		_playable = null
		_part.clear()
		_accessories.clear()
		_accessory_sockets.clear()
		_accessory_clearance.clear()
	else:
		hand_socket.name = "HandSocket"
		phone_socket.name = "PhoneSocket"
		add_child(hand_socket)
		add_child(phone_socket)
	kind = which if _MODELS.has(which) else "player"
	var plugin_model: Node3D = null
	if not _MODELS.has(which) and _plugin_models.has(which):
		plugin_model = _plugin_models[which].call()
		if plugin_model and plugin_model.has_node("Root"): kind = which
		elif plugin_model:
			plugin_model.free()
			plugin_model = null
	agent_palette = -1
	agent_accessory = 0
	_paint = ShaderMaterial.new() if kind == "player" else null
	if _paint: _paint.shader = _FABRIC
	_wearable = null
	_rabbit_sweater = null
	_courier = null
	_bramble = null
	_model = plugin_model if plugin_model else _MODELS[kind].instantiate()
	add_child(_model)
	_rig = _model.get_node("Root")
	_model.scale = Vector3.ONE * (Courier.WORLD_SCALE if kind == "player" else .841 * _plugin_scales.get(kind, 1.))
	_upright_model = _model.transform
	_knockout = .0
	for node: Node3D in _rig.find_children("*", "Node3D", true, false):
		_part[node.name] = node
		if node is MeshInstance3D:
			# Plugin characters keep the materials authored in their GLB.
			if not plugin_model: node.material_override = _paint
			# Keep facial features and hands intact on reduced-detail views.
			node.lod_bias = 3.
	if kind == "rabbit":
		_rabbit_sweater = _part.Body.mesh
	if kind == "player":
		_courier = Courier.new(_rig, _part)
		for key: StringName in [&"HatBow", &"HatSprout", &"HatStraw", &"Daisy", &"LocksFree"]:
			if _part.has(key): _part[key].hide()
		_part[&"HatPost"].show()
	_rng.seed = hash(kind) + get_instance_id()
	_age = _rng.randf_range(.0, 30.0)
	_blink = _age + _rng.randf_range(1.4, 4.5)
	_daily = _DAILY.new()
	_gait = _GAIT.new()
	_gait.setup(_part, kind)
	if _part.has(&"Pencil"):
		_pen_rest = _part[&"Pencil"].transform
	_forearm_rest = _part[&"ForearmL"].position
	# Crew heads sit on the shared neck. A plugin character keeps its own.
	_neck_rest = _part[&"Head"].position if plugin_model else Vector3(.0, .424, .01)
	_hand_rest = _part[&"HandL"].position
	frame_height = _standing_height()
	_rig_sides.clear()
	_resident_lids = Vector3.INF
	_resident_jaw = Vector3.INF
	_fright = .0
	for suffix in _SIDES:
		var side := RigSide.new()
		side.upper = _part["Arm" + suffix]
		side.lower = _part["Forearm" + suffix]
		side.hand = _part["Hand" + suffix]
		side.arm_rest = side.upper.position
		if not _courier:
			side.eye = _part["Eye" + suffix]
			side.lid = _part["Lash" + suffix]
			side.brow = _part["Brow" + suffix]
			side.eye_rest = side.eye.position
			side.brow_rest = side.brow.position
		_rig_sides.append(side)
	_point = Vector3.INF
	_goal = Vector3.INF
	_look_point = Vector3.INF
	_lean = .0
	_scribe_time = .0
	_glance = Vector3.ZERO
	_eyes = Vector2.ZERO
	_interest = .0
	_task_follow = Vector4.ZERO
	_sit_follow = .0
	_photo_follow = Vector4.ZERO
	_gesture = ""
	_beat = .0
	_joy = .0
	_joy_time = .0
	_thinking = .0
	_sleepy = .0
	_pickup = .0
	_place = .0
	_tap = .0
	_stow = .0
	_remote = .0
	_motion = .0
	_seated = false
	_wave = 0.0
	_phone = 0.0
	_checking = .0
	_wrist_follow = .0
	_sit = 0.0
	_carry = 0.0
	_work = 0.0
	# Build shared prop meshes during the first island load. The first
	# incoming harness event should cost the same as a later one.
	if _part.has(&"Notebook"):
		_TASK.prepare_props()
	set_style(outfit)
	if is_instance_valid(watch):
		watch_walls(watch)
	_prepare_appearance()
	_props_stowed = false
	pose(.0, "", .0)


## Make a plugin character available to setup(). Replaces an earlier builder for the same kind.
## scale sizes the character relative to the crew without changing its rig proportions.
static func register_kind(id: String, build: Callable, scale := 1.) -> void:
	if _MODELS.has(id): return
	_plugin_models[id] = build
	_plugin_scales[id] = scale


static func unregister_kind(id: String) -> void:
	_plugin_models.erase(id)
	_plugin_scales.erase(id)


static func has_kind(id: String) -> bool:
	return _MODELS.has(id) or _plugin_models.has(id)


static func plugin_kinds() -> Array[String]:
	return _plugin_models.keys()


## True for Kitt, whose body includes the courier rig used by gust travel.
func has_courier() -> bool:
	return _courier != null


## True for a character contributed by a plugin package.
func from_plugin() -> bool:
	return not _MODELS.has(kind)


## Mount an alternate mesh on the standing rig before the first pose.
func _prepare_appearance() -> void:
	if kind == "bramble":
		_bramble = Bramble.new(_rig, _part)


func set_playable_model(scene: PackedScene) -> void:
	if not _courier or playable_scene == scene: return
	if _playable:
		_mount_character_equipment(false)
		_playable.free()
		_playable = null
	playable_scene = scene
	# Installed characters already declare their own dimensions in metres.
	_model.scale = Vector3.ONE if scene else Vector3.ONE * Courier.WORLD_SCALE
	_upright_model = _model.transform
	_courier.skeleton.visible = scene == null
	if scene:
		_playable = PlayableModel.new()
		_model.add_child(_playable)
		_playable.setup(scene, _courier.skeleton)
		_mount_character_equipment(true)


func _accessory_joint(socket: StringName, id: StringName, use_model := true) -> Node3D:
	if use_model and _playable:
		var custom := _playable.animation.socket(socket) if _playable.animation else null
		return custom if custom else _part.get(socket)
	if _courier and socket == &"ForearmL" and id == &"nooken.watch":
		return _courier.watch_mount
	return _part.get(socket)


func _mount_character_equipment(use_model: bool) -> void:
	for id: StringName in _accessory_sockets:
		var item := get_accessory(id)
		if not item: continue
		var socket: StringName = _accessory_sockets[id]
		var joint := _accessory_joint(socket, id, use_model)
		if item.get_parent() != joint:
			item.reparent(joint, false)


func _animate_character(action: String, dt: float) -> void:
	if not _playable.animation:
		_playable.pose()
		return
	_playable.animation.follow(self, action, dt)
	var held := _playable.animation.socket(&"Carry")
	if held and hand_socket.visible:
		hand_socket.global_transform = held.global_transform.orthonormalized().scaled_local(hand_socket.scale)
	var handset := _playable.animation.socket(&"Phone")
	if handset and phone_socket.visible:
		phone_socket.global_transform = handset.global_transform.orthonormalized()
		_part[&"Phone"].global_transform = phone_socket.global_transform


## Enable visual wall clearance after attaching to a stage. The player and
## residents share one room index. Character previews can omit it.
func watch_walls(stage) -> void:
	_walls = _WALLS.new(self, stage)
	_walls.set_accessory(_wearable, agent_accessory != _WARDROBE.SCARF)
	for id: StringName in _accessory_clearance:
		_walls.set_attachment(id, get_accessory(id), _accessory_clearance[id])


func set_style(index: int) -> void:
	style = 0 if kind == "player" else posmod(index, _SWATCHES.size())
	_dress()


## Dress a worker without changing its rig, pose or resident's base style.
func set_agent_outfit(palette: int, accessory: int) -> void:
	if kind == "player" or not _model or from_plugin(): return
	palette = clampi(palette, -1, AGENT_PALETTES - 1)
	accessory = clampi(accessory, 0, AGENT_ACCESSORIES - 1)
	if palette == agent_palette and accessory == agent_accessory: return
	agent_palette = palette
	agent_accessory = accessory
	_dress()
	if _rabbit_sweater:
		_part.Body.mesh = _WARDROBE.plain_sweater(_rabbit_sweater) if palette >= 0 or accessory else _rabbit_sweater
	if is_instance_valid(_wearable):
		_wearable.free()
		_wearable = null
	if agent_accessory:
		_wearable = _WARDROBE.make(kind, agent_accessory, agent_palette)
		if _bramble:
			_bramble.fit(_wearable, accessory)
		else:
			_part[&"Body" if accessory == _WARDROBE.SCARF else &"Head"].add_child(_wearable)
	if _walls:
		_walls.set_accessory(_wearable, accessory != _WARDROBE.SCARF)
	for cap in [&"Beanie", &"Sailor"]:
		if _part.has(cap):
			_part[cap].visible = accessory != _WARDROBE.BERET


## The box of the head's own meshes in the head's space, without the eyes and brows.
func head_box() -> AABB:
	var head: Node3D = _part.get(&"Head")
	var box := AABB()
	if not head: return box
	var meshes: Array[MeshInstance3D] = []
	if head is MeshInstance3D: meshes.append(head)
	for child: Node in head.get_children():
		if child is MeshInstance3D and not _part.values().has(child) and not _accessories.values().has(child): meshes.append(child)
	for i in meshes.size():
		var mesh := meshes[i]
		var local := mesh.get_aabb() if mesh == head else mesh.transform * mesh.get_aabb()
		box = local if i == 0 else box.merge(local)
	return box


func _standing_height() -> float:
	var top := 0.
	for node: Node in _rig.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var to_actor := Transform3D.IDENTITY
		var at: Node = mesh
		while at and at != self:
			if at is Node3D: to_actor = (at as Node3D).transform * to_actor
			at = at.get_parent()
		var box := to_actor * mesh.get_aabb()
		top = maxf(top, box.end.y)
	return top


func attach_accessory(id: StringName, socket: StringName, accessory: Node3D, include_clearance := false) -> bool:
	if not _part.has(socket) or not accessory or accessory.get_parent() or get_accessory(id): return false
	_accessory_joint(socket, id).add_child(accessory)
	_accessories[id] = accessory
	_accessory_sockets[id] = socket
	if include_clearance:
		var joint: Node3D = _part[socket]
		var head: Node3D = _part.get(&"Head")
		var follows_head := head != null and (joint == head or head.is_ancestor_of(joint))
		_accessory_clearance[id] = follows_head
		if _walls: _walls.set_attachment(id, accessory, follows_head)
	return true


func get_accessory(id: StringName) -> Node3D:
	var accessory: Variant = _accessories.get(id)
	return accessory if is_instance_valid(accessory) else null


func detach_accessory(id: StringName) -> void:
	var accessory := get_accessory(id)
	_accessories.erase(id)
	_accessory_sockets.erase(id)
	if _accessory_clearance.erase(id) and _walls: _walls.set_attachment(id, null, false)
	if not accessory: return
	var parent := accessory.get_parent()
	if parent: parent.remove_child(accessory)
	accessory.queue_free()


func show_phone_model(enabled: bool) -> void:
	_show_device = enabled
	if _part.has(&"Phone"):
		_part[&"Phone"].visible = _show_device and _phone > .04


func _dress() -> void:
	if not _model or from_plugin():
		return
	var row: Array = _SWATCHES[style].duplicate()
	if kind == "player":
		_paint.set_shader_parameter(&"swatches", _swatch_texture(row))
		return
	if kind == "otter" and style:
		for i in _UNIFORM_SLOTS.size():
			row[_UNIFORM_SLOTS[i]] = _UNIFORMS[style][i]
	elif _COATS.has(kind):
		for slot: int in _COATS[kind]:
			row[slot] = _COATS[kind][slot]
	var fabric := _resident_fabric(row)
	if fabric != _paint:
		for part: Node3D in _part.values():
			if part is MeshInstance3D and part.material_override == _paint:
				part.material_override = fabric
		_paint = fabric
	var clothing := fabric
	if agent_palette >= 0:
		_WARDROBE.tint(row, kind, agent_palette)
		clothing = _resident_fabric(row)
	# Re-dye clothing while paws, beaks and tails keep their base swatches.
	for key in [&"Body", &"ArmL", &"ArmR", &"Beanie", &"Sailor"]:
		if _part.has(key):
			_part[key].material_override = clothing


static func _resident_fabric(row: Array) -> ShaderMaterial:
	# Identical material resources let Forward+ draw matching meshes together.
	# A resident changes material on redress so shared swatches stay immutable.
	var key := ",".join(PackedStringArray(row))
	var fabric: ShaderMaterial = _resident_fabrics.get(key)
	if fabric: return fabric
	fabric = ShaderMaterial.new()
	fabric.shader = _FABRIC
	fabric.set_shader_parameter(&"swatches", _swatch_texture(row))
	if _resident_fabrics.size() >= _FABRIC_CACHE_LIMIT:
		_resident_fabrics.erase(_resident_fabrics.keys().front())
	_resident_fabrics[key] = fabric
	return fabric


static func _swatch_texture(row: Array) -> ImageTexture:
	var image := Image.create(64, 1, false, Image.FORMAT_RGBA8)
	for i in row.size():
		image.set_pixel(i, 0, Color.from_string(row[i], Color.WHITE))
	return ImageTexture.create_from_image(image)


## Fit the rendered seat of the clothing to the furniture's support point.
func seat_offset(surface: Vector3) -> Vector3:
	if _bramble:
		# Leave room between the curl and a fixed seat back.
		return surface - _model.transform * Vector3(.0, Bramble.SEAT, -.11)
	var body: MeshInstance3D = _part.Body
	var contact := _gait.seat_pelvis + Vector3.UP * body.mesh.get_aabb().position.y
	# Seat Kitt 3 cm forward so the heels clear the lip while the
	# shorts stay supported on the curved swivel cushion.
	if _courier:
		contact.z -= .030
	return surface - _model.transform * contact - Vector3.UP * .004


## Align to the keyboard frame, using the linked display for the gaze.
func fit_desk(chair: Node3D, keyboard: Node3D, offset: Vector3, computer: Node3D = null) -> bool:
	return _desk.enter(self, chair, keyboard, offset, computer, _model.scale.z)


func leave_desk() -> void:
	_desk.leave()


func _exit_tree() -> void:
	# Replacing a seated actor must not leave its real chair invisible.
	leave_desk()


## A work event owns a worker's paws until its next event or an explicit
## clear. The caller can repeat the current activity at any frame rate.
## The island auk is also a visiting worker. Only the visitor needs the
## writing props. Share the otter's meshes and use this actor's own palette.
func equip_notebook() -> void:
	if _part.has(&"Notebook"): return
	var donor: Node = _MODELS["otter"].instantiate()
	for key in [&"Notebook", &"Pencil"]:
		var prop := donor.find_child(key, true, false) as MeshInstance3D
		prop.owner = null
		prop.reparent(_rig if key == &"Notebook" else _part.Head, false)
		prop.material_override = _paint
		_part[key] = prop
	donor.free()
	_part.Notebook.visible = false
	_pen_rest = _part.Pencil.transform
	_TASK.prepare_props()


func set_assignment(activity: String) -> void:
	if not _part.has(&"Notebook"): return
	var next := activity if _TASK.ACTIONS.has(activity) else ""
	if assignment == next: return
	assignment = next
	if not _field: _field = _TASK.new()
	_field.start(assignment, hand_socket)


## World-space attention. Passing no point eases back to the horizon.
func head_center() -> Vector3:
	if _bramble: return _bramble.head.to_global(Vector3(.0, .24, .015))
	return _part[&"Head"].to_global(Vector3(.0, .263 if _courier and not _playable else .32, .0))


func head_radius() -> float:
	if _courier and not _playable: return .318 * Courier.WORLD_SCALE
	return .48 if kind == "axolotl" else .342


func pick_height() -> float:
	if _courier and not _playable: return 1.42 * Courier.WORLD_SCALE
	if kind == "rabbit": return 1.66
	if kind == "fox": return 1.49
	return 1.44


func pick_bounds() -> AABB:
	if _knockout > .0:
		return global_transform * _knockout_bounds
	var bounds := AABB(Vector3(-.406, .0, -.37), Vector3(.812, pick_height(), .74))
	var origin := global_position + attention_offset
	if floor_in_parent_space:
		return Transform3D(get_parent_node_3d().global_basis, origin) * bounds
	bounds.position += origin
	return bounds


func caption_anchor() -> Vector3:
	var up := global_basis.y.normalized() if floor_in_parent_space else Vector3.UP
	if _knockout > .0:
		return head_center() + up * .18
	return global_position + attention_offset + up * (pick_height() + .12)


## Sit on a low seat whose top is `height` metres above the feet, such as a piano bench or a
## toilet: folds the knees so the feet stay on the floor and returns how far to raise (or,
## below zero, lower) the body's origin so the hips rest on the seat. 0 goes back to a chair.
func perch(height: float) -> float:
	if height <= .0 or not _model:
		_gait.seat_knee = -1.
		return .0
	var s: float = _model.scale.y
	var hip := height + .045 * s
	_gait.seat_knee = _gait.fold_for(hip / s)
	return hip - _gait.seat_pelvis.y * s


func set_interest(world_point: Vector3 = Vector3.INF) -> void:
	_point = world_point


## A single beat after an action succeeds. Interactions never delay the game.
func gesture(which: String, world_point: Vector3 = Vector3.INF) -> void:
	if kind == "player" and _DAILY.LENGTH.has(which):
		if _gesture in PHOTO_POSES or (which == "message" and _gesture):
			return
		var frame := global_transform if is_inside_tree() else transform
		if _daily.begin(which, world_point, frame):
			_gesture = ""
		return
	if not _LENGTH.has(which):
		return
	_daily.release()
	_goal = world_point
	_gesture = which
	_beat = .0


func _actions(action: String, seated: bool, dt: float, seat_weight: float) -> void:
	var quick := 1. - exp(-dt * 28.)
	var amount := .0
	if _gesture:
		_beat += dt
		var t := _beat / float(_LENGTH[_gesture])
		amount = smoothstep(.0, .31, t) * (1. - smoothstep(.44, 1., t))
		if t > 1.:
			_gesture = ""
	var face := action
	if not face or face == "sit":
		if _gesture in PHOTO_POSES:
			face = _gesture
	var on_duty := action == "work" and _part.has(&"Notebook") and not seated
	var chair := seated or action == "sit" or (action == "work" and not on_duty)
	_seated = chair
	# Two exponential stages with an exact time step form a critically
	# damped spring. Start at rest, then ease out of the previous pose without
	# a sudden hand movement when the player selects another expression.
	var t := dt * _POSE_RATE
	var damping := exp(-t)
	if seat_weight >= .0:
		_sit = seat_weight
		_sit_follow = seat_weight
	else:
		_sit = float(chair) + (_sit - float(chair) + (_sit_follow - float(chair)) * t) * damping
		_sit_follow = lerpf(float(chair), _sit_follow, damping)
	var tasks := Vector4(_remote, _phone, _work, _carry)
	var photos := Vector4(_wave, _joy, _thinking, _sleepy)
	var go := Vector4(float(on_duty), float(action == "phone"),
		float(action == "work" and not on_duty), float(action == "carry"))
	var look := Vector4(float(face == "wave"), float(face == "joy"),
		float(face == "thinking"), float(face == "sleepy"))
	tasks = go + (tasks - go + (_task_follow - go) * t) * damping
	photos = look + (photos - look + (_photo_follow - look) * t) * damping
	var glance := float(action == "inspect_wrist")
	_checking = glance + (_checking - glance + (_wrist_follow - glance) * t) * damping
	_wrist_follow = lerpf(glance, _wrist_follow, damping)
	_task_follow = go.lerp(_task_follow, damping)
	_photo_follow = look.lerp(_photo_follow, damping)
	_remote = tasks.x
	_phone = tasks.y
	_work = tasks.z
	_carry = tasks.w
	_wave = photos.x
	_joy = photos.y
	_joy_time = _joy_time + dt if _joy > .001 else .0
	_thinking = photos.z
	_sleepy = photos.w
	var available := 1. - minf(1., _work + _remote + _phone + _wave + _thinking + _sleepy + _joy + _checking)
	_pickup = lerpf(_pickup, float(_gesture == "pickup") * amount * available, quick)
	_place = lerpf(_place, float(_gesture == "place") * amount * available, quick)
	_stow = lerpf(_stow, float(_gesture == "stow") * amount * available, quick)
	_tap = lerpf(_tap, float(_gesture == "tap") * amount * available, quick)
	_motion = _pickup + _place + .54 * _tap


func _attend(dt: float) -> void:
	var goal := _goal if _gesture and _goal.is_finite() else _point
	if _daily.looking:
		goal = _daily.focus
	if _desk.view and _work > .04:
		var down := smoothstep(.49, .94, sin(_age * 1.19) + .13 * sin(_age * 3.84))
		goal = _desk.read_point(down * _focus * .82)
	_look_point = Vector3.INF
	var desired := Vector3.ZERO
	if goal.is_finite():
		_look_point = _frame.affine_inverse() * goal
		var direction := _look_point - Vector3(.0, 1.16, .079)
		var yaw := atan2(direction.x, direction.z)
		var pitch := atan2(-direction.y, Vector2(direction.x, direction.z).length())
		var front := 1. - smoothstep(1.23, 2.04, absf(yaw))
		var valid := front * smoothstep(.12, .52, direction.length())
		valid *= (1. - .91 * _phone - .934 * _remote) * (1. - .75 * _work) * (1. - .73 * _sleepy)
		# Keep the face clear of a lifted paw. A thinking pose glances up,
		# even if the nearest point of interest is on the ground.
		var side := .78 - .53 * (_wave + _joy) - .34 * _thinking
		var down := .39 - .47 * _thinking
		desired = Vector3(clampf(yaw, -side, side), clampf(pitch, -.58, down), 1.) * valid
	# Eyes arrive before the shoulders, and release the target more slowly.
	_eyes = _eyes.lerp(Vector2(desired.x, desired.y), 1. - exp(-dt * 23.))
	_glance = _glance.lerp(desired, 1. - exp(-dt * (10.2 if desired.z > _interest else 7.1)))
	_interest = _glance.z
	_lean = lerpf(_lean, _glance.x * (.17 + .23 * _motion), 1. - exp(-dt * 7.))
	_focus = smoothstep(-.68, -.18, sin(_age * 1.67 + .56 * sin(_age * 2.324)))
	_scribe_time += dt * _focus * _remote * (_field.scribe_rate(assignment) if assignment else 1.)


func _bank() -> float:
	if _carry <= .001 or not floor_height.is_valid():
		return .0
	var rise := .0
	var heel := .0
	for side in [-.205, .205]:
		var front := _floor_frame * Vector3(side, .0, .48)
		var back := _floor_frame * Vector3(side, .0, -.17)
		rise = maxf(rise, floor_height.call(Vector2(front.x, front.z)) - front.y)
		heel = maxf(heel, back.y - floor_height.call(Vector2(back.x, back.z)))
	return smoothstep(.028, .185, rise + minf(.092, heel))


func pose(speed: float, action: String, delta: float, seated: bool = false, seat_weight := -1., knocked_out := false) -> void:
	if not _model or (knocked_out and _knockout == 1.):
		return
	var dt := clampf(delta, 0., .1)
	if _animation_revision != Config.revision:
		_gesture_speed = Config.number("world.animation", "character_gesture_speed", 1., .25, 3.)
		_animation_revision = Config.revision
	var pose_dt := dt * _gesture_speed
	if _attention_model_offset != Vector3.ZERO:
		_model.position -= _attention_model_offset
	if _knockout > .0:
		_model.transform = _upright_model
	_knockout = move_toward(_knockout, float(knocked_out), pose_dt * (2.8 if knocked_out else 2.1))
	_age += pose_dt
	var on_assignment := _field != null and (assignment != "" or _field.gear != "")
	if on_assignment:
		action = _field.advance(assignment, action, dt)
	if _bramble:
		_bramble.advance(.0 if seated else speed, dt, action == "wave" or _wave > .01, _sit, _gait.turn)
		if _bramble.gallop > .0 and action == "work": action = ""
	_actions(action, seated, pose_dt, seat_weight)
	_desk.update(self, pose_dt, _seated, _work, _POSE_RATE)
	_frame = (global_transform if is_inside_tree() else transform) * _model.transform
	_floor_frame = transform * _model.transform if floor_in_parent_space else _frame
	if _walls:
		var offset := _walls.begin(self, dt)
		_floor_frame.origin += offset
		_frame.origin += get_parent_node_3d().global_basis * offset if floor_in_parent_space else offset
	if _daily.active:
		_daily.update(self, action, pose_dt)
	_attend(pose_dt)
	var breath := sin(_age * 2.83)
	var cheer := _joy * (1. - _sit) * (1. - _gait.move)
	var toe_wave := cos(_joy_time * 8.6)
	var toe := cheer * (.175 + .105 * toe_wave)
	# Preserve the luggage height on a rising bank. Ease out of the deep
	# pickup bow and straighten the back before the leading shoe comes up.
	var uphill := _bank()
	var dip := -.047 * (_motion - _pickup * uphill) * (1. - _gait.move)
	dip += .022 * cheer + .014 * cheer * toe_wave
	dip -= .008 * _sleepy
	if on_assignment:
		dip -= _field.crouch
	if _walls:
		dip -= _walls.duck
	var pelvis := _gait.update(_floor_frame, floor_height, speed, dt, _sit, dip, toe, _age, flat_floor_height)
	if on_assignment and _field.dangle > .0:
		_gait.dangle(_field.dangle, _field.elapsed)
	footfall = _gait.landed
	var swing := _gait.swing
	var sway := _gait.sway
	var bounce := _gait.bounce
	var move := _gait.move
	var run := _gait.run
	var idle := (1. - move) * (1. - _sit)
	var stoop := _pickup * (1. - move) * (1. - uphill)
	var torso := _part[&"Body"]
	var balance := sin(PI * _sit)
	_rise = pelvis.y - .437
	# Lean from the back of the cushion while reaching over the desk lip.
	var reach_offset := -.023 if _desk.view and kind == "player" else .017
	torso.position = pelvis + Vector3(.008 * idle * sin(_age * 1.7), breath * .0036, _work * reach_offset + .024 * balance)
	var angles := Vector3(
		.069 * move + .123 * run + .176 * _work + .016 * breath + .22 * balance
			+ .208 * (_motion - _pickup + stoop) - .178 * uphill * move * _carry
			+ .046 * _stow - .066 * _joy + .052 * _sleepy + ride_lean,
		.113 * swing + .026 * idle * sin(_age * 1.35) + _lean
			+ .067 * _wave + .17 * _stow + .023 * _work * sin(_age * 2.6),
		(.084 if kind == "auk" else .036) * sway + .101 * _wave + .016 * idle * sin(_age * 1.7 + .26)
			- .103 * _gait.turn + .088 * _sleepy - .065 * _thinking + .083 * _joy * sin(_age * 5.4))
	if _daily.active:
		angles += _daily.body
	if _walls:
		angles.x -= .064 * _phone * _walls.brace
	torso.rotation = angles
	if _part.has(&"Bag"):
		_part[&"Bag"].rotation = Vector3(.044 + .051 * bounce + .035 * run + .080 * _stow, -.056 * swing, -.052 * sway)
	if _part.has(&"Tail"):
		_part[&"Tail"].rotation = Vector3(.083 * breath + .18 * move + .087 * _remote,
			-.211 * sin(_age * 3.12) - .174 * sway + .192 * _wave * sin(7. * _age), .0)
	if on_assignment: _field.prepare(self, torso, assignment, 1. - _bramble.gallop if _bramble else 1.)
	if _courier:
		_courier.advance(self, pose_dt)
	_head(breath, idle)
	var alarm := _field.face(self, _part.Head, assignment) if on_assignment else .0
	if not _courier: _muzzle(alarm, pose_dt)
	# At rest a resident has no tools or hand targets. Run one final
	# attachment pass on release to put the pencil back and hide the props.
	var stow := not _field and not _courier and action != "carry" \
		and _carry == .0 and _phone == .0 and _remote == .0
	var update_props := not stow or not _props_stowed
	_props_stowed = stow
	if update_props: _prepare_hands(breath, stoop, uphill)
	for i in 2:
		_arm(i, breath)
	if update_props: _attachments(action)
	_attention_lift()
	if on_assignment: _field.attach(self, torso.transform)
	if _walls:
		_walls.finish(self, dt)
	if _courier:
		_courier.pose(self)
		if _playable: _animate_character(action, pose_dt)
	if _bramble:
		_bramble.pose(self)
	if _knockout > .0:
		_lie_down()


func _attention_lift() -> void:
	# A jump or a balloon ride only moves the dressed rig along world up.
	attention_offset = Vector3.UP * _field.lift if assignment else Vector3.ZERO
	_attention_model_offset = global_basis.inverse() * attention_offset if not attention_offset.is_zero_approx() else Vector3.ZERO
	if _attention_model_offset != Vector3.ZERO:
		_model.position += _attention_model_offset


func _lie_down() -> void:
	var fall := smoothstep(.0, 1., _knockout)
	var pivot := Vector3(.0, .68, .0)
	var tilt := Basis.from_euler(Vector3(-PI * .5 * fall, .0, .18 * fall))
	_model.transform = Transform3D(tilt, pivot - tilt * pivot) * _upright_model
	# Set the contact height from the dressed rig so the back, tail and
	# accessories land above the surface on every animal.
	var inv := global_transform.affine_inverse()
	var body: MeshInstance3D = _part.Body
	var bounds := (inv * body.global_transform) * body.get_aabb()
	for piece: Node3D in _part.values():
		if piece is MeshInstance3D and piece.is_visible_in_tree():
			bounds = bounds.merge((inv * piece.global_transform) * piece.get_aabb())
	var floor_pose := transform if floor_in_parent_space else global_transform
	var floor_y := floor_pose.origin.y
	if floor_height.is_valid():
		for edge in [bounds.position.z, bounds.end.z]:
			var point := floor_pose * Vector3(bounds.get_center().x, .0, edge)
			floor_y = maxf(floor_y, float(floor_height.call(Vector2(point.x, point.z))))
	var lift := (floor_y - floor_pose.origin.y - bounds.position.y + .009) * fall
	_model.position.y += lift
	bounds.position.y += lift
	_knockout_bounds = bounds


func _head(breath: float, idle: float) -> void:
	var head := _part[&"Head"]
	var body := _part[&"Body"]
	var glance := sin(_age * 1.26 + sin(.81 * _age) * 2.)
	var neutral := -.198 - _gait.move * .062 + .015 * breath
	var curious := .119 * idle * glance * (1. - _phone) * (1. - _work)
	var hello := _wave * (.044 * sin(_age * 7.2) - .039)
	var nod := .048 * sin(_age * 1.83)
	var pensive := .123 + .039 * cos(_age * 2.61)
	var neck := _neck_rest + Vector3(.0, .012 * _work, -.066 * _work - .017 * _sleepy)
	neck.z += .069 * _sit * (1. - _work) * (_joy + _wave + _thinking)
	head.position = neck
	var angles := Vector3(
		neutral * (1. - _interest) + _glance.y - body.rotation.x * _interest
			+ _phone * (.459 + .021 * sin(_age * 5.8))
			+ _remote * (.329 + .173 * _focus + .027 * sin(7. * _scribe_time))
			+ .153 * _carry + (.013 + .169 * _focus) * _work + hello
			+ .021 * _gait.bounce + .195 * _motion * (1. - _interest)
			- .053 * _joy - pensive * _thinking + (.34 + nod) * _sleepy,
		curious * (1. - _interest) + _glance.x - _lean - .083 * _gait.swing
			+ _phone * .082 - .154 * _thinking + .064 * _remote * sin(2.6 * _age)
			- .051 * _sleepy + .064 * _gait.turn,
		-.036 * _gait.sway + .041 * idle * sin(.92 * _age) + .037 * _wave
			+ .127 * _thinking + .209 * _sleepy - .038 * _joy * sin(5.4 * _age - .38))
	# The eyes lead a turn. Drop the chin slightly in the middle of the arc.
	if _courier:
		angles.x += .135 * absf(_eyes.x - _glance.x) * _interest
	if _checking > .001:
		angles = angles.lerp(Vector3(.293 + .017 * breath, -.20, -.057), _checking)
	if _daily.active:
		angles += _daily.head
	if _walls:
		angles.x -= .083 * _phone * _walls.brace
	if _desk.view and _work > .001 and _look_point.is_finite():
		var eye_height := .143 if _courier and not _playable else .302
		var axis := _look_point - body.transform * neck
		var elevation := asin(clampf(eye_height / maxf(.001, axis.length()), .0, 1.))
		var pitch := clampf(atan2(-axis.y, Vector2(axis.x, axis.z).length()) + elevation, -.32, .40)
		var turn := clampf(atan2(axis.x, axis.z), -.41, .41)
		angles.x = lerpf(angles.x, pitch - body.rotation.x + .013 * sin(_age * 3.8), _work)
		angles.y = lerpf(angles.y, turn - body.rotation.y, _work)
	head.rotation = angles
	if not _courier and _part.has(&"Locks"):
		_part[&"Locks"].rotation = Vector3(.016 * _gait.bounce, -.025 * _gait.swing - .023 * _gait.turn,
			-.021 * _gait.sway + .008 * breath + .024 * _joy * sin(6.2 * _age))
	if _part.has(&"Beanie"):
		_part[&"Beanie"].rotation.z = .021 * _gait.sway + .012 * breath + .026 * _remote * sin(3.2 * _age)
	if _part.has(&"EarL"):
		# Follow through on each footfall. A lifted paw perks up the ears.
		var flex := .18 if kind == "rabbit" else (.11 if kind == "fox" else .07)
		var perk := flex * (.35 * breath + .63 * _wave + .81 * _joy - .86 * _sleepy)
		var lag := flex * (_gait.bounce - .65 * _gait.run)
		_part.EarL.rotation = Vector3(lag, .0, -perk + flex * _gait.sway)
		_part.EarR.rotation = Vector3(lag * .71, .0, perk + .55 * flex * _gait.sway)
	if _part.has(&"Beak"):
		_part[&"Crest"].rotation.z = .123 * _gait.sway + .066 * breath + .113 * _wave * sin(_age * 7.93)
		_part[&"Sailor"].rotation.z = .021 * _gait.sway + .012 * breath
	var blink_time := _age - _blink
	if blink_time >= .158:
		_blink = _age + (.14 if _rng.randf() < .1 else _rng.randf_range(2., 5.6))
	# One lid leads by seven milliseconds. The downstroke is faster than recovery.
	var left := smoothstep(.0, .049, blink_time) * (1. - smoothstep(.069, .151, blink_time))
	var right := smoothstep(.007, .056, blink_time) * (1. - smoothstep(.076, .158, blink_time))
	var closed := maxf(_daily.expression.y, maxf(_sleepy, _joy))
	closed = maxf(closed, smoothstep(.14, .72, _knockout))
	var smile := maxf(_daily.expression.x, _wave + _joy)
	var gaze_x := clampf((_eyes.x - .69 * _glance.x) * .018 - .004 * _thinking, -.008, .008)
	var gaze_y := clampf((.7 * _glance.y - _eyes.y) * .016 + .003 * _thinking - .004 * _phone - .005 * _checking, -.006, .006)
	if _courier:
		_courier.expression(self, maxf(closed, left), smile, gaze_x * 90., gaze_y * 110., maxf(closed, right))
		return
	var arch := .008 + .023 * _joy - .022 * _sleepy
	if kind == "owl": arch *= 1.31
	left = minf(1., maxf(closed, left) + .052 * _wave)
	right = minf(1., maxf(closed, right) + .106 * _wave + .19 * _thinking)
	var lids := Vector3(left, right, arch)
	for i in 2:
		var side := _rig_sides[i]
		var sign_x := 1. if i == 1 else -1.
		var shut := lids[i]
		side.eye.position = side.eye_rest + Vector3(gaze_x, gaze_y, -.34 * sign_x * gaze_x) * (1. - shut)
		# Hermes reads the hidden rig's eye height as its blink signal.
		side.eye.scale.y = maxf(.052, 1. - shut) if side.eye.layers == 0 else 1.
		side.lid.scale.y = 1.
		side.lid.position = side.eye.position
		if _resident_lids != lids:
			side.eye.set_instance_shader_parameter(&"expression", Vector4(1., shut, arch * shut, .0))
			side.lid.set_instance_shader_parameter(&"expression", Vector4(2., shut, arch * shut, .0))
		var lift := .009 * _wave - .012 * _joy + (.004 - sign_x * .013) * _thinking - .012 * _sleepy + _daily.expression.z
		side.brow.position = side.brow_rest + Vector3(.0, lift, -.4 * lift)
		side.brow.rotation.z = sign_x * (-.15 * smile + .129 * _phone + .116 * _sleepy) - .19 * _thinking
	_resident_lids = lids


func _muzzle(alarm: float, dt: float) -> void:
	if _fright != alarm:
		_fright = lerpf(_fright, alarm, 1. - exp(-24. * dt))
		if absf(_fright - alarm) < .001: _fright = alarm
	var smile := maxf(_daily.expression.x, _wave + _joy)
	# The corners rise first. The lower lip and tongue follow with the jaw.
	var lift := maxf(smoothstep(.0, .76, smile), _fright)
	var opening := smoothstep(.17, .97, smile) * (.68 + .32 * _joy)
	var jaw := lerpf(opening, .89, _fright)
	if kind == "auk":
		_part.Beak.rotation.x = .018 + jaw * (.355 + .041 * sin(_age * 12.4))
	var purse := maxf(_fright, .63 * _thinking + .18 * _sleepy)
	var pose := Vector3(jaw, lift, purse)
	if pose == _resident_jaw: return
	_resident_jaw = pose
	var values := Vector4(3., jaw, lift, purse)
	_part.Head.set_instance_shader_parameter(&"expression", values)
	if _part.has(&"Smile"):
		_part.Smile.set_instance_shader_parameter(&"expression", values)
		_part.Joy.set_instance_shader_parameter(&"expression", values)


func _prepare_hands(breath: float, stoop: float, uphill: float) -> void:
	var size := held_size.clamp(Vector3.ONE * .025, Vector3.ONE * .49)
	var broad := smoothstep(.298, .395, size.x)
	var height := .155 + clampf(.25 * (.176 - size.y), -.05, .024)
	# Keep tall parcels clear of the leading shoe at a sprint.
	height += .042 * _gait.run * smoothstep(.292, .438, size.y)
	var depth := .302 + .5 * size.z + .047 * broad
	_hold = _BOX_GRIP
	if hand_socket.get_child_count():
		_hold = _HOLDS.get(hand_socket.get_child(0).name, _BOX_GRIP)
	var tuck: float = _hold[0] if _hold else .0
	if _walls:
		tuck = maxf(tuck, (.038 + .048 * broad) * _walls.brace)
	depth -= tuck
	var lift := -.059 * stoop - .043 * _place + .074 * uphill * _gait.move
	var outward := .021 * _pickup + .041 * _place + .033 * uphill * _gait.move
	_parcel = Transform3D(Basis(Vector3.RIGHT, .017 * breath - .035 * _pickup),
		Vector3(.0, height + lift, depth + outward))
	var hand_read := .009 * sin(_age * 3.81) + .008 * _remote * sin(_age * 5.29)
	var tilt := Basis.from_euler(Vector3(.398 + .033 * breath, .119 + .036 * _remote, -.055 + hand_read * 2.4))
	_device = Transform3D(tilt, Vector3(.025, .212 + hand_read, .342 + .008 * _focus))
	if _remote > .0001:
		_write_note(breath)


func _write_note(breath: float) -> void:
	# The nib draws three short lines in book coordinates. It lifts before
	# changing rows, retreats during a pause and leads the paw along its arc.
	_book = Transform3D(Basis.from_euler(Vector3(.847 + .024 * breath, -.162, -.046)),
		Vector3(-.041, .179 + .009 * breath, .352))
	var beat := _scribe_time * .944
	var t := fposmod(beat, 1.)
	var line := posmod(floori(beat), 3)
	var row := lerpf(line, (line + 1) % 3, smoothstep(.76, .975, t))
	var progress := smoothstep(.046, .736, t) * (1. - smoothstep(.774, .975, t))
	var pressure := _focus * smoothstep(.0, .041, t) * (1. - smoothstep(.72, .77, t))
	var sweep := sin(t * 34.)
	var tip := _book * Vector3(.003 + .103 * progress,
		.047 - .047 * row + .006 * sweep, -.024 - (1. - pressure) * .044)
	var direction := Vector3(.85 + .045 * cos(t * 28.), .425 + .086 * sweep, -.145 - .048 * breath).normalized()
	_nib = Transform3D(Basis(Quaternion(_BARREL.normalized(), direction)), tip)


func _typing_target(sign_x: float, tap: float) -> Vector3:
	if _desk.view:
		var strike := .077 + .03 * smoothstep(-.78, .94, tap)
		var row := .050 + .017 * sin(_age * 2.93 + sign_x * 1.55) * _focus
		var lateral := .164 * sign_x + .036 * sin(_age * 3.83 + sign_x * .72) * _focus
		var point := _desk.keyboard.to_global(Vector3(-lateral, strike, row))
		var local := _frame.affine_inverse() * point
		local.x = clampf(local.x, -.22, .22)
		local.z = minf(local.z, .46 + .041 * smoothstep(.925, .995, _work))
		return _part[&"Body"].transform.affine_inverse() * local
	# An unpaired keyboard still uses the same physical key height.
	var size := _model.scale.y if _courier else 1.
	var goal := _look_point * size
	var anchor := Vector3(.0, .763, .405)
	if goal.is_finite() and goal.z > .25 and goal.y < 1.03:
		anchor.x = clampf(goal.x, -.058, .058)
		anchor.y = clampf(goal.y + .099, .71, .868)
		anchor.z = clampf(goal.z, .331, .392)
	var x := .127 * sign_x + .034 * sin(_age * 3.8 + sign_x * .77) * _focus
	var z := .012 * sin(_age * 2.6 + sign_x * 1.31)
	var y := (.010 if kind == "player" else .015) + .015 * tap
	# Compensate for the height of the palm below the wrist.
	anchor.y += .09 * (size - 1.)
	return _part[&"Body"].transform.affine_inverse() * ((anchor + Vector3(x, y, z)) / size)


func _at_cheek(point: Vector3) -> Vector3:
	# Maintain the chin-to-palm distance as the head tilts and turns.
	var head := _part[&"Head"].transform
	var center := head * Vector3(.0, .342, -.01)
	var axis := point - center
	var direction := axis.normalized()
	var radius := .477 if kind == "auk" else .461
	if kind == "player":
		# Let the palms follow the lower jaw as the chin tips down.
		var local := head.basis.transposed() * direction
		var cheek := .40 * maxf(.805 + local.y, .0)
		var jaw := .16 * maxf(.461 - local.z, .0)
		radius = maxf(.441, .481 - cheek - jaw)
		# Keep a small arc under the lip between the two poses.
		radius += .029 * _thinking * _sleepy
	return center + direction * maxf(radius, axis.length())


func _arm(i: int, breath: float) -> void:
	var side := _rig_sides[i]
	var upper := side.upper
	var lower := side.lower
	var hand := side.hand
	var right := i == 1
	var s := 1. if right else -1.
	var shoulder := side.arm_rest
	if _desk.view:
		shoulder += Vector3(-.006 * s, .045, .044) * _work
		shoulder += Vector3(.0, .067, .037) * sin(_joy * PI)
	var hello := _wave if right else .0
	var typing := .0
	if _work > .0 or _phone > .0001:
		typing = _focus * sin(_age * 17.32 + .73 * sin(3.6 * _age) + s * 1.22)
	var spread := lerpf(.52, .23, _gait.move) if kind == "player" else .276 + .068 * _gait.move
	var idle_arm := Vector3(.03 + _gait.swing * s * (.56 + .227 * _gait.run) + .023 * breath + .07 * _gait.run,
		.0, s * (spread + .029 * breath))
	var idle_elbow := Vector3(-.152 - .132 * _gait.move - .52 * _gait.run, .0, .055 * s)
	if kind == "player":
		# Let the forearm trail the shoulder through the change of direction.
		idle_elbow.x += .12 * s * _gait.sway - .054 * _gait.move
	# Stop the paw's backswing before bringing out the notebook.
	if not right and _remote > .0:
		idle_arm.x = lerpf(idle_arm.x, -.19, smoothstep(.0, .46, _remote))
	var sleeve := idle_arm
	var cuff := idle_elbow
	var wrist_roll := .0
	if hello > .0:
		var shake := _age * 9.81 + sin(2.37 * _age)
		var flap := .23 if kind == "auk" or kind == "owl" else .0
		var wave_angle := 1.579 if kind == "player" else 1.772
		sleeve = sleeve.lerp(Vector3(.244, -.124 * s, s * (wave_angle + .096 * sin(shake))), hello)
		cuff = cuff.lerp(Vector3(.127, .0, s * (.895 - flap + (.422 - .39 * flap) * sin(shake + .53))), hello)
		wrist_roll = .217 * hello * sin(shake + .053)
	if _joy > .0:
		sleeve = sleeve.lerp(Vector3(.169, -.113 * s, s * (2.112 + .101 * sin(_age * 8.61 + .3 * s))), _joy)
		cuff = cuff.lerp(Vector3(.0, .0, s * (.282 + .086 * sin(6.5 * _age))), _joy)
	if _stow > .001 and right:
		sleeve = sleeve.lerp(Vector3(.69, -.08, .37), _stow)
		cuff = cuff.lerp(Vector3(-.805, -.47, .156), _stow)
	if _knockout > .0:
		sleeve = sleeve.lerp(Vector3(-.10, .08 * s, .58 * s), _knockout)
		cuff = cuff.lerp(Vector3(-.32, .0, -.11 * s), _knockout)
	# Rebuild unit bases. Assigning rotation on last frame's interpolated
	# matrix would retain tiny scale errors and accumulate drift over time.
	var shoulder_pose := Transform3D(Basis.from_euler(sleeve), shoulder)
	var elbow_basis := Basis.from_euler(cuff)
	var wrist_basis := Basis.from_euler(Vector3(.16 * _carry + (.145 + .153 * typing) * _work, .0,
		s * (wrist_roll + .145 * _joy)))
	var checking := _checking if not right else .0
	var amount := _work + _remote + _phone + _carry + _thinking + _sleepy + checking
	if amount == .0 and _sit == .0 and _motion == .0 and not _daily.active and not _field and not _courier:
		# Keep the full swing and palm pose when no action needs inverse kinematics.
		var elbow_pose := Transform3D(elbow_basis, _forearm_rest)
		var wrist_pose := Transform3D(wrist_basis, _hand_rest)
		upper.transform = shoulder_pose
		lower.transform = elbow_pose
		hand.transform = wrist_pose
		_palms[i] = _part[&"Body"].transform * shoulder_pose * elbow_pose * wrist_pose * Vector3(.0, -.042, .006)
		return
	upper.transform = shoulder_pose
	lower.basis = elbow_basis
	hand.basis = wrist_basis
	if assignment == "screen_knock" and i == _field.knock.hand:
		hand.rotate_object_local(Vector3.RIGHT, -.55 * _field.amount[i])
	if _courier:
		hand.rotate_object_local(Vector3.BACK, -.18 * s * (1. - maxf(_gait.move, maxf(hello, _joy))))
		_courier.arms(i, upper, lower, hand)

	if _daily.active:
		_daily.arm(i, upper, lower, hand)

	# Blend the palm destinations before the shoulder solve. Simultaneous
	# transitions (phone while sitting, carry after pickup) keep their grip.
	# Fold dangling wrists as the hips meet the cushion, then settle on the lap.
	var lap := maxf(.0, _sit - amount - hello - _joy)
	var target := Vector3(s * .148, .118, .185 + .01 * s) * lap
	if checking > .0001:
		var glance := Vector3(.012, .261 + .006 * breath, .275)
		if _courier and not _playable:
			# Clear the visible watch case from the chin as the head looks down.
			glance += Vector3(.0, -.038, .033)
		target += glance * checking
	amount += lap
	if _work > .0001:
		target += _typing_target(s, typing) * _work
	if _phone > .0001:
		var press := .009 * sin(_age * 4.39)
		var contact := Vector3(.085, -.054, -.019) if right else Vector3(-.089 + .008 * typing, .016 + press, -.053 + press * .72)
		target += (_device * contact) * _phone
	if _remote > .0001:
		var grip := _nib * (_BARREL * .472) if right else _book * Vector3(-.154, -.023, -.003)
		target += grip * _remote
	if _thinking > .0001:
		target += (_at_cheek(Vector3(.083, .454 + .006 * breath, .19)) if right else Vector3(-.061, .169, .25)) * _thinking
	if _sleepy > .0001:
		var snooze := .021 if kind == "player" else (.072 if kind == "auk" else .039)
		var rest := Vector3(-.006, .399 - snooze, .237) if right else Vector3(-.139, .413 - snooze, .243)
		target += _at_cheek(rest) * _sleepy
	if _carry > .0001:
		var broad := smoothstep(.298, .395, held_size.x)
		var span := lerpf(.5 * held_size.x + .046, .164, broad)
		var grip := _parcel.origin + Vector3(s * span, -.028, -.50 * held_size.z - .064 * broad)
		if _hold:
			var palm: Vector3 = _hold[2] if not right and _hold.size() > 2 else _hold[1]
			grip = _parcel * Vector3(s * palm.x, palm.y, palm.z)
		target += grip * _carry
	var reach := (_place + _pickup) * (1. - _carry) + (_tap if right else 0.)
	if reach > .001:
		var high := .225 if _tap > _place + _pickup else .036
		target = target.lerp(Vector3(s * .145 + .073 * _glance.x, high, .332), reach)
		amount = lerpf(amount, 1., reach)
	if _daily.active:
		var aim := _daily.palms[i]
		var available := clampf(1. - amount - _wave - _joy, .0, 1.)
		target += Vector3(aim.x, aim.y, aim.z) * available
		amount += aim.w * available
	var at_desk := _desk.view and _work > .0001 and _work < .996
	if at_desk:
		# Raise both hands before extending across the lip of the desktop.
		var ready := maxf(.0, 1. - amount - _wave - _joy)
		target += Vector3(s * .18, .18, .145) * ready
		amount += ready
		var arc := sin(_work * PI) * (1. - smoothstep(.0, .36, _thinking + _sleepy))
		target += Vector3(.061 * s, .128, -.064) * arc * amount
	if (at_desk or kind == "player") and _thinking + _sleepy > .0001 and amount > .001:
		target = _at_cheek(target / amount) * amount
	if ride > .0:
		# Hands on the handlebars or the steering wheel.
		var bars := Vector3(s * ride_grip.x, ride_grip.y, ride_grip.z)
		var rest := target / amount if amount > .0001 else bars
		amount = lerpf(amount, 1., ride)
		target = rest.lerp(bars, ride) * amount
	if _field and _field.amount[i] > .0:
		target = target.lerp(_field_palm(i), _field.amount[i])
		amount = lerpf(amount, 1., _field.amount[i])
	# On keys, solve to the wrist with a fixed palm orientation. This
	# keeps the palm on the letter row and the watch above the caps.
	var grip := smoothstep(.7, .95, _work) if _desk.view else .0
	var desired := Basis.IDENTITY
	if grip > .0:
		desired = _part[&"Body"].basis.transposed() * Basis(Vector3.UP, -.168 * s) \
			* Basis(Vector3.RIGHT, -.83 + .043 * typing)
		# Lowest point on the hand at the typing angle, in wrist space.
		var pad := Vector3(.0017 * s, -.09015, -.04428) if _courier else Vector3(.014715 * s, -.126728, .014691)
		target -= desired * pad * grip * amount
	if amount > .0:
		_solve_arm(upper, lower, hand, target / maxf(amount, .0001), clampf(amount, .0, 1.), grip)
	else:
		# Restore the resting lengths after a reach. Walking without a
		# target only rotates the joints.
		if lower.position != _forearm_rest: lower.position = _forearm_rest
		if hand.position != _hand_rest: hand.position = _hand_rest
	if checking > .001:
		# Twist around the forearm axis after IK so the face points toward
		# the wearer's eyes while the palm stays at its solved position.
		var toward := (upper.basis * lower.basis).transposed() * Vector3(.15, .86, -.52)
		lower.basis *= Basis(Vector3.UP, atan2(toward.z, -toward.x) * checking)
	if grip > .0:
		var wrist := ((upper.basis * lower.basis).transposed() * desired).orthonormalized()
		hand.basis = hand.basis.slerp(wrist, grip).orthonormalized()
	_palms[i] = _part[&"Body"].transform * upper.transform * lower.transform * hand.transform * Vector3(.0, -.042, .006)


func _field_palm(i: int) -> Vector3:
	return _field.palms[i]


func _arm_spread(upper: Node3D) -> float:
	return signf(upper.position.x) * (1.78 if _desk.view else 1.451) * _work if _work > .001 else .0


func _solve_arm(upper: Node3D, lower: Node3D, hand: Node3D, target: Vector3, amount: float, grip: float) -> void:
	# The sleeve and cuff overlap each rigid segment. Spend that allowance at
	# full extension while keeping the palm and watch their original shape.
	var direction := target - upper.position
	if not direction.is_finite() or direction.length_squared() < .000001:
		amount = .0
		direction = Vector3.ZERO
	var full := _forearm_rest.length() + _hand_rest.length() + .039
	var stretch := clampf((direction.length() - full + .042 * grip) * .5, .0, .033 + .013 * grip) * amount
	lower.position = _forearm_rest + Vector3.DOWN * stretch
	hand.position = _hand_rest + Vector3.DOWN * stretch
	if amount < .0001:
		return
	var palm := hand.position + hand.basis * Vector3(.0, -.042, .006) * (1. - grip)
	var a := lower.position.length()
	var b := palm.length()
	var yaw := atan2(direction.x, direction.z)
	var elbow := -acos(clampf((direction.length_squared() - a * a - b * b) / (2. * a * b), -.97, .999))
	var shoulder := atan2(-Vector2(direction.x, direction.z).length(), -direction.y) - atan2(b * sin(elbow), a + b * cos(elbow))
	var bias := atan2(lower.position.z, -lower.position.y)
	var reach := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, shoulder + bias)
	var spread := _arm_spread(upper)
	if not is_zero_approx(spread):
		reach = Basis(direction.normalized(), spread) * reach
	var start := upper.basis.get_rotation_quaternion()
	var finish := reach.get_rotation_quaternion()
	upper.basis = Basis(start.slerp(finish, amount).normalized())
	lower.rotation = lower.rotation.lerp(Vector3(elbow - bias + atan2(palm.z, -palm.y), .0, .0), amount)


func _attachments(action: String) -> void:
	var torso := _part[&"Body"].transform
	hand_socket.transform = _model.transform * torso * _parcel
	hand_socket.visible = action == "carry"
	if _walls and hand_socket.visible and _carry < .995:
		hand_socket.scale *= .12 + .88 * smoothstep(.0, .995, _carry)
	var device := torso * _device
	if _phone < .98:
		var holster := _palms[1] + Vector3(.039 * (1. - _phone), .044, .071)
		device.origin = holster.lerp(device.origin, smoothstep(.32, .98, _phone))
	phone_socket.transform = _model.transform * device
	phone_socket.visible = _phone > .067 and action != "carry"
	_part[&"Phone"].visible = phone_socket.visible and _show_device
	_part[&"Phone"].transform = device
	if _part.has(&"Notebook"):
		var book := _part[&"Notebook"]
		var pencil := _part[&"Pencil"]
		book.visible = _remote > .255 and action != "carry" and action != "phone"
		if book.visible:
			# Reveal the notebook from the palm as it clears the apron.
			var lift := smoothstep(.252, .82, _remote)
			book.transform = (torso * _book).scaled_local(Vector3.ONE * maxf(.02, lift))
			var grip := _palms[0] + Vector3(.121 * lift, .045 * lift, .066)
			book.position = grip.lerp(book.position, lift)
		# Keep the pencil behind the ear off duty. Exchange it out of sight
		# while the book is being lifted or put away.
		if _remote < .54:
			var tuck := 1. - smoothstep(.025, .34, _remote)
			pencil.visible = not _bramble and tuck > .022
			pencil.transform = _pen_rest.scaled_local(Vector3.ONE * maxf(.022, tuck))
		else:
			var reach := smoothstep(.54, .97, _remote)
			pencil.visible = reach > .022 and book.visible
			var nib := _part[&"Head"].transform.affine_inverse() * _nib
			pencil.transform = nib.scaled_local(Vector3.ONE * maxf(.022, reach))
			pencil.position += nib.basis * _BARREL * (.472 * (1. - reach))
