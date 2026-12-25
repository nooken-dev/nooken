extends "res://plugins/external/office/solids.gd"
## All dimensions in metres. +Z faces the user, including the front of the
## lift and reception desk. Tops of the working tables are clear for props.


func office_elevator() -> void:
    # The cab has a real interior behind the two moving brushed metal doors.
    box(0, 1.27, -.775, 2.94, 2.54, .12, MAIN, .035)
    box(0, 1.28, -.7, 2.6, 2.32, .08, OAK)
    box(0, 1.6, -.64, 1.44, 1.29, .05, GOLD)
    box(0, 1.6, -.61, 1.35, 1.2, .025, BLUE)
    box(0, 1.19, -.58, 2.37, .072, .092, GOLD)
    box(0, .046, -.01, 2.9, .092, 1.67, STEEL)
    box(0, .095, -.05, 2.35, .014, 1.21, SHADE)
    box(0, 2.825, -.01, 3, .65, 1.68, MAIN, .055)
    # Cornice and service hatch are visible from the overhead Builder view.
    box(0, 3.127, -.01, 2.98, .044, 1.674, HONEY)
    box(0, 3.158, -.01, 2.903, .046, 1.6, MAIN)
    box(0, 3.181, -.045, 1.456, .024, .808, SHADE)
    for i in 6:
        box(0, 3.192, -.332 + .116 * i, 1.272, .016, .052, STEEL)
    box(0, 2.498, -.823, 2.94, .097, .052, HONEY)
    box(0, 2.5, -.11, 1.4, .045, .9, GLOW)
    for side: int in [-1, 1]:
        box(1.41 * side, 1.26, -.1, .16, 2.52, 1.4, MAIN)
        box(1.424 * side, 1.275, -.823, .094, 2.45, .046, HONEY)
        box(1.293 * side, 1.275, -.828, .049, 2.45, .035, GOLD)
        box(1.115 * side, 1.27, .722, .77, 2.54, .226, MAIN, .032)
        box(1.138 * side, 1.3, .56, .684, 2.45, .05, STEEL)
        box(1.393 * side, 1.48, .843, .087, 2.76, .014, HONEY)
        box(.78 * side, 1.29, .81, .105, 2.54, .08, GOLD)
        box(.872 * side, 1.31, .836, .035, 2.3, .008, GLOW)
        box(1.132 * side, .12, .828, .69, .2, .03, INK)
    box(0, 2.57, .81, 1.67, .12, .08, GOLD)
    box(0, 2.855, .818, .9, .37, .046, INK)
    box(1.123, 1.28, .825, .248, .52, .026, INK)
    for i in 2:
        disc(1.123, 1.186 + i * .184, .838, .073, .006, STEEL)
        disc(1.123, 1.186 + i * .184, .844, .048, .004, AQUA if i else GLOW)
    for i in 3:
        box(0, .091, .636 + i * .069, 1.46, .009, .018, INK, 0.)


func door(side: int) -> ArrayMesh:
    box(0, 1.29, .604, .749, 2.42, .075, STEEL, .01)
    box(-side * .354, 1.29, .642, .031, 2.42, .01, INK)
    box(side * .24, 1.29, .643, .022, 2.35, .012, GOLD)
    box(side * .297, 1.29, .643, .084, 2.35, .01, SHADE)
    box(0, .205, .643, .736, .19, .01, SHADE)
    for i in 4:
        box(-side * .231, .152 + i * .035, .649, .166, .014, .005, INK)
    return finish()


func indicator(level: int) -> ArrayMesh:
    # An illuminated chevron points to the other floor.
    var up := 1 if level == 1 else -1
    for side: int in [-1, 1]:
        box(-.153 + side * .055, 2.855, .843, .16, .044, .012, AQUA, .004,
            Basis(Vector3.BACK, -.72 * side * up))
    if level == 1:
        box(.134, 2.858, .843, .05, .234, .012, GLOW)
        box(.104, 2.944, .843, .086, .041, .012, GLOW)
    else:
        for i in 3:
            box(.131, 2.757 + i * .098, .843, .153, .041, .012, GLOW)
        for side: int in [-1, 1]:
            box(.131 + side * .056, 2.855 + side * .05, .843, .04, .104, .012, GLOW)
    return finish()


