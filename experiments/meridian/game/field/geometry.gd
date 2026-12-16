extends RefCounted

## A brush collects similarly lit geometry into a single draw. Inputs are
## palette (sRGB) values. All shader and GLB vertex colors are linear.
var points := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var tex := PackedVector2Array()
var tris := PackedInt32Array()


func put(p: Vector3, n: Vector3, c: Color, uv := Vector2.ZERO) -> int:
	var id := points.size()
	points.push_back(p)
	normals.push_back(n)
	colors.push_back(c.srgb_to_linear())
	tex.push_back(uv)
	return id


func join_quad(a: int, b: int, c: int, d: int) -> void:
	tris.append(a)
	tris.append(b)
	tris.append(c)
	tris.append(a)
	tris.append(c)
	tris.append(d)


func tri(a: Vector3, b: Vector3, c: Vector3, col: Color, n := Vector3.UP) -> void:
	tris.append(put(a, n, col))
	tris.append(put(b, n, col))
	tris.append(put(c, n, col))


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a).normalized()
	var i := put(a, n, col)
	put(b, n, col)
	put(c, n, col)
	put(d, n, col)
	join_quad(i, i + 1, i + 2, i + 3)


func block(center: Vector3, span: Vector3, col: Color, frame := Basis.IDENTITY) -> void:
	var x := frame.x * span.x * 0.5
	var y := frame.y * span.y * 0.5
	var z := frame.z * span.z * 0.5
	quad(center-y-x+z, center+y-x+z, center+y+x+z, center-y+x+z, col)
	quad(center-y+x-z, center+y+x-z, center+y-x-z, center-y-x-z, col)
	quad(center-y+x+z, center+y+x+z, center+y+x-z, center-y+x-z, col)
	quad(center-y-x-z, center+y-x-z, center+y-x+z, center-y-x+z, col)
	quad(center+y-x-z, center+y+x-z, center+y+x+z, center+y-x+z, col)
	quad(center-y-x+z, center-y+x+z, center-y+x-z, center-y-x-z, col)


func rod(a: Vector3, b: Vector3, r1: float, r2: float, col: Color, sides := 9, closed := false) -> void:
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := axis.cross(u)
	var base := points.size()
	for k in sides:
		var angle := TAU * k / sides
		var n := u * cos(angle) + v * sin(angle)
		var j := base + 2 * ((k + 1) % sides)
		var i := put(a + r1 * n, n, col * Color(0.90,0.91,0.94))
		put(b + r2 * n, n, col)
		join_quad(i, i + 1, j + 1, j)
	if closed:
		for k in range(1, sides-1):
			tri(points[base+1], points[base+2*k+3], points[base+2*k+1], col, axis)
			tri(points[base], points[base+2*k], points[base+2*k+2], col, -axis)


## A continuous irregular crown. One set of rings produces both the soft
## reflected light at the base and the broken highlights at the top.
func crown(center: Vector3, radii: Vector3, lo: Color, hi: Color, rough: float, sides := 10, rings := 6, lean := 0.0) -> void:
	var base := points.size()
	var phase := center.x * 23.213 + center.z * 6.721
	for h in rings + 1:
		var f := float(h) / rings
		var latitude := PI * (f - 0.5)
		var rise := sin(latitude)
		var width := cos(latitude)
		for k in sides:
			var theta := TAU * (k + (h % 2) * 0.33) / sides
			var unit := Vector3(cos(theta) * width, rise, sin(theta) * width)
			var wobble := sin(phase + k * 7.26 + h * 4.29) * 0.54 + cos(phase + k * 12.19 - h) * 0.46
			var p := center + unit * radii * (1.0 + rough * wobble * width)
			p.x += lean * rise
			var tint := lo.lerp(hi, smoothstep(0.04, 0.91, f - unit.x * 0.16 + wobble * rough * 0.42))
			var normal := (unit / radii).normalized()
			var i := put(p, normal, tint)
			if h:
				var j := base + h * sides + (k + 1) % sides
				join_quad(i-sides, j-sides, j, i)


func finish(parent: Node, label: String, shader: Material, shadows := false) -> MeshInstance3D:
	if tris.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = tex
	arrays[Mesh.ARRAY_INDEX] = tris
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var item := MeshInstance3D.new()
	item.name = label
	item.mesh = mesh
	item.material_override = shader
	if not shadows:
		item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(item)
	return item
