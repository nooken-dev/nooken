extends SceneTree
## Native checks and optional stills. No account, profile or services required.
const Cards := preload("res://features/activity/postcards.gd")
const Props := preload("res://world/props.gd")
const StudioLight := preload("res://world/light.gd")
const Actor := preload("res://world/people/actor.gd")
const SIZE := Vector2i(192,120)
const GAP := Vector2i(9,9)
const TILE := SIZE + GAP
const STATES := ["busy","new","stopped"]

var cards := Cards.new()
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var gallery := false
var checks := 0
var errors := 0
var studio: Node3D
var camera: Camera3D
var lamp: StudioLight
var stations: Array[Node3D] = []


func _initialize() -> void:
    inspect.call_deferred()


func verify(valid: bool, note: String) -> void:
    checks += 1
    if not valid:
        errors += 1
        push_error(note)


func sheet(cols: int, rows: int) -> Image:
    var size := Vector2i(cols,rows) * TILE + GAP
    var out := Image.create_empty(size.x,size.y,false,Image.FORMAT_RGBA8)
    out.fill(Color("20364b"))
    return out


func save(img: Image, label: String) -> void:
    var path := output.path_join(label+".png")
    verify(img.save_png(path)==OK, "Write " + path)
    print("Shot ", path)


func contact() -> void:
    var seen := {}
    var bytes := 0
    var styles := sheet(6,3)
    var grid := sheet(5,2)
    var all := sheet(10,6)
    var t0 := Time.get_ticks_usec()
    for style in 6:
        var texture := cards.picture("busy",style,0)
        verify(texture != null and texture.get_size() == Vector2(SIZE), "Monitor aspect ratio")
    print("Load all six palettes ", Time.get_ticks_usec()-t0," us")
    for style in 6:
        for col in 10:
            var state: String = "busy" if col < 8 else "new" if col == 8 else "stopped"
            var texture := cards.picture(state,style,col)
            verify(texture == cards.picture(state,style+6,col+8),"Shared style and frame wrap")
            var img := texture.get_image()
            verify(img != null and img.get_size() == SIZE,"Decoded frame")
            verify(not img.has_mipmaps(),"No mip chain")
            var id := hash(img.get_data())
            verify(not seen.has(id), "Distinct: %s style %d frame %d" % [state,style,col])
            seen[id] = true
            bytes += img.get_data_size()
            if gallery:
                var area := Rect2i(Vector2i.ZERO,SIZE)
                if col==0 or col>=8:
                    var row := 0 if col==0 else col - 7
                    styles.blit_rect(img,area,Vector2i(style,row)*TILE + GAP)
                if style == 0:
                    grid.blit_rect(img,area,Vector2i(col%5,col/5)*TILE + GAP)
                all.blit_rect(img,area,Vector2i(col,style)*TILE + GAP)
    verify(cards.picture("busy",-1,-1)==cards.picture("busy",5,7), "Negative wrap")
    verify(cards.picture("stopped",1,0)==cards.picture("stopped",1,1), "Stop is a still")
    verify(cards.picture("new",0,-1)==cards.picture("new",0,6), "New mail is a still")
    verify(cards.picture("idle",0,0)==null, "Return to the original screen")
    verify(bytes < 8000000,"Memory budget")
    print("Decoded payload ",bytes," bytes")
    t0 = Time.get_ticks_usec()
    for i in 10000:
        cards.picture("busy", i%6, i)
    print("10k warm frames ",Time.get_ticks_usec()-t0," us")
    if gallery:
        save(styles,"paints")
        save(grid,"contact")
        save(all,"all")
    cards.clear()
    verify(cards._films.is_empty(), "Release all styles")


func inspect() -> void:
    gallery = "gallery" in OS.get_cmdline_user_args()
    if not output.ends_with("/target/activity"):
        output = output.path_join("target/activity")
    if gallery:
        DirAccess.make_dir_recursive_absolute(output)
    contact()
    if DisplayServer.get_name()!="headless":
        await room()
    cards.clear()
    print("Mail run ", checks-errors, "/", checks)
    quit(1 if errors else 0)


func configure_camera(at: Vector3, distance: float, pitch: float, yaw: float) -> void:
    var arm := Vector3.BACK.rotated(Vector3.RIGHT,-deg_to_rad(pitch)).rotated(Vector3.UP,deg_to_rad(yaw))
    camera.position = at + distance * arm
    camera.look_at(at)
    lamp.focus(distance,false)


func take(label: String) -> void:
    for i in 7:
        await RenderingServer.frame_post_draw
    save(root.get_texture().get_image(),label)


func prop(kind: String, at: Vector3, style := 0, yaw := 0.) -> Node3D:
    var item: Node3D = Props.make(kind,style)
    studio.add_child(item)
    item.position = at
    item.rotation_degrees.y = yaw
    return item


