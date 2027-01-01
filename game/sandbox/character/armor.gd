extends "res://sandbox/character/shell.gd"
## The courier's headset, cropped flight jacket, satchel and belt.

const GOLD := Paint.GOLD
const BRASS := Paint.BRASS
const BLACK := Paint.GASKET
const STEEL := Paint.GRAPHITE
const GLASS := Paint.GLASS
const TEAL := Paint.TURQUOISE
const IVORY := Paint.CREAM
const AMBER := Paint.AMBER
const YELLOW := Paint.HONEY
const RED := Paint.POPPY
const SKIN := Paint.SKIN
const LEATHER := Paint.LEATHER
const TWILL := Paint.TWILL
const REAR := Basis(Vector3.RIGHT, -PI / 2.0)


func headset(chest: Node3D) -> Node3D:
    # The radio headband connects both receivers, clear of the bangs.
    var band := []
    for i in 25:
        var a := PI * (i / 24.0 - .5)
        band.append(Vector3(174 * sin(a), 191 * cos(a), -6))
    cord(GOLD, band, 13)
    for s in [-1, 1]:
        var pad := Vector3(156 * s, -29, -18)
        disc(BLACK, pad, 62, 47, SIDE, 24)
        disc(IVORY, pad + Vector3.RIGHT * 21 * s, 58, 20, SIDE, 24)
        disc(GOLD, pad + Vector3.RIGHT * 34 * s, 54, 26, SIDE, 24)
        disc(BRASS, pad + Vector3.RIGHT * 47 * s, 36, 8, SIDE, 24)
        disc(GLASS, pad + Vector3.RIGHT * 51 * s, 27, 9, SIDE, 6)
        disc(TEAL, pad + Vector3.RIGHT * 56 * s, 16, 5, SIDE, 6)
    # A single hands-free radio boom curves back to the right speaker.
    cord(BLACK, [Vector3(183, -51, 10), Vector3(187, -70, 53),
            Vector3(183, -85, 93), Vector3(165, -93, 117),
            Vector3(130, -96, 131), Vector3(103, -96, 134)], 6)
    ball(BLACK, Vector3(101, -96, 134), Vector3(19, 14, 12))
    ball(GOLD, Vector3(101, -95, 141), Vector3(14, 9, 8))
    return mount(chest, "Headset", Vector3(0, 623, 5))


func ear(head: Node3D, s: float) -> Node3D:
    ball(GOLD, Vector3.ZERO, Vector3(74, 74, 46), Basis.IDENTITY, 28)
    disc(BLACK, Vector3(0, 0, 35), 53, 19, FRONT, 24)
    disc(BRASS, Vector3(0, 0, 45), 43, 8, FRONT, 24)
    rim(IVORY, Vector3(0, 0, 46), 40, 40, 7, FRONT)
    disc(AMBER, Vector3(0, 0, 48), 32, 8, FRONT, 24)
    if s > 0:
        ball(IVORY, Vector3(0, -8, 53), Vector3(14, 11, 3), Basis.IDENTITY, 12)
        for i in [-1, 0, 1]:
            ball(IVORY, Vector3(15 * i, 14 - 7 * absi(i), 53), Vector3(6, 7, 3), Basis.IDENTITY, 10)
    return mount(head, "Receiver", Vector3(139 * s, 151, -8))


func hips(parent: Node3D) -> Node3D:
    loft(BLACK, [
        [-82, 56, 59], [-58, 145, 108, -2], [-22, 174, 123, -5],
        [26, 168, 121, -7], [62, 150, 109, -5], [107, 107, 81],
    ], Vector3.ZERO, Basis.IDENTITY, 24, .87)
    loft(LEATHER, [[41, 165, 123], [49, 169, 125], [92, 141, 104], [95, 133, 98]])
    loft(BLACK, [[50, 168, 126], [61, 164, 125], [84, 149, 112]])
    disc(BRASS, Vector3(0, 66, 126), 42, 18, FRONT, 6)
    disc(GOLD, Vector3(0, 66, 136), 32, 8, FRONT, 6)
    disc(BLACK, Vector3(0, 66, 142), 14, 7, FRONT, 6)
    # A utility pouch on one side and a fabric pull tab on the other.
    var pouch := Vector3(132, 34, 87)
    var yaw := Basis(Vector3.UP, .70)
    loft(LEATHER, [
        [-60, 45, 23], [-49, 56, 28], [41, 56, 28], [53, 43, 24],
    ], pouch, yaw, 16, .48)
    loft(AMBER, [[-8, 49, 27], [0, 57, 33], [41, 58, 34], [52, 47, 28]],
            pouch, yaw, 16, .46)
    disc(GOLD, pouch + yaw * Vector3(0, 8, 33), 13, 7, yaw * FRONT)
    var ring := Vector3(-131, 47, 88)
    rim(BRASS, ring, 27, 34, 7, Basis(Vector3.UP, -.6) * FRONT)
    rod(IVORY, ring + Vector3(-28, 0, -20), ring + Vector3(28, 0, 19), 7)
    return mount(parent, "Pelvis")


func ribbon(pelvis: Node3D) -> Node3D:
    # A forked courier pennant. Each flap has its own bend and length.
    for i in 2:
        var tilt := Basis(Vector3.BACK, -.21 - .36 * i) * Basis(Vector3.UP, -.51)
        loft(RED if i == 0 else AMBER, [
            [-224 + 48 * i, 6, 5, -87, 1, -35], [-192 + 42 * i, 35, 7, -72],
            [-121, 31, 7, -31], [-60, 26, 9, -6], [0, 18, 10, 0, .74],
        ], Vector3(0, 0, -12 * i), tilt, 12, .63)
        loft(IVORY, [[-164 + i * 24, 33, 9, -56 + i * 9], [-148 + i * 24, 33, 9, -47 + i * 9]],
                Vector3(0, 0, -12 * i), tilt, 12, .63)
    return mount(pelvis, "Pennant", Vector3(-167, 49, -21))


