extends SceneTree
## Validate imported geometry, all pulse poses, state isolation and optionally
## the four quadrants of a real photo projected through each live UV surface.
const Workshop=preload("res://features/workshop/kit.gd")
const Kit=Workshop.Kit
const MEDIA=Workshop.SURFACE
const PARTS={
    "sorter":["Lever","Wheel","Input","Paper","Screen","Indicator"],
    "plotter":["Roller","Input","Paper","Screen","Indicator"],
    "nas":["Needle","Fan","Indicator","Screen"],
}
const PALETTE=[Color.RED,Color.GREEN,Color.BLUE,Color.YELLOW]
const TOLERANCE=.0025
var checks:=0
var failures:=0
var panels:=0
var triangles:=0
var samples:=0

func _initialize():
    call_deferred("_exercise")

func _check(test:bool,message:String):
    checks+=1
    if not test:
        failures+=1
        push_error(message)

func _exercise():
    var spec:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://catalog.json"))
    _check(spec.size()==Workshop.IDS.size(),"Unexpected add-on IDs")
    for kind:String in Workshop.IDS:
        var part:=Workshop.make(kind)
        root.add_child(part)
        var data:Array=spec[kind].size
        var dims:=Vector3(data[0],data[2],data[1])
        _validate(kind,part,dims)
        if kind in PARTS:_poses(kind,part,dims)
        part.free()
    await _burst()
    if DisplayServer.get_name()!="headless":await _surfaces()
    print("Workshop checks ",checks,", failures ",failures,", GPU colour samples ",samples,", surfaces ",panels,", triangles ",triangles)
    quit(1 if failures else 0)

func _validate(kind:String,node:Node3D,size:Vector3):
    var bounds:=AABB()
    for part in PARTS.get(kind,[]):
        _check(node.get_node_or_null(part) is MeshInstance3D,kind+" missing "+part)
    for child:MeshInstance3D in node.get_children():
        var box:=child.transform*child.get_aabb()
        bounds=bounds.merge(box) if bounds.has_surface() else box
        var arrays:=child.mesh.surface_get_arrays(0)
        var vertices:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
        var normals:PackedVector3Array=arrays[Mesh.ARRAY_NORMAL]
        var texcoords:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
        var valid:=true
        for i in vertices.size():
            if not vertices[i].is_finite() or not normals[i].is_normalized() or not texcoords[i].is_finite():valid=false
            if child.name==&"Screen":
                var aperture:Vector2=child.mesh.size
                var expected:=Vector2(.5+vertices[i].x/aperture.x,.5-vertices[i].y/aperture.y)
                if expected.distance_to(texcoords[i])>.0001 or normals[i].z<.99:valid=false
            elif texcoords[i].x<0 or texcoords[i].x>=21 or texcoords[i].y<0 or texcoords[i].y>=19:valid=false
        _check(valid,kind+" invalid UV, normal or coordinate in "+str(child.name))
        _check(child.mesh.get_surface_count()==1,kind+" unbatched "+str(child.name))
        panels+=child.mesh.get_surface_count()
        triangles+=arrays[Mesh.ARRAY_INDEX].size()/3
    var origin:=Vector3(-size.x*.5,0.,-size.z*.5)
    var diff:=(bounds.position-origin).abs().max((bounds.end-origin-size).abs())
    _check(diff[diff.max_axis_index()]<TOLERANCE,"%s bounds differ by %s"%[kind,diff])
    var materials:={}
    var panel:=node.get_node_or_null("Screen") as MeshInstance3D
    var user_material:=StandardMaterial3D.new()
    if panel:panel.material_override=user_material
    for style in 6:
        Kit.set_style(node,style)
        var surface:=node.get_node("Craft").material_override as ShaderMaterial
        materials[surface]=true
        _check(surface.get_shader_parameter("dyes").size()==21,kind+" missing dye slots")
    _check(materials.size()==6,kind+" style variants aliased")
    if panel:
        _check(panel.material_override==user_material,kind+" recolouring replaced an active screen")
        panel.material_override=null
        _check(panel.mesh.material is ShaderMaterial,kind+" missing idle display")

