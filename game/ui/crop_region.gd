extends Control
## Screen coordinates change with window size and zoom. The selection always
## lives in unscaled source pixels with an exclusive bottom-right corner.
signal changed
const DOTS=[Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1),
            Vector2(-1,0),Vector2(1,0),Vector2(0,-1),Vector2(0,1)]
const CURSORS=[CURSOR_FDIAGSIZE,CURSOR_BDIAGSIZE,CURSOR_FDIAGSIZE,CURSOR_BDIAGSIZE,
               CURSOR_HSIZE,CURSOR_HSIZE,CURSOR_VSIZE,CURSOR_VSIZE]
const MIN_EDGE=8
const U=preload("res://ui/paint.gd")
const Config=preload("res://config/game_config.gd")
const SECTION="photo.web_crop"
var photo:Texture2D
var source:=Vector2.ZERO
var selected:=Rect2()
var ratio:=0.
var zoom:=1.
var pan:=Vector2.ZERO
var action:=""
var initial:=Rect2()
var press:=Vector2.ZERO
var anchor:=Vector2.ZERO
var axis:=Vector2.ZERO
var scrolling:=false

func _ready():
    clip_contents=true
    mouse_filter=Control.MOUSE_FILTER_STOP
    resized.connect(_resized)
    U.watch_draw(self)
    Config.watch(self,[SECTION],_apply_zoom_bounds)

func configure(image:Texture2D):
    photo=image
    source=image.get_size()
    selected=Rect2(Vector2.ZERO,source)
    home()

func area()->Rect2i:
    var start:=Vector2i(selected.position.round()).maxi(0)
    var end:=Vector2i(selected.end.round()).min(Vector2i(source))
    var result:=Rect2i(start,end-start)
    if ratio<=0.:return result
    # Keep dimensions in exact integer proportions for frames and wallpapers.
    var unit:=Vector2i.ONE if ratio==1. else (Vector2i(3,2) if ratio==1.5 else Vector2i(16,9))
    var count:=floori(minf(selected.size.x/unit.x,selected.size.y/unit.y)+.0001)
    if count<=0:return result
    var extent:=unit*count
    var origin:=Vector2i((selected.get_center()-.5*Vector2(extent)).round())
    return Rect2i(origin.clamp(Vector2i.ZERO,Vector2i(source)-extent),extent)

func _resized():
    cancel()
    home()

func home():
    zoom=clamp_zoom(1.)
    pan=Vector2.ZERO
    _refresh()

func _refresh():
    changed.emit()
    queue_redraw()

func fit()->float:
    return maxf(.001,minf((size.x-44.)/source.x,(size.y-44.)/source.y)*zoom)

func frame()->Rect2:
    var wh:=source*fit()
    return Rect2((size-wh)*.5+pan,wh)

func screen()->Rect2:
    var scale_px:=fit()
    return Rect2(frame().position+selected.position*scale_px,selected.size*scale_px)

func _limit_pan():
    var space:=((source*fit()-size)*.5+Vector2.ONE*22.).max(Vector2.ZERO)
    pan=pan.clamp(-space,space)

func _photo_space(p:Vector2)->Vector2:
    return ((p-frame().position)/fit()).clamp(Vector2.ZERO,source)

func clamp_zoom(scale:float)->float:
    var minimum:=Config.number(SECTION,"min_zoom",1.,.25,12.)
    var maximum:=Config.number(SECTION,"max_zoom",6.,.25,12.)
    return clampf(scale,minimum,maximum) if minimum<=maximum else clampf(scale,1.,6.)

func _apply_zoom_bounds():
    if not photo or action or scrolling:return
    var next:=clamp_zoom(zoom)
    if next==zoom:return
    zoom=next
    _limit_pan()
    _refresh()

func magnify(multiplier:float,at:=Vector2.INF):
    if action!="":return
    if not at.is_finite():at=screen().get_center()
    var focus:=_photo_space(at)
    zoom=clamp_zoom(zoom*multiplier)
    pan=at-size*.5-(focus-.5*source)*fit()
    _limit_pan()
    _refresh()

func aspect(value:float,reset:=false):
    cancel()
    ratio=value
    if reset:selected=Rect2(Vector2.ZERO,source)
    if ratio>0.:
        var wh:=Vector2(ratio,1.)
        var height:=minf(selected.size.x/ratio,selected.size.y)
        if height<MIN_EDGE:
            height=minf(source.x/ratio,source.y)
        wh*=height
        selected=Rect2((selected.get_center()-wh*.5).clamp(Vector2.ZERO,source-wh),wh)
    if reset:home()
    else:_refresh()

func _dots(box:Rect2)->PackedVector2Array:
    var result:=PackedVector2Array()
    for i in (4 if ratio>0. else 8):
        result.append(box.get_center()+.5*box.size*DOTS[i])
    return result

