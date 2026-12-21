extends SceneTree
const Garden=preload("res://features/garden/garden.gd")
const Bay=preload("res://world/scenery/bay.gd")
const Actor=preload("res://world/people/actor.gd")
const StageLight=preload("res://world/light.gd")
const Pieces=preload("res://world/scenery/pieces.gd")
var output:=ProjectSettings.globalize_path("res://../")
var scene:=Node3D.new()
var light:=StageLight.new()
var cam:=Camera3D.new()
var items:=Node3D.new()
var land:=Bay.new()
var failures:=0
var checks:=0
func _initialize(): exercise.call_deferred()

func place(id:String, x:float,z:float,style:int=0,yaw:float=0.) -> Node3D:
    var actor:Node3D
    if id in ["player","otter","puffin"]:
        actor=Actor.new()
        actor.setup(id,style)
        actor.pose(.0,"wave",.09)
    elif id in Garden.IDS:
        actor=Garden.make(id,style)
    else:
        actor=Pieces.make(id,style)
    actor.position=Vector3(x,.011,z)
    actor.rotation.y=deg_to_rad(yaw)
    items.add_child(actor)
    return actor

func take(tag:String,focus:Vector3,distance:float,pitch:float=31.,yaw:float=0.,wait:=.18):
    cam.position=focus+(Vector3.BACK*distance).rotated(Vector3.RIGHT,-deg_to_rad(pitch)).rotated(Vector3.UP,deg_to_rad(yaw))
    cam.look_at(focus)
    light.focus(distance,true)
    await create_timer(wait).timeout
    await RenderingServer.frame_post_draw
    var img=root.get_texture().get_image()
    verify(img.save_png(output.path_join(tag+".png"))==OK,"save "+tag)
    print("CAPTURE ",tag," ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)," draws ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)," prims")

func lighting(night:float):
    light.apply(night,false)
    land.set_time(night)
    Garden.set_time(night)

func gallery():
    place("windmill",-3.73,-3.21,2,19.)
    place("rose_arch",-.71,-3.46,0,-4.)
    place("hedge",1.33,-3.47,1,-4.)
    place("cherry_tree",3.36,-2.96,0,-13.)
    place("parasol",-4.749,-.065,1,16.)
    place("picnic",-3.58,1.21,1,13.)
    place("koi_pond",2.919,.673,0,-12.)
    place("stepping_stones",-.71,-2.24,0,-1.)
    place("stepping_stones",-.692,-.281,0,-1.)
    place("stepping_stones",-.379,1.554,0,12.)
    place("garden_bench",1.583,-1.619,0,-11.)
    place("stone_lantern",.757,-.416,0,-7.)
    place("tulips",.42,1.041,0)
    place("tulips",.693,1.693,2)
    place("tulips",-2.099,-.29,2)
    place("tulips",-2.55,-.81,4)
    place("sunflowers",-2.821,-1.716,0)
    place("sunflowers",-1.687,1.366,0)
    place("flowers",-1.688,.663,0)
    place("flowers",.318,2.041,0)
    var hero=place("player",1.57,-1.55,0,-11.)
    hero.position.y=.161
    for i in 10:hero.pose(.0,"sit",.1)
    place("puffin",-1.804,2.211,0,21.)
    place("otter",-.53,.266,0,-17.)
    place("house",6.891,-6.427,0,-19.)
    place("fir",-7.19,-5.046,0,-2.)
    place("pear_tree",-2.912,-8.947,2,-14.)
    place("fir",1.858,-8.016,0,-4.)
    await take("gallery",Vector3(-.18,.862,-.613),11.41,31.,-5.)
    await take("garden",Vector3(-.31,.83,-.733),10.826,26.,11.)
    lighting(.577)
    await take("sunset",Vector3(.0,.796,-.427),10.524,28.,-14.)
    lighting(.98)
    await take("night",Vector3(.055,.78,-.574),10.77,24.,14.)
    lighting(.0)

func clear_items():
    for child in items.get_children():
        child.free()

func solo(id:String):
    clear_items()
    var obj=place(id,.0,.0) as MeshInstance3D
    var box:AABB=obj.mesh.get_aabb()
    var center:=box.get_center()
    var dist:float=maxf(box.size.y*1.89,maxf(box.size.x*1.226,box.size.z*1.676))
    var pitch:float=41. if id in ["koi_pond","stepping_stones","picnic"] else 21.
    print(id," shape ",box)
    await take(id,center,dist,pitch,22.)
    if id=="garden_bench":
        var actor=place("player",0.,.07,0)
        actor.position.y=.161
        for i in 7:
            actor.pose(.0,"sit",.1)
        await take("seat",Vector3(0.,.814,.0),3.68,16.,63.)
        await take("seat_profile",Vector3(0.,.716,.0),2.611,7.,91.)
    if id=="koi_pond":
        await take("fish",Vector3(0.,.21,.0),3.31,63.,-.5)
        await take("fish2",Vector3(0.,.21,.0),3.31,63.,-.5,.84)
    if id=="stone_lantern":
        lighting(.98)
        await take("lantern",center,dist,22.,32.)
        lighting(.0)

func verify(result: bool, reason: String) -> void:
    checks += 1
    if not result:
        failures += 1
        push_error(reason)

