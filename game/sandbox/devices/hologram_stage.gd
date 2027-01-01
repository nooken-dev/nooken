extends "res://sandbox/devices/youtube_prop.gd"
## Freestanding circular emitter. Reuse the station's mesh batch and selection
## API, but build only the drum, its optical field and the band mount here.

const RADIUS := 2.
const DECK_HEIGHT := .88
const GRIPS := [
    # Overlapping chords follow the round base without grabbing its halo.
    AABB(Vector3(-2., 0, -.69), Vector3(4., DECK_HEIGHT, 1.38)),
    AABB(Vector3(-1.72, 0, -1.23), Vector3(3.44, DECK_HEIGHT, 2.46)),
    AABB(Vector3(-1.23, 0, -1.72), Vector3(2.46, DECK_HEIGHT, 3.44)),
    AABB(Vector3(-.69, 0, -2.), Vector3(1.38, DECK_HEIGHT, 4.)),
    AABB(Vector3(-1.56, DECK_HEIGHT, -.76), Vector3(3.12, 1.44, 1.68)),
]

# The alpha channel carries polish, with 0 for light pipes and 1 for glass.
const RUBBER := Color(.095, .083, .104, .16)
const IRON := Color(.178, .166, .183, .53)
const GUNMETAL := Color(.273, .252, .274, .67)
const NICKEL := Color(.443, .392, .371, .85)
const COPPER := Color(.661, .405, .255, .84)
const AMBER := Color(1., .549, .168, 0.)
const CYAN := Color(.37, 1., .961, 0.)
const GLASS := Color(.124, .256, .262, 1.)
const FLAT := Transform3D(FLOOR.basis, Vector3.ZERO)
const GLASS_RADIUS := 1.65
const FIELD_HEIGHT := 1.82

var band_mount := Marker3D.new()
var _housing_mesh: MeshInstance3D
var _volume: MeshInstance3D
var _housing_material := ShaderMaterial.new()
var _halo := ShaderMaterial.new()
var _field := ShaderMaterial.new()
var _projection := 1.


func _ready() -> void:
    band_mount.name = "BandMount"
    band_mount.position = Vector3.UP * DECK_HEIGHT
    add_child(band_mount)

    _housing_material.shader = preload("res://sandbox/devices/hologram_metal.gdshader")
    _housing()
    _vents()
    _badge_panel()
    _optical_bench()
    _housing_mesh = _mount("Drum", _housing_material)
    _housing_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

    # Both the contact light and the cone follow the same model transform.
    _halo.shader = preload("res://sandbox/devices/hologram_halo.gdshader")
    var halo := CylinderMesh.new()
    halo.radial_segments = 128
    halo.top_radius = 2.76
    halo.bottom_radius = halo.top_radius
    halo.height = .002
    halo.cap_bottom = false
    _light_mesh("Halo", halo, _halo, .009)

    _field.shader = preload("res://sandbox/devices/hologram_beam.gdshader")
    var field := CylinderMesh.new()
    field.radial_segments = 96
    field.bottom_radius = GLASS_RADIUS
    field.top_radius = 2.12
    field.height = FIELD_HEIGHT
    _field.set_shader_parameter(&"bounds", Vector3(field.bottom_radius, field.top_radius, field.height))
    _volume = _light_mesh("LightVolume", field, _field, DECK_HEIGHT + FIELD_HEIGHT * .5)
    _sync_power()
    set_selected(_selected)


func set_selected(value: bool) -> void:
    super.set_selected(value)
    _halo.set_shader_parameter(&"selected", value)


func set_projection(progress: float) -> void:
    var next := clampf(progress, 0., 1.)
    if is_equal_approx(_projection, next): return
    _projection = next
    if is_node_ready(): _sync_power()


func _sync_power() -> void:
    # The lift finishes before the scan reaches the performers' feet. Keep the
    # mount fixed so pausing or reversing an entrance can't displace the band.
    var rise := DECK_HEIGHT * smoothstep(0., .46, _projection)
    _housing_mesh.position.y = rise - DECK_HEIGHT
    _volume.position.y = rise + FIELD_HEIGHT * .5
    for material: ShaderMaterial in [_housing_material, _halo, _field]:
        material.set_shader_parameter(&"projection", _projection)


func _light_mesh(label: String, mesh: Mesh, material: Material, height: float) -> MeshInstance3D:
    var light := MeshInstance3D.new()
    light.name = label
    light.mesh = mesh
    light.material_override = material
    light.position.y = height
    light.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(light)
    return light


func _housing() -> void:
    # Rolled lower lip, recessed barrel and beveled upper shoulder.
    _spin([Vector2(1.883, .005), Vector2(1.955, .018), Vector2(1.98, .061),
        Vector2(1.98, .096), Vector2(1.946, .122)], RUBBER)
    _spin([Vector2(1.939, .067), Vector2(1.99, .082), Vector2(1.99, .101),
        Vector2(1.941, .111)], COPPER)
    _spin([Vector2(1.916, .089), Vector2(1.963, .111), Vector2(1.966, .147),
        Vector2(1.966, .566), Vector2(1.929, .618)], IRON)
    _spin([Vector2(1.946, .567), Vector2(1.996, .592), Vector2(RADIUS, .618),
        Vector2(1.975, .648), Vector2(1.936, .668), Vector2(1.801, .676)], GUNMETAL)
    _spin([Vector2(1.758, .672), Vector2(1.792, .688), Vector2(1.793, .699),
        Vector2(1.762, .712)], NICKEL)