func office_reception() -> void:
    box(0, .079, .256, 3.28, .158, .596, INK)
    box(0, .57, .27, 3.43, .94, .62, OAK, .066)
    box(0, 1.07, .29, 3.6, .108, .69, CHINA, .04)
    box(0, .804, -.345, 3.54, .075, .61, HONEY, .032)
    box(0, .203, .583, 3.315, .048, .015, GLOW)
    for side: int in [-1, 1]:
        box(side * 1.628, .421, -.326, .167, .842, .556, SHADE)
        for i in 9:
            box(side * (.681 + i * .115), .62, .596, .082, .778, .069, HONEY)
    # Inlaid sunrise emblem, with a pair of birds over the water.
    box(0, .606, .578, 1.217, .82, .064, MAIN, .03)
    disc(0, .629, .61, .19, .018, GOLD)
    for i in 3:
        box(0, .435 + i * .073, .635, .39 + i * .2, .037, .014, CHINA)
    for side: int in [-1, 1]:
        for wing: int in [-1, 1]:
            box(.33 * side + wing * .044, .756 + side * .072, .622, .113, .028,
                .012, CHINA, .005, Basis(Vector3.BACK, wing * .5))
    # Service bell and a recessed check-in terminal on the staff side.
    turned(1.17, 1.124, .334, [.119, 0., .104, .018, .073, .042, .018, .056], GOLD)
    box(-.59, .964, -.233, .666, .382, .084, INK, .03)
    box(-.59, .964, -.278, .614, .329, .015, BLUE)
    box(-.59, .875, -.458, .545, .034, .167, SHADE)
    for i in 3:
        box(.535, .85 + i * .017, -.352, .37, .016, .26, [MAIN, POP, SHELL][i],
            .004, Basis(Vector3.UP, .1 * i))


func _drawers(x: float, y: float, z: float, width: float, height: float, depth: float,
        count: int, labels := false) -> void:
    box(x, y + height * .5, z, width, height, depth - .056, SHADE, .029)
    var step := (height - .03) / count
    var front := z + depth * .5
    for i in count:
        var middle := y + .015 + step * (i + .5)
        box(x, middle, front - .017, width - .037, step - .019, .061, MAIN)
        box(x, middle + step * .185, front + .028, width * .38, .047, .048, GOLD)
        if labels:
            box(x, middle - .035, front + .018, width * .237, .096, .014, STEEL)
            box(x, middle - .035, front + .026, width * .19, .065, .006, SHELL)
            box(x, middle - .031, front + .03, width * .107, .013, .004, INK)
            box(x + width * .366, middle, front + .016, .04, step * .67, .014,
                [POP, ACCENT, AQUA, TRIM][i % 4])


func office_desk() -> void:
    box(0, .762, 0, 2.4, .112, 1.2, HONEY, .043)
    box(0, .705, 0, 2.29, .057, 1.103, OAK)
    box(0, .614, -.416, 2.125, .217, .064, MAIN)
    box(.992, .372, 0, .151, .679, .924, MAIN, .039)
    box(.992, .044, 0, .184, .088, 1.043, SHADE)
    box(-.804, .047, -.024, .506, .094, .867, SHADE)
    _drawers(-.804, .079, -.038, .585, .61, .945, 3)
    # Cable grommets sit flush with the working surface.
    for side: int in [-1, 1]:
        turned(side * .894, .815, -.449, [.079, 0., .077, .004], INK)
        turned(side * .894, .818, -.449, [.059, 0., .059, .002], STEEL)


