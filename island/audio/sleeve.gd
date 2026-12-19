extends Control
## The illustrated cover slides over a grooved disc. Artwork is local to the
## player and uses the same strong silhouettes as the little phone button.
const U=preload("res://ui/paint.gd")
const Config=preload("res://config/game_config.gd")
var jacket:Panel
var image:TextureRect
var playing:=false
var angle:=0.
var elapsed:=0.
var _station := "island"
var _spin_speed:=.92
var _frame_interval:=.033
var _slide:Tween

func _init():
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    custom_minimum_size=Vector2(356.,278.)
    size_flags_horizontal=Control.SIZE_SHRINK_CENTER

func _ready():
    jacket=U.panel(self,U.WHITE,U.R_SMALL)
    jacket.size=Vector2(262.,262.)
    jacket.position=Vector2(10,7)
    jacket.clip_children=CanvasItem.CLIP_CHILDREN_ONLY
    image=U.texture(jacket,null,262.)
    U.fill(image)
    _apply_config()
    Config.watch(self,["audio.radio"],_apply_config)
    U.watch_draw(self)

func _apply_config() -> void:
    _spin_speed=Config.number("audio.radio","sleeve_spin_radians_per_second",.92,0.,8.)
    _frame_interval=Config.number("audio.radio","sleeve_frame_interval_seconds",.033,.01,.12)

func display(tex:Texture2D,station:String):
    image.texture=tex
    _station=station
    queue_redraw()
    if _slide: _slide.kill()
    _slide=create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
    jacket.position.x=37.
    _slide.tween_property(jacket,"position:x",10.,Config.number("audio.radio","sleeve_slide_seconds",.34,0.,3.))

func _process(dt:float):
    if not playing:return
    elapsed+=dt
    if elapsed>_frame_interval:
        angle=fmod(angle+elapsed*_spin_speed,TAU)
        elapsed=0.
        queue_redraw()

func _draw():
    var center:=Vector2(222.,138.)
    var groove:=U.color(&"media.sleeve_groove")
    var reflection:=U.color(&"media.sleeve_reflection")
    var arcs:=U.color(&"media.sleeve_label_detail")
    var label:=StringName("media.station_" + _station)
    var ring:=StringName(String(label) + "_ring")
    draw_circle(center,126.,U.color(&"media.sleeve_vinyl"),true,-1.,true)
    for i in range(47,126,4):
        var width=1.4 if i%3 else 2.2
        draw_arc(center,i,0,TAU,96,groove,width,true)
        for q in [1.1,-1.1]:
            draw_arc(center,i,q-.20,q+.20,24,reflection,width+.8,true)
    draw_circle(center,61.,U.color(label),true,-1.,true)
    draw_arc(center,56.,0,TAU,80,U.color(ring),1.75,true)
    for j in 6:
        var phase=angle+j*TAU/6.
        draw_arc(center,52.,phase,phase+.47,11,arcs,2.,true)
    draw_style_box(U.plate(&"media.sleeve_shadow",U.R_SMALL,0,0,0,U.CLEAR,0,false),Rect2(10,9,264,263))

