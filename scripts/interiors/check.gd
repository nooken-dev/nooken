extends SceneTree
const Interiors=preload("res://features/interiors/interiors.gd")
const Kit=preload("res://features/objects/kit.gd")
const Actor=preload("res://world/people/actor.gd")
const StageLight=preload("res://world/light.gd")
var scene:=Node3D.new()
var items:=Node3D.new()
var light:=StageLight.new()
var camera:=Camera3D.new()
var output:=ProjectSettings.globalize_path("res://../")

func _initialize():
    drive.call_deferred()

func drive():
    root.add_child(scene)
    scene.add_child(camera)
    camera.current=true
    camera.fov=38.
    camera.near=.02
    camera.far=110.
    scene.add_child(light)
    light.setup(camera)
    light.set_quality(2)
    light.apply(.0,true)
    scene.add_child(items)
    checks()
    seat_fit()
    for id in OS.get_cmdline_user_args():
        if id=="all":
            for k in Interiors.IDS:await inspect_prop(k)
        elif id in Interiors.IDS:
            await inspect_prop(id)
        elif id=="studio":
            await studio()
    scene.free()
    print("INTERIORS TESTS ",total," checks / ",failed," failures")
    quit(1 if failed else 0)

func place(id:String, x:float,y:float,z:float,tint:int=0,yaw:float=0.) -> Node3D:
    var item:Node3D
    if id in Interiors.IDS:
        item=Interiors.make(id,tint)
    elif id in ["player","otter","puffin"]:
        item=Actor.new()
        item.setup(id,tint)
    else:
        item=Kit.make(id,tint)
    item.position=Vector3(x,y,z)
    item.rotation.y=deg_to_rad(yaw)
    items.add_child(item)
    return item

func floorboards(width:int=7,depth:int=5):
    var wood=StandardMaterial3D.new()
    wood.albedo_color=Color("DC9654")
    wood.roughness=.683
    var surface=BoxMesh.new()
    surface.size=Vector3(2.11,.06,.391)
    surface.material=wood
    for z in range(-depth*2,depth*2+1):
        for x in range(-width,width+1,2):
            var slat=MeshInstance3D.new()
            slat.mesh=surface
            slat.position=Vector3(x*1.057+.59*(z%2),-.03,z*.395)
            items.add_child(slat)

func clear_items():
    for item in items.get_children():
        item.free()

