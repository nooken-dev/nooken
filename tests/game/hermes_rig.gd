extends "res://qa/ui_test.gd"
## Exercise the packaged visitor on the crew rig without starting a companion.
const Package := preload("res://plugins/host/package.gd")
const Visitors := preload("res://plugins/host/visitors.gd")
const Visitor := preload("res://plugins/host/visitor_actor.gd")
const Player := preload("res://world/people/actor.gd")
const DT := 1. / 60.
# TriangleMesh segment tests use a fixed epsilon. Work in centimetres so the
# small triangles around the wrists still resolve when the arms stretch.
const CM := Vector3(100., 100., 100.)
const SKINNED := ["Coat", "SleeveL", "SleeveR", "ReachL", "ReachR", "LegL", "LegR", "BootL", "BootR"]
const CHAINS := [
    ["Coat", "Head"],
    ["Coat", "SleeveL", "ReachL"], ["Coat", "SleeveR", "ReachR"],
    ["Coat", "LegL", "BootL"], ["Coat", "LegR", "BootR"],
]

var rig: Skeleton3D
var joints: Array[int] = []
var skin: Skin
var arrays: Dictionary[String, Array] = {}
var bounds: Dictionary[String, AABB] = {}
var soles: Dictionary[String, int] = {}
var hem: int
var fingertip: int
var actor := Visitor.new()
var parts: Dictionary[String, MeshInstance3D] = {}
var triangles: Dictionary[String, TriangleMesh] = {}
var faces: Dictionary[String, PackedVector3Array] = {}
var gaps := {}
var collisions := {}


func exercise() -> void:
    root.add_child(actor)
    if _load_visitor():
        _standing()
        _blink()
        _stride(.86, Vector2.ZERO)
        _stride(3.1, Vector2(.16, -.22))
        _stride(5.36, Vector2.ZERO)
        _activities()
        _handoffs()
        _low_gaze()
    actor.free()
    print("Hermes rig: %d checks, %d failures" % [checks, failures])
    quit(1 if failures else 0)


func _load_visitor() -> bool:
    var archive := OS.get_environment("NOOKEN_QA_HERMES_PACKAGE")
    var data := Package.read(Package.bytes_at(archive), ClassDB.instantiate("NookenPluginArchive"), true)
    check(not data.has("error"), data.get("error", "Read NOOKEN_QA_HERMES_PACKAGE"))
    if data.has("error"): return false
    var visitors := Visitors.new()
    var id: String = data.manifest.id
    var problem := visitors.prepare(id, data.files[data.manifest.visitor.asset])
    check(problem.is_empty(), problem if problem else "Decode the visitor GLB")
    if problem: return false
    actor.artwork = visitors._art[id]
    actor.rig_scale = data.manifest.visitor.scale_percent / 100.
    actor.setup()
    actor._age = .0
    actor._blink = INF
    actor._rng.seed = 123
    # Read the visible plugin surfaces. The donor meshes remain on the rig with layers zero.
    for key in SKINNED + ["Head", "BlinkL", "BlinkR", "Bob", "Headset"]:
        var mesh: MeshInstance3D
        for node in actor.find_children(key, "MeshInstance3D", true, false):
            if node.layers and node.is_visible_in_tree(): mesh = node
        check(mesh and mesh.mesh, "Visible " + key)
        if not mesh or not mesh.mesh: return false
        _cache(key, mesh)
        if key in SKINNED:
            if not mesh.skin or mesh.mesh.get_surface_count() != 1:
                check(false, "Missing skinned surface on " + key)
                return false
            arrays[key] = mesh.mesh.surface_get_arrays(0)
    rig = actor._skin
    skin = parts.Coat.skin
    check(rig != null and rig.get_bone_count() == 13, "The dress and limbs bind to the 13 crew joints")
    if not rig: return false
    for key in SKINNED:
        var mesh := parts[key]
        if mesh.skin != skin or mesh.get_node_or_null(mesh.skeleton) != rig:
            check(false, "Separate skin on " + key)
            return false
    for i in skin.get_bind_count():
        var bone := skin.get_bind_bone(i)
        if bone < 0: bone = rig.find_bone(skin.get_bind_name(i))
        if bone < 0 or bone >= rig.get_bone_count():
            check(false, "Missing bone for bind " + str(i))
            return false
        joints.append(bone)
    hem = _low_point("Coat")
    fingertip = _low_point("ReachR")
    for side in ["L", "R"]:
        soles["Boot" + side] = _low_point("Boot" + side)
        check(_mixed("Reach" + side, "Arm" + side, "Forearm" + side) and \
                _mixed("Reach" + side, "Forearm" + side, "Hand" + side),
            "Continuous elbow and wrist weights on " + side)
        check(_mixed("Leg" + side, "Thigh" + side, "Calf" + side) and \
                _mixed("Boot" + side, "Calf" + side, "Foot" + side),
            "Continuous knee and ankle weights on " + side)
    return true


