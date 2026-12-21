extends "res://plugins/external/office/solids.gd"
## A single, deterministic exterior mesh. Dimensions are in metres relative
## to Reception. The Studio reuses it one storey lower, including the harbour.
const STREET := -26.
const SEA := STREET - 1.5
# Material numbers are read by skyline.gdshader. Solids writes them into UV.
const CONCRETE := Vector2(8,0)
const ROAD := Vector2(9,0)
const ROOF := Vector2(10,0)
const CANOPY := Vector2(11,0)
const BEACON := Vector2(12,0)
const BRIDGE := Vector2(13,0)
const WATER := Vector2(14,0)
const RAIL := Vector2(15,0)
const GLASS := Vector2(16,0)
const TRUNK := Vector2(17,0)
const MARQUEE := Vector2(18,0)
const PARK := Vector2(19,0)
const COPPER := Vector2(20,0)
const TILE := Vector2(21,0)
const LIMESTONE := Vector2(22,0)

static var _district: ArrayMesh
var _rng := RandomNumberGenerator.new()


func district() -> ArrayMesh:
    if _district: return _district
    _rng.seed = 7422
    box(0., SEA - .16, 0., 325., .32, 325., WATER, 0.)
    _quays()
    _neighbourhood()
    _skyline()
    _crossing()
    _district = finish()
    return _district


func _quays() -> void:
    # A central waterfront block with a ring road and a promenade on the edge.
    box(0., STREET - .95, 0., 84., 1.8, 76., ROAD, 0.)
    box(0., STREET - .2, 0., 41., .4, 33., CONCRETE, 0.)
    _block(0., 0., 32.1, 24.1, STREET, -.43, Vector2(2,32))
    for i in 7:
        box(0., -3.6 * (i+1), 0., 32.4, .24, 24.4, ROOF, 0.)
    for side in [-1,1]:
        box(0., STREET, 37.1 * side, 84., .42, 1.8, CONCRETE, 0.)
        box(41.1 * side, STREET, 0., 1.8, .42, 74., CONCRETE, 0.)
        for i in range(-36,37,4):
            _tree(i, 36.45 * side)
            if abs(i) < 35: _tree(40.45 * side, i)
    # Breakwaters across the channel. Leave open water between the headlands.
    for side in [-1,1]:
        box(0., STREET - 1., side * 89., 218., 2., 61., CONCRETE, 0.)
        box(side * 88., STREET - 1.1, 0., 52., 2., 117., CONCRETE, 0.)
        for i in range(-60,61,4):
            _tree(i, 59.35 * side)
            if abs(i) < 58: _tree(62.9 * side, i)


func _tree(x: float, z: float) -> void:
    var y := STREET + _rng.randf_range(1.22,2.16)
    box(x, STREET + .8, z, .2, 1.6, .2, TRUNK, 0.)
    turned(x,y,z,[.5,0., .98,.37, .79,1.14, .28,1.61], CANOPY, 1., 7)


func _neighbourhood() -> void:
    for side: int in [-1,1]:
        for i in range(-3,4):
            var x := i * 10.8
            var z := side * 30.
            box(x,STREET,z,10.2,.33,11.8,CONCRETE,0.)
            if i == 0 or (i == -2 and side == -1):
                _garden(x,z)
            else:
                _tower(x,z,8.9,8.4,_rng.randf_range(-16.,-6.4),true)
        for i in range(-2,3):
            var x := 32. * side
            var z := i * 9.55
            box(x,STREET,z,12.7,.34,9.,CONCRETE,0.)
            if i == 1: _garden(x,z)
            else: _tower(x,z,9.,7.8,_rng.randf_range(-15.,-5.8),true)
    # Roof detail on the ferry pier and its striped light.
    box(-16., STREET - 1., -40.8, 12., 2., 6.6, ROOF, 0.)
    for i in 3:
        box(-16.,STREET+.58,-39.7-i*1.4,9.,1.1,1.11,MARQUEE if i==1 else CONCRETE,0.)
    for i in 5:
        turned(-11.,STREET + i*.86,-43.,[.68,.0,.66,.86],BRIDGE if i%2 else CONCRETE,1.,10)
    turned(-11.,STREET+4.3,-43.,[.91,0.,.91,.23,.58,.26,.58,1.1,.93,1.12,.03,1.81],RAIL,1.,10)


