extends SceneTree
## Bake the repeating brush field. Run from the root with
## godot --headless --path game --script ../scripts/scenery/strokes.gd
## All four channels are data. Keep them linear and mip together.

const SIZE := 256
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	rng.seed = 38617
	var pools := field(5)
	var grain := field(19)
	var dabs := strokes(1700, false)
	var leaves := strokes(1150, true)
	var data := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var i := y * SIZE + x
			data.set_pixel(x, y, Color(pools[i], dabs[i], leaves[i], grain[i]))
	data.generate_mipmaps()
	var texture := ImageTexture.create_from_image(data)
	quit(ResourceSaver.save(texture, "res://world/scenery/strokes.res", ResourceSaver.FLAG_COMPRESS))


func field(period: int) -> PackedFloat32Array:
	var grid := PackedFloat32Array()
	for i in period * period:
		grid.append(rng.randf())
	var result := PackedFloat32Array()
	for y in SIZE:
		var v := float(y * period) / SIZE
		var a := floori(v) * period
		var b := (a + period) % grid.size()
		for x in SIZE:
			var u := float(x * period) / SIZE
			var j := floori(u)
			var k := (j + 1) % period
			var f := smoothstep(0., 1., u - j)
			result.append(lerpf(lerpf(grid[a+j], grid[a+k], f), lerpf(grid[b+j], grid[b+k], f),
					smoothstep(0., 1., v - floorf(v))))
	return result


func strokes(count: int, leaf: bool) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(SIZE * SIZE)
	result.fill(.5)
	for i in count:
		var center := Vector2i(rng.randi() % SIZE, rng.randi() % SIZE)
		var along := Vector2.from_angle(rng.randf_range(-1.4, 1.4) if leaf else rng.randf_range(-.67, .21))
		var across := along.orthogonal()
		var radius := rng.randf_range(3., 8.5 if leaf else 13.)
		var width := radius * rng.randf_range(.34, .64) if leaf else rng.randf_range(1., 3.8)
		var ink := rng.randf()
		var extent := ceili(radius + width)
		for j in range(-extent, extent+1):
			for k in range(-extent, extent+1):
				var p := Vector2(k, j)
				var x := p.dot(along) / radius
				var y := p.dot(across) / width
				var d := y*y + absf(x) if leaf else maxf(absf(x + .19*y), absf(y + .16*x*x))
				if d > 1.: continue
				var at := posmod(center.y+j, SIZE) * SIZE + posmod(center.x+k, SIZE)
				result[at] = lerpf(result[at], ink, 1.-smoothstep(.67, 1., d))
	return result
