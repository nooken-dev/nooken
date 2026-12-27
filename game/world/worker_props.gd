extends RefCounted
## A worker borrows a lid and unpacks a seat and light field. These props
## belong to the visit, never to the saved scene, inventory or undo stack.
const Props = preload("res://world/props.gd")
const Config := preload("res://config/game_config.gd")
const Attention := preload("res://world/worker_attention.gd")
const PROJECTOR = preload("res://world/worker_projection.gdshader")
const SCREEN_AT := Vector3(0.,1.22,1.64)
var opened := ""
var seated := false
var unfolded := false
var chair: Node3D
var screen: MeshInstance3D
var island_seat := ""
var seat_slot := -1
var _seat_actor: Node3D
var _perch_actor: Node3D
var _seat_from := Vector3.ZERO
var _seat_to := Vector3.ZERO
var _seat_yaw := .0
var _seat_depth := .0
var _paint: ShaderMaterial
var _feed: Texture2D
var _depth := 0.
var _search := 0.
var _place := Vector2.INF
var _clock := .0
var _side := 1.

func clear(world) -> void:
    leave_island_seat()
    if opened: world.search_case(opened,false)
    opened = ""
    _search = 0.
    _depth = 0.
    seated = false
    unfolded = false
    _put_away()

func _put_away() -> void:
    if is_instance_valid(_perch_actor): _perch_actor._perch_height = .0
    _perch_actor = null
    if is_instance_valid(chair): chair.free()
    if is_instance_valid(screen): screen.free()
    _feed = null
    _paint = null

func hide_page() -> void:
    if not _feed: return
    screen.hide()
    _paint.set_shader_parameter("page",null)
    _feed = null

func leave_island_seat() -> void:
    if not island_seat: return
    if is_instance_valid(_seat_actor): _seat_actor.position = _seat_from
    island_seat = ""
    seat_slot = -1
    _seat_actor = null
    _seat_depth = .0
    seated = false

func _sit_on_island(world, work, guest: Dictionary, stopped: bool, dt: float) -> void:
    var id: String = work.outing.seat
    var slot: int = work.outing.seat_slot
    var stool_stop: bool = guest.actor.kind == "bramble"
    var active: bool = stopped and (not unfolded or (stool_stop and island_seat == id)) and slot>=0 and world.nodes.has(id)
    if active and not island_seat:
        if world.seat_taken(id,slot,guest.actor):
            work.reset_route()
            return
        var seat: Node3D = world.nodes[id]
        island_seat = id
        seat_slot = slot
        _seat_actor = guest.actor
        _seat_from = _seat_actor.position
        _seat_to = _seat_from if stool_stop else seat.transform*world.seat_offset(world.db.objects[id].kind,_seat_actor,slot)
        _seat_yaw = seat.rotation.y
        guest.vel = Vector2.ZERO
        guest.passing.speed = .0
    if not island_seat: return
    active = active and id==island_seat and slot==seat_slot
    _seat_depth = move_toward(_seat_depth,1. if active else .0,dt*1.9)
    if _seat_depth<=.0:
        leave_island_seat()
        return
    _seat_actor.position = _seat_from.lerp(_seat_to,smoothstep(.0,1.,_seat_depth))
    _seat_actor.rotation.y = lerp_angle(_seat_actor.rotation.y,_seat_yaw,1.-exp(-7.*dt))
    if not stool_stop: seated = _seat_depth>.29

func _unpack(actor, tint: int, resting: bool) -> void:
    chair = Props.Interiors.bramble_stool(tint) if actor.kind=="bramble" else Props.make("desk_chair",tint)
    if actor.kind=="bramble": _perch_actor = actor
    chair.name = "FieldSeat"
    actor.add_child(chair)
    _place = Vector2(actor.position.x,actor.position.z)
    if resting: return
    screen = MeshInstance3D.new()
    screen.name = "WebProjection"
    screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var panel := QuadMesh.new()
    panel.size = Vector2(2.52,1.88)
    screen.mesh = panel
    _paint = ShaderMaterial.new()
    _paint.shader = PROJECTOR
    # Draw before the cutaway depth pass (-1) so a faded tree does not
    # erase the glass when the camera passes behind it.
    _paint.render_priority = -2
    screen.material_override = _paint
    actor.add_child(screen)
    # The chair faces local +Z. Turn the quad back toward the seated eyes
    # with a small downward pitch, independent of head motion and camera.
    screen.rotation = Vector3(.15,PI,0.)
    _side = 1. if tint%2==0 else -1.
    _clock = .0