func _cache(key: String, part: MeshInstance3D) -> void:
    parts[key] = part
    faces[key] = part.mesh.get_faces()


# Favour the forward rim of a flat sole or hem. Track the same vertex
# after skinning instead of whichever point happens to be lowest then.
func _low_point(key: String) -> int:
    var points := faces[key]
    var lowest := 0
    for i in points.size():
        if points[i].y - .1 * points[i].z < points[lowest].y - .1 * points[lowest].z: lowest = i
    return lowest


func _mixed(key: String, a: StringName, b: StringName) -> bool:
    var bones: PackedInt32Array = arrays[key][Mesh.ARRAY_BONES]
    var weights: PackedFloat32Array = arrays[key][Mesh.ARRAY_WEIGHTS]
    for i in range(0, weights.size(), 4):
        var first := false
        var second := false
        for j in range(i, i + 4):
            if weights[j] < .03: continue
            var joint := rig.get_bone_name(joints[bones[j]])
            if joint == a: first = true
            if joint == b: second = true
        if first and second: return true
    return false


# Evaluate the actual skin. The crew's hidden donor meshes and rigid joint
# origins cannot tell us where a blended cuff, hem or fingertip ended up.
func _deform(only := "") -> void:
    var matrices: Array[Transform3D] = []
    for i in skin.get_bind_count():
        var joint := joints[i]
        matrices.append(rig.global_transform * rig.get_bone_global_pose(joint) * skin.get_bind_pose(i))
    for key in arrays:
        if only and key != only: continue
        var layer := arrays[key]
        var bones: PackedInt32Array = layer[Mesh.ARRAY_BONES]
        var weights: PackedFloat32Array = layer[Mesh.ARRAY_WEIGHTS]
        var indices: PackedInt32Array = layer[Mesh.ARRAY_INDEX]
        var rest: PackedVector3Array = layer[Mesh.ARRAY_VERTEX]
        var posed := PackedVector3Array()
        posed.resize(rest.size())
        var box := AABB()
        for i in rest.size():
            var v := Vector3.ZERO
            for j in range(i * 4, i * 4 + 4):
                if weights[j] > .0: v += (matrices[bones[j]] * rest[i]) * weights[j]
            posed[i] = v
            box = box.expand(v) if i else AABB(v, Vector3.ZERO)
        var points := PackedVector3Array()
        points.resize(indices.size())
        for i in indices.size(): points[i] = posed[indices[i]]
        faces[key] = points
        bounds[key] = box
        triangles.erase(key)


func _standing() -> void:
    # Kitt's cap is rigid on the imported head bone. Compare the visible
    # crowns relative to the same floor across a full breathing cycle.
    var player := Player.new()
    root.add_child(player)
    player.setup("player")
    player._age = .0
    var kitt := player._courier.skeleton
    var head := kitt.find_bone("mixamorig_Head")
    var cap := kitt.get_node("KittCap") as MeshInstance3D
    var points := kitt.get_bone_global_rest(head).affine_inverse() * cap.mesh.get_faces()
    var total := Vector2.ZERO
    var samples := 0
    var selectable := true
    var overhead := true
    const FRAMES := 300
    for frame in FRAMES:
        actor.pose(.0, "", DT)
        player.pose(.0, "", DT)
        if frame % 15: continue
        var height := Vector2.ZERO
        # Inspect another heading between poses without triggering a turn animation.
        actor.rotation.y = TAU * frame / FRAMES
        var target := actor.pick_bounds()
        for point in kitt.global_transform * kitt.get_bone_global_pose(head) * points:
            height.x = maxf(height.x, point.y)
        for key in ["Head", "Bob", "Headset"]:
            for point in parts[key].global_transform * faces[key]:
                height.y = maxf(height.y, point.y)
                if not target.has_point(point): selectable = false
        overhead = overhead and actor.caption_anchor().y > height.y
        actor.rotation.y = .0
        total += height
        samples += 1
    var mean := total / samples
    check(absf(mean.y / mean.x - 1.) < .0025, "Kitt %.4f m and Hermes %.4f m match within 0.25%%" % [mean.x, mean.y])
    check(selectable and overhead, "The click target covers all headwear and the caption clears the headband")
    player.free()


