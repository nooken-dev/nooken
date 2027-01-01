extends "res://sandbox/character/armor.gd"
## Limb pivots are also used by the leg solver. Lengths are in millimeters.

const FEMUR := 454.0
const TIBIA := 470.0
const HIP := 88.0

# Contact points shared with the ankle solver. The rounded toe rolls from
# the flat of the sole onto the second bevel as the foot leaves the ground.
const ANKLE := 108.0
const HEEL := -71.0
const TOE := 151.0
const BEVEL_HEIGHT := 101.0
const BEVEL_TOE := 165.0


func upper_arm(chest: Node3D, s: float) -> Node3D:
    var sleeve := BLACK if s > 0 else SKIN
    loft(sleeve, [
        [-228, 39, 39], [-205, 42, 42], [-153, 51, 52],
        [-91, 56, 56, 1, .64], [-7, 53, 55],
    ])
    # Gather the loose flight jacket sleeve into a knitted cuff.
    disc(TWILL, Vector3(0, -138, 0), 65, 43, Basis.IDENTITY, 20)
    disc(IVORY, Vector3(0, -143, 0), 66, 12, Basis.IDENTITY, 20)
    loft(YELLOW, [
        [-127, 58, 61, 1, .71], [-118, 80, 79], [-99, 89, 88],
        [-84, 86, 83], [-71, 77, 80], [-57, 85, 85], [-14, 85, 88],
        [26, 78, 76], [49, 61, 56], [59, 27, 29],
    ], Vector3(5 * s, 0, 0), Basis.IDENTITY, 20)
    # A contrasting sleeve patch on the radio side, a cream stripe opposite.
    if s > 0:
        disc(BLACK, Vector3(83, -24, 0), 49, 27, SIDE, 6)
        disc(IVORY, Vector3(99, -24, 0), 38, 8, SIDE, 6)
        disc(TEAL, Vector3(104, -24, 0), 25, 6, SIDE, 6)
    else:
        disc(IVORY, Vector3(-5, -53, 0), 87, 19, Basis.IDENTITY, 20)
        disc(BRASS, Vector3(-84, -20, 0), 26, 19, SIDE, 8)
        disc(RED, Vector3(-95, -20, 0), 17, 7, SIDE, 8)
    return mount(chest, "Shoulder", Vector3(188 * s, 334, -5))


func forearm(arm: Node3D, s: float) -> Node3D:
    var sleeve := BLACK if s > 0 else SKIN
    ball(sleeve, Vector3.ZERO, Vector3(40, 43, 41))
    loft(sleeve, [
        [-202, 38, 38], [-148, 41, 42], [-76, 49, 48], [-35, 47, 46], [0, 40, 39],
    ])
    disc(BLACK, Vector3(0, -163, 0), 45, 140)
    if s > 0:
        # Long, articulated left gauntlet.
        loft(GOLD, [
            [-197, 46, 41, 0, .72], [-167, 54, 51], [-103, 66, 68, -6],
            [-67, 65, 64, -3], [-51, 57, 56], [-45, 52, 51, 0, .69],
        ])
        disc(IVORY, Vector3(0, -67, 0), 67, 17)
        disc(BRASS, Vector3(0, -179, 0), 54, 13)
        rod(BRASS, Vector3(52, -157, 8), Vector3(65, -98, 8), 6)
        disc(BLACK, Vector3(62, -102, 0), 32, 13, SIDE, 6)
        disc(TEAL, Vector3(69, -102, 0), 18, 6, SIDE, 6)
    else:
        disc(BRASS, Vector3(0, -100, 0), 55, 22)
        disc(BLACK, Vector3(0, -146, 0), 53, 72)
        disc(GOLD, Vector3(-47, -140, 0), 52, 36, SIDE, 12)
        disc(GLASS, Vector3(-68, -140, 0), 41, 11, SIDE, 12)
        disc(TEAL, Vector3(-75, -140, 0), 23, 9, SIDE, 6)
        disc(RED, Vector3(0, -175, 0), 55, 21)
    disc(GOLD, Vector3(0, -201, 0), 50, 24)
    return mount(arm, "Elbow", Vector3(0, -225, 0))


