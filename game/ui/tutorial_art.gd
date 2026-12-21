extends RefCounted
## The offline preview reads these same vector layers. Keep the motion separate
## so a real press, drag or pointer hover can take over the demonstration.
const U := preload("res://ui/paint.gd")
const MOUSE := """
<svg xmlns="http://www.w3.org/2000/svg" width="80" height="100" viewBox="0 0 80 100">
<defs>
<linearGradient id="porcelain" x2=".3" y2="1"><stop stop-color="{highlight}"/><stop offset=".6" stop-color="{mouse_background}"/><stop offset="1" stop-color="{mouse_shade}"/></linearGradient>
<linearGradient id="lit" x2=".3" y2="1"><stop stop-color="{pointer}"/><stop offset=".6" stop-color="{enamel}"/><stop offset="1" stop-color="{enamel_edge}"/></linearGradient>
</defs>
<g stroke-linejoin="round" stroke-linecap="round">
<path fill="{mouse_detail}" d="M3 50C3 15 16 2 40 2S77 15 77 50V59C77 84 64 98 40 98S3 84 3 59Z"/>
<path fill="url(#porcelain)" d="M7 48C7 18 18 6 40 6S73 18 73 48V56C73 79 61 91 40 91S7 79 7 56Z"/>
<path fill="url(#{left})" stroke="{mouse_detail}" stroke-width="2.6" d="M6 44Q6 4 40 4V41Q20 41 6 44Z"/>
<path fill="url(#{right})" stroke="{mouse_detail}" stroke-width="2.6" d="M74 44Q74 4 40 4V41Q60 41 74 44Z"/>
<path d="M10 33Q13 11 34 8M46 8Q64 10 68 26M11 49Q40 44 69 49" fill="none" stroke="{highlight}" stroke-opacity=".7" stroke-width="3"/>
<rect x="33" y="12" width="14" height="25" rx="6" fill="{mouse_detail}"/>
<rect x="35.5" y="14" width="9" height="20" rx="4" fill="{wheel}"/>
<path stroke="{highlight}" stroke-opacity=".65" stroke-width="1.6" d="M38 18H42M38 22H42M38 26H42"/>
</g></svg>
"""
const PIN := """
<svg xmlns="http://www.w3.org/2000/svg" width="100" height="160" viewBox="0 0 100 160">
<defs>
<linearGradient id="sun" x2=".2" y2="1"><stop stop-color="{pointer}"/><stop offset=".45" stop-color="{enamel}"/><stop offset="1" stop-color="{enamel_edge}"/></linearGradient>
<linearGradient id="bay" x2=".1" y2="1"><stop stop-color="{inlay}"/><stop offset="1" stop-color="{hint_background}"/></linearGradient>
</defs>
<g stroke-linecap="round">
<path d="M50 16L51 5M25 24L18 15M75 24L83 15" fill="none" stroke="{enamel_edge}" stroke-width="11"/>
<path d="M50 15L51 5M25 23L18 14M75 23L83 14" fill="none" stroke="{mouse_background}" stroke-width="8"/>
<path fill="url(#sun)" stroke="{enamel_edge}" stroke-width="2" d="M50 32A46 46 0 0 1 87 106L57 147Q50 157 43 147L13 106A46 46 0 0 1 50 32Z"/>
<path d="M11 70Q18 34 55 36" fill="none" stroke="{highlight}" stroke-width="4" stroke-opacity=".75"/>
<circle cx="50" cy="79" r="35" fill="{pointer}"/>
<circle cx="50" cy="77" r="34" fill="url(#bay)" stroke="{inlay_edge}" stroke-width="2"/>
<g fill="{mouse_background}" stroke="{inlay_edge}" stroke-width=".9">
<path transform="rotate(-10 38 82)" d="M30 87C28 76 27 65 36 65Q49 65 44 87ZM31 89H44C46 101 31 103 31 89Z"/>
<path transform="rotate(12 61 74)" d="M54 79C49 57 57 55 62 55Q73 56 68 79ZM54 81H68C68 94 52 94 54 81Z"/>
</g></g></svg>
"""
const ARROW := """
<svg xmlns="http://www.w3.org/2000/svg" width="48" height="44" viewBox="0 0 48 44">
<path fill="{arrow_outline}" d="M8 10H21V7Q21 -3 30 2L45 16Q51 22 45 28L30 42Q21 47 21 36V33H8Q1 33 1 26V17Q1 10 8 10Z"/>
<path fill="{enamel_edge}" d="M8 13H24V7Q24 2 29 5L43 18Q47 22 43 26L29 38Q24 42 24 36V29H8Q4 29 4 25V17Q4 13 8 13Z"/>
<path fill="{pointer}" d="M8 13H24V7Q24 2 29 5L43 18Q46 21 43 23L29 35Q24 39 24 33V26H8Q4 26 4 22V17Q4 13 8 13Z"/>
<path d="M9 15H26V8" fill="none" stroke="{highlight}" stroke-width="2.4" stroke-linecap="round" opacity=".7"/></svg>
"""
const PRINT := """
<svg xmlns="http://www.w3.org/2000/svg" width="14" height="26">
<path fill="{enamel_edge}" d="M2 17C-2 10 0 2 7 2S15 10 12 17ZM2 19H12C13 28 1 28 2 19Z"/>
<path fill="{mouse_background}" d="M2 15C-2 8 0 0 7 0S15 8 12 15ZM2 17H12C13 26 1 26 2 17Z"/></svg>
"""