func _blink() -> void:
    actor._blink = actor._age + .15
    var left := parts.BlinkL
    var right := parts.BlinkR
    var opened := Vector2(left.scale.y, right.scale.y)
    var closed := false
    var synchronized := true
    var headset := parts.Head.global_transform.affine_inverse() * parts.Headset.global_transform
    var fixed := true
    var initial := parts.Head.global_basis.z.normalized()
    var turn := .0
    for frame in 120:
        actor.set_interest(Vector3(sin(frame * .079), 1.2 + .5 * cos(frame * .08), .74))
        actor.pose(.0, "", DT)
        turn = maxf(turn, initial.angle_to(parts.Head.global_basis.z))
        synchronized = synchronized and left.visible == right.visible
        if left.scale.y < opened.x * .1 and right.scale.y < opened.y * .1:
            closed = closed or (not left.visible and not right.visible)
        fixed = fixed and parts.Headset.global_transform.is_equal_approx(parts.Head.global_transform * headset)
        _sample(frame)
    _report("Head turns")
    actor.set_interest()
    check(turn > .25 and fixed and _touching("Bob", "Headset") and _touching("Bob", "Head"),
        "Headphones stay on during head turns")
    check(synchronized and closed and left.visible and opened.is_equal_approx(Vector2(left.scale.y, right.scale.y)),
        "Both eyes uncover the closed lashes together and reopen")
    check(not actor._part.Pencil.visible, "An idle visitor has no pencil floating behind the ear")


func _surface(key: String) -> TriangleMesh:
    if not triangles.has(key):
        triangles[key] = TriangleMesh.new()
        triangles[key].create_from_faces(Transform3D.IDENTITY.scaled(CM) * faces[key])
    return triangles[key]


# Check for real shell crossings at joints. Bounding boxes alone can overlap while
# a bent sleeve or a stretched wrist is visibly detached from its neighbour.
func _contact(first: String, second: String) -> bool:
    # Skinned points are already in world space. Rigid props and the face are local.
    var local := Transform3D.IDENTITY if second in arrays else parts[second].global_transform.affine_inverse()
    if first not in arrays: local *= parts[first].global_transform
    var vertices := local.scaled(CM) * faces[first]
    var target := _surface(second)
    for i in range(0, vertices.size(), 3):
        if target.intersect_segment(vertices[i], vertices[i + 1]) or \
                target.intersect_segment(vertices[i + 1], vertices[i + 2]) or \
                target.intersect_segment(vertices[i + 2], vertices[i]):
            return true
    return false


func _touching(first: String, second: String) -> bool:
    var a := bounds[first] if bounds.has(first) else parts[first].global_transform * parts[first].get_aabb()
    var b := bounds[second] if bounds.has(second) else parts[second].global_transform * parts[second].get_aabb()
    if not a.intersects(b): return false
    return _contact(first, second) or _contact(second, first)


func _sample(frame: int) -> void:
    _deform()
    for chain: Array in CHAINS:
        for i in range(1, chain.size()):
            if not gaps.has(chain[i]) and not _touching(chain[i], chain[i - 1]):
                gaps[chain[i]] = frame
    for eye in ["BlinkL", "BlinkR"]:
        for key in ["SleeveL", "SleeveR", "ReachL", "ReachR"]:
            if not collisions.has(key) and _touching(key, eye):
                collisions[key] = frame
    for pair in ["Reach", "Leg", "Boot"]:
        if not collisions.has(pair) and _touching(pair + "L", pair + "R"):
            collisions[pair] = frame


func _report(label: String) -> void:
    check(gaps.is_empty(), label + " joint contacts" + (" first gap at " + str(gaps) if gaps else ""))
    check(collisions.is_empty(), label + " eye and limb clearance" + (" first contact at " + str(collisions) if collisions else ""))
    gaps.clear()
    collisions.clear()


