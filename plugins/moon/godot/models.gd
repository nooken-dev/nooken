extends "res://plugins/external/moon/solids.gd"
## Local +Z faces the player. Moving doors are built relative to their hinges.
const HATCH := Vector3(-.50, 1.84, 1.08)
const AIRLOCK := Vector3(-.62, 1.22, 2.10)
const ROVER_SEAT := Vector3(0.,1.23,-.79)
const WHEEL_RADIUS := .402
const WHEEL_HALF_TRACK := .9
const WHEEL_AXLE_SPACING := 1.
const WHEEL_HUB_HEIGHT := .354


func _port(at: Vector3, radius: float, axis := Basis.IDENTITY) -> void:
    var r := radius
    var face := axis * FRONT
    spin(at, [r, -.5*r, r, -.03*r, .93*r, .09*r, .77*r, .09*r, .74*r, .05*r], GOLD, 24, face)
    spin(at, [.79*r, .06*r, .78*r, .14*r, .66*r, .14*r], PETROL, 24, face)
    spin(at, [.70*r, .13*r, .55*r, .22*r, .25*r, .24*r], GLASS, 24, face)
    var glint := at + axis * Vector3(-.22, .28, .222) * r
    panel(glint, Vector3(.39, .12, .045) * r, ICE, .06*r, axis * Basis(Vector3.BACK, .6))
    orb(at + axis * Vector3(.08, .40, .22) * r, .065*r, PEARL, 6)
    for i in 8:
        var p := Vector2.from_angle(TAU * (i + .5) / 8.)
        orb(at + axis * Vector3(p.x * .85, p.y * .85, .10) * r, r * .045, SHELL, 5)


func _star(at: Vector3, r: float, pigment: int, axis := Basis.IDENTITY) -> void:
    for turn in [0., PI * .5]:
        plate(at, PackedVector2Array([Vector2(-r, 0), Vector2(0, -.24*r), Vector2(r, 0),
            Vector2(0, .24*r)]), .018, pigment, .003, axis * Basis(Vector3.BACK, turn))


func rocket() -> void:
    # Bell, injector rings and a short waist tucked between three swept skids.
    spin(Vector3.ZERO, [.53,.33, .52,.41, .38,.65, .42,.72], RUBBER, 24)
    spin(Vector3.ZERO, [.52,.33, .55,.36, .55,.4, .52,.42], STEEL, 24)
    spin(Vector3.ZERO, [.42,.32, .45,.35], WARM, 24)
    spin(Vector3.ZERO, [.63,.6, .81,.73, .83,.82], PETROL, 28)
    spin(Vector3.ZERO, [.74,.76, .87,.91, .98,1.53, 1.,2.32, .98,2.88,
        .94,3.17, .86,3.56, .74,3.89], SHELL, 32)
    spin(Vector3.ZERO, [.84,.80, .88,.91, .91,1.05], TRIM, 32)
    spin(Vector3.ZERO, [.84,.736, .856,.761, .856,.82], GOLD, 32)
    for i in 3:
        var turn := Basis(Vector3.UP, i * TAU / 3. - PI / 6.)
        var fin := PackedVector2Array([Vector2(.67,.76), Vector2(1.25,.11), Vector2(1.46,.11),
            Vector2(1.51,.19), Vector2(1.51,.65), Vector2(1.43,.96), Vector2(1.14,1.62),
            Vector2(.93,1.87), Vector2(.79,1.85)])
        plate(Vector3.ZERO, fin, .34, TRIM, .062, turn)
        spin(turn * Vector3(1.36,0,0), [.22,0., .22,.09, .17,.16], PETROL, 12)
        for side in [-1., 1.]:
            _star(turn * Vector3(1.21, .87, .17 * side), .21, SHELL, turn)
    # The dark backing stays in place when the pressure hatch swings out.
    panel(Vector3(0,1.84,.88), Vector3(1.24,1.89,.31), STEEL, .46)
    panel(Vector3(0,1.84,1.035), Vector3(1.09,1.77,.05), RUBBER, .445)
    for y in [1.42, 2.23]:
        spin(Vector3(HATCH.x,y,1.07), [.074,-.103, .074,.103], GOLD, 10)
    _port(Vector3(0,3.22,.961), .463, Basis(Vector3.RIGHT, -.17))
    for angle in [-1.43, 1.43, PI]:
        var yaw := Basis(Vector3.UP, angle)
        _port(yaw * Vector3(0,2.83,1.001), .314, yaw)
        for i in 3:
            panel(yaw * Vector3(0,2.27 - i * .105,1.), Vector3(.39,.054,.047), PETROL, .026, yaw)
    spin(Vector3.ZERO, [.86,3.65, .87,3.71, .83,3.8], PETROL, 32)
    spin(Vector3.ZERO, [.87,3.76, .86,3.83, .81,3.87], GOLD, 32)
    spin(Vector3.ZERO, [.84,3.83, .78,4.05, .60,4.42, .36,4.79, .15,5.08, .07,5.15], TRIM, 32)
    orb(Vector3(0,5.1,0), .102, GOLD, 12)


