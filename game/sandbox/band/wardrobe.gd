extends RefCounted
## The four performers share a set of joints. Each has a distinct silhouette,
## garment cut, footwear and expression.

enum Role { SINGER, DRUMMER, GUITAR, BASS }
const Art := preload("res://sandbox/band/mesh.gd")

const INK := Color("#211727")
const CREAM := Color("#f8dfc3")
const STEEL := Color("#a69ba9")
const GOLD := Color("#fab54a")
const RED := Color("#d54941")
const PALETTES := [
    [Color("#e9a687"), Color("#963f75"), Color("#36476a"), Color("#e65951")],
    [Color("#995440"), Color("#ed611e"), Color("#343148"), Color("#f9543d")],
    [Color("#d58b54"), Color("#a09183"), Color("#61596b"), Color("#6f4b9c")],
    [Color("#c99661"), Color("#3c304d"), Color("#3e3756"), Color("#b28161")],
]

var role: Role
var skin: Color
var shirt: Color
var trousers: Color
var accent: Color

var _art: Art


func _init(art: Art, part: Role) -> void:
    _art = art
    role = part
    skin = PALETTES[role][0]
    shirt = PALETTES[role][1]
    trousers = PALETTES[role][2]
    accent = PALETTES[role][3]


func torso(parent: Node3D, shoulder: float, height: float, depth: float) -> void:
    var waist := shoulder * .65
    _art.loft([
        Vector4(-.102, waist * .87, depth * .73, .0),
        Vector4(-.064, waist * 1.11, depth, .0),
        Vector4(.025, waist * 1.03, depth, .0),
    ], trousers)
    _art.loft([
        Vector4(-.021, waist * 1.04, depth * 1.03, .0),
        Vector4(.061, waist * 1.10, depth * 1.03, .0),
        Vector4(height * .46, waist, depth, .005),
        Vector4(height * .83, shoulder * .98, depth * 1.10, .0),
        Vector4(height * .96, shoulder, depth * .88, -.003),
        Vector4(height, waist * .67, depth * .70, -.009),
    ], shirt)
    var collar := height + .004
    _art.tube(Vector3(0, collar - .020, 0), Vector3(0, collar + .093, 0),
        waist * .47, skin)
    _art.ball(Vector3(0, collar - .017, .035), Vector3(waist * 1.19, .075, depth * 1.29), INK)
    var chest := Vector3(0, height * .70, depth * 1.11)
    match role:
        Role.SINGER:
            _art.box(chest + Vector3(-.066, -.134, -.006), Vector3(.022, .26, .018), INK, -.09)
            for i in 5:
                _art.box(chest + Vector3(-.062, -.041 - i * .044, 0),
                    Vector3(.087 - .007 * i, .013, .020), shirt.lightened(.29), .12)
            _art.ball(chest + Vector3(.071, .025, .009), Vector3(.067, .066, .024), GOLD, 0., false)
            _art.box(chest + Vector3(.073, .024, .025), Vector3(.055, .008, .008), INK, .72)
        Role.DRUMMER:
            _art.profile(PackedVector2Array([
                Vector2(-.11, .050), Vector2(.11, .050), Vector2(.078, .0),
                Vector2(.022, -.010), Vector2(-.018, -.072), Vector2(-.092, -.072),
                Vector2(-.051, -.006),
            ]), chest + Vector3(0, -.048, .014), .017, CREAM, false)
            _art.box(chest + Vector3(.069, -.052, .015), Vector3(.104, .016, .015), GOLD, .30)
        Role.GUITAR, Role.BASS:
            var trim := CREAM if role == Role.GUITAR else shirt.lightened(.18)
            for side in [-1., 1.]:
                _art.profile(PackedVector2Array([
                    Vector2(.03 * side, .105), Vector2(.152 * side, .065),
                    Vector2(.131 * side, -.009), Vector2(.052 * side, -.122),
                ]), chest + Vector3(0, .0, .010), .017, trim, false)
            _art.ball(chest + Vector3(.0, .033, .020), Vector3(.087, .116, .018),
                RED if role == Role.GUITAR else INK, 0., false)
            if role == Role.BASS:
                _art.tube(chest + Vector3(-.077, .025, .025),
                    chest + Vector3(.0, -.085, .026), .007, GOLD)
                _art.tube(chest + Vector3(.077, .025, .025),
                    chest + Vector3(.0, -.085, .026), .007, GOLD)
                _art.ball(chest + Vector3(.0, -.11, .029), Vector3(.044, .058, .017), GOLD, 0., false)
                _art.ball(chest + Vector3(.0, -.11, .040), Vector3(.022, .027, .012), INK, 0., false)
            _art.tube(Vector3(-.126, .047, depth * 1.25), Vector3(.147, height * .94, depth * .90),
                .028, INK.lightened(.13))
            _art.box(chest + Vector3(.093, -.045, .028), Vector3(.067, .044, .016), STEEL, .79)
    _art.attach(parent, "Clothes")


