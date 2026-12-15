## Render with Godot's actual SVG pipeline. The generated assets and checks
## stay in the temporary badge project created by verify.mjs.
extends SceneTree

const NAMES := ["phone", "work", "browser", "agent", "editor", "bag", "camera",
	"build", "devices", "find", "album", "style", "settings", "radio", "game"]

func _initialize() -> void:
	var failed := false
	var output := ProjectSettings.globalize_path("res://proofs/")
	DirAccess.make_dir_recursive_absolute(output)
	for id: String in NAMES:
		var path := "res://badges/" + id + ".svg"
		var tex := load(path) as Texture2D
		var size := 256 if id == "game" else 128
		if not tex or tex.get_width() != size or tex.get_height() != size:
			push_error("Invalid import dimensions for " + id)
			failed = true
			continue
		var pixels := tex.get_image()
		var bounds := pixels.get_used_rect()
		if bounds.position.x < 1 or bounds.position.y < 1 or bounds.end.x >= size or bounds.end.y >= size:
			push_error("Clipped corners on " + id)
			failed = true
		if float(bounds.get_area()) < size * size * .86 or pixels.get_pixel(size/2,size/2).a < .9:
			push_error("Empty badge " + id)
			failed = true
		var large := Image.new()
		if large.load_svg_from_string(FileAccess.get_file_as_string(path), 2.) != OK:
			push_error("Could not rasterize " + id)
			failed = true
			continue
		if large.save_png(output + id + ".png") != OK:
			push_error("Could not write proof for " + id)
			failed = true
	if not failed:
		print("Verified %d imported SVGs. Individual proofs in %s" % [NAMES.size(),output])
	quit(1 if failed else 0)