func _poses(kind:String,node:Node3D,dims:Vector3):
    var points:={}
    var start:={}
    for key:String in PARTS[kind]:
        var piece:=node.get_node(key) as MeshInstance3D
        points[key]=piece.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
        start[key]=piece.transform
    for j in 49:
        Workshop._pose(j/48.,node)
        for key:String in PARTS[kind]:
            var piece:=node.get_node(key) as MeshInstance3D
            var transform:=piece.transform
            var clear:=true
            for point:Vector3 in points[key]:
                var p:=transform*point
                if absf(p.x)>dims.x*.5+TOLERANCE or absf(p.z)>dims.z*.5+TOLERANCE or p.y<-.001 or p.y>dims.y+TOLERANCE:
                    clear=false
                    break
            _check(clear,"%s %s escaped bounds at sample %d"%[kind,key,j])
            if key=="Paper":
                var box:=transform*piece.get_aabb()
                var end:=.383 if kind=="plotter" else .346
                _check(box.end.z<end and box.position.y>.147 and box.end.y<.164,kind+" paper hits tray or roller")
    for key in start:
        _check(node.get_node(key).transform.is_equal_approx(start[key]),kind+" did not settle "+key)

func _burst():
    var samples_by_kind:={}
    for kind in PARTS:
        var a:=Workshop.make(kind)
        var b:=Workshop.make(kind)
        root.add_child(a)
        root.add_child(b)
        samples_by_kind[kind]=[a,b]
        a.get_node("Screen").material_override=null
        Workshop.pulse(a)
        Workshop.pulse(a)
    await create_timer(.235).timeout
    for kind in PARTS:
        var a:Node3D=samples_by_kind[kind][0]
        var b:Node3D=samples_by_kind[kind][1]
        var key:String=PARTS[kind][0]
        _check(not a.get_node(key).transform.is_equal_approx(b.get_node(key).transform),kind+" expected independent animation")
        _check(a.get_node("Indicator").material_override.emission_energy_multiplier>1.,kind+" status light missing")
        _check(b.get_node("Indicator").material_override.emission_energy_multiplier<1.,kind+" status light leaked between machines")
        _check(a.get_node("Screen").material_override!=null,kind+" lost idle display after clearing a photo")
        Workshop.pulse(b)
        b.free()
    await create_timer(2.39).timeout
    for kind in PARTS:
        var node:Node3D=samples_by_kind[kind][0]
        _check(not node.has_meta("motion") and int(node.get_meta("queued",0))==0,kind+" consecutive pulses did not settle")
        node.free()

func _surfaces():
    var camera:=Camera3D.new()
    root.add_child(camera)
    camera.near=.001
    camera.fov=36.
    var source:=Image.create(256,144,false,Image.FORMAT_RGBA8)
    var image:=ImageTexture.create_from_image(source)
    for kind:String in ["sorter","nas","plotter","print"]:
        var printing:=kind=="print"
        var obj:=Workshop.make("plotter" if printing else kind)
        root.add_child(obj)
        var screen:=obj.get_node("Paper/Artwork" if printing else "Screen") as MeshInstance3D
        if printing:
            Workshop._pose(.77,obj)
            Workshop.set_print(obj,image)
            _check(screen.global_basis.z.dot(Vector3.UP)>.999,"Wrong side of the paper")
        else:
            var material:=ShaderMaterial.new()
            material.shader=MEDIA
            material.set_shader_parameter("artwork",image)
            material.set_shader_parameter("ratio",1.)
            material.set_shader_parameter("display",true)
            screen.material_override=material
        var size:Vector2=screen.mesh.size
        var span:=maxf(size.y,size.x/root.size.aspect())
        camera.position=screen.to_global(Vector3(.036,-.32 if printing else .16,2.31)*span)
        camera.look_at(screen.global_position,Vector3.FORWARD if printing else Vector3.UP)
        for frame in 2:
            for i in 4:
                source.fill_rect(Rect2i((i%2)*128,(i/2)*72,128,72),PALETTE[(i+frame)%4])
            image.update(source)
            Kit.set_style(obj,frame+2)
            for j in 4:await RenderingServer.frame_post_draw
            var photo:=root.get_texture().get_image()
            for i in 4:
                var offset:=Vector3(((i%2)-.5)*size.x*.48,(.5-i/2)*size.y*.48,0.)
                var uv:=camera.unproject_position(screen.to_global(offset))/root.get_visible_rect().size
                var at:=Vector2i(uv*Vector2(photo.get_size()))
                var colour:=photo.get_pixelv(at)
                var expected:Color=PALETTE[(i+frame)%4]
                var good:=true
                for channel in 3:
                    if absf(colour[channel]-expected[channel])>.31:good=false
                samples+=1
                _check(good,"Wrong display quadrant on %s: %s expected %s"%[kind,colour,expected])
        obj.free()
    camera.free()