func _garden(x: float, z: float) -> void:
    box(x,STREET+.15,z,9.8,.19,8.9,PARK,0.)
    box(x,STREET+.25,z,9.8,.04,1.36,CONCRETE,0.)
    box(x,STREET+.26,z,1.4,.04,8.9,CONCRETE,0.)
    for s in [-1,1]:
        for t in [-1,1]:
            _tree(x+s*3.,z+t*3.)
            _tree(x+s*1.8,z+t*2.)
    turned(x,STREET+.28,z,[1.61,0.,1.61,.33,1.3,.33],CONCRETE,1.,14)
    turned(x,STREET+.6,z,[1.24,0.,1.24,.08],GLASS,1.,14)


func _skyline() -> void:
    for ring in 4:
        var radius := 65. + 13. * ring
        for i in range(-5-ring,6+ring):
            var along := i * 11.6
            for edge in 4:
                if absf(along) > radius - 6. or Vector2(radius,along).length() > 117.: continue
                var x := along if edge < 2 else radius
                var z := radius if edge < 2 else along
                if edge == 0: z = -z
                if edge == 3: x = -x
                var h := _rng.randf_range(-18.,-6.) + ring * 3.25
                if ring == 1 and i % 3 == 1: h += 9.
                if ring == 2 and abs(i) % 4 == 2: h += 13.
                # Leave a view down the channel to the distant hills.
                if edge == 0 and abs(i) <= 1: h = minf(h,-10.+ring*1.4)
                if edge == 0 and i == 0 and ring == 1:
                    _clock_tower(-4.,z)
                    continue
                if edge == 0 and i == -3 and ring == 2:
                    _spire(x,z)
                    continue
                if edge == 0 and i == 2 and ring == 2:
                    _rotunda(x,z,9.8)
                    continue
                if i == -1 and edge > 0 and ring == 2:
                    _rotunda(x,z,h+10.)
                    continue
                _tower(x+_rng.randf_range(-.72,.72), z+_rng.randf_range(-.75,.75),
                    _rng.randf_range(6.,9.8),_rng.randf_range(6.5,10.),h,false)


func _bay(a: Vector3, b: Vector3, height: float, paint: Vector2, columns: int) -> void:
    # The exterior is unlit. Use the spare vertex colour for local grid
    # coordinates so windows end at corners and follow curved façades.
    var start := _vertices.size()
    var normal := (b-a).cross(Vector3.UP).normalized()
    var rows := maxi(1,roundi(height/1.87))
    for i in 4:
        var bottom := i < 2
        var left := i == 0 or i == 3
        var point := a if left else b
        if not bottom: point.y += height
        _point(point,normal,paint)
        _colors[start+i] = Color(0. if left else 1.,0. if bottom else 1.,columns/255.,rows/255.)
    _face(start,start+1,start+2,start+3)


func _block(x: float, z: float, w: float, d: float, base: float, top: float, paint: Vector2) -> void:
    var dx := Vector3.RIGHT*w*.5
    var dz := Vector3.BACK*d*.5
    var center := Vector3(x,base,z)
    var pitch := 1.52 if paint.x == 3. else 1.22
    for sign_side: int in [-1,1]:
        var a := center+(dz-dx)*sign_side
        var b := center+(dz+dx)*sign_side
        _bay(a,b,top-base,paint,roundi(w/pitch))
        _bay(b,center+(dx-dz)*sign_side,top-base,paint,roundi(d/pitch))


func _clock_tower(x: float, z: float) -> void:
    # The old ferry exchange. A copper lantern and four clock faces stand
    # above the tiled roofs, visible across the water from the north desks.
    _block(x,z,7.2,7.2,STREET,-3.,Vector2(3,88))
    box(x,-3.,z,7.8,.52,7.8,LIMESTONE,0.)
    box(x,.1,z,5.6,6.,5.6,LIMESTONE,0.)
    for i in 4:
        var turn := Basis(Vector3.UP,PI*.5*i)
        var face := Vector3(x,.11,z)+turn.z*2.83
        var axis := turn*Basis(Vector3.RIGHT,PI*.5)
        turned(face.x,face.y,face.z,[2.27,0.,2.27,.28],ROOF,1.,24,axis)
        turned(face.x,face.y,face.z,[1.97,.28,1.97,.32],MARQUEE,1.,24,axis)
        for j in 12:
            var hand := j >= 10
            var angle := (1.1 if j == 10 else -.86) if hand else j*PI/6.
            var basis := turn*Basis(Vector3.BACK,angle)
            var length := (1.23 if j == 10 else 1.69) if hand else .32
            var p := face + turn.z*.36 + basis.y*(length*.45 if hand else 1.72)
            box(p.x,p.y,p.z,.23 if hand else .13,length,.12,ROOF,0.,basis)
    box(x,3.16,z,6.53,.45,6.53,LIMESTONE,0.)
    turned(x,3.39,z,[4.65,0.,3.8,.53,3.1,1.64,2.8,2.49,2.,3.68,1.22,4.16],COPPER,1.,8)
    turned(x,7.53,z,[1.11,0.,1.11,1.69],MARQUEE,1.,8)
    turned(x,9.22,z,[1.46,0.,.51,1.22,.08,3.39],COPPER,1.,8)


