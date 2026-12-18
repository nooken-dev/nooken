extends RefCounted
## A worker borrows a lid and unpacks a seat and light field. These props
## belong to the visit, never to the saved scene, inventory or undo stack.
const Props = preload("res://world/props.gd")
const PROJECTOR = preload("res://world/worker_projection.gdshader")
const POINTER = preload("res://world/worker_pointer.gdshader")
var _pointers: Array[MeshInstance3D] = []
var opened := ""
var seated := false
var unfolded := false
var chair: Node3D
var screen: MeshInstance3D
var _paint: ShaderMaterial
var _feed: Texture2D
var _depth := 0.
var _search := 0.
var _place := Vector2.INF
var _clock := .0
var _side := 1.

func clear(world) -> void:
    if opened: world.search_case(opened,false)
    opened = ""
    _search = 0.
    _depth = 0.
    seated = false
    unfolded = false
    _put_away()

func _put_away() -> void:
    if is_instance_valid(chair): chair.free()
    if is_instance_valid(screen): screen.free()
    for pointer in _pointers:
        if is_instance_valid(pointer): pointer.free()
    _pointers.clear()
    _feed = null
    _paint = null

func _unpack(actor, camera: Camera3D, tint: int) -> void:
    chair = Props.make("desk_chair",tint)
    chair.name = "FieldSeat"
    actor.add_child(chair)
    screen = MeshInstance3D.new()
    screen.name = "WebProjection"
    screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var panel := QuadMesh.new()
    panel.size = Vector2(2.52,1.88)
    screen.mesh = panel
    _paint = ShaderMaterial.new()
    _paint.shader = PROJECTOR
    screen.material_override = _paint
    actor.add_child(screen)
    var ribbon := QuadMesh.new()
    for i in 2:
        var pointer := MeshInstance3D.new()
        pointer.mesh = ribbon
        pointer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        pointer.extra_cull_margin = 2.8
        var paint := ShaderMaterial.new()
        paint.shader = POINTER
        paint.render_priority = 1
        pointer.material_override = paint
        actor.add_child(pointer)
        _pointers.append(pointer)
    # Keep the panel in front of the reader, turned out like a second
    # monitor. The glass is legible from both sides when the player orbits.
    var viewer: Vector3 = actor.global_basis.inverse()*camera.global_basis.z
    _side = 1. if viewer.x>=0. else -1.
    _clock = .0
    var angle := lerpf(atan2(viewer.x,viewer.z),_side*PI,.39)
    screen.rotation = Vector3(-.14,angle,.0)
    _place = Vector2(actor.position.x,actor.position.z)

func _live_texture(game, token: String, computer: String) -> Texture2D:
    if not token or not game.feeds.nested: return null
    var slot: int = game.monitors.workspace.slot_for(token)
    if slot<0: return null
    var client: Dictionary = game.feeds.info(slot)
    if client.get("token")!=token or client.get("computer")!=computer or client.get("kind") not in ["firefox","chrome"]: return null
    if client.get("state")!="live" or client.get("suspended",false): return null
    return game.feeds.texture(slot)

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

func _point(actor, gesture: Vector4, display: float) -> void:
    for i in 2:
        var ray := _pointers[i]
        var energy := (gesture.z if i==0 else gesture.w)*display
        ray.visible = energy>.01
        if not ray.visible: continue
        var hand: int = actor._field.lead if i==0 else 1-actor._field.lead
        ray.position = actor._model.transform*actor._palms[hand]
        # Invert the glass shader's UV mapping to find the contact in 3D.
        var contact := Vector3(-gesture.x if i==0 else gesture.x,.055-gesture.y,.0)
        var to := screen.transform*(contact*1.26)
        ray.material_override.set_shader_parameter("target",to-ray.position)
        ray.material_override.set_shader_parameter("energy",energy)

func _browse(game, work, guest: Dictionary, active: bool, dt: float) -> void:
    var actor = guest.actor
    if active and not unfolded:
        _unpack(actor,game.stage.camera,work.tint)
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
    var display := smoothstep(.43,.98,_depth)
    var pulse := sin(PI*display)
    screen.visible = display>.008
    screen.scale = Vector3(.012+display+.115*pulse,.009+display*display+.44*pulse,1.)
    screen.position = Vector3(.14*(1.-display),.73+display*.49+.009*sin(game.stage.clock*2.9),.55+display*1.09)
    if display>.97: _clock = fmod(_clock+dt,5.83)
    var gesture := _gesture(_clock)
    _paint.set_shader_parameter("spread",display)
    _paint.set_shader_parameter("gesture",gesture)
    # The compositor already updates this very texture on damage. Never
    # capture the desktop, copy pixels or substitute another window by slot.
    var image := _live_texture(game,work.browser_token,work.computer)
    if image!=_feed:
        _feed = image
        _paint.set_shader_parameter("page",image)
        _paint.set_shader_parameter("live",image!=null)
    actor.set_assignment("browse")
    actor._field.lead = 1 if _side>0. else 0
    actor._field.gesture = gesture
    actor._field.projection = display
    actor._field.place_chair = carry
    _point(actor,gesture,display)

func update(game, work, guest: Dictionary, dt: float) -> void:
    var actor = guest.actor
    var stopped: bool = work._reached and guest.passing.speed<.33 and not game.stage.editing
    var reading: String = work.station if stopped and work.action in ["read","search"] else ""
    if reading!=opened:
        if opened: game.stage.search_case(opened,false)
        opened = reading
        _search = .0
        if opened: game.stage.search_case(opened,true)
    if opened: _search += dt
    var browsing: bool = stopped and work.action=="web" and work.look_at.is_finite()
    if unfolded and Vector2(actor.position.x,actor.position.z).distance_to(_place)>.29:
        work.reset_route()
        browsing = false
    if browsing and not unfolded:
        var aim: Vector3 = work.look_at-actor.position
        aim.y = 0.
        browsing = actor.global_basis.z.dot(aim.normalized())>.96
    if browsing or unfolded:
        _browse(game,work,guest,browsing,dt)
        if unfolded: return
    var pose: String = work.action
    if work.seeking:
        pose = "confirm" if work.confirmation else "question"
    elif pose in ["stopping","failed","question","web"]: pose = ""
    elif pose in ["start","retry"]: pose = "think"
    elif opened:
        pose = "rummage" if _search<1.43 or (pose=="search" and fmod(_search,3.3)<1.64) else "read"
    elif pose=="read" and not stopped and not work._reading_delivery: pose = "search"
    actor.set_assignment(pose)
