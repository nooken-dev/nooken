extends Node3D
## A connected, wadeable overlay on the island's level building area.
## Input cells are the merged, area-local floor map, including brush previews.

const Config := preload("res://config/game_config.gd")
const WATER = ["Brook", "Lagoon", "Jade", "Stepping stones", "Timber E–W", "Timber N–S"]
const MEADOW = ["Moss", "Clover", "Daisies", "Buttercups", "Poppies", "Lavender"]
const KINDS = ["water", "meadow"]
const Ground = preload("res://world/streams/ground.gdshader")
const Banks = preload("res://world/streams/banks.gd")
const Currents = preload("res://world/streams/currents.gd")
const LIM := Vector2i(19,15)
const PADS := [Vector2.ZERO, Vector2(.337,.0), Vector2(-.337,.0), Vector2(.0,.337), Vector2(.0,-.337)]
var _tiles := {}
var _plane: MeshInstance3D
var _banks := Banks.new()
var _field: ImageTexture
var _paint := ShaderMaterial.new()
var _wakes := PackedVector4Array()
var _next := 0
var _miniature := false


func _init() -> void:
    name = "GardenStreams"
    _paint.shader = Ground
    add_child(_banks)
    _wakes.resize(4)
    _wakes.fill(Vector4(.0,.0,2.,.0))
    hide()


func _ready() -> void:
    set_process(false)
    _configure()
    Config.watch(self,["world.garden"],_configure)


func _configure() -> void:
    _paint.set_shader_parameter("current_speed",Config.number("world.garden","stream_speed",1.,0.,4.))


func rebuild(map: Dictionary, outdoors: bool = true) -> Dictionary:
    var group := {}
    var kept := {}
    for cell: Vector2i in map:
        var tile: Dictionary = map[cell]
        if tile.kind not in KINDS:
            kept[cell] = tile
            continue
        if not outdoors or cell.x < -LIM.x or cell.y < -LIM.y or cell.x>=LIM.x or cell.y>=LIM.y:
            continue
        var style := clampi(int(tile.get("style",0)),0,5)
        group[cell] = style + (6 if tile.kind=="meadow" else 0)
    if group==_tiles:
        return kept
    _tiles = group
    visible = not _tiles.is_empty()
    _stop_wakes()
    if visible:
        _build()
    return kept


func _build() -> void:
    if not _plane:
        _plane = MeshInstance3D.new()
        _plane.name = "Channels"
        _plane.material_override = _paint
        _plane.mesh = PlaneMesh.new()
        _plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(_plane)
    var lo := LIM
    var hi := -LIM
    for cell: Vector2i in _tiles:
        lo = lo.min(cell)
        hi = hi.max(cell)
    var centre := Vector2(lo+hi+Vector2i.ONE)*.5
    var surface := _plane.mesh as PlaneMesh
    surface.size = Vector2(hi-lo+Vector2i.ONE)+Vector2.ONE*(.075 if _miniature else .43)
    _plane.position = Vector3(centre.x,.005,centre.y)
    _paint.set_shader_parameter("origin",centre)
    var image := Currents.layout(_tiles)
    if not _field:
        _field = ImageTexture.create_from_image(image)
        _paint.set_shader_parameter("garden_map",_field)
    else:
        _field.update(image)
    _banks.rebuild(_tiles,_miniature)


func set_time(amount: float) -> void:
    _paint.set_shader_parameter("evening",amount)
    _banks.paint.set_shader_parameter("evening",amount)


func set_weather(amount: Vector2, cover: Texture2D) -> void:
    _paint.set_shader_parameter("precipitation",amount)
    _paint.set_shader_parameter("weather_cover",cover)
    _banks.paint.set_shader_parameter("precipitation",amount)
    _banks.paint.set_shader_parameter("weather_cover",cover)


func _bridge(style: int, offset: Vector2) -> float:
    if style==3:
        for pad: Vector2 in PADS:
            var centre := pad==Vector2.ZERO
            var radius := .194 if centre else .132
            var d := offset.distance_to(pad)
            if d<radius+.024:
                return lerpf(.063 if centre else .052,.002,smoothstep(radius-.008,radius+.024,d))
    if style==4 or style==5:
        var cross := absf(offset.y if style==4 else offset.x)
        return lerpf(.074,.002,smoothstep(.374,.414,cross))
    return .002


