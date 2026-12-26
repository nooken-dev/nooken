extends Node3D
## The landing page supplies the playhead. The game owns the character rigs,
## terrain, suit and furniture. No desktop processes or player data are opened.
const Actor := preload("res://world/people/actor.gd")
const Vanish := preload("res://world/vanish.gd")
const Objects := preload("res://features/objects/kit.gd")
const Kit := preload("res://plugins/external/moon/kit.gd")
const Terrain := preload("res://plugins/external/moon/terrain.gd")
const Heavens := preload("res://plugins/external/moon/heavens.gd")
const Suit := preload("res://plugins/external/moon/suit.gd")
const Dust := preload("res://plugins/external/moon/dust.gd")
const RADIUS := 60. / PI
const ARRIVAL := .745
const LANDING := ARRIVAL + 1.12 / 20.
var effects := Vanish.new()
var visit: Vanish.Visit
var trail := Dust.new()
var tracks := Dust.new()
var player := Actor.new()
var fox := Actor.new()
var camera := Camera3D.new()
var sky: MeshInstance3D
var heavens := Heavens.new()
var dish: Node3D
var computer: Node3D
var soil: ShaderMaterial
var pieces: Array[Node3D] = []
var placed := 0
var placement_age := 1.
var showing_grid := false
var page
var elapsed := 0.
var last := -1.
var anchor := Vector2.ZERO
var running := true
var orbit := 0.
var tilt := 0.
var intro := 1.
var measured := false
var contact := MeshInstance3D.new()


# Moon coordinates are arc lengths. Stand the actors and the entire desk on
# the local tangent so feet and furniture stay on the curved surface together.
func ground(at: Vector2, yaw := 0.) -> Transform3D:
    var basis := Basis(Vector3.FORWARD, at.x / RADIUS) * Basis(Vector3.RIGHT, at.y / RADIUS)
    return Transform3D(basis * Basis(Vector3.UP, yaw), (basis.y - Vector3.UP) * RADIUS)


func place(item: Node3D, x: float, z: float, yaw := 0.) -> Node3D:
    add_child(item)
    item.transform = ground(Vector2(x, z), yaw)
    return item


func studio() -> void:
    var desk := place(Objects.make("desk", 2), 0., -.32, -.18)
    for piece in [["computer", Vector3(-.20, .86, -.19)], ["keyboard", Vector3(-.26, .86, .267)],
                  ["lamp_desk", Vector3(.85, .86, -.16)]]:
        var object := Objects.make(piece[0], 4)
        desk.add_child(object)
        object.position = piece[1]
        if piece[0] == "computer": computer = object
    place(Kit.make("moon_habitat"), -5.7, -4.1, .42)
    place(Kit.make("moon_greenhouse", 1), -9.3, -1., .34)
    place(Kit.make("moon_solar"), -10.1, -5.6, .47)
    place(Kit.make("moon_beacon"), -5., 2.15)
    place(Kit.make("moon_beacon"), 7.6, 1.5)
    place(Kit.make("moon_crate", 4), -4.1, -1.21, -.18)
    place(Kit.make("moon_beacon"), -2.65, -2.)
    place(Kit.make("moon_crate", 1), -3.5, -1.83, .3)
    place(Kit.make("moon_solar", 4), -.65, -6.2, -.18)
    place(Kit.make("moon_rover"), 5.7, -1.15, -.87)
    place(Kit.make("moon_flag"), 6.6, -3.9, -.38)
    place(Kit.make("moon_crate"), 7.8, -.35, .2)
    place(Kit.rocket(), 11.6, -6., -.35)
    dish = place(Kit.make("moon_dish"), 3.22, -6.85, -.6)
    # Keep the indices aligned with the Builder choices in src/lib/tour.ts.
    for id in ["moon_greenhouse", "moon_solar", "moon_flag", "moon_rover",
            "moon_dish", "moon_crate", "moon_beacon", "moon_habitat"]:
        var piece := place(Kit.make(id), 2.65, -2.55, -.18)
        piece.hide()
        pieces.append(piece)


func build(t: float, delta: float) -> void:
    var grid := t >= .505 and t < .725
    if showing_grid != grid:
        showing_grid = grid
        soil.set_shader_parameter("spacing", .5 if grid else 0.)
    if page and placed != int(page.tourItem):
        pieces[placed].hide()
        placed = clampi(int(page.tourItem), 0, pieces.size() - 1)
        placement_age = 0.
    placement_age += delta
    var item := pieces[placed]
    var progress := minf(smoothstep(.546, .6, t), smoothstep(0., .24, placement_age))
    item.visible = progress > 0.
    if not item.visible: return
    # The preview settles onto the actual curved surface. Keep the chosen
    # object there when the camera comes back down to walking height.
    var size := progress + .18 * sin(PI * progress)
    item.transform = ground(Vector2(2.65, -2.55), -.18).scaled_local(Vector3.ONE * size)


