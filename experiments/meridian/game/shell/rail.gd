extends "res://shell/ink.gd"
const Manager := preload("res://shell/desks.gd")
const Sites := Manager.Sites

var desks := Manager.new()
var session := desks.host
var popup := ""
var snap_preview := Rect2()
var badge := ""
var dragging := ""
var clock := ""
var quality := 0
var ui_step := 0
var show_fps := false
var show_help := true
var sky_sound := true
var handoff := -1
var key_id := -1


func icon_for(kind: String, origin: Vector2, letter: String, dim := 16) -> void:
	var tex := session.app_icon(kind)
	var extent := Vector2.ONE*px(dim)
	var box := Rect2((origin-extent*0.5).round(),extent)
	if tex:
		draw_texture_rect(tex,box,false)
		return
	# App fallback: an engraved initial, no emoji font dependency.
	var accent: Color = [AQUA,AMBER,Color("a6bfff"),Color("faa791")][absi(kind.hash())%4]
	draw_rect(box,accent.darkened(0.69))
	centered(box,letter.left(1).to_upper(),clampi(roundi(dim*0.68),10,18),accent,medium)


func _tool(code: String, box: Rect2, caption: String, help: String, selected := false) -> void:
	var hot := hit(code,box,help)
	if hot or selected:
		draw_rect(box,TINT if not hot else HOVER)
	var col := AMBER if selected else (PAPER if hot else Color("ccd8d9"))
	var len := text_width(caption,13,medium)+px(7) if caption else 0.0
	glyph(code,box.get_center()-Vector2(len*0.5,0),col)
	if caption:
		label(Rect2(box.get_center().x-len*0.5+px(15),box.position.y,len,box.size.y),caption,13,col,medium)


func _separator(x: float) -> void:
	draw_rect(Rect2(x,px(9),1,bar-px(18)),FAINT)


