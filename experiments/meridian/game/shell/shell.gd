extends "res://shell/menus.gd"

const Field := preload("res://field/field.gd")
const Display := preload("res://shell/display.gd")
const Prefs := "user://meridian.cfg"
const ARROWS := {KEY_LEFT:Vector2.LEFT,KEY_RIGHT:Vector2.RIGHT,KEY_UP:Vector2.UP,KEY_DOWN:Vector2.DOWN}
var field: Field
var cover := preload("res://shell/cover.gd").new()
var planes := {}
var drag := {}
var grab := -1
var grab_buttons := 0
var saved_focus := -1
var welcome_until := 0
var notice_until := 0
var notice := ""
var near := -1
var frame_status := ""
var _tick := 0
var _quality := 1
var _previous_size := Vector2.ZERO
var _modal := false
var _used: Dictionary = {}
var _delivered: Dictionary = {}


func _ready() -> void:
	super()
	field.camera.add_child(cover)
	desks.changed.connect(_sync)
	desks.feed.connect(_feed)
	desks.message.connect(toast)
	desks.frozen.connect(_freeze)
	session.indexed.connect(find_items)
	get_tree().auto_accept_quit = false
	get_window().close_requested.connect(request_exit)
	session.opened.connect(_stop_close)
	session.closed.connect(_forgotten)
	session.frame.connect(_frame)
	add_child(desks)
	var prefs := ConfigFile.new()
	if OS.get_environment("MERIDIAN_QA")!="1" and prefs.load(Prefs)==OK:
		quality = clampi(int(prefs.get_value("picture","quality",0)),0,MODES.size()-1)
		frame_limit = clampi(int(prefs.get_value("picture","limit",0)),0,LIMITS.size()-1)
		ui_step = clampi(int(prefs.get_value("picture","size",0)),0,SIZES.size()-1)
		show_fps = bool(prefs.get_value("picture","fps",false))
		show_help = bool(prefs.get_value("picture","help",true))
		sky_sound = bool(prefs.get_value("picture","sound",true))
		blue_hour = bool(prefs.get_value("picture","blue_hour",false))
		var preferred := clampi(int(prefs.get_value("desks","theme",0)),0,APP_THEMES.size()-1)
		if preferred and session.set_app_theme(APP_THEMES[preferred].to_lower()):
			app_theme = preferred
		field.set_evening(blue_hour)
		for i in 3:
			desks.tiled[i] = bool(prefs.get_value("desks",str(i),true))
	AudioServer.set_bus_mute(0,not sky_sound)
	# Use the existing bridge's mailbox mode on Dozen. Immediate mode on
	# this WSLg stack can fall back to a render queue paced by the host.
	if OS.get_environment("PUFFIN_DOZEN")=="1" or (RenderingServer.get_video_adapter_vendor()=="Intel" and RenderingServer.get_video_adapter_type()==RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_MAILBOX)
	get_window().min_size = Vector2i(670,426)
	get_window().focus_exited.connect(_lost)
	get_window().focus_entered.connect(_regain)
	resized.connect(_resize)
	clock = Time.get_time_string_from_system().left(5)
	welcome_until = Time.get_ticks_msec()+19500
	_resize()
	_sync()



func _save() -> void:
	if OS.get_environment("MERIDIAN_QA")=="1":
		return
	var prefs := ConfigFile.new()
	prefs.set_value("picture","quality",quality)
	prefs.set_value("picture","limit",frame_limit)
	prefs.set_value("picture","size",ui_step)
	prefs.set_value("picture","fps",show_fps)
	prefs.set_value("picture","help",show_help)
	prefs.set_value("picture","sound",sky_sound)
	prefs.set_value("picture","blue_hour",blue_hour)
	prefs.set_value("desks","theme",app_theme)
	for i in 3:
		prefs.set_value("desks",str(i),desks.tiled[i])
	prefs.save(Prefs)


