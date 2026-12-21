extends RefCounted
## The shell is architecture. Partitions, doors and all movable fittings are
## regular saved objects, so signs travel with their doors in Builder.

const Solids := preload("res://plugins/external/office/solids.gd")
const Kit := preload("res://plugins/external/office/kit.gd")
const FLOOR_SHADER := preload("res://plugins/external/office/floor.gdshader")
const SKYLINE := preload("res://plugins/external/office/skyline.gdshader")
const LETTERS := preload("res://assets/art/fonts/LilitaOne-Regular.ttf")

# Alternating solid runs and openings. Match the native room_wall limits so
# objects mounted in Builder always have solid backing on the next load.
const NORTH := [-16, -14, -8, -6, 6, 8, 14, 16]
const SIDES := [-12, -10, -6, -4, 2, 12]
const LOBBY := [-16, -1, 1, 16]
static var _meshes := {}


class RoomLight extends Node:
    var stage
    var glass := ShaderMaterial.new()
    var last_mode := ""
    var last_night := -1.
    var source: OmniLight3D
    var fixtures: Array[OmniLight3D] = []

    func add_fixtures(deck: Node3D) -> void:
        # The two host lamps cover the middle aisle. Continue that lighting
        # into the perimeter rooms and honour live room lamp settings.
        source = stage.light.lamps.get_child(0)
        for x in [-10.8, 0., 10.8]:
            for z in [-6.8, 6.8]:
                var lamp := OmniLight3D.new()
                lamp.position = Vector3(x, 3.6, z)
                lamp.omni_range = 9.
                lamp.omni_attenuation = 1.
                lamp.light_specular = .36
                fixtures.append(lamp)
                deck.add_child(lamp)

    func _process(_dt: float) -> void:
        if source.light_energy != fixtures[0].light_energy or source.light_color != fixtures[0].light_color:
            for lamp in fixtures:
                lamp.light_color = source.light_color
                lamp.light_energy = source.light_energy
        if last_night != stage.night:
            last_night = stage.night
            glass.set_shader_parameter("evening", last_night)
        if last_mode != stage.weather.mode:
            last_mode = stage.weather.mode
            glass.set_shader_parameter("weather", 2 if last_mode == "Snow" else int(last_mode == "Rain"))


static func build(stage) -> void:
    var shell: Node3D = stage.room_shell
    var upstairs: bool = stage.db.area == "@office_annex"
    var style := 2 if upstairs else 0
    var deck := _deck(style, upstairs)
    shell.add_child(deck)
    var view := RoomLight.new()
    view.stage = stage
    view.glass.shader = SKYLINE
    view.glass.set_shader_parameter("upstairs", upstairs)
    deck.add_child(view)
    view.add_fixtures(deck)
    view._process(0.)
    _facade(shell, Vector2.DOWN, NORTH, style, view.glass)
    _facade(shell, Vector2.RIGHT, SIDES, style, view.glass)
    _facade(shell, Vector2.LEFT, SIDES, style, view.glass)
    _facade(shell, Vector2.UP, LOBBY, style, view.glass)


static func _deck(style: int, upstairs: bool) -> MeshInstance3D:
    if not _meshes.has("deck"):
        var s := Solids.new()
        s.box(0., -.24, 0., 32.35, .43, 24.35, s.INK, .06)
        s.box(0., -.20, 0., 32.37, .055, 24.37, s.GOLD)
        s.box(0., -.074, 0., 32.36, .14, 24.36, s.SHADE)
        _meshes.deck = s.finish()
    var deck := _model("deck", style)
    deck.name = "OfficeSlab"
    var mat := ShaderMaterial.new()
    mat.shader = FLOOR_SHADER
    mat.set_shader_parameter("upstairs", upstairs)
    var flooring := MeshInstance3D.new()
    var plane := PlaneMesh.new()
    # Keep the finish below the host's removable floor tiles at 8 mm.
    plane.size = Vector2(32.19, 24.19)
    flooring.mesh = plane
    flooring.name = "FloorFinish"
    flooring.material_override = mat
    flooring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    deck.add_child(flooring)
    return deck


static func _facade(shell: Node3D, inward: Vector2, breaks: Array, style: int, glass: ShaderMaterial) -> void:
    var side := inward.x != 0.
    for index in range(breaks.size() - 1):
        var width: float = breaks[index + 1] - breaks[index]
        var center: float = breaks[index] + width * .5
        var role := "wall"
        if index % 2 == 1:
            role = "arch" if inward == Vector2.UP else "window"
        # Stage cuts the near facade by inward normal. Builder reads the
        # root's X scale as the half-width of a mountable wall panel.
        var section := Node3D.new()
        section.set_meta("normal", inward)
        section.set_meta("section", role)
        section.position = Vector3(-inward.x * 16.08, 0., center) if side else Vector3(center, 0., -inward.y * 12.08)
        section.rotation.y = atan2(inward.x, inward.y)
        section.scale.x = width * .5
        shell.add_child(section)
        var key := role + str(int(width))
        if not _meshes.has(key):
            _meshes[key] = _panel(role, width)
        var part := _model(key, style)
        part.name = "Panel"
        part.scale.x = 2. / width
        section.add_child(part)
        if role == "window":
            var pane := MeshInstance3D.new()
            var quad := QuadMesh.new()
            quad.size = Vector2(width - .1, 2.28)
            pane.name = "Skyline"
            pane.mesh = quad
            pane.material_override = glass
            pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            pane.position.y = 1.51
            part.add_child(pane)
        elif role == "arch":
            _letters(part, "EXIT", Vector3(0., 2.54, .138), 1.07, .3)