func hand(forearm_node: Node3D, s: float) -> Node3D:
    ball(BLACK, Vector3.ZERO, Vector3.ONE * 38)
    ball(BLACK, Vector3(0, -52, 3), Vector3(40, 57, 55))
    loft(GOLD, [
        [-99, 23, 43], [-91, 29, 54], [-56, 36, 56], [-29, 32, 45], [-17, 24, 26],
    ], Vector3(19 * s, 0, 0), Basis.IDENTITY, 16, .78)
    disc(BRASS, Vector3(s * 53, -56, 0), 22, 9, SIDE, 6)
    disc(BLACK, Vector3(s * 58, -56, 0), 13, 6, SIDE, 6)
    ball(TEAL, Vector3(-37 * s, -56, 0), Vector3(10, 32, 36))
    # A free, hooked thumb and a small air gap above the index finger.
    var base := Vector3(-12 * s, -36, 38)
    var joint := Vector3(-39 * s, -54, 68)
    var tip := Vector3(-64 * s, -82, 62)
    rod(GOLD, base, joint, 22)
    ball(BLACK, joint, Vector3.ONE * 17, Basis.IDENTITY, 10)
    rod(BLACK, joint, tip, 16)
    ball(SKIN, tip, Vector3.ONE * 14, Basis.IDENTITY, 10)
    return mount(forearm_node, "Wrist", Vector3(0, -227, 0))


func fingers(glove: Node3D, s: float) -> Node3D:
    for i in 4:
        var z := 39.0 - 26.0 * i
        var knuckle := Vector3(7 * s, 0, z)
        var joint := Vector3(3 * s, -36 + absf(i - 1.0) * 4, z)
        var tip := joint + Vector3(-31 * s, -22, 0)
        ball(BLACK, knuckle, Vector3.ONE * 14, Basis.IDENTITY, 10)
        rod(GOLD, knuckle, joint, 13)
        ball(BLACK, joint, Vector3.ONE * 13, Basis.IDENTITY, 10)
        rod(BLACK, joint, tip, 12)
        ball(SKIN, tip, Vector3.ONE * 11, Basis.IDENTITY, 10)
        ball(SKIN, tip + Vector3(0, 7, 0), Vector3(8, 6, 8), Basis.IDENTITY, 8)
    return mount(glove, "Knuckles", Vector3(11 * s, -93, 0))


func thigh(parent: Node3D, s: float) -> Node3D:
    ball(BLACK, Vector3.ZERO, Vector3(79, 75, 91))
    loft(SKIN, [
        [-261, 66, 70, 7], [-217, 76, 81, 7], [-162, 83, 90, 7],
        [-111, 86, 93, 2, .95], [-72, 83, 95, 1, .66],
    ])
    # The cuff travels with the thigh, keeping a firm rim at full hip flexion.
    loft(BLACK, [[-119, 90, 98, 4], [-94, 93, 101], [-48, 91, 98], [0, 84, 94]])
    rim(GOLD, Vector3(5 * s, -107, 3), 91, 100, 9)
    rim(TWILL, Vector3(5 * s, -92, 3), 91, 101, 12)
    loft(TWILL, [
        [-FEMUR, 51, 50], [-388, 57, 61, 7], [-316, 63, 70, 9],
        [-250, 75, 81, 8], [-219, 78, 85, 7],
    ])
    loft(BLACK, [[-253, 77, 83, 8], [-227, 82, 86, 7], [-213, 81, 85, 7]])
    if s > 0:
        loft(LEATHER, [[-210, 82, 88, 7], [-174, 86, 92, 7]])
        disc(BRASS, Vector3(81, -192, 7), 24, 17, SIDE, 6)
        disc(IVORY, Vector3(91, -192, 7), 13, 7, SIDE, 6)
    # Tapered external armor overlaps the fabric at the front only.
    loft(GOLD, [
        [-408, 35, 19, 54, .72], [-380, 54, 30, 50], [-312, 67, 36, 53],
        [-278, 67, 34, 59], [-248, 42, 24, 69], [-232, 9, 11, 77],
    ], Vector3.ZERO, Basis.IDENTITY, 16, .88)
    for side in [-1, 1]:
        rod(IVORY, Vector3(58 * side, -286, 79), Vector3(0, -251, 95), 7)
    return mount(parent, "Thigh")


