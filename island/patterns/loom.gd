extends Control
## A maple hoop with a recessed rim, four brass pegs and running stitches.
const U := preload("res://ui/paint.gd")
const SIDE = 672


func _init() -> void:
    custom_minimum_size = Vector2.ONE * SIDE
    size_flags_horizontal = U.MID
    size_flags_vertical = U.MID
    mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
    var frame := Rect2(Vector2.ZERO,size)
    draw_style_box(U.plate(Color("a6633c"),26,0,0,6), frame)
    draw_style_box(U.plate(Color("e6a261"),24,0,0,0,Color("cf8248"),2),frame.grow(-1.))
    draw_style_box(U.plate(Color("f4c17d"),22,0,0,0,Color("ffdda1"),2),frame.grow(-4.))
    draw_style_box(U.plate(Color("aa5f36"),9),frame.grow(-18.))
    draw_style_box(U.plate(Color("865039"),7),frame.grow(-21.))
    for y in [12., size.y-12.]:
        for i in 47:
            var p := 32.+float(i)*13.
            draw_line(Vector2(p,y),Vector2(p+7.,y),Color("c57845"),2.,true)
            draw_line(Vector2(y,p),Vector2(y,p+7.),Color("c57845"),2.,true)
        for x in [13.,size.x-13.]:
            var point := Vector2(x,y)
            draw_circle(point+Vector2.DOWN*2.,5.,Color("b0673a"),true,-1.,true)
            draw_circle(point,5.,Color("e28c2c"),true,-1.,true)
            draw_circle(point-Vector2.DOWN,4.,Color("ffda64"),true,-1.,true)
            draw_circle(point-Vector2.ONE*1.4,2.,Color("ffffcb"),true,-1.,true)
