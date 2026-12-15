extends Control
## The illustrated cover slides over a grooved disc. Artwork is local to the
## player and uses the same strong silhouettes as the little phone button.
const U=preload("res://ui/paint.gd")
var jacket:Panel
var image:TextureRect
var playing:=false
var angle:=0.
var elapsed:=0.
var tint:=U.SUN

func _init():
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    custom_minimum_size=Vector2(356.,278.)
    size_flags_horizontal=Control.SIZE_SHRINK_CENTER

func _ready():
    jacket=U.panel(self,U.WHITE,13,0)
    jacket.size=Vector2(262.,262.)
    jacket.position=Vector2(10,7)
    jacket.clip_children=CanvasItem.CLIP_CHILDREN_ONLY
    image=U.texture(jacket,null,262.)
    U.fill(image)

func display(tex:Texture2D,accent:Color):
    image.texture=tex
    tint=accent
    queue_redraw()
    var enter=create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
    jacket.position.x=37.
    enter.tween_property(jacket,"position:x",10.,.34)

func _process(dt:float):
    if not playing:return
    elapsed+=dt
    if elapsed>.033:
        angle=fmod(angle+elapsed*.92,TAU)
        elapsed=0.
        queue_redraw()

func _draw():
    var center:=Vector2(222.,138.)
    draw_circle(center+Vector2(0,6),126.,Color("09161744"),true,-1.,true)
    draw_circle(center,126.,Color("131e28"),true,-1.,true)
    for i in range(47,126,4):
        var width=1.4 if i%3 else 2.2
        draw_arc(center,i,0,TAU,96,Color("324651"),width,true)
        for q in [1.1,-1.1]:
            draw_arc(center,i,q-.20,q+.20,24,Color("a8c3bd35"),width+.8,true)
    draw_circle(center,61.,tint,true,-1.,true)
    var c=(tint.darkened(.4))
    draw_arc(center,56.,0,TAU,80,c,1.75,true)
    for j in 6:
        var phase=angle+j*TAU/6.
        draw_arc(center,52.,phase,phase+.47,11,Color("133a42a8"),2.,true)
    draw_style_box(U.plate(Color("07171c40"),14),Rect2(12,12,264,264))
    draw_style_box(U.plate(Color("121921"),14),Rect2(10,9,264,263))

