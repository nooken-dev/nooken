extends Node3D
## The real player climbs through the hatch. Only the visual pose moves,
## so an autosave during ignition retains a valid place to stand.
signal finished
const Kit := preload("res://plugins/external/moon/kit.gd")
const Engines := preload("res://plugins/external/moon/engines.gd")
const TRANSFER := 1.17
const DURATION := 2.52
var elapsed := 0.
var _stage
var _arrival: Callable
var _ship: Node3D
var _fx
var _stars: MeshInstance3D
var _rate := 1.
var _base: Transform3D
var _pilot: Transform3D
var _lens: Transform3D
var _zoom: float
var _ignited := false
var _landed := false
var _bystanders: Array[Node3D] = []
static var _field: ImageTexture


func _ready() -> void:
    hide()
    _ship = Kit.rocket()
    add_child(_ship)
    _fx = Engines.new()
    add_child(_fx)
    _stars = backdrop()
    add_child(_stars)


# Retain this single launch rig between trips. Releasing its GPU resources
# and rebuilding them on the first visible frame can stall the compositor.
func warm_graphics(samples: Node3D) -> void:
    global_transform = samples.global_transform
    _fx.fire(.24,0.,1.,.75)
    _stars.position = Vector3(13.,0.,0.)
    _stars.scale = Vector3.ONE*6.
    _stars.material_override.set_shader_parameter("cover",1.)
    show()
    await RenderingServer.frame_post_draw
    hide()
    transform = Transform3D.IDENTITY


static func backdrop() -> MeshInstance3D:
    if not _field:
        # The GPU interpolates this repeatable random field. Cloud detail
        # and the star shutter are evaluated at the viewport resolution.
        var rng := RandomNumberGenerator.new()
        rng.seed = 19571004
        var bytes := PackedByteArray()
        bytes.resize(256*256*4)
        for i in 256*256: bytes.encode_u32(i*4,rng.randi())
        var noise := Image.create_from_data(256,256,false,Image.FORMAT_RGBA8,bytes)
        noise.generate_mipmaps()
        _field = ImageTexture.create_from_image(noise)
    var stars := MeshInstance3D.new()
    stars.mesh = QuadMesh.new()
    stars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var paint := ShaderMaterial.new()
    paint.shader = preload("res://plugins/external/moon/transit.gdshader")
    paint.set_shader_parameter("field",_field)
    paint.render_priority = -64
    stars.material_override = paint
    return stars


func start(app, land: Callable) -> void:
    elapsed = 0.
    _ignited = false
    _landed = false
    show()
    _stage = app.stage
    _stage.stand(true)
    _stage.velocity = Vector2.ZERO
    _stage.player.set_interest()
    _arrival = land
    _rate = GameConfig.number("world.animation","travel_speed",1.,.5,3.)
    _stage.travel_director = self
    if app.feeds.nested: app.monitors.workspace.refresh_dock()
    _setup_shot()
    _stage.sound.cue("door")
    advance(0.)


