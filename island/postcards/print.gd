extends Control
## The postcard front. Draw at print resolution once, then scale the result
## for display. All crop and illustration coordinates are in these pixels.
const U=preload("res://ui/paint.gd")
const Stamps=preload("res://postcards/stamps.gd")
const SIZE=Vector2(1500,1000)
const PHOTO=Rect2(55,54,1390,702)
const PAPER=[Color("fff7e6"),Color("fff3df"),Color("faf6ea")]
const PEN=[Color("154b49"),Color("763431"),Color("27365a")]
const INK=[Color("196e69"),Color("ad443b"),Color("3e5481")]
const GOLD=[Color("d49a42"),Color("d38343"),Color("c59652")]

static var _stock:Texture2D
static var _serif:Font
static var _letters:Font
var _photo:Texture2D
var _caption:=""
var _corner:=""
var _date:=""
var _finish:=0
var _focus:=Vector2(.5,.5)

func _init():
    size=SIZE
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    texture_repeat=CanvasItem.TEXTURE_REPEAT_ENABLED

func design(photo:Texture2D,caption:String,corner:String,date:String,finish:int,focus:Vector2=Vector2(.5,.5))->void:
    _photo=photo
    _caption=_single(caption)
    _corner=_single(corner)
    _date=_single(date).to_upper()
    _finish=clampi(finish,0,2)
    _focus=focus.clamp(Vector2.ZERO,Vector2.ONE) if focus.is_finite() else Vector2(.5,.5)
    queue_redraw()

func photo_area()->Rect2:
    return PHOTO

static func _single(value:String)->String:
    return value.replace("\n"," ").replace("\r"," ").replace("\t"," ").strip_edges()

func _draw()->void:
    var ink:Color=INK[_finish]
    var gold:Color=GOLD[_finish]
    draw_rect(Rect2(Vector2.ZERO,SIZE),PAPER[_finish])
    if not _stock:_stock=_fibres()
    draw_texture_rect(_stock,Rect2(Vector2.ZERO,SIZE),true)
    _border(ink,gold)
    _picture(ink)
    _title(ink,gold)
    _stamp()
    _postmark(ink)

func _picture(ink:Color)->void:
    # The alignment specifies travel across the surplus source pixels.
    # Never stretch the photo, sample it from disk or alter its colour.
    draw_rect(PHOTO.grow(6.),Color(ink,.39),false,1.8,true)
    draw_rect(PHOTO.grow(1.),Color(ink,.68))
    if not _photo or _photo.get_width()<1 or _photo.get_height()<1:
        draw_rect(PHOTO,ink.lightened(.75))
        return
    var source:=_photo.get_size()
    var factor:=maxf(PHOTO.size.x/source.x,PHOTO.size.y/source.y)
    var span:=PHOTO.size/factor
    var start:=(source-span)*_focus
    draw_texture_rect_region(_photo,PHOTO,Rect2(start,span))

func _border(ink:Color,gold:Color)->void:
    var frame:=Rect2(23.,23.,1454.,954.)
    draw_rect(frame,Color(ink,.65),false,2.,true)
    draw_rect(frame.grow(-6.),Color(gold,.58),false,1.,true)
    for x in [26.,1474.]:
        for y in [26.,974.]:
            var p:=Vector2(x,y)
            draw_circle(p,13.,PAPER[_finish],true,-1.,true)
            _star(p,11.,ink)

func _star(p:Vector2,r:float,tint:Color)->void:
    var vertices:=PackedVector2Array()
    for i in 8:
        vertices.append(p+Vector2.from_angle(i*PI*.25)*r*(.33 if i%2 else 1.))
    draw_colored_polygon(vertices,tint)
    draw_polyline(vertices+PackedVector2Array([vertices[0]]),tint,1.,true)

static func _heading()->Font:
    if not _serif:
        var face:=SystemFont.new()
        face.font_names=PackedStringArray(["Georgia","Palatino Linotype","Cambria","Times New Roman","Noto Serif","DejaVu Serif"])
        face.font_italic=true
        face.fallbacks=[U.font(760)]
        _serif=face
    return _serif

static func _caps()->Font:
    if not _letters:
        var body:=U.font(735).duplicate() as FontVariation
        body.spacing_glyph=2
        _letters=body
    return _letters

# Fit using the shaped width. TextLine handles BiDi, script fallbacks and
# ellipsizing without splitting a combining character or emoji sequence.
func _line(value:String,face:Font,box:Rect2,high:int,low:int,tint:Color)->float:
    if value.is_empty():return 0.
    while low<high:
        var step:=(high+low+1)/2
        if face.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,step).x<=box.size.x:low=step
        else:high=step-1
    var line:=TextLine.new()
    line.add_string(value,face,low)
    line.width=box.size.x
    line.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    var extent:=line.get_size()
    line.draw(get_canvas_item(),box.position+Vector2(0.,roundf((box.size.y-extent.y)*.5)),tint)
    return minf(box.size.x,extent.x)

