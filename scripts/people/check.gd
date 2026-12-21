extends SceneTree
const Actor = preload("res://world/people/actor.gd")

var failures := 0
var checks := 0


func _initialize():
	check.call_deferred()


func require(ok: bool, message: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED ", message)


func check():
	var actor = Actor.new()
	root.add_child(actor)
	for kind in ["player", "otter", "puffin"]:
		actor.setup(kind)
		actor._age = 5.
		actor._blink = 6.
		require(actor.kind == kind, "kind")
		var head: MeshInstance3D = actor._part["Head"]
		var verts: Dictionary = {}
		var rest_min = 100.
		var rest_max = -100.
		var triangles = 0
		var visible = 0
		for key in actor._part:
			var p: MeshInstance3D = actor._part[key]
			var arr = p.mesh.surface_get_arrays(0)
			verts[key] = arr[Mesh.ARRAY_VERTEX]
			if p.is_visible_in_tree() and p.layers != 0:
				visible += 1
				triangles += arr[Mesh.ARRAY_INDEX].size() / 3
				for v in p.global_transform * verts[key]:
					rest_min = minf(rest_min, v.y)
					rest_max = maxf(rest_max, v.y)
		if kind == "player":
			visible += 1
			triangles += actor._courier.suit.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3
		print(
			kind,
			" rest ",
			Vector2(rest_min, rest_max),
			" visible ",
			visible,
			" max triangles ",
			triangles
		)
		require(absf(rest_min) < .003, "foot at rest")
		require(absf(rest_max - (1.785 if kind == "player" else 1.4)) < .059, "height including plume")
		if kind == "player":
			for style in Actor.STYLE_NAMES.size():
				actor.set_style(style)
				for i in range(8):
					var h = i % Actor.HAT_NAMES.size()
					actor.set_features(i, i % Actor.SKIN_NAMES.size(), h)
					var hats = 0
					for node in Actor._HATS:
						hats += int(actor._part[node].visible)
					require(hats == (0 if h == 5 else 1), "hat count")
			actor.set_style(0)
			actor.set_features(0, 0, 0)
		var swings = 0
		for speed in [0., .375, 1.25, 2.9, 5.5]:
			var floor_min = 500.
			var floor_max = -500.
			var xy_max = 0.
			var low_tail = 1.
			for i in range(212):
				actor.pose(speed, "", 1. / 60.)
				if (head.get_blend_shape_value(Actor.Courier.BLINK_R) > .8 if kind == "player" else not actor._part["EyeR"].visible):
					swings += 1
				if i < 32:
					continue
				var bottom = 100.
				for key in ["FootL", "FootR"]:
					var t: Transform3D = actor._part[key].global_transform
					for p in t * verts[key]:
						bottom = minf(bottom, p.y)
					xy_max = maxf(xy_max, absf(t.origin.z))
				if actor._part.has("Tail"):
					for p in actor._part["Tail"].global_transform * verts["Tail"]:
						low_tail = minf(low_tail, p.y)
				floor_min = minf(floor_min, bottom)
				floor_max = maxf(floor_max, bottom)
			print(
				kind,
				" ",
				speed,
				" feet limits ",
				Vector2(floor_min, floor_max),
				" stride +/-",
				xy_max,
				" tail ",
				low_tail
			)
			require(floor_min >= -.00001, "sole depth")
			require(floor_max < (.105 if speed > 3 else .05), "airborne excursion")
			require(low_tail > .032, "tail height")
		require(swings > 1, "blink")
		for act in ["sit", "work", "wave", "carry", "phone", ""]:
			var near = 100.
			for j in range(60):
				actor.pose(0., act, 1. / 60., act == "work")
				if actor.phone_socket.visible:
					var local = (
						head.global_transform.affine_inverse() * actor.phone_socket.global_transform
					)
					for v in local * verts["Phone"]:
						var scaled = (v - Vector3(0, .342, -.01)) / Vector3(.368, .333, .351)
						near = minf(near, scaled.length())
			if near < 100.:
				print(kind, " phone normalized face clearance", near)
				require(near > 1.075, "phone must clear the face")
			require(actor.hand_socket.visible == (act == "carry"), "carry mount")
			require(actor.phone_socket.visible == (act == "phone"), "display mount")
			require(actor._part["Phone"].visible == (act == "phone"), "built-in phone")
			if act == "work":
				require(actor._palms[0].z > .35 and actor._palms[0].y > .70, "keyboard reach")
			if act == "phone":
				actor.show_phone_model(false)
				require(not actor._part["Phone"].visible, "device replacement")
				actor.show_phone_model(true)
		var t0 = Time.get_ticks_usec()
		for i in 3000:
			actor.pose(2.9, "carry", 1. / 60.)
		print(kind, " avg pose ", (Time.get_ticks_usec() - t0) / 3000., " us")
	print(checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