func _setup_shot() -> void:
    _pilot = _stage.player.transform
    _lens = _stage.camera.transform
    _zoom = _stage.camera.fov
    var at := _pilot.origin
    var db = _stage.db
    var best := -1
    # Try a clear patch in view, then around the player's other sides.
    for angle in [0.,-.72,.72,-1.5,1.5,PI]:
        var facing := Basis(Vector3.UP, _stage.yaw+angle)
        var spot := at-facing.z*2.49
        var score := 0
        for sample: Vector2 in [Vector2.ZERO,Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
            var point := Vector2(spot.x,spot.z)+sample*.84
            if db.native.can_stand(db.area,point,.68): score += 1
        if score>best:
            best = score
            _base = Transform3D(facing,spot)
        if score==5: break
    if _stage.surface:
        _base.origin.y -= 2.49*2.49/(2.*_stage.surface.RADIUS)
    if best<4: _base.origin.y += .82
    for guest: Dictionary in _stage.visitors.values():
        if guest.actor.visible and guest.actor.position.distance_to(_base.origin)<3.3:
            _bystanders.append(guest.actor)
            guest.actor.hide()
    for guest: Dictionary in _stage.interactive_characters.values():
        if guest.actor.visible and guest.actor.position.distance_to(_base.origin)<3.3:
            _bystanders.append(guest.actor)
            guest.actor.hide()
    _fx.position = _base.origin
    _stage.camera.fov = _zoom


func _restore() -> void:
    for actor in _bystanders:
        if is_instance_valid(actor): actor.show()
    _bystanders.clear()
    _stage.player.transform = _pilot
    _stage.player.show()
    _stage.camera.transform = _lens
    _stage.camera.fov = _zoom


func advance(delta: float) -> void:
    elapsed += minf(delta,.075)*_rate
    if not _ignited and elapsed>=.57:
        _ignited = true
        _stage.sound.cue("attention_thunder")
        _stage.sound.gust(1.52 / _rate)
    if _arrival.is_valid() and elapsed>=TRANSFER:
        _restore()
        _arrival.call()
        _arrival = Callable()
        _setup_shot()
    if elapsed>=DURATION:
        _restore()
        _stage.travel_director = null
        _stage.snap_view()
        hide()
        _stage = null
        finished.emit()
        return
    if not _landed and elapsed>=1.68:
        _landed = true
        _stage.sound.cue("drop")
    var leaving := elapsed<TRANSFER
    var cover := smoothstep(.78,1.02,elapsed)*(1.-smoothstep(1.34,1.56,elapsed))
    var cruise := smoothstep(.72,1.085,elapsed)*(1.-smoothstep(1.27,1.64,elapsed))
    var bank := cruise*1.07
    var board := smoothstep(.13,.51,elapsed)*(1.-smoothstep(1.78,2.16,elapsed))
    var opening := smoothstep(.012,.19,elapsed)*(1.-smoothstep(.43,.58,elapsed))
    opening += smoothstep(1.63,1.79,elapsed)*(1.-smoothstep(2.11,2.26,elapsed))
    Kit.set_open(_ship, opening)
    var lift := maxf(0.,elapsed-.59) if leaving else maxf(0.,1.69-elapsed)
    var clear := maxf(0.,elapsed-2.19)
    var height := lift*lift*42.+clear*clear*124.+16.*cruise
    if leaving: height += 1.2*(1.-smoothstep(.0,.16,elapsed))
    var shake := .03*sin(elapsed*111.)*smoothstep(.45,.57,elapsed)*(1.-smoothstep(.62,.84,elapsed))
    _ship.transform = _base.translated(Vector3(shake,height,0.))
    if elapsed<.15: _ship.scale = Vector3.ONE*lerpf(.03,1.,smoothstep(.0,.15,elapsed))
    var burst := elapsed-(.56 if leaving else 1.54)
    var power := smoothstep(.5,.63,elapsed)*(1.-smoothstep(1.6,1.75,elapsed)) + smoothstep(2.16,2.24,elapsed)
    _fx.fire(burst,height,power,elapsed)
    var pilot = _stage.player
    pilot.visible = board<.985
    if pilot.visible:
        var p := _pilot.origin.lerp(_base*Vector3(0.,1.,.79),board)
        p.y += .42*sin(board*PI)
        var turn := smoothstep(.0,.22,elapsed) if leaving else smoothstep(2.04,2.31,elapsed)
        var yaw := _base.basis.get_euler().y
        var start := _pilot.basis.get_euler().y
        pilot.transform = Transform3D(Basis(Vector3.UP,lerp_angle(start,yaw+PI,turn) if leaving else lerp_angle(yaw,start,turn)),p)
        pilot.scale = Vector3.ONE*(1.-.49*board)
        pilot.pose(2.8*sin(board*PI),"",delta)
    var camera: Camera3D = _stage.camera
    var track := smoothstep(.0,.32,elapsed) if leaving else 1.-smoothstep(2.03,DURATION,elapsed)
    var centre := _base.origin + Vector3.UP*(2.48 + height - 3.1*clear - 1.25*cruise)
    var arm := Vector3(.31,.21-.24*cruise,1.).normalized()
    var range_m := 10.3 + 6.4*cruise
    var eye := centre + _base.basis*arm*range_m
    var shot := Transform3D(Basis.looking_at(centre-eye)*Basis(Vector3.BACK,bank),eye)
    camera.transform = _lens.interpolate_with(shot,track)
    camera.fov = lerpf(_zoom,41.,track)
    _stage.light.focus(lerpf(_stage.distance,range_m,track),_stage._distance_blur and track<.98,false)
    _stars.visible = cover>0.
    if _stars.visible:
        var scale_m := 2.*(range_m+5.)*tan(deg_to_rad(camera.fov*.5))
        var pixels := camera.get_viewport().get_visible_rect().size
        _stars.transform = camera.transform.translated_local(Vector3.FORWARD*(range_m+5.))
        _stars.scale = Vector3(scale_m*pixels.x/pixels.y,scale_m,1.)*1.04
        _stars.material_override.set_shader_parameter("cover",cover)
        _stars.material_override.set_shader_parameter("progress",elapsed-TRANSFER)
        _stars.material_override.set_shader_parameter("bank",bank)
    _stage._occlusion(delta)
    for guest: Dictionary in _stage.interactive_characters.values():
        if guest.actor.visible and guest.actor.position.distance_to(_base.origin)<3.3:
            _bystanders.append(guest.actor)
            guest.actor.hide()