func _rotunda(x: float, z: float, top: float) -> void:
    var radius := 5.2
    var y := STREET
    for tier in 3:
        var h := top-(2-tier)*4.2
        for i in 16:
            var a := Vector2.from_angle(i*TAU/16.)*radius
            var b := Vector2.from_angle((i-1)*TAU/16.)*radius
            _bay(Vector3(x+a.x,y,z+a.y),Vector3(x+b.x,y,z+b.y),h-y,Vector2(2,51+i),2)
            if tier == 0 and i%2 == 0: box(x+a.x,(h+y)*.5,z+a.y,.36,h-y,.36,CONCRETE,0.)
        turned(x,h,z,[radius+.31,0.,radius+.31,.39],LIMESTONE,1.,16)
        turned(x,h+.4,z,[radius,.0,radius,.26],COPPER,1.,16)
        y = h+.65
        radius -= .93
    turned(x,y,z,[radius,0.,radius,1.6,.93,2.23],GLASS,1.,16)
    box(x,y+3.,z,.14,6.,.14,RAIL,0.)
    box(x,y+6.,z,.32,.34,.32,BEACON,0.)


func _spire(x: float, z: float) -> void:
    var base := STREET
    for i in 4:
        var top := 5.+i*3.2
        var side := 9.8-i*1.53
        _block(x,z,side,side,base,top,Vector2(4,37))
        for t in [-1,1]:
            for s in [-1,1]:
                box(x+t*(side-.4)*.5,(top+base)*.5,z+s*(side-.4)*.5,.75,top-base+.6,.75,LIMESTONE,0.)
        box(x,top,z,side+.3,.47,side+.3,COPPER,0.)
        base = top
    turned(x,base,z,[3.63,0.,2.58,2.15,1.92,3.,.38,6.2,.08,10.4],COPPER,1.,8)
    box(x,base+10.4,z,.44,.51,.44,BEACON,0.)


func _tower(x: float, z: float, w: float, d: float, top: float, close: bool) -> void:
    var family := _rng.randi_range(1,7)
    var identity := Vector2(family,_rng.randi_range(1,995))
    var lower := STREET - .15
    var tiers := 2 if top > 8. else int(family in [2,4,6])
    for i in tiers+1:
        var roof := top - (tiers-i)*3.4
        _block(x,z,w,d,lower,roof,identity)
        box(x,roof,z,w+.32,.35,d+.32,CONCRETE if family%2 else ROOF,0.)
        if i == 0 and (close or top > -4.):
            _trim(x,z,w,d,lower,roof,family)
        lower = roof
        if i < tiers:
            w *= .77
            d *= .77
    if family in [3,5] and not close and top < 3.:
        _roofline(x,z,w,d,top,family)
        return
    if top > 7. or family == 6:
        box(x,top+.63,z,w*.56,1.22,d*.59,ROOF,0.)
        box(x,top+1.2,z,w*.6,.16,d*.63,MARQUEE,0.)
        var tip := top + (6. if top > 10. else 3.3)
        box(x,(top+tip)*.5,z,.19,tip-top,.19,RAIL,0.)
        box(x,tip,z,.37,.42,.37,BEACON,0.)
    elif close or top > -6.:
        box(x-w*.19,top+.8,z-d*.16,w*.43,1.4,d*.32,ROOF,0.)
        box(x-w*.19,top+1.57,z-d*.16,w*.45,.17,d*.35,CONCRETE,0.)
    if not close: return
    # Parapets, ventilation fans, rooftop gardens, solar panels and water tanks.
    for side in [-1,1]:
        box(x+w*.5*side,top+.27,z,.16,.45,d,CONCRETE,0.)
        box(x,top+.27,z+d*.5*side,w,.45,.16,CONCRETE,0.)
    if family in [1,4]:
        turned(x+w*.28,top+.16,z,[.69,0.,.69,.91,1.,1.,1.,2.56,.01,3.14],TRUNK,1.,12)
        for y in [1.24,2.48]:
            turned(x+w*.28,top+y,z,[1.02,0.,1.02,.12],RAIL,1.,12)
    else:
        for side in [-1,1]:
            var p := Vector3(x+w*.28,top+.26,z+side*1.04)
            box(p.x,p.y,p.z,1.63,.52,1.61,RAIL,0.)
            turned(p.x,p.y+.26,p.z,[.64,.0,.64,.12],ROOF,1.,12)
    if family%2:
        for i in 4:
            box(x-w*.32+i*.76,top+.41,z+d*.31,.68,.11,1.5,GLASS,0.,Basis(Vector3.RIGHT,.28))
    else:
        box(x,top+.32,z+d*.37,w,.44,.92,TRUNK,0.)
        for i in 5:
            box(x+w*(i*.2-.4),top+.79,z+d*.37,w*.172,_rng.randf_range(.65,1.22),.86,CANOPY,.09)