func capsule_hatch() -> ArrayMesh:
    panel(Vector3(.5,0,0), Vector3(.99,1.65,.117), TRIM, .39)
    panel(Vector3(.5,0,.047), Vector3(.83,1.474,.075), SHELL, .34)
    panel(Vector3(.5,.09,.089), Vector3(.66,.66,.043), PETROL, .32)
    _star(Vector3(.5,.09,.115), .28, STRIPE)
    panel(Vector3(.5,-.41,.11), Vector3(.35,.092,.089), GOLD, .046)
    # Padding and a handhold on the inside are visible during boarding.
    panel(Vector3(.5,0,-.055), Vector3(.76,1.43,.074), PETROL, .31)
    panel(Vector3(.5,-.15,-.10), Vector3(.39,.094,.08), STEEL)
    return finish()


# A curved ribbon of actual glass panes, separated by dark radial mullions.
func _window(start: float, end: float, y: float, h: float, radius: float, pigment: int) -> void:
    for i in 5:
        var angle := lerpf(start, end, i * .25)
        var normal := Vector3(sin(angle), 0., cos(angle) / .665).normalized()
        var p := Vector3(sin(angle) * radius, y, cos(angle) * radius * .665)
        var j := _positions.size()
        point(p, normal, pigment)
        point(p + Vector3.UP * h, normal, pigment)
        if i > 0: quad(j - 2, j - 1, j + 1, j)


const ROOF := [2.79,2.47, 2.60,2.8, 2.28,3.10, 1.88,3.34, 1.43,3.49, .81,3.62]