func sunlight() -> void:
    var environment := WorldEnvironment.new()
    var ambient := Environment.new()
    ambient.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
    ambient.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
    ambient.tonemap_mode = Environment.TONE_MAPPER_ACES
    # Leave headroom for the warm key on white fur and lunar dust in
    # the WebGL additive pass. Keep the sky and shadows in the same grade.
    ambient.tonemap_exposure = .76
    ambient.tonemap_white = 5.
    ambient.adjustment_enabled = true
    ambient.adjustment_contrast = 1.01
    ambient.adjustment_saturation = 1.02
    environment.environment = ambient
    add_child(environment)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-26., -43., 0.)
    sun.light_color = Color("ffdfbf")
    sun.light_energy = 1.88
    sun.light_angular_distance = .53
    sun.shadow_enabled = true
    sun.directional_shadow_max_distance = 22.
    sun.shadow_bias = .042
    sun.shadow_normal_bias = 1.18
    sun.shadow_blur = 2.35
    sun.directional_shadow_blend_splits = true
    sun.directional_shadow_split_1 = .148
    sun.directional_shadow_split_2 = .338
    sun.directional_shadow_split_3 = .61
    add_child(sun)


func shadows() -> void:
    var quad := QuadMesh.new()
    quad.size = Vector2(2., 2.)
    var material := ShaderMaterial.new()
    material.shader = preload("res://contact.gdshader")
    material.render_priority = -100
    quad.material = material
    contact.mesh = quad
    contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    contact.position.z = -1.
    contact.extra_cull_margin = 2.
    camera.add_child(contact)


# The crew arrival scales the contact shadow with the rig. Use the game's
# ground shader without pulling every furnishing in world/props.gd into Web.
func shade(actor: Node3D, width: float, depth: float) -> void:
    var shadow := MeshInstance3D.new()
    shadow.name = "Shade"
    shadow.mesh = PlaneMesh.new()
    var material := ShaderMaterial.new()
    material.shader = preload("res://world/scenery/contact.gdshader")
    shadow.material_override = material
    shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    shadow.scale = Vector3(width * .68, 1., depth * .68)
    shadow.position.y = .025
    actor.add_child(shadow)


func arrival(t: float) -> void:
    fox.visible = t >= ARRIVAL
    if t >= ARRIVAL and t < LANDING:
        if not visit:
            visit = effects.visit(fox, false, false)
        # Visit normally advances on a clock. Sample it at the playhead so
        # pausing, scrolling backwards and replaying preserve the same pose.
        visit.phase = inverse_lerp(LANDING, ARRIVAL, t)
        visit.advance(0., false)
    elif visit:
        visit.clear()
        visit = null


func _ready() -> void:
    var globe := Node3D.new()
    globe.position.y = -RADIUS
    add_child(globe)
    soil = Terrain.build(globe, RADIUS, Vector2(59., 14.))
    sky = Heavens.build(self)
    sky.rotation = Vector3(-.091, .17, 0.)
    sunlight()
    studio()
    add_child(trail)
    add_child(tracks)
    add_child(player)
    player.setup()
    shade(player, 1.04, .85)
    Suit.equip(player)
    add_child(fox)
    fox.setup("fox")
    fox.set_agent_outfit(1, 0)
    shade(fox, .98, .83)
    add_child(effects)
    add_child(camera)
    camera.fov = 39.8
    shadows()
    if OS.has_feature("web"):
        page = JavaScriptBridge.get_interface("window")
    frame(0., 0.)
    if page:
        # Warm the fox, ribbons and sparks together behind the poster.
        set_process(false)
        arrival(lerpf(ARRIVAL, LANDING, .7))
        await RenderingServer.frame_post_draw
        set_process(true)
        frame(page.tourProgress, 0.)
        await RenderingServer.frame_post_draw
        page.tourReady()
        anchor = Vector2.ZERO


