extends Node3D
## Lightning burns through the fabric. The visitor throws the exposed ribs away.
signal struck

const U := preload("res://ui/paint.gd")
const Art := preload("res://world/people/attention_art.gd")
const LIGHTNING := preload("res://world/people/attention_lightning.gdshader")
const RIPPLE := preload("res://world/people/attention_ripple.gdshader")
const CANOPY := preload("res://world/people/attention_canopy.gdshader")
const FIRE := preload("res://world/people/attention_fire.gdshader")
const SMOKE := preload("res://world/people/attention_smoke.gdshader")
const TIP := Vector3(0., 1.24, 0.)
# All reactions use the instant of contact as zero, independent of the wait.
const BURNED := 1.36
const THROW := 2.28
const THROW_TIME := .72
const LEADER_TIME := .18
const BOLT_FADE := .32
const RADIUS := .71
const PANELS := 8
const SKY_HEIGHT := 8.2
const HOUSING := AABB(Vector3(-.72, -.17, -.72), Vector3(1.44, 1.45, 1.44))

static var _cloth_mesh: ArrayMesh
var reduced_motion := false
var hand := 0
var delay := .0
var age := .0
var time := .0
var fear := .0
var toss := .0
var raise := .0
var jump := .0
var crouch := .0
var wave := .0
var _umbrella := Node3D.new()
var _crown := Node3D.new()
var _canopy: MeshInstance3D
var _cloth := ShaderMaterial.new()
var _frame := Art.paint(&"attention_umbrella.frame")
var _flames: Array[MeshInstance3D] = []
var _sparks: Array[MeshInstance3D] = []
var _smoke: MeshInstance3D
var _smoke_paint := ShaderMaterial.new()
var _drops: Array[MeshInstance3D] = []
var _burn_light := OmniLight3D.new()
var _bolt: MeshInstance3D
var _bolt_paint := ShaderMaterial.new()
var _ripple: MeshInstance3D
var _ripple_paint := ShaderMaterial.new()
var _flash := OmniLight3D.new()
var _release := Transform3D.IDENTITY
var _released := false