func moon_habitat() -> void:
    # Recess the foundation slightly into the regolith at the curved rim.
    spin(Vector3.ZERO, [2.42,-.23, 2.46,.1, 2.69,.24, 2.69,.34], PETROL, 40, Basis.IDENTITY, .665)
    spin(Vector3.ZERO, [2.64,.3, 2.74,.46, 2.74,.9, 2.68,1.08], SHELL, 40, Basis.IDENTITY, .665)
    spin(Vector3.ZERO, [2.75,.55, 2.76,.72], TRIM, 40, Basis.IDENTITY, .665)
    spin(Vector3.ZERO, [2.70,1., 2.77,1.09, 2.77,2.14, 2.74,2.23], PETROL, 40, Basis.IDENTITY, .665)
    for i in range(1, 15):
        var start := i * PI / 8. + .036
        var end := (i + 1) * PI / 8. - .036
        _window(start, end, 1.19, .86, 2.79, WARM)
        _window(start, end, 1.79, .05, 2.806, PETROL)
        _window(start, end, 1.86, .16, 2.804, STRIPE)
    spin(Vector3.ZERO, [2.72,2.13, 2.88,2.25, 2.88,2.41, 2.72,2.54], TRIM, 40, Basis.IDENTITY, .665)
    spin(Vector3.ZERO, [2.86,2.23, 2.89,2.27, 2.89,2.31], GOLD, 40, Basis.IDENTITY, .665)
    spin(Vector3.ZERO, ROOF, SHELL, 40, Basis.IDENTITY, .665)
    for i in 8:
        var out := Vector3(sin(i * PI / 4.), 0., cos(i * PI / 4.) * .665)
        for j in range(2, ROOF.size(), 2):
            var a: Vector3 = out * ROOF[j-2] + Vector3.UP * ROOF[j-1]
            var b: Vector3 = out * ROOF[j] + Vector3.UP * ROOF[j+1]
            rod(a, b, .044, STEEL, 7)
    spin(Vector3.ZERO, [.84,3.59, .84,3.67, .77,3.74], PETROL, 32, Basis.IDENTITY, .78)
    spin(Vector3.ZERO, [.71,3.72, .60,3.87, .34,3.98, .09,4.], SKY, 32, Basis.IDENTITY, .78)
    for side in [-1., 1.]:
        for back in [-1., 1.]:
            var foot := Vector3(side * 2.38, 0, back * .89)
            spin(foot, [.34,-.26, .34,.08, .28,.19], STEEL, 12)
            spin(foot, [.201,.1, .201,.63], PETROL, 12)
            spin(foot, [.22,.346, .237,.434, .237,.527], GOLD, 12)
        var tank := Vector3(1.26 * side, 0, 1.58)
        spin(tank, [.14,.24, .25,.38, .25,1.85, .21,1.95, .1,2.01], STEEL, 16)
        for y in [.56, 1.61]:
            spin(tank + Vector3.UP*y, [.262,0., .262,.14], PETROL, 16)
        spin(tank, [.12,1.98, .12,2.09, .08,2.15], WARM, 12)
    var aerial := Vector3(-1.72, 0., -.42)
    spin(aerial, [.19,3.12, .19,3.48, .10,3.56], TRIM, 12)
    spin(aerial, [.05,3.47, .032,4.29], STEEL, 8)
    orb(aerial + Vector3.UP * 4.28, .113, EMBER, 12)
    # Proud airlock with a luminous lintel, brass hinges and a low threshold.
    panel(Vector3(0,1.35,1.6), Vector3(2.07,2.7,.72), SHELL, .69)
    panel(Vector3(0,1.27,1.947), Vector3(1.69,2.48,.19), TRIM, .625)
    panel(Vector3(0,1.22,2.032), Vector3(1.41,2.22,.084), RUBBER, .59)
    for y in [.62, 1.73]:
        spin(Vector3(AIRLOCK.x,y,2.1), [.082,-.11, .082,.11], GOLD, 10)
    panel(Vector3(0,2.56,1.92), Vector3(.77,.135,.19), PETROL, .055)
    panel(Vector3(0,2.56,2.022), Vector3(.61,.072,.057), ICE)
    panel(Vector3(0,.03,1.91), Vector3(1.76,.31,.58), STEEL, .08)


func airlock() -> ArrayMesh:
    panel(Vector3(.62,0,0), Vector3(1.24,2.026,.125), PETROL, .51)
    _port(Vector3(.62,.35,.072), .379)
    panel(Vector3(1.01,-.22,.079), Vector3(.12,.34,.088), GOLD)
    for i in 3:
        panel(Vector3(.62,-.48 - .08 * i,.065), Vector3(.52,.04,.033), STEEL, .018)
    return finish()


