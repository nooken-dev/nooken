extends RefCounted
## All poses are local to the furniture, so a rotated or newly placed U1
## follows a new reading without rebuilding its model or changing collision.
const Reading=preload("res://devices/reading.gd")
const Relief=preload("res://devices/relief.gd")
const LCD=preload("res://devices/display.gdshader")
const PRINT=preload("res://devices/relief.gdshader")
const SPAN_MM=270.
const BED_TRAVEL=.426
const MINT=Color("5cf0bd")
const AMBER=Color("ffd361")
const CORAL=Color("fe8758")

static func hub(node:Node3D,linked:bool):
    if node.get_meta("paired",-1)==int(linked):return
    node.set_meta("paired",int(linked))
    var indicator:=node.get_node("Indicator") as MeshInstance3D
    var led:=StandardMaterial3D.new()
    led.albedo_color=MINT if linked else Color("668783")
    led.emission_enabled=linked
    led.emission=MINT
    led.emission_energy_multiplier=1.35
    indicator.material_override=led
    if linked:_display(node,6,MINT)
    else:node.get_node("Screen").material_override=null

static func _display(node:Node3D,mode:int,tint:Color,progress:=0.,preview:Texture2D=null):
    var panel:=node.get_node("Screen") as MeshInstance3D
    var material:=panel.material_override as ShaderMaterial
    if not material or material.shader!=LCD:
        material=ShaderMaterial.new()
        material.shader=LCD
        panel.material_override=material
    material.set_shader_parameter("status",mode)
    material.set_shader_parameter("accent",tint)
    material.set_shader_parameter("progress",progress)
    material.set_shader_parameter("has_image",preview!=null)
    material.set_shader_parameter("preview",preview)

static func _print(bed:Node3D,s:Reading,room:float)->MeshInstance3D:
    var part:=bed.get_node_or_null("Print") as MeshInstance3D
    if not s.preview or not s.has_job():
        if part:part.free()
        return null
    if part and part.get_meta("image_path","")!=s.image_path:
        part.free()
        part=null
    if not part:
        var relief:=Relief.model(s.image_path,s.preview)
        if not relief:return null
        part=MeshInstance3D.new()
        part.name="Print"
        part.mesh=relief
        part.set_meta("image_path",s.image_path)
        part.position.y=.0069
        bed.add_child(part)
        var finish:=ShaderMaterial.new()
        finish.shader=PRINT
        finish.set_shader_parameter("thumbnail",s.preview)
        part.material_override=finish
    var fraction:=s.build_fraction()
    # Fit the miniature below the nozzle at the reported Z height. Its
    # thickness is decorative. The actual model dimensions are on the phone.
    var full:=clampf(BED_TRAVEL*s.height/SPAN_MM,.06,BED_TRAVEL) if s.height>0. else .308
    var pose:=minf(full,maxf(.001,room)/maxf(fraction,.001))
    var wide:=clampf(full*float(part.mesh.get_meta("aspect",1.)),.103,.483)
    part.scale=Vector3(wide,pose,minf(wide*.7,.305))
    part.material_override.set_shader_parameter("filament",s.reel(s.active_tool))
    part.material_override.set_shader_parameter("complete",fraction)
    return part

static func printer(node:Node3D,s:Reading,animate:bool):
    var old:Tween=node.get_meta("travel",null) if node.has_meta("travel") else null
    if old and old.is_valid():old.kill()
    var carriage:=node.get_node("Carriage") as Node3D
    var rails:=node.get_node("Rails") as Node3D
    var bed:=node.get_node("Bed") as Node3D
    var head:=Vector3(0.,.784,.064)
    var room:=BED_TRAVEL
    match s.state:
        "printing":_display(node,2,MINT,s.progress,s.preview)
        "paused":_display(node,3,AMBER,s.progress,s.preview)
        "complete":_display(node,4,MINT)
        "standby":_display(node,1,MINT)
        "unknown":node.get_node("Screen").material_override=null
        _:_display(node,5,AMBER if s.state in ["cancelled","not ready"] else CORAL)
    for i in 4:node.get_node("Dock"+str(i)).visible=not(s.working() and s.active_tool==i)
    if s.position.is_finite() and (s.working() or s.state in ["complete","standby","cancelled"]):
        # The game faces +Z. Moonraker Y increases away from that face.
        head.x=lerpf(-.245,.245,clampf(s.position.x/SPAN_MM,0.,1.))
        head.z=lerpf(.275,-.094,clampf(s.position.y/SPAN_MM,0.,1.))
        room=BED_TRAVEL*clampf(s.position.z/SPAN_MM,0.,1.)
        if s.preview and s.state=="complete":
            var full:=clampf(BED_TRAVEL*s.height/SPAN_MM,.06,BED_TRAVEL) if s.height>0. else .308
            room=maxf(room,full)
    elif s.working():
        room=BED_TRAVEL*s.build_fraction()
    var next_y:=.655-room
    var part:=_print(bed,s,room)
    var rail_z:=head.z-.001
    if not animate:
        carriage.position=head
        rails.position.z=rail_z
        bed.position.y=next_y
        return
    var tween:=node.create_tween().set_parallel(true)
    node.set_meta("travel",tween)
    tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
    tween.tween_property(carriage,"position",head,.66)
    tween.tween_property(rails,"position:z",rail_z,.66)
    tween.tween_property(bed,"position:y",next_y,.66)
    if part and bed.position.y>next_y:
        # The platform must descend before a taller layer can occupy that space.
        tween.tween_property(part,"scale:y",part.scale.y,.66).from(part.scale.y*maxf(.001,.655-bed.position.y)/maxf(.001,room))
