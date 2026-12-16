extends "res://shell/rail.gd"
## Menus exist only while invoked, so the world and client pixels share
## all screen space below the one permanent rail.
const SETTINGS := [
	["Graphics","quality"],["Interface size","density"],["Landscape sound","sound"],
	["Frame limit","cap"],["FPS counter","fps"],["Travel hints","hints"],["Full screen","fullscreen"],
	["Landscape light","light"],["App theme","theme"],["Keyboard shortcuts","keys"]
]
const SHORTCUTS := [
	["Apps","F8   /   Ctrl + Alt + Space"],["Window overview","Ctrl + Alt + O"],
	["Switch workspace","Ctrl + Alt + 1 – 3"],["Move to workspace","Ctrl + Alt + Shift + 1 – 3"],
	["Focus neighbor","Ctrl + Alt + Arrows"],["Swap or move","Ctrl + Alt + Shift + Arrows"],
	["Tile or float","Ctrl + Alt + T"],["Rotate split","Ctrl + Alt + R"],
	["Fill or restore","Ctrl + Alt + F"],["Minimize","Ctrl + Alt + M"],
	["Pause landscape","Ctrl + Alt + P"],["Show landscape","Ctrl + Alt + G"],
	["Place in 3D or recall","Ctrl + Alt + D"],["Full screen","Ctrl + Alt + Enter"],
	["Walk / run / jump","WASD   /   Shift   /   Space"],
	["Camera / zoom","Right drag   /   Wheel"],["Use desk / return home","E   /   Home"],
	["Visit selected desk","Ctrl + Alt + J"],
	["Move / depth / size in 3D","Drag top edge   /   Wheel   /   Shift + Wheel"],
	["Rotate a display","Ctrl + Wheel on the top edge"],
	["Recall a display","Click its tab in the bar"]
]
const MODES := ["Auto","High","Balanced","Economy"]
const SIZES := ["Auto","Compact","Regular","Large"]
const LIMITS := ["Display","60 fps","90 fps","120 fps","160 fps","Unlimited"]
const APP_THEMES := ["Dark","Light","System"]
var app_theme := 0
var blue_hour := false
var frame_limit := 0

var phrase := ""
var selected := 0
var scroll := 0
var items: Array = []
var per_page := 1
var columns := 1
var return_to := -1
var mark := ""
var caret := true
var _caret_time := 0
var hint_scroll := 0


func find_items() -> void:
	items.clear()
	if popup=="apps":
		var text := phrase.strip_edges().to_lower()
		var ranked: Array = []
		for app: Dictionary in session.apps:
			var title := str(app.name).to_lower()
			var description := (title+" "+str(app.kind)+" "+str(app.comment)+" "+str(app.keywords)).to_lower()
			if text and not description.contains(text):
				continue
			if text and (title.begins_with(text) or str(app.kind).begins_with(text)):
				ranked.append(app)
			else:
				items.append(app)
		if not ranked.is_empty():
			items = ranked+items
	elif popup=="windows":
		for i in Sites.SPACE_NAMES.size():
			for id in desks.ids(i):
				var info := session.info(id)
				var text := (str(info.title)+" "+str(info.name)+" "+str(Sites.SPACE_NAMES[i])).to_lower()
				if phrase.is_empty() or text.contains(phrase.strip_edges().to_lower()):
					items.append(info)
	elif popup=="settings":
		items = SETTINGS.duplicate()
	selected = clampi(selected,0,maxi(0,items.size()-1))
	scroll = clampi(scroll,0,maxi(0,items.size()-per_page))
	queue_redraw()


func show_menu(tag: String) -> void:
	if desks.blocked() >= 0 and tag in ["apps","windows"]:
		return
	if popup == tag:
		dismiss()
		return
	if popup.is_empty():
		return_to = session.active
		session.blur()
	if tag=="apps":
		session.refresh_apps()
	popup = tag
	phrase = ""
	selected = 0
	scroll = 0
	hint_scroll = 0
	hinting = false
	desks.overview = tag=="windows"
	desks.refresh()
	find_items()
	if tag=="windows":
		for k in items.size():
			if items[k].id == return_to:
				selected = k
		if items.size()>1 and selected>=0:
			selected = (selected+1)%items.size()
	hover({})


func dismiss(restore := true) -> void:
	if not popup:
		return
	popup = ""
	phrase = ""
	tip = ""
	hinting = false
	desks.overview = false
	desks.refresh()
	if restore and return_to in desks.assigned:
		session.focus(return_to)
	return_to = -1
	queue_redraw()