func head(parent: Node3D) -> Node3D:
    _art.loft([
        Vector4(.014, .072, .079, .048),
        Vector4(.047, .113, .104, .050),
        Vector4(.137, .151, .138, .028),
        Vector4(.232, .163, .142, .010),
        Vector4(.335, .148, .145, -.009),
        Vector4(.406, .095, .107, -.015),
    ], skin)
    for side in [-1., 1.]:
        _art.ball(Vector3(side * .154, .203, .012), Vector3(.083, .128, .084), skin, side * -.22)
        _art.ball(Vector3(side * .174, .205, .049), Vector3(.028, .061, .023),
            skin.darkened(.24), side * -.22, false)
        var angle: float = side * (-.31 if role == Role.GUITAR else .24)
        var eye := Vector3(side * .068, .239, .125)
        _art.ball(eye, Vector3(.105, .053, .042), INK, angle, false)
        _art.ball(eye + Vector3(0, -.003, .016), Vector3(.078, .033, .017), CREAM, angle, false)
        var iris := eye + Vector3(.012 if role == Role.BASS else -.009, -.003, .024)
        var iris_pigment := Color("#b63f53") if role == Role.BASS else Color("#4d3141")
        _art.ball(iris, Vector3(.032, .033, .016), iris_pigment, 0., false)
        _art.ball(iris + Vector3(-.006, .008, .008), Vector3(.012, .012, .007), CREAM, 0., false)
        _art.box(eye + Vector3(.006 * side, .042, .005),
            Vector3(.103, .024, .024), INK, angle - side * .12)
        _art.ball(Vector3(side * .099, .151, .135), Vector3(.072, .036, .019),
            skin.lerp(RED, .37), -side * .39, false)
    _art.blade(Vector3(-.036, .161, .151), Vector3(.043, .157, .152),
        Vector3(.007, .216, .154), Vector3(-.012, .166, .206), skin.lightened(.09), false)
    _art.ball(Vector3(-.004, .154, .179), Vector3(.053, .020, .036), skin.darkened(.21), -.12, false)
    match role:
        Role.SINGER:
            _singer_hair()
            _art.tube(Vector3(.177, .18, .061), Vector3(.177, .129, .059), .015, GOLD)
            _art.ball(Vector3(-.074, .155, .158), Vector3(.018, .018, .012), INK, 0., false)
        Role.DRUMMER:
            _drummer_hair()
        Role.GUITAR:
            _guitar_cap()
        Role.BASS:
            _bass_hair()
    _art.attach(parent, "FaceAndHair")
    var mouth := Node3D.new()
    mouth.name = "Mouth"
    mouth.position = Vector3(.002, .102, .162)
    parent.add_child(mouth)
    _art.ball(Vector3.ZERO, Vector3(.168, .148, .031), INK, .17, false)
    _art.ball(Vector3(.011, -.027, .014), Vector3(.096, .049, .022), Color("#c34765"), .13, false)
    _art.box(Vector3(.003, .033, .019), Vector3(.112, .020, .015), CREAM, .18)
    _art.box(Vector3(-.002, -.043, .014), Vector3(.066, .013, .011), CREAM, .12)
    _art.attach(mouth, "MouthShapes")
    return mouth


func upper_arm(parent: Node3D, length: float, width: float) -> void:
    var cuff := length * .40
    var sleeve := shirt
    if role == Role.BASS or role == Role.GUITAR:
        cuff = length * .95
    if role == Role.DRUMMER:
        sleeve = CREAM
    _art.loft([
        Vector4(-length * 1.05, width * .68, width * .69, 0.),
        Vector4(-length * .61, width * .87, width * .77, .003),
        Vector4(-.018, width * .91, width * .93, 0.),
    ], skin if cuff < length * .9 else shirt)
    _art.loft([
        Vector4(-cuff, width * .97, width * .96, 0.),
        Vector4(-cuff + .028, width * 1.19, width * 1.09, .004),
        Vector4(.003, width * 1.23, width * 1.16, .0),
        Vector4(.045, width * .81, width * .88, .0),
    ], sleeve)
    if role == Role.DRUMMER or role == Role.SINGER:
        _art.tube(Vector3(0, -cuff + .007, .0), Vector3(0, -cuff + .036, .0),
            width * 1.10, accent)
    _art.attach(parent, "Sleeve")