func _stride(speed: float, grade: Vector2) -> void:
    actor.floor_height = func(xz: Vector2): return grade.dot(xz)
    var normal := Vector3(-grade.x, 1., -grade.y)
    var lowest := INF
    var error := .0
    var lift := Vector2.ZERO
    var planted := Vector2i.ZERO
    var drift := .0
    var last := [Vector3.INF, Vector3.INF]
    for frame in 150:
        actor.position.z += speed * DT
        actor.position.y = actor.position.z * grade.y
        actor.pose(speed, "", DT)
        if frame < 30: continue
        _sample(frame)
        for i in 2:
            var foot := actor._gait.feet[i]
            var key := "BootL" if i == 0 else "BootR"
            var sole := faces[key][soles[key]]
            var bottom := INF
            for vertex in faces[key]:
                bottom = minf(bottom, normal.dot(vertex))
            lowest = minf(lowest, bottom)
            lift[i] = maxf(lift[i], bottom)
            if foot.planted:
                planted[i] += 1
                error = maxf(error, absf(bottom))
            if foot.planted and is_zero_approx(foot.pitch):
                if last[i].is_finite(): drift = maxf(drift, last[i].distance_to(sole))
                last[i] = sole
            else:
                last[i] = Vector3.INF
    _report("%.2f m/s" % speed)
    check(planted.x > 0 and planted.y > 0 and minf(lift.x, lift.y) > .012, "Both boots plant and lift at %s m/s" % speed)
    check(lowest > -.003 and error < .003, "Sole contact at %s m/s within 3 mm (%.4f m)" % [speed, error])
    check(drift < .001, "No sliding during flat-foot contact (%.4f m)" % drift)
    actor.floor_height = Callable()
    actor.position = Vector3.ZERO


func _supports_keyboard() -> bool:
    # The palm must extend under the deck. A thumb grazing its rim also
    # registers a mesh intersection, even with the fingers hanging down.
    var deck := parts.Terminal
    var underside := deck.get_aabb()
    underside.position += Vector3(.012, -.004, .010)
    underside.size = Vector3(underside.size.x - .024, .008, underside.size.z - .020)
    var low := Vector3.INF
    var high := -Vector3.INF
    for point in deck.global_transform.affine_inverse() * faces.ReachL:
        if not underside.has_point(point): continue
        low = low.min(point)
        high = high.max(point)
    return high.x - low.x > .030 and high.z - low.z > .045


func _pinches_pencil() -> bool:
    # The shaft should run through the web between thumb and index finger
    # in the hand's local frame. Its centerline must never pierce the skin.
    var tip := parts.Pencil.global_position
    var end := parts.Pencil.to_global(actor._BARREL)
    var hand: Node3D = actor._part.HandR
    var web := Vector3(-.035, -.068, .060)
    var nearest := Geometry3D.get_closest_point_to_segment(web, hand.to_local(tip), hand.to_local(end))
    return nearest.distance_to(web) < .012 and not _surface("ReachR").intersect_segment(tip * CM, end * CM)


func _activities() -> void:
    const SETTLED := 31
    for state: String in ["ready", "thinking", "working", "replying", "attention", "ready"]:
        actor.set_assignment(Visitors.STATES[state])
        var tapped := false
        var free_wave := true
        var grip := true
        var clear_pencil := true
        var supported := true
        var pinched := true
        var aligned := true
        var flex := .0
        var high := -Vector3.INF
        var low := Vector3.INF
        # The crew turns to face the player while asking a question.
        actor.set_interest(Vector3(.0, 1.05, 1.35) if state == "attention" else Vector3.INF)
        for frame in (240 if state in ["working", "replying", "attention"] else 65):
            # Stress the raised hand against the curls as the player steps to one side.
            if state == "attention" and frame == 120: actor.set_interest(Vector3(.3, 1.2, .9))
            actor.pose(.0, "", DT)
            _sample(frame)
            if state == "attention":
                free_wave = free_wave and not _touching("ReachR", "Bob") and not _touching("ReachR", "Headset")
            if frame < SETTLED: continue
            if state in ["working", "replying"]:
                for hand: Node3D in [actor._part.HandL, actor._part.HandR]:
                    flex = maxf(flex, hand.basis.y.angle_to(Vector3.UP))
            if state == "working":
                if frame == SETTLED:
                    _cache("Terminal", actor._field.kit.terminal)
                    _cache("Lid", actor._field.kit.lid)
                grip = grip and _touching("ReachL", "Terminal") and not _touching("ReachR", "Lid")
                # The hands are mirrored. Local +X is the left palm and the right knuckles.
                var up := parts.Terminal.global_basis.y.normalized()
                aligned = aligned and actor._part.HandL.global_basis.x.normalized().dot(up) > .94 and \
                    actor._part.HandR.global_basis.x.normalized().dot(up) > .86
                supported = supported and _supports_keyboard()
                tapped = tapped or _touching("ReachR", "Terminal")
                var tip := parts.Terminal.to_local(faces.ReachR[fingertip])
                high = high.max(tip)
                low = low.min(tip)
            if state == "replying":
                if frame == SETTLED:
                    _cache("Pencil", actor._part.Pencil)
                    _cache("Notebook", actor._part.Notebook)
                grip = grip and _touching("ReachR", "Pencil") and _touching("ReachL", "Notebook")
                pinched = pinched and _pinches_pencil() and not _touching("ReachR", "Notebook")
                clear_pencil = clear_pencil and not _touching("Pencil", "Bob")
        _report(state)
        if state in ["working", "replying"]:
            check(flex < PI / 4., "%s wrist bend stays below 45 degrees (%.1f)" % [state, rad_to_deg(flex)])
        var writing := state == "replying"
        check(actor._part.Notebook.visible == writing and actor._part.Pencil.visible == writing,
            "Notebook and pencil follow " + state)
        match state:
            "thinking": check(actor._part.HandR.global_position.y > .73, "The thinking hand comes up to the chin")
            "working":
                check(parts.Terminal.is_visible_in_tree() and grip, "The left hand supports the laptop and the right clears its lid")
                check(aligned and supported, "The left palm lies under the keyboard and the right faces the keys")
                check(tapped and high.x - low.x > .05 and high.y - low.y > .01,
                    "The right fingertips travel across the keyboard and tap")
            "replying":
                check(grip, "Both hands grip the writing kit")
                check(pinched, "The pencil sits between the thumb and index finger and the writing hand clears the page")
                check(clear_pencil, "The pencil clears the curls throughout the reply")
            "attention":
                check(free_wave and actor._part.HandR.global_position.y > .78, "The wave clears the curls and headphones")
    _sitting()


