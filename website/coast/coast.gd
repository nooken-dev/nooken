extends Node3D
## A short walk on Landside's north shore. Only the page's playhead, camera
## and visibility are shared with the scene. The app windows stay in the DOM.

const Actor := preload("res://world/people/actor.gd")
const Bay := preload("res://world/scenery/bay.gd")
const Daylight := preload("res://world/light.gd")
const Objects := preload("res://features/objects/kit.gd")
const Pieces := preload("res://world/scenery/pieces.gd")

const VERTICAL_FOV := 42.

var bay := Bay.new()
var light := Daylight.new()
var player := Actor.new()
var panda := Actor.new()
var camera := Camera3D.new()
var computer: Node3D
var page
var running := true
var elapsed := 0.
var previous := -1.
var anchor := Vector2.ZERO
var anchor_target := ""


func place(item: Node3D, x: float, z: float, yaw := 0.) -> Node3D:
    add_child(item)
    item.position = Vector3(x, bay.ground_height(Vector2(x, z)), z)
    item.rotation.y = yaw
    return item


func seaside() -> void:
    var desk := place(Objects.make("desk"), -1.74, -13.94, .16)
    for piece in [["computer", Vector3(-.20, .86, -.19)], ["keyboard", Vector3(-.26, .86, .267)],
                  ["lamp_desk", Vector3(.85, .86, -.16)]]:
        var object := Objects.make(piece[0])
        desk.add_child(object)
        object.position = piece[1]
        if piece[0] == "computer": computer = object
    place(Objects.make("rug"), -1.61, -13.38, .16)
    place(Objects.make("chair"), -2.51, -12.83, 2.78)
    # Frame the headland with two small groups of the island's orchard trees.
    for entry in [
        ["pear_tree", -5.1, -14.8, .50, 1], ["fir", -7.14, -16.3, .24, 0],
        ["fir", -4.2, -17.7, .71, 1], ["pear_tree", 5.5, -15.2, -.4, 0],
        ["fir", 7.8, -15.7, 1.5, 0], ["fir", 4.22, -17.42, -.8, 0],
        ["flowers", -4.14, -13.1, .4, 2], ["bush", -5.5, -13.42, .06, 0],
        ["rock", 4.05, -14.6, .7, 2], ["flowers", 4.01, -13.64, .34, 1],
        ["bush", 5.02, -13.66, .16, 2], ["flowers", 5.9, -13.3, -.4, 1],
        ["bush", -5.8, -9.8, .22, 2], ["flowers", -4.78, -9.59, .4, 0],
        ["flowers", 4.3, -9.56, .1, 0], ["bush", 5.17, -9.69, .11, 1],
    ]:
        place(Pieces.make(entry[0], entry[4]), entry[1], entry[2], entry[3])


func _ready() -> void:
    add_child(camera)
    camera.fov = VERTICAL_FOV
    add_child(light)
    light.setup(camera)
    # A fixed daytime grade for the GL Compatibility renderer on the web.
    light.env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    light.env.tonemap_exposure = .87
    light.env.adjustment_saturation = 1.
    light.env.adjustment_contrast = 1.
    light.env.fog_depth_begin = 12.
    light.env.fog_depth_end = 91.
    light.env.ambient_light_energy = .6
    light.daylight.light_energy = .69
    light.daylight.directional_shadow_max_distance = 24.
    light.daylight.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
    add_child(bay)
    bay.setup()
    for cloud in bay.get_node("Archipelago/Cumulus").get_children():
        cloud.scale *= .78
    seaside()
    add_child(player)
    player.setup()
    add_child(panda)
    panda.setup("red_panda")
    if OS.has_feature("web"):
        page = JavaScriptBridge.get_interface("window")
    if page:
        # Compile both character materials behind the page's matching still.
        set_process(false)
        frame(1., 0.)
        await RenderingServer.frame_post_draw
        previous = -1.
        frame(page.coastProgress, 0.)
        await RenderingServer.frame_post_draw
        page.coastReady()
        anchor_target = ""
        set_process(true)