func office_chair() -> void:
    for i in 5:
        var out := Basis(Vector3.UP, TAU * i / 5.)
        var pin := out * Vector3(0, .086, .321)
        rod(Vector3(0, .174, 0), pin, .031, STEEL)
        var centre := pin - Vector3.UP * .034
        rod(centre - out.x * .041, centre + out.x * .041, .052, INK)
        rod(centre - out.x * .043, centre + out.x * .043, .024, STEEL)
    turned(0, .095, 0, [.061, 0., .072, .104, .05, .129, .05, .295], SHADE)
    box(0, .381, 0, .558, .079, .532, INK, .033)
    box(0, .441, .015, .616, .105, .606, CLOTH, .046)
    box(0, .738, -.306, .602, .695, .092, SHADE, .041, Basis(Vector3.RIGHT, -.12))
    box(0, .794, -.25, .578, .635, .119, CLOTH, .051, Basis(Vector3.RIGHT, -.12))
    box(0, .677, -.357, .159, .516, .074, STEEL, .03)
    box(0, .776, -.382, .502, .097, .027, MAIN)
    for side: int in [-1, 1]:
        box(side * .313, .518, -.014, .055, .285, .195, SHADE)
        box(side * .327, .656, 0, .115, .069, .399, INK, .029)
        box(side * .193, .831, -.184, .015, .484, .026, WEAVE, .006, Basis(Vector3.RIGHT, -.12))


func office_conference() -> void:
    box(0, .736, 0, 4, .104, 1.8, HONEY, .046)
    box(0, .671, 0, 3.9, .058, 1.708, OAK)
    box(0, .546, 0, 2.593, .154, .292, SHADE)
    for side: int in [-1, 1]:
        var x := side * 1.209
        box(x, .349, 0, .33, .647, .93, MAIN, .084)
        box(x, .052, 0, .525, .104, 1.19, SHADE, .047)
        box(x, .164, 0, .343, .038, .945, GOLD)
        box(.776 * side, .786, 0, .648, .006, .206, INK)
        box(.776 * side, .788, 0, .608, .004, .162, STEEL)


func office_cabinet() -> void:
    box(0, .041, -.029, .898, .082, .52, INK)
    _drawers(0, .072, -.027, .956, 1.384, .566, 4, true)
    box(0, 1.483, 0, 1, .094, .62, HONEY, .038)
    disc(.364, 1.337, .27, .034, .016, STEEL)


func office_divider() -> void:
    box(0, .094, 0, 2, .188, .16, SHADE)
    box(0, .206, 0, 2, .05, .14, HONEY)
    box(0, 2.496, 0, 2, .108, .16, SHADE)
    for side: int in [-1, 1]:
        box(side * .956, 1.314, 0, .088, 2.42, .124, SHADE)
        box(side * .913, 1.314, 0, .027, 2.42, .101, GOLD)
    for i in 3:
        box(0, 1.148 + i * .072, 0, 1.83, .016 + .012 * i, .023, MAIN, .004)
    for i in 9:
        box(-.72 + i * .18, 1.445, 0, .054, .054, .024, SHELL, .004, Basis(Vector3.BACK, PI * .25))


func _tap(x: float, y: float, z: float) -> void:
    turned(x, y, z, [.048, 0., .045, .044, .029, .059, .029, .219], STEEL)
    box(x, y + .215, z + .093, .058, .059, .225, STEEL)
    box(x, y + .177, z + .183, .047, .068, .049, STEEL)
    box(x + .063, y + .087, z, .134, .046, .041, STEEL)


func _cup(x: float, y: float, z: float, color: Vector2) -> void:
    turned(x, y, z, [.044, 0., .056, .018, .065, .122, .058, .128, .05, .116], color)
    turned(x, y + .105, z, [.052, 0., .056, .007], BARK)
    box(x + .077, y + .062, z, .049, .078, .024, color, .01)