func _draw():
    if not photo or not source.x:return
    var image:=frame()
    draw_texture_rect(photo,image,false)
    var r:=screen()
    var shade:=U.color(&"capture.crop_shade")
    if r.position.y>image.position.y:draw_rect(Rect2(image.position,Vector2(image.size.x,r.position.y-image.position.y)),shade)
    if r.end.y<image.end.y:draw_rect(Rect2(Vector2(image.position.x,r.end.y),Vector2(image.size.x,image.end.y-r.end.y)),shade)
    if r.position.x>image.position.x:draw_rect(Rect2(Vector2(image.position.x,r.position.y),Vector2(r.position.x-image.position.x,r.size.y)),shade)
    if r.end.x<image.end.x:draw_rect(Rect2(Vector2(r.end.x,r.position.y),Vector2(image.end.x-r.end.x,r.size.y)),shade)
    if action and r.size.x>75. and r.size.y>75.:
        for step in [.33333,.66667]:
            var pos:Vector2=r.position+r.size*float(step)
            draw_line(Vector2(pos.x,r.position.y),Vector2(pos.x,r.end.y),U.color(&"capture.crop_grid"),1.)
            draw_line(Vector2(r.position.x,pos.y),Vector2(r.end.x,pos.y),U.color(&"capture.crop_grid"),1.)
    draw_rect(r.grow(1.5),U.color(&"capture.crop_outline"),false,3.,true)
    draw_rect(r,U.color(&"capture.crop_border"),false,2.,true)
    for point in _dots(r):
        draw_circle(point,7.,U.color(&"capture.crop_outline"),true,-1.,true)
        draw_circle(point,4.7,U.color(&"capture.crop_handle"),true,-1.,true)

func _hit(p:Vector2)->int:
    var spots:=_dots(screen())
    var best:=-1
    var distance:=14.*14.
    for i in spots.size():
        var d:=p.distance_squared_to(spots[i])
        if d<distance:
            distance=d
            best=i
    return best

func _begin(p:Vector2):
    initial=selected
    var edge:=_hit(p)
    press=_photo_space(p)
    if edge>=0:
        axis=DOTS[edge]
        anchor=selected.get_center()-selected.size*.5*axis
        action="resize"
    elif not frame().has_point(p):return
    elif screen().has_point(p) and not selected.size.is_equal_approx(source):
        action="move"
    else:
        axis=Vector2.ONE
        anchor=press
        action="draw"
    queue_redraw()

func _move(p:Vector2):
    var delta:=(p-press).round()
    selected.position=(initial.position+delta).clamp(Vector2.ZERO,source-initial.size)

func _resize_to(p:Vector2):
    var diff:=p-anchor
    var next:=initial
    for i in 2:
        if not axis[i]:continue
        next.position[i]=minf(anchor[i],p[i])
        next.size[i]=absf(diff[i])
    if ratio>0.:
        var positive:=Vector2(1. if diff.x>=0. else -1.,1. if diff.y>=0. else -1.)
        var available:=Vector2(source.x-anchor.x if positive.x>0. else anchor.x,source.y-anchor.y if positive.y>0. else anchor.y)
        var height:=minf(maxf(next.size.y,next.size.x/ratio),minf(available.x/ratio,available.y))
        var far:=anchor+positive*Vector2(ratio,1.)*height
        next=Rect2(anchor.min(far),anchor.max(far)-anchor.min(far))
    if next.size.x>=MIN_EDGE and next.size.y>=MIN_EDGE:selected=next

func cancel():
    if action:selected=initial
    action=""
    scrolling=false
    _apply_zoom_bounds()
    _refresh()

func _cursor(p:Vector2):
    var edge:=_hit(p)
    if scrolling:mouse_default_cursor_shape=CURSOR_DRAG
    elif edge>=0:mouse_default_cursor_shape=CURSORS[edge]
    elif screen().has_point(p) and not selected.size.is_equal_approx(source):mouse_default_cursor_shape=CURSOR_MOVE
    else:mouse_default_cursor_shape=CURSOR_CROSS if frame().has_point(p) else CURSOR_ARROW

func _gui_input(event:InputEvent):
    if event is InputEventMouseButton:
        match event.button_index:
            MOUSE_BUTTON_MIDDLE:
                scrolling=event.pressed and zoom>1. and not action
                if not scrolling:_apply_zoom_bounds()
            MOUSE_BUTTON_RIGHT:
                if event.pressed:cancel()
            MOUSE_BUTTON_LEFT:
                if scrolling:return
                if event.pressed:
                    if event.double_click:aspect(0.,true)
                    else:_begin(event.position)
                else:
                    action=""
                    _apply_zoom_bounds()
                    _refresh()
            MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN:
                if event.pressed:
                    var factor:=Config.number(SECTION,"wheel_zoom_factor",1.24,1.01,3.)
                    magnify(factor if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1./factor,event.position)
        _cursor(event.position)
        accept_event()
    elif event is InputEventMouseMotion:
        if scrolling:
            pan+=event.relative
            _limit_pan()
            queue_redraw()
        elif action!="":
            var at:=_photo_space(event.position)
            if action=="move":_move(at)
            else:_resize_to(at)
            _refresh()
        _cursor(event.position)

func nudge(direction:Vector2,resize:bool):
    if action or scrolling:return
    if resize:
        anchor=selected.position
        axis=Vector2.ONE
        initial=selected
        var delta:=direction
        if ratio>0.:
            var amount:=direction.y if direction.y else direction.x/ratio
            delta=Vector2(ratio,1.)*amount
        var dest:Vector2=selected.end+delta
        if dest.x>anchor.x and dest.y>anchor.y:_resize_to(dest.min(source))
    else:selected.position=(selected.position+direction).clamp(Vector2.ZERO,source-selected.size)
    _refresh()

