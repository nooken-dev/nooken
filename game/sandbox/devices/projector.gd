extends "res://sandbox/devices/youtube_prop.gd"
## A movable screen and compact projector for the hosted browser.
## All positions are in the device's local space, before placement and scaling.

const PROJECTION_SIZE := Vector2(4.4, 2.475)
const PROJECTION_CENTER := Vector3(0, 2.82, -1.53)
const PROJECTION_PITCH := -.19
const EMITTER_CENTER := Vector3(1.96, .39, .93)
const GRIPS := [
    AABB(Vector3(-2.45, 0, -1.53), Vector3(4.90, .30, 3.06)),
    AABB(EMITTER_CENTER - Vector3(.35, .21, .33), Vector3(.70, .55, .66)),
    AABB(Vector3(-2.46, 1.35, -2.12), Vector3(4.92, 2.94, .99)),
    AABB(Vector3(-2.21, .16, -1.49), Vector3(.36, 1.42, .45)),
    AABB(Vector3(1.85, .16, -1.49), Vector3(.36, 1.42, .45)),
]

const DECK := Transform3D(FLOOR.basis, Vector3.ZERO)
const OPTIC := EMITTER_CENTER + Vector3(-.06, .21, -.04)
# Alpha stores polish. Zero marks a lit insert in the metalwork.
const PLASTER := Color(.799, .758, .722, .14)
const PEARL := Color(.866, .817, .759, .34)
const TITANIUM := Color(.59, .56, .56, .77)
const GRAPHITE := Color(.204, .198, .226, .68)
const GASKET := Color(.096, .088, .112, .16)
const AMBER := Color(1., .474, .100, 0.)
const ICE := Color(.31, .944, 1., 0.)

var _screen_material: ShaderMaterial


func _ready() -> void:
    var finish := ShaderMaterial.new()
    finish.shader = preload("res://sandbox/devices/projector_finish.gdshader")
    screen = Marker3D.new()
    screen.name = "Screen"
    screen.transform = Transform3D(Basis(Vector3.RIGHT, PROJECTION_PITCH), PROJECTION_CENTER)
    add_child(screen)

    _deck()
    _frame()
    _emitter()
    var body := _mount("Emitter", finish)
    body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    _aperture()

    _border(DECK, [
        Vector4(4.790, 2.950, .253, .159), Vector4(4.790, 2.950, .253, .167),
        Vector4(4.750, 2.910, .233, .167), Vector4(4.750, 2.910, .233, .159),
    ], AMBER)
    _selection = _mount("Selection", finish)
    set_selected(_selected)


func set_selected(value: bool) -> void:
    super.set_selected(value)
    if _screen_material:
        _screen_material.set_shader_parameter("selected", value)


func _deck() -> void:
    # A shadow gap separates the porcelain cap from the floor.
    _slab(_at(DECK, Vector3(0, 0, .036)), Vector3(4.81, 2.97, .072), .258, .024, GASKET)
    _slab(_at(DECK, Vector3(0, 0, .072)), Vector3(4.90, 3.06, .077), .305, .023, TITANIUM)
    _slab(_at(DECK, Vector3(0, 0, .105)), Vector3(4.89, 3.05, .033), .300, .009, AMBER)
    _slab(_at(DECK, Vector3(0, 0, .142)), Vector3(4.90, 3.06, .044), .305, .016, PLASTER)

    for side: float in [-1., 1.]:
        var foot := _at(DECK, Vector3(side * 2.03, 1.194, .205))
        _slab(foot, Vector3(.51, .566, .094), .082, .025, GRAPHITE)
        _slab(_at(foot, Vector3(0, 0, .055)), Vector3(.446, .511, .069), .068, .019, TITANIUM)
        var pillar := Transform3D(Basis.IDENTITY, Vector3(side * 2.03, .854, -1.286))
        _slab(pillar, Vector3(.341, 1.303, .319), .068, .044, GRAPHITE)
        _slab(_at(pillar, Vector3(0, -.026, .114)), Vector3(.303, 1.23, .171), .043, .027, PEARL)
        _slab(_at(pillar, Vector3(0, -.026, .200)), Vector3(.106, 1.234, .026), .033, .011, BRONZE)
        _slab(_at(pillar, Vector3(0, -.026, .214)), Vector3(.055, 1.135, .021), .024, .009, AMBER)
        for y in [-.555, .512]:
            _slab(_at(pillar, Vector3(0, y, 0)), Vector3(.363, .139, .375), .025, .024, TITANIUM)
        _screw(_at(foot, Vector3(0, -.184, .091)), .033)


