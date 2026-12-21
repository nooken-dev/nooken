extends SceneTree
## Offline-only miniature coastal panoramas. Run on a copy of the game under
## target/godot/views/island. No save, desktop, network or user data is loaded.
## godot --path target/godot/views/island --position 4300,200 --audio-driver Dummy \
##   --resolution 320x180 --script <absolute path to scripts/views/bake.gd>

const Bay := preload("res://world/scenery/bay.gd")
const Light := preload("res://world/light.gd")
const Garden := preload("res://features/garden/garden.gd")
const Pieces := preload("res://world/scenery/pieces.gd")
const SIZE := Vector2i(832,416)
const TIMES := [0.,.52,1.]
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var land := Bay.new()
var light := Light.new()
var camera := Camera3D.new()
var world := SubViewport.new()
var lane := Node3D.new()
var sill := Node3D.new()


func _initialize() -> void:
    render.call_deferred()


func setup() -> void:
    world.own_world_3d = true
    world.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    world.size = SIZE
    world.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(world)
    world.add_child(camera)
    world.add_child(light)
    world.add_child(land)
    world.add_child(lane)
    world.add_child(sill)
    camera.current = true
    camera.near = .06
    camera.far = 170.
    light.setup(camera)
    light.set_quality(2)
    light.focus(15., false)
    land.setup()
    land.set_process(false)
    land._seascape.set_process(false)
    land._seascape._glow.hide()
    for bird in land._seascape._birds:
        bird.hide()
    world.scaling_3d_scale = 1.5
    village()
    foliage()


func put(where:Node3D, kind:String, x:float, z:float, yaw:=0., scale:=1., style:=0) -> Node3D:
    var obj := Garden.make(kind,style) if kind in Garden.IDS else Pieces.make(kind,style)
    where.add_child(obj)
    obj.position = Vector3(x,0.,z)
    obj.scale = Vector3.ONE*scale
    obj.rotation_degrees.y = yaw
    return obj


func village() -> void:
    # Two different views of one lane. The doors are half a panorama apart.
    put(lane,"house",-4.75,-9.8,18.,1.06,1)
    put(lane,"shop",4.85,-10.6,-16.,1.13,0)
    for item in [
        ["fir",-10.,-13.,16.,1.84],["pear_tree",-8.1,-8.,23.,1.23],
        ["fir",-7.76,-11.4,0.,1.4],["fir",-2.,-13.,31.,1.32],
        ["pear_tree",-.64,-8.17,-35.,1.27],["fir",1.4,-11.8,8.,1.59],
        ["pear_tree",7.8,-9.46,16.,1.31],["fir",9.33,-12.,42.,1.48],
        ["pear_tree",7.12,-6.76,10.,1.],
        ["lamp",-2.31,-6.1,0.,1.08],["lamp",2.21,-6.4,0.,1.18],
        ["mailbox",-4.57,-6.08,25.,.96],["mailbox",4.8,-6.9,-23.,1.06]
    ]:
        put(lane,item[0],item[1],item[2],item[3],item[4])
    for x in [-7.3,-5.3,.0,5.3,7.3]:
        put(lane,"fence",x,-5.65)
        put(lane,"bush",x-.36,-5.29,6.+x*x,1.12,1)
        put(lane,"flowers",x+.23,-4.63,12.,.97)
    for x in [-2.,2.]:
        put(lane,"rock",x,-5.35,41.,.6)
        put(lane,"tulips",x+.26,-4.88,33.,1.12,3)
    for x in [-5.5,-3.7,1.7,3.75,5.5]:
        put(lane,"flowers",x,-2.86+.64*cos(x*5.),x*12.,1.28,2)


func foliage() -> void:
    # A separate exterior hedge. The viewing glass and mullions stay put.
    for ix in 11:
        var x:float = (ix-5)*.663
        put(sill,"bush",x,0.,ix*32.,.9+.27*sin(x*4.6),0)
        put(sill,"flowers",x+.04,.36,ix*37.,1.13,ix%4).position.y = .21+.10*sin(x*4.6)
        if ix%3 == 0:
            put(sill,"tulips",x-.03,.023,ix*7.,1.59,ix%5).position.y=.074


func shot() -> Image:
    for i in 5:
        await RenderingServer.frame_post_draw
    var img := world.get_texture().get_image()
    img.convert(Image.FORMAT_RGBA8)
    return img


func compose(region:String) -> Image:
    var atlas := Image.create_empty(SIZE.x*2,SIZE.y*3,false,Image.FORMAT_RGB8)
    land.set_region(region)
    var index := Bay.Region.IDS.find(region)
    var roofs: Array = [[1,0],[5,1],[2,1],[3,5],[4,2]][index]
    lane.get_child(0).material_override = Pieces.material_for(roofs[0])
    lane.get_child(1).material_override = Pieces.material_for(roofs[1])
    light.atmosphere.set_shader_parameter("region_id",index)
    sill.hide()
    for i in TIMES.size():
        light.apply(TIMES[i],false)
        land.set_time(TIMES[i])
        land._seascape._glow.hide()
        land._region.set_process(false)
        Garden.set_time(TIMES[i])
        light.vignette.set_shader_parameter("amount",0.)
        for town in 2:
            lane.visible = town == 1
            if town:
                camera.position = Vector3(0.,2.14,4.)
                camera.look_at(Vector3(0.,2.075,-10.))
                camera.fov = 45.
            else:
                camera.position = Vector3(.58,1.7,-14.13)
                camera.look_at(Vector3(.2,2.88,-31.))
                camera.fov = 48.
            var img := await shot()
            img.convert(Image.FORMAT_RGB8)
            atlas.blit_rect(img,Rect2i(Vector2i.ZERO,SIZE),Vector2i(town,i)*SIZE)
    return atlas


func render() -> void:
    if not output.ends_with("/target/godot/views"):
        printerr("Use a dedicated copy in target/godot/views/island")
        quit(1)
        return
    var folder := ProjectSettings.globalize_path("res://views")
    DirAccess.make_dir_recursive_absolute(folder)
    setup()
    for region:String in Bay.Region.IDS:
        var atlas := await compose(region)
        if atlas.save_jpg(folder.path_join(region+".jpg"),.952) != OK:
            quit(1)
            return
        print("Baked ",region)
        if "--proof" in OS.get_cmdline_user_args():
            break
    lane.hide()
    land.hide()
    land.set_region("bay")
    land.set_time(.0)
    Garden.set_time(.0)
    sill.show()
    light.apply(.0,false)
    light.vignette.set_shader_parameter("amount",0.)
    world.transparent_bg = true
    light.env.background_mode = Environment.BG_COLOR
    light.env.background_color = Color.TRANSPARENT
    light.env.fog_enabled = false
    light.env.glow_enabled = false
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = 3.2
    camera.position = Vector3(0.,1.74,4.)
    camera.look_at(Vector3(0.,.96,.0))
    var leaves := await shot()
    var crop := leaves.get_used_rect()
    print("Hedge ",crop)
    leaves = leaves.get_region(Rect2i(Vector2i(64,crop.position.y),Vector2i(704,crop.size.y)))
    leaves.fix_alpha_edges()
    var ok := leaves.save_png(folder.path_join("hedge.png"))
    world.free()
    quit(0 if ok == OK else 1)
