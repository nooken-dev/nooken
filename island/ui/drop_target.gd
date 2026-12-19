extends Control
## Four small rounded corners identify the exact receiver. They remain
## outside the picture/monitor and don't obscure what is currently in it.
const U := preload("res://ui/paint.gd")
var region:=Rect2()
var timer:=0.

func _ready():
    mouse_filter=MOUSE_FILTER_IGNORE
    set_process(false)
    U.watch_draw(self)

func track(rect:Rect2):
    if region==rect:return
    if not region.has_area() or region.get_center().distance_to(rect.get_center())>32.:
        timer=.14
        set_process(true)
    region=rect
    queue_redraw()

func _process(dt:float):
    timer=maxf(0.,timer-dt)
    if not timer:set_process(false)
    queue_redraw()

func _draw():
    if not region.has_area():return
    var frame:=region.grow(6.*pow(timer/.14,2.))
    var radius:=clampf(frame.size[frame.size.min_axis_index()]*.14,7.,14.)
    var half:=frame.size*.5
    var run:=minf(half[half.min_axis_index()]-.5*radius,1.5*radius)
    for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
        var pivot:Vector2=frame.get_center()+(half-Vector2.ONE*radius)*corner
        var stroke:=PackedVector2Array()
        stroke.append(pivot+Vector2(radius,-run)*corner)
        for i in 13:stroke.append(pivot+Vector2.RIGHT.rotated(i*PI/24.)*radius*corner)
        stroke.append(pivot+Vector2(-run,radius)*corner)
        for pass_id in 2:
            var ink:=U.color(&"drop_target.outline" if not pass_id else &"drop_target.highlight")
            var width:=8. if not pass_id else 4.
            draw_polyline(stroke,ink,width,true)
            draw_circle(stroke[0],.5*width,ink,true,-1.,true)
            draw_circle(stroke[-1],.5*width,ink,true,-1.,true)