func _frame() -> void:
    var face := screen.transform
    # The outer fairing encloses a charcoal bezel. Leave the entire browser
    # quad at z = 0 unobstructed, including the corners and any letterboxing.
    _slab(_at(face, Vector3(0, 0, -.159)), Vector3(4.71, 2.754, .237), .134, .052, PLASTER)
    _slab(_at(face, Vector3(0, 0, -.066)), Vector3(4.727, 2.775, .106), .118, .024, GASKET)
    _border(face, [
        Vector4(4.706, 2.756, .118, -.073), Vector4(4.742, 2.792, .136, -.022),
        Vector4(4.725, 2.775, .126, .030), Vector4(4.678, 2.728, .106, .055),
        Vector4(4.537, 2.587, .052, .055), Vector4(4.46, 2.510, .023, .030),
        Vector4(4.424, 2.499, .011, .005), Vector4(4.424, 2.499, .011, -.022),
    ], GRAPHITE)
    var rear := _pose(face, Vector3(0, 0, -.272), Basis(Vector3.UP, PI))
    _slab(rear, Vector3(4.32, 2.39, .070), .114, .028, TITANIUM)
    _slab(_at(rear, Vector3(0, 0, .030)), Vector3(4.27, 2.34, .051), .095, .023, PLASTER)
    for side: float in [-1., 1.]:
        var rail := _at(face, Vector3(side * 2.325, 0, -.107))
        _slab(rail, Vector3(.178, 2.56, .358), .077, .037, PEARL)
        _slab(_at(rail, Vector3(0, 0, .172)), Vector3(.092, 2.35, .033), .036, .014, BRONZE)
        _slab(_at(rail, Vector3(0, 0, .190)), Vector3(.048, 2.268, .026), .022, .011, AMBER)
        for up: float in [-1., 1.]:
            var guard := _pose(face, Vector3(side * 2.294, up * 1.299, -.079),
                Basis(Vector3.BACK, -side * up * PI * .25))
            _slab(guard, Vector3(.315, .186, .422), .058, .024, GRAPHITE)
            _slab(_at(guard, Vector3(0, 0, .210)), Vector3(.222, .096, .022), .041, .010, BRONZE)
            _slab(_at(guard, Vector3(0, 0, .224)), Vector3(.166, .053, .019), .025, .008, AMBER)
            _screw(_at(rear, Vector3(side * 1.997, up * 1.023, .055)), .035)
        var vent := _at(rear, Vector3(side * 1.22, -.84, .053))
        _slab(vent, Vector3(1.07, .348, .037), .064, .016, GRAPHITE)
        for index in 9:
            _slab(_at(vent, Vector3((index - 4) * .106, 0, .018)),
                Vector3(.054, .238, .024), .024, .010, GASKET)


func _emitter() -> void:
    var base := Transform3D(DECK.basis, EMITTER_CENTER)
    _slab(_at(base, Vector3(0, 0, -.195)), Vector3(.728, .671, .063), .132, .022, GASKET)
    _slab(_at(base, Vector3(0, 0, -.153)), Vector3(.74, .687, .072), .143, .021, TITANIUM)
    _slab(_at(base, Vector3(0, 0, -.104)), Vector3(.665, .617, .056), .118, .016, AMBER)
    _slab(_at(base, Vector3(0, 0, .035)), Vector3(.685, .640, .273), .124, .047, PEARL)
    _slab(_at(base, Vector3(0, 0, .171)), Vector3(.575, .526, .049), .087, .018, GRAPHITE)
    var front := Transform3D(Basis.IDENTITY, EMITTER_CENTER + Vector3(0, .026, .317))
    _slab(front, Vector3(.435, .171, .055), .059, .022, GRAPHITE)
    _badge(_at(front, Vector3(-.057, 0, .033)), Vector2(.190, .116))
    _slab(_at(front, Vector3(.135, 0, .027)), Vector3(.037, .037, .013), .018, .005, AMBER)
    for side: float in [-1., 1.]:
        var grille := _pose(front, Vector3(.339 * side, 0, -.32), Basis(Vector3.UP, side * PI * .5))
        for slot in 5:
            _slab(_at(grille, Vector3((slot - 2) * .059, 0, .004)),
                Vector3(.026, .132, .012), .013, .005, GRAPHITE)

    var turret := Transform3D(DECK.basis, OPTIC)
    _lathe(turret, [Vector2(.208, -.023), Vector2(.205, .003)], TITANIUM)
    _lathe(turret, [Vector2(.198, .003), Vector2(.190, .018)], ICE)
    var axis := (PROJECTION_CENTER - OPTIC).normalized()
    var barrel := Transform3D(Basis(Quaternion(Vector3.BACK, axis)), OPTIC)
    _lathe(barrel, [
        Vector2(.145, -.106), Vector2(.188, -.056), Vector2(.188, .028),
        Vector2(.173, .059), Vector2(.165, .096), Vector2(.138, .108),
    ], GRAPHITE)
    _lathe(barrel, [Vector2(.192, .005), Vector2(.192, .026)], TITANIUM)
    _lathe(barrel, [Vector2(.169, .066), Vector2(.171, .086), Vector2(.167, .094)], BRASS)
    _lathe(barrel, [Vector2(.136, .105), Vector2(.134, .113)], ICE)
    var glass := SphereMesh.new()
    glass.radius = .122
    glass.height = .244
    var material := ShaderMaterial.new()
    material.shader = preload("res://sandbox/devices/projector_glass.gdshader")
    var optic := _part(self, "Lens", glass, material)
    optic.transform = _at(barrel, Vector3(0, 0, .101))
    optic.scale = Vector3(1., 1., .44)


func _lathe(frame: Transform3D, profile: PackedVector2Array, paint: Color) -> void:
    var rings: Array[PackedVector3Array] = []
    for section in profile:
        var ring := PackedVector3Array()
        for j in 32:
            var direction := Vector2.from_angle(j * TAU / 32.) * section.x
            ring.append(Vector3(direction.x, direction.y, section.y))
        rings.append(ring)
    _loft(frame, rings, paint, 1., false, true)


func _aperture() -> void:
    _screen_material = ShaderMaterial.new()
    _screen_material.shader = preload("res://sandbox/devices/projector_screen.gdshader")
    var quad := QuadMesh.new()
    quad.size = PROJECTION_SIZE + Vector2.ONE * .028
    var backing := _part(screen, "Projection", quad, _screen_material)
    backing.position.z = -.010


func _part(parent: Node3D, label: String, model: Mesh, material: Material) -> MeshInstance3D:
    var part := MeshInstance3D.new()
    part.name = label
    part.mesh = model
    part.material_override = material
    part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(part)
    return part