func _resize() -> void:
	if not is_node_ready() and not session.is_inside_tree():
		return
	if size.x<1 or size.y<1:
		return
	scale_ui = clampf(roundf(size.y/140.0)*0.1,1.0,1.23)
	if ui_step:
		scale_ui = [1.0,0.89,1.0,1.22][ui_step]
	if size.x<740:
		scale_ui = minf(scale_ui,1.0)
	bar = px(34)
	desks.set_area(Rect2(0,bar,size.x,size.y-bar),px(25),px(6))
	_graphics()
	_pace()
	queue_redraw()


func _pace(background := false) -> void:
	# Keep input fast at the display rate. Leave the diagnostic runs uncapped.
	if OS.get_environment("MERIDIAN_QA")=="1" and "--benchmark" in OS.get_cmdline_user_args():
		Engine.max_fps = 0
		return
	var display := roundi(DisplayServer.screen_get_refresh_rate(get_window().current_screen))
	if display<24:
		display = 160 if OS.get_environment("PUFFIN_WSLG")=="1" else 90
	var selected_limit: int = [display,60,90,120,160,0][frame_limit]
	Engine.max_fps = 24 if background else selected_limit


func _graphics() -> void:
	var renderer := RenderingServer.get_video_adapter_name().to_lower()
	var integrated := RenderingServer.get_video_adapter_type()==RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU or renderer.contains("intel(r) uhd") or renderer.contains("radeon(tm) graphics") or renderer.contains("llvmpipe")
	_quality = quality
	if _quality == 0:
		_quality = 3 if integrated else 1
	var low := _quality==3
	var high := _quality==1
	# Keep small windows native. At ultrawide and 4K resolutions a larger
	# share of the frame goes to full-size UI, client textures and presentation.
	var area := maxf(1.0,size.x*size.y)
	var economy := lerpf(1504000.0,1120000.0,smoothstep(1504000.0,6100000.0,area))
	var target_pixels := economy if low else (2160000.0 if _quality==2 else 8600000.0)
	var factor := clampf(sqrt(target_pixels/area),0.3,1.0)
	var screen := get_viewport()
	screen.scaling_3d_scale = factor
	screen.msaa_3d = Viewport.MSAA_4X if high else (Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X)
	screen.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	field.grass.detail(low)
	field.plants.detail(low)
	field.lights.light.directional_shadow_max_distance = 45.0 if high else (24.0 if low else 34.0)
	field.lights.light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if low else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	RenderingServer.directional_shadow_atlas_set_size(1024 if low else 2048,true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW if low else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	get_viewport().mesh_lod_threshold = 2.7 if low else 1.15
	_previous_size = size
	_coverage()


func _coverage() -> void:
	var active := size.x>0 and size.y>0 and not desks.focus_mode and not desks.covered
	cover.sync(desks.rects if active else {},size,get_viewport().scaling_3d_scale)


func _freeze(state: bool) -> void:
	field.reset_controls()
	AudioServer.set_bus_mute(0,state or not sky_sound)
	toast("Focus   ·   Landscape paused" if state else "Landscape resumed")


func _frame(_id: int) -> void:
	if desks.focus_mode or desks.covered:
		queue_redraw()


func _lost() -> void:
	_pace(true)
	saved_focus = session.active
	_release_keys()
	session.blur()
	field.reset_controls()
	drag.clear()
	grab = -1
	grab_buttons = 0
	snap_preview = Rect2()
	hover({})
	_sync()


func _regain() -> void:
	_pace()
	if not popup and saved_focus in desks.assigned and session.active<0:
		session.focus(saved_focus)
	saved_focus = -1
	queue_redraw()


func _release_keys() -> void:
	for code: int in _delivered:
		var release: InputEventKey = _delivered[code]
		release.pressed = false
		release.echo = false
		release.shift_pressed = false
		release.ctrl_pressed = false
		release.alt_pressed = false
		release.meta_pressed = false
		session.key(release)
	_delivered.clear()
	_used.clear()



func _forgotten(id: int) -> void:
	if closing and session._slot(close_target)<0:
		close_target = ""
		_close_next.call_deferred()
	if saved_focus==id:
		saved_focus = -1
	if return_to==id:
		return_to = -1
	if grab==id:
		grab = -1
		grab_buttons = 0
	if drag.get("id",-1)==id:
		drag.clear()
		snap_preview = Rect2()
	if popup=="windows":
		find_items()


func _feed(id: int) -> void:
	if id in planes and id in desks.assigned:
		planes[id].content(session.texture(id),str(session.info(id).title))
	_screens()


func _screens() -> void:
	for i in field.sites.stations.size():
		var id := int(desks.display[i])
		if id<0 or session.info(id).get("minimized",true):
			id = -1
		field.sites.stations[i].set_screen(session.texture(id))


func _sync() -> void:
	field.mix.location(desks.active_space)
	if popup and desks.blocked()>=0:
		popup = ""
		desks.overview = false
		return_to = -1
	var sleep := desks.focus_mode or desks.covered
	if get_viewport().disable_3d != sleep:
		get_viewport().disable_3d = sleep
		field.process_mode = Node.PROCESS_MODE_DISABLED if sleep else Node.PROCESS_MODE_INHERIT
		OS.low_processor_usage_mode_sleep_usec = 1750 if sleep else 6900
		OS.low_processor_usage_mode = sleep
	_coverage()
	var can_walk := not popup and session.active<0 and not sleep and not grab_buttons
	if field.enabled and not can_walk:
		field.reset_controls()
	field.enabled = can_walk
	for id: int in planes.keys():
		if id not in desks.spatial:
			planes[id].queue_free()
			planes.erase(id)
		else:
			planes[id].visible = desks.assigned.get(id,-1)==desks.active_space and not desks.focus_mode
	_screens()
	if popup=="windows":
		find_items()
	queue_redraw()


func toast(value: String) -> void:
	notice = value
	notice_until = Time.get_ticks_msec()+3000
	queue_redraw()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now>=_tick:
		_tick = now+250
		var updated := Time.get_time_string_from_system().left(5)
		if clock!=updated or show_fps:
			clock = updated
			frame_status = "%s fps   ·   %s   ·   %d%%" % [Engine.get_frames_per_second(), MODES[_quality],roundi(get_viewport().scaling_3d_scale*100.0)]
			queue_redraw()
	if notice_until and now>notice_until:
		notice = ""
		notice_until = 0
		queue_redraw()
	if welcome_until and now>welcome_until:
		welcome_until = 0
		queue_redraw()
	if tip and not hinting and now>=tip_at:
		hinting = true
		queue_redraw()
	if popup in ["apps","windows"] and now>=_caret_time:
		_caret_time = now+500
		caret = not caret
		queue_redraw()
	if desks.world and not desks.focus_mode:
		var where := field.sites.close_to(field.body.global_position)
		if near != where:
			near = where
			queue_redraw()
	elif near>=0:
		near = -1
		queue_redraw()


func _draw() -> void:
	hits.clear()
	if desks.focus_mode or desks.covered:
		draw_rect(desks.area,Color("0d1921"))
		if desks.rects.is_empty():
			var home := Rect2((size.x-px(330))*0.5,(size.y-px(60))*0.5,px(330),px(60))
			if hit("apps",home,"Open an application"):
				draw_rect(home,TINT)
			centered(home,"Open an app     ·     Ctrl + Space",16,PAPER,medium)
	windows()
	rail()
	if not popup and not drag:
		var caption := notice
		if not caption and near>=0 and session.active<0:
			caption = "E    Use "+str(Sites.SPACE_NAMES[near])
		elif not caption and welcome_until and show_help and desks.world and session.active<0:
			caption = "WASD   Walk      Right drag   Look      F8   Apps      F1   Help"
		if caption:
			var w := minf(text_width(caption,13,medium)+px(32),size.x-px(32))
			var box := Rect2(roundf((size.x-w)*0.5),size.y-px(51),w,px(32))
			draw_rect(box,Color(0.046,0.102,0.13,0.88))
			centered(box,caption,13,PAPER,medium)
	if show_fps and not popup and not desks.focus_mode:
		var info := Rect2(px(12),bar+px(12),px(225),px(26))
		draw_rect(info,Color(0.04,0.09,0.14,0.79))
		centered(info,frame_status,12,PAPER,mono)
	menus()
	if drag.get("kind","")=="tab" and drag.moved:
		var note := "Drop on a workspace"
		var landing := pick(pointer)
		if str(landing.get("id","")).begins_with("desk"):
			note = "Move to "+str(Sites.SPACE_NAMES[int(landing.value)])
		var ghost := Rect2(pointer.x-px(12),bar+px(5),px(163),px(29))
		ghost.position.x = clampf(ghost.position.x,0,size.x-ghost.size.x)
		draw_rect(ghost,TINT)
		centered(ghost,note,13,AMBER,medium)
	if not drag and not grab_buttons:
		tooltip()


func _fullscreen() -> void:
	var window := get_window()
	window.mode = Window.MODE_WINDOWED if window.mode==Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
	_resize()


func _setting(index: int, step := 1) -> void:
	var op: String = SETTINGS[index][1]
	match op:
		"quality":
			quality = posmod(quality+step,MODES.size())
			_graphics()
		"density":
			ui_step = posmod(ui_step+step,SIZES.size())
			_resize()
		"cap":
			frame_limit = posmod(frame_limit+step,LIMITS.size())
			_pace()
		"fps":
			show_fps = not show_fps
			_tick = 0
		"hints":
			show_help = not show_help
			welcome_until = Time.get_ticks_msec()+19500
		"sound":
			sky_sound = not sky_sound
			AudioServer.set_bus_mute(0,not sky_sound or desks.focus_mode)
		"light":
			blue_hour = not blue_hour
			field.set_evening(blue_hour)
		"theme":
			var choice := posmod(app_theme+step,APP_THEMES.size())
			if session.set_app_theme(APP_THEMES[choice].to_lower()):
				app_theme = choice
			else:
				toast("Could not change the application theme")
		"fullscreen":
			_fullscreen()
		"keys":
			show_menu("keys")
	selected = index if popup=="settings" else 0
	_save()
	queue_redraw()


func _arrange() -> void:
	desks.layout(not desks.tiled[desks.active_space])
	if desks.world and desks.ids(desks.active_space):
		desks.select_space(desks.active_space)
	_save()


func _choose(index: int) -> void:
	if index < 0 or index>=items.size():
		return
	if popup=="apps":
		var kind := str(items[index].kind)
		dismiss(false)
		session.launch(kind,Sites.SPACE_NAMES[desks.active_space])
	elif popup=="windows":
		var id := int(items[index].id)
		dismiss(false)
		desks.activate(id)
	elif popup=="settings":
		_setting(index)
	_sync()


func use_station(index: int) -> void:
	if desks.blocked()>=0:
		return
	desks.select_space(index)
	var id := int(desks.display[index])
	if id in desks.assigned:
		desks.activate(id)
	else:
		show_menu("apps")
	_sync()


func _visit(where: int) -> void:
	if desks.blocked()>=0:
		return
	desks.select_space(where)
	if desks.focus_mode:
		desks.power(false)
	if not desks.world:
		desks.toggle_world()
	var desk := field.sites.stations[where]
	var landing := desk.global_position + desk.global_basis.z*2.29 - desk.global_basis.x*0.21
	if where!=2:
		landing.y = field.hill.level(landing.x,landing.z)
	field.relocate(landing,desk.rotation.y)
	field.zoom = 3.1
	toast("E    Use "+str(Sites.SPACE_NAMES[where]))


func _place(id: int) -> void:
	if id<0 or desks.blocked()>=0 or id not in desks.assigned:
		return
	if id in planes:
		desks.activate(id)
		return
	var view := Display.new()
	view.app = id
	field.add_child(view)
	view.stage(field.camera,planes.size())
	view.content(session.texture(id),str(session.info(id).title))
	planes[id] = view
	desks.set_spatial(id,view)
	toast("Drag the brass strip   ·   Wheel for depth   ·   Click the tab to recall")


func _ray(at: Vector2) -> Dictionary:
	var first := {}
	for id: int in planes:
		var crossed: Dictionary = planes[id].ray(field.camera,at)
		if crossed and (first.is_empty() or crossed.dist<first.dist):
			first = crossed
	return first


func _input(event: InputEvent) -> void:
	if not is_node_ready():
		return
	if event is InputEventKey:
		_keyboard(event)
	elif event is InputEventMouse:
		_mouse(event)
	else:
		return
	get_viewport().set_input_as_handled()


func _shortcut(code: Key, shift: bool) -> bool:
	var id := session.active
	if code in ARROWS:
		desks.step(ARROWS[code],shift)
	elif code>=KEY_1 and code<=KEY_3:
		if shift and id>=0:
			desks.move_to(id,code-KEY_1)
		else:
			desks.select_space(code-KEY_1)
	else:
		match code:
			KEY_T:
				_arrange()
			KEY_G:
				desks.toggle_world()
			KEY_D:
				if id < 0:
					for current: int in planes:
						if planes[current].visible:
							id = current
				_place(id)
			KEY_J:
				_visit(desks.active_space)
			KEY_M:
				desks.hide(id)
			KEY_P:
				desks.power(not desks.focus_mode)
			KEY_F:
				desks.maximize(id)
			KEY_R:
				desks.plans[desks.active_space].rotate(id)
				desks.refresh()
			KEY_ENTER:
				_fullscreen()
			KEY_SLASH:
				show_menu("keys")
			_:
				return false
	return true


func _keyboard(event: InputEventKey) -> void:
	var code := event.keycode
	var command := event.ctrl_pressed and event.alt_pressed
	if not event.pressed:
		if _used.has(code):
			_used.erase(code)
			return
		if code in _delivered:
			_delivered.erase(code)
			session.key(event)
		else:
			field.control(event)
		return
	if event.echo and code in _used and not popup:
		return
	if code == KEY_F8 or (code==KEY_SPACE and event.ctrl_pressed and (event.alt_pressed or session.active<0)):
		if not event.echo:
			_release_keys()
			show_menu("apps")
	elif (command and code==KEY_O) or (code==KEY_TAB and not popup and session.active<0):
		if not event.echo:
			_release_keys()
			show_menu("windows")
	elif popup:
		match code:
			KEY_ESCAPE:
				dismiss()
			KEY_ENTER,KEY_KP_ENTER:
				if not event.echo:
					if popup=="keys":
						dismiss()
					else:
						_choose(selected)
			KEY_TAB:
				skip(-1 if event.shift_pressed else 1)
			KEY_UP,KEY_DOWN:
				var n := columns if popup=="windows" else 1
				skip(-n if code==KEY_UP else n)
			KEY_LEFT,KEY_RIGHT:
				var n := -1 if code==KEY_LEFT else 1
				if popup=="settings":
					_setting(selected,n)
				else:
					skip(n)
			KEY_PAGEUP,KEY_PAGEDOWN:
				skip(-per_page if code==KEY_PAGEUP else per_page)
			_:
				type_search(event)
	elif command and (code in ARROWS or code in [KEY_1,KEY_2,KEY_3,KEY_T,KEY_G,KEY_D,KEY_J,KEY_M,KEY_P,KEY_F,KEY_R,KEY_ENTER,KEY_SLASH]):
		if not event.echo:
			_release_keys()
			if desks.blocked()<0 or code==KEY_ENTER:
				_shortcut(code,event.shift_pressed)
	elif session.active>=0:
		if not event.echo:
			_delivered[code] = event.duplicate()
		session.key(event)
		return
	elif code==KEY_F1 and not event.echo:
		show_menu("keys")
	elif code==KEY_F11 and not event.echo:
		_fullscreen()
	elif code==KEY_ESCAPE and not event.echo:
		if field.orbiting:
			field.reset_controls()
		elif desks.focus_mode:
			desks.power(false)
		elif not desks.world:
			desks.toggle_world()
	elif code==KEY_E and not event.echo and near>=0:
		use_station(near)
	else:
		if not desks.focus_mode:
			field.control(event)
		return
	_used[code] = true
	_sync()


func _button(action: Dictionary, event: InputEventMouseButton) -> void:
	var op := str(action.id)
	var id := int(action.value) if action.get("value") is int else -1
	var modal := desks.blocked()
	if modal>=0 and (id!=modal or not op.begins_with("close")):
		return
	if popup=="exit" and op=="leave":
		dismiss()
		closing = true
		_close_next()
		return
	if op=="apps" or op=="windows" or op=="settings":
		_release_keys()
		show_menu(op)
		_sync()
		return
	if op.begins_with("launch") or op.begins_with("setting"):
		_choose(id)
		return
	if op.begins_with("take"):
		dismiss(false)
		desks.activate(id)
		return
	if op.begins_with("close"):
		session.close(id)
		return
	if op in ["paper","find","bar"]:
		return
	if popup:
		dismiss()
		if op=="dismiss":
			_sync()
			return
	if op.begins_with("tab") or op.begins_with("desk"):
		_release_keys()
	if op.begins_with("tab"):
		# Commit on release so a tab can cross workspaces without un-tiling
		# the remaining apps or minimizing the active one on mouse-down.
		drag = {"kind":"tab","id":id,"start":pointer,"moved":false}
	elif op.begins_with("desk"):
		if event.double_click:
			_visit(id)
		else:
			desks.select_space(id)
	elif op=="tile" or op=="float":
		_arrange()
	elif op=="focus":
		desks.power(not desks.focus_mode)
	elif op=="world":
		desks.toggle_world()
	elif op.begins_with("seam"):
		drag = {"kind":"seam","handle":action.value}
	elif id in desks.rects:
		if op.begins_with("max"):
			desks.maximize(id)
		elif op.begins_with("min"):
			desks.hide(id)
		elif op.begins_with("space"):
			_place(id)
		elif (op.begins_with("edge") or op.begins_with("title")) and desks.blocked()<0:
			if not desks.activate(id):
				return
			if event.double_click and op.begins_with("title"):
				desks.maximize(id)
			else:
				drag = {"kind":op.trim_suffix(str(id)),"id":id,"start":pointer,"box":desks.rects[id],"moved":false}
	_sync()


func _snap(at: Vector2) -> Rect2:
	var a := desks.area.grow(-desks.gap)
	var half_w := floorf((a.size.x-desks.gap)*0.5)
	var half_h := floorf((a.size.y-desks.gap)*0.5)
	var x := -1 if at.x<px(21) else (1 if at.x>size.x-px(21) else 0)
	var y := -1 if at.y<bar+px(20) else (1 if at.y>size.y-px(21) else 0)
	if x != 0:
		if x>0:
			a.position.x = a.end.x-half_w
		a.size.x = half_w
		if y!=0:
			if y>0:
				a.position.y = a.end.y-half_h
			a.size.y = half_h
	elif y==-1:
		a = desks.area
	else:
		return Rect2()
	return a


func _drag(event: InputEventMouse) -> void:
	var release: bool = event is InputEventMouseButton and not event.pressed and event.button_index==MOUSE_BUTTON_LEFT
	var wheel: bool = event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]
	var id := int(drag.get("id",-1))
	var kind := str(drag.kind)
	if kind=="tab":
		drag.moved = drag.moved or pointer.distance_to(drag.start)>px(5.0)
		var destination := pick(pointer)
		if drag.moved:
			hover(destination)
			queue_redraw()
		if release:
			var label_id := str(destination.get("id",""))
			if drag.moved and label_id.begins_with("desk"):
				desks.move_to(id,int(destination.value))
			elif label_id=="tab%d"%id and id in desks.assigned:
				if session.active==id and id not in planes:
					desks.hide(id)
				else:
					desks.activate(id)
			drag.clear()
			_sync()
		return
	if kind=="display" and id in planes:
		var plane: Display = planes[id]
		if wheel:
			var delta := -0.23 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 0.23
			if event.ctrl_pressed:
				var turn := delta*0.53
				plane.rotate_y(turn)
				drag.offset = (drag.offset as Vector3).rotated(Vector3.UP,turn)
			elif event.shift_pressed:
				var previous := plane.scale.x
				plane.scale = Vector3.ONE*clampf(previous-delta*0.38,0.3,3.8)
				drag.offset *= plane.scale.x/previous
			else:
				plane.depth = clampf(plane.depth+delta,1.0,20.0)
		plane.drag(field.camera,pointer,drag.offset)
		if wheel or release:
			plane.fit(field.camera)
			desks.refresh(release)
	elif kind=="seam":
		desks.plans[desks.active_space].shift(drag.handle,pointer)
		desks.refresh(release)
	elif id in desks.rects and (drag.moved or pointer.distance_to(drag.start)>px(4)):
		var offset: Vector2 = pointer-drag.start
		var r: Rect2 = drag.box
		if kind=="title":
			if not drag.moved:
				if desks.enlarged[desks.active_space]==id:
					desks.enlarged[desks.active_space] = -1
					r = desks.default_frame(id)
					r.position = pointer-Vector2(r.size.x*0.5,desks.title*0.5)
					drag.box = r
					drag.start = pointer
					offset = Vector2.ZERO
				if desks.tiled[desks.active_space]:
					desks.layout(false,true)
					_save()
			r.position += offset
			snap_preview = _snap(pointer)
		else:
			if kind.contains("R"):
				r.size.x += offset.x
			if kind.contains("L"):
				var left := minf(r.end.x-px(260),r.position.x+offset.x)
				r.size.x = r.end.x-left
				r.position.x = left
			if kind.contains("B"):
				r.size.y += offset.y
			if kind.contains("T"):
				var top := minf(r.end.y-px(166),r.position.y+offset.y)
				r.size.y = r.end.y-top
				r.position.y = top
		drag.moved = true
		desks.free[id] = desks.bound(r)
		desks.refresh()
	if release:
		var over := pick(pointer)
		if kind=="title" and drag.moved and str(over.get("id","")).begins_with("desk"):
			desks.move_to(id,int(over.value))
		elif kind=="title" and snap_preview.has_area() and id in desks.assigned:
			if snap_preview==desks.area:
				desks.maximize(id)
			else:
				desks.free[id] = snap_preview
		snap_preview = Rect2()
		drag.clear()
		desks.refresh(true)
		hover(pick(pointer))


