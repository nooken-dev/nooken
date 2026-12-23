extends PanelContainer
## A small peephole view. Only this isolated portrait is visible before
## admission. It stops rendering once the visitor has finished knocking.
const U = preload("res://ui/paint.gd")
const Actor = preload("res://world/people/actor.gd")
const KNOCK := .34
const RING := 1.01
signal decided(allow: bool)
var elapsed := .0
var let_in: Button
var later: Button
var bell: TextureRect
var view: SubViewport
var caller: Actor

func setup(work, project: String) -> void:
    name = "FrontDoor"
    mouse_filter = MOUSE_FILTER_STOP
    add_theme_stylebox_override("panel",U.plate(U.PAPER,U.R_GROUP,U.LG,U.MD,8))
    var box := U.col(self,U.MD)
    var row := U.row(box)
    _portrait(row,work)
    var details := U.stretch(U.col(row,0,BoxContainer.ALIGNMENT_CENTER))
    var heading := U.row(details,U.SNUG)
    bell = U.glyph(heading,"bell",U.ICON_SM,U.PINE)
    bell.pivot_offset = Vector2(9,3)
    U.txt(heading,L10n.text("At your door"),U.CAPTION,U.PINE,U.HEAVY)
    U.trim(U.txt(details,work.source,U.LEAD,U.INK,U.HEAVY))
    U.trim(U.txt(details,project,U.CAPTION,U.SOFT,U.REGULAR))
    var choices := U.row(box,U.SM)
    later = U.button(choices,L10n.text("Not now"),decided.emit.bind(false),U.FOG,U.INK,"",U.TOOL)
    later.name = "NotNow"
    let_in = U.button(choices,L10n.text("Let in"),decided.emit.bind(true),U.PINE,U.WHITE,"home",U.TOOL)
    let_in.name = "LetIn"
    U.stretch(later)
    U.stretch(let_in)
    let_in.disabled = true
    later.disabled = true
    let_in.accessibility_name = L10n.text("Let ")+work.source+L10n.text(" into this room")
    later.accessibility_name = L10n.text("Leave ")+work.source+L10n.text(" outside")
    custom_minimum_size.x = 304
    U.anchor(self,PRESET_TOP_RIGHT,Vector2.ZERO,Vector2(-24,153))
    modulate.a = 0.

func _portrait(row: Control, work) -> void:
    view = SubViewport.new()
    view.own_world_3d = true
    view.size = Vector2i(184,184)
    view.transparent_bg = true
    view.msaa_3d = Viewport.MSAA_2X
    view.render_target_update_mode = SubViewport.UPDATE_ONCE
    add_child(view)
    var camera := Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = 1.33 if work.model=="axolotl" else (1.22 if work.model=="rabbit" else 1.09)
    camera.position = Vector3(0,.99 if work.model=="rabbit" else .92,2.7)
    var env := Environment.new()
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("fff8ee")
    env.ambient_light_energy = .82
    camera.environment = env
    view.add_child(camera)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-37,-32,0)
    sun.light_energy = 1.1
    view.add_child(sun)
    caller = Actor.new()
    view.add_child(caller)
    caller.setup(work.model,work.outfit)
    caller.set_agent_outfit(work.palette,work.accessory)
    caller.set_interest(camera.position)
    var frame := U.sheet(row,U.MINT,U.R_CARD,0,0)
    frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
    U.texture(frame,view.get_texture(),78.)

func advance(dt: float, sound) -> void:
    if elapsed>=2.: return
    var before := elapsed
    elapsed += dt
    if before<KNOCK and elapsed>=KNOCK: sound.cue("knock")
    if before<RING and elapsed>=RING:
        sound.cue("doorbell")
        let_in.disabled = false
        later.disabled = false
    var slide := 1.-smoothstep(.0,.29,elapsed)
    modulate.a = 1.-slide
    offset_right = -24.+42.*slide
    offset_left = offset_right-304.
    var ring := maxf(elapsed-RING,0.)
    bell.rotation = .56*sin(34.*ring)*exp(-5.5*ring)
    # Plant the knuckles twice, then reach a little lower to press the bell.
    # Work in the same shoulder space as the task and notebook poses.
    var tap := .0
    for beat: float in [KNOCK,KNOCK+.205,RING]:
        tap += 1.-smoothstep(.0,.11,absf(elapsed-beat))
    var reach := smoothstep(.1,.27,elapsed)*(1.-smoothstep(1.07,1.38,elapsed))
    caller.rotation.y = .31*reach
    caller.position.z = .046*tap
    caller.pose(0.,"",dt)
    var paw := Vector3(.38,.38-.14*smoothstep(.66,.94,elapsed),.13+.23*tap)
    caller._solve_arm(caller._part.ArmR,caller._part.ForearmR,caller._part.HandR,paw,reach,0.)
    view.render_target_update_mode = SubViewport.UPDATE_ONCE