func office_kitchen() -> void:
    # Tiled backsplash, fitted cabinets, undermount sink and microwave.
    var pale_wood := Vector2(SHELL.x, HONEY.y)
    box(0, 1.17, -.378, 3.6, 2.34, .094, pale_wood)
    box(-.46, .429, -.03, 2.6, .846, .668, SHADE)
    # Inset the countertop's rear face inside the backing to keep the back flush.
    box(-.46, .886, .01, 2.68, .086, .83, CHINA, .037)
    for i in 4:
        var x := -1.436 + .65 * i
        box(x, .467, .324, .632, .716, .092, MAIN)
        box(x + (.22 if i % 2 == 0 else -.22), .633, .387, .047, .218, .049, GOLD)
    for row in 4:
        for tile in 10:
            box(-1.65 + tile * .26, 1.023 + .177 * row, -.325, .253, .169, .056, SHELL if
                (tile + 2 * row) % 7 else POP, .009)
    box(-1.08, .935, .086, .813, .021, .527, STEEL)
    box(-1.08, .946, .086, .737, .012, .457, INK)
    box(-1.08, .953, .086, .697, .009, .416, BLUE)
    _tap(-1.08, .931, -.219)
    box(-.46, 1.978, -.113, 2.624, .719, .478, OAK, .029)
    for i in 3:
        var x := -1.327 + i * .864
        box(x, 1.979, .148, .845, .69, .071, HONEY)
        box(x, 1.724, .2, .255, .04, .055, GOLD)
    box(-.46, 1.613, .063, 2.523, .017, .083, GLOW)
    box(.337, 1.172, -.006, .874, .484, .581, SHADE, .04)
    box(.248, 1.172, .29, .629, .379, .034, INK)
    box(.236, 1.172, .313, .515, .302, .019, BLUE)
    box(.549, 1.172, .342, .038, .292, .058, STEEL)
    box(.662, 1.281, .303, .114, .061, .038, AQUA)
    disc(.664, 1.098, .302, .061, .047, STEEL)
    box(-.327, .95, .019, .363, .042, .52, OAK)
    _cup(-.343, .97, .092, ACCENT)
    # Two-door refrigerator with magnets, a note and a polished handle.
    box(1.337, 1.147, -.011, .926, 2.294, .738, SHADE, .064)
    for i in 2:
        var y := 1.819 if i else .694
        box(1.338, y, .313, .902, .897 if i else 1.31, .151, SHELL, .063)
        box(1.009, 1.613 if i else 1.068, .39, .057, .346, .064, STEEL)
    box(1.356, 1.79, .395, .295, .364, .012, POP, .005, Basis(Vector3.BACK, -.163))
    disc(1.335, 1.92, .4, .049, .025, MAIN)
    disc(1.514, 1.583, .397, .038, .023, ACCENT)
    for i in 3:
        box(1.354, 1.706 + i * .062, .403, .194, .018, .005, SHADE, .002, Basis(Vector3.BACK, -.163))


func office_coffee() -> void:
    box(0, .071, -.016, 1.08, .142, .611, SHADE)
    _drawers(0, .085, -.038, 1.226, .674, .699, 2)
    box(0, .807, 0, 1.3, .094, .8, HONEY, .038)
    box(-.165, 1.089, -.144, .805, .472, .255, MAIN, .064)
    box(-.165, 1.33, -.017, .822, .275, .514, MAIN, .061)
    box(-.165, 1.321, .236, .722, .188, .042, SHADE)
    disc(-.178, 1.325, .263, .076, .025, GOLD)
    disc(-.178, 1.325, .286, .059, .006, SHELL)
    box(-.181, 1.342, .295, .016, .068, .006, INK, .003, Basis(Vector3.BACK, .602))
    box(-.165, .898, .061, .807, .088, .483, INK)
    for i in 11:
        box(-.486 + i * .066, .946, .133, .027, .01, .248, STEEL)
    for side: int in [-1, 1]:
        var x := -.165 + side * .193
        disc(x, 1.324, .264, .044, .014, AQUA if side == 1 else GLOW)
        turned(x, 1.132, .121, [.019, 0., .022, .032, .092, .054, .098, .087], STEEL)
        _cup(x, .951, .131, CHINA)
    turned(.424, .857, -.127, [.123, 0., .122, .34, .145, .396, .145, .547], OAK)
    turned(.424, 1.403, -.127, [.155, 0., .15, .055, .069, .087], GOLD)
    _cup(.397, .854, .196, TRIM)