func height_at(at: Vector2) -> float:
    var cell := Vector2i(at.floor())
    var style: int = _tiles.get(cell,-1)
    if style>=6:
        return .011
    return _bridge(style,at-Vector2(cell)-Vector2.ONE*.5)


func overlaps_water(at: Vector2, radius: float) -> bool:
    var low := Vector2i((at - Vector2.ONE * radius).floor())
    var high := Vector2i((at + Vector2.ONE * radius).ceil())
    for z in range(low.y, high.y):
        for x in range(low.x, high.x):
            var cell := Vector2i(x, z)
            var style: int = _tiles.get(cell, -1)
            if style >= 0 and style < 6:
                var edge := (at - Vector2(cell) - Vector2.ONE * .5).abs() - Vector2.ONE * .5
                if edge.max(Vector2.ZERO).length_squared() < radius * radius:
                    return true
    return false


func _wet(at: Vector2) -> bool:
    var p := at-Vector2.ONE*.5
    var base := Vector2i(p.floor())
    var f := p-Vector2(base)
    f = f.lerp(f*f*(Vector2.ONE*3.-f*2.),.63)
    var a := float(_tiles.get(base,6)<6)
    var b := float(_tiles.get(base+Vector2i.RIGHT,6)<6)
    var c := float(_tiles.get(base+Vector2i.DOWN,6)<6)
    var d := float(_tiles.get(base+Vector2i.ONE,6)<6)
    var density := lerpf(lerpf(a,b,f.x),lerpf(c,d,f.x),f.y)
    if a+b+c+d==2. and (a*d+b*c)>.5:
        density += 5.32*f.x*f.y*(1.-f.x)*(1.-f.y)
    return density>.636


## Called exactly once per footfall. A blank result preserves ordinary terrain.
func step(at: Vector2) -> String:
    if not visible:
        return ""
    var key := Vector2i(at.floor())
    var style: int = _tiles.get(key,-1)
    if style>=3 and style<6 and _bridge(style,at-Vector2(key)-Vector2.ONE*.5)>.029:
        return "stone" if style==3 else "wood"
    # A rounded diagonal connection can enter a neighbouring cell by a few
    # centimetres. Test the painted field at the foot, including its corners.
    if not _wet(at):
        return "grass" if style>=0 else ""
    _wakes[_next] = Vector4(at.x,at.y,.0,1.)
    _next = (_next+1)%_wakes.size()
    _paint.set_shader_parameter("wakes",_wakes)
    _paint.set_shader_parameter("wading",true)
    set_process(true)
    return "water"


func _stop_wakes() -> void:
    _wakes.fill(Vector4(.0,.0,2.,.0))
    set_process(false)
    _paint.set_shader_parameter("wading",false)


func _process(delta: float) -> void:
    var active := false
    var lifetime := Config.number("world.garden","wading_ripple_seconds",1.09,.1,5.)
    for i in _wakes.size():
        var pulse := _wakes[i]
        pulse.z += delta/lifetime
        if pulse.z<1.:
            active = true
        _wakes[i] = pulse
    if active:
        _paint.set_shader_parameter("wakes",_wakes)
    else:
        _stop_wakes()


static func preview(kind: String, style: int = 0) -> Node3D:
    var view := Node3D.new()
    if kind not in KINDS:
        return view
    var strip = load("res://world/streams/streams.gd").new()
    strip._miniature = true
    strip.rebuild({Vector2i.ZERO:{"kind":kind,"style":style}})
    strip.position = Vector3(-.5,.0,-.5)
    view.add_child(strip)
    return view


## Path masks may only connect to the ends of a timber deck. A stepping-stone
## crossing accepts a path from any of its four outer stones.
func joins_path(cell: Vector2i, offset: Vector2i) -> bool:
    var style: int = _tiles.get(cell,-1)
    return style==3 or (style==4 and offset.x!=0) or (style==5 and offset.y!=0)
