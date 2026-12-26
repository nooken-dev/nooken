extends SceneTree
## Render builder miniatures from the real island assets. This script never
## loads a player save or modifies the shared pocket and catalog atlases.
##
## godot --path target/godot/build_homes/island --audio-driver Dummy \
##   --position 4300,200 --script <absolute path to scripts/build_homes/bake.gd>

const Props := preload("res://world/props.gd")
const Tile := preload("res://world/floor.gd")
const State := preload("res://runtime/state.gd")
const Pieces := preload("res://world/scenery/pieces.gd")
const CELL := Vector2i(176, 128)
const COLUMNS := 5
const PADDING := Vector2i(4, 4)

var vp: SubViewport
var camera: Camera3D
var model: Node3D
var eaves := Shader.new()


func _initialize() -> void:
    bake.call_deferred()


func prop(kind: String, style: int, at: Vector3, yaw := 0., scale := 1.) -> Node3D:
    var obj := Props.make(kind, style)
    obj.position = at
    obj.scale = Vector3.ONE * scale
    obj.rotation_degrees.y = yaw
    model.add_child(obj)
    return obj


func beam(size: Vector3, at: Vector3, wood: String) -> void:
    var piece := MeshInstance3D.new()
    var paint := StandardMaterial3D.new()
    paint.albedo_color = Color(wood)
    piece.mesh = Props.Kit.shared_mesh(preload("res://world/props/foundation.glb"))
    piece.material_override = paint
    piece.scale = size
    piece.position = at
    model.add_child(piece)


func planks(style: int, width: int, depth: int) -> void:
    var db := State.new()
    db.area = "bay"
    for x in range(-width, width):
        for z in range(-depth, depth):
            db.tiles["bay:%d:%d" % [x, z]] = {"kind": "floor", "style": style}
    var floorboards := Tile.new()
    floorboards.rebuild(db)
    model.add_child(floorboards)
    beam(Vector3(2*width+.04, .15, 2*depth+.04), Vector3(0., -.075, 0.), "c18251")
    beam(Vector3(2*width-.06, .105, 2*depth-.06), Vector3(0., -.195, 0.), "704037")


func cottage(style: int, cutaway: bool, kind := "house") -> void:
    var shell := MeshInstance3D.new()
    shell.mesh = Pieces.mesh_for(kind)
    var paint := Pieces.material_for(style, shell.mesh)
    if cutaway:
        paint = paint.duplicate() as ShaderMaterial
        paint.shader = eaves
        shell.scale = Vector3(1.1, .855, .62)
        shell.position = Vector3(0., .642, -.90)
    shell.material_override = paint
    model.add_child(shell)


func quick_room(style: int) -> void:
    # The default room with the two nearest sides and roof lifted away.
    planks(style, 2, 2)
    prop("wall", style, Vector3(-1., 0., -2.))
    prop("window", style, Vector3(1., 0., -2.))
    prop("window", style, Vector3(-2., 0., -1.), 90.)
    prop("wall", style, Vector3(-2., 0., 1.), 90.)


func furnished(style: int, plan: int) -> void:
    # Dollhouse section. Emphasize the defining objects of each project
    # even at a compact catalog's 48 pixel preview height.
    planks(style, 3, 2)
    for side in [-1., 1.]:
        prop("wall", style, Vector3(1.473*side, 0., -1.90)).scale = Vector3(1.469, 1.067, 1.)
        prop("wall", style, Vector3(2.883*side, 0., -.867), 90.*side).scale.y = 1.067
    cottage(style, true, "shop" if plan == 1 else "house")
    prop("rug", (style+3)%6, Vector3(.0, .011, .414), 0., 1.51)
    match plan:
        0:
            prop("desk", style, Vector3(-.67, .041, .59), 0., 1.25)
            prop("computer", style, Vector3(-.77, 1.115, .495), 0., 1.53)
            prop("keyboard", style, Vector3(-.785, 1.115, .98), 0., 1.42)
            prop("desk_chair", (style+1)%6, Vector3(-.173, .04, 1.501), 144., 1.13)
            prop("floor_plant", (style+3)%6, Vector3(1.844, .021, .49), -18., 1.24)
        1:
            prop("printer", style, Vector3(-1.066, .045, .559), 7., 1.55)
            prop("cabinet", (style+2)%6, Vector3(1.351, .047, .395), -14., 1.32)
            prop("toolbox", style, Vector3(.743, .046, 1.379), -10., 1.6)
        2:
            prop("tv", style, Vector3(-1.123, .041, -.057), 17., 1.43)
            prop("sofa", (style+3)%6, Vector3(1.321, .044, .778), -36., 1.23)
            prop("lamp", style, Vector3(2.023, .015, -.876), 0., .96)