func office_cooler() -> void:
    box(0, .058, 0, .61, .116, .571, SHADE, .05)
    box(0, .534, -.025, .59, .936, .505, SHELL, .056)
    box(0, .67, .225, .454, .449, .084, MAIN, .037)
    box(0, .665, .26, .39, .334, .03, SHADE)
    box(0, .493, .247, .452, .049, .106, STEEL)
    for side: int in [-1, 1]:
        box(side * .088, .772, .259, .089, .076, .068, ACCENT if side == -1 else BLUE)
        box(side * .088, .719, .271, .048, .047, .036, STEEL)
    for i in 4:
        box(0, .173 + i * .046, .229, .367, .025, .012, INK, .005)
    box(0, .943, 0, .64, .113, .579, MAIN, .048)
    turned(0, .987, 0, [.107, 0., .112, .046, .23, .106, .253, .14, .253, .347,
        .226, .38, .156, .393], BLUE, 1., 20)
    for i in 2:
        turned(0, 1.151 + .097 * i, 0, [.254, 0., .268, .008, .268, .027, .254, .034], AQUA, 1., 20)


func office_toilet() -> void:
    box(0, .494, -.345, .668, .98, .334, CHINA, .068)
    box(0, .965, -.352, .707, .076, .346, MAIN, .031)
    turned(0, .998, -.387, [.069, 0., .063, .022], STEEL)
    turned(0, 0, .087, [.262, 0., .274, .035, .165, .181, .186, .24, .317, .326,
        .34, .426, .325, .464, .242, .465, .174, .323], CHINA, 1.24, 24)
    turned(0, .298, .087, [.172, 0., .177, .032], BLUE, 1.24, 24)
    turned(0, .452, .087, [.317, 0., .35, .022, .348, .045, .313, .061, .262, .061,
        .237, .043, .238, .004, .317, 0.], SHELL, 1.24, 24)
    for side: int in [-1, 1]:
        box(side * .186, .503, -.172, .092, .077, .145, STEEL)


func office_sink() -> void:
    box(0, .884, -.276, 1.167, 1.632, .082, HONEY)
    box(0, .036, -.031, 1.085, .072, .498, SHADE)
    box(0, .427, -.035, 1.173, .735, .563, SHADE)
    for side: int in [-1, 1]:
        box(side * .288, .432, .252, .563, .693, .08, MAIN)
        box(side * .103, .589, .301, .054, .184, .046, GOLD)
    box(0, .805, 0, 1.25, .097, .65, CHINA)
    turned(-.083, .853, .075, [.258, 0., .347, .067, .382, .145, .368, .165, .322, .16,
        .172, .063, .041, .035], CHINA, .627, 22)
    turned(-.083, .883, .075, [.035, 0., .036, .015], STEEL)
    _tap(-.082, .862, -.176)
    # Pump soap, brass-edged mirror and two polished glints.
    turned(.432, .854, .087, [.074, 0., .078, .169, .039, .197], ACCENT)
    box(.416, 1.073, .086, .119, .046, .052, STEEL)
    box(0, 1.571, -.271, 1.11, .957, .108, GOLD, .04)
    box(0, 1.571, -.223, 1.012, .873, .047, BLUE)
    for i in 2:
        box(.26 + i * .099, 1.731, -.196, .022, .312, .012, SHELL, .005, Basis(Vector3.BACK, -.556))
    box(0, 1.984, -.184, .826, .074, .069, GLOW)


func office_plant() -> void:
    turned(0, 0, 0, [.191, 0., .236, .047, .284, .398, .268, .446, .222, .454], MAIN, 1., 20)
    turned(0, .383, 0, [.284, 0., .291, .023, .284, .049], GOLD, 1., 20)
    turned(0, .438, 0, [.227, 0., .232, .023], BARK, 1., 20)
    for i in 5:
        var angle := i * 2.4
        var stem := Vector3(.103 * cos(angle), .968 - i * .086, .103 * sin(angle))
        rod(Vector3(0, .438, 0), stem, .022, LEAF)
        for j in 4:
            frond(stem, angle + TAU * j / 4., .237 + .062 * sin(i + j), .584 - .123 * j,
                .188, LEAF if (i + j) % 3 else LIME)


