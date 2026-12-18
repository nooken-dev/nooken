extends Node3D
## One curved refracting surface, one batch of wind and a flock of leaves.
## Everything is prepared once, then culled with the flight between trips.
const FLOW = preload("res://world/gust.gdshader")
const LENS = preload("res://world/wormhole.gdshader")
const LEAVES := 54
const GATE := Vector3(0.,.19,1.55)
const SIDES := 112
const RINGS := 44
# Each entry is [shader group, count, segments].
const STRIPS := [
    [0,21,48], [3,3,52], [7,32,12], [2,124,1], [6,140,1], [8,88,1]
]
const PLANTS := ["pear_tree","fir","cherry_tree","flowers","bush","hedge","sunflowers","palm"]
var _flow := ShaderMaterial.new()
var _lens := ShaderMaterial.new()
var throat := MeshInstance3D.new()
var _leaves := MultiMesh.new()
var _glow := OmniLight3D.new()
var _fill := OmniLight3D.new()
var _plants := []


func _ready() -> void:
    _lens.shader = LENS
    # Render after cutaways and weather. A translucent tree cannot leak
    # into the throat during the switch between rooms.
    _lens.render_priority = 1
    throat.name = "Wormhole"
    throat.mesh = _tunnel()
    throat.material_override = _lens
    throat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    # Vertex displacement can carry the last wave beyond the closed lip.
    throat.extra_cull_margin = 2.
    throat.position = GATE
    add_child(throat)
    var stream := SurfaceTool.new()
    stream.begin(Mesh.PRIMITIVE_TRIANGLES)
    var index := 0
    # Strip geometry is swept into spirals in the vertex shader.
    for spec in STRIPS:
        var segments: int = spec[2]
        for i in spec[1]:
            for j in segments+1:
                for edge in [-1.,1.]:
                    stream.set_uv(Vector2(float(j)/segments,edge))
                    stream.add_vertex(Vector3(spec[0],i,0.))
                if j:
                    for offset in [-2,-1,0,0,-1,1]: stream.add_index(index+offset)
                index += 2
    _flow.shader = FLOW
    _flow.render_priority = 2
    var trails := MeshInstance3D.new()
    trails.mesh = stream.commit()
    trails.material_override = _flow
    var leaves := MultiMeshInstance3D.new()
    _leaves.transform_format = MultiMesh.TRANSFORM_3D
    _leaves.use_colors = true
    _leaves.mesh = _leaf()
    _leaves.instance_count = LEAVES
    leaves.multimesh = _leaves
    for node in [trails,leaves]:
        node.custom_aabb = AABB(Vector3(-5.,-5.,-7.),Vector3(10.,10.,12.))
        node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(node)
    _glow.light_color = Color("52e2ff")
    _glow.omni_range = 3.75
    _glow.shadow_enabled = false
    add_child(_glow)
    _fill.light_color = Color("ffdaac")
    _fill.omni_range = 3.8
    _fill.shadow_enabled = false
    add_child(_fill)


# Sweep a flared lip into a tapering tube, far end first. The two halves
# share the ring at v=0. The outer skirt lies in the island and refracts it.
func _tunnel() -> ArrayMesh:
    var mesh := SurfaceTool.new()
    mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
    var row := SIDES+1
    for j in RINGS+15:
        var v := 1.-float(j)/RINGS if j<=RINGS else -float(j-RINGS)*.09
        var radius := 1.-v
        var z := .16*exp(-21.*v*v)
        if v>=0.:
            radius = (.72+.28*exp(-13.*v))*(1.-pow(v,1.54))
            z = .16-6.9*pow(v,1.87)
        for i in row:
            var u := float(i)/SIDES
            var a := u*TAU
            mesh.set_uv(Vector2(u,v))
            mesh.add_vertex(Vector3(cos(a)*radius,sin(a)*radius,z))
            if j and i:
                var at := j*row+i
                for offset in [-row-1,-1,0,-row-1,0,-row]: mesh.add_index(at+offset)
    return mesh.commit()


func _leaf() -> ArrayMesh:
    var leaf := SurfaceTool.new()
    leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
    var mat := StandardMaterial3D.new()
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.vertex_color_use_as_albedo = true
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    leaf.set_material(mat)
    for side in [-1.,1.]:
        var base := Vector3.ZERO
        var rim := Vector3.ZERO
        for j in 6:
            var f := float(j)/5.
            var curve := sin(f*PI)
            var spine := Vector3(0.,.18*curve,2.*f-1.)
            var tip := spine + Vector3(.49*side,.24,0.)*curve
            if j:
                for v in [base,rim,tip,tip,spine,base]:
                    leaf.set_color(Color("faffac") if v.x==0. else (Color("448c44") if side<0 else Color("80ba50")))
                    leaf.add_vertex(v)
            base = spine
            rim = tip
    return leaf.commit()


