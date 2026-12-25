extends MeshInstance3D
## A continuous curved faceplate, knit band and rear adjuster. Points are
## specified as (arc length, height, radius) in the moving Head's local frame.
const FINISH = preload("res://plugins/bundled/visor/visor.gdshader")
enum { GLASS, SEAL, SHELL, KNIT, BRASS, LIGHT }
static var _shared: ArrayMesh

func _notification(what: int) -> void:
	if what == NOTIFICATION_PARENTED:
		var fit := get_parent().get_node_or_null(^"VisorFit") as Node3D
		transform = fit.transform if fit else Transform3D.IDENTITY


func _init() -> void:
	name = &"Visor"
	hide()
	if not _shared:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		# Rings run from the middle of the lens, over its rolled lip and
		# back into the dark face cushion. Finish applies between rings.
		# VisorFit scales this standard frame to the eye line of the wearer.
		_pad(tool, .0, .211, .39, .124, [
			[.0, .465], [.28, .464, GLASS], [.55, .461, GLASS],
			[.76, .456, GLASS], [.85, .452, GLASS], [.89, .446, GLASS],
			[.91, .44, SEAL], [.966, .44, SHELL], [1., .432, SHELL],
			[1., .41, SHELL], [.97, .402, SHELL], [.94, .398, SEAL],
			[.93, .35, SEAL], [.82, .305, SEAL]
		], 80)
		_band(tool)
		for side in [-1., 1.]:
			_pad(tool, side * 1.034, .264, .066, .046, [
				[.0, .48], [.36, .479, LIGHT], [.58, .478, SEAL],
				[.70, .475, BRASS], [.9, .476, SHELL], [1., .468, SHELL],
				[1., .44, SHELL], [.88, .41, SEAL]
			], 28)
		_pad(tool, PI, .235, .12, .058, [
			[.0, .491], [.4, .49, LIGHT], [.65, .49, SEAL],
			[.73, .488, BRASS], [.9, .488, SHELL], [1., .48, SHELL],
			[1., .45, SHELL], [.9, .428, SEAL]
		], 36)
		var material := ShaderMaterial.new()
		material.shader = FINISH
		tool.set_material(material)
		tool.generate_normals()
		tool.index()
		_shared = tool.commit()
	mesh = _shared


# Superellipse sections keep curved corners on both the glass and clasps.
static func _pad(tool: SurfaceTool, yaw: float, level: float, width: float,
		height: float, rings: Array, sides: int) -> void:
	var previous := PackedVector3Array()
	var profile := PackedVector2Array()
	var power := 5.25 if yaw == .0 else 3.
	for i in sides:
		var axis := Vector2.from_angle(-TAU * i / sides)
		var norm := pow(absf(axis.x), power) + pow(absf(axis.y), power)
		profile.append(axis / pow(norm, 1. / power))
	for ring: Array in rings:
		var row := PackedVector3Array()
		for v in profile:
			var uv := v * float(ring[0])
			var theta := yaw + uv.x * width / .45
			var y := level + height * uv.y
			var radius := float(ring[1])
			if yaw == .0:
				# Stand clear of the temples. The light seal dips around
				# each cheek and arches over the bridge of the nose.
				radius += lerpf(-.035, .038, uv.x * uv.x)
				y += .024 * exp(-32. * uv.x * uv.x) * maxf(.0, -uv.y)
				y -= .026 * uv.x * uv.x * uv.y
			row.append(Vector3(sin(theta) * radius, y, cos(theta) * radius))
		if not previous.is_empty():
			for i in sides:
				var j := (i + 1) % sides
				_strip(tool, previous[i], row[i], row[j], previous[j], ring[2])
		previous = row


static func _band(tool: SurfaceTool) -> void:
	# A rolled binding around a softer knit. Keep it clear of both the
	# moving hair and the ears by sweeping up a little at each temple.
	var section := [
		[.34, .034], [.437, .047, SEAL], [.452, .05, SHELL],
		[.458, .044, SHELL], [.459, .036, SHELL], [.46, .035, KNIT],
		[.46, -.035, KNIT], [.459, -.036, KNIT], [.458, -.044, SHELL],
		[.452, -.05, SHELL], [.437, -.047, SHELL], [.34, -.034, SEAL]
	]
	var previous := PackedVector3Array()
	for i in 81:
		var theta := lerpf(.71, TAU - .71, i / 80.)
		var back := smoothstep(.0, .94, -cos(theta))
		var y := .264 - .029 * back
		var row := PackedVector3Array()
		for p: Array in section:
			var r := float(p[0]) + .015 * back
			row.append(Vector3(sin(theta) * r, y + p[1], cos(theta) * r))
		if i:
			for k in range(1, section.size()):
				_strip(tool, previous[k-1], row[k-1], row[k], previous[k], section[k][2])
		previous = row


static func _strip(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, finish: int) -> void:
	tool.set_uv2(Vector2(finish, .0))
	tool.add_vertex(a)
	tool.add_vertex(b)
	tool.add_vertex(c)
	if a != d:
		tool.add_vertex(a)
		tool.add_vertex(c)
		tool.add_vertex(d)
