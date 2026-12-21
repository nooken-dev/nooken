## End-to-end check of the real image shader, material replacement and GPU UVs.
extends SceneTree

const Kit := preload("res://features/objects/kit.gd")
const MEDIA := preload("res://surface.gdshader")
const COLOURS := [Color.RED, Color.GREEN, Color.BLUE, Color.YELLOW]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var camera := Camera3D.new()
	camera.near = .01
	camera.fov = 38.
	root.add_child(camera)
	var pixels := Image.create(256,128,false,Image.FORMAT_RGBA8)
	var live := ImageTexture.create_from_image(pixels)
	var failures := 0
	var checks := 0
	for kind: String in Kit.SCREENS:
		var body := Kit.make(kind)
		root.add_child(body)
		var screen := body.get_node("Screen") as MeshInstance3D
		var size: Vector2 = screen.mesh.size
		var material := ShaderMaterial.new()
		material.shader = MEDIA
		material.set_shader_parameter("artwork", live)
		material.set_shader_parameter("ratio", 1.)
		material.set_shader_parameter("display", kind in ["tv","computer","hub","printer"])
		screen.material_override = material
		var target := screen.global_position
		var span := maxf(size.y,size.x/root.size.aspect())
		camera.position = target + Vector3(-.23,.31,2.16)*span
		camera.look_at(target)
		for frame in 2:
			for cell in 4:
				var region := Rect2i((cell%2)*128,(cell/2)*64,128,64)
				pixels.fill_rect(region, COLOURS[(cell + frame) % 4])
			live.update(pixels)
			Kit.set_style(body,frame + 1)
			for i in 3:
				await RenderingServer.frame_post_draw
			var photo := root.get_texture().get_image()
			for cell in 4:
				var offset := Vector3(((cell%2)-.5)*size.x*.61,(.5-cell/2)*size.y*.61,0.)
				var uv := camera.unproject_position(screen.to_global(offset)) / root.get_visible_rect().size
				var at := Vector2i(uv * Vector2(photo.get_size()))
				var colour := photo.get_pixelv(at)
				var expected: Color = COLOURS[(cell+frame)%4]
				checks += 1
				for k in 3:
					if absf(colour[k]-expected[k]) > .32:
						push_error("%s quadr. %d shows %s instead of %s" % [kind,cell,colour,expected])
						failures += 1
						break
		body.free()
	print("Checked %d GPU samples on %d live displays, %d failures." % [checks,Kit.SCREENS.size(),failures])
	quit(0 if failures==0 else 1)
