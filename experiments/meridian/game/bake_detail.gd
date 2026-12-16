extends RefCounted
## Offline only. The Windows study uses one unlit vertex-color material. Clip
## the nearby leaf cards against the real opacity masks when exporting so an
## opaque quadrilateral never stands in for a transparent spray in the canopy.
const Geometry := preload("res://field/geometry.gd")
const THRESHOLD := 0.42
var mesh := Geometry.new()
var mask: Image
var size := Vector2i.ZERO
var edges := {}
var leaves := PackedColorArray()
var kind := ""
var dye := Color.WHITE


func refine(source: Array, material: String, subdivisions: int, stamp: Image, palette: PackedColorArray, tint: Color) -> Geometry:
	kind = material
	mask = stamp
	dye = tint
	leaves = palette
	if mask:
		size = mask.get_size()
	var points: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = source[Mesh.ARRAY_NORMAL]
	var pigments: PackedColorArray = source[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = source[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	for step in range(0,indices.size(),3):
		var a := indices[step]
		var b := indices[step+1]
		var c := indices[step+2]
		var previous := -1
		var cuts := subdivisions
		if kind=="Sprig" and minf(uv[a].y,minf(uv[b].y,uv[c].y))>0.935:
			cuts = 1
		for j in cuts+1:
			var row := mesh.points.size()
			var v := float(j)/cuts
			for i in cuts+1-j:
				var u := float(i)/cuts
				var w := 1.0-u-v
				_sample(points[a]*w+points[b]*u+points[c]*v,
					(normals[a]*w+normals[b]*u+normals[c]*v).normalized(),
					pigments[a]*w+pigments[b]*u+pigments[c]*v,
					uv[a]*w+uv[b]*u+uv[c]*v)
			if j:
				for i in cuts+1-j:
					_clip(previous+i,previous+i+1,row+i)
					if i>0:
						_clip(row+i-1,previous+i,row+i)
			previous = row
	return _compact()


func _compact() -> Geometry:
	# Triangles are refined independently. Remove samples outside the mask
	# and share their boundary vertices again before serializing the snapshot.
	var remap := PackedInt32Array()
	remap.resize(mesh.points.size())
	remap.fill(-1)
	var welded := {}
	var result := Geometry.new()
	result.tris.resize(mesh.tris.size())
	for i in mesh.tris.size():
		var src := mesh.tris[i]
		if remap[src]<0:
			var key := Vector3i((mesh.points[src]*20000.0).round())
			if not welded.has(key):
				welded[key] = result.points.size()
				result.points.append(mesh.points[src])
				result.normals.append(mesh.normals[src])
				result.colors.append(mesh.colors[src])
			remap[src] = welded[key]
		result.tris[i] = remap[src]
	return result


func _sample(p: Vector3, n: Vector3, c: Color, uv: Vector2) -> void:
	if kind=="Pennant":
		var wave := uv.x*6.87+uv.y*1.1
		var flutter := sin(wave*2.3-1.3*uv.y)
		p.y += uv.x*(0.147*sin(wave)+0.041*flutter)
		p.x -= uv.x*(0.074+0.057*cos(wave))
		p.z += uv.x*(0.183*cos(wave)+0.036*flutter)
		var edge := minf(uv.y,1.0-uv.y)
		var hem := 1.0-0.58*edge-uv.x
		var ring := Vector2((uv.x-0.311)*2.24,uv.y-0.50).abs()
		var r := ring.length()
		var spoke := absf(maxf(ring.x,ring.y)-0.259)+1.75*minf(ring.x,ring.y)-0.104
		var mark := minf(minf(r-0.112,absf(r-0.222)-0.019),spoke)
		var binding := minf(absf(edge-0.066)-0.014,absf(hem-0.055)-0.009)
		var ink := minf(mark,minf(binding,absf(uv.x-0.049)-0.009))
		c = dye.lerp(Color(1.0,0.79,0.45),1.-smoothstep(-0.01,0.01,ink))
		c.a = 1.0
	else:
		var texel := mask.get_pixel(clampi(int(uv.x*size.x),0,size.x-1),clampi(int(uv.y*size.y),0,size.y-1))
		if kind=="Foliage":
			var key := c.r+(texel.r-0.45)*0.43+(texel.g-0.56)*0.12
			c = leaves[clampi(roundi(key*255.0),0,255)]
		else:
			c *= Color(0.49+texel.r,0.49+texel.g,0.49+texel.b)
		c.a = texel.a
	mesh.points.append(p)
	mesh.normals.append(n)
	mesh.colors.append(c)


func _cut(inside: int, outside: int) -> int:
	# Each cut edge belongs to two adjacent triangles. Reuse its vertex.
	var key := (inside<<32)|outside
	if edges.has(key):
		return edges[key]
	var a := mesh.colors[inside].a
	var t := (a-THRESHOLD)/(a-mesh.colors[outside].a)
	var index := mesh.points.size()
	mesh.points.append(mesh.points[inside].lerp(mesh.points[outside],t))
	mesh.normals.append(mesh.normals[inside])
	mesh.colors.append(mesh.colors[inside])
	edges[key] = index
	return index


func _partial(a: int, b: int, c: int, keep_a: bool) -> void:
	if keep_a:
		mesh.tris.append(a)
		mesh.tris.append(_cut(a,b))
		mesh.tris.append(_cut(a,c))
	else:
		mesh.join_quad(_cut(b,a),b,c,_cut(c,a))


func _clip(a: int, b: int, c: int) -> void:
	var x := mesh.colors[a].a>=THRESHOLD
	var y := mesh.colors[b].a>=THRESHOLD
	var z := mesh.colors[c].a>=THRESHOLD
	if x==y and y==z:
		if x:
			mesh.tris.append(a)
			mesh.tris.append(b)
			mesh.tris.append(c)
	elif x==y:
		_partial(c,a,b,z)
	elif x==z:
		_partial(b,c,a,y)
	else:
		_partial(a,b,c,x)
