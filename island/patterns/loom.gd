extends Control
## A maple hoop with a recessed rim, four brass pegs and running stitches.
const U := preload("res://ui/paint.gd")
const SIDE = 672


func _init() -> void:
    custom_minimum_size = Vector2.ONE * SIDE
    size_flags_horizontal = U.MID
    size_flags_vertical = U.MID
    mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
    U.watch_draw(self)


func _draw() -> void:
    var frame := Rect2(Vector2.ZERO,size)
    draw_style_box(U.plate(&"patterns.loom_base",U.R_GROUP,0,0,6,U.CLEAR,0,false), frame)
    draw_style_box(U.plate(&"patterns.loom_outer_wood",U.R_GROUP,0,0,0,&"patterns.loom_outer_border",U.FOCUS,false),frame.grow(-1.))
    draw_style_box(U.plate(&"patterns.loom_inner_wood",U.R_CARD,0,0,0,&"patterns.loom_inner_border",U.FOCUS,false),frame.grow(-4.))
    draw_style_box(U.plate(&"patterns.loom_trim",U.R_CHIP,0,0,0,U.CLEAR,0,false),frame.grow(-18.))
    draw_style_box(U.plate(&"patterns.loom_well",U.R_CHIP,0,0,0,U.CLEAR,0,false),frame.grow(-21.))
    for y in [12., size.y-12.]:
        for i in 47:
            var p := 32.+float(i)*13.
            draw_line(Vector2(p,y),Vector2(p+7.,y),U.color(&"patterns.loom_joint"),2.,true)
            draw_line(Vector2(y,p),Vector2(y,p+7.),U.color(&"patterns.loom_joint"),2.,true)
        for x in [13.,size.x-13.]:
            var point := Vector2(x,y)
            draw_circle(point+Vector2.DOWN*2.,5.,U.color(&"patterns.loom_peg_shadow"),true,-1.,true)
            draw_circle(point,5.,U.color(&"patterns.loom_peg_rim"),true,-1.,true)
            draw_circle(point-Vector2.DOWN,4.,U.color(&"patterns.loom_peg_face"),true,-1.,true)
            draw_circle(point-Vector2.ONE*1.4,2.,U.color(&"patterns.loom_peg_shine"),true,-1.,true)