func shin(parent: Node3D, s: float) -> Node3D:
    ball(BLACK, Vector3.ZERO, Vector3(56, 62, 64))
    disc(STEEL, Vector3.ZERO, 41, 120, SIDE)
    disc(BRASS, Vector3(62 * s, 0, 0), 30, 14, SIDE)
    disc(BLACK, Vector3(70 * s, 0, 0), 16, 7, SIDE, 6)
    disc(IVORY, Vector3(74 * s, 0, 0), 7, 5, SIDE, 6)
    loft(GOLD, [
        [-65, 30, 20, 47], [-19, 49, 26, 49], [14, 51, 23, 50],
        [47, 31, 17, 53], [55, 8, 7, 56],
    ], Vector3.ZERO, Basis.IDENTITY, 16, .8)
    disc(BLACK, Vector3(0, -242, 0), 42, 424)
    loft(GOLD, [
        [-409, 46, 46, 2, .82], [-386, 49, 51], [-288, 52, 56, -4],
        [-156, 65, 74, -9], [-99, 69, 74, -4], [-68, 62, 62, 4], [-47, 50, 44, 7, .71],
    ], Vector3.ZERO, Basis.IDENTITY, 20, .88)
    loft(BLACK, [
        [-354, 4, 5, -16, 1, 45 * s], [-238, 7, 12, -23, 1, 52 * s],
        [-156, 9, 16, -35, 1, 58 * s], [-90, 8, 12, -29, 1, 64 * s],
    ], Vector3.ZERO, Basis.IDENTITY, 10)
    loft(IVORY, [[-134, 73, 81, -7], [-114, 74, 81, -5]],
            Vector3.ZERO, Basis.IDENTITY, 20, .88)
    disc(BRASS, Vector3(0, -407, 0), 51, 19)
    disc(STEEL, Vector3(0, -431, 0), 45, 13)
    return mount(parent, "Shin")


func boot(parent: Node3D, s: float) -> Node3D:
    loft(BLACK, [
        [-ANKLE, 59, (TOE - HEEL) * .5, (TOE + HEEL) * .5],
        [-BEVEL_HEIGHT, 68, BEVEL_TOE - 42, 42], [-84, 70, 126, 42],
        [-72, 68, 119, 42],
    ], Vector3.ZERO, Basis.IDENTITY, 20, .64)
    loft(BRASS, [[-88, 71, 127, 42], [-78, 72, 128, 42], [-70, 69, 124, 42]],
            Vector3.ZERO, Basis.IDENTITY, 20, .64)
    loft(GOLD, [
        [-76, 69, 125, 42, .74], [-56, 71, 124, 42], [-35, 68, 115, 37],
        [-17, 64, 93, 15], [12, 61, 69], [38, 57, 54], [47, 44, 44, 0, .72],
    ], Vector3.ZERO, Basis.IDENTITY, 20, .76)
    disc(BRASS, Vector3(0, 39, 0), 61, 21)
    disc(BLACK, Vector3(61 * s, 0, 0), 25, 15, SIDE)
    disc(GOLD, Vector3(69 * s, 0, 0), 15, 7, SIDE, 6)
    cord(IVORY, [Vector3(-51, -24, 94), Vector3(-28, -24, 116),
            Vector3(0, -24, 121), Vector3(28, -24, 116), Vector3(51, -24, 94)], 8)
    cord(BLACK, [Vector3(-48, -4, 70), Vector3(-24, -4, 90),
            Vector3(0, -4, 93), Vector3(24, -4, 90), Vector3(48, -4, 70)], 7)
    disc(TEAL, Vector3(73 * s, 0, 0), 8, 5, SIDE, 6)
    return mount(parent, "Boot")
