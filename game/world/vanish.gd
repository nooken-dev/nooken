extends Node3D
## Reuse the retired geometry for one short spell. Nothing here belongs to
## the spatial index, can receive input or is needed to finish the edit.
const EDGE := preload("res://world/vanish_edge.gdshader")
const WISPS := preload("res://world/vanish_wisps.gdshader")
const MAX_WISPS := 28
const SECONDS := 1.24
var _live := {}
var falling := {}
var _threads: ArrayMesh

func _ready():
    set_process(false)

# One shared mesh per effect pass. Its vertices carry a path/particle index,
# not a simulated position. A whole swirl and all its motes cost one draw.
func _weave() -> ArrayMesh:
    if _threads: return _threads
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for path in 39:
        var steps := 38 if path < 3 else 1
        for i in steps:
            for corner in [0,1,2,2,1,3]:
                st.set_uv(Vector2(float(i + (corner & 1))/steps, corner >> 1))
                st.add_vertex(Vector3(path, 0, 0))
    _threads = st.commit()
    _threads.custom_aabb = AABB(Vector3(-5,-3,-5),Vector3(10,12,10))
    return _threads

func _sparks(parent: Node3D) -> ShaderMaterial:
    var mesh := MeshInstance3D.new()
    mesh.mesh = _weave()
    mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var glow := ShaderMaterial.new()
    glow.shader = WISPS
    mesh.material_override = glow
    parent.add_child(mesh)
    return glow

func warmup(rack: Node3D, sample: Node3D):
    var edge := ShaderMaterial.new()
    edge.shader = EDGE
    _enchant(sample,edge)
    _sparks(rack)

# A visiting courier keeps its live rig, window and route. Scrub the same
# spell in either direction so a follow-up can interrupt a departure.
class Visit:
    var phase: float
    var actor
    var resident: bool
    var rest: Transform3D
    var shade: Node3D
    var shadow: Vector3
    var pivot: Node3D
    var glow: ShaderMaterial
    var edge: ShaderMaterial
    var height: float

    func advance(dt: float, leaving: bool) -> bool:
        phase = move_toward(phase,1. if leaving else 0.,dt/1.12)
        var lift := smoothstep(.16,.68,phase)
        var wind := smoothstep(.0,.31,phase)
        pivot.position.y = height*(.5+.08*wind+.4*lift)
        glow.set_shader_parameter("phase",phase)
        edge.set_shader_parameter("phase",minf(phase,.31)*(1.-lift) if resident else phase)
        # Pip is a permanent resident who puts a job down and stays home.
        if not resident:
            var angle := -.12*wind+2.48*lift*lift
            var size := maxf(.008,(1.+.069*sin(PI*wind))*(1.-lift))
            var centre := Vector3.UP*height*.5
            var twist := Basis(Vector3.UP,angle).scaled(Vector3.ONE*size)
            actor._model.transform = Transform3D(twist,Vector3.UP*pivot.position.y-twist*centre)*rest
            actor._model.visible = phase<.679
            shade.scale = shadow*size
        return phase==(1. if leaving else 0.)

    func clear():
        actor._model.transform = rest
        actor._model.show()
        shade.scale = shadow
        for mesh in actor._model.find_children("*","MeshInstance3D",true,false):
            if mesh.material_overlay==edge: mesh.material_overlay = null
        pivot.free()

func visit(actor, resident: bool, leaving: bool) -> Visit:
    var spell := Visit.new()
    spell.actor = actor
    spell.resident = resident
    spell.rest = actor._model.transform
    spell.shade = actor.get_node("Shade")
    spell.shadow = spell.shade.scale
    spell.phase = 0. if leaving else 1.
    spell.height = actor.pick_height()
    spell.pivot = Node3D.new()
    actor.add_child(spell.pivot)
    spell.glow = _sparks(spell.pivot)
    spell.glow.set_shader_parameter("extent",Vector2(.58,spell.height))
    spell.glow.set_shader_parameter("seed_angle",fposmod(float(actor.get_instance_id()),TAU))
    spell.edge = ShaderMaterial.new()
    spell.edge.shader = EDGE
    for mesh in actor._model.find_children("*","MeshInstance3D",true,false):
        if not mesh.material_overlay: mesh.material_overlay = spell.edge
    return spell

func _enchant(node: Node, edge: ShaderMaterial):
    if node is Light3D or node.name == &"Shade":
        node.hide()
        return
    if node is MeshInstance3D or node is MultiMeshInstance3D:
        node.material_overlay = edge
    for child in node.get_children(): _enchant(child,edge)

func take(id: String, prop: Node3D, data: Dictionary, lens: Camera3D) -> bool:
    if not prop.visible or DisplayServer.get_name()=="headless": return false
    var center: Vector3 = data.center
    var size: Vector3 = data.box.size
    var radius := size.length()*.5
    # Include partially visible pieces at the edge of the frame.
    for plane in lens.get_frustum():
        if plane.distance_to(center) > radius: return false
    var pivot := Node3D.new()
    add_child(pivot)
    pivot.position = center
    prop.reparent(pivot)
    var width := clampf(maxf(size.x,size.z)*.55,.26,3.)
    var height := clampf(size.y,.4,5.)
    var rise := .31 + .23 * height
    var sparks: ShaderMaterial
    var edge: ShaderMaterial
    if _live.size() < MAX_WISPS:
        edge = ShaderMaterial.new()
        edge.shader = EDGE
        _enchant(prop,edge)
        sparks = _sparks(pivot)
        sparks.set_shader_parameter("extent",Vector2(width,height))
        sparks.set_shader_parameter("seed_angle",fposmod(float(id.hash()),TAU))
    # The pulse ripples from the camera across a large selection.
    var delay := clampf((lens.global_position.distance_to(center)-3.)*.027,0.,.47)
    _live[id] = {"pivot":pivot,"prop":prop,"center":center,"rest":prop.transform,"size":size,
        "rise":rise,"edge":edge,"sparks":sparks,"time":-delay}
    set_process(true)
    return true

