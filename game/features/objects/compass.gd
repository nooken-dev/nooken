extends MeshInstance3D
## A slip-glazed shell over the molded geography in link.glb.
signal printed

const Kit := preload("res://features/objects/kit.gd")
const Icons := preload("res://features/objects/link_icons.gd")
const GLAZE := preload("res://features/objects/compass.gdshader")
const ART_SIZE := Vector2i(224, 224)

static var _shell: SphereMesh
var _site: String


static func mount_glaze(model: Node3D, icons: Icons, url: String) -> MeshInstance3D:
    var glaze := new()
    glaze.name = "FaviconGlaze"
    glaze.hide()
    if not _shell:
        _shell = SphereMesh.new()
        _shell.radius = .182
        _shell.height = .364
        _shell.radial_segments = 64
        _shell.rings = 32
    glaze.mesh = _shell
    glaze.position.y = .313
    glaze.rotation.z = -.321
    glaze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    model.add_child(glaze)
    glaze._site = Icons.origin(url)
    var favicon := icons.texture(glaze._site)
    if favicon:
        glaze._print(glaze._site, favicon)
    elif glaze._site:
        icons.loaded.connect(glaze._print)
    return glaze


func _print(site: String, favicon: Texture2D) -> void:
    if site != _site:
        return
    var enamel := ShaderMaterial.new()
    enamel.shader = GLAZE
    enamel.set_shader_parameter("favicon", favicon)
    material_override = enamel
    show()
    printed.emit()


static func portrait(target: TextureRect, icons: Icons, item: Dictionary) -> void:
    if DisplayServer.get_name() == "headless":
        return
    target.name = "CompassPortrait"
    var view := SubViewport.new()
    view.size = ART_SIZE
    view.own_world_3d = true
    view.transparent_bg = true
    view.msaa_3d = Viewport.MSAA_4X
    view.render_target_update_mode = SubViewport.UPDATE_DISABLED
    target.add_child(view)
    var model := Kit.make("link", int(item.style))
    view.add_child(model)
    var world := WorldEnvironment.new()
    world.environment = Environment.new()
    world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    world.environment.ambient_light_color = Color("fff2de")
    world.environment.ambient_light_energy = .7
    view.add_child(world)
    var key := DirectionalLight3D.new()
    key.rotation_degrees = Vector3(-38., -27., 0.)
    key.light_energy = 1.1
    view.add_child(key)
    var lens := Camera3D.new()
    lens.projection = Camera3D.PROJECTION_ORTHOGONAL
    lens.size = .60
    lens.position = Vector3(.24, .46, 1.)
    view.add_child(lens)
    lens.look_at(Vector3(0., .26, 0.))
    lens.current = true

    var shell := mount_glaze(model, icons, item.get("url", ""))
    var update := view.set.bind("render_target_update_mode", SubViewport.UPDATE_ONCE)
    var show_art := target.set.bind("texture", view.get_texture())
    shell.connect("printed", update)
    shell.connect("printed", show_art)
    if shell.visible:
        update.call()
        show_art.call()
