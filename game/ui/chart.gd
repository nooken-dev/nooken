extends Control
## A chart is generated from the same placements, coast and inlay tiles that
## drive the 3D stage. Objects remain the source of truth when the map is open.
const U=preload("res://ui/paint.gd")
const STYLES={
    "bay":["Puffin Bay",&"chart.bay_water",&"chart.bay_land","cherry_tree","A sunny harbour with sandy beaches"],
    "coral":["Coral Cove",&"chart.coral_water",&"chart.coral_land","parasol","Warm water and a tropical shoreline"],
    "alpine":["Alpine Lake",&"chart.alpine_water",&"chart.alpine_land","fir","A green valley ringed by peaks"],
    "autumn":["Autumn Headland",&"chart.autumn_water",&"chart.autumn_land","pear_tree","Amber leaves and golden grass"],
    "mist":["Misty Inlet",&"chart.mist_water",&"chart.mist_land","stone_lantern","Cool mist and quiet rocky coves"]
}
const SYMBOLS={
    "winter_chalet":74.,"gingerbread_house":74.,"christmas_tree":36.,"winter_lantern":21.,
    "house":74.,"shop":74.,"computer":37.,"printer":33.,"windmill":52.,"lamp":21.,
    "mailbox":24.,"tv":32.,"parasol":37.,"koi_pond":54.,"rose_arch":30.,"fir":34.,
    "cherry_tree":44.,"pear_tree":34.,"bush":22.,"rock":22.,"garden_bench":28.,
    "sunflowers":20.,"tulips":19.,"hedge":24.,"picnic":36.,"stump":23.,
    "board":31.,"stone_lantern":23.,"book_divider":26.,"wall":23.,"desk":31.,"chair":20.
}
const POINTS=["house","shop","winter_chalet","gingerbread_house","computer","printer","tv"]
signal chose(pos:Vector2,landmark:String)
var db
var bay
var style:="bay"
var key:="bay"
var focus_id:=""
var spot:=Vector2.ZERO
var show_player:=true
var mini:=false
var unit:=1.
var center:=Vector2.ZERO
var points:={}
var scenery:=[]
var tiles:=[]

func setup(controller,where:String,theme:String,small:=false):
    db=controller.db
    bay=controller.stage.bay
    style=theme if STYLES.has(theme) else "bay"
    key=where
    mini=small
    mouse_filter=Control.MOUSE_FILTER_IGNORE if mini else Control.MOUSE_FILTER_STOP
    if not mini:
        mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        focus_mode=Control.FOCUS_ALL
        accessibility_name="Island map"
        accessibility_description="Click the chart or use the arrow keys to move the pin."
        focus_entered.connect(queue_redraw)
        focus_exited.connect(queue_redraw)
        gui_input.connect(_event)
    resized.connect(queue_redraw)
    U.watch_draw(self)
    update_data()

func update_data():
    tiles.clear();scenery.clear()
    if not mini:
        for tile:String in db.tiles:
            if tile.begins_with(key+":"):
                tiles.append([Vector2(tile.get_slice(":",1).to_int(),tile.get_slice(":",2).to_int()),db.tiles[tile].kind])
        for o:Dictionary in db.objects.values():
            if o.holder or o.kind not in SYMBOLS:continue
            if db.objects.get(o.on,o).area!=key:continue
            if o.kind=="desk" and db.mounted(o.id).any(func(child):return child.kind=="computer"):continue
            var origin:Vector3=db.world_transform(o).origin
            scenery.append([Vector2(origin.x,origin.z),o])
        scenery.sort_custom(func(a,b):
            var priority_a:bool=a[1].kind in POINTS
            var priority_b:bool=b[1].kind in POINTS
            if priority_a!=priority_b:return priority_b
            return a[0].y<b[0].y)
    queue_redraw()

func locate(world:Vector2)->Vector2:
    return center+world*unit

func mark(world:Vector2,id:String=""):
    spot=world
    focus_id=id
    queue_redraw()

func _landmark(point:Vector2)->String:
    var dist:=INF
    var chosen:=""
    for id in points:
        var d:float=points[id].distance_to(point)
        if d<dist and d<(34. if db.spec(id).get("room",false) else 22.):
            chosen=id
            dist=d
    return chosen

func _get_tooltip(at:Vector2)->String:
    var chosen:=_landmark(at)
    return db.title(chosen) if chosen else accessibility_description

func _event(e:InputEvent):
    if e is InputEventKey and e.pressed:
        var direction:=Vector2.ZERO
        match e.keycode:
            KEY_LEFT:direction=Vector2.LEFT
            KEY_RIGHT:direction=Vector2.RIGHT
            KEY_UP:direction=Vector2.UP
            KEY_DOWN:direction=Vector2.DOWN
        if direction!=Vector2.ZERO:
            accept_event()
            var next:=spot+direction
            if bay.can_walk(next):chose.emit(next,"")
        return
    if not e is InputEventMouseButton or not e.pressed or e.button_index!=MOUSE_BUTTON_LEFT:return
    var at:Vector2=(e.position-center)/unit
    var chosen:=_landmark(e.position)
    if chosen:
        var pin:Vector3=db.world_transform(db.objects[chosen]).origin
        at=Vector2(pin.x,pin.z)
    elif not bay.can_walk(at):return
    grab_focus()
    mark(at,chosen)
    chose.emit(at,chosen)