func skip(increment: int) -> void:
	if popup=="keys":
		hint_scroll = clampi(hint_scroll+increment,0,maxi(0,SHORTCUTS.size()-per_page))
	elif items:
		selected = posmod(selected+increment,items.size())
		if selected<scroll:
			scroll = selected
		if selected>=scroll+per_page:
			scroll = selected-per_page+1
	queue_redraw()


func type_search(event: InputEventKey) -> void:
	if popup not in ["windows","apps"]:
		return
	if event.keycode == KEY_BACKSPACE:
		phrase = "" if event.ctrl_pressed else phrase.left(maxi(0,phrase.length()-1))
	elif event.keycode == KEY_V and event.ctrl_pressed:
		phrase = (phrase + DisplayServer.clipboard_get().strip_escapes()).left(72)
	elif event.unicode >= 32 and not event.ctrl_pressed and not event.alt_pressed:
		phrase = (phrase + String.chr(event.unicode)).left(72)
	else:
		return
	selected = 0
	scroll = 0
	caret = true
	_caret_time = Time.get_ticks_msec()+470
	find_items()


func _search(frame: Rect2, empty: String) -> void:
	hit("find",frame,"",DisplayServer.CURSOR_IBEAM)
	glyph("find",Vector2(frame.position.x+px(21),frame.get_center().y),AQUA,1.05)
	var cut := frame.grow_individual(-px(41),0,-px(48),0)
	label(cut,empty if not phrase else phrase,16,GRAY if not phrase else PAPER)
	if caret:
		var x := cut.position.x + minf(text_width(phrase,16)+1,cut.size.x)
		draw_rect(Rect2(x,frame.get_center().y-px(9),1,px(18)),AMBER)
	var end := Rect2(frame.end.x-px(48),frame.position.y,px(44),frame.size.y)
	if hit("dismiss",end,"Dismiss"):
		draw_rect(end,HOVER)
	centered(end,"Esc",12,GRAY,mono)
	draw_rect(Rect2(frame.position.x,frame.end.y-1,frame.size.x,1),FAINT)


func _launcher() -> void:
	var line := px(39)
	var w := minf(px(421),size.x-px(24))
	per_page = maxi(1,mini(10,floori((size.y-bar-px(142))/line)))
	var n := maxi(1,mini(items.size(),per_page))
	var box := Rect2(px(10),bar+px(8),w,px(122)+line*n)
	panel(box)
	hit("paper",box,"",DisplayServer.CURSOR_ARROW)
	_search(Rect2(box.position,Vector2(w,px(52))),"Search applications")
	var cap := Rect2(box.position.x+px(15),box.position.y+px(53),w-px(30),px(30))
	label(cap,"Open in "+str(Sites.SPACE_NAMES[desks.active_space]),12,AQUA,medium)
	label(cap,"%d apps"%items.size(),12,GRAY,normal,HORIZONTAL_ALIGNMENT_RIGHT)
	var y := box.position.y+px(84)
	if items.is_empty():
		centered(Rect2(box.position.x,y,w,line),"No matching applications" if session.apps else "Scanning installed apps…",14,GRAY)
	scroll = clampi(scroll,0,maxi(0,items.size()-n))
	for k in range(scroll,mini(items.size(),scroll+n)):
		var app: Dictionary = items[k]
		var row := Rect2(box.position.x+px(6),y,w-px(12),line)
		var hot := hit("launch%d"%k,row,"",DisplayServer.CURSOR_POINTING_HAND,k)
		if hot or k==selected:
			draw_rect(row,HOVER if hot else TINT)
		if k == selected:
			draw_rect(Rect2(row.position.x,y+px(4),2,line-px(8)),AMBER)
		icon_for(app.kind,Vector2(row.position.x+px(22),row.get_center().y),app.name,22)
		label(Rect2(row.position.x+px(43),y,row.size.x*0.48,line),app.name,15,PAPER,medium)
		var sub := Rect2(row.position.x+row.size.x*0.60,y,row.size.x*0.40-px(16),line)
		label(sub,str(app.comment),12,GRAY,normal,HORIZONTAL_ALIGNMENT_RIGHT)
		y += line
	if items.size()>n:
		var length := floorf(n*line*n/items.size())
		draw_rect(Rect2(box.end.x-4,box.position.y+px(84)+scroll*line*n/items.size(),2,length),AQUA)
	var footer := Rect2(box.position.x+px(16),box.end.y-px(36),w-px(32),px(36))
	label(footer,"Enter  Open",12,PAPER,medium)
	label(footer,"Arrows  Select     ·     Wheel  Scroll",12,GRAY,normal,HORIZONTAL_ALIGNMENT_RIGHT)