# Signed display coordinates, contact, two-handed reach. Leave pauses to
# read between a horizontal swipe, an upward flick and a two-paw spread.
func _gesture(t: float) -> Vector4:
    if t<1.74:
        var drag := smoothstep(.38,1.02,t)
        var reach := smoothstep(.0,.33,t)*(1.-smoothstep(1.16,1.66,t))
        return Vector4(_side*(.58-1.04*drag),-.18+.15*drag-.09*sin(PI*drag),reach,.0)
    if t<3.54:
        var flick := smoothstep(2.13,2.58,t)
        var reach := smoothstep(1.81,2.08,t)*(1.-smoothstep(2.7,3.19,t))
        return Vector4(_side*(.18+.12*flick),.327-.65*flick,reach,.0)
    var spread := smoothstep(4.04,4.59,t)
    var reach := smoothstep(3.59,3.98,t)*(1.-smoothstep(4.74,5.34,t))
    return Vector4(_side*(.054+.5*spread),-.056-.089*spread,reach,reach)

func _seat(game, work, guest: Dictionary, page: Texture2D, resting: bool, dt: float) -> void:
    var actor = guest.actor
    var active := page!=null or resting
    var rest_mode: bool = work.aside or resting
    if active and not unfolded:
        _unpack(actor,work.tint,rest_mode)
    # Fold the previous seat before switching between browsing and resting.
    if rest_mode == is_instance_valid(screen): active = false
    _depth = move_toward(_depth,1. if active else 0.,dt*(.82 if active else 1.65))
    unfolded = _depth>0.
    seated = _depth>.308
    if not unfolded:
        _put_away()
        return
    var settle := smoothstep(.01,.32,_depth)
    var lift := sin(PI*settle)
    var carry := 1.-settle
    # Unfold from the right paw, swing around the hip, then sit as the
    # wheels touch down. Play the same handoff in reverse when packing up.
    chair.position = Vector3(.29*carry+.266*lift,.57*carry,-.064+.355*carry-.092*lift)
    chair.rotation = Vector3(-.14*lift,-.98*lift,.24*lift)
    chair.scale = Vector3.ONE * (.012+.8*settle+.052*lift)
    if actor.kind=="bramble":
        # Swing the board below the lifted paws and land as the haunches tuck.
        var deck := chair as MeshInstance3D
        var support := Transform3D(chair.basis, Vector3.ZERO) * deck.get_aabb()
        chair.position.y = maxf(-support.position.y, .48 * carry * (1. - smoothstep(.20, .49, settle)))
        chair.position.x += .11 * lift * (1. - smoothstep(.36, .61, settle))
        chair.position.z += .14 * settle
        var takeoff := smoothstep(.010, .135, _depth)
        var arc := lerpf(.305, .237, smoothstep(.155, .67, _depth))
        var landing := smoothstep(.65, .78, _depth) * smoothstep(.86, .99, actor._sit)
        actor._perch_height = arc * takeoff * (1. - landing)
    if not is_instance_valid(screen):
        if not island_seat: actor.set_assignment("")
        return
    # Never leave the previous page on the glass while packing the chair.
    if not page:
        hide_page()
    elif page!=_feed:
        _feed = page
        _paint.set_shader_parameter("page",page)
    var display := smoothstep(.43,.98,_depth) if page else 0.
    var pulse := sin(PI*display)
    screen.visible = display>.008
    screen.scale = Vector3(.012+display+.115*pulse,.009+display*display+.44*pulse,1.)
    screen.position = Vector3(.14*_side,.73,.55).lerp(SCREEN_AT,display)
    screen.position.y += .009*sin(game.stage.clock*2.9)
    if display>.97: _clock = fmod(_clock+dt,5.83)
    var gesture := _gesture(_clock) if page else Vector4.ZERO
    _paint.set_shader_parameter("spread",display)
    _paint.set_shader_parameter("gesture",gesture)
    actor.set_assignment("browse")
    actor._field.lead = 1 if _side>0. else 0
    actor._field.gesture = gesture
    actor._field.projection = display
    actor._field.place_chair = carry

