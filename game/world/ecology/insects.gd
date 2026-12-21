extends MultiMeshInstance3D
## A single batch for insects close enough to see. Habitat selection runs at
## most a few times a second. The shader handles the small motions in between.

const SKIN := preload("res://world/ecology/insects.gdshader")
const COUNTS := [Vector3i(2,1,4),Vector3i(3,1,6),Vector3i(4,1,8),Vector3i(4,2,9)]
const VIEW_RADIUS := 8.

var _brush := ShaderMaterial.new()
var _scan := 0.
var _fly_site := Vector3.INF
var _ground_site := Vector3.INF
var _counts := Vector3i.ZERO


func setup() -> void:
    name = "Small insects"
    multimesh = MultiMesh.new()
    multimesh.transform_format = MultiMesh.TRANSFORM_3D
    multimesh.use_custom_data = true
    multimesh.mesh = PlaneMesh.new()
    multimesh.mesh.size = Vector2.ONE
    var capacity: Vector3i = COUNTS.back()
    multimesh.instance_count = capacity.x+capacity.y+capacity.z
    multimesh.visible_instance_count = 0
    _brush.shader = SKIN
    material_override = _brush
    cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    extra_cull_margin = 1.
    hide()


func relight(night: float) -> void:
    _brush.set_shader_parameter("dusk",night)
    refresh()


func refresh() -> void:
    _scan = 0.


func update(dt: float, habitat, hero: Vector2, quality: int, night: float) -> void:
    _scan -= dt
    if _scan>0.:
        return
    _scan = .43
    var fly := Vector3.INF
    var ground := Transform3D(Basis.IDENTITY,Vector3.INF)
    if night<.64:
        var best := VIEW_RADIUS*VIEW_RADIUS
        for bloom: Vector3 in habitat.blooms:
            var distance := hero.distance_squared_to(Vector2(bloom.x,bloom.z))
            if distance<best:
                fly = bloom
                best = distance
    var best := VIEW_RADIUS*VIEW_RADIUS
    for site: Transform3D in habitat.ground_sites:
        var distance := hero.distance_squared_to(Vector2(site.origin.x,site.origin.z))
        if distance<best:
            ground = site
            best = distance
    var counts: Vector3i = COUNTS[quality]
    if not fly.is_finite():
        counts.x = 0
    if not ground.origin.is_finite():
        counts.y = 0
    if counts.y == 0 or night>=.81:
        counts.z = 0
    visible = counts != Vector3i.ZERO
    if _counts == counts and _fly_site == fly and _ground_site == ground.origin:
        return
    _counts = counts
    _fly_site = fly
    _ground_site = ground.origin
    var index := 0
    for i in counts.x:
        var center := fly+Vector3(.24,.24+.12*i,-.17)
        _put(index,Transform3D(Basis.IDENTITY,center),0.,i,.21*i)
        index += 1
    for i in counts.y:
        var center := ground.translated_local(Vector3(.41 if i == 0 else -.41,0.,-.08))
        _put(index,center,.5,i,.33*i)
        index += 1
    for i in counts.z:
        var phase := (floorf(i*.5)+.43*float(i%2))/ceilf(counts.z*.5)
        _put(index,ground,1.,i,phase)
        index += 1
    multimesh.visible_instance_count = index


func _put(index: int, where: Transform3D, kind: float, variant: int, phase: float) -> void:
    multimesh.set_instance_transform(index,where)
    multimesh.set_instance_custom_data(index,Color(kind,fposmod(.18+variant*.6180339,1.),phase,float(variant%2)))
