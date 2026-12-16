extends Node
## Run on a private Wayland socket with run.sh --qa -- --exercise.
## Only the disposable editor and offline browser fixture receive input.
const Shell := preload("res://shell/shell.gd")
const Host := preload("res://host/session.gd")
var ui: Shell
var host: Host
var failures := 0
var checks := 0
var output := ""
var frames := {}


func check(ok: bool, task: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ",task)
	return ok


func until(test: Callable, task: String, timeout := 6.0) -> bool:
	var end := Time.get_ticks_msec()+int(timeout*1000)
	while not test.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	return check(test.call(),task)


func pause(seconds := 0.11) -> void:
	await get_tree().create_timer(seconds).timeout
	await RenderingServer.frame_post_draw


func shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var path := output.path_join(label+".png")
	var error := get_viewport().get_texture().get_image().save_png(path)
	check(error==OK,"capture "+label)


func press(code: Key, down: bool, ctrl := false, alt := false, shift := false, symbol := 0) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	event.ctrl_pressed = ctrl
	event.alt_pressed = alt
	event.shift_pressed = shift
	event.unicode = symbol
	get_viewport().push_input(event,true)


func tap(code: Key, ctrl := false, alt := false, shift := false, symbol := 0) -> void:
	if ctrl: press(KEY_CTRL,true,true)
	if alt: press(KEY_ALT,true,ctrl,true)
	if shift: press(KEY_SHIFT,true,ctrl,alt,true)
	press(code,true,ctrl,alt,shift,symbol)
	press(code,false,ctrl,alt,shift)
	if shift: press(KEY_SHIFT,false,ctrl,alt)
	if alt: press(KEY_ALT,false,ctrl)
	if ctrl: press(KEY_CTRL,false)


func type(text: String) -> void:
	for letter in text:
		tap(letter.to_upper().unicode_at(0),false,false,false,letter.unicode_at(0))


func move(at: Vector2, holding := false) -> void:
	var mouse := InputEventMouseMotion.new()
	mouse.position = at
	mouse.global_position = at
	mouse.relative = at-ui.pointer
	mouse.button_mask = MOUSE_BUTTON_MASK_LEFT if holding else 0
	get_viewport().push_input(mouse,true)


func button(at: Vector2, down: bool) -> void:
	var mouse := InputEventMouseButton.new()
	mouse.position = at
	mouse.global_position = at
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	mouse.pressed = down
	get_viewport().push_input(mouse,true)


func click(at: Vector2) -> void:
	move(at)
	button(at,true)
	button(at,false)


func wheel(at: Vector2, ctrl := false, shift := false, up := true) -> void:
	move(at)
	for down: bool in [true,false]:
		var mouse := InputEventMouseButton.new()
		mouse.position = at
		mouse.global_position = at
		mouse.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		mouse.pressed = down
		mouse.ctrl_pressed = ctrl
		mouse.shift_pressed = shift
		get_viewport().push_input(mouse,true)


func target(id: String) -> Vector2:
	for elem in ui.hits:
		if elem.id == id:
			return elem.box.get_center()
	return Vector2(-1024,-1024)


func gesture(start_at: Vector2, end_at: Vector2) -> void:
	move(start_at)
	button(start_at,true)
	for i in 9:
		move(start_at.lerp(end_at,(i+1.0)/9.0),true)
	button(end_at,false)


func title(id: int) -> String:
	return host.info(id).get("title","")


func ready_pixels(id: int) -> bool:
	return host.texture(id)!=null and id in ui.desks.rects and host.info(id).size==Vector2i(ui.content_box(id).size)


func launch(term: String, kind: String) -> int:
	tap(KEY_SPACE,true,host.active>=0)
	await pause()
	if not check(ui.popup=="apps","keyboard opens app search"):
		return -1
	type(term)
	await pause()
	if not check(not ui.items.is_empty() and ui.items[0].kind==kind,"search "+term):
		return -1
	tap(KEY_ENTER)
	var id := host.active
	if not check(id>=0 and host.info(id).get("kind")==kind,"native launch "+kind):
		return -1
	if not await until(func():return host.texture(id)!=null,kind+" has a texture",12.0):
		return -1
	return id


# A saturated test color lets us check what the GPU really covered after a
# non-centered resize. This only runs inside the private test desktop.
func _cover_check() -> void:
	var tiles := ui.cover.tiles
	var count := 0
	for tile in tiles:
		if tile.visible:
			count += 1
			tile.material_override.set_shader_parameter("fill",Vector3(1,0,1))
	if not check(count==ui.desks.rects.size() and count==2,"one depth rectangle per opaque window"):
		return
	ui.hide()
	await RenderingServer.frame_post_draw
	var raw := get_viewport().get_texture().get_image()
	ui.show()
	await RenderingServer.frame_post_draw
	var painted := get_viewport().get_texture().get_image()
	for tile in tiles:
		tile.material_override.set_shader_parameter("fill",null)
	var masked := 0
	var escaped := 0
	var leaked := 0
	var missing := 0
	var padding := ceilf(8.0/get_viewport().scaling_3d_scale)
	var rects := ui.desks.rects.values()
	var cores: Array[Rect2] = []
	for rect: Rect2 in rects:
		cores.append(rect.grow(-padding))
	for y in range(1,raw.get_height(),5):
		for x in range(1,raw.get_width(),5):
			var color := raw.get_pixel(x,y)
			var visible_color := painted.get_pixel(x,y)
			var point := Vector2(x,y)
			if color.r>0.98 and color.g<0.04 and color.b>0.98:
				masked += 1
				if not rects[0].has_point(point) and not rects[1].has_point(point):
					escaped += 1
			elif cores[0].has_point(point) or cores[1].has_point(point):
				missing += 1
			if visible_color.r>0.98 and visible_color.g<0.04 and visible_color.b>0.98:
				leaked += 1
	print("Coverage samples ",masked," missing ",missing," escaped ",escaped," exposed ",leaked)
	check(masked>0 and missing==0 and escaped==0,"depth rejection follows offset clients after a resize")
	check(leaked==0,"depth rectangles stay completely behind the native UI")


func start(surface: Shell) -> void:
	ui = surface
	host = ui.session
	output = OS.get_environment("PUFFIN_WORKSPACE_QA")
	if not output.ends_with("/qa") or not FileAccess.file_exists(output.path_join("page.html")):
		get_tree().quit(2)
		return
	host.issue.connect(func(msg: String):print("Host issue ",msg))
	host.frame.connect(func(id: int):frames[id]=frames.get(id,0)+1)
	var wm := ui.desks
	if not check(host.available,"private desktop") or not await until(func():return host.apps.size()>=6,"app catalog"):
		finish()
		return
	await pause(0.35)
	await shot("home")
	var point := ui.field.camera.unproject_position(ui.field.sites.stations[0].display.global_position)
	click(point)
	await pause()
	check(ui.popup=="apps","3D station launches application search")
	await shot("applications")
	tap(KEY_ESCAPE)
	tap(KEY_F1)
	await pause()
	check(ui.popup=="keys","keyboard reference")
	await shot("keys")
	tap(KEY_ESCAPE)
	await pause()
	click(target("settings"))
	await pause()
	check(ui.popup=="settings","display configuration")
	click(target("setting3"))
	check(Engine.max_fps==60,"frame limiter")
	ui._setting(3,-1)
	check(ui.frame_limit==0 and Engine.max_fps>0,"display rate restored")
	await shot("settings")
	ui._setting(0,-1)
	await pause()
	var plants := ui.field.plants
	check(ui._quality == 3 and plants.hull and plants.hull.visible and plants.batches.all(func(group: MultiMeshInstance3D):return group.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF), "Economy keeps plant geometry and simplifies only its shadows")
	ui._setting(0,2)
	await pause()
	check(ui._quality == 1 and not plants.hull.visible and plants.batches.all(func(group: MultiMeshInstance3D):return group.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON), "High restores individual plant shadows")
	ui._setting(0,-1)
	click(target("setting7"))
	await pause()
	check(ui.blue_hour and ui.field.lights.evening and ui.field.lamps.visible,"blue hour lights and sky")
	click(target("setting8"))
	check(ui.app_theme==1,"app appearance independent from landscape")
	click(target("setting8"))
	check(ui.app_theme==2 and ui.field.lights.evening,"system app preference")
	click(target("setting8"))
	check(ui.app_theme==0,"return clients to dark")
	tap(KEY_ESCAPE)
	await pause(0.35)
	await shot("evening")
	click(target("settings"))
	await pause()
	click(target("setting7"))
	check(not ui.blue_hour and not ui.field.lights.evening and not ui.field.lamps.visible,"daylight restored")
	tap(KEY_ESCAPE)
	var editor := await launch("mousepad","editor")
	if editor<0:
		finish()
		return
	await until(func():return ready_pixels(editor),"1:1 editor client")
	tap(KEY_SPACE,true)
	check(not ui.popup and host.active==editor,"Ctrl+Space stays with a focused application")
	tap(KEY_A,true)
	type("windward")
	await until(func():return title(editor).begins_with("*"),"typing changes real editor")
	tap(KEY_A,true)
	tap(KEY_C,true)
	await pause(0.16)
	var browser := await launch("chrome","chrome")
	if browser<0:
		finish()
		return
	await until(func():return title(browser).contains("West ridge"),"offline Chrome fixture",12.0)
	await until(func():return ready_pixels(browser) and ready_pixels(editor),"two native-resolution clients")
	if not (editor in wm.rects and browser in wm.rects):
		finish()
		return
	check(wm.covered and get_viewport().disable_3d,"full tiles automatically skip landscape rendering")
	await until(func():return title(browser).contains("West ridge · dark"),"Chrome reports a dark media query")
	click(target("settings"))
	await pause()
	click(target("setting8"))
	await until(func():return title(browser).contains("West ridge · light"),"live Chrome observes light appearance")
	ui._setting(8,-1)
	await until(func():return title(browser).contains("West ridge · dark"),"Chrome returns to dark without restarting")
	tap(KEY_ESCAPE)
	await pause()
	click(ui.content_box(browser).get_center())
	await until(func():return title(browser).contains("Click"),"browser hit mapping")
	tap(KEY_V,true)
	await until(func():return title(browser).contains("windward"),"editor to Chrome clipboard")
	tap(KEY_KP_5)
	await until(func():return title(browser).contains("windward5"),"numeric keypad")
	tap(KEY_LEFT,true,true)
	check(host.active==editor,"focus left")
	tap(KEY_END)
	host.type_text("\n\nField notes | western pass\n\n01   Plot the old viaduct.\n02   Check bearings at the observatory.\n03   Collect lake level readings.\n")
	await pause()
	await shot("tiled")
	var handle := target("seam0")
	var old := ui.content_box(editor).size.x
	gesture(handle,handle-Vector2(93,0))
	await until(func():return ready_pixels(browser) and ready_pixels(editor),"split resize handed to both apps")
	check(absf(ui.content_box(editor).size.x-old+93)<2.0,"split drag changes ratio")
	tap(KEY_RIGHT,true,true,true)
	check(host.active==editor and ui.content_box(editor).position.x>ui.content_box(browser).position.x,"swap windows")
	tap(KEY_LEFT,true,true)
	check(host.active==browser,"focus after swap")
	tap(KEY_N,true)
	if await until(func():return host.windows.size()==3 and host.active!=browser,"browser creates another surface",9.0):
		var child := host.active
		check(host.info(child).opener == browser and wm.rects.size()==3,"independent same-process window")
		await until(func():return host.texture(child)!=null,"third surface has its own texture")
		host.close(child)
		await until(func():return not host.windows.has(child),"close detached browser window")
	wm.activate(browser)
	tap(KEY_O,true)
	if await until(func():return host.texture(Host.PICKER)!=null,"native chooser surface",8.0):
		check(host.active==Host.PICKER and wm.blocked()==Host.PICKER,"chooser has exclusive focus")
		await pause()
		check(wm.area.encloses(wm.rects[Host.PICKER]),"chooser close button stays onscreen")
		click(ui.content_box(editor).position+Vector2(16,16))
		check(host.active==Host.PICKER,"scrim blocks pointer input to the underlying client")
		await shot("chooser")
		host.close(Host.PICKER)
		await until(func():return host.active==browser,"return to browser after chooser")
	tap(KEY_M,true,true)
	await pause()
	check(host.info(browser).minimized and browser not in wm.rects and target("tab%d"%browser).x>0,"minimized app remains on rail")
	click(target("tab%d"%browser))
	await until(func():return host.active==browser and ready_pixels(browser),"restore from rail")
	tap(KEY_F,true,true)
	await until(func():return ready_pixels(browser) and wm.rects.size()==1,"fill workspace at native size")
	tap(KEY_F,true,true)
	tap(KEY_T,true,true)
	await pause()
	check(not wm.tiled[0] and wm.rects.size()==2,"floating layout")
	check(not wm.covered and not get_viewport().disable_3d,"floating restores the world")
	var before: Rect2 = wm.rects[browser]
	var bar := target("title%d"%browser)
	gesture(bar,bar+Vector2(75,69))
	await pause()
	check(wm.rects[browser].position!=before.position,"move floating window")
	var corner := target("edgeRB%d"%browser)
	var width := ui.content_box(browser).size.x
	gesture(corner,corner-Vector2(81,52))
	await pause()
	check(ui.content_box(browser).size.x < width-75.0,"resize floating window")
	await until(func():return ready_pixels(browser),"new size reaches Chrome")
	await shot("float")
	await _cover_check()
	tap(KEY_2,true,true,true)
	await pause()
	check(wm.active_space==1 and wm.rects.has(browser) and not wm.rects.has(editor),"move to Archive")
	tap(KEY_1,true,true)
	check(wm.active_space==0 and wm.rects.has(editor) and not wm.rects.has(browser),"Studio retained its window")
	tap(KEY_O,true,true)
	await pause()
	await shot("overview")
	check(ui.items.size()==2 and ui.popup=="windows","overview across workspaces")
	type("archive")
	check(ui.items.size()==1,"find by workspace")
	tap(KEY_ENTER)
	await pause()
	check(wm.active_space==1 and host.active==browser,"restore from another desk")
	gesture(target("tab%d"%browser),target("desk2"))
	await pause()
	check(wm.active_space==2 and host.active==browser and not host.info(browser).minimized,"drag active tab to Lookout")
	gesture(target("tab%d"%browser),target("desk1"))
	await pause()
	check(wm.active_space==1 and host.active==browser and host.info(browser).workspace=="Studio","return tab without switching app profiles")
	tap(KEY_D,true,true)
	await pause(0.27)
	if check(wm.world and browser in ui.planes,"put live app into the 3D scene"):
		check(ui.cover.tiles.all(func(tile: Node3D):return not tile.visible),"3D placement turns off flat window rejection")
		var view: Node3D = ui.planes[browser]
		var camera := ui.field.camera
		var prior := view.position
		var strip := func():return camera.unproject_position(view.grip.global_position)
		gesture(strip.call(),strip.call()+Vector2(ui.size.x*0.013,ui.size.y*0.052))
		await pause()
		check(view.position.distance_to(prior)>0.10,"drag 3D window by its top edge")
		var pose := view.basis
		for step in 3:
			wheel(strip.call(),true)
		check(pose.z.dot(view.basis.z)<0.965,"turn live window in world space")
		wheel(strip.call(),false,true,false)
		check(view.scale.x<0.95,"resize 3D display")
		var before_depth := -camera.to_local(view.position).z
		wheel(strip.call(),false,false,false)
		check(-camera.to_local(view.position).z>before_depth+0.19,"change distance to 3D display")
		await pause(0.41)
		await shot("spatial")
		click(camera.unproject_position(view.global_position))
		check(host.active==browser,"focus the rotated display")
		tap(KEY_HOME)
		tap(KEY_END)
		type("v")
		await until(func():return title(browser).contains("windward5v"),"native response from turned window")
		tap(KEY_BACKSPACE)
		await until(func():return title(browser).contains("windward5") and not title(browser).contains("windward5v"),"edit in the rotated display")
		click(Vector2(ui.size.x*0.05,ui.size.y*0.84))
		await pause()
		check(host.active<0,"click outside returns to the landscape")
		tap(KEY_D,true,true)
		check(browser not in ui.planes and wm.rects.has(browser),"3D shortcut recalls while the world has focus")
		tap(KEY_D,true,true)
		await pause()
		view = ui.planes[browser]
		click(ui.field.camera.unproject_position(view.global_position))
		check(host.active==browser,"3D ray focuses browser")
		tap(KEY_END)
		type("k")
		await until(func():return title(browser).contains("windward5k"),"type through the 3D browser")
		click(target("tab%d"%browser))
		await pause()
		check(browser not in ui.planes and wm.rects.has(browser),"recall removes scene surface")
	wm.activate(browser)
	tap(KEY_P,true,true)
	await pause()
	check(wm.focus_mode and get_viewport().disable_3d and ui.field.process_mode==Node.PROCESS_MODE_DISABLED,"focus halts landscape")
	type("x")
	await until(func():return title(browser).contains("windward5kx"),"native typing while world is paused")
	await shot("focus")
	tap(KEY_P,true,true)
	await pause()
	check(not wm.focus_mode and not get_viewport().disable_3d,"landscape resumes")
	host.close(browser)
	await until(func():return not host.windows.has(browser),"close browser independently")
	wm.activate(editor)
	ui.request_exit()
	await pause()
	check(ui.popup=="exit" and host.windows.has(editor),"unsaved editor survives outer close request")
	await shot("quit")
	click(target("leave"))
	if await until(func():return wm.blocked()>=0,"unsaved document confirmation"):
		var dialog := wm.blocked()
		check(not ui.closing,"save prompt stops automatic shutdown")
		check(host.info(dialog).parent==editor and host.active==dialog,"modal parent and focus")
		tap(KEY_ESCAPE)
		await until(func():return not host.windows.has(dialog) and host.windows.has(editor),"cancel preserves the actual document")
	finish()


func finish() -> void:
	print("Client frames ", frames)
	host.shutdown()
	print("Meridian checks: %s/%s"%[checks-failures,checks])
	ui.field.mix.finish(1 if failures else 0)