func moon_rover() -> void:
    # The driver sits behind the stereoscopic cameras, between the canisters.
    panel(Vector3(0,.49,0), Vector3(1.33,.34,2.58), PETROL, .1)
    panel(Vector3(0,.78,0), Vector3(1.46,.39,2.77), SHELL, .13)
    panel(Vector3(0,.96,0), Vector3(1.49,.122,2.71), TRIM, .055)
    panel(Vector3(0,.5,1.4), Vector3(1.44,.14,.17), STEEL)
    panel(Vector3(0,.76,1.394), Vector3(.45,.14,.06), PETROL)
    for side: float in [-1., 1.]:
        var axle := Basis(Vector3.BACK, -side * PI * .5)
        for z in [-WHEEL_AXLE_SPACING, 0., WHEEL_AXLE_SPACING]:
            var hub := Vector3(side * WHEEL_HALF_TRACK, WHEEL_HUB_HEIGHT, z)
            rod(hub, hub + Vector3(-.32 * side,.28,0), .08, STEEL)
        for z in [-.5,.5]:
            var joint := Vector3(side*.959, .658, z)
            for end in [-.5,.5]:
                rod(joint, Vector3(side*.964,.418,z+end), .056, STEEL)
            spin(joint, [.082,-.076, .082,.078], GOLD, 8, axle)
        var lamp := Vector3(side * .49, .775, 1.38)
        spin(lamp, [.153,-.06, .153,.05, .13,.09], PETROL, 12, FRONT)
        spin(lamp, [.113,.07, .108,.109], WARM, 12, FRONT)
        panel(Vector3(side*.43,.74,-1.39), Vector3(.26,.108,.05), EMBER)
        panel(Vector3(side*.718,.779,.02), Vector3(1.26,.135,.041), STRIPE, .035, Basis(Vector3.UP, side*PI*.5))
        var can := Vector3(side * .51, 1.11, -.82)
        spin(can, [.166,-.108, .166,.26, .13,.32], STEEL, 10)
        spin(can, [.171,.13, .171,.24], GOLD, 10)
    panel(Vector3(0,1.12,-.79), Vector3(.67,.24,.66), PETROL, .06)
    panel(Vector3(0,1.43,-1.13), Vector3(.67,.58,.14), STEEL, .06)
    panel(Vector3(0,1.49,-1.05), Vector3(.58,.42,.06), PETROL, .03)
    var mast := Vector3(0,0,.74)
    spin(mast, [.29,1., .29,1.09, .219,1.19], PETROL, 16)
    spin(mast, [.118,1.17, .118,1.67], STEEL, 12)
    spin(mast, [.15,1.43, .15,1.591], STRIPE, 12)
    panel(Vector3(0,1.85,.74), Vector3(1.03,.55,.43), SHELL, .18)
    panel(Vector3(0,1.86,.94), Vector3(.919,.428,.106), PETROL, .169)
    for side in [-1., 1.]:
        _port(Vector3(.23*side,1.862,1.), .17)
    rod(Vector3(-.57,1.,-.29), Vector3(-.57,1.89,-.29), .028, STEEL)
    orb(Vector3(-.57,1.89,-.29), .07, EMBER)


func rover_wheel(side: float) -> ArrayMesh:
    var axle := Basis(Vector3.BACK, -side * PI * .5)
    spin(Vector3.ZERO, [.31,-.16, .37,-.132, WHEEL_RADIUS,-.069, WHEEL_RADIUS,.069, .37,.132, .31,.16], RUBBER, 16, axle)
    for i in 14:
        var cleat := Basis(Vector3.RIGHT, TAU * i / 14.) * Vector3.UP * (WHEEL_RADIUS-.005)
        rod(cleat - Vector3.RIGHT*.12, cleat + Vector3.RIGHT*.12, .022, PETROL, 5)
    spin(Vector3.ZERO, [.25,.146, .25,.17, .204,.185], STEEL, 12, axle)
    spin(Vector3.ZERO, [.17,.18, .14,.192], TRIM, 12, axle)
    spin(Vector3.ZERO, [.069,.188, .069,.199], GOLD, 6, axle)
    return finish()