func _process(delta: float) -> void:
    if page and page.coastRunning != running:
        running = page.coastRunning
        RenderingServer.render_loop_enabled = running
        bay.process_mode = Node.PROCESS_MODE_INHERIT if running else Node.PROCESS_MODE_DISABLED
        anchor_target = ""
    if not running: return
    elapsed += delta
    var progress: float = page.coastProgress if page else fmod(elapsed / 7., 1.)
    frame(progress, delta)


func pose(actor: Node3D, point: Vector2, angle: float, delta: float) -> void:
    var target := Vector3(point.x, bay.ground_height(point), point.y)
    var speed := actor.position.distance_to(target) / maxf(.001, delta)
    actor.position = target
    actor.rotation.y = angle
    actor.pose(minf(speed, 5.5) if previous >= 0. else 0., "", delta)


func frame(t: float, delta: float) -> void:
    var stroll := smoothstep(.045, .42, t)
    var approach := smoothstep(.48, .94, t)
    var meet := smoothstep(.77, .94, t)
    var here := Vector2(-1.18, -12.76).lerp(Vector2(1.75, -11.68), stroll)
    here.y += .46 * sin(stroll * PI)
    var facing := lerp_angle(-2.62, .96, smoothstep(0., .083, t))
    facing = lerp_angle(facing, 1.97, smoothstep(.12, .4, t))
    facing = lerp_angle(facing, -.78, smoothstep(.67, .875, t))
    pose(player, here, facing, delta)
    var companion := Vector2(-8.85, -11.24).lerp(Vector2(.16, -11.56), approach)
    panda.visible = t >= .48
    pose(panda, companion, lerpf(1.605, .69, meet), delta)
    if t >= .914 and previous >= 0. and previous < .914: panda.gesture("wave")
    player.set_interest(panda.head_center() if t >= .786 else Vector3.INF)
    panda.set_interest(player.head_center() if t >= .80 else Vector3.INF)

    var rect := get_viewport().get_visible_rect().size
    var orbit: float = page.coastYaw if page else 0.
    var tilt: float = page.coastTilt if page else 0.
    var camera_pan := smoothstep(.015, .475, t)
    # Match object-fit: cover during the handoff from the filmed walk.
    # A wider stage crops the top and bottom of the original camera frustum.
    var aspect := rect.aspect()
    if page and page.coastAspect:
        aspect = float(page.coastAspect)
    var crop := minf(1., aspect / rect.aspect())
    camera.fov = rad_to_deg(2. * atan(tan(deg_to_rad(VERTICAL_FOV * .5)) * crop))
    var narrow := 1. - smoothstep(.81, 1.4, aspect)
    var target := Vector3(-.96, 1.62, -12.99).lerp(Vector3(.38 - narrow * .68, 1.64, -12.11), camera_pan)
    var pitch := deg_to_rad(5.6 + 1.1 * camera_pan - 1.3 * meet + tilt)
    var yaw := -.078 + .132 * camera_pan + .089 * approach + orbit
    var distance := maxf(8.32 - .61 * camera_pan - .62 * approach, (6.52 + 1.9 * camera_pan) / aspect)
    var arm := Vector3(0., sin(pitch), cos(pitch)).rotated(Vector3.UP, yaw)
    camera.position = target + arm * distance
    camera.look_at(target)
    if page:
        var who := "desk" if t < .48 else "panda"
        var point := computer.global_position + Vector3.UP * 1.14 if t < .48 else panda.caption_anchor()
        var ratio := camera.unproject_position(point) / rect
        if who != anchor_target or ratio.distance_squared_to(anchor) > .0000003:
            anchor_target = who
            anchor = ratio
            page.coastAnchor(who, ratio.x, ratio.y)
    previous = t