func rail() -> void:
	var box := Rect2(0,0,size.x,bar)
	hit("bar",box,"",DisplayServer.CURSOR_ARROW)
	draw_rect(box,RAIL)
	draw_rect(Rect2(0,bar-1,size.x,1),Color("354955"))
	var wide := size.x/scale_ui >= 1080
	var full := size.x/scale_ui >= 1280
	var small := size.x/scale_ui < 858
	var micro := size.x/scale_ui < 666
	var x := 0.0
	var left := Rect2(0,0,px(176 if wide else (44 if small else 91)),bar)
	if hit("apps",left,"Find an app    F8") or popup == "apps":
		draw_rect(left,HOVER)
	glyph("sun",Vector2(px(22),bar*0.5),AMBER,0.95)
	if not small:
		label(Rect2(px(41),0,px(70),bar),"Meridian" if wide else "Apps",15,PAPER,medium)
		if wide:
			glyph("apps",Vector2(left.end.x-px(55),bar*0.5),AQUA,0.83)
			label(Rect2(left.end.x-px(43),0,px(40),bar),"Apps",13,PAPER,medium)
	x += left.size.x
	_separator(x)
	x += px(7.0)
	for i in Sites.SPACE_NAMES.size():
		var selected := desks.active_space == i
		var count := desks.ids(i).size()
		var len := px(38 if small else (92 if full else 83))
		var b := Rect2(x,0,len,bar)
		var where: String = Sites.SPACE_NAMES[i]
		var hot := hit("desk%d"%i,b,"%s    Ctrl + Alt + %s    ·    Double-click to visit    ·    Drop a window here to move it" % [where,i+1],DisplayServer.CURSOR_POINTING_HAND,i)
		if hot or selected:
			draw_rect(b,HOVER if hot else TINT)
		if selected:
			draw_rect(Rect2(x,bar-px(2),len,px(2)),AMBER)
		if small:
			centered(b,str(i+1),13,PAPER if selected else GRAY,medium)
		else:
			label(Rect2(x+px(9),0,len,bar),str(i+1),12,AMBER if selected else GRAY,mono)
			label(Rect2(x+px(23),0,len-px(26),bar),where,13,PAPER if selected else Color("b9c9ce"),medium)
		if count and not selected:
			draw_circle(Vector2(b.end.x-px(8),bar*0.5),2,AQUA)
		x += len
	var edge := size.x
	if not micro:
		var time_width := px(64)
		edge -= time_width
		centered(Rect2(edge,0,time_width,bar),clock,14,PAPER,mono)
		_separator(edge)
	edge -= px(40)
	_tool("settings",Rect2(edge,0,px(40),bar),"","Settings & shortcuts    F1",popup=="settings")
	var focus_width := px(80 if wide else 39)
	edge -= focus_width
	_tool("focus",Rect2(edge,0,focus_width,bar),"Focus" if wide else "","Pause the landscape and its audio    Ctrl + Alt + P",desks.focus_mode)
	var tile_width := px(78 if wide else 39)
	edge -= tile_width
	var mode := "tile" if desks.tiled[desks.active_space] else "float"
	_tool(mode,Rect2(edge,0,tile_width,bar),mode.capitalize() if wide else "","Switch to %s windows    Ctrl + Alt + T" % ("floating" if mode=="tile" else "tiled"))
	if not micro:
		edge -= px(39)
		_tool("world",Rect2(edge,0,px(39),bar),"","Show landscape or bring back windows    Ctrl + Alt + G",desks.world and not desks.stack.is_empty())
	var count := desks.stack.size()
	edge -= px(44)
	_tool("windows",Rect2(edge,0,px(44),bar),"","Find any open window    Ctrl + Alt + O",popup=="windows")
	if count:
		draw_circle(Vector2(edge+px(32),px(9)),2.5,AQUA)
	_separator(edge)
	x += px(12)
	edge -= px(10)
	var space := desks.ids(desks.active_space)
	if space:
		var span := edge-x
		var tab_width := minf(floorf(span/space.size()),px(169))
		if tab_width < px(30):
			var summary := Rect2(x,0,span,bar)
			if hit("windows",summary,"All windows"):
				draw_rect(summary,TINT)
			centered(summary,str(space.size()) + " open",13,GRAY)
			return
		for id in space:
			var item := session.info(id)
			if item.is_empty():
				continue
			var tab := Rect2(x,0,tab_width,bar)
			var live := id==session.active
			var hidden := bool(item.minimized) or (desks.world and id not in desks.spatial)
			var help := str(item.title).left(80)
			if item.minimized:
				help = "Restore  ·  " + help
			if hit("tab%d" % id,tab,help+"   ·   Drag to a workspace",DisplayServer.CURSOR_POINTING_HAND,id) or live:
				draw_rect(tab,TINT if live else HOVER)
			if live:
				draw_rect(Rect2(x+px(2),bar-2,tab_width-px(4),2),AQUA)
			var icon_x := x+px(17) if tab_width>px(60) else tab.get_center().x
			icon_for(item.kind,Vector2(icon_x,bar*0.5),item.name)
			if tab_width>px(60):
				var caption := str(item.name)
				if tab_width>px(145) and item.title and item.title!=item.name:
					caption = str(item.title).strip_escapes()
				label(Rect2(x+px(31),0,tab_width-px(47),bar),caption,13,GRAY if hidden else PAPER)
			if item.minimized:
				draw_rect(Rect2(icon_x-px(4),bar-px(6),px(8),1.5),GRAY)
			elif id in desks.spatial:
				glyph("space",Vector2(tab.end.x-px(10),bar*0.5),AQUA,0.67)
			x += tab_width


func content_box(id: int) -> Rect2:
	var panel_box: Rect2 = desks.rects[id]
	panel_box.position.y += desks.title
	panel_box.size.y -= desks.title
	return panel_box


