extends MeshInstance3D
## A single terrain-following ribbon. UV.x measures metres along the walk,
## so the ink can flow forward and recede underfoot without rebuilding it.
const Config := preload("res://config/game_config.gd")
const INK := preload("res://world/walk_trail.gdshader")
const STRIDE := .21

var _paint := ShaderMaterial.new()
var _ends := PackedFloat32Array()
var _base := 0.
var _head := 0.
var _passed := 0.
var _age := 0.


func _init() -> void:
    _paint.shader = INK
    material_override = _paint
    cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    visible = false


func clear() -> void:
    visible = false
    mesh = null
    _ends.clear()
    _base = 0.
    _head = 0.
    _age = 0.
    _passed = 0.


func trim(steps: int) -> void:
    if steps <= _ends.size(): _base = _ends[steps - 1]


func rebuild(stage, origin: Vector2, route: PackedVector2Array) -> void:
    var samples := PackedVector2Array([origin])
    var lengths := PackedFloat32Array([_base])
    var last := origin
    var distance := _base
    _ends.resize(route.size())
    for i in route.size():
        var p := route[i]
        var span := last.distance_to(p)
        distance += span
        _ends[i] = distance
        if span < .001: continue
        var radius := 0.
        var outgoing := Vector2.ZERO
        var incoming := last.direction_to(p)
        if i + 1 < route.size():
            outgoing = p.direction_to(route[i+1])
            var turn := incoming.dot(outgoing)
            if turn < .997 and turn > -.94:
                radius = minf(.28, .45 * minf(span, p.distance_to(route[i+1])))
        # Round each corner only inside its two adjacent segments, preserving
        # the two branches of a loop or a tight switchback.
        var before := p - radius * incoming
        var start := samples[-1]
        var start_m := lengths[-1]
        var n := maxi(1,ceili(start.distance_to(before) / STRIDE))
        for j in range(1,n+1):
            var t := float(j) / n
            samples.append(start.lerp(before,t))
            lengths.append(lerpf(start_m,distance-radius,t))
        if radius > .001:
            var after := p + radius * outgoing
            for j in range(1,4):
                var t := j / 3.
                samples.append(before.lerp(p,t).lerp(p.lerp(after,t),t))
                lengths.append(distance + radius * (2.*t - 1.))
        last = p
    if samples.size() < 2: return
    var vertices := PackedVector3Array()
    var uv := PackedVector2Array()
    vertices.resize(samples.size()*2)
    uv.resize(vertices.size())
    var width := Config.number("world.walking_guide","trail_half_width",.145,.025,.5)
    for i in samples.size():
        var prev := samples[maxi(0,i-1)]
        var next := samples[mini(samples.size()-1,i+1)]
        var side := prev.direction_to(next).orthogonal() * width
        var a := samples[i] - side
        var b := samples[i] + side
        vertices[i*2] = Vector3(a.x,stage.altitude(a)+.022,a.y)
        vertices[i*2+1] = Vector3(b.x,stage.altitude(b)+.022,b.y)
        if stage.surface:
            for j in [i*2, i*2+1]:
                vertices[j] = stage.surface.frame(vertices[j]) * vertices[j]
        uv[i*2] = Vector2(lengths[i],-1.)
        uv[i*2+1] = Vector2(lengths[i],1.)
    var data := []
    data.resize(Mesh.ARRAY_MAX)
    data[Mesh.ARRAY_VERTEX] = vertices
    data[Mesh.ARRAY_TEX_UV] = uv
    var ribbon := ArrayMesh.new()
    ribbon.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP,data)
    mesh = ribbon
    if not visible: _head = _ends[0]
    visible = true


func advance(dt: float, pos: Vector2, step: int, origin: Vector2, route: PackedVector2Array, pointer: Vector2) -> Vector2:
    _age += dt
    _passed = maxf(_passed,_ends[step]-pos.distance_to(route[step]))
    # Follow even sub-sample pointer movement without replanning for every
    # pixel. This last little gap is under the compass rim.
    var end := _ends[-1] + route[-1].distance_to(pointer)
    _head = maxf(_passed,lerpf(_head,end,1.-exp(-38.*dt)))
    if end - _head < .008: _head = end
    _paint.set_shader_parameter("stroke",Vector3(_passed,_head,_age))
    if _head >= _ends[-1]: return route[-1].move_toward(pointer,_head-_ends[-1])
    # Glide the compass along the new leg, including on a quick flick.
    var i := maxi(step,_ends.bsearch(_head))
    var start := _ends[i-1] if i else _base
    var t := clampf((_head-start)/maxf(.0001,_ends[i]-start),0.,1.)
    return (route[i-1] if i else origin).lerp(route[i],t)
