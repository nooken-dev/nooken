extends SceneTree
# The caller runs this copy inside a private, empty project. All I/O is local
# to the proof directory, without importing anything into the main game.
const EDGE := 512
const HERO := 285
const MINI := 48
const PAD := 15

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := args[0]
	var names := args.slice(1)
	var hero := Image.create((HERO+PAD)*4+PAD,(HERO+PAD)*ceili(names.size()/4.0)+PAD,false,Image.FORMAT_RGB8)
	hero.fill(Color('e8e2cf'))
	var mini := Image.create((MINI+9)*names.size()+9,120,false,Image.FORMAT_RGB8)
	mini.fill(Color('f5edd8'))
	mini.fill_rect(Rect2i(0,60,mini.get_width(),60),Color('203339'))
	for i in names.size():
		var key := 'res://'+names[i]
		if mode == 'draw':
			var art := Image.new()
			var status := art.load_svg_from_string(FileAccess.get_file_as_string(key+'.svg'))
			if status != OK or art.get_size() != Vector2i(1024,1024):
				printerr('Failed to render ',names[i])
				quit(1)
				return
			if art.detect_alpha() != Image.ALPHA_NONE:
				printerr('Unexpected transparent pixels in ',names[i])
				quit(1)
				return
			art.convert(Image.FORMAT_RGB8)
			var out := FileAccess.open(key+'.hi',FileAccess.WRITE)
			out.store_buffer(art.get_data())
			out.close()
		else:
			var rgb := FileAccess.get_file_as_bytes(key+'.rgb')
			var pic := Image.create_from_data(EDGE,EDGE,false,Image.FORMAT_RGB8,rgb)
			if pic.save_png(key+'.png') != OK:
				printerr('Failed to encode ',names[i])
				quit(1)
				return
			var check := Image.load_from_file(ProjectSettings.globalize_path(key+'.png'))
			if check == null or check.get_size() != Vector2i(EDGE,EDGE) or check.get_data() != rgb:
				printerr('PNG round trip error ',names[i])
				quit(1)
				return
			pic.resize(HERO,HERO,Image.INTERPOLATE_LANCZOS)
			hero.blit_rect(pic,Rect2i(0,0,HERO,HERO),Vector2i(PAD+(i%4)*(HERO+PAD),PAD+floori(i/4.0)*(HERO+PAD)))
			for row in 2:
				var tile := check.duplicate() as Image
				tile.resize(MINI,MINI,Image.INTERPOLATE_LANCZOS if row == 0 else Image.INTERPOLATE_BILINEAR)
				mini.blit_rect(tile,Rect2i(0,0,MINI,MINI),Vector2i(9+i*(MINI+9),6+row*60))
	if mode != 'draw':
		hero.save_png('res://proof.png')
		mini.save_png('res://small.png')
	quit(0)