func setup() -> void:
    vp = SubViewport.new()
    vp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    vp.own_world_3d = true
    vp.transparent_bg = true
    vp.size = CELL*4
    vp.msaa_3d = Viewport.MSAA_4X
    vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(vp)
    camera = Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.current = true
    vp.add_child(camera)
    var lamp := preload("res://world/light.gd").new()
    vp.add_child(lamp)
    lamp.setup(camera)
    lamp.env.background_mode = Environment.BG_COLOR
    lamp.env.background_color = Color.TRANSPARENT
    lamp.env.glow_enabled = false
    lamp.env.fog_enabled = false
    lamp.daylight.shadow_enabled = false
    lamp.daylight.light_energy = 1.22
    lamp.env.ambient_light_energy = .768
    lamp.vignette.set_shader_parameter("amount", 0.)
    # Show the actual tiled roof and chimney above the cutaway rooms.
    var shader := Pieces.FORM.code
    eaves.code = shader.replace("void fragment() {", "void fragment() {\n if (local_pos.y < 2.36) { discard; }")


func portrait(column: int, style: int) -> Image:
    model = Node3D.new()
    vp.add_child(model)
    var look := Vector3(0., 2., 0.)
    var eye := Vector3(.204, .331, 1.)
    camera.size = 7.45
    match column:
        3:
            quick_room(style)
            eye = Vector3(.854, .871, 1.)
            look.y = 1.18
        4:
            cottage(style, false)
            eye = Vector3(.459, .376, 1.)
        _:
            furnished(style, column)
    camera.position = look + eye.normalized()*12.
    camera.look_at(look)
    for i in 2:
        await RenderingServer.frame_post_draw
    var img := vp.get_texture().get_image()
    model.free()
    img.convert(Image.FORMAT_RGBA8)
    var bounds := img.get_used_rect()
    if bounds.size.y < CELL.y or not Rect2i(Vector2i(2, 2), vp.size-Vector2i(4, 4)).encloses(bounds):
        push_error("Clipped or missing artwork in column %d, paint %d, bounds %s" % [column, style, bounds])
        return null
    img = img.get_region(bounds)
    img.fix_alpha_edges()
    var limit := Vector2(CELL-2*PADDING) / Vector2(bounds.size)
    var dest := Vector2i((Vector2(bounds.size)*minf(limit.x, limit.y)).round())
    img.resize(dest.x, dest.y, Image.INTERPOLATE_LANCZOS)
    img.fix_alpha_edges()
    return img


func bake() -> void:
    setup()
    var sheet := Image.create_empty(COLUMNS*CELL.x, 6*CELL.y, false, Image.FORMAT_RGBA8)
    for style in 6:
        for column in COLUMNS:
            var img := await portrait(column, style)
            if not img:
                quit(1)
                return
            var cell := Vector2i(column, style)*CELL
            var pos := Vector2i((CELL.x-img.get_width())/2, CELL.y-PADDING.y-img.get_height())
            sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), cell+pos)
    sheet.fix_alpha_edges()
    var out := ProjectSettings.globalize_path("res://assets/art/build_homes.png")
    var result := sheet.save_png(out)
    print("Rendered ", COLUMNS*6, " builder miniatures to ", out)
    vp.free()
    quit(0 if result == OK else 1)