func moon_dish() -> void:
    spin(Vector3.ZERO, [.65,-.04, .69,.12, .56,.31, .45,.34], PETROL, 16)
    spin(Vector3.ZERO, [.51,.32, .52,.45, .36,.62, .24,1.55], SHELL, 16)
    spin(Vector3.ZERO, [.37,.71, .34,.91], TRIM, 16)
    spin(Vector3.ZERO, [.31,1.36, .33,1.5, .26,1.56], GOLD, 16)
    for i in 3:
        var foot := Basis(Vector3.UP, i * TAU / 3.) * Vector3(0.,0.,.87)
        spin(foot, [.23,-.04, .23,.106, .16,.22], STEEL, 10)
        rod(foot, foot * .24 + Vector3.UP * .69, .10, STEEL)


func receiver() -> ArrayMesh:
    var tilt := Basis(Vector3.RIGHT, .74)
    var hub := Vector3(0,2.145,-.02)
    spin(Vector3.ZERO, [.26,1.46, .32,1.58, .26,1.72], PETROL, 16)
    rod(Vector3(-.42,1.73,-.23), Vector3(.42,1.73,-.23), .168, TRIM, 12)
    spin(hub, [.23,-.52, .31,-.18, .34,.02], STEEL, 16, tilt)
    spin(hub, [.14,-.096, .46,-.055, .81,.081, 1.01,.223, 1.146,.38, 1.15,.439,
        1.098,.48, .93,.30, .76,.184, .45,.066, .13,.016], SHELL, 32, tilt, 1., false)
    spin(hub, [1.09,.296, 1.16,.36, 1.18,.44, 1.15,.5, 1.09,.51, 1.04,.422], TRIM, 32, tilt, 1., false)
    spin(hub, [.235,-.028, .237,.052, .17,.083], PETROL, 16, tilt)
    for i in 3:
        var spoke := tilt * Basis(Vector3.UP, (i + .22) * TAU / 3.)
        var stud := hub + spoke * Vector3(0,.404,1.033)
        orb(stud, .07, GOLD, 8)
        rod(stud, hub + tilt.y * 1.22, .027, STEEL)
        rod(hub + spoke * Vector3(0,-.24,.19), hub + spoke * Vector3(0,.29,1.1), .04, STEEL)
    spin(hub, [.12,1.04, .18,1.10, .18,1.32, .12,1.39], GOLD, 12, tilt)
    spin(hub, [.104,1.37, .104,1.483], PETROL, 12, tilt)
    orb(hub + tilt.y * 1.487, .098, ICE)
    return finish()


func moon_solar() -> void:
    var tilt := Basis(Vector3.RIGHT, -.85)
    var centre := Vector3(0,1.117,0)
    for side in [-1., 1.]:
        var base := Vector3(side * .904,0.,0.)
        panel(base + Vector3.UP*.06, Vector3(.37,.19,1.27), PETROL, .064)
        for z in [-.51, .51]:
            rod(base + Vector3(0,.12,z), base + Vector3.UP*1.02, .062, STEEL)
        rod(base + Vector3(-.166,.965,0), base + Vector3(.166,.965,0), .129, TRIM, 10)
    panel(centre, Vector3(2.96,1.68,.153), TRIM, .064, tilt)
    panel(centre + tilt.z * .074, Vector3(2.87,1.59,.064), GRID, .026, tilt)
    for x in 8:
        for y in 4:
            var offset := Vector3((x-3.5)*.349,(y-1.5)*.386,.111)
            panel(centre + tilt * offset, Vector3(.334,.369,.037), CELL if (x + y)%3 else INDIGO, .032, tilt)
    for x in [-1., 1.]:
        panel(centre + tilt * Vector3(x*1.44,0,.072), Vector3(.084,1.23,.07), GOLD, .025, tilt)