func _trim(x: float, z: float, w: float, d: float, base: float, top: float, family: int) -> void:
    var h := top-base
    if family in [1,3,5,7]:
        # Projecting balconies on the sunlit sides of the apartments.
        var step := h/maxi(1,roundi(h/1.87))
        for i in mini(4,roundi(h/step)):
            var y := top-step*(i+1)
            var bx := x+w*.24*signf(-x)
            var bz := z+(d*.5+.29)*signf(-z)
            box(bx,y,bz,w*.44,.18,.76,LIMESTONE,0.)
            box(bx,y+.38,bz+.27*signf(-z),w*.44,.53,.14,COPPER if family==7 else RAIL,0.)
            if i%2 == 0: box(bx-.49,y+.71,bz,1.34,.48,.46,CANOPY,0.)
    else:
        for side in [-1,1]:
            for i in [-1,0,1]:
                box(x+w*i*.41,(top+base)*.5,z+side*d*.5,.26,h,.36,CONCRETE,0.)
                box(x+side*w*.5,(top+base)*.5,z+d*i*.41,.36,h,.26,CONCRETE,0.)
        box(x,top-.61,z,w+.39,.18,d+.39,MARQUEE if family==6 else COPPER,0.)


func _roofline(x: float, z: float, w: float, d: float, y: float, family: int) -> void:
    var paint := TILE if family == 3 else COPPER
    var rise := w*.28
    var run := w*.5
    for side: int in [-1,1]:
        var end := Vector3(x,y,z+d*side*.5)
        var start := _vertices.size()
        for p: Vector3 in [end-Vector3.RIGHT*run,end+Vector3.RIGHT*run,end+Vector3.UP*rise]:
            _point(p,Vector3.BACK*side,LIMESTONE)
        _face(start,start+1,start+2)
        box(x+side*run*.5,y+rise*.5,z,Vector2(run,rise).length()+.42,.26,d+.53,
            paint,0.,Basis(Vector3.BACK,-side*atan2(rise,run)))
    box(x-run*.46,y+rise*.75,z+d*.24,.89,rise*1.22,.8,TRUNK,0.)
    box(x-run*.46,y+rise*1.36,z+d*.24,1.07,.24,1.,LIMESTONE,0.)


func _crossing() -> void:
    # Cable-stayed span across the inlet, with a pair of open portal towers.
    var x := 46.
    box(x,-20.,-47.,4.4,.67,36.,CONCRETE,0.)
    box(x,-19.63,-47.,4.,.12,36.,ROAD,0.)
    for z: float in [-55.,-40.]:
        for side: int in [-1,1]:
            var sx := x+side*2.1
            box(sx,-18.1,z,.58,18.5,.88,BRIDGE,0.)
            box(sx,-8.79,z,.45,.35,.52,BEACON,0.)
            for i in 4:
                for sign_z in [-1,1]:
                    rod(Vector3(sx,-9.35-i*.7,z),Vector3(sx,-19.6,z+sign_z*(7.-1.47*i)),.063,CONCRETE,5)
        box(x,-10.,z,4.62,.83,.8,BRIDGE,0.)
        box(x,-17.,z,4.62,.6,.8,BRIDGE,0.)
        box(x,-24.,z,5.3,2.,2.,CONCRETE,0.)
    for side in [-1,1]:
        box(x+side*2.09,-19.37,-47.,.15,.44,36.,BRIDGE,0.)
        for i in 15:
            box(x+side*2.09,-19.07,-62.+i*2.2,.19,.22,.32,MARQUEE,0.)