func take(name:String,focus:Vector3,distance:float,pitch:float=21.,yaw:float=0.,delay:=.16):
    camera.position=focus+(Vector3.BACK*distance).rotated(Vector3.RIGHT,-deg_to_rad(pitch)).rotated(Vector3.UP,deg_to_rad(yaw))
    camera.look_at(focus)
    light.focus(distance,true)
    await create_timer(delay).timeout
    await RenderingServer.frame_post_draw
    var img=root.get_texture().get_image()
    verify(img.save_png(output.path_join(name+".png"))==OK,"capture "+name)
    print("CAPTURE ",name," ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)," draws")

func different(a:String,b:String) -> void:
    var first:=Image.load_from_file(output.path_join(a+".png"))
    var second:=Image.load_from_file(output.path_join(b+".png"))
    verify(hash(first.get_data())!=hash(second.get_data()),a+" and "+b+" look identical")


func inspect_prop(id:String):
    clear_items()
    if id in Interiors.WALL_IDS:
        for i in range(-1,2):
            place("wall",i*2.,-.829,-.131)
    else:
        floorboards()
        for i in range(-2,3):
            place("wall",i*2.,0.,-1.68)
    Interiors.set_time(.0)
    light.apply(.0,true)
    var item=place(id,.0,.0,.0) as MeshInstance3D
    var bounds:AABB=item.mesh.get_aabb()
    var center:=bounds.get_center()
    var dist:float=maxf(bounds.size.y*1.91,maxf(bounds.size.x*1.226,bounds.size.z*1.677))
    var pitch=6. if id in Interiors.WALL_IDS else 23.
    var angle=.0 if id in ["calendar","wall_clock"] else 18.
    print(id," ",bounds)
    await take(id,center,dist,pitch,angle)
    if id in Interiors.DRAWERS:
        Interiors.set_open(item,1.)
        await take(id+"_empty",center,dist,31.,-17.)
        Interiors.set_contents(item,5)
        await take(id+"_open",center,dist,31.,-17.)
        different(id+"_empty",id+"_open")
    if id in ["calendar","wall_clock"]:
        # Two known local dates across midnight and leap day. Restore the real
        # clock before the gallery so that only this fixture shows test dates.
        var date={"year":2032,"month":2,"day":29,"weekday":0,"hour":10,"minute":9,"second":35}
        Interiors._update_clock(date)
        await take(id+"_leap",center,dist,pitch,angle)
        date.merge({"month":3,"day":1,"weekday":1,"hour":16,"minute":45,"second":10},true)
        Interiors._update_clock(date)
        await take(id+"_next",center,dist,pitch,angle)
        different(id+"_leap",id+"_next")
        Interiors.tick()
    if id=="desk_chair":
        var actor=place("player",0.,.15,.07)
        for i in 8:actor.pose(.0,"sit",.1)
        await take("seat",Vector3(.0,.828,.0),3.224,11.,49.)
        await take("profile",Vector3(.0,.821,.0),2.966,3.,91.)
        actor.free()
        Interiors.set_swivel(item,1.27)
        await take("caster",center,dist,13.,-51.)
    if id=="wall_light":
        Interiors.set_lit(item,false)
        await take("off",center,dist,pitch,angle)
        different(id,"off")
        Interiors.set_time(1.)
        light.apply(.97,true)
        Interiors.set_lit(item,true)
        await take("lit",center,dist*1.77,pitch,angle)
        Interiors.set_time(.0)
        light.apply(.0,true)

func studio():
    clear_items()
    floorboards()
    for i in range(-3,4):
        place("wall",i*2.,0.,-1.65)
    place("wall_shelf",-2.04,1.708,-1.519)
    place("wall_clock",.344,1.592,-1.519,2)
    place("calendar",-3.473,1.44,-1.519,2)
    place("wall_light",1.371,1.671,-1.519,0)
    place("hanging_vines",-.531,1.1,-1.519)
    place("workbench",-1.866,.0,-.963,0)
    place("computer",-1.991,.86,-1.106,0)
    place("keyboard",-1.861,.86,-.632,0)
    place("lamp_desk",-2.819,.86,-.913,1)
    place("plant",-.935,.86,-.936,1)
    place("desk_chair",-1.927,.0,.301,0,163.)
    place("book_divider",2.6,.0,-1.292,0)
    place("floor_plant",-4.079,.0,-.455,0)
    place("tea_table",1.585,.011,1.309,3,7.)
    place("rug",1.586,.0,1.213,1,7.)
    place("sofa",1.426,.0,-.349,1)
    place("puffin",-.35,.0,.036,0,-21.)
    place("frame",1.91,.511,1.151,0,-13.)
    place("link",1.104,.511,1.366,0,-4.)
    await take("studio",Vector3(-.483,1.143,-.368),8.585,28.,-6.)
    await take("corner",Vector3(-1.687,1.134,-.387),5.819,27.,8.)
    light.apply(.967,true)
    Interiors.set_time(.967)
    await take("studio_night",Vector3(-.216,1.116,-.18),8.104,24.,10.)

var total:=0
var failed:=0

func verify(result:bool,message:String):
    total+=1
    if not result:
        failed+=1
        push_error(message)


func seat_fit():
    # Check the actual rendered triangles across the sitting and working poses.
    var item:=place("desk_chair",0.,.0,.0) as MeshInstance3D
    var hero:=place("player",.0,.15,.07) as Actor
    var shell:=TriangleMesh.new()
    verify(shell.create_from_faces(item.mesh.get_faces()),"Chair collision test geometry")
    var bounds:=item.mesh.get_aabb()
    var parts:={}
    for node:MeshInstance3D in hero.find_children("*","MeshInstance3D",true,false):
        if node.mesh:
            parts[node]=node.mesh.get_faces()
    for action in ["sit","work"]:
        for hat in range(6):
            hero.set_style(hat)
            hero.set_features(0,0,hat)
            for i in 8:hero.pose(.0,action,.1)
            var crossings:={}
            for part: MeshInstance3D in parts:
                if not part.is_visible_in_tree():continue
                var transform:=item.global_transform.affine_inverse()*part.global_transform
                if not bounds.intersects(transform*part.mesh.get_aabb()):continue
                var points:PackedVector3Array=transform*parts[part]
                for i in range(0,points.size(),3):
                    if minf(points[i].y,minf(points[i+1].y,points[i+2].y))>bounds.end.y:continue
                    for j in 3:
                        var hit:=shell.intersect_segment(points[i+j],points[i+(j+1)%3])
                        if hit.is_empty():continue
                        if part.name in [&"Body",&"ThighL",&"ThighR"] and hit.position.y<.514:continue
                        crossings[part.name]=hit.position
                        break
                    if crossings.has(part.name):break
            verify(crossings.is_empty(),"%s hat %d collision %s"%[action,hat,str(crossings)])
    clear_items()


func checks():
    var catalog:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://interiors_catalog.json"))
    verify(catalog.keys()==Interiors.IDS,"Catalog ids")
    var paints:={}
    for kind in Interiors.IDS:
        var main:Mesh
        var spec:Dictionary=catalog[kind]
        for style in 6:
            var part:=Interiors.make(kind,style) as MeshInstance3D
            if not main:main=part.mesh
            if not paints.has(style):paints[style]=part.material_override
            verify(part.mesh==main and main.get_surface_count()==1, kind+" static surface")
            verify(paints[style]==part.material_override,kind+" style reuse")
            var box:=main.get_aabb()
            verify(absf(box.position.y)<.016 and box.end.y<spec.size[2]+.017,kind+" grounding")
            verify(box.size.x<=spec.size[0]+.019 and box.size.z<=spec.size[1]+.018,kind+" footprint")
            if spec.get("wall",false):
                verify(box.position.z<=-.074 and box.end.z<=spec.size[1]-.061,kind+" wall anchor")
            if spec.get("surface",false):
                verify(absf(box.end.y-spec.size[2])<.002,kind+" tabletop height")
            part.free()
    for style in paints:
        var paint:=paints[style] as ShaderMaterial
        var colors: PackedColorArray=paint.get_shader_parameter("dyes")
        var source:=Color(Kit.DYES[style].split(" ")[5]).srgb_to_linear()
        verify(colors[5].is_equal_approx(source),"Studio palette match")
    var bulb:=Interiors.make("wall_light")
    Interiors.set_lit(bulb,false)
    verify(not bulb.get_node("Light").visible,"wall light off")
    Interiors.set_lit(bulb,true)
    verify(bulb.get_node("Light").visible,"wall light on")
    bulb.free()
    for kind in Interiors.DRAWERS:
        var part:=Interiors.make(kind) as MeshInstance3D
        var slots:={}
        for uv:Vector2 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]:
            if uv.y< -6.5:slots[roundi(-uv.y)]=true
        verify(slots.size()==5,kind+" storage tabs")
        Interiors.set_contents(part,13)
        Interiors.set_open(part,1.1)
        verify(part.get_instance_shader_parameter("contents")==5,kind+" visible tab limit")
        verify(is_equal_approx(part.get_instance_shader_parameter("drawer"),1.),kind+" drawer opening")
        part.free()
    var calendar:=Interiors.make("calendar")
    var ink:Mesh=calendar.get_node("Date").mesh
    for glyph:Dictionary in Interiors._letters._letters.values():
        var extent:Vector2=glyph.size
        verify(extent.x<160. and extent.y<160.,"Glyph outside atlas slot")
    for month in range(1,13):
        var stamp={"year":2028,"month":month,"day":29 if month==2 else month,"hour":13,"minute":30,"second":15,"weekday":month%7}
        Interiors._update_clock(stamp)
        var key:int=20280000+month*100+stamp.day
        verify(Interiors._date==key,"Date update")
        verify(ink==calendar.get_node("Date").mesh and ink.get_surface_count()==1,"Date surface reuse")
        var n:int=Interiors.MONTHS[month-1].length()+6+Interiors.DAYS[month%7].length()
        verify(ink.surface_get_array_len(0)==n*6,"Missing calendar text")
    var angles:=Vector3(1.5041666667/12.,30.25/60.,.25)*TAU
    verify(Interiors._hands.is_equal_approx(angles),"Hand angles")
    for paint: ShaderMaterial in paints.values():
        verify(angles.is_equal_approx(paint.get_shader_parameter("needles")),"Shared clock updates")
    Interiors.tick()
    var today:=Time.get_datetime_dict_from_system()
    verify(Interiors._date==today.year*10000+today.month*100+today.day,"Local system date")
    calendar.free()