func booth(x: float, style: int, state: String) -> void:
    var desk := prop("workbench",Vector3(x+.327,0.,0.),style)
    Props.shade(desk,2.68,1.08)
    var screen := prop("computer",Vector3(x+.127,.859,-.19),style)
    prop("keyboard",Vector3(x+.067,.859,.267),style,-2.)
    prop("lamp_desk",Vector3(x+1.177,.859,-.16),style,-21.)
    prop("usb",Vector3(x+1.021,.859,.25),style,10.)
    prop("keypad",Vector3(x-.629,.859,.267),style)
    var chair := prop("desk_chair",Vector3(x+.588,0.,1.19),style,158.)
    Props.shade(chair,.89,.87)
    var texture := cards.picture(state,style,0)
    Props.screen(screen,texture,true)
    var panel := screen.get_node("Screen") as MeshInstance3D
    var material := panel.material_override as ShaderMaterial
    verify(material != null and material.shader == Props.SURFACE, "Real monitor material")
    verify(material.get_shader_parameter("artwork") == texture, "Applied postcard")
    verify(is_equal_approx(material.get_shader_parameter("ratio"),1.), "No mat, stretch or clipping")
    stations.append(screen)


func furnish() -> void:
    var board := BoxMesh.new()
    board.size = Vector3(2.067,.066,.357)
    var grain := StandardMaterial3D.new()
    grain.albedo_color = Color("d69b59")
    grain.roughness = .715
    board.material = grain
    for row in range(-8,18):
        for col in range(-5,6):
            var plank := MeshInstance3D.new()
            plank.mesh = board
            plank.position = Vector3(col*2.073+row%2*.654,-.033,row*.362)
            studio.add_child(plank)
    for i in range(-5,6):
        prop("wall",Vector3(i*2.,0.,-.97))
        prop("wall",Vector3(i*2.,2.64,-.97))
    prop("wall_shelf",Vector3(1.55,1.979,-.835))
    prop("hanging_vines",Vector3(-1.38,1.64,-.832),1)
    prop("wall_clock",Vector3(-.165,1.78,-.832),1)
    prop("wall_shelf",Vector3(-3.71,1.893,-.835),2)
    prop("wall_light",Vector3(-2.31,1.795,-.829),2)
    prop("calendar",Vector3(3.42,1.742,-.832),4)
    prop("floor_plant",Vector3(5.066,0.,.117))
    prop("floor_plant",Vector3(-4.55,0.,.109),1)
    booth(-2.96,1,"new")
    booth(.0,0,"busy")
    booth(2.96,3,"stopped")


func room() -> void:
    studio = Node3D.new()
    root.add_child(studio)
    camera = Camera3D.new()
    studio.add_child(camera)
    camera.current = true
    camera.near = .06
    camera.fov = 39.8
    lamp = StudioLight.new()
    studio.add_child(lamp)
    lamp.setup(camera)
    lamp.set_quality(2)
    lamp.apply(.0,true)
    furnish()
    configure_camera(Vector3(.05,1.12,.53),10.72,31.,.0)
    var panel := stations[1].get_node("Screen") as MeshInstance3D
    var material := panel.material_override as ShaderMaterial
    var size: Vector2 = panel.mesh.size
    var ext := Vector3(size.x,size.y,.0)*.5
    await RenderingServer.frame_post_draw
    var px := Vector2(root.size)/root.get_visible_rect().size
    var first := camera.unproject_position(panel.to_global(-ext))*px
    var second := camera.unproject_position(panel.to_global(ext))*px
    print("Gameplay projection at ", root.size, " ", (first-second).abs()," px")
    var region := Rect2i(first.min(second).floor(),(first-second).abs().ceil()).grow(6)
    var samples := Image.create_empty((region.size.x+4)*5+4,(region.size.y+4)*2+4,false,Image.FORMAT_RGB8)
    samples.fill(Color("20364b"))
    var frames := {}
    for i in 10:
        var art := cards.picture("busy" if i<8 else "new" if i==8 else "stopped",0,i)
        material.set_shader_parameter("artwork",art)
        for n in 3:
            await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image().get_region(region)
        frames[hash(image.get_data())] = true
        image.convert(Image.FORMAT_RGB8)
        samples.blit_rect(image,Rect2i(Vector2i.ZERO,region.size),
            Vector2i(4,4)+Vector2i(i%5,i/5)*(region.size+Vector2i(4,4)))
    verify(frames.size()==10, "All ten screen states are visible at gameplay scale")
    material.set_shader_parameter("artwork",cards.picture("busy",0,0))
    if gallery:
        save(samples,"glass")
        var actor := Actor.new()
        studio.add_child(actor)
        actor.setup("player",0)
        actor.position = Vector3(-.58,.0,2.36)
        actor.rotation.y=2.92
        Props.shade(actor,1.04,.85,.025)
        for i in 10:
            actor.pose(0.,"",1./60.)
        await take("gameplay")
        actor.free()
        configure_camera(Vector3(.16,1.419,-.112),2.103,13.,-11.)
        for state in STATES:
            material.set_shader_parameter("artwork",cards.picture(state,0,0))
            await take(state)
        material.set_shader_parameter("artwork",cards.picture("busy",0,0))
        configure_camera(Vector3(.254,1.348,-.092),3.31,17.,-16.)
        await take("near")
        configure_camera(Vector3(.257,1.411,-.14),7.275,14.3,-4.)
        await take("studio")
    for computer in stations:
        Props.screen(computer,null)
        verify(computer.get_node("Screen").material_override==null, "Restore original monitor")
    studio.free()
