extends "res://qa/check.gd"
## Exercise profile isolation and capacity without opening user documents.

func _at_browser(desk: int) -> int:
	var name_of_desk: String = ui.field.sites.SPACE_NAMES[desk]
	tap(KEY_1+desk,true,true)
	var id := host.launch("chrome",name_of_desk)
	if not check(id>=0,"browser launched in "+name_of_desk):
		return -1
	if not await until(func():return title(id).contains("West ridge") and ready_pixels(id),"browser ready in "+name_of_desk,14.0):
		return -1
	click(ui.content_box(id).get_center())
	await until(func():return title(id).contains("Click"),"focus field in "+name_of_desk)
	return id


func _joined(ids: Array[int]) -> bool:
	for id in ids:
		if not host.texture(id):
			return false
	return true


func _separate() -> bool:
	var seen: Array[Rect2] = []
	for box: Rect2 in ui.desks.rects.values():
		if not ui.desks.area.encloses(box) or box.size.x<158 or box.size.y<109:
			return false
		for other in seen:
			if other.intersects(box):
				return false
		seen.append(box)
	return true


func start(surface: Shell) -> void:
	ui = surface
	host = ui.session
	output = OS.get_environment("PUFFIN_WORKSPACE_QA")
	if not output.ends_with("/qa") or not FileAccess.file_exists(output.path_join("page.html")):
		get_tree().quit(2)
		return
	if not await until(func():return host.available,"nested compositor"):
		finish()
		return
	var studio := await _at_browser(0)
	if studio<0:
		finish()
		return
	var key := "meridian"+str(Time.get_unix_time_from_system()).get_slice(".",0)
	type(key)
	await until(func():return title(studio).contains(key),"type marker into Studio browser")
	tap(KEY_F2)
	await until(func():return title(studio).contains("Stored "+key),"write Studio browser storage")
	var archive := await _at_browser(1)
	if archive<0:
		finish()
		return
	tap(KEY_F4)
	await until(func():return title(archive).contains("Read "),"read Archive browser storage")
	check(not title(archive).contains(key),"independent Chrome storage across desks")
	check(host.info(studio).token!=host.info(archive).token,"independent toplevel handles")
	ui.desks.move_to(studio,1)
	await until(func():return ready_pixels(studio) and ready_pixels(archive),"different browser sessions tile together")
	tap(KEY_F4)
	await until(func():return title(studio).contains("Read "+key),"moved window retains its original profile")
	tap(KEY_M,true,true)
	check(host.info(studio).minimized and ui.desks.rects.has(archive),"minimize one of the two sessions")
	# Fill the other seven ordinary slots and leave one toplevel for a dialog.
	tap(KEY_3,true,true)
	var editors: Array[int] = []
	for i in 7:
		var id := host.launch("editor","Lookout")
		if not check(id>=0 and not editors.has(id),"independent editor %d"%(i+1)):
			break
		editors.append(id)
		await pause(0.10)
	await until(func():return _joined(editors),"every tile has its own client texture",10)
	check(ui.desks.rects.size()==7 and _separate(),"seven non-overlapping editor tiles")
	check(host.windows.size()==9 and host.launch("editor","Lookout")<0,"reserve one slot for native dialogs")
	tap(KEY_O,true,true)
	await pause()
	check(ui.items.size()==9,"all running and minimized clients in overview")
	type("archive")
	check(ui.items.size()==2,"both browser sessions under the visible workspace")
	tap(KEY_ESCAPE)
	if editors:
		var last := editors.back() as int
		ui.desks.activate(last)
		type("check")
		await until(func():return title(last).begins_with("*"),"dirty editor at capacity")
		host.close(last)
		if await until(func():return ui.desks.blocked()>=0,"native dialog opens at capacity"):
			check(host.windows.size()==10 and host.info(ui.desks.blocked()).parent==last,"dialog belongs to editor")
			tap(KEY_ESCAPE)
			await until(func():return ui.desks.blocked()<0 and host.windows.has(last),"document still present after cancel")
	# Close both real browsers cleanly. The test document is ephemeral.
	for browser in [studio,archive]:
		ui.desks.activate(browser)
		host.close(browser)
		await until(func():return not host.windows.has(browser),"browser shut down cleanly")
	await pause(0.4)
	finish()
