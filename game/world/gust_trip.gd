extends Node3D
## User-requested travel is a visual flight. The saved player never occupies
## a roof, pond or wall along the way. Only the stage's arrival resolver lands it.
signal finished(landed: bool)
const Config = preload("res://config/game_config.gd")
const Courier = preload("res://world/people/courier.gd")
const PlayableModel := preload("res://world/people/playable_model.gd")
const Effects = preload("res://world/gust_effects.gd")
var active := false
var duration := 0.
var elapsed := 0.
var _world
var _target: Dictionary
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _start_look := Vector3.ZERO
var _initial := Vector3.ZERO
var _final := Vector3.ZERO
var _heading := 0.
var _landed := false
var _exit := false
var _clip_length := 0.
var _left := Vector3.ZERO
var _right := Vector3.ZERO
var focus := Vector3.ZERO
var _wind := Effects.new()
var _actor: Node3D
var _skeleton: Skeleton3D
var _animation: AnimationPlayer
var _suit: MeshInstance3D
var _scene: PackedScene
var _playable: PlayableModel
var _fittings: Array[MeshInstance3D] = []
var _face: MeshInstance3D
var _surprise: int
var _worry: int
var _was_visible := true


# Load the skinned mesh, shader and leaf buffers once while the island opens.
# One tiny draw inside the player primes the pipelines before the first trip.
func prepare(player) -> void:
    add_child(_wind)
    _wind.gust(0.,0.,false,player.position)
    _actor = Courier.MODEL.instantiate()
    add_child(_actor)
    _animation = _actor.get_node("AnimationPlayer")
    _animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
    _skeleton = _actor.get_node("Kitt/Skeleton3D")
    _suit = _skeleton.get_node("Courier")
    _suit.material_override = player._courier.material
    _suit.custom_aabb = AABB(Vector3(-3.,-.4,-2.),Vector3(6.,4.,4.))
    _suit.lod_bias = 3.
    _surprise = _skeleton.find_bone("Surprised")
    _worry = _skeleton.find_bone("Worry")
    _face = _attach(player, "Head", ["Head","HatPost","HatBow","HatSprout","HatStraw","Locks","LocksFree","Daisy"])
    _attach(player, "FootL", ["FootL"])
    _attach(player, "FootR", ["FootR"])
    _actor.position = player.position + Vector3.UP*.7
    _actor.scale = Vector3.ONE*.002
    _animation.play("GoThere")
    _animation.advance(0.)
    RenderingServer.frame_post_draw.connect(_primed,CONNECT_ONE_SHOT)


func _attach(player, joint: String, keys: Array) -> MeshInstance3D:
    var attachment := BoneAttachment3D.new()
    _skeleton.add_child(attachment)
    attachment.bone_name = joint
    var fitting := Node3D.new()
    attachment.add_child(fitting)
    fitting.basis = _skeleton.get_bone_global_rest(attachment.bone_idx).basis.inverse()
    var root: Node3D = player._part[joint]
    for key in keys:
        var source: MeshInstance3D = player._part[key]
        var item := MeshInstance3D.new()
        item.name = key
        item.mesh = source.mesh
        item.material_override = source.material_override
        item.lod_bias = 3.
        fitting.add_child(item)
        item.transform = root.global_transform.affine_inverse() * source.global_transform
        item.visible = source.is_visible_in_tree()
        _fittings.append(item)
    return fitting.get_child(0)


func _primed() -> void:
    if active: return
    _animation.stop()
    hide()


func _show_character(scene: PackedScene) -> void:
    if _scene == scene: return
    if _playable:
        _playable.free()
        _playable = null
    _scene = scene
    _suit.visible = scene == null
    for item in _fittings:
        item.get_parent().visible = scene == null
    if scene:
        _playable = PlayableModel.new()
        _actor.add_child(_playable)
        _playable.setup(scene, _skeleton)


func start(game, target: Dictionary) -> void:
    _world = game.stage
    _target = target
    if not _world.player.has_courier():
        # The gust animation is built for Kitt. Other characters arrive without it.
        active = true
        _landed = false
        _was_visible = _world.player.visible
        finish.call_deferred()
        return
    _world.footpath.cancel()
    elapsed = 0.
    active = true
    _exit = false
    _landed = false
    _world.stand(true)
    _world.velocity = Vector2.ZERO
    _world.interest = ""
    _from = _world.player.position
    _heading = _world.player.rotation.y
    _initial = Vector3(_world.yaw,_world.current_pitch,_world.distance)
    _start_look = _world.look
    var outside: bool = game.db.outdoors(target.area)
    _final = Vector3(target.yaw,_world.walking_pitch(outside),_world.walking_zoom(outside))
    _to = Vector3.INF
    _clip_length = _animation.get_animation("GoThere").length
    duration = (_clip_length+.52)/Config.number("world.animation","travel_speed",1.,.5,3.)
    if game.db.area == target.area:
        var spot: Vector2 = _world.free_spot(target.area,target.spot)
        _to = Vector3(spot.x,_world.altitude(spot),spot.y)
    _was_visible = _world.player.visible
    # Kitt's body is rebuilt after playing as another character, so copy the current fabric.
    _suit.material_override = _world.player._courier.material
    for item in _fittings:
        var source: MeshInstance3D = _world.player._part[item.name]
        item.visible = source.is_visible_in_tree()
        item.material_override = source.material_override
    _world.player.hide()
    _actor.scale = Vector3.ONE
    _animation.play("GoThere")
    _wind.gather(_world)
    if game.feeds.nested: game.monitors.workspace.refresh_dock()
    game.sound.gust(duration)
    show()
    advance(0.)