func _title(ink:Color,gold:Color)->void:
    var title:=_caption if _caption else "Puffin Bay"
    _line(title,_heading(),Rect2(69,767,904,121),86,37,PEN[_finish])
    var y:=921.
    _star(Vector2(87.,y),18.,gold)
    var start:=123.
    if _date:
        start+=_line(_date,_caps(),Rect2(start,y-29.,369,58),33,27,ink)
    if _corner:
        if _date:
            draw_circle(Vector2(start+26.,y),5.,gold,true,-1.,true)
            start+=52.
        start+=_line(_corner,U.font(780),Rect2(start,y-29.,964.-start,58),37,30,ink)
    if start<885.:
        draw_line(Vector2(start+25.,y),Vector2(955.,y),Color(ink,.36),2.,true)
        draw_circle(Vector2(955.,y),3.,ink,true,-1.,true)

func _stamp()->void:
    var engraving:=Stamps.texture(_finish)
    if not engraving:return
    var box:=Rect2(-120,-144,240,288)
    draw_set_transform(Vector2(1321,803),.093)
    for d in [6.,4.,2.]:
        draw_texture_rect(engraving,Rect2(box.position+Vector2(1.,d),box.size),false,Color(.21,.12,.035,.1))
    draw_texture_rect(engraving,box,false)
    var label:="PUFFIN BAY"
    var face:=U.font(960)
    var w:=face.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,24).x
    draw_string(face,Vector2(-w*.5,113.),label,HORIZONTAL_ALIGNMENT_LEFT,-1,24,Color("fff3cf"))
    draw_texture_rect(_stock,Rect2(-106,-130,212,260),true)
    draw_set_transform(Vector2.ZERO,0.)

func _postmark(ink:Color)->void:
    var centre:=Vector2(1103,861)
    var turn:=-.135
    var wash:Color=PAPER[_finish].lerp(ink,.81)
    draw_set_transform(centre,turn)
    for i in 4:
        var points:=PackedVector2Array()
        var colours:=PackedColorArray()
        for n in 51:
            var x:=95.+2.25*n
            points.append(Vector2(x,float(i)*14.-13.+6.*sin(float(n)*.187)))
            colours.append(Color(ink,lerpf(.71,.24,float(n)/50.)))
        draw_polyline_colors(points,colours,3.5,true)
    draw_arc(Vector2.ZERO,85.,0.,TAU,96,wash,4.,true)
    draw_arc(Vector2.ZERO,78.,0.,TAU,96,wash,1.8,true)
    draw_arc(Vector2.ZERO,48.,PI+.32,TAU-.32,56,wash,2.,true)
    _star(Vector2(-62.,7.),7.5,wash)
    _star(Vector2(62.,7.),7.5,wash)
    draw_circle(Vector2(0,-26),8.,wash,false,4.6,true)
    draw_line(Vector2(0,-18),Vector2(0,29),wash,5.8,true)
    draw_line(Vector2(-20,-10),Vector2(20,-10),wash,5.2,true)
    draw_arc(Vector2(0,-7),36.,.38,PI-.38,42,wash,5.2,true)
    for side in [-1.,1.]:
        draw_colored_polygon(PackedVector2Array([Vector2(36*side,-6),Vector2(22*side,8),Vector2(40*side,13)]),wash)
    for i in 2:
        var wave:=PackedVector2Array()
        for n in 41:
            var x:=(n-20)*(1.8 if i else 2.36)
            wave.append(Vector2(x,43.+12.*i-3.7*cos(x*.2)))
        draw_polyline(wave,wash,3.9,true)
    var letters:="ISLAND POST"
    var face:=U.font(930)
    var widths:=PackedFloat32Array()
    var span:=0.
    for i in letters.length():
        var width:=face.get_string_size(letters[i],HORIZONTAL_ALIGNMENT_LEFT,-1,20).x+2.
        span+=width
        widths.append(width)
    var arc:=-span*.5
    for i in letters.length():
        var a:=turn-PI*.5+(arc+widths[i]*.5)/61.
        var offset:=Vector2.from_angle(a)*54.
        draw_set_transform(centre+offset,a+PI*.5)
        draw_string(face,Vector2(1.-widths[i]*.5,0),letters[i],HORIZONTAL_ALIGNMENT_LEFT,-1,20,wash)
        arc+=widths[i]
    draw_set_transform(Vector2.ZERO,0.)

# A small, deterministic tile of soft flecks and short paper fibres. It is
# behind the photograph and reused for every print and every preview.
static func _fibres()->Texture2D:
    var rng:=RandomNumberGenerator.new()
    rng.seed=43718
    var tile:=Image.create(256,256,false,Image.FORMAT_RGBA8)
    for y in 256:
        for x in 256:
            var dye:=Color("894522") if rng.randf()<.45 else Color("fffffb")
            dye.a=rng.randf_range(.003,.061)
            tile.set_pixel(x,y,dye)
    for fibre in 410:
        var p:=Vector2(rng.randi_range(0,255),rng.randi_range(0,255))
        var dir:=Vector2.from_angle(rng.randf()*TAU)
        var dye:=Color("a27a4811") if rng.randf()<.57 else Color("ffffff75")
        for i in rng.randi_range(3,17):
            tile.set_pixel(posmod(roundi(p.x),256),posmod(roundi(p.y),256),dye)
            p+=dir
    return ImageTexture.create_from_image(tile)
