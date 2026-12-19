extends RefCounted
## Original travel-poster illustration shared by the three print formats.
## The caller places the sea horizon at y = 0 in a 512-unit wide panel.

const U = preload("res://ui/paint.gd")
const SHELL := Color("fff8e8")
const POPPY := Color("ef5840")
const SUN := Color("ffbf4b")
const BLUE := Color("193c49")

static func _wash(c: Control, top: float, bottom: float, a: Color, b: Color) -> void:
    c.draw_polygon(PackedVector2Array([Vector2(0, top), Vector2(512, top),
        Vector2(512, bottom), Vector2(0, bottom)]), PackedColorArray([a, a, b, b]))

static func _shape(c: Control, color: Color, points: Array) -> void:
    var vertices := PackedVector2Array()
    for i in range(0, points.size(), 2):
        vertices.append(Vector2(points[i], points[i + 1]))
    c.draw_colored_polygon(vertices, color)
    if color.a == 1:
        vertices.append(vertices[0])
        c.draw_polyline(vertices, color, .7, true)

static func paint(c: Control, height: float, accent: Color, fade: bool, sunset: bool) -> void:
    var top := -.68 * height
    var bottom := height + top
    var sky := Color("71cfde").lerp(accent, .18)
    var sea := Color("26b9b7").lerp(accent, .22)
    var deep := BLUE.lerp(accent, .16)
    var haze := sky.lightened(.47)
    if sunset:
        sky = Color("565991").lerp(accent, .16)
        haze = Color("f58f7c")
        sea = Color("8a80ab")
        deep = Color("24365d")
    var cream := SHELL if fade else sky
    _wash(c, top, top * .52, cream, haze)
    _wash(c, top * .52, 0, haze, Color("ffedbc"))
    if sunset:
        for star in [Vector2(42, .87), Vector2(265, .91), Vector2(187, .77), Vector2(420, .82)]:
            var x: float = star.x
            var y: float = star.y * top
            _shape(c, SHELL, [x,y-10, x+2,y-2, x+7,y, x+2,y+2, x,y+10, x-2,y+2, x-7,y, x-2,y-2])
    c.draw_circle(Vector2(145, -86), 100, Color("ffda74"), true, -1, true)
    c.draw_circle(Vector2(145, -86), 88, SHELL if sunset else SUN, true, -1, true)
    for bank in [Vector3(28, -146, .7), Vector3(178, -63, .56), Vector3(347, -186, 1)]:
        var base := Vector2(bank.x, bank.y)
        for offset in [Vector3(13, 0, 12), Vector3(47, -5, 32), Vector3(81, 1, 20), Vector3(104, 2, 11)]:
            c.draw_circle(base + Vector2(offset.x, offset.y) * bank.z, offset.z * bank.z, SHELL, true, -1, true)
        c.draw_style_box(U.plate(SHELL, U.R_TRACK), Rect2(base, Vector2(146, 13) * bank.z))
    for bird in [Vector3(82, -232, 19), Vector3(166, -263, 14), Vector3(205, -218, 10)]:
        for side in [-1, 1]:
            c.draw_arc(Vector2(bird.x + side * bird.z * .84, bird.y), bird.z,
                PI * (.18 if side > 0 else .53) + PI, PI * (.56 if side > 0 else .84) + PI,
                16, BLUE, bird.z * .22, true)
    _shape(c, sea.lightened(.5), [0,-65, 25,-69, 42,-52, 70,-48, 117,-13, 150,0, 0,0])
    _shape(c, sea, [0,-43, 26,-42, 69,-14, 117,0, 0,0])
    _wash(c, 0, bottom, sea.lightened(.35), deep)
    _reflections(c, bottom, sea)
    _island(c, deep, sea)
    _boat(c, deep)

static func _reflections(c: Control, bottom: float, sea: Color) -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = 318
    for i in 70:
        var x := rng.randf_range(0, 472)
        var y := rng.randf_range(4, bottom - 5)
        var tint := Color(sea if i % 2 else SHELL, rng.randf_range(.13, .5))
        c.draw_line(Vector2(x, y), Vector2(x + rng.randf_range(7, 39), y), tint, rng.randf_range(2, 5), true)
    for i in 18:
        var x := 144.0 + rng.randf_range(-34, 34)
        var y := 5.0 + i * bottom * .046
        var span := rng.randf_range(27, 78) * (1.0 - i / 21.0)
        c.draw_line(Vector2(x - span, y), Vector2(x + span, y), Color(Color("ffefb1"), 1.0 - i / 21.0), 5, true)

