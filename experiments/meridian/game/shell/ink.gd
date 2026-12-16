extends Control
## Canvas at native device pixels. Only the 3D viewport is resolution scaled.
const BG := Color("101c24")
const RAIL := Color("111d26")
const BASE := Color("182832")
const TINT := Color("233845")
const HOVER := Color("304955")
const FAINT := Color("3a505b")
const GRAY := Color("99adb5")
const PAPER := Color("ecf1ef")
const AMBER := Color("ffc477")
const AQUA := Color("7cd5c1")
const RED := Color("ef8265")

var scale_ui := 1.0
var bar := 34.0
var normal := SystemFont.new()
var medium := SystemFont.new()
var mono := SystemFont.new()
var shadow := StyleBoxFlat.new()
var hits: Array[Dictionary] = []
var under := ""
var pointer := Vector2.ZERO
var tip := ""
var tip_at := 0
var hinting := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	normal.font_names = PackedStringArray(["Ubuntu Sans","Inter","Segoe UI","Noto Sans","DejaVu Sans"])
	medium.font_names = normal.font_names
	medium.font_weight = 585
	mono.font_names = PackedStringArray(["Ubuntu Sans Mono","JetBrains Mono","DejaVu Sans Mono"])
	for font: SystemFont in [normal,medium,mono]:
		font.hinting = TextServer.HINTING_LIGHT
		font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	# Every caller already draws a solid panel. Only paint the shadow ring.
	shadow.draw_center = false
	shadow.shadow_color = Color(0.029,0.061,0.092,0.39)
	shadow.shadow_size = 13
	shadow.shadow_offset = Vector2(0,4)
	shadow.set_corner_radius_all(5)


func px(length: float) -> float:
	return roundf(length*scale_ui)


func text_width(value: String, pt: int, font: Font = normal) -> float:
	return ceilf(font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,int(px(pt))).x)