func _init() -> void:
    name = "AttentionUmbrella"
    hide()
    add_child(_umbrella)
    _crown.position = TIP
    _umbrella.add_child(_crown)
    var handle := Art.paint(&"attention_umbrella.trim")
    Art.rod(_umbrella, "Shaft", Vector3.DOWN * .08, TIP, .021, _frame)
    Art.rod(_umbrella, "Grip", Vector3.DOWN * .079, Vector3.UP * .105, .044, handle)
    Art.rod(_umbrella, "Ferrule", TIP - Vector3.UP * .10, TIP, .037, _frame)
    Art.rod(_umbrella, "Runner", Vector3.UP * .59, Vector3.UP * .71, .037, _frame)
    for segment in 7:
        var a := float(segment) * PI / 7.
        var b := float(segment + 1) * PI / 7.
        var center := Vector3(.0, -.056, .084)
        Art.rod(_umbrella, "Hook", center + Vector3(0., -sin(a), -cos(a)) * .084,
            center + Vector3(0., -sin(b), -cos(b)) * .084, .033, handle)
    for i in PANELS:
        var angle := TAU * i / PANELS
        var apex := _fabric(angle, .0)
        var shoulder := _fabric(angle, .62)
        var edge := _fabric(angle, 1.)
        Art.rod(_crown, "Rib", apex, shoulder, .014, _frame)
        Art.rod(_crown, "Rib", shoulder, edge, .014, _frame)
        Art.rod(_crown, "Brace", Vector3.DOWN * .53, shoulder, .011, _frame)
        Art.rod(_crown, "RibCap", edge, edge + (edge - shoulder).normalized() * .045, .021, _frame)
    _cloth.shader = CANOPY
    for role: String in ["cloth", "panel", "trim", "ember", "frame", "spark"]:
        U.bind_color(_cloth, NodePath("shader_parameter/" + role), StringName("attention_umbrella." + role))
    _canopy = Art.piece(_crown, "Fabric", _canopy_mesh(), _cloth)

    _bolt_paint.shader = LIGHTNING
    U.bind_color(_bolt_paint, ^"shader_parameter/core", &"attention_umbrella.bolt_core")
    U.bind_color(_bolt_paint, ^"shader_parameter/fringe", &"attention_umbrella.bolt_fringe")
    U.bind_color(_bolt_paint, ^"shader_parameter/corona", &"attention_umbrella.corona")
    _bolt = Art.piece(self, "Lightning", null, _bolt_paint)
    _bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _ripple_paint.shader = RIPPLE
    U.bind_color(_ripple_paint, ^"shader_parameter/core", &"attention_umbrella.bolt_core")
    U.bind_color(_ripple_paint, ^"shader_parameter/flash_color", &"attention_umbrella.bolt_fringe")
    var disc := QuadMesh.new()
    disc.size = Vector2(2.65, 2.65)
    _ripple = Art.piece(self, "Impact", disc, _ripple_paint)
    _ripple.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _flash.omni_range = 3.7
    _flash.omni_attenuation = 1.23
    U.bind_color(_flash, ^"light_color", &"attention_umbrella.bolt_fringe")
    add_child(_flash)

    # A single rising column outlives the individual flames on the ribs.
    _smoke_paint.shader = SMOKE
    U.bind_color(_smoke_paint, ^"shader_parameter/soot", &"attention_umbrella.smoke")
    U.bind_color(_smoke_paint, ^"shader_parameter/silver", &"attention_umbrella.vapor")
    U.bind_color(_smoke_paint, ^"shader_parameter/ember", &"attention_umbrella.ember")
    var plume := QuadMesh.new()
    plume.size = Vector2(1.82, 1.67)
    _smoke = Art.piece(self, "Smoke", plume, _smoke_paint)
    _smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var tongue := QuadMesh.new()
    tongue.size = Vector2(.72, 1.03)
    var spark := Art.paint(&"attention_umbrella.ember", .94)
    var cinder := PrismMesh.new()
    cinder.size = Vector3(.030, .083, .030)
    var drop := SphereMesh.new()
    drop.radius = .041
    drop.height = .15
    drop.radial_segments = 10
    drop.rings = 6
    var water := Art.paint(&"attention_umbrella.droplet", .32)
    for i in 3: _drops.append(Art.piece(self, "SweatDrop", drop, water))
    for i in PANELS:
        var flame := ShaderMaterial.new()
        flame.shader = FIRE
        flame.set_shader_parameter("seed", 11.7 * i)
        U.bind_color(flame, ^"shader_parameter/outer", &"attention_umbrella.ember")
        U.bind_color(flame, ^"shader_parameter/core", &"attention_umbrella.spark")
        U.bind_color(flame, ^"shader_parameter/hot", &"attention_umbrella.trim")
        var piece := Art.piece(self, "Flame", tongue, flame)
        piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        _flames.append(piece)
        for j in 2: _sparks.append(Art.piece(self, "Ember", cinder, spark))
    for piece: MeshInstance3D in _sparks + _drops:
        piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _burn_light.omni_range = 1.82
    U.bind_color(_burn_light, ^"light_color", &"attention_umbrella.ember")
    add_child(_burn_light)

static func _fabric(angle: float, reach: float) -> Vector3:
    var scallop := .072 * absf(sin(angle * PANELS * .5)) * pow(reach, 4.)
    return Vector3(sin(angle) * RADIUS * reach, -.065 - .32 * pow(reach, 2.25) + scallop,
        cos(angle) * RADIUS * reach)

static func _canopy_mesh() -> ArrayMesh:
    if _cloth_mesh: return _cloth_mesh
    var mesh := SurfaceTool.new()
    mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in PANELS:
        for sector in 6:
            for j in 6:
                for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE,
                        Vector2.ZERO, Vector2.ONE, Vector2.DOWN]:
                    var uv := Vector2(i, 0.) + (Vector2(sector, j) + corner) / 6.
                    mesh.set_uv(uv)
                    mesh.add_vertex(_fabric(TAU * uv.x / PANELS, uv.y))
    mesh.generate_normals()
    _cloth_mesh = mesh.commit()
    return _cloth_mesh

# Displace midpoints in successively smaller steps. The endpoints of each
# fork remain joined to their parent, including the final point on the cap.
static func _channel(start: Vector3, end: Vector3, divisions: int) -> PackedVector3Array:
    var path := PackedVector3Array([start, end])
    var across := Vector3(end.y - start.y, start.x - end.x, .0).normalized()
    var bend := start.distance_to(end) * .17
    for level in divisions:
        var split := PackedVector3Array([start])
        for i in range(1, path.size()):
            split.append((path[i - 1] + path[i]) * .5 + across * randf_range(-bend, bend))
            split.append(path[i])
        path = split
        bend *= .56
    return path

