extends Node

const World := preload("res://field/field.gd")
var field := World.new()
var ui := preload("res://shell/shell.gd").new()


func _ready() -> void:
	add_child(field)
	ui.field = field
	add_child(ui)
	print("Meridian startup   ",get_window().size,"   ",DisplayServer.screen_get_refresh_rate(get_window().current_screen)," Hz   ",ui.MODES[ui._quality],"   scale ",get_viewport().scaling_3d_scale,"   frame limit ",Engine.max_fps)
	if "--blue-hour" in OS.get_cmdline_user_args():
		ui.blue_hour = true
		field.set_evening(true)
	for option in OS.get_cmdline_user_args():
		if option=="--benchmark" and OS.get_environment("MERIDIAN_QA")=="1":
			var bench := preload("res://qa/bench.gd").new()
			add_child(bench)
			bench.start(ui,OS.get_cmdline_user_args())
			return
		if option=="--workspaces" and OS.get_environment("MERIDIAN_QA")=="1":
			var spaces := preload("res://qa/workspaces.gd").new()
			add_child(spaces)
			spaces.start(ui)
			return
		if option=="--route" and OS.get_environment("MERIDIAN_QA")=="1":
			var route := preload("res://qa/route.gd").new()
			add_child(route)
			route.start(ui)
			return
		if option=="--exercise" and OS.get_environment("MERIDIAN_QA")=="1":
			var check := preload("res://qa/check.gd").new()
			add_child(check)
			check.start(ui)
			return
		if option.begins_with("--bake="):
			for frame in 14:
				await RenderingServer.frame_post_draw
			var err := preload("res://mrd.gd").new().save(field,option.trim_prefix("--bake="))
			field.mix.finish(err)
		if option.begins_with("--shot="):
			_snapshot(option.trim_prefix("--shot="))


func _snapshot(path: String) -> void:
	for frame in 32:
		await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png(path)
	print("Screenshot ", path, ": ", error_string(err), "  draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), "  primitives ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	field.mix.finish(err)