func office_copier() -> void:
    for side: int in [-1, 1]:
        for depth: int in [-1, 1]:
            box(side * .385, .065, depth * .298, .148, .13, .132, INK)
    box(0, .338, -.01, .969, .532, .795, SHELL, .038)
    for i in 2:
        box(0, .211 + i * .256, .385, .914, .236, .063, MAIN)
        box(0, .259 + i * .256, .417, .416, .053, .025, INK)
        box(-.309, .174 + i * .256, .419, .079, .036, .014, SHELL)
    box(0, .699, -.085, .912, .257, .52, SHADE)
    box(-.339, .712, .186, .227, .279, .41, SHELL)
    box(.066, .636, .238, .52, .052, .317, CHINA)
    box(0, .902, -.033, 1.04, .196, .75, SHELL, .037)
    box(0, 1.031, -.057, 1.012, .088, .724, SHADE)
    box(-.059, 1.129, -.052, .893, .154, .62, SHELL, .048)
    box(.004, 1.203, -.029, .592, .064, .467, INK)
    box(.127, 1.238, -.036, .54, .022, .407, CHINA)
    box(-.215, .933, .349, .449, .223, .112, INK, .023, Basis(Vector3.RIGHT, -.286))
    box(-.263, .953, .41, .26, .136, .016, BLUE, .006, Basis(Vector3.RIGHT, -.286))
    disc(-.066, .969, .408, .04, .019, AQUA)
    box(.482, .703, -.027, .223, .063, .539, INK, .019, Basis(Vector3.BACK, .126))
    for i in 6:
        box(.487, .255 + .034 * i, -.16, .016, .017, .335, SHADE)


func office_whiteboard() -> void:
    for side: int in [-1, 1]:
        var x := .703 * side
        box(x, .12, 0, .094, .073, .62, SHADE)
        box(x, .774, 0, .08, 1.32, .085, STEEL)
        for depth: int in [-1, 1]:
            var z := depth * .239
            rod(Vector3(x - .031, .054, z), Vector3(x + .031, .054, z), .054, INK)
    box(0, 1.244, 0, 1.8, 1.172, .124, MAIN, .05)
    box(0, 1.248, .053, 1.704, 1.063, .06, CHINA)
    box(0, 1.248, -.059, 1.704, 1.063, .067, SHELL)
    box(0, .726, .112, 1.434, .051, .145, STEEL)
    for i in 3:
        var color: Vector2 = [SHADE, ACCENT, POP][i]
        var x := -.677 + i * .254
        rod(Vector3(x, .778, .135), Vector3(x + .202, .778, .135), .019, color)
        box(x + .047, 1.473 - i * .053, .091, .21, .189, .011, color, .004,
            Basis(Vector3.BACK, -.142 + i * .12))
        disc(x + .04, 1.541 - i * .053, .094, .026, .011, STEEL)
        box(-.387, .981 + .082 * i, .091, .483 - .107 * i, .023, .011, INK)
    # A little annotated column chart with an upward trend.
    box(.426, .942, .089, .654, .018, .012, INK)
    for i in 4:
        var h: float = [.194, .364, .285, .499][i]
        box(.183 + .153 * i, .951 + h * .5, .09, .103, h, .012, [MAIN, POP, TRIM, SHADE][i])
    rod(Vector3(.162, 1.342, .097), Vector3(.661, 1.617, .097), .014, ACCENT)
    box(.655, 1.584, .094, .044, .092, .019, ACCENT)
    box(.622, 1.615, .094, .095, .034, .018, ACCENT)


func office_supplies() -> void:
    box(0, .024, 0, .52, .048, .35, HONEY)
    turned(-.136, .047, -.023, [.074, 0., .094, .032, .094, .167, .08, .167, .08, .121], MAIN)
    for i in 5:
        var tip := Vector3(-.136 + .036 * (i - 2), .311 + .013 * (i % 3), -.063 + i % 2 * .075)
        rod(Vector3(-.136, .136, -.032), tip, .014, [POP, ACCENT, INK, LIME, BLUE][i])
    for i in 3:
        box(.112, .063 + .048 * i, -.012, .236, .043, .276, [SHADE, SHELL, TRIM][i], .012,
            Basis(Vector3.UP, i * .094))
        box(.112, .073 + .048 * i, -.012, .229, .016, .279, CHINA, .005, Basis(Vector3.UP, i * .094))
    box(.08, .211, .034, .154, .052, .143, POP, .006, Basis(Vector3.UP, -.076))