func moon_crate() -> void:
    panel(Vector3(0,.365,0), Vector3(1.127,.73,.727), SHELL, .083)
    panel(Vector3(0,.556,0), Vector3(1.157,.087,.75), PETROL)
    panel(Vector3(0,.691,0), Vector3(1.195,.218,.799), TRIM, .058)
    for side in [-1., 1.]:
        panel(Vector3(.37 * side,.385,0), Vector3(.119,.779,.779), GOLD)
        panel(Vector3(.37 * side,.546,0), Vector3(.183,.207,.797), STEEL)
        panel(Vector3(0,.356,.36*side), Vector3(.387,.281,.037), PETROL)
        _star(Vector3(0,.36,.38*side),.115, SHELL)
        panel(Vector3(.56*side,.347,0), Vector3(.067,.162,.396), RUBBER)
        panel(Vector3(.57*side,.388,0), Vector3(.059,.07,.316), STEEL)


func relay_pad() -> void:
    spin(Vector3.ZERO,[.79,-.112, .86,-.068, .86,-.026, .81,0.],PETROL,48)
    spin(Vector3.ZERO,[.83,-.04, .83,-.01, .77,.012, .72,.012, .69,-.004],SHELL,48,Basis.IDENTITY,1.,false)
    spin(Vector3.ZERO,[.66,-.01, .65,.014, .59,.014, .58,-.01],ICE,48,Basis.IDENTITY,1.,false)
    for i in 16:
        var angle := Basis(Vector3.UP,TAU*i/16.)
        var tip := angle.z*.77+Vector3.UP*.013
        rod(tip-angle.x*.067,tip+angle.x*.067,.018,TRIM,6)
        if i%4 == 0: orb(angle.z*.818,.047,WARM,8)


func moon_beacon() -> void:
    spin(Vector3.ZERO, [.299,-.028, .29,.094, .206,.185], PETROL, 12)
    spin(Vector3.ZERO, [.18,.12, .115,.542, .115,.77], SHELL, 12)
    spin(Vector3.ZERO, [.168,.32, .144,.483], TRIM, 12)
    spin(Vector3.ZERO, [.15,.651, .23,.74, .225,.79], PETROL, 12)
    spin(Vector3.ZERO, [.195,.78, .183,1.063, .14,1.13], WARM, 12)
    spin(Vector3.ZERO, [.23,1.096, .223,1.175, .15,1.213], TRIM, 12)
    spin(Vector3.ZERO, [.08,1.2, .08,1.245], ICE, 10)
    for i in 4:
        var p := Basis(Vector3.UP, (i+.5) * TAU / 4.) * Vector3(0.,0.,.20)
        rod(p + Vector3.UP*.766, p + Vector3.UP*1.119, .016, STEEL, 5)