static func _island(c: Control, deep: Color, sea: Color) -> void:
    _shape(c, Color(deep, .4), [177,37, 512,42, 512,119, 457,88, 429,100, 408,79, 301,65, 320,57])
    _shape(c, deep, [174,37, 208,18, 253,-40, 346,-51, 512,-44, 512,63, 424,56, 366,41])
    _shape(c, sea.darkened(.32), [204,25, 253,-40, 341,-45, 305,-3, 280,-10, 259,16])
    _shape(c, BLUE, [265,37, 323,9, 347,11, 361,-17, 405,4, 427,-5, 450,25, 512,8, 512,66, 400,49])
    for tree: Vector3 in [Vector3(275,-39,55), Vector3(451,-44,92), Vector3(421,-49,61), Vector3(486,-30,126), Vector3(247,-22,33)]:
        for j in 3:
            var x := tree.x
            var y := tree.y - tree.z * .21 * j
            var w := tree.z * (.26 - j * .035)
            _shape(c, BLUE, [x-w,y, x,y-tree.z*.59, x+w,y])
    _shape(c, Color("86b956"), [213,1, 249,-40, 308,-64, 397,-69, 512,-47, 512,-13, 398,-37, 311,-38])
    _shape(c, Color("e0d65e"), [249,-40, 308,-64, 385,-64, 286,-36, 213,1])
    _lighthouse(c)
    c.draw_line(Vector2(168,39), Vector2(318,39), SHELL, 4, true)
    c.draw_line(Vector2(375,58), Vector2(461,58), SHELL, 4, true)

static func _lighthouse(c: Control) -> void:
    c.draw_line(Vector2(354,-303), Vector2(354,-253), BLUE, 4, true)
    _shape(c, POPPY, [352,-300, 352,-281, 307,-294])
    _shape(c, SHELL, [311,-56, 332,-211, 376,-211, 397,-56])
    _shape(c, POPPY, [317,-98, 323,-142, 385,-142, 391,-98])
    _shape(c, POPPY, [328,-174, 332,-211, 376,-211, 380,-174])
    _shape(c, Color(BLUE,.2), [365,-210, 376,-210, 397,-56, 365,-56])
    c.draw_rect(Rect2(329,-249,50,38), BLUE)
    c.draw_rect(Rect2(335,-242,38,25), SUN)
    c.draw_circle(Vector2(354,-230), 10, SHELL, true, -1, true)
    _shape(c, Color("fffcd36b"), [347,-237, 347,-223, 0,-78, 0,-161])
    _shape(c, POPPY, [318,-249, 354,-274, 390,-249])
    c.draw_rect(Rect2(317,-252,74,6), BLUE)
    c.draw_rect(Rect2(312,-214,84,9), BLUE)
    for x in range(316, 393, 19):
        c.draw_rect(Rect2(x,-228,3,15), BLUE)
    c.draw_rect(Rect2(316,-229,79,3), BLUE)
    c.draw_rect(Rect2(344,-81,20,25), BLUE)
    c.draw_circle(Vector2(354,-81), 10, BLUE, true, -1, true)
    for y in [-161, -121]:
        c.draw_circle(Vector2(354,y), 6, BLUE, true, -1, true)
    _shape(c, SHELL, [388,-51, 388,-84, 409,-103, 430,-84, 430,-51])
    c.draw_rect(Rect2(430,-84,44,33), Color("b9d6cf"))
    _shape(c, POPPY, [382,-81, 409,-108, 454,-108, 480,-81, 430,-81, 409,-101, 389,-81])
    for x in [403, 438, 454]:
        c.draw_rect(Rect2(x,-75,10,14), BLUE)

static func _boat(c: Control, deep: Color) -> void:
    _shape(c, Color(deep,.6), [71,124, 203,123, 172,137, 174,142, 124,142, 136,133, 87,131])
    c.draw_line(Vector2(146,8), Vector2(146,119), BLUE, 4, true)
    _shape(c, SHELL, [139,19, 139,100, 75,100])
    _shape(c, Color("ffe298"), [153,41, 194,100, 153,100])
    _shape(c, POPPY, [148,13, 178,20, 148,27])
    _shape(c, BLUE, [61,107, 211,107, 184,125, 84,125])
    _shape(c, POPPY, [61,107, 211,107, 202,113, 69,113])
    c.draw_line(Vector2(46,125), Vector2(196,125), SHELL, 4, true)
