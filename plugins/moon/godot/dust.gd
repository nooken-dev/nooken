extends MultiMeshInstance3D
## Six overlapping footfalls in one draw call. Instances live in the Moon's
## frame, so the trail stays over its launch point while the globe rolls.
const BURSTS := 6
const GRAINS := 13
var _next := 0
var _time := 0.
var _live_until := 0.


func _ready() -> void:
    name = "Footprints"
    var batch := MultiMesh.new()
    batch.transform_format = MultiMesh.TRANSFORM_3D
    batch.use_custom_data = true
    batch.mesh = QuadMesh.new()
    batch.instance_count = BURSTS * GRAINS
    batch.visible_instance_count = 0
    multimesh = batch
    cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var powder := ShaderMaterial.new()
    powder.shader = preload("res://plugins/external/moon/dust.gdshader")
    material_override = powder
    set_process(false)


func kick(frame: Transform3D, speed: float) -> void:
    var side := 1. if _next%2 else -1.
    var strength := clampf(.44 + speed*.105,.5,1.1)
    for i in GRAINS:
        var id := _next*GRAINS+i
        var seed := fmod(id*.61803399,1.)
        var at := Vector3(side*.16,.04,.075)
        var velocity := Vector3(side*.23+sin(id*2.4)*.53,.52+seed*.74,-.46+cos(id*2.4)*.5)*strength
        var mist := i<5
        if mist: velocity *= .83
        var size := (.68+.51*seed if mist else .018+.033*seed)*strength
        var life := 1.05+seed*.33 if mist else .48+seed*.51
        multimesh.set_instance_transform(id,Transform3D(Basis(frame.basis*velocity,frame.basis.y,frame.basis.z),frame*at))
        multimesh.set_instance_custom_data(id,Color(_time,life,size,seed))
    multimesh.visible_instance_count = maxi(multimesh.visible_instance_count,(_next+1)*GRAINS)
    _next = (_next+1)%BURSTS
    _live_until = _time+1.4
    set_process(true)


func _process(delta: float) -> void:
    _time += delta
    material_override.set_shader_parameter("elapsed",_time)
    if _time > _live_until:
        multimesh.visible_instance_count = 0
        _next = 0
        set_process(false)