func _grid() -> void:
	var w := minf(px(1310),size.x-px(72))
	columns = clampi(floori(w/px(292.0)),1,4)
	if items.size()<columns:
		columns = maxi(1,items.size())
	var pad := px(13)
	var tile_w := floorf(minf(px(418),(w-pad*(columns-1))/columns))
	var sums := tile_w*columns+pad*(columns-1)
	var room := size.y-bar-px(158)
	var rows := clampi(ceili(float(items.size())/columns),1,maxi(1,floori(room/px(158))))
	var tile_h := floorf(minf(tile_w*0.68, (room-pad*(rows-1))/rows))
	per_page = rows*columns
	if selected < scroll or selected >= scroll+per_page:
		scroll = int(floor(float(selected)/per_page))*per_page
	var height := rows*tile_h+(rows-1)*pad
	var top := roundf(bar + (size.y-bar-height-px(84))*0.5)
	var left := floorf((size.x-sums)*0.5)
	var input_width := minf(px(552),w)
	var search := Rect2(floorf((size.x-input_width)*0.5),top,input_width,px(49))
	panel(search)
	_search(search,"Find a window or workspace")
	top += px(74)
	if not items:
		var empty := Rect2(left,top,sums,tile_h)
		panel(empty)
		hit("apps",empty,"Open an application")
		centered(empty,"No matches" if phrase else "Open your first application",16,PAPER,medium)
	for k in range(scroll,mini(items.size(),scroll+per_page)):
		var item: Dictionary = items[k]
		var col := (k-scroll)%columns
		var row := floorf(float(k-scroll)/columns)
		var box := Rect2(left+col*(tile_w+pad),top+row*(tile_h+pad),tile_w,tile_h)
		var id := int(item.id)
		var hot := hit("take%d"%id,box,"",DisplayServer.CURSOR_POINTING_HAND,id)
		var accent := AMBER if selected==k else (AQUA if hot else FAINT)
		panel(box,TINT if hot else BASE,accent)
		var head := Rect2(box.position,Vector2(tile_w,px(37)))
		icon_for(item.kind,head.position+Vector2(px(20),head.size.y*0.5),item.name,17)
		label(head.grow_individual(-px(36),0,-px(36),0),str(item.title).strip_escapes(),13,PAPER,medium)
		var cross := Rect2(head.end.x-px(32),head.position.y,px(32),head.size.y)
		var over := hit("close%d"%id,cross,"Close window",DisplayServer.CURSOR_POINTING_HAND,id)
		glyph("close",cross.get_center(),RED if over else GRAY,0.91)
		var view := box.grow_individual(-px(8),-px(37),-px(8),-px(32))
		draw_rect(view,BG)
		var tex := session.texture(id)
		if tex:
			var scaled := tex.get_size() * minf(view.size.x/tex.get_width(),view.size.y/tex.get_height())
			draw_texture_rect(tex,Rect2((view.get_center()-scaled*0.5).round(),scaled.round()),false)
		var details := Rect2(box.position.x+px(12),box.end.y-px(32),tile_w-px(24),px(32))
		var where := int(desks.assigned[id])
		label(details,str(Sites.SPACE_NAMES[where]),12,AQUA,medium)
		label(details,"Minimized" if item.minimized else ("In 3D" if id in desks.spatial else str(item.name)),12,GRAY,normal,HORIZONTAL_ALIGNMENT_RIGHT)
	var foot := Rect2(0,top+height+px(10),size.x,px(26))
	centered(foot,"Tab  Next      ·      Enter  Restore      ·      Esc  Back",13,PAPER,medium)