func update(game, work, guest: Dictionary, dt: float, page: Texture2D, can_review: bool) -> void:
    var actor = guest.actor
    var stopped: bool = work._reached and guest.passing.speed<.33 and not game.stage.editing
    var reading: String = work.station if stopped and work.action in ["read","search"] else ""
    if reading!=opened:
        if opened: game.stage.search_case(opened,false)
        opened = reading
        _search = .0
        if opened: game.stage.search_case(opened,true)
    if opened: _search += dt
    _sit_on_island(game.stage,work,guest,stopped,dt)
    var browsing: bool = stopped and not island_seat and page and work.look_at.is_finite()
    if unfolded and Vector2(actor.position.x,actor.position.z).distance_to(_place)>.29:
        work.reset_route()
        browsing = false
    if browsing and not unfolded:
        var aim: Vector3 = work.look_at-actor.position
        aim.y = 0.
        browsing = actor.global_basis.z.dot(aim.normalized())>.96
    var stool_stop: bool = actor.kind == "bramble" and not island_seat.is_empty()
    var resting: bool = stopped and not work.dismissed and (stool_stop or (work.aside and not island_seat))
    if browsing or resting or unfolded:
        _seat(game,work,guest,page if browsing else null,resting,dt)
        if unfolded and not stool_stop: return
    var pose: String = work.action
    var review_only: bool = can_review and work.confirmation.is_empty()
    var reduced_motion := false
    if actor.assignment == "balloon_attention" and actor._field.balloons.phase != Attention.Balloons.Phase.DONE:
        pose = "balloon_attention"
    elif work.window_attention:
        reduced_motion = Config.preferred(game.db.settings, "preferences.display", "reduced_motion", false)
        var toward_viewer: Vector3 = work.look_at - actor.position
        toward_viewer.y = 0.
        var facing_viewer: bool = stopped and work.waving_for_attention \
            and actor.global_basis.z.dot(toward_viewer.normalized()) > .9
        pose = "startled_run" if work.attention_running else ""
        if facing_viewer:
            match work.attention_routine:
                Attention.Routine.BALLOONS: pose = "balloon_attention"
                Attention.Routine.KNOCK: pose = "screen_knock"
                Attention.Routine.FAIRY: pose = "fairy_bottle"
                Attention.Routine.UMBRELLA: pose = "rain_umbrella"
                Attention.Routine.WAVE: pose = "attention_still" if reduced_motion else "question"
    elif work.seeking:
        pose = "confirm" if work.confirmation or review_only else "question"
    elif pose in ["stopping","failed","question","browse"]: pose = ""
    elif pose in ["start","retry"]: pose = "think"
    elif opened:
        pose = "rummage" if _search<1.43 or (pose=="search" and fmod(_search,3.3)<1.64) else "read"
    elif pose=="read" and not stopped and not work._reading_delivery: pose = "search"
    var launching: bool = pose == "balloon_attention" and actor.assignment != pose
    actor.set_assignment(pose)
    if pose=="confirm": actor._field.kit.present_review(review_only)
    if pose=="rain_umbrella":
        var umbrella = actor._field.umbrella
        if umbrella.hand != work.attention_hand or umbrella.reduced_motion != reduced_motion:
            umbrella.begin()
            actor._field.elapsed = .0
        umbrella.hand = work.attention_hand
        umbrella.reduced_motion = reduced_motion
        var thunder: Callable = game.sound.cue.bind("attention_thunder")
        if not umbrella.struck.is_connected(thunder):
            umbrella.struck.connect(thunder)
    if pose == "fairy_bottle":
        var fairy: Attention.Fairy = actor._field.fairy
        if fairy.hand != work.attention_hand: fairy.begin()
        fairy.hand = work.attention_hand
        fairy.camera = game.stage.camera
        var call_out: Callable = game.sound.cue.bind("attention_fairy")
        if not fairy.released.is_connected(call_out): fairy.released.connect(call_out)
    if pose=="screen_knock":
        var knock = actor._field.knock
        if knock.hand != work.attention_hand:
            knock.begin()
            actor._field.elapsed = .0
        knock.hand = work.attention_hand
        knock.camera = game.stage.camera
        var tap: Callable = game.sound.cue.bind("screen_knock")
        if not knock.tapped.is_connected(tap):
            knock.tapped.connect(tap)
    if pose=="balloon_attention":
        var balloons: Attention.Balloons = actor._field.balloons
        balloons.camera = game.stage.camera
        if launching: balloons.launch(work.attention_air.y - actor.global_position.y)
        var click: Callable = game.sound.cue.bind("attention_lantern")
        if not balloons.clicked.is_connected(click): balloons.clicked.connect(click)
