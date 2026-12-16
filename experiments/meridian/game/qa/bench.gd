extends Node
## Engine frame cadence. Does not measure monitor scanout or input latency.
var lock_pixels := 0
var screen: RID
var hz := 100
var samples := PackedFloat64Array()
var frames := PackedFloat64Array()
var began := 0
var previous := 0
var probes := 0
var gpu := ""
var client_frames := 0


func _usage() -> float:
	var info := FileAccess.open("/proc/self/stat",FileAccess.READ).get_line().rsplit(") ",true,1)
	if info.size()!=2:
		return 0.0
	var fields := info[1].split(" ")
	return (float(fields[11])+float(fields[12]))/hz


func _quantile(data: PackedFloat64Array, q: float) -> float:
	if data.is_empty():
		return 0.0
	data.sort()
	return snappedf(data[clampi(ceili(data.size()*q)-1,0,data.size()-1)],0.01)


func _done() -> void:
	var now := Time.get_ticks_usec()
	if previous and now-previous>50:
		frames.append((now-previous)*0.001)
	previous = now
	var elapsed := RenderingServer.viewport_get_measured_render_time_gpu(screen)
	if is_finite(elapsed) and elapsed>0.0:
		samples.append(elapsed)
	probes += 1


func start(ui: Node, args: PackedStringArray) -> void:
	screen = get_viewport().get_viewport_rid()
	gpu = RenderingServer.get_video_adapter_name()
	var output: Array = []
	if OS.execute("/usr/bin/getconf",["CLK_TCK"],output)==0:
		hz = maxi(1,int(str(output[0]).strip_edges()))
	var length := 4.0
	var tests := [3,2,1]
	for option in args:
		if option.begins_with("--seconds="):
			length = clampf(float(option.trim_prefix("--seconds=")),1.5,60.0)
		if option.begins_with("--pixels="):
			lock_pixels = int(option.trim_prefix("--pixels="))
		if option.begins_with("--preset="):
			tests = [clampi(int(option.trim_prefix("--preset=")),0,3)]
	RenderingServer.viewport_set_measure_render_time(screen,true)
	await get_tree().create_timer(1.0).timeout
	for q: int in tests:
		ui.quality = q
		ui._graphics()
		if lock_pixels>0:
			get_viewport().scaling_3d_scale = clampf(sqrt(lock_pixels / get_viewport().get_visible_rect().get_area()),0.3,1.0)
		ui.field.relocate(ui.field._home)
		await get_tree().create_timer(0.6).timeout
		if "--breakdown" in args:
			await _breakdown(ui,length)
		else:
			await _measure(ui,length,"walk")
	if "--clients" in args and OS.get_environment("MERIDIAN_QA")=="1":
		ui.field.relocate(ui.field._home)
		ui.session.issue.connect(func(message: String):printerr("Fixture host ",message))
		var id: int = ui.session.launch("chrome","Studio")
		ui.session.frame.connect(func(window: int):
			if id == window:
				client_frames+=1)
		var end := Time.get_ticks_msec()+11000
		# A toplevel may announce its title before committing the first buffer.
		while Time.get_ticks_msec()<end and (not ui.session.texture(id) or not "West ridge" in ui.session.info(id).get("title","")):
			await get_tree().process_frame
		if not ui.session.texture(id) or not "West ridge" in ui.session.info(id).get("title",""):
			printerr("Chrome fixture unavailable, slot ",id," texture ",ui.session.texture(id)," state ",ui.session.info(id).get("state","absent"))
			ui.field.mix.finish(2)
			return
		await get_tree().create_timer(0.6).timeout
		var key := InputEventKey.new()
		key.keycode = KEY_F7
		key.physical_keycode = KEY_F7
		key.pressed = true
		ui.session.key(key)
		key.pressed = false
		ui.session.key(key)
		await get_tree().create_timer(0.3).timeout
		await _measure(ui,length,"chrome")
		ui.desks.power(true)
		await get_tree().create_timer(0.6).timeout
		await _measure(ui,length,"focus")
		ui.desks.power(false)
		var other: int = ui.session.launch("editor","Studio")
		end = Time.get_ticks_msec()+8000
		while Time.get_ticks_msec()<end and (not ui.session.texture(other) or not ui.desks.covered):
			await get_tree().process_frame
		if not ui.session.texture(other) or not ui.desks.covered:
			printerr("Working set did not tile, aborting")
			ui.field.mix.finish(2)
			return
		await get_tree().create_timer(0.6).timeout
		await _measure(ui,length,"tiles")
		# Let the browser mark its disposable profile clean before the next run.
		for window: int in [other,id]:
			ui.session.close(window)
			end = Time.get_ticks_msec()+4000
			while ui.session.windows.has(window) and Time.get_ticks_msec()<end:
				await get_tree().process_frame
		await get_tree().create_timer(0.35).timeout
	RenderingServer.viewport_set_measure_render_time(screen,false)
	ui.field.mix.finish(0)