func gather(stage) -> void:
    for id in stage.nodes:
        if stage.boxes[id].kind in PLANTS:
            var tree: Node3D = stage.nodes[id]
            _plants.append([tree,tree.basis])


func reset() -> void:
    for entry in _plants:
        if is_instance_valid(entry[0]): entry[0].basis = entry[1]
    _plants.clear()


func gust(t: float, through: float, exiting: bool, anchor: Vector3) -> void:
    # The pressure wave moves independently of the aperture. Send it out
    # before the first opening and let it outlive the closing seam.
    var travel := clampf((t-.758)/.242 if exiting else t/.314,.0,1.)
    var wake := smoothstep(.0,.17,travel)*(1.-smoothstep(.51,1.,travel))
    var opening := smoothstep(.042,.265,t)*(1.-smoothstep(.675,.909,t))
    var air := smoothstep(.017,.235,t)*(1.-smoothstep(.67,.923,t))
    var landing := clampf((t-.773)*4.5,0.,1.)
    var burst := sin(PI*landing)
    var side := -1. if exiting else 1.
    var direction := basis.z*side
    for entry in _plants:
        var tree: Node3D = entry[0]
        if not is_instance_valid(tree): continue
        var delta: Vector3 = anchor-tree.position
        delta.y = 0.
        var d := delta.length()
        var base: Basis = entry[1]
        if d > 7.6:
            if tree.basis != base: tree.basis = base
            continue
        var wave := (1.-smoothstep(1.2,7.6,d))*(1.-through)
        # A shear increases displacement up the trunk while the roots
        # and their contact shadow remain fixed to the ground.
        var wind := (direction*.77+delta.normalized()*.46)*air*(.26+.053*sin(34.*t-d))
        wind -= delta.normalized()*.19*burst*sin(landing*6.8-d*.32)
        base.y += wind*wave
        tree.basis = base
    _flow.set_shader_parameter("phase",t)
    _flow.set_shader_parameter("through",through)
    _flow.set_shader_parameter("wind",air)
    _flow.set_shader_parameter("bank",side)
    # The opening faces the flight path. During the dive both ends align
    # with the same camera axis, so the tunnel continues across a scene swap.
    var yaw := -side*(PI*.5+.98*(1.-through))
    var size := maxf(.002,opening*(.99+.045*sin(PI*t)+.7*through))
    throat.basis = Basis.from_euler(Vector3(-.157,yaw,0.))
    _flow.set_shader_parameter("mouth",throat.basis)
    _flow.set_shader_parameter("aperture",size)
    _lens.set_shader_parameter("aperture",size)
    _lens.set_shader_parameter("wavefront",Vector2(3.46*travel,wake))
    _lens.set_shader_parameter("phase",t)
    _lens.set_shader_parameter("dive",through)
    _lens.set_shader_parameter("strength",smoothstep(.015,.94,opening))
    _glow.position = Vector3(0.,.13,1.46).lerp(Vector3(0.,-1.34,-.27),landing)
    _glow.light_energy = air*(2.5+.19*sin(t*39.)) + burst*.81
    _fill.position = Vector3(-1.8*side,.24,-1.05*side)
    _fill.light_energy = air*1.65
    for i in LEAVES:
        var seed := fposmod(i*.618034,1.)
        var f := fposmod(i*.337+side*t*(1.84+seed*.92),1.)
        var spin := i*2.4 + (f*5.6+side*t*3.2)*(1.+.41*seed)
        var radius := sqrt(1.-f)*(.96+1.31*seed)
        var pos := Vector3(radius*cos(spin),radius*sin(spin),lerpf(-4.2,1.56,f))
        var size_leaf := (.047+.081*seed)*sin(PI*f)*air*(1.-smoothstep(.53,.92,through))
        if i%3==0:
            var a := i*2.4+landing*1.1
            var r := .32+landing*(1.9+seed*1.59)
            pos = Vector3(cos(a)*r,-1.74+burst*(.49+seed*.86),sin(a)*r)
            size_leaf = (.06+.08*seed)*burst
        pos.y = maxf(pos.y, -1.74)
        var axes := Basis.from_euler(Vector3(t*19.+i,i*3.+t*8.,spin)).scaled(Vector3.ONE*maxf(.0001,size_leaf))
        _leaves.set_instance_transform(i,Transform3D(axes,pos))
        _leaves.set_instance_color(i,Color("ffb146") if i%5==0 else Color("bbff75"))
