extends SceneTree
## Animation-only regression. Runs headless with imported character meshes.
const Actor = preload("res://world/people/actor.gd")
const DT := 1. / 60.
const JOBS := {
	"search":"Lens", "read":"Folder", "carry":"Folder",
	"command":"Terminal", "web":"Terminal", "tool":"Terminal",
	"edit":"Notebook", "reply":"Notebook", "plan":"Notebook",
	"question":"", "think":"", "done":""
}
var pip := Actor.new()
var checks := 0
var failures := 0
var vertices := {}

# A single wall exercises the same silhouette solver used in a furnished
# room. The scene is self-contained and never opens a player's save.
class Room extends Node3D:
	@warning_ignore("unused_signal")
	signal regenerated
	@warning_ignore("unused_signal")
	signal changed
	var player
	var db = self

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", note)

func run() -> void:
	root.add_child(pip)
	for kind in ["player", "puffin"]:
		pip.setup(kind)
		pip.set_assignment("search")
		check(pip.assignment.is_empty() and not pip.hand_socket.get_child_count(), "Only Pip takes assignments")
	pip.setup("otter")
	pip._age = 0.
	for frame in 50:
		pip.pose(0., "work", DT)
	check(pip._part.Notebook.visible and not pip.hand_socket.visible, "Legacy work pose")
	for activity in JOBS:
		for frame in 70:
			pip.set_assignment(activity)
			pip.pose(.0, "work", DT)
		check(pip.assignment == activity, "Active assignment " + activity)
		var visible := []
		for gear in ["Lens", "Folder", "Terminal"]:
			var part: Node3D = pip.hand_socket.find_child(gear, true, false)
			if part and part.is_visible_in_tree(): visible.append(gear)
		if pip._part.Notebook.visible: visible.append("Notebook")
		check(visible == ([JOBS[activity]] if JOBS[activity] else []), "One correct prop for " + activity)
	pip.set_assignment("")
	for frame in 65:
		pip.pose(.0, "", DT)
	check(not pip.hand_socket.visible and not pip._part.Notebook.visible and pip._part.Pencil.visible, "Pip returns to normal")
	uniforms()
	gestures()
	interruptions()
	for hz: int in [30, 60, 160]:
		transitions(hz)
	walls()
	pip.setup("player")
	check(not pip.hand_socket.get_child_count() and not pip.assignment, "Changing rigs drops all field props")
	print("Pip props • ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)


func uniforms() -> void:
	var coats := []
	for i in 4:
		pip.set_style(i)
		var paint: ImageTexture = pip._paint.get_shader_parameter("swatches")
		var palette := paint.get_image()
		var coat := palette.get_pixel(44, 0)
		check(coat not in coats and palette.get_pixel(30,0).to_html(false) == "9c542e", "Different cap, same otter for style %s" % i)
		coats.append(coat)
	pip.set_style(0)
	check(coats.front().to_html(false) == "148983","The original teal work outfit stays intact")
	var second := Actor.new()
	root.add_child(second)
	second.setup("otter")
	var shared: ShaderMaterial = pip._part.Body.material_override
	check(second._part.Body.material_override == shared, "Matching outfits share their fabric material")
	second.set_style(1)
	check(second._part.Body.material_override != shared and pip._part.Body.material_override == shared,
		"Changing one resident's style leaves the other resident's fabric alone")
	second.set_style(0)
	second.set_agent_outfit(3, 0)
	check(second._part.Body.material_override != shared and second._part.Head.material_override == shared
		and pip._part.Body.material_override == shared, "Tinted agent clothing leaves base fur and other outfits intact")
	pip.set_agent_outfit(3, 0)
	check(second._part.Body.material_override == pip._part.Body.material_override,
		"Matching agent uniforms share their own fabric material")
	pip.set_agent_outfit(-1, 0)
	check(pip._part.Body.material_override == shared and second._part.Body.material_override != shared,
		"Clearing one agent's uniform restores its base fabric")
	var override := shared.duplicate() as ShaderMaterial
	second._part.Head.material_override = override
	second.set_style(2)
	check(second._part.Head.material_override == override and pip._part.Head.material_override == shared,
		"Re-dressing preserves a resident's private material override")
	second.set_assignment("search")
	check(second._field.kit.lens.mesh == pip._field.kit.lens.mesh and second._field.kit != pip._field.kit, "Share only immutable meshes between workers")
	second.free()


func positions(part: MeshInstance3D) -> PackedVector3Array:
	if not vertices.has(part):
		vertices[part] = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	return vertices[part]


func gestures() -> void:
	var kit = pip._field.kit
	var low := Vector3.INF
	var high := -Vector3.INF
	for activity in ["search","read","command","question"]:
		pip.set_assignment(activity)
		low = Vector3.INF
		high = -Vector3.INF
		var clear := true
		for i in 174:
			pip.set_assignment(activity)
			pip.pose(.0, "", DT)
			if i < 36: continue
			var motion := Vector3.ZERO
			match activity:
				"search":
					motion = pip.hand_socket.transform * kit.OPTIC
					var relative: Transform3D = pip._part.Head.global_transform.affine_inverse() * kit.lens.global_transform
					# Rounded cheek, whisker pad and nose. Include the handle.
					for point in relative * positions(kit.lens):
						if ((point - Vector3(.0,.217,.068)) / Vector3(.383,.235,.306)).length_squared() < .999 \
								or ((point - Vector3(.073,.249,.346)) / Vector3(.113,.078,.074)).length_squared() < .999 \
								or ((point - Vector3(.0,.287,.408)) / Vector3(.072,.045,.044)).length_squared() < .999:
							clear = false
				"read":
					motion = kit.sheet.position
				"command":
					var hand: MeshInstance3D = pip._part.HandR
					var local: Transform3D = kit.terminal.global_transform.affine_inverse() * hand.global_transform
					motion = local * Vector3(.0,-.042,.006)
					motion.y = 1.
					for v in local * positions(hand):
						if absf(v.x) < .21 and absf(v.z) < .09:
							motion.y = minf(motion.y, v.y)
				"question":
					motion = pip._palms[1]
			low = low.min(motion)
			high = high.max(motion)
		match activity:
			"search":
				check(clear, "Lens and handle clear the muzzle")
				check(high.x - low.x > .157, "The magnifier sweeps across the view")
			"read": check(high.y - low.y > .07, "Pip pulls a top page out of the jacket")
			"command":
				check(low.y > .035 and low.y < .047 and high.y > .066, "Paw taps and clears the top of the keys")
				check(high.x - low.x > .09 and high.z - low.z > .025, "Reach several columns and two rows")
			"question": check(high.y - low.y > .34, "Wave, then pause to listen")


func interruptions() -> void:
	var kit = pip._field.kit
	# Two harness events can arrive during the same frame. The last one
	# wins, without restarting unchanged gestures as status text streams.
	pip.set_assignment("search")
	for i in 42:
		pip.set_assignment("search")
		pip.pose(2., "", DT)
	check(kit.lens.is_visible_in_tree() and pip._field.elapsed > .68, "Streaming updates keep the gesture moving")
	pip.set_assignment("command")
	pip.set_assignment("question")
	for i in 21: pip.pose(2., "", DT)
	check(not pip.hand_socket.visible and pip._wave > .71, "A question interrupts the search and skips queued typing")
	pip.set_assignment("read")
	for i in 47: pip.pose(.0, "", DT)
	pip.set_assignment("carry")
	var stays := true
	for i in 38:
		pip.pose(3., "", DT)
		stays = stays and kit.folder.is_visible_in_tree()
	check(stays, "Pip keeps the same folder between reading and carrying")
	var overlaps := false
	for i in 5:
		for activity in ["edit","search","command","read","edit","plan","web","think","question"]:
			pip.set_assignment(activity)
			for j in 4 + i * 3:
				pip.pose(2., "", DT)
				var count := int(pip._part.Notebook.visible)
				for item in [kit.lens, kit.folder, kit.terminal]:
					count += int(item.is_visible_in_tree())
				overlaps = overlaps or count > 1
	check(not overlaps and kit == pip._field.kit and pip.hand_socket.get_child_count() == 1, "Bursts reuse the kit and show at most one tool")
	pip.set_assignment("command")
	for i in 50: pip.pose(.0, "", DT)
	pip.set_assignment("")
	for i in 55: pip.pose(.0, "work", DT)
	check(not pip.hand_socket.visible and pip._part.Notebook.visible and pip._field.amount.is_zero_approx(), "Clearing an active tool restores the original work pose")


func transitions(hz: int) -> void:
	pip.set_assignment("")
	var dt := 1. / hz
	# Ease up to full stride before the first event so every change of
	# assignment happens while the worker is already sprinting.
	for i in hz:
		var pace := 4.4 * smoothstep(.0, .87, float(i) * dt)
		pip.position.z += pace * dt
		pip.pose(pace, "", dt)
	var error := .0
	var speed := .0
	var deviation := .0
	for job in ["search","carry","read","edit","command","web","tool","question","search","reply","think","done",""]:
		pip.set_assignment(job)
		for i in hz:
			var previous := pip._palms.duplicate()
			var pace := 4.4 * (.5 + .5 * cos(TAU * i / hz))
			pip.position.z += pace * dt
			pip.pose(pace, "", dt)
			for j in 2:
				var move: float = pip._palms[j].distance_to(previous[j])
				speed = maxf(speed, move / dt)
				if pip._field.amount[j] > .99999:
					var local: Vector3 = pip._part.Body.transform.affine_inverse() * pip._palms[j]
					error = maxf(error, local.distance_to(pip._field.palms[j]))
			for k in ["ArmL", "ArmR", "HandL", "HandR"]:
				var det: float = pip._part[k].basis.determinant()
				deviation = maxf(deviation, absf(det - 1.))
	check(is_finite(error) and error < .004, "Moving palm contact at %d Hz, error %.4f" % [hz, error])
	check(is_finite(speed) and speed < 11., "Bounded reach during transitions at %d Hz, speed %.2f" % [hz,speed])
	check(is_finite(deviation) and deviation < .00001, "No accumulated arm scale at %d Hz" % hz)
	check(not pip.hand_socket.visible and not pip._part.Notebook.visible, "No stale object at %d Hz" % hz)


func walls() -> void:
	pip.transform = Transform3D.IDENTITY
	var room := Room.new()
	root.add_child(room)
	room.player = pip
	pip.watch_walls(room)
	var index = pip._walls.room
	index.register(Vector2(.0,.42), Vector2(2.,.1), Vector2.RIGHT, .0, 2.)
	index.dirty = false
	for activity in ["read","search","command"]:
		pip.set_assignment(activity)
		var visible := false
		var limit := .0
		for frame in 73:
			pip.pose(.0,"",DT)
			for piece in pip.hand_socket.find_children("*","MeshInstance3D",true,false):
				if not piece.is_visible_in_tree(): continue
				visible = true
				var box: AABB = piece.global_transform * piece.mesh.get_aabb()
				limit = maxf(limit, box.end.z)
		check(visible and limit < .32 and pip.position.is_zero_approx(), "Props stay on this side of a wall during "+activity)
	room.free()
