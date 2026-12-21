extends TextureRect
## The open case uses the same meshes and shelf-local transforms as the island.
## Only changes to its contents, a turn or moving the preview redraw this view.
const U=preload("res://ui/paint.gd")
const Props=preload("res://world/props.gd")
const Levels=preload("res://runtime/display_levels.gd")
var db
var rack:=""
var scene:=SubViewport.new()
var lens:=Camera3D.new()
var backdrop:=ColorRect.new()
var stand:=Node3D.new()
var frame:=preload("res://ui/drop_target.gd").new()
var pieces:Dictionary={}
var ghost:Node3D
var sample:=""
var focus:=""
var missing:=false
var rear:=false
var zoom:=2.62
var view_height:=1.15
var cam_turn:Tween
var solids:Dictionary

func setup(database,id:String,from_back:=false):
    db=database
    rack=id
    rear=from_back
    mouse_filter=Control.MOUSE_FILTER_STOP
    expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    stretch_mode=TextureRect.STRETCH_SCALE
    texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
    material=ShaderMaterial.new()
    material.shader=preload("res://features/models/window.gdshader")
    scene.world_3d=World3D.new()
    scene.gui_disable_input=true
    scene.handle_input_locally=false
    scene.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
    scene.render_target_update_mode=SubViewport.UPDATE_DISABLED
    scene.msaa_3d=Viewport.MSAA_4X
    add_child(scene)
    var env:=Environment.new()
    env.background_mode=Environment.BG_CANVAS
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("fff8f3")
    env.ambient_light_energy=.54
    env.ssao_enabled=true
    env.ssao_radius=.18
    env.ssao_intensity=1.85
    env.ssao_power=1.5
    scene.world_3d.environment=env
    backdrop.material=preload("res://features/models/backdrop.gd").material()
    scene.add_child(backdrop)
    _softbox(Vector3(2.5,-4,-3.2),U.color(&"display_view.setup_paint"),1.21,true)
    _softbox(Vector3(-2,-1.6,-1),U.color(&"display_view.setup_paint_2"),.49,false)
    _softbox(Vector3(-1,-2,3),U.color(&"display_view.setup_paint_3"),1.04,false)
    lens.projection=Camera3D.PROJECTION_ORTHOGONAL
    lens.near=.1
    lens.far=12.
    scene.add_child(lens)
    scene.add_child(stand)
    stand.rotation.y=PI if rear else 0.
    var body=Props.make("display_rack",db.objects[rack].style)
    stand.add_child(body)
    solids={"box":_box(db.spec(id))}
    solids.sections=Levels.sections(solids.box,db.spec(id).shelves)
    texture=scene.get_texture()
    add_child(frame)
    U.fill(frame)
    resized.connect(_fit)
    refresh()

func _softbox(dir:Vector3,colour:Color,energy:float,shadows:bool):
    var source:=DirectionalLight3D.new()
    source.light_color=colour
    source.light_energy=energy
    source.light_angular_distance=4.1 if shadows else 0.
    source.shadow_enabled=shadows
    source.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
    source.directional_shadow_max_distance=10.
    source.shadow_normal_bias=.83
    source.shadow_opacity=.53
    source.basis=Basis.looking_at(dir)
    scene.add_child(source)

func _fit():
    if minf(size.x,size.y)<1.:return
    var pixels:=U.pixel_rect(self).size
    var scale_by=minf(1.7,1560./maxi(1,pixels.x))
    scene.size=Vector2i(maxi(4,roundi(pixels.x*scale_by)),maxi(4,roundi(pixels.y*scale_by)))
    backdrop.size=scene.size
    material.set_shader_parameter("extent",size)
    var center:=Vector3(0.,view_height,0.)
    lens.position=center+Vector3(.4,1.34,7.1)
    lens.look_at(center)
    lens.size=maxf(zoom,2.65*size.y/size.x)
    var foot=lens.unproject_position(Vector3.ZERO)/Vector2(scene.size)
    backdrop.material.set_shader_parameter("contact",foot)
    backdrop.material.set_shader_parameter("footprint",Vector2(1.16*size.y/size.x,.108)/lens.size)
    backdrop.material.set_shader_parameter("plinth",true)
    _outline()
    render()