func _vents() -> void:
    for quadrant in 4:
        var yaw := quadrant * PI * .5
        for side: float in [-1., 1.]:
            var channel := _radial(yaw + side * .367, .325, 1.955)
            _slab(channel, Vector3(.346, .394, .065), .037, .019, RUBBER)
            _slab(_at(channel, Vector3(0, .005, .026)),
                Vector3(.317, .358, .052), .034, .016, GUNMETAL)
            for slit in 4:
                var at := _at(channel, Vector3((slit - 1.5) * .061, -.007, .052))
                _slab(at, Vector3(.032, .234, .019), .016, .008, RUBBER)
        # Two banks of narrow exhaust slots above the amber port.
        var port := yaw + PI * .25
        var seat := _radial(port, .233, 1.944)
        _slab(seat, Vector3(.902, .217, .071), .051, .018, RUBBER)
        _slab(_at(seat, Vector3(0, 0, .036)), Vector3(.777, .134, .025), .029, .010, COPPER)
        _slab(_at(seat, Vector3(0, 0, .048)), Vector3(.666, .062, .018), .021, .008, AMBER)
        for slit in 10:
            _slab(_radial(port + (slit - 4.5) * .033, .468, 1.966),
                Vector3(.029, .089, .014), .014, .006, RUBBER)
        if quadrant != 0:
            var panel := _radial(yaw, .354, 1.935)
            _slab(panel, Vector3(.979, .47, .088), .058, .025, GUNMETAL)
            for row in 3:
                _slab(_at(panel, Vector3(0, (row - 1) * .079, .045)),
                    Vector3(.608, .034, .019), .016, .008, RUBBER)


func _badge_panel() -> void:
    var face := _radial(0., .355, 1.94)
    _slab(face, Vector3(1.022, .57, .098), .078, .035, RUBBER)
    _slab(_at(face, Vector3(0, 0, .036)), Vector3(.96, .551, .072), .064, .026, GUNMETAL)
    _slab(_at(face, Vector3(0, 0, .068)), Vector3(.886, .481, .044), .051, .017, IRON)
    var dial := _at(face, Vector3(0, 0, .092))
    _slab(dial, Vector3(.451, .451, .025), .225, .009, COPPER)
    _slab(_at(dial, Vector3(0, 0, .015)), Vector3(.413, .413, .023), .206, .008, RUBBER)
    _border(dial, [
        Vector4(.418, .418, .209, .022), Vector4(.418, .418, .209, .029),
        Vector4(.389, .389, .194, .029), Vector4(.389, .389, .194, .022),
    ], AMBER)
    # Two cast, joined notes. The stems and crossbar meet at the same slope.
    for i in 2:
        var stem := _at(dial, Vector3(-.044 + .131 * i, -.085 + .039 * i, .031))
        _slab(_pose(stem, Vector3(-.033, 0, 0), Basis(Vector3.BACK, .40)),
            Vector3(.101, .073, .016), .036, .006, AMBER)
        _slab(_at(stem, Vector3(0, .078, 0)), Vector3(.025, .16, .017), .012, .005, AMBER)
    _slab(_pose(dial, Vector3(.022, .089, .033), Basis(Vector3.BACK, .289)),
        Vector3(.162, .038, .017), .012, .005, AMBER)


func _optical_bench() -> void:
    _spin([Vector2(1.707, .691), Vector2(1.738, .711), Vector2(1.738, .789),
        Vector2(1.694, .826)], RUBBER)
    for i in 10:
        _arc((i + .5) * TAU / 10., .32, 1.742, .747, .042, CYAN)
    _spin([Vector2(1.644, .792), Vector2(1.707, .804), Vector2(1.728, .825),
        Vector2(1.707, .844), Vector2(1.642, .85)], NICKEL)
    _spin([Vector2(1.62, .832), Vector2(1.676, .851), Vector2(1.675, .863),
        Vector2(GLASS_RADIUS, DECK_HEIGHT - .004)], GLASS)


func _radial(yaw: float, height: float, radius: float) -> Transform3D:
    var turn := Basis(Vector3.UP, yaw)
    return Transform3D(turn, turn * Vector3(0, height, radius))


func _spin(profile: PackedVector2Array, paint: Color) -> void:
    var rings: Array[PackedVector3Array] = []
    for section in profile:
        var ring := PackedVector3Array()
        for i in 128:
            var p := Vector2.from_angle(i * TAU / 128.) * section.x
            ring.append(Vector3(p.x, p.y, section.y))
        rings.append(ring)
    _loft(FLAT, rings, paint, 1., false, true)


func _arc(angle: float, span: float, radius: float, height: float, width: float, paint: Color) -> void:
    var start := _positions.size()
    for i in 13:
        var frame := _radial(angle + (i / 12. - .5) * span, height, radius)
        for side in [-.5, .5]:
            _vertex(frame, Vector3(0, width * side, 0), Vector3.BACK, paint, Vector2(1., 0.))
        if i == 0: continue
        var a := start + (i - 1) * 2
        _triangle(a, a + 1, a + 2)
        _triangle(a + 2, a + 1, a + 3)