static func _panel(role: String, width: float) -> ArrayMesh:
    var s := Solids.new()
    # Shared perimeter cornice with recessed linear lighting.
    s.box(0., 2.83, 0., width, .34, .17, s.SHADE)
    s.box(0., 2.99, 0., width, .09, .211, s.HONEY)
    s.box(0., 2.72, .037, width, .056, .161, s.GOLD)
    for x in range(1, int(width), 2):
        s.box(x - width * .5, 2.84, .082, 1.64, .073, .054, s.GLOW)
    if role == "window":
        s.box(0., .18, 0., width, .38, .176, s.SHADE)
        s.box(0., .056, .021, width, .114, .157, s.INK)
        s.box(0., .362, 0., width, .089, .245, s.HONEY)
        s.box(0., .411, 0., width, .035, .18, s.STEEL)
        s.box(0., 2.61, 0., width, .121, .18, s.INK)
        s.box(0., 2.26, .048, width, .047, .059, s.INK)
        s.box(0., 2.245, .081, width, .018, .019, s.STEEL)
        for i in range(0, int(width) + 1, 2):
            var x := i - width * .5
            s.box(x, 1.49, 0., .098, 2.18, .171, s.INK)
            s.box(x, 1.49, .085, .046, 2.17, .027, s.STEEL)
            s.box(x, .497, .051, .133, .142, .12, s.GOLD)
    elif role == "wall":
        s.box(0., 1.34, 0., width, 2.67, .141, s.SHELL, .006)
        s.box(0., .333, .058, width, .65, .045, s.BARK)
        # Oak battens below a brass picture rail.
        for i in range(int(width * 5.)):
            s.box((i + .5) * .2 - width * .5, .352, .078, .186, .50, .038, s.HONEY, .008)
        s.box(0., .639, .072, width, .097, .091, s.OAK)
        s.box(0., .679, .118, width, .022, .016, s.GOLD)
        s.box(0., .066, .061, width, .132, .105, s.SHADE)
    else:
        _exit(s)
    return s.finish()


static func _exit(s: Solids) -> void:
    s.box(0., 1.34, 0., 2., 2.67, .139, s.INK)
    s.box(0., 2.54, .08, 1.46, .348, .103, s.SHADE)
    s.box(0., 2.372, .09, 1.41, .029, .09, s.AQUA)
    for side: int in [-1, 1]:
        var x := .431 * side
        s.box(side * .935, 1.18, .035, .117, 2.36, .141, s.HONEY)
        s.box(x, 1.163, .07, .849, 2.31, .044, s.MAIN)
        s.box(x, 1.745, .095, .70, .933, .025, s.INK)
        s.box(x, 1.745, .110, .638, .87, .016, s.BLUE)
        for y in [1.49, 1.56]:
            s.box(x, y, .12, .63, .028, .008, s.CHINA)
        s.box(x, 1.083, .11, .694, .13, .059, s.INK)
        s.box(x, 1.083, .15, .66, .072, .055, s.STEEL)
        s.box(x, .152, .094, .816, .242, .024, s.STEEL)


static func _model(key: String, style: int) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.mesh = _meshes[key]
    node.material_override = Kit.material(style)
    return node


static func _letters(parent: Node3D, caption: String, at: Vector3, width: float, height: float) -> void:
    var word := Label3D.new()
    word.font = LETTERS
    word.font_size = 96
    word.outline_size = 0
    word.text = caption
    var span := LETTERS.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, word.font_size)
    word.pixel_size = minf(width / maxf(1., span.x), height / word.font_size)
    word.double_sided = false
    word.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    word.position = at
    parent.add_child(word)


static func decorate(obj: Node3D, o: Dictionary) -> void:
    if o.kind != "door" and o.kind != "office_elevator": return
    if o.kind == "door" and not o.name: return
    if not _meshes.has("sign"):
        var s := Solids.new()
        s.box(0., 0., 0., 1.54, .34, .052, s.GOLD)
        s.box(0., 0., .024, 1.49, .304, .027, s.SHADE)
        for side: int in [-1, 1]:
            s.disc(.68 * side, 0., .038, .019, .006, s.GOLD)
        _meshes.sign = s.finish()
    var plaque := _model("sign", int(o.style))
    if o.kind == "office_elevator":
        # The default walking camera looks over the back of the lift bank.
        # Identify the cabs even before the player turns to face their doors.
        plaque.name = "LiftSign"
        plaque.rotation.y = PI
        plaque.scale = Vector3(.65, .85, 1.)
        plaque.position = Vector3(.92 * signf(o.x), 2.825, -.838)
        _letters(plaque, "LIFT  " + ("01" if o.area == "@office" else "02"),
            Vector3(0., 0., .046), 1.24, .243)
        obj.add_child(plaque)
        return
    plaque.name = "RoomSign"
    plaque.position = Vector3(0., 2.384, .102)
    _letters(plaque, str(o.name).strip_edges().replace("\n", " "), Vector3(0., 0., .046), 1.24, .243)
    obj.add_child(plaque)