func render():
    scene.render_target_update_mode=SubViewport.UPDATE_ONCE

func _box(desc:Dictionary)->AABB:
    var s=desc.size
    return AABB(Vector3(-s[0]*.5,0,-s[1]*.5),Vector3(s[0],s[2],s[1]))

func _object(o:Dictionary)->Node3D:
    var prop=Props.make(o.kind,int(o.style))
    stand.add_child(prop)
    Props.update_model(db,prop,o)
    return prop

func _local(o:Dictionary)->Transform3D:
    return Transform3D(Basis(Vector3.UP,o.yaw),Vector3(o.x,o.y,o.z))

func refresh():
    clear()
    for node:Node3D in pieces.values():node.free()
    pieces.clear()
    var height:=2.30
    for item in db.mounted(rack):
        var prop=_object(item)
        prop.transform=_local(item)
        pieces[item.id]=prop
        height=maxf(height,item.y+db.spec(item.id).size[2])
    zoom=height+.32
    view_height=height*.5
    _fit()

func project(p:Vector3)->Vector2:
    return lens.unproject_position(stand.transform*p)*size/Vector2(scene.size)

func _ray(at:Vector2)->Array[Vector3]:
    var px=at*Vector2(scene.size)/size
    var t=stand.transform.affine_inverse()
    return [t*lens.project_ray_origin(px),t.basis*lens.project_ray_normal(px)]

func where(at:Vector2,z:float)->Vector3:
    var line=_ray(at)
    return Plane(Vector3.BACK,z).intersects_ray(line[0],line[1])

func hit(at:Vector2)->String:
    if turning():return ""
    var line=_ray(at)
    var best=Levels.depth(line[0],line[1],solids)
    var found:=""
    for id in pieces:
        var t:Transform3D=pieces[id].transform.affine_inverse()
        var origin=t*line[0]
        var contact=_box(db.spec(id)).grow(.012).intersects_ray(origin,t.basis*line[1])
        if contact==null:continue
        var d=origin.distance_to(contact)-.018
        if d<best:
            best=d
            found=id
    return found

func bounds(id:String,prop:Node3D)->Rect2:
    var box=_box(db.spec(id))
    var rect:=Rect2(project(prop.transform*box.position),Vector2.ZERO)
    for k in 8:rect=rect.expand(project(prop.transform*box.get_endpoint(k)))
    return rect.grow(10)

func _outline():
    if turning() or missing or not focus or not db.objects.has(focus):
        frame.track(Rect2())
    elif sample and is_instance_valid(ghost):frame.track(bounds(sample,ghost))
    elif pieces.has(focus):frame.track(bounds(focus,pieces[focus]))
    else:frame.track(Rect2())

func show_prop(o:Dictionary,bad:bool):
    if sample!=o.id:
        clear()
        sample=o.id
        ghost=_object(o)
        if pieces.has(sample):pieces[sample].visible=false
        Props.alpha(ghost,.19)
    focus=o.id
    var target=_local(o)
    if ghost.transform.is_equal_approx(target) and missing==bad and ghost.visible and frame.region.has_area():return
    ghost.transform=target
    ghost.visible=true
    if missing!=bad:Props.alpha(ghost,.57 if bad else .19)
    missing=bad
    _outline()
    render()

func clear(id:=""):
    if sample:
        if pieces.has(sample):pieces[sample].visible=true
        if is_instance_valid(ghost):ghost.free()
        sample=""
        render()
    focus=id
    missing=false
    _outline()

func turning()->bool:
    return is_instance_valid(cam_turn) and cam_turn.is_running()

func flip(animate:=true):
    if turning():return
    rear=not rear
    var destination:=PI if rear else 0.
    if not animate:
        stand.rotation.y=destination
        render()
        _outline()
        return
    cam_turn=create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
    frame.track(Rect2())
    cam_turn.tween_method(_turn,stand.rotation.y,destination,.31)
    cam_turn.finished.connect(_outline)

func _turn(value:float):
    stand.rotation.y=value
    render()

