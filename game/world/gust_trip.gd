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
var _scene: PackedScene
var _playable: PlayableModel
var _face: MeshInstance3D
var _contacts: Dictionary[int, MeshInstance3D] = {}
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
    Courier.dress_layers(_skeleton, AABB(Vector3(-3.3,-.4,-2.),Vector3(6.6,4.,4.)))
    _face = _skeleton.get_node("KittFace")
    var shade := ShaderMaterial.new()
    shade.shader = preload("res://world/scenery/contact.gdshader")
    var plane := PlaneMesh.new()
    plane.material = shade
    for joint in ["Red_Middle_2_L","Red_Middle_2_R","Red_Chest"]:
        var contact := MeshInstance3D.new()
        contact.mesh = plane
        contact.position = player.position
        contact.scale = Vector3.ONE*.002
        contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(contact)
        _contacts[_skeleton.find_bone(joint)] = contact
    _actor.position = player.position + Vector3.UP*.7
    _actor.scale = Vector3.ONE*.002
    _animation.play("travel")
    _animation.advance(0.)
    RenderingServer.frame_post_draw.connect(_primed,CONNECT_ONE_SHOT)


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
    _skeleton.visible = scene == null
    if scene:
        _playable = PlayableModel.new()
        _actor.add_child(_playable)
        _playable.setup(scene, _skeleton)


func start(game, target: Dictionary) -> void:
    _world = game.stage
    _target = target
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
    _clip_length = _animation.get_animation("travel").length
    duration = (_clip_length+.52)/Config.number("world.animation","travel_speed",1.,.5,3.)
    if game.db.area == target.area:
        var spot: Vector2 = _world.free_spot(target.area,target.spot)
        _to = Vector3(spot.x,_world.altitude(spot),spot.y)
    _was_visible = _world.player.visible
    _world.player.hide()
    _actor.scale = _world.player._model.scale
    _animation.play("travel")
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
    # Give the two hand plants time to read, then accelerate into the eye.
    # The tunnel crossing stays at the midpoint, including for custom skins.
    var t := time-.017*sin(TAU*time)
    if time < .5 and not _world.player.playable_scene:
        t += .017*sin(2.*TAU*time)*pow(sin(TAU*time),2.)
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
    # expression, sleeve corrections and staged stretch come from the travel clip.
    _actor.position = anchor
    _actor.rotation.y = lerp_angle(_heading,orbit,smoothstep(.0,.127,t)) if not _exit else orbit
    _animation.seek(t*_clip_length,true)
    _show_character(_world.player.playable_scene)
    if _playable: _playable.travel(t)
    # The spread hands and portal are wider than the usual walking pose.
    focus = anchor + Vector3.UP*lerpf(.88,1.62,pull)
    _left = focus - forward*1.91*pull
    _right = focus + forward*1.91*pull
    # Kitt touches down before the last ripple. Keep the exit in the
    # sightline while the camera draws back through nearby trees.
    if _exit: _left = gate.lerp(_left,smoothstep(.778,.925,t))
    var crawl := smoothstep(.026,.138,t)*(1.-smoothstep(.295,.411,t)) if not _playable else 0.
    _ground_contacts(anchor,crawl)
    if _world.bay.visible:
        var hands := anchor - forward*.84 + _actor.basis.z*.45
        _world.bay.grass.paint.set_shader_parameter("slide",Vector3(hands.x,hands.z,crawl))
    # Let the mouth of the vortex dip to meet the trailing shoes.
    var dip := .53*crawl
    gate.y -= dip
    _wind.position = anchor + inward*.27 + Vector3.UP*(1.84-dip)
    _wind.rotation.y = atan2(inward.x,inward.z)
    _wind.gust(t,through,_exit,anchor)
    _camera(t,dt,anchor,gate,forward,pull,spring,through,crawl)
    var head := _skeleton.find_bone("Head" if _playable else "Red_Head")
    _wind.protect_face(_world.camera,_skeleton.global_transform*_skeleton.get_bone_global_pose(head))


func _ground_contacts(anchor: Vector3, crawl: float) -> void:
    # The middle knuckles follow the skinned fingers all the way to release.
    # A wider patch under the chest connects the body to the same floor.
    for bone in _contacts:
        var patch: MeshInstance3D = _contacts[bone]
        patch.visible = crawl > .01
        if not patch.visible: continue
        var at := _skeleton.global_transform * _skeleton.get_bone_global_pose(bone).origin
        var chest := _skeleton.get_bone_name(bone) == &"Red_Chest"
        var strength := crawl*(1.-smoothstep(.14,.52 if chest else .29,at.y-anchor.y))
        patch.position = Vector3(at.x,anchor.y+.017,at.z)
        patch.scale = Vector3(.59,1.,.34) if chest else Vector3(.185,1.,.146)
        patch.rotation.y = _actor.rotation.y + (.22 if chest else .7)
        patch.transparency = 1. - strength * (.63 if chest else 1.)


func obscured(data: Dictionary, eye: Vector3) -> bool:
    if elapsed > duration*.93: return false
    if eye.distance_squared_to(data.center) > 184.: return false
    var inv: Transform3D = data.inv
    var box: AABB = data.occluder.grow(.58)
    var local := inv*eye
    return box.intersects_segment(local,inv*eye.lerp(_left,.94))!=null or box.intersects_segment(local,inv*eye.lerp(_right,.94))!=null


func _camera(t: float, dt: float, anchor: Vector3, gate: Vector3, forward: Vector3,
        pull: float, spring: float, through: float, crawl: float) -> void:
    var approach := smoothstep(.0,.176,t)
    var release := smoothstep(.657,.984,t)
    var shake := .002*pull*(1.-through)+.009*absf(spring)
    var orbit := _final.x if _exit else _initial.x
    var bank := .18 if _exit else -.38+.12*crawl
    _world.yaw = orbit+bank*pull*(1.-through)+shake*sin(127.*t)
    _world.current_pitch = lerpf(lerpf(_initial.y,9.+5.*crawl,approach),_final.y,release)+shake*42.*sin(156.*t)
    var aspect: float = _world.camera.get_viewport().get_visible_rect().size.aspect()
    var close := maxf(4.83,8.27/aspect) + .095*sin(t*17.) - .61*crawl
    _world.distance = lerpf(lerpf(_initial.z,lerpf(close,.52,through),approach),_final.z,release)+spring*.45
    var framing := anchor + Vector3.UP*(1.64-.94*crawl) + forward*(.034-.24*crawl if not _exit else -.22)
    var end_look := anchor+Vector3.UP*1.21+Vector3.FORWARD.rotated(Vector3.UP,_final.x)*.67
    _world.look = _start_look.lerp(framing,approach).lerp(gate,through).lerp(end_look,release)
    _world.place_camera(dt)
    _world.camera.rotate_object_local(Vector3.BACK,.03*pull*sin(t*10.)+.13*through+.021*spring+shake*.59*sin(t*101.))


func finish() -> void:
    if not active: return
    active = false
    _world.bay.grass.paint.set_shader_parameter("slide",Vector3.ZERO)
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