func _client(id: int, event: InputEventMouse, uv: Vector2) -> void:
	if id not in desks.assigned or (desks.blocked()>=0 and id!=desks.blocked()):
		grab = -1
		grab_buttons = 0
		return
	var info := session.info(id)
	var pixels := Vector2i(info.size)
	var target := Vector2i(uv*Vector2(pixels)).clamp(Vector2i.ZERO,pixels-Vector2i.ONE)
	if event is InputEventMouseButton:
		if event.pressed and id!=session.active:
			_release_keys()
			if not desks.activate(id,false):
				return
		if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_RIGHT]:
			var bit: int = 1<<(event.button_index-1)
			if event.pressed:
				grab = id
				grab_buttons |= bit
			else:
				grab_buttons &= ~bit
				if not grab_buttons:
					grab = -1
	session.pointer(id,event,target)


func _mouse(event: InputEventMouse) -> void:
	pointer = event.position
	if field.orbiting:
		field.control(event)
		return
	if drag:
		_drag(event)
		return
	var down: bool = event is InputEventMouseButton and event.pressed
	var wheel: bool = down and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]
	var primary: bool = down and event.button_index==MOUSE_BUTTON_LEFT
	if grab>=0:
		if grab in desks.rects:
			var content := content_box(grab)
			_client(grab,event,(pointer-content.position)/content.size)
		elif grab in planes:
			var cast: Dictionary = planes[grab].ray(field.camera,pointer,true)
			_client(grab,event,cast.get("uv",Vector2.ZERO))
		else:
			grab = -1
			grab_buttons = 0
		return
	var target := pick(pointer)
	if target:
		hover(target)
		var op := str(target.id)
		if op.begins_with("content"):
			var id := int(target.value)
			if id in desks.rects:
				var pane := content_box(id)
				_client(id,event,(pointer-pane.position)/pane.size)
			return
		session.leave()
		if wheel and popup:
			var amount := 1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1
			if popup=="apps":
				scroll = clampi(scroll+amount*2,0,maxi(0,items.size()-per_page))
				selected = clampi(selected,scroll,scroll+per_page-1)
				queue_redraw()
			else:
				skip(amount)
		elif primary:
			_button(target,event)
		elif down and event.button_index==MOUSE_BUTTON_MIDDLE and op.begins_with("tab") and desks.blocked()<0:
			session.close(int(target.value))
		return
	var ray := _ray(pointer) if not desks.focus_mode and not desks.covered else {}
	if ray:
		var id := int(ray.id)
		if ray.handle:
			session.leave()
			hover({"id":"grabbar%d"%id,"text":"Drag to move   ·   Wheel for depth   ·   Shift + wheel to scale   ·   Ctrl + wheel to turn   ·   Double-click to recall","cursor":DisplayServer.CURSOR_MOVE})
			var plane: Display = planes[id]
			if primary and event.double_click:
				desks.activate(id)
			elif primary or wheel:
				plane.depth = maxf(0.8,-field.camera.to_local(ray.point).z)
				drag = {"id":id,"kind":"display","offset":plane.global_position-ray.point}
				if wheel:
					_drag(event)
					drag.clear()
			return
		hover({"id":"glass%d"%id,"cursor":-1})
		_client(id,event,ray.uv)
		return
	session.leave()
	hover({})
	if desks.focus_mode or desks.covered or desks.blocked()>=0:
		return
	if primary:
		var index := field.sites.hit(field.camera,pointer)
		if index>=0:
			use_station(index)
			return
	if down and not wheel:
		_release_keys()
		session.blur()
		_sync()
	field.control(event)


# Never tear down the nested desktop on a title bar close with clients open.
# Ask each xdg_toplevel to close and stop if the app needs a user decision.
var closing := false
var close_target := ""


func request_exit() -> void:
	if session.windows.is_empty() and not session.has_waiting_clients():
		field.mix.finish()
		return
	if desks.blocked()>=0:
		toast("Finish the open dialog before closing Meridian.")
		return
	closing = false
	close_target = ""
	if popup!="exit":
		show_menu("exit")
		_sync()


func _close_next() -> void:
	if not closing:
		return
	if desks.blocked()>=0 or session.has_waiting_clients():
		closing = false
		close_target = ""
		return
	if desks.stack.is_empty():
		field.mix.finish()
		return
	var id := int(desks.stack.back())
	if not desks.activate(id):
		closing = false
		return
	close_target = session.info(id).token
	if not session.close(id):
		closing = false
		return
	var expected := close_target
	await get_tree().create_timer(3.0).timeout
	if closing and not close_target.is_empty() and close_target == expected:
		closing = false
		close_target = ""
		toast("Close the remaining window when you’re ready.")


func _stop_close(_id: int) -> void:
	closing = false
	close_target = ""