func windows() -> void:
	var modal := desks.blocked()
	var tile := bool(desks.tiled[desks.active_space])
	var single := desks.rects.size() == 1
	var fill := int(desks.enlarged[desks.active_space])
	if tile and not desks.world and fill == -1:
		var index := 0
		for grip: Dictionary in desks.plans[desks.active_space].handles:
			var cursor := DisplayServer.CURSOR_HSIZE if grip.axis == 0 else DisplayServer.CURSOR_VSIZE
			if hit("seam%d"%index,grip.hit,"Drag to adjust the split",cursor,grip):
				draw_rect(grip.hit,AMBER)
			index += 1
	for id in desks.stack:
		if id not in desks.rects:
			continue
		var info := session.info(id)
		var box: Rect2 = desks.rects[id]
		if box.size.x<1 or box.size.y<=desks.title or info.is_empty():
			continue
		var client := content_box(id)
		var active := id == session.active
		if id == modal:
			draw_rect(desks.area,Color(0.02,0.06,0.10,0.36))
			hit("modal_block", desks.area, "", DisplayServer.CURSOR_ARROW)
		if fill!=id and (not tile or single or id==modal):
			draw_style_box(shadow,box)
		draw_rect(box,BG)
		hit("content%d"%id,client,"",-1,id)
		var tex := session.texture(id)
		if tex:
			draw_texture_rect(tex,client,false)
		else:
			icon_for(info.kind,client.get_center()-Vector2(0,px(16)),info.name,36)
			centered(Rect2(client.get_center().x-px(94),client.get_center().y+px(11),px(188),px(32)),"Opening "+str(info.name)+"…",14,GRAY)
		var title := Rect2(box.position,Vector2(box.size.x,desks.title))
		draw_rect(title,TINT if active else BASE)
		if active:
			draw_rect(Rect2(box.position,Vector2(2,desks.title)),AMBER)
		hit("title%d"%id,title,"",DisplayServer.CURSOR_MOVE,id)
		var right := title.end.x
		var controls := ["close"] if modal==id else ["close","max","min","space"]
		var tips := {"close":"Close","max":"Restore" if id==fill else "Fill workspace    Ctrl + Alt + F","min":"Minimize to bar    Ctrl + Alt + M","space":"Place in 3D    Ctrl + Alt + D"}
		for op: String in controls:
			if right-title.position.x < px(40):
				break
			right -= px(31)
			var button := Rect2(right,title.position.y,px(31),title.size.y)
			var selected := hit("%s%d"%[op,id],button,tips[op],DisplayServer.CURSOR_POINTING_HAND,id)
			if selected:
				draw_rect(button,Color("ad433b") if op=="close" else HOVER)
			glyph("float" if op=="max" and fill==id else op,button.get_center(),PAPER if active or selected else GRAY,0.90)
		if right-title.position.x>px(42):
			icon_for(info.kind,Vector2(title.position.x+px(15),title.get_center().y),info.name,14)
			var caption := str(info.title).strip_escapes()
			if not caption:
				caption = info.name
			label(Rect2(title.position.x+px(30),title.position.y,right-title.position.x-px(38),title.size.y),caption,12,PAPER if active else Color("b2c2c8"),medium)
		if not tile and fill<0 and info.resizable and modal!=id:
			var edge := px(5)
			hit("edgeR%d"%id,Rect2(box.end.x-edge*0.5,box.position.y+desks.title,edge,client.size.y),"",DisplayServer.CURSOR_HSIZE,id)
			hit("edgeL%d"%id,Rect2(box.position.x-edge*0.5,box.position.y+desks.title,edge,client.size.y),"",DisplayServer.CURSOR_HSIZE,id)
			hit("edgeB%d"%id,Rect2(box.position.x,box.end.y-edge*0.5,box.size.x,edge),"",DisplayServer.CURSOR_VSIZE,id)
			hit("edgeT%d"%id,Rect2(box.position.x,box.position.y-edge*0.5,box.size.x,edge),"",DisplayServer.CURSOR_VSIZE,id)
			hit("edgeRB%d"%id,Rect2(box.end-Vector2.ONE*px(12),Vector2.ONE*px(17)),"",DisplayServer.CURSOR_FDIAGSIZE,id)
			hit("edgeLB%d"%id,Rect2(box.position.x-px(5),box.end.y-px(12),px(17),px(17)),"",DisplayServer.CURSOR_BDIAGSIZE,id)
	if snap_preview.has_area():
		draw_rect(snap_preview,Color(0.22,0.69,0.66,0.26))
		draw_rect(snap_preview,AQUA,false,1.5)