func _process(delta: float) -> void:
    if page:
        if page.tourRunning != running:
            running = page.tourRunning
            RenderingServer.render_loop_enabled = running
            anchor = Vector2.ZERO
        if not running: return
        orbit = page.tourYaw
        tilt = page.tourTilt
        intro = page.tourEntry
        # Keep the scene responsive on smaller screens and software WebGL.
        if not measured and elapsed > 1.5:
            measured = true
            if Engine.get_frames_per_second() < 24:
                get_viewport().msaa_3d = Viewport.MSAA_2X
                contact.hide()
    elapsed += delta
    var progress: float = page.tourProgress if page else fmod(elapsed / 20., 1.)
    frame(progress, delta)


func pose(actor: Node3D, at: Vector2, angle: float, delta: float) -> void:
    var target := ground(at, angle)
    var speed := actor.position.distance_to(target.origin) / maxf(delta, .001)
    actor.transform = target
    speed = minf(speed, 5.5) if last >= 0. else 0.
    actor.pose(speed, "", delta)
    if actor.footfall and speed >= .1 and delta > 0.:
        var dust = trail if actor == player else tracks
        dust.kick(target, speed)


func frame(t: float, delta: float) -> void:
    var approach := smoothstep(0., .14, t)
    var stroll := smoothstep(.406, .572, t)
    var agent := smoothstep(LANDING, .897, t)
    var lean := smoothstep(.1, .204, t) - smoothstep(.345, .45, t)
    var overhead := smoothstep(.451, .558, t) - smoothstep(.657, ARRIVAL, t)
    build(t, delta)
    var pos := Vector2(-3.52, 1.22).lerp(Vector2(-.35, .72), approach)
    pos += Vector2(4.48 * stroll, .45 * sin(PI * stroll))
    var facing := lerpf(1.74, PI, smoothstep(.101, .144, t))
    facing = lerpf(facing, 1.42, smoothstep(.387, .46, t))
    facing = lerpf(facing, -2.76, smoothstep(.535, .59, t))
    facing = lerpf(facing, -1.44, smoothstep(.716, .855, t))
    pose(player, pos, facing, delta)
    var companion := Vector2(1.43, 1.92).lerp(Vector2(2.56, .6), agent)
    pose(fox, companion, lerpf(2.35, 1.22, smoothstep(.56, 1., agent)), delta)
    arrival(t)
    if t >= .897 and last < .897: fox.gesture("wave")

    # Match the native walking lens (11 m, 14°) and orbit around the
    # ground normal. Keep both actors in view at the end of the walk.
    var rect := get_viewport().get_visible_rect().size
    var wide: bool = page.tourWide if page else rect.aspect() > 1.2
    var retreat: float = page.tourDistance if page else 0.
    var shift := (.155 if wide else 0.) * (1. - retreat)
    var at := Vector2(pos.x * .79 + .08 * stroll, .54 + overhead * .36)
    var pivot := ground(at)
    var target := pivot.origin + pivot.basis.y * (1.11 - overhead * .43)
    var pitch := deg_to_rad(14. - 2. * lean + 18. * overhead + tilt - 5. * (1. - intro))
    var yaw := -.14 + .25 * stroll + .235 * overhead + orbit - .18 * (1. - intro)
    var distance := (11. - 1.4 * lean + 3.2 * (1. - intro)) * maxf(1., 1.04 / rect.aspect())
    # Frame the new building and the player's feet above the catalog.
    distance += 4.4 * overhead
    # Fly back from the workstation as the page brings its windows forward.
    pitch += deg_to_rad(7.) * retreat
    yaw -= .36 * retreat
    distance += 8.2 * retreat
    var arm := Vector3(0., sin(pitch), cos(pitch)).rotated(Vector3.UP, yaw)
    camera.position = target + pivot.basis * arm * distance
    camera.look_at(target, pivot.basis.y)
    var half_width := distance * tan(deg_to_rad(camera.fov * .5)) * rect.aspect()
    camera.position -= camera.global_basis.x * (half_width * 2. * shift)
    sky.rotation = Vector3(-.11 - .064 * stroll, .08 + .102 * stroll - shift, 0.)
    sky.global_position = camera.global_position
    sky.material_override.set_shader_parameter("elapsed", elapsed)
    heavens.advance(sky, camera, delta)
    Kit.set_azimuth(dish, sin(elapsed * .29) * .65)
    if page and (t < .155 or t > .76):
        var desk := t < .155
        var point := (computer.global_position + computer.global_basis.y * 1.02 if desk
            else fox.global_position + fox.global_basis.y * 1.63)
        var ratio := camera.unproject_position(point) / rect
        if ratio.distance_squared_to(anchor) > .0000003:
            anchor = ratio
            page.tourAnchor("desk" if desk else "fox", ratio.x, ratio.y)
    else:
        anchor = Vector2.ZERO
    last = t