func forearm(parent: Node3D, length: float, width: float) -> void:
    var covered := role == Role.GUITAR or role == Role.BASS
    _art.loft([
        Vector4(-length, width * .59, width * .56, .0),
        Vector4(-length * .67, width * .75, width * .63, .0),
        Vector4(-length * .20, width * .95, width * .81, .0),
        Vector4(.016, width * .85, width * .75, .0),
    ], shirt if covered else skin)
    _art.tube(Vector3(0, -length + .047, 0), Vector3(0, -length + .108, 0),
        width * .79, CREAM if role == Role.GUITAR else accent)
    if role == Role.DRUMMER:
        _art.tube(Vector3(0, -length + .094, 0), Vector3(0, -length + .109, 0),
            width * .83, GOLD)
    _art.attach(parent, "Cuff")


func hand(parent: Node3D, width: float, side: float) -> void:
    _art.ball(Vector3(0, .008, .0), Vector3(width * 1.88, width * 1.80, width * 1.44), skin)
    _art.ball(Vector3(-side * width * .58, .033, .030),
        Vector3(width * .76, width * 1.10, width * .68), skin.lightened(.06), -side * .4)
    for i in 2:
        _art.box(Vector3(width * (.06 + .31 * i) * side, .017, width * .688),
            Vector3(.008, .045, .007), skin.darkened(.30), -.08 * side)
    if role == Role.DRUMMER:
        _art.tube(Vector3(0, -.085, .003), Vector3(0, .286, .003), .013, Color("#e5a54f"))
        _art.ball(Vector3(0, .288, .003), Vector3(.043, .058, .043), Color("#f5cf8b"))
    _art.attach(parent, "Hand")


func thigh(parent: Node3D, length: float, width: float) -> void:
    _art.loft([
        Vector4(-length * 1.06, width * .69, width * .78, 0.),
        Vector4(-length * .62, width * .85, width * .87, .0),
        Vector4(-length * .16, width, width * 1.07, .0),
        Vector4(.044, width, width, .002),
    ], trousers)
    _art.box(Vector3(width * .70, -length * .31, width * .67),
        Vector3(width * .45, length * .32, .011), trousers.lightened(.13), .07)
    _art.attach(parent, "Trousers")


func shin(parent: Node3D, length: float, width: float) -> void:
    var flare := 1.12 if role == Role.BASS else .80
    _art.loft([
        Vector4(-length - .010, width * flare, width * .94, -.005),
        Vector4(-length + .080, width * .91, width * .89, -.004),
        Vector4(-length * .55, width * .73, width * .77, .0),
        Vector4(.019, width * .78, width * .78, .001),
    ], trousers)
    _art.box(Vector3(.001, -length * .19, width * .775),
        Vector3(width * 1.07, width * .39, .014), trousers.lightened(.11), .10)
    _art.attach(parent, "Cuff")


func shoe(parent: Node3D, width: float, length: float) -> void:
    var sole := CREAM if role != Role.BASS else INK
    var leather := accent if role != Role.GUITAR else Color("#54404b")
    _art.ball(Vector3(0, -.075, length * .21), Vector3(width * 1.06, .066, length), sole, .0, false)
    _art.loft([
        Vector4(-.082, width * .470, length * .47, length * .20),
        Vector4(-.054, width * .510, length * .49, length * .20),
        Vector4(-.010, width * .485, length * .43, length * .15),
        Vector4(.035, width * .416, length * .32, length * .057),
        Vector4(.087, width * .365, length * .21, -.018),
    ], leather, true)
    _art.ball(Vector3(0, -.043, length * .583),
        Vector3(width * .844, .047, length * .252), sole, .0, false)
    for i in 3:
        _art.box(Vector3(0, .027 - i * .016, length * (.30 + i * .079)),
            Vector3(width * .61, .009, .018), sole, .12)
    _art.box(Vector3(0, .063, length * .151), Vector3(width * .57, .016, .018), leather.lightened(.23), .10)
    _art.attach(parent, "Shoe")