func torso(parent: Node3D) -> Node3D:
    loft(BLACK, [
        [-68, 108, 81], [15, 118, 92], [76, 103, 81],
        [139, 112, 87], [187, 125, 99, 5], [226, 138, 113, 15],
        [263, 147, 116, 18], [302, 148, 111, 11], [349, 149, 89, 0, .82],
        [384, 92, 66, 0, .76], [405, 62, 54, 0, .64],
    ], Vector3.ZERO, Basis.IDENTITY, 28)
    loft(SKIN, [[381, 60, 48], [453, 55, 46], [543, 58, 53, 5, .67]])
    # Open bomber jacket. The front edges taper into a V and the back hem
    # hangs slightly lower over the belt. Keep the ribbed cuff on the waist.
    drape(TWILL, [[86, 120, 98, 0, 14, 12], [128, 127, 104, 0, 18, 15]], 14)
    drape(IVORY, [[96, 124, 101, 0, 14, 12], [106, 126, 104, 0, 15, 12]], 10)
    var jacket := [
        [117, 126, 104, 1, 18, 16], [128, 146, 118, 1, 21, 18],
        [159, 150, 117, 1, 22, 19], [182, 142, 114, 3, 23, 18],
        [217, 151, 131, 12, 27, 13], [267, 169, 138, 14, 32, 4],
        [324, 175, 124, 7, 34, -4], [355, 176, 102, 2, 30, -3],
        [375, 161, 95, 1, 32, -2], [392, 106, 84, 0, 39, 0],
    ]
    drape(YELLOW, jacket, 16)
    # White turned edges, a dark zipper and bright metal pulls.
    for s in [-1, 1]:
        var piping := []
        var zipper := []
        for row in jacket:
            var a: float = deg_to_rad(row[4]) * s
            var p := Vector3(row[1] * sin(a), row[0] + row[5] * cos(a), row[3] + row[2] * cos(a))
            piping.append(p)
            zipper.append(p + Vector3(8 * s, 0, 6))
        cord(IVORY, piping, 11)
        cord(BLACK, zipper, 6)
        var lapel := Basis(Vector3.BACK, -.52 * s)
        loft(IVORY, [
            [-76, 8, 6, 28], [-15, 35, 22, 12], [26, 43, 29, -8], [48, 24, 19, -20],
        ], Vector3(s * 113, 341, 88), lapel, 16, .83)
        disc(BRASS, Vector3(124 * s, 331, 125), 11, 9, FRONT, 8)
    cord(BRASS, [Vector3(0, 123, 89), Vector3(0, 187, 107),
            Vector3(0, 226, 131), Vector3(0, 278, 136)], 5)
    # Knotted red kerchief under the high collar.
    drape(IVORY, [[358, 129, 98, 0, 29, -4], [410, 137, 107, 0, 39, -35],
            [437, 140, 111, 0, 55, -44]], 20)
    loft(RED, [[340, 69, 84, 23], [370, 110, 92, 17], [395, 103, 92, 11],
            [416, 95, 86, 6], [428, 68, 64, 3, .78]])
    loft(RED, [[-99, 6, 9, 32, 1, 16], [-35, 43, 13, 27], [18, 29, 20]],
            Vector3(7, 342, 105), Basis(Vector3.BACK, -.24), 16, .76)
    var brooch := Basis(Vector3.RIGHT, -.39) * FRONT
    disc(BRASS, Vector3(0, 349, 119), 37, 19, brooch, 6)
    disc(GOLD, Vector3(0, 352, 128), 30, 12, brooch, 6)
    disc(TEAL, Vector3(0, 356, 135), 20, 11, brooch, 6)
    return mount(parent, "Torso")


func pack(chest: Node3D) -> Node3D:
    # Satchel with folded envelope flap, a wax seal and a spare cell.
    var fold := Basis(Vector3.BACK, -.09)
    loft(LEATHER, [
        [-111, 93, 50], [-95, 127, 63], [66, 127, 63], [99, 114, 51],
    ], Vector3.ZERO, fold, 20, .49)
    loft(GOLD, [
        [-102, 97, 17], [-89, 117, 23], [44, 118, 23], [78, 104, 16],
    ], Vector3(0, 0, -56), fold, 20, .51)
    loft(YELLOW, [
        [-28, 12, 19], [36, 123, 23], [77, 122, 24], [103, 109, 16],
    ], Vector3(0, 0, -66), fold, 16, .59)
    for s in [-1, 1]:
        rod(IVORY, fold * Vector3(s * 118, 37, -85), fold * Vector3(0, -27, -88), 7)
    disc(BRASS, Vector3(0, -22, -90), 41, 21, REAR, 6)
    disc(RED, Vector3(0, -22, -102), 29, 10, REAR, 12)
    disc(IVORY, Vector3(0, -22, -110), 15, 8, REAR, 6)
    var tube := Vector3(151, 9, -17)
    disc(BLACK, tube, 34, 172)
    disc(TEAL, tube, 35, 93)
    for s in [-1, 1]:
        disc(GOLD, tube + Vector3.UP * 77 * s, 39, 41)
    return mount(chest, "Satchel", Vector3(-14, 255, -150))