func _transfer() -> void:
    _exit = true
    if _to.is_finite(): return
    _wind.reset()
    _world.land(_target)
    _landed = true
    _to = _world.player.position
    _world.player.hide()
    _wind.gather(_world)


func _available() -> bool:
    var db = _world.db
    if not db.area_available(_target.area): return false
    if not _target.has("id"): return true
    var current: Dictionary = _world.destination(_target.id, _target.get("inside",false))
    return not current.is_empty() and current.area == _target.area and current.spot.is_equal_approx(_target.spot)


func advance(dt: float) -> void:
    elapsed += dt
    if elapsed >= duration:
        finish()
        return
    var time := elapsed/duration
    # Linger on the first distortion and the last echo. Accelerate through
    # the middle so the added time doesn't slow Kitt down in the tunnel.
    var t := time-.017*sin(TAU*time)
    var through := smoothstep(.356,.497,t)*(1.-smoothstep(.503,.623,t))
    if t>=.5 and not _exit:
        if not _available():
            finish()
            return
        _transfer()
    var anchor := _to if _exit else _from
    var orbit := _final.x if _exit else _initial.x
    var forward := Vector3.RIGHT.rotated(Vector3.UP,orbit)
    var inward := -forward if _exit else forward
    var gate := anchor + inward*1.82 + Vector3.UP*2.03
    var pull := smoothstep(.04,.23,t)*(1.-smoothstep(.66,.825,t))
    # Camera settles on the final landing beats of the action.
    var aft := maxf(0.,t-.795)
    var spring := exp(-aft*17.)*sin(49.*aft)*(1.-smoothstep(.95,1.,t))
    # Only stage the clip at the departure / arrival anchors. Its bones,
    # expression, squash and stretch all come from the Blender action.
    _actor.position = anchor
    _actor.rotation.y = lerp_angle(_heading,orbit,smoothstep(.0,.167,t)) if not _exit else orbit
    _animation.seek(t*_clip_length,true)
    _show_character(_world.player.playable_scene)
    if _playable: _playable.travel(t)
    # The original action keys these expression joints to reveal each mouth.
    # Drive the painted lips, tongue and brows on the new face in sync.
    var shock := smoothstep(.02,1.,_skeleton.get_bone_pose_scale(_surprise).x)
    var worry := smoothstep(.02,1.,_skeleton.get_bone_pose_scale(_worry).x)
    var surprise := shock * (1. - worry)
    _face.set_blend_shape_value(Courier.OOH, surprise)
    _face.set_blend_shape_value(Courier.JAW, .32 * surprise)
    _face.set_blend_shape_value(Courier.WORRY,worry)
    _face.set_blend_shape_value(Courier.LIFT_L,.66 * maxf(shock,worry))
    _face.set_blend_shape_value(Courier.LIFT_R,.66 * maxf(shock,worry))
    # The spread hands and portal are wider than the usual walking pose.
    focus = anchor + Vector3.UP*lerpf(.88,1.62,pull)
    _left = focus - forward*1.91*pull
    _right = focus + forward*1.91*pull
    # Kitt touches down before the last ripple. Keep the exit in the
    # sightline while the camera draws back through nearby trees.
    if _exit: _left = gate.lerp(_left,smoothstep(.778,.925,t))
    _wind.position = anchor + inward*.27 + Vector3.UP*1.84
    _wind.rotation.y = atan2(inward.x,inward.z)
    _wind.gust(t,through,_exit,anchor)
    _camera(t,dt,anchor,gate,forward,pull,spring,through)


func obscured(data: Dictionary, eye: Vector3) -> bool:
    if elapsed > duration*.93: return false
    if eye.distance_squared_to(data.center) > 184.: return false
    var inv: Transform3D = data.inv
    var box: AABB = data.occluder.grow(.58)
    var local := inv*eye
    return box.intersects_segment(local,inv*eye.lerp(_left,.94))!=null or box.intersects_segment(local,inv*eye.lerp(_right,.94))!=null


func _camera(t: float, dt: float, anchor: Vector3, gate: Vector3, forward: Vector3,
        pull: float, spring: float, through: float) -> void:
    var approach := smoothstep(.0,.233,t)
    var release := smoothstep(.657,.984,t)
    var shake := .002*pull*(1.-through)+.009*absf(spring)
    var orbit := _final.x if _exit else _initial.x
    var bank := .18 if _exit else -.38
    _world.yaw = orbit+bank*pull*(1.-through)+shake*sin(127.*t)
    _world.current_pitch = lerpf(lerpf(_initial.y,9.,approach),_final.y,release)+shake*42.*sin(156.*t)
    var aspect: float = _world.camera.get_viewport().get_visible_rect().size.aspect()
    var close := maxf(4.83,8.27/aspect) + .095*sin(t*17.)
    _world.distance = lerpf(lerpf(_initial.z,lerpf(close,.52,through),approach),_final.z,release)+spring*.45
    var framing := anchor + Vector3.UP*1.64 + forward*(.034 if not _exit else -.22)
    var end_look := anchor+Vector3.UP*1.21+Vector3.FORWARD.rotated(Vector3.UP,_final.x)*.67
    _world.look = _start_look.lerp(framing,approach).lerp(gate,through).lerp(end_look,release)
    _world.place_camera(dt)
    _world.camera.rotate_object_local(Vector3.BACK,.03*pull*sin(t*10.)+.13*through+.021*spring+shake*.59*sin(t*101.))


func finish() -> void:
    if not active: return
    active = false
    hide()
    _wind.reset()
    _animation.stop()
    _show_character(null)
    _world.player.visible = _was_visible
    if not _landed and _available():
        _world.land(_target)
        _landed = true
    else:
        _world._resolve_pose()
        _world.snap_view()
    _world.walk(0.,Vector2.ZERO,false)
    _target = {}
    finished.emit(_landed)