func _singer_hair() -> void:
    var dark := Color("#3f266e")
    var violet := Color("#6645aa")
    var light := Color("#9b66d9")
    _art.ball(Vector3(.014, .358, -.039), Vector3(.315, .246, .283), dark)
    _art.blade(Vector3(-.128, .344, .102), Vector3(.129, .397, .113), Vector3(.049, .403, -.086),
        Vector3(-.245, .456, -.030), violet)
    _art.blade(Vector3(-.021, .426, .042), Vector3(.099, .373, .013), Vector3(-.007, .395, -.107),
        Vector3(.072, .564, -.095), light)
    _art.blade(Vector3(-.058, .396, .145), Vector3(.145, .361, .115), Vector3(.064, .422, -.047),
        Vector3(.232, .187, .101), violet)
    _art.blade(Vector3(-.154, .352, .086), Vector3(.045, .400, .141), Vector3(-.063, .340, -.074),
        Vector3(-.209, .226, .146), light)
    _art.blade(Vector3(.093, .368, .042), Vector3(.143, .222, .049), Vector3(.075, .341, -.151),
        Vector3(.235, .236, -.115), dark)
    _art.blade(Vector3(-.132, .312, -.093), Vector3(-.127, .175, -.062), Vector3(.046, .291, -.107),
        Vector3(-.215, .096, -.161), violet)


func _drummer_hair() -> void:
    _art.ball(Vector3(0, .346, -.036), Vector3(.351, .235, .315), INK)
    var band := Color("#cc3435")
    _art.loft([
        Vector4(.297, .166, .141, -.002),
        Vector4(.317, .183, .158, .003),
        Vector4(.379, .174, .149, .009),
        Vector4(.399, .151, .136, .002),
    ], band)
    _art.box(Vector3(0, .367, .155), Vector3(.207, .021, .019), CREAM, -.08)
    _art.blade(Vector3(.136, .358, -.089), Vector3(.172, .304, -.019), Vector3(.092, .356, -.123),
        Vector3(.267, .246, -.091), band)


func _guitar_cap() -> void:
    var violet := Color("#5b4398")
    var lilac := Color("#8764c2")
    _art.ball(Vector3(-.010, .29, -.073), Vector3(.355, .363, .263), INK)
    for side in [-1., 1.]:
        _art.blade(Vector3(side * .081, .302, .113), Vector3(side * .149, .267, .036),
            Vector3(side * .113, .287, -.097), Vector3(side * .238, .102, -.025), INK)
        _art.blade(Vector3(side * .075, .267, -.075), Vector3(side * .127, .298, -.102),
            Vector3(side * .064, .316, .049), Vector3(side * .277, .166, -.091), INK)
        _art.ball(Vector3(side * .169, .248, .028), Vector3(.105, .142, .145), violet, 0.)
        _art.ball(Vector3(side * .214, .246, .035),
            Vector3(.027, .075, .082), lilac, 0., false)
    _art.ball(Vector3(.008, .373, .008), Vector3(.389, .284, .348), violet)
    _art.ball(Vector3(-.022, .382, .103), Vector3(.229, .224, .185), lilac)
    _art.ball(Vector3(.017, .345, .122), Vector3(.352, .043, .281), violet, -.075)
    _art.ball(Vector3(.028, .402, .199), Vector3(.081, .074, .021), CREAM, .20, false)
    _art.box(Vector3(.03, .403, .211), Vector3(.044, .010, .008), violet, .84)


func _bass_hair() -> void:
    var black := Color("#211c2b")
    var highlight := Color("#3c304c")
    _art.ball(Vector3(.000, .356, -.016), Vector3(.365, .288, .355), black)
    _art.blade(Vector3(-.165, .353, .120), Vector3(.141, .390, .107), Vector3(.068, .443, -.096),
        Vector3(-.178, .205, .163), black)
    _art.blade(Vector3(-.090, .419, .067), Vector3(.130, .362, .107), Vector3(.074, .427, -.092),
        Vector3(.126, .502, -.063), highlight)
    _art.blade(Vector3(.083, .404, -.118), Vector3(.166, .347, -.024), Vector3(.049, .320, -.181),
        Vector3(.199, .169, -.169), black)
    _art.blade(Vector3(-.071, .304, -.095), Vector3(.099, .215, -.099), Vector3(.019, .347, -.133),
        Vector3(-.007, .083, -.169), black)
    _art.box(Vector3(.15, .151, .072), Vector3(.049, .015, .032), GOLD, .74)