func _coast(border:float,color:Color):
    var coast:=PackedVector2Array()
    for n in 104:
        var phi:float=TAU*n/104.
        var edge:Vector2=bay._coast(phi)
        coast.append(locate(edge+edge.normalized()*(bay._beach_width(phi)*border)))
    draw_colored_polygon(coast,color)

func _icon(texture:Texture2D,at:Vector2,dim:float):
    if texture:draw_texture_rect(texture,Rect2(at-Vector2.ONE*dim*.5,Vector2.ONE*dim),false)

func _draw():
    if not bay or size.x<2 or size.y<2:return
    var theme=STYLES[style]
    var water=U.color(theme[1])
    var grass=U.color(theme[2])
    var radius := U.R_CONTROL if mini else U.R_GROUP
    draw_style_box(U.plate(water,radius),Rect2(Vector2.ZERO,size))
    center=size*.5-Vector2.DOWN*size.y*.05
    unit=minf(size.x/56.,size.y/55.)
    if not mini:
        var rng=RandomNumberGenerator.new()
        rng.seed=1997
        for i in 82:
            var p=Vector2(rng.randf_range(21.,size.x-41.),rng.randf_range(17.,size.y-17.))
            draw_line(p,p+Vector2(rng.randf_range(5.,20.),0),U.color(&"chart.draw_mark"),2.3,true)
            if i%3==1:draw_line(p+Vector2(-4.,4.),p+Vector2(7.,4.),U.color(&"chart.draw_mark_2"),1.8,true)
    _coast(1.48,U.color("chart."+style+"_outer_surf"))
    _coast(1.12,U.color("chart."+style+"_inner_surf"))
    _coast(1.,U.color(&"chart.draw_paint"))
    _coast(.18,U.color("chart."+style+"_land_edge"))
    _coast(0.,grass)
    if mini:
        _icon(U.Art.icon(theme[3]),center,unit*38.)
        return
    for t in tiles:
        var fill={"path":U.color(&"chart.draw_paint_2"),"water":water,"meadow":U.color(&"chart.draw_paint_3"),"floor":U.color(&"chart.draw_paint_4")}
        draw_rect(Rect2(locate(t[0]),Vector2.ONE*(unit+.68)),fill.get(t[1],grass))
    draw_line(locate(Vector2(0.,18.)),locate(Vector2(0.,28.)),U.color(&"chart.draw_mark_3"),unit*2.8)
    for n in range(19,29):
        var p=locate(Vector2(0.,n))
        var span=unit*(2.1 if n>25 else 1.24)
        draw_line(p-Vector2(span,0.),p+Vector2(span,0.),U.color(&"chart.draw_mark_4"),unit*.83)
    points.clear()
    for record in scenery:
        var o:Dictionary=record[1]
        var pos=locate(record[0])
        var dim=SYMBOLS[o.kind]*clampf(unit/10.,.75,1.35)
        if o.kind in POINTS:points[o.id]=pos
        if o.kind in POINTS and not db.spec(o.id).get("room",false):
            draw_circle(pos,dim*.55,U.color(U.WHITE))
        elif o.kind=="wall":
            var delta=Vector2(unit,0.).rotated(-o.yaw)
            draw_line(pos-delta,pos+delta,U.color(&"chart.draw_mark_5"),4.,true)
            continue
        _icon(U.Art.item(db,o),pos,dim)
    if show_player and key==db.area:
        var player=locate(db.player)
        draw_circle(player,10.,U.color(U.WHITE))
        draw_circle(player,7.,U.color(U.PINE))
        var front=Vector2.DOWN.rotated(-db.heading)
        draw_colored_polygon(PackedVector2Array([player+front*16.,player+front.rotated(.6)*7.,player+front.rotated(-.6)*7.]),U.color(U.PINE))
    var pin=locate(spot)
    draw_arc(pin,13.,0.,TAU,40,U.color(U.WHITE),2.4,true)
    draw_circle(pin,5.,U.color(&"chart.draw_mark_6"))
    var tip=pin-Vector2(0,29.)
    draw_colored_polygon(PackedVector2Array([tip-Vector2(13.,-9.),tip+Vector2(13.,9.),pin-Vector2(0.,5.)]),U.color(&"chart.draw_mark_7"))
    draw_circle(tip,16.,U.color(&"chart.draw_mark_7"))
    draw_circle(tip,6.3,U.color(U.PAPER))
    var compass=Vector2(size.x-44.,50.)
    draw_circle(compass,28.,U.color(&"chart.draw_mark_8"))
    draw_colored_polygon(PackedVector2Array([compass+Vector2(0.,-21.),compass+Vector2(-6.,1.),compass+Vector2(6.,1.)]),U.color(U.PINE))
    draw_colored_polygon(PackedVector2Array([compass+Vector2(0.,20.),compass+Vector2(-6.,1.),compass+Vector2(6.,1.)]),U.color(U.PAPER))
    draw_string(U.font(U.HEAVY),compass+Vector2(-10.,46.),"N",HORIZONTAL_ALIGNMENT_CENTER,20.,U.px(U.SMALL),U.color(U.DARK))
    draw_line(Vector2(24.,size.y-24.),Vector2(24.+unit*5,size.y-24.),U.color(U.PAPER),3.,true)
    draw_string(U.font(U.HEAVY),Vector2(24.,size.y-31.),L10n.text("5 m"),HORIZONTAL_ALIGNMENT_LEFT,-1.,U.px(U.CAPTION),U.color(U.PINE))
    if has_focus():draw_style_box(U.focus_ring(radius,&"button_focus",U.FOCUS,true),Rect2(Vector2.ZERO,size))