static func _lightning_mesh() -> ArrayMesh:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var root := Vector3(randf_range(-.95, 1.28), SKY_HEIGHT, -1.06)
    var trunk := _channel(root, Vector3.ZERO, 7)
    var first := _stroke(surface, trunk, .235, 0, false)
    for i in 9:
        var start := trunk[29 + i * 11 + randi_range(-3, 3)]
        var length := minf(start.y * .81, randf_range(.49, 1.65))
        var fork_side := -1. if i % 2 else 1.
        var fork := _channel(start, start + Vector3(fork_side * length * randf_range(.45, 1.31), -length, .13), 4)
        first = _stroke(surface, fork, .094, first, true)
        var split := fork[7]
        var tip := split + Vector3(-fork_side * .28, -.42, .17) * length
        first = _stroke(surface, _channel(split, tip, 3), .048, first, true)
    return surface.commit()

static func _stroke(surface: SurfaceTool, points: PackedVector3Array, width: float, first: int, branch: bool) -> int:
    var axis := points[-1] - points[0]
    var across := Vector3(-axis.y, axis.x, .0).normalized()
    for i in points.size():
        var t := float(i) / (points.size() - 1)
        var span := width * (1. - .85 * t if branch else 1. - .22 * t)
        var energy := 1. - smoothstep(.42, 1., t) if branch else 1.
        for edge in 2:
            surface.set_uv(Vector2(float(edge), energy))
            surface.set_uv2(Vector2(points[i].y, .0))
            surface.add_vertex(points[i] + across * span * (2. * edge - 1.))
        if i == 0: continue
        var current := first + i * 2
        for vertex: int in [current - 2, current - 1, current, current - 1, current + 1, current]:
            surface.add_index(vertex)
    return first + points.size() * 2

static func side(lead: int) -> float:
    return -1. if lead == 0 else 1.

static func estimated_grip(camera: Camera3D, feet: Vector3, height: float, lead: int) -> Transform3D:
    var stance := Art.face_camera(camera, feet)
    return Transform3D(stance, feet + stance * Vector3(side(lead) * .42, height * .49, .17))

static func sweep_bounds(camera: Camera3D, feet: Vector3, height: float, lead: int, still: bool) -> Rect2:
    var grip := estimated_grip(camera, feet, height, lead)
    var sweep := Art.projected(camera, HOUSING.grow(.10), grip)
    # The tossed frame flies away from the lens. Project its arc separately
    # so the near corners of the canopy do not enlarge the entire throw.
    if not still:
        sweep = sweep.expand(camera.unproject_position(grip * Vector3(side(lead) * 1.58, .74, -.32)))
        sweep = sweep.expand(camera.unproject_position(grip * Vector3(.0, 1.91, .0)))
    return sweep

func bounds(camera: Camera3D) -> Rect2:
    return Art.projected(camera, HOUSING, _umbrella.global_transform) if _umbrella.visible else Rect2()

func begin() -> void:
    _bolt.mesh = _lightning_mesh()
    delay = randf_range(2.85, 5.25)
    time = .0
    age = -delay
    _released = false
    hide()

func advance(dt: float) -> void:
    var previous := age
    time = 1. if reduced_motion else time + dt
    age = time - delay
    raise = smoothstep(.14, .64, time)
    fear = smoothstep(-.03, .10, age) * (1. - smoothstep(1.70, 2.1, age))
    toss = smoothstep(THROW - .32, THROW, age) * (1. - smoothstep(THROW, THROW + .36, age))
    var flight := clampf((age - .075) / .56, .0, 1.)
    jump = 1.13 * flight * (1. - flight)
    crouch = .078 * (1. - smoothstep(.11, .46, time)) + .088 * smoothstep(.50, .65, age) * (1. - smoothstep(.65, .90, age))
    wave = .0 if reduced_motion else smoothstep(.54, .93, time) * (1. - smoothstep(-.31, -.02, age))
    if previous < .0 and age >= .0 and not reduced_motion: struck.emit()

func finished() -> bool:
    return age >= THROW + THROW_TIME