func _measure(ui: Node, length: float, label: String) -> void:
	frames.clear()
	samples.clear()
	probes = 0
	previous = 0
	client_frames = 0
	var cpu := _usage()
	RenderingServer.frame_post_draw.connect(_done)
	began = Time.get_ticks_usec()
	while Time.get_ticks_usec() - began < int(length*1000000.0):
		var time := (Time.get_ticks_usec()-began)*0.000001
		if label=="walk":
			ui.field.keys = {KEY_W:true} if fmod(time,4.0)<2.0 else {KEY_S:true}
			ui.field.yaw = 0.13*sin(time*TAU/4.0)
		await get_tree().process_frame
	var elapsed := (Time.get_ticks_usec()-began)*0.000001
	RenderingServer.frame_post_draw.disconnect(_done)
	cpu = (_usage()-cpu)/elapsed
	ui.field.reset_controls()
	var stats := {"scenario":label,"gpu":gpu,"size":str(get_viewport().get_visible_rect().size),
		"scene_paused":get_viewport().disable_3d,"preset":ui.MODES[ui._quality],"scale":snappedf(get_viewport().scaling_3d_scale,0.001),
		"draws":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		"vsync":DisplayServer.window_get_vsync_mode(),"seconds":snappedf(elapsed,0.001),"frames":probes,"fps":snappedf(probes/elapsed,0.1),
		"p50_ms":_quantile(frames,0.50),"p95_ms":_quantile(frames,0.95),"p99_ms":_quantile(frames,0.99),
		"gpu_p50_ms":_quantile(samples,0.50),"gpu_p95_ms":_quantile(samples,0.95),
		"app_updates_per_s":snappedf(client_frames/elapsed,0.1),"cpu_cores":snappedf(cpu,0.01)}
	print("MERIDIAN_BENCH ",JSON.stringify(stats))

## Isolate costs without changing the camera or swapping quality levels.
## These deltas overlap and should not be summed.
func _breakdown(ui: Node, length: float) -> void:
	var world: Node3D = ui.field
	var view := get_viewport()
	var saved_aa := view.screen_space_aa
	var parts := {
		"full":[], "ground":["Sward"], "grass":["Meadow"], "flowers":["Wildflowers"],
		"world_detail":["Ridge","Riverstone","Grove"],
		"water":["Strait"], "sites":["Waystations"], "character":["Traveller"],
		"shadow":[], "hard_shadow":[], "fxaa":[], "full_again":[]
	}
	for label: String in parts:
		var hidden := []
		for child: Node in world.get_children():
			if child.name in parts[label] and child is Node3D and child.visible:
				child.hide()
				hidden.append(child)
		if label=="shadow":
			world.lights.light.shadow_enabled = false
		elif label=="hard_shadow":
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
		elif label=="fxaa":
			view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		await get_tree().create_timer(0.26).timeout
		await _measure(ui,length,label)
		for item: Node3D in hidden:
			item.show()
		world.lights.light.shadow_enabled = true
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW if ui._quality==3 else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
		view.screen_space_aa = saved_aa
