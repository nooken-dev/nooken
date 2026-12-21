extends RefCounted
## Tabletop documents and studio machines share the island's six material
## palettes. The moving paper, motors and indicators respond only to a job.
const Kit=preload("res://features/objects/kit.gd")
const DISPLAY=preload("res://features/workshop/panel.gdshader")
const SURFACE=preload("res://assets/shaders/surface.gdshader")
const IDS=["pdf","sheet","model","mail","sorter","plotter","nas","toolbox"]
const SCREENS={
    "sorter":[Vector3(.184,.37,.1345),Vector2(.267,.129),0],
    "plotter":[Vector3(.204,.351,.170),Vector2(.235,.1321875),1],
    "nas":[Vector3(.128,.476,.318),Vector2(.274,.113),2],
}

static var _models:Dictionary={}
static var _panels:Dictionary={}
static var _photo:QuadMesh

static func make(kind:String,style:int=0)->Node3D:
    if not kind in IDS:
        push_error("Unknown workshop piece "+kind)
        return Node3D.new()
    if not _models.has(kind):
        _models[kind]=load("res://features/workshop/meshes/"+kind+".glb")
    var node:=(_models[kind] as PackedScene).instantiate() as Node3D
    Kit.set_style(node,style)
    if kind in SCREENS:_appliance(kind,node)
    return node

static func _appliance(kind:String,node:Node3D):
    node.set_meta("workshop",kind)
    var spec:Array=SCREENS[kind]
    if not _panels.has(kind):
        var quad:=QuadMesh.new()
        quad.size=spec[1]
        var material:=ShaderMaterial.new()
        material.shader=DISPLAY
        material.set_shader_parameter("mode",spec[2])
        material.set_shader_parameter("aspect",quad.size.aspect())
        quad.material=material
        _panels[kind]=quad
    var screen:=MeshInstance3D.new()
    screen.name="Screen"
    screen.mesh=_panels[kind]
    screen.position=spec[0]
    screen.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    screen.material_override=screen.mesh.material.duplicate()
    node.add_child(screen)
    var led:=StandardMaterial3D.new()
    led.emission_enabled=true
    led.albedo_color=Color("ffba4f")
    led.emission=Color("ff932a")
    led.emission_energy_multiplier=.54
    node.get_node("Indicator").material_override=led
    for part in ["Input","Paper"]:
        var piece:=node.get_node_or_null(part) as Node3D
        if piece:piece.set_meta("rest",piece.position)
    if kind=="plotter":
        if not _photo:
            _photo=QuadMesh.new()
            _photo.size=Vector2(.392,.2205)
            var sample:=ShaderMaterial.new()
            sample.shader=Kit.POSTCARD
            sample.set_shader_parameter("aspect",_photo.size.aspect())
            sample.set_shader_parameter("paper",true)
            sample.set_shader_parameter("scene",4)
            _photo.material=sample
        var print_face:=MeshInstance3D.new()
        print_face.name="Artwork"
        print_face.mesh=_photo
        print_face.rotation.x=-PI*.5
        print_face.position=Vector3(0.,.0038,-.011)
        print_face.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        node.get_node("Paper").add_child(print_face)

## Optional full-colour photo on the physical plotter output. The native file
## remains untouched. Passing null restores the sample print.
static func set_print(node:Node3D,texture:Texture2D)->void:
    if not is_instance_valid(node):return
    var print_face:=node.get_node_or_null("Paper/Artwork") as MeshInstance3D
    if not print_face:return
    if not texture or texture.get_height()<1 or texture.get_width()<1:
        print_face.material_override=null
        return
    var mat:=ShaderMaterial.new()
    mat.shader=SURFACE
    mat.set_shader_parameter("artwork",texture)
    mat.set_shader_parameter("ratio",_photo.size.aspect()/texture.get_size().aspect())
    mat.set_shader_parameter("mat",Color("fff7e2"))
    print_face.material_override=mat

## Safe to retrigger while an earlier sheet is still in the rollers.
static func pulse(node:Node3D)->void:
    if not is_instance_valid(node) or not node.has_meta("workshop") or not node.is_inside_tree():return
    if node.has_meta("motion"):
        var previous:Tween=node.get_meta("motion")
        if previous.is_valid():
            # Let the current sheet finish. A burst of jobs should speed up
            # the feed, never flick the carriage back to its start each frame.
            node.set_meta("queued",mini(2,int(node.get_meta("queued",0))+1))
            previous.set_speed_scale(1.56)
            return
    var motion:=node.create_tween()
    node.set_meta("motion",motion)
    if int(node.get_meta("queued",0))>0:motion.set_speed_scale(1.56)
    var screen:=node.get_node("Screen") as MeshInstance3D
    if not screen.material_override:screen.material_override=screen.mesh.material.duplicate()
    motion.tween_method(_pose.bind(node),0.,1.,1.38 if node.get_meta("workshop")!="nas" else 1.04)
    motion.tween_callback(_settled.bind(node))

static func _settled(node:Node3D):
    node.remove_meta("motion")
    var queued:=int(node.get_meta("queued",0))
    if queued>0:
        node.set_meta("queued",queued-1)
        pulse(node)

static func _pose(t:float,node:Node3D):
    var kind:String=node.get_meta("workshop")
    var pressure:=smoothstep(.015,.305,t)-smoothstep(.427,.745,t)
    var spin:=smoothstep(.083,.827,t) if t<1. else 0.
    var glow:=smoothstep(0.,.154,t)-smoothstep(.807,1.,t)
    var led:=node.get_node("Indicator").material_override as StandardMaterial3D
    led.albedo_color=Color("ffba4f").lerp(Color("86ffe1"),glow)
    led.emission=Color("ff932a").lerp(Color("2dfbad"),glow)
    led.emission_energy_multiplier=.54+glow*(1.59+.69*sin(t*33.))
    var face:=node.get_node("Screen").material_override as ShaderMaterial
    if face and face.shader==DISPLAY:face.set_shader_parameter("pulse",t if t<1. else 0.)
    if kind=="nas":
        node.get_node("Fan").rotation.z=-TAU*3.*spin
        node.get_node("Needle").rotation.z=glow*(-.72+.387*sin(21.*t))
        return
    var inlet:=node.get_node("Input") as Node3D
    var output:=node.get_node("Paper") as Node3D
    var feed:=smoothstep(.09,.498,t)-smoothstep(.666,.963,t)
    var draw_back:=smoothstep(0.,.185,t)
    var advance:=smoothstep(.238,.769,t)
    var settle:=smoothstep(.884,1.,t)
    var travel:=.129 if kind=="sorter" else .193
    var extension:=.123 if kind=="sorter" else .066
    var home:Vector3=inlet.get_meta("rest")
    inlet.position=home+Vector3(0.,-.126,.016)*feed
    var origin:Vector3=output.get_meta("rest")
    output.position.z=origin.z-travel*draw_back+(travel+extension)*advance-extension*settle
    if kind=="sorter":
        node.get_node("Lever").rotation.x=.994*pressure
        node.get_node("Wheel").rotation.x=-TAU*spin
    else:node.get_node("Roller").rotation.x=TAU*spin