func label(box: Rect2, value: String, pt := 14, color := PAPER, font: Font = normal, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	if box.size.x < 2 or value.is_empty():
		return
	var height := int(px(pt))
	if value.length()>3 and text_width(value,pt,font)>box.size.x:
		var left := 0
		var right := mini(value.length(),196)
		while left<right:
			var mid := ceili(0.5*(left+right))
			if text_width(value.left(mid)+"…",pt,font)>box.size.x:
				right = mid-1
			else:
				left = mid
		value = value.left(left)+"…"
	var baseline := box.get_center().y + (font.get_ascent(height)-font.get_descent(height))*0.5 - 0.5
	draw_string(font,Vector2(roundf(box.position.x),roundf(baseline)),value,align,roundf(box.size.x),height,color)


func centered(box: Rect2, value: String, pt := 14, color := PAPER, font: Font = normal) -> void:
	label(box,value,pt,color,font,HORIZONTAL_ALIGNMENT_CENTER)


func panel(box: Rect2, surface := BASE, edge := FAINT) -> void:
	draw_style_box(shadow,box)
	draw_rect(box,surface)
	draw_rect(box,edge,false,1.0)


func glyph(code: String, center: Vector2, c := PAPER, factor := 1.0) -> void:
	var d := factor*scale_ui
	var w := clampf(d*1.45,1.15,2.15)
	var o := center.round()
	var p := o+Vector2(0.5,0.5)
	match code:
		"sun":
			draw_circle(o,3.4*d,c)
			for i in 4:
				var dir := Vector2.from_angle(i*PI*0.5)
				draw_arc(o,6.25*d,i*PI*0.5+0.21,(i+1)*PI*0.5-0.21,10,c,w,true)
				draw_colored_polygon(PackedVector2Array([o+dir*4.5*d,o+dir*6.6*d+dir.orthogonal()*1.74*d,o+dir*10.7*d,o+dir*6.6*d-dir.orthogonal()*1.74*d]),c)
		"apps":
			for i in 3:
				for j in 3:
					draw_circle(o+Vector2(i-1,j-1)*5.1*d,1.38*d,c,true,-1,true)
		"windows":
			for i in 2:
				for j in 2:
					draw_rect(Rect2(p+Vector2(i*8-6.5,j*8-6.5)*d,Vector2(5.0,5.0)*d),c,false,w,true)
		"tile":
			draw_rect(Rect2(p-Vector2(7,5.5)*d,Vector2(14,11)*d),c,false,w,true)
			draw_line(p-Vector2(0,5)*d,p+Vector2(0,5)*d,c,w,true)
			draw_line(p,p+Vector2(6,0)*d,c,w,true)
		"float":
			draw_rect(Rect2(p-Vector2(6.5,6.0)*d, Vector2(10,8)*d),c,false,w,true)
			draw_rect(Rect2(p-Vector2(3,2)*d,Vector2(10,8)*d),RAIL)
			draw_rect(Rect2(p-Vector2(3,2)*d,Vector2(10,8)*d),c,false,w,true)
		"focus","full":
			var margin := 6.4*d
			for i in 4:
				var dir := Vector2.from_angle(i*PI*0.5)
				var q := p+(dir+dir.orthogonal())*margin
				draw_polyline(PackedVector2Array([q-dir*4.0*d,q,q-dir.orthogonal()*4.0*d]),c,w,true)
			if code=="focus":
				draw_circle(p,2.05*d,c,true,-1,true)
		"world":
			draw_polyline(PackedVector2Array([p+Vector2(-8,5)*d,p+Vector2(-2,-4)*d,p+Vector2(1,0)*d,p+Vector2(4,-4)*d,p+Vector2(8,5)*d,p+Vector2(-8,5)*d]),c,w,true)
			draw_circle(p+Vector2(-5,-5)*d,1.55*d,c,true,-1,true)
		"settings":
			for i in 2:
				var y := -3.5*d if i==0 else 3.5*d
				var q := p+Vector2((3 if i==0 else -3)*d,y)
				draw_line(p+Vector2(-7*d,y),p+Vector2(7*d,y),c,w,true)
				draw_circle(q,2.9*d,RAIL)
				draw_circle(q,2.25*d,c,false,w,true)
		"close":
			draw_line(p-Vector2(4.8,4.8)*d,p+Vector2(4.8,4.8)*d,c,w,true)
			draw_line(p+Vector2(4.8,-4.8)*d,p+Vector2(-4.8,4.8)*d,c,w,true)
		"max":
			draw_rect(Rect2(p-Vector2(5.3,4.8)*d,Vector2(10.6,9.6)*d),c,false,w,true)
		"min":
			draw_line(p+Vector2(-5,2.8)*d,p+Vector2(5,2.8)*d,c,w,true)
		"find":
			draw_circle(p-Vector2(1.4,1.4)*d,5.2*d,c,false,w,true)
			draw_line(p+Vector2(2.5,2.5)*d,p+Vector2(7,7)*d,c,w,true)
		"space":
			var a := PackedVector2Array()
			for i in 7:
				a.append(p+Vector2.from_angle((i*60.0-90.0)*PI/180.0)*7*d)
			draw_polyline(a,c,w,true)
			for i in [1,3,5]:
				draw_line(a[i],p,c,w,true)
		"plus":
			draw_line(p-Vector2(5,0)*d,p+Vector2(5,0)*d,c,w,true)
			draw_line(p-Vector2(0,5)*d,p+Vector2(0,5)*d,c,w,true)
		"next":
			draw_polyline(PackedVector2Array([p+Vector2(-2,-4)*d,p+Vector2(2,0)*d,p+Vector2(-2,4)*d]),c,w,true)
		"dot":
			draw_circle(p,2.6*d,c,true,-1,true)
		"back":
			draw_line(p-Vector2(6.5,0)*d,p+Vector2(6.5,0)*d,c,w,true)
			draw_polyline(PackedVector2Array([p+Vector2(-1,-5.5)*d,p-Vector2(6.5,0)*d,p+Vector2(-1,5.5)*d]),c,w,true)


func hit(tag: String, box: Rect2, help := "", cursor := DisplayServer.CURSOR_POINTING_HAND, payload: Variant = null) -> bool:
	hits.append({"id":tag,"box":box,"text":help,"cursor":cursor,"value":payload})
	return tag == under


func pick(at: Vector2) -> Dictionary:
	for k in range(hits.size()-1,-1,-1):
		if hits[k].box.has_point(at):
			return hits[k]
	return {}


func hover(action: Dictionary) -> void:
	var next := str(action.get("id",""))
	if next != under:
		under = next
		tip = str(action.get("text",""))
		tip_at = Time.get_ticks_msec() + 485
		hinting = false
		queue_redraw()
	if action.get("cursor",0) != -1:
		var shape: DisplayServer.CursorShape = action.get("cursor",DisplayServer.CURSOR_ARROW)
		if DisplayServer.cursor_get_shape() != shape:
			DisplayServer.cursor_set_shape(shape)


func tooltip() -> void:
	if tip.is_empty() or not hinting:
		return
	var w := minf(size.x-px(22),text_width(tip,13)+px(24))
	var x := clampf(pointer.x-px(10),px(10),size.x-w-px(10))
	var y := pointer.y+px(23)
	if y+px(33)>size.y:
		y = pointer.y-px(38)
	var box := Rect2(x,y,w,px(30))
	panel(box,BG)
	centered(box,tip,13)