func moon_flag() -> void:
    var post := Vector3(-.589, 0, 0)
    spin(post, [.197,-.035, .191,.092, .108,.219], PETROL, 12)
    spin(post, [.061,.133, .037,2.56], STEEL, 10)
    spin(post, [.082,.22, .082,.45], TRIM, 10)
    orb(post + Vector3.UP*2.548, .10, GOLD)
    # A horizontal spar holds up the flag on the airless surface.
    rod(post + Vector3.UP*2.44, Vector3(.742,2.44,0), .029, GOLD)
    panel(Vector3(.097,2.02,0), Vector3(1.30,.815,.044), FABRIC, .018)
    for y in [1.665,2.373]:
        panel(Vector3(.097,y,0), Vector3(1.30,.104,.057), TRIM, .013)
    # Relief on both sides of the fabric, in the silhouette of the Landside mark.
    var gate := Vector3(.097,2.02,0)
    plate(gate, PackedVector2Array([Vector2(-.32,-.17), Vector2(-.13,-.26),
        Vector2(.049,-.17), Vector2(-.13,-.081)]), .075, LIME, .005)
    plate(gate, PackedVector2Array([Vector2(-.042,-.14), Vector2(.15,-.23),
        Vector2(.32,-.14), Vector2(.15,-.051)]), .078, SKY, .005)
    plate(gate, PackedVector2Array([Vector2(-.205,-.16), Vector2(-.11,-.194),
        Vector2(.175,-.06), Vector2(.175,.265), Vector2(-.205,.044)]), .086, RUBBER, .004)
    plate(gate, PackedVector2Array([Vector2(-.205,.044), Vector2(.114,.229),
        Vector2(-.13,.167)]), .086, GOLD, .004)
    plate(gate, PackedVector2Array([Vector2(-.046,-.165), Vector2(.102,-.092),
        Vector2(.102,.142), Vector2(-.046,.05)]), .095, ICE, .003)
    plate(gate, PackedVector2Array([Vector2(-.023,-.153), Vector2(.073,-.106),
        Vector2(.073,.094), Vector2(-.023,.035)]), .103, CELL, .002)
    for i in 3:
        panel(gate + Vector3(.039 if i != 1 else .01, .018-.048*i, 0), Vector3(.019,.024,.112), ICE, .003)
    for side in [-1., 1.]:
        _star(Vector3(-.36,2.14,.027*side), .078, TRIM)
        _star(Vector3(.519,1.892,.027*side), .068, TRIM)


const DOME := [1.39,.52, 1.385,1.15, 1.29,1.61, 1.12,1.97, .86,2.28, .53,2.49, .22,2.59]


func moon_greenhouse() -> void:
    spin(Vector3.ZERO, [1.27,-.065, 1.35,.07, 1.39,.19], PETROL, 24)
    spin(Vector3.ZERO, [1.38,.16, 1.453,.24, 1.453,.42, 1.39,.54], SHELL, 24)
    spin(Vector3.ZERO, [1.405,.481, 1.445,.52, 1.421,.61], TRIM, 24)
    spin(Vector3.ZERO, [1.26,.56, 1.26,.62], BARK, 24)
    for i in 6:
        var yaw := Basis(Vector3.UP, (i + .5) * TAU / 6.)
        for j in range(2, DOME.size(), 2):
            var a := yaw * Vector3(0., DOME[j - 1], DOME[j - 2])
            var b := yaw * Vector3(0., DOME[j + 1], DOME[j])
            rod(a, b, .042, SHELL, 6)
        panel(yaw * Vector3(0,.343,1.45), Vector3(.38,.086,.046), ICE, .022, yaw)
    spin(Vector3.ZERO, [.25,2.555, .29,2.65, .24,2.713], PETROL, 16)
    spin(Vector3.ZERO, [.16,2.70, .145,2.787], WARM, 16)
    # One miniature orange tree, bordered by a ring of seedlings.
    spin(Vector3.ZERO, [.17,.6, .099,1.28, .062,1.73], BARK, 10)
    for i in 5:
        var branch := Basis(Vector3.UP, (i + .1) * TAU / 5.)
        var p := Vector3(0.,1.42 + .164*(i%2),0.) + branch.z * .439
        rod(Vector3.UP*1.013, p, .067, BARK, 7)
        orb(p, .413, LEAF, 12)
        orb(p + Vector3.UP*.233, .351, LIME, 10)
        for side in [-1., 1.]:
            orb(p + branch * Vector3(side*.174,.096*side,.356), .113, ORANGE)
    orb(Vector3.UP*1.934, .44, LEAF, 12)
    orb(Vector3(.12,2.09,0.), .302, LIME)
    for i in 12:
        var p := Basis(Vector3.UP, i * TAU / 12.) * Vector3(0.,.675,1.05)
        orb(p, .188, LEAF if i % 2 else LIME, 8)
        orb(p + Vector3.UP*.144, .079, WARM if i % 2 else SHELL, 6)


func glass() -> ArrayMesh:
    spin(Vector3.ZERO, DOME, SKY, 30, Basis.IDENTITY, 1., false)
    return finish()