# Move the live prop, never a second copy. Its persisted position and hit
# box are already on the ground in case the scene closes during the flight.
class Fall:
    const GRAVITY := 13.
    var prop: Node3D
    var shade: Node3D
    var rest: Transform3D
    var start: Transform3D
    var from_slot: bool
    var time: float
    var duration: float
    var tilt: Vector3

    func launch(node: Node3D, source: Dictionary, mount: Variant, i: int):
        prop = node
        shade = prop.get_node_or_null("Shade")
        if shade: shade.hide()
        rest = prop.transform
        from_slot = mount == null
        var phase := float(i)*2.39996
        if from_slot:
            prop.hide()
            var size: Vector3 = source.size
            var offset := Vector3(sin(phase)*size.x*.32,cos(phase)*size.y*.22,size.z*.24)
            start = Transform3D(rest.basis, source.center + rest.basis*offset)
        elif mount is Node3D:
            # Trade the shelf miniature for the real prop at exactly the same
            # pose and scale. The miniature must not leave with the furniture.
            start = mount.global_transform
            mount.hide()
            prop.transform = start
        else:
            start = mount
            start.origin.y += .011
            prop.transform = start
        # Release in overlapping waves, even for a full drawer or drive.
        time = source.time - (.31 if from_slot else .18) - .037*(i%8)
        var lift := 1.7 + .55*sin(phase)
        var height := maxf(.01,start.origin.y-rest.origin.y)
        duration = (lift+sqrt(lift*lift+2.*GRAVITY*height))/GRAVITY
        tilt = Vector3(.42*cos(phase),.63*sin(phase+.6),.48*sin(phase))

    func advance(dt: float) -> bool:
        time += dt
        if time < 0.: return false
        prop.show()
        if time < duration:
            var t := time/duration
            var pose := start.interpolate_with(rest,t)
            pose.origin.y += .5*GRAVITY*time*(duration-time)
            pose.basis = pose.basis * Basis.from_euler(tilt*sin(PI*t))
            if from_slot: pose.basis = pose.basis.scaled(Vector3.ONE*lerpf(.22,1.,smoothstep(0.,.32,t)))
            prop.transform = pose
            return false
        # Two short rebounds, losing height and spin on each impact.
        var after := time-duration
        if after >= .29: return true
        var t := after/.19 if after < .19 else (after-.19)/.10
        var bounce := 4.*t*(1.-t)*(1. if after < .19 else .23)
        var pose := rest
        pose.origin.y += .074*bounce
        pose.basis = rest.basis * Basis.from_euler(-tilt*.19*bounce)
        prop.transform = pose
        if shade: shade.visible = bounce < .28
        return false

    func finish():
        if not is_instance_valid(prop): return
        prop.transform = rest
        prop.show()
        if shade: shade.show()

func release_items(groups: Dictionary, nodes: Dictionary):
    for source in groups:
        if not _live.has(source): continue
        var miniatures := {}
        for child in _live[source].prop.get_children():
            if child.has_meta(&"stored_id"): miniatures[child.get_meta(&"stored_id")] = child
        var i := 0
        for id in groups[source]:
            if not nodes.has(id): continue
            var fall := Fall.new()
            fall.launch(nodes[id],_live[source],miniatures.get(id,groups[source][id]),i)
            falling[id] = fall
            i += 1

func cancel(id: String):
    if not falling and not _live: return
    if falling.has(id):
        falling[id].finish()
        falling.erase(id)
    if _live.has(id):
        var pivot: Node3D = _live[id].pivot
        pivot.hide()
        pivot.queue_free()
        _live.erase(id)
    if not _live and not falling: set_process(false)

func clear():
    for id in _live.keys(): cancel(id)
    for id in falling.keys(): cancel(id)

func _process(dt: float):
    for id in falling.keys():
        if falling[id].advance(dt): cancel(id)
    for id in _live.keys():
        var v: Dictionary = _live[id]
        v.time += dt
        if v.time < 0.: continue
        var t: float = v.time / SECONDS
        if t >= 1.:
            cancel(id)
            continue
        var pull := smoothstep(.2,.684,t)
        var wind := smoothstep(.0,.33,t)
        var spin := -.105 * wind + 1.92 * pull * pull
        var scale_by := maxf(.0001, (1. + .049 * sin(PI * wind)) * (1. - pull))
        var pivot: Node3D = v.pivot
        pivot.position = v.center + Vector3.UP * v.rise * (.21 * wind + .79 * pull)
        var item: Node3D = v.prop
        item.visible = t < .681
        item.transform = Transform3D(Basis(Vector3.UP,spin).scaled(Vector3.ONE*scale_by), Vector3.ZERO) * v.rest
        if v.sparks:
            v.sparks.set_shader_parameter("phase",t)
            v.edge.set_shader_parameter("phase",t)