func _handoffs() -> void:
    # The old prop still has weight on the first frames of a new assignment.
    # Track the whole chain to catch an elbow snapping under a stable wrist.
    var previous := {}
    var peak := .0
    var held := true
    for state: String in ["replying", "working", "replying"]:
        actor.set_assignment(Visitors.STATES[state])
        for frame in 80:
            actor.pose(.0, "", DT)
            # A shrinking pencil no longer fills the grip. Its centerline
            # must still follow the fingers until the prop disappears.
            if parts.Pencil.visible:
                _deform("ReachR")
                held = held and _pinches_pencil()
                if parts.Pencil.scale.x > .97:
                    held = held and _touching("ReachR", "Pencil")
            if parts.Notebook.visible and parts.Notebook.scale.x > .97:
                _deform("ReachL")
                held = held and _touching("ReachL", "Notebook")
            for key in ["ArmL", "ArmR", "ForearmL", "ForearmR", "HandL", "HandR"]:
                var joint: Node3D = actor._part[key]
                var rotation := joint.global_basis.get_rotation_quaternion()
                if previous.has(key):
                    peak = maxf(peak, rotation.angle_to(previous[key]))
                previous[key] = rotation
    check(peak < deg_to_rad(35.), "Smooth laptop and notebook handoffs (%.1f degrees per frame)" % rad_to_deg(peak))
    check(held, "The pencil and notebook follow the hands while changing assignments")


func _low_gaze() -> void:
    # A visitor looking down towards the waving arm turns the curl into
    # its path. Include the second reminder and a sustained wave.
    actor.set_assignment("")
    actor.set_interest(Vector3(.3, .9, .9))
    actor._age = .0
    for frame in 40: actor.pose(.0, "", DT)
    actor.set_assignment(Visitors.STATES["attention"])
    var contact := -1
    for frame in 720:
        if frame == 300: actor.set_assignment("")
        actor.pose(.0, "wave" if frame >= 300 else "", DT)
        _deform("ReachR")
        if _touching("ReachR", "Bob") or _touching("ReachR", "Headset"):
            contact = frame
            break
    check(contact < 0, "The waving hand clears a lowered head" + (" at frame %d" % contact if contact >= 0 else ""))


func _sitting() -> void:
    var standing := actor._part.Body.to_local(faces.Coat[hem])
    var seated := standing
    var clear_lap := true
    for frame in 120:
        actor.pose(.0, "", DT, frame < 60)
        _sample(frame)
        for side in ["L", "R"]:
            if _touching("Reach" + side, "Leg" + side) or _touching("Reach" + side, "Coat"):
                clear_lap = false
        if frame == 59: seated = actor._part.Body.to_local(faces.Coat[hem])
    _report("Sit and stand")
    check(standing.distance_to(seated) > .025, "The dress bends over the knees when sitting")
    check(clear_lap, "Hands stay outside the dress and thighs while sitting down and getting up")