func _settings() -> void:
	var w := minf(px(355),size.x-px(24))
	var line := minf(px(42),floorf((size.y-bar-px(95))/SETTINGS.size()))
	per_page = SETTINGS.size()
	var height := line*per_page+px(61)
	var box := Rect2(size.x-w-px(10),bar+px(8),w,height)
	panel(box)
	hit("paper",box,"",DisplayServer.CURSOR_ARROW)
	label(Rect2(box.position.x+px(17),box.position.y,w-px(36),px(49)),"Settings",17,PAPER,medium)
	var values := [MODES[quality],SIZES[ui_step],"On" if sky_sound else "Off",LIMITS[frame_limit],"On" if show_fps else "Off","On" if show_help else "Off","On" if get_window().mode==Window.MODE_FULLSCREEN else "Off","Blue hour" if blue_hour else "Daylight",APP_THEMES[app_theme],"F1"]
	for k in SETTINGS.size():
		var row := Rect2(box.position.x+px(6),box.position.y+px(49)+line*k,w-px(12),line)
		var hot := hit("setting%d"%k,row,"",DisplayServer.CURSOR_POINTING_HAND,k)
		if hot or selected==k:
			draw_rect(row,HOVER if hot else TINT)
		label(row.grow_individual(-px(12),0,0,0),SETTINGS[k][0],14)
		label(row.grow_individual(0,0,-px(32),0),values[k],13,AMBER if selected==k else AQUA,medium,HORIZONTAL_ALIGNMENT_RIGHT)
		glyph("next",Vector2(row.end.x-px(14),row.get_center().y),GRAY,0.83)


func _shortcuts() -> void:
	var w := minf(px(555),size.x-px(24))
	var line := px(29)
	per_page = clampi(floori((size.y-bar-px(127))/line),1,SHORTCUTS.size())
	var h := per_page*line+px(88)
	var box := Rect2(floorf((size.x-w)*0.5),floorf((size.y-bar-h)*0.5)+bar,w,h)
	panel(box)
	hit("paper",box,"",DisplayServer.CURSOR_ARROW)
	var head := Rect2(box.position.x+px(19),box.position.y,w-px(34),px(52))
	label(head,"Keyboard shortcuts",18,PAPER,medium)
	var exit := Rect2(head.end.x-px(26),head.position.y,px(26),head.size.y)
	var selected_exit := hit("dismiss",exit)
	glyph("close",exit.get_center(),AMBER if selected_exit else GRAY)
	hint_scroll = clampi(hint_scroll,0,maxi(0,SHORTCUTS.size()-per_page))
	for i in per_page:
		var row := Rect2(head.position.x,head.end.y+i*line,head.size.x,line)
		var item: Array = SHORTCUTS[i+hint_scroll]
		if i%2==0:
			draw_rect(row.grow_individual(px(10),0,px(7),0),TINT)
		label(row,item[0],13,PAPER)
		label(row,item[1],13,AQUA,medium,HORIZONTAL_ALIGNMENT_RIGHT)
	var footer := Rect2(head.position.x,box.end.y-px(35),head.size.x,px(34))
	centered(footer,"Scroll for more" if per_page<SHORTCUTS.size() else "With no app selected, Tab opens the overview.",12,GRAY)


func menus() -> void:
	if not popup:
		return
	hit("dismiss",desks.area,"",DisplayServer.CURSOR_ARROW)
	if popup=="exit":
		_quit_menu()
	elif popup=="windows":
		draw_rect(desks.area,Color(0.026,0.063,0.091,0.68))
		_grid()
	elif popup=="apps":
		_launcher()
	elif popup=="settings":
		_settings()
	elif popup=="keys":
		draw_rect(desks.area,Color(0.026,0.063,0.091,0.41))
		_shortcuts()


func _quit_menu() -> void:
	draw_rect(desks.area,Color(0.026,0.063,0.091,0.50))
	var w := minf(px(482),size.x-px(26))
	var h := px(183)
	var box := Rect2(((size-Vector2(w,h))*0.5).round(),Vector2(w,h))
	panel(box)
	hit("paper",box,"",DisplayServer.CURSOR_ARROW)
	var origin := box.position+Vector2(px(23),px(16))
	label(Rect2(origin,Vector2(w-px(46),px(34))),"Close Meridian?",20,PAPER,medium)
	var n := desks.stack.size()
	var detail := "One app window is open." if n==1 else "%d app windows are open."%n
	label(Rect2(origin+Vector2(0,px(41)),Vector2(w-px(46),px(23))),detail,15,PAPER)
	label(Rect2(origin+Vector2(0,px(66)),Vector2(w-px(46),px(23))),"Each app will have a chance to ask you to save.",14,GRAY)
	var right := Rect2(box.end-Vector2(px(188),px(56)),Vector2(px(165),px(36)))
	var left := Rect2(right.position-Vector2(px(148),0),Vector2(px(138),right.size.y))
	var over := hit("dismiss",left)
	draw_rect(left,HOVER if over else TINT)
	centered(left,"Keep working",14,PAPER,medium)
	var yes := hit("leave",right)
	draw_rect(right,AMBER.lightened(0.12) if yes else AMBER)
	centered(right,"Close apps & quit",14,BG,medium)