func hold(facing: Basis, grip: Vector3, head: Vector3) -> void:
    var opening := smoothstep(.30, .72, time)
    var spread := .115 + .885 * opening + .085 * sin(PI * smoothstep(.54, .91, time))
    _crown.scale = Vector3(spread, 1. + .86 * (1. - opening), spread)
    var hand_side := side(hand)
    # Tilt the near rim back so the face stays visible from an elevated camera.
    var recoil := maxf(.0, age - .12)
    var wobble := .29 * sin(22. * recoil) * exp(-2.48 * recoil)
    var angle := -.17 * raise + .24 * fear + .60 * toss + wobble
    var tilt := Basis.from_euler(Vector3(-.28 * raise - .19 * fear, .08 * wave * sin(5. * time), -hand_side * angle))
    var pose := Transform3D(facing * tilt, grip)
    if age < THROW:
        _umbrella.global_transform = pose
    elif not finished():
        if not _released:
            _release = pose
            _released = true
        var flight := (age - THROW) / THROW_TIME
        var swing := Basis(Vector3.BACK, -hand_side * flight * 4.1)
        var pivot := Vector3.UP * .52
        var center := _release * pivot + facing * Vector3(hand_side * .95 * flight,
            1.48 * flight - 2.52 * flight * flight, -.49 * flight)
        var axes := (_release.basis * swing).scaled_local(Vector3.ONE * (1. - .97 * smoothstep(.73, 1., flight)))
        _umbrella.global_transform = Transform3D(axes, center - axes * pivot)
    _umbrella.visible = not finished()
    _canopy.visible = age < BURNED
    var burn := smoothstep(.0, BURNED, age)
    _cloth.set_shader_parameter("burn", burn)
    var tip := _umbrella.to_global(TIP)
    _strike(tip, facing * Basis.from_scale(Vector3(hand_side, 1., 1.)))
    _burn(tip, facing, burn)
    for i in _drops.size():
        var drop := _drops[i]
        var t := (age - .17 - .12 * i) / .54
        drop.visible = t > .0 and t < 1.
        if drop.visible:
            var arc := Vector3(-hand_side * (.39 + .29 * t), .19 - .098 * i + .47 * t - .37 * t * t, .14)
            var spin := facing * Basis(Vector3.BACK, hand_side * (.58 + .48 * i + .76 * t))
            drop.global_transform = Transform3D(spin.scaled_local(Vector3.ONE * sin(t * PI)), head + facing * arc)
    show()

func _burn(tip: Vector3, facing: Basis, burn: float) -> void:
    # Follow the same moving front as the holes in the fabric, even while
    # the startled paw shakes. Loose sparks and ash rise in world up.
    _burn_light.visible = age > .0 and age < BURNED
    if _burn_light.visible:
        _burn_light.global_position = tip
        _burn_light.light_energy = (1.53 + .25 * sin(31. * age)) * sin(burn * PI)
    _smoke.visible = age > .10 and age < THROW
    if _smoke.visible:
        _smoke.global_position = tip + Vector3.UP * .57 - facing.z * .22
        _smoke_paint.set_shader_parameter("age", age - .10)
        _smoke_paint.set_shader_parameter("heat", sin(burn * PI))
    for i in PANELS:
        var flame := _flames[i]
        var start := .018 * (i % 4)
        var life := (age - start) / BURNED
        flame.visible = life > .0 and life < 1.
        var angle := TAU * (i + .5) / PANELS
        if flame.visible:
            var pulse := sin(21. * age + i * 1.7)
            var scale_y := (.91 + .15 * pulse + .19 * sin(11. * age + i)) * pow(sin(PI * life), .61)
            var edge := _crown.to_global(_fabric(angle, clampf(burn + .035 * pulse, .04, 1.)))
            flame.global_position = edge + Vector3.UP * (.39 * scale_y)
            flame.scale = Vector3(.77 + .13 * pulse, scale_y, 1.)
    for i in _sparks.size():
        var spark := _sparks[i]
        var t := (age - .058 * (i % 9)) / (.55 + .091 * (i % 4))
        spark.visible = t > .0 and t < 1.
        if spark.visible:
            var ray := Vector3(sin(2.4 * i), .0, cos(2.4 * i))
            var arc := ray * (.08 + .87 * t) + Vector3.UP * (2.37 * t - 2.72 * t * t)
            spark.global_transform = Transform3D((facing * Basis(Vector3.BACK, i + t * 6.)).scaled_local(
                Vector3.ONE * sin(PI * t)), tip + facing * arc)

func _strike(tip: Vector3, facing: Basis) -> void:
    _bolt.visible = age >= -LEADER_TIME and age < BOLT_FADE
    _ripple.visible = age >= .0 and age < .40
    _flash.visible = _ripple.visible
    if _bolt.visible:
        _bolt.global_transform = Transform3D(facing, tip)
        var descent := clampf(1. + age / LEADER_TIME, .0, 1.)
        _bolt_paint.set_shader_parameter("tip_height", lerpf(SKY_HEIGHT, -.08, pow(descent, .48)))
        _bolt_paint.set_shader_parameter("grounded", smoothstep(-.016, .016, age))
        _bolt_paint.set_shader_parameter("intensity", 1. - smoothstep(.085, BOLT_FADE, age))
    if _ripple.visible:
        var burst := 1. - smoothstep(.019, .24, age)
        _ripple.global_transform = Transform3D(facing, tip)
        _ripple_paint.set_shader_parameter("progress", age / .40)
        _ripple_paint.set_shader_parameter("flash", .82 * burst)
        _flash.global_position = tip + facing.z * .64
        _flash.light_energy = 3.4 * burst