func assets():
    var entries: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://garden_catalog.json"))
    var skins := {}
    verify(entries.keys() == Garden.IDS, "Catalog and model ids diverged")
    for kind in Garden.IDS:
        var reference: Mesh
        for style in 6:
            var item := Garden.make(kind, style) as MeshInstance3D
            var scale_box: Array = entries[kind].size
            verify(item.mesh != null and item.mesh.get_surface_count() == 1, kind + " single surface required")
            if not reference:
                reference = item.mesh
            verify(reference == item.mesh, kind + " mesh was duplicated")
            var bounds := item.mesh.get_aabb()
            verify(absf(bounds.position.y) < .042 and bounds.end.y <= scale_box[2]+.032, kind+" height")
            if kind not in ["cherry_tree", "parasol", "rose_arch"]:
                verify(bounds.size.x < scale_box[0]+.03 and bounds.size.z < scale_box[1]+.038, kind+" footprint")
            if not skins.has(style):
                skins[style] = item.material_override
            verify(skins[style] == item.material_override, kind + " should reuse its style")
            item.free()
    verify(skins.values().count(skins[0]) == 1, "Palette collision")
    for style in skins:
        var skin := skins[style] as ShaderMaterial
        verify(skin.get_shader_parameter("dye") == Color(Garden.PALETTES[style][0]), "Palette mismatch")
    var lantern := Garden.make("stone_lantern")
    var bulb := lantern.get_node("Light") as OmniLight3D
    verify(not bulb.visible, "Lamp glows at noon")
    Garden.set_time(1.)
    verify(bulb.visible and bulb.light_energy > .8, "Lamp too dim at night")
    Garden.night(lantern, .25)
    Garden.set_time(.74)
    verify(is_equal_approx(bulb.light_energy,.22), "Personal preview lighting lost")
    Garden.night(lantern,-1.)
    verify(is_equal_approx(bulb.light_energy,.74*.88), "Lamp failed to rejoin island")
    lantern.free()
    Garden.set_time(.0)
    verify(Garden._lamps.is_empty(), "Released lamps retained")

func clearance():
    var arch := INF
    var canopy := INF
    var crown := INF
    var sail_z := -INF
    var sail_r := -INF
    for kind in ["rose_arch", "parasol", "cherry_tree", "windmill"]:
        var item := Garden.make(kind) as MeshInstance3D
        var data := item.mesh.surface_get_arrays(0)
        var positions: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
        var masks: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
        for index in positions.size():
            var p := positions[index]
            var radius := Vector2(p.x,p.z).length()
            if kind=="rose_arch" and p.y < 1.91:
                arch = minf(arch,absf(p.x))
            if kind=="parasol" and radius > .355:
                canopy = minf(canopy,p.y)
            if kind=="cherry_tree" and radius > .28 and p.y>.4:
                crown = minf(crown,p.y)
            if kind=="windmill" and masks[index].y<-.5:
                var extent := Vector2(p.x,p.y-2.).length()
                if extent>.17:
                    sail_z=maxf(sail_z,p.z)
                    sail_r=maxf(sail_r,extent)
        item.free()
    print("CLEARANCE arch width ",arch*2.," parasol ",canopy," branches ",crown," rotor front ",sail_z," radius ",sail_r)
    verify(arch>.598 and arch<.749,"Unexpected arch opening")
    verify(canopy>2. and canopy<2.15,"Unexpected parasol overhang")
    verify(crown>1.812 and crown<2.05,"Low hanging branches")
    verify(sail_z>.74 and sail_z<.831 and sail_r<.999,"Sails must clear windows and player")

func seating():
    # Stage.settle applies the transform below for all seats other than beds and sofas.
    var bench := place("garden_bench",0.,0.) as MeshInstance3D
    var hero := place("player",0.,.07,0)
    hero.position = bench.transform * Vector3(.0,.51-.36,.07)
    var front := -INF
    var back := -INF
    var shin := INF
    var bag := INF
    # Long planks only have vertices near their ends. Include every triangle
    # crossing the player's central 44 cm and exclude only the outside arms.
    var triangles := bench.mesh.get_faces()
    for i in range(0,triangles.size(),3):
        var tri := [triangles[i],triangles[i+1],triangles[i+2]]
        if minf(tri[0].x,minf(tri[1].x,tri[2].x))>.22 or maxf(tri[0].x,maxf(tri[1].x,tri[2].x))<-.22:
            continue
        for v:Vector3 in tri:
            if v.y>.4 and v.y<.522:
                front=maxf(front,v.z)
            if v.y>.54 and v.y<1.037:
                back=maxf(back,v.z)
    for i in 48:
        hero.pose(.0,"sit",.1)
        if i<8:
            continue
        if i%10==0:
            hero.set_style(int(i*.1))
        for part: MeshInstance3D in hero.find_children("*","MeshInstance3D",true,false):
            if not part.visible or part.name not in [&"FootL",&"FootR",&"CalfL",&"CalfR",&"Bag"]:
                continue
            var matrix := bench.global_transform.affine_inverse()*part.global_transform
            for pt:Vector3 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
                var p := matrix*pt
                if p.y>.40 and p.y<.52:
                    shin=minf(shin,p.z)
                if part.name==&"Bag":
                    bag=minf(bag,p.z)
    print("SEATED shin gap ",shin-front," backpack gap ",bag-back)
    verify(shin-front>.003 and shin-front<.19,"Seat interferes with feet")
    verify(bag-back>.002 and bag-back<.17,"Back rail interferes with satchel")
    clear_items()

func exercise():
    root.add_child(scene)
    scene.add_child(cam)
    cam.current=true
    cam.fov=39.8
    cam.near=.037
    cam.far=170.
    scene.add_child(light)
    light.setup(cam)
    light.set_quality(2)
    scene.add_child(land)
    land.setup()
    scene.add_child(items)
    lighting(.0)
    assets()
    clearance()
    seating()
    for arg in OS.get_cmdline_user_args():
        if arg=="gallery":await gallery()
        elif arg=="all":
            for id in Garden.IDS:await solo(id)
        elif arg in Garden.IDS:await solo(arg)
    scene.free()
    print("GARDEN TESTS ",checks," checks / ",failures," failures")
    quit(1 if failures else 0)