var mouse := {}
var pin: Texture2D
var arrow: Texture2D
var boot: Texture2D


func refresh() -> void:
    var colors := {}
    for role in ["mouse_background","mouse_detail","mouse_shade","highlight","pointer",
            "arrow_outline","enamel","enamel_edge","inlay","inlay_edge","hint_background"]:
        colors[role] = U.svg_color(StringName("tutorial."+role))
    pin = _render(PIN,colors)
    arrow = _render(ARROW,colors)
    boot = _render(PRINT,colors)
    for name in ["walk","orbit","zoom"]:
        colors.left = "lit" if name == "walk" else "porcelain"
        colors.right = "lit" if name == "orbit" else "porcelain"
        colors.wheel = colors.enamel if name == "zoom" else colors.inlay
        mouse[name] = _render(MOUSE,colors)


func _render(art: String, colors: Dictionary) -> Texture2D:
    var image := Image.new()
    image.load_svg_from_string(art.format(colors),3.)
    return ImageTexture.create_from_image(image)


func gesture(canvas: Control, kind: String, phase: float, drag: float) -> void:
    var center := canvas.size*.5
    var wave := 0. if U.reduced_motion else sin(phase*3.)
    var offset := 0.
    var angle := 0.
    var cream := U.color(&"tutorial.key_hint")
    var ink := U.color(&"tutorial.mouse_detail")
    var gold := U.color(&"tutorial.pointer")
    if kind == "orbit":
        offset = 56. * (drag if is_finite(drag) else wave)
        for i in range(-7,8):
            canvas.draw_circle(center+Vector2(i*14.,0),3.4,cream,true,-1.,true)
        for side in [-1,1]:
            canvas.draw_set_transform(center + Vector2(side*(center.x-25.+wave*2.),0),0. if side==1 else PI)
            canvas.draw_texture_rect(arrow,Rect2(-22,-20,44,40),false)
            if not U.reduced_motion:
                for i in [1,2]:
                    var tail := Vector2(offset+side*i*15.,0)
                    canvas.draw_set_transform(center+tail,0.)
                    canvas.draw_texture_rect(mouse[kind],Rect2(-32,-40,64,80),false,Color(1,1,1,.24/i))
        angle = offset*.002
    elif kind == "zoom":
        for side in [-1,1]:
            canvas.draw_set_transform(center+Vector2(side*74.,side*(8.+wave*5.)),side*PI*.5)
            canvas.draw_texture_rect(arrow,Rect2(-20,-18,40,36),false)
    elif kind == "walk":
        offset = -62.
        for i in 4:
            canvas.draw_set_transform(center+Vector2(-10+18*i,6 if i%2 else -2),PI*.5)
            canvas.draw_texture_rect(boot,Rect2(-5,-8,10,16),false)
        canvas.draw_set_transform(center+Vector2(87,-wave*3.),0.)
        canvas.draw_texture_rect(pin,Rect2(-25,-40,50,80),false)
    var pos := center+Vector2(offset,0)
    var press := 1.-.065*maxf(0.,wave) if kind == "walk" else 1.
    canvas.draw_set_transform(pos,angle,Vector2.ONE*press)
    canvas.draw_texture_rect(mouse[kind],Rect2(-34,-38,68,85),false,Color(ink,.36))
    canvas.draw_texture_rect(mouse[kind],Rect2(-34,-43,68,85),false)
    if kind == "zoom":
        canvas.draw_circle(Vector2(0,-22+wave*6.),3.5,gold,true,-1.,true)
    else:
        var at := Vector2(-16 if kind=="walk" else 16,-22)
        var strength := 1. if is_finite(drag) or U.reduced_motion else (wave+1.)*.5
        canvas.draw_arc(at,6.+5.*strength,0,TAU,24,Color(cream,1.-strength*.65),2.,true)
        canvas.draw_circle(at,3.5,cream,true,-1.,true)
    canvas.draw_set_transform(Vector2.ZERO)


func marker(canvas: Control, origin: Vector2, point: Vector2, pulse: float, hovered: bool, walking: bool) -> void:
    var line := point-origin
    var length := line.length()
    var along := line.normalized()
    var count := maxi(0,floori((length-80.)/25.))
    for i in count:
        var offset := along.orthogonal()*(-5. if i%2 else 5.)
        var step := origin+along*(36.+25.*i)+offset
        canvas.draw_set_transform(step,along.angle()+PI*.5)
        canvas.draw_texture_rect(boot,Rect2(-6,-10,12,20),false)
    var cream := U.color(&"tutorial.ground_outline")
    var wash := U.color(&"tutorial.ground_fill")
    var scale := 1.13 if hovered else 1.
    canvas.draw_set_transform(point,0.,Vector2(1.,.48)*scale)
    canvas.draw_circle(Vector2.ZERO,53.,wash,true,-1.,true)
    for radius in [43.,56.+pulse*8.]:
        canvas.draw_arc(Vector2.ZERO,radius,0,TAU,64,wash,15.,true)
        canvas.draw_arc(Vector2.ZERO,radius,0,TAU,64,cream,4.,true)
    canvas.draw_circle(Vector2.ZERO,21.-pulse*4.,Color(U.color(&"tutorial.mouse_detail"),.24),true,-1.,true)
    if not walking or length > 95.:
        canvas.draw_set_transform(point-Vector2(0.,pulse*6.),0.,Vector2.ONE*scale)
        canvas.draw_texture_rect(pin,Rect2(-37,-118,74,118),false)
    canvas.draw_set_transform(Vector2.ZERO)
