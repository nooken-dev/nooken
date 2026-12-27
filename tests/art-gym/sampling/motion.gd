extends RefCounted
## Seek the island's real actor at 60 Hz. The rig stays mounted so the
## inspector can keep references to its joints, materials and skeleton.

const Actor := preload("res://world/people/actor.gd")
const RESIDENTS := preload("res://world/character_rules.gd").CHARACTERS
const HERMES := "res://plugins/external/hermes/character/hermes.gd"
const DT := 1. / 60.
const WARMUP := 36
const REACH := {
    "pickup": Vector3(-.27, .12, .68),
    "tap": Vector3(.38, .82, .64),
    "place": Vector3(.52, .35, .73),
    "hang": Vector3(-.56, 1.52, .74),
    "build": Vector3(.32, .48, .69),
}

var actor: Actor
var _messenger: Node3D
var _takes: Dictionary
var _clip := ""
var _frame := -1
var _target := Vector3.INF
var _stage := Transform3D.IDENTITY
var _initial: Dictionary
var _rest: Dictionary
var _borrowed_pencil := false


static func cast_list() -> Array[Dictionary]:
    var cast: Array[Dictionary] = [{"id": "player", "label": "Kitt"}]
    # The Gym drives the shared resident rig. Bramble has a dedicated skeleton.
    for id in ["fox", "owl", "axolotl", "red_panda", "rabbit", "otter", "puffin"]:
        cast.append({"id": id, "label": RESIDENTS[id]})
    if ResourceLoader.exists(HERMES):
        cast.append({"id": "hermes", "label": "Hermes"})
    return cast


static func _take(id: String, label: String, group: String, frames: int, poster: int, markers: Dictionary) -> Dictionary:
    return {"id": id, "label": label, "group": group, "frames": frames, "poster": poster, "markers": markers}


static func clips(id: String = "player") -> Array[Dictionary]:
    var takes: Array[Dictionary] = [
        _take("idle", "At rest", "Expressions", 216, 23, {0: "Rest", 34: "Glance", 101: "Blink"}),
        _take("blink", "Soft blink", "Expressions", 78, 22, {12: "Close", 22: "Shut", 36: "Open", 55: "Quick blink"}),
        _take("look", "Follow a point", "Expressions", 176, 76, {8: "Left", 46: "Up", 88: "Right", 124: "Down", 150: "Release"}),
    ]
    if id == "player":
        takes.insert(2, _take("asymmetric", "Brow lift", "Expressions", 124, 30, {12: "Lift", 30: "Left", 62: "Switch", 85: "Right"}))
    takes.append(_take("wink", "Wink", "Expressions", 110, 30, {10: "Smile", 30: "Left", 54: "Open", 77: "Right"}))
    takes.append(_take("smile", "Smile", "Expressions", 108, 53, {10: "Lift", 42: "Smile", 64: "Release"}))
    takes.append_array([
        _take("wave", "Wave", "Gesture", 124, 54, {6: "Raise", 47: "Wave", 91: "Lower"}),
        _take("joy", "Joy", "Gesture", 108, 49, {6: "Rise", 49: "Tiptoes", 74: "Release"}),
        _take("thinking", "In thought", "Gesture", 128, 60, {6: "Reach", 44: "Chin", 94: "Lower"}),
        _take("sleepy", "Sleepy", "Gesture", 148, 82, {6: "Close", 44: "Rest", 114: "Wake"}),
    ])
    if id == "player":
        takes.append(_take("message", "New message", "Gesture", 89, 31, {6: "Listen", 31: "React", 42: "Blink"}))
    takes.append_array([
        _take("walk", "Walk", "Motion", 117, 19, {4: "R heel", 19: "L heel", 34: "R heel", 48: "L heel",
            63: "R heel", 77: "L heel", 92: "R heel", 107: "L heel"}),
        _take("run", "Run", "Motion", 121, 19, {11: "L heel", 23: "R heel", 35: "L heel", 47: "R heel",
            59: "L heel", 71: "R heel", 83: "L heel", 95: "R heel", 108: "L heel", 120: "R heel"}),
        _take("fall", "Fall and recover", "Motion", 128, 54, {8: "Fall", 30: "Rest", 83: "Rise"}),
    ])
    if id != "player":
        takes.append(_take("startled_run", "Startled run", "Motion", 121, 50, {11: "L heel", 23: "R heel", 59: "L heel", 83: "L heel"}))
    takes.append_array([
        _take("pickup", "Pick up", "Actions", 59, 20, {6: "Reach", 20: "Grip", 39: "Release"}),
        _take("place", "Set down", "Actions", 68, 24, {6: "Reach", 24: "Place", 45: "Release"}),
        _take("tap", "Tap", "Actions", 48, 16, {6: "Reach", 16: "Tap", 28: "Release"}),
    ])
    if id == "player":
        takes.append_array([
            _take("phone", "Check phone", "Actions", 138, 57, {6: "Lift", 38: "Read", 104: "Lower"}),
            _take("inspect_wrist", "Check wrist", "Actions", 108, 45, {6: "Lift", 36: "Check", 74: "Lower"}),
            _take("hang", "Hang a picture", "Actions", 82, 30, {6: "Lift", 30: "Hang", 59: "Lower"}),
            _take("build", "Build", "Actions", 80, 41, {6: "Ready", 26: "Strike", 41: "Strike"}),
        ])
    else:
        takes.append_array([
            _take("search", "Magnifying glass", "Field work", 164, 48, {6: "Raise", 45: "Focus", 112: "Sweep", 140: "Lower"}),
            _take("read", "Read folder", "Field work", 148, 60, {6: "Lift", 58: "Page up", 106: "Page down", 124: "Stow"}),
            _take("carry", "Carry folder", "Field work", 132, 55, {6: "Lift", 54: "Carry", 108: "Stow"}),
            _take("rummage", "Rummage through folder", "Field work", 156, 60, {6: "Lift", 49: "Search", 132: "Stow"}),
            _take("reply", "Reply", "Field work", 164, 54, {6: "Reach", 38: "Write", 96: "Read", 140: "Stow"}),
            _take("edit", "Edit notes", "Field work", 144, 54, {6: "Reach", 49: "Write", 120: "Stow"}),
            _take("plan", "Make a plan", "Field work", 148, 60, {6: "Reach", 58: "Plan", 124: "Stow"}),
            _take("tool", "Type on laptop", "Field work", 152, 49, {6: "Open", 49: "Type", 83: "Read", 128: "Close"}),
            _take("command", "Run a command", "Field work", 152, 49, {6: "Open", 49: "Type", 128: "Close"}),
            _take("web", "Use web on laptop", "Field work", 152, 49, {6: "Open", 49: "Use web", 128: "Close"}),
            _take("browse", "Show a web preview", "Field work", 156, 60, {6: "Start", 49: "Browse", 132: "End"}),
            _take("confirm", "Request a decision", "Field work", 125, 48, {6: "Raise", 55: "Press", 72: "Release", 101: "Lower"}),
            _take("think", "Thinking status", "Activity cues", 136, 53, {6: "Start", 52: "Think", 112: "End"}),
            _take("question", "Ask a question", "Activity cues", 142, 52, {6: "Start", 49: "Signal", 118: "End"}),
            _take("done", "Finish a task", "Activity cues", 130, 58, {6: "Start", 49: "Celebrate", 106: "End"}),
            _take("attention_still", "Wait for attention", "Activity cues", 140, 58, {6: "Start", 62: "Wait", 116: "End"}),
            _take("rain_umbrella", "Rain umbrella", "Activity cues", 192, 80, {6: "Start", 72: "Hold", 168: "End"}),
            _take("screen_knock", "Screen knock", "Activity cues", 168, 60, {6: "Start", 56: "Knock", 144: "End"}),
            _take("fairy_bottle", "Fairy bottle", "Activity cues", 192, 85, {6: "Start", 77: "Present", 168: "End"}),
            _take("balloon_attention", "Balloon signal", "Activity cues", 216, 93, {6: "Start", 86: "Lift", 192: "End"}),
        ])
    return takes


func mount(parent: Node3D, id: String, style: int = 0) -> Node3D:
    if is_instance_valid(actor):
        actor.free()
    _takes.clear()
    _initial.clear()
    _rest.clear()
    _clip = ""
    var hermes := id == "hermes" and ResourceLoader.exists(HERMES)
    actor = load(HERMES).new() if hermes else Actor.new()
    parent.add_child(actor)
    actor.setup(id, style)
    _messenger = actor.get("_hermes_head") if hermes else null
    actor._age = -DT
    actor._blink = INF
    # Actor.setup starts its idle cycle at a random time. Return the animated
    # pivots to unit scale before saving rest so one actor's first rotation
    # cannot leave a fractional scale in the next pose.
    for part: Node3D in actor._part.values():
        if part.scale.is_equal_approx(Vector3.ONE): part.scale = Vector3.ONE
    actor.pose(.0, "", .0)
    var person := "hermes" if hermes else actor.kind
    for take in clips(person):
        _takes[take.id] = take
    _borrowed_pencil = actor.kind != "player" and not actor._part.has(&"Notebook")
    if actor.kind != "player":
        # Warm the worker's own kit once. It remains attached during seeks.
        actor.equip_notebook()
        actor.set_assignment("search")
        actor.set_assignment("")
        _remember(actor._field)
        _remember(actor._field.kit)
        for prop: Node3D in actor._field.kit.find_children("*", "Node3D", true, false):
            _rest[prop] = [prop.transform, prop.visible]
    for part: Node3D in actor._part.values():
        _rest[part] = [part.transform, part.visible]
    # Keep the fitted shoes and art resources. Only rewind value state such
    # as spring velocities, lid timers, foot contacts and the greeting clock.
    for item in [actor, actor._gait, actor._gait.feet[0], actor._gait.feet[1]]:
        _remember(item)
    if actor._courier: _remember(actor._courier)
    sample("idle", 0)
    return actor


func _remember(item: Object) -> void:
    var values := {}
    for property in item.get_property_list():
        if not (property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE): continue
        if item == actor and not property.name.begins_with("_") and property.name != &"assignment":
            continue
        if property.type in [TYPE_FLOAT, TYPE_INT, TYPE_BOOL, TYPE_STRING, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4]:
            values[property.name] = item.get(property.name)
    _initial[item] = values


func _rewind() -> void:
    for item: Object in _initial:
        var values: Dictionary = _initial[item]
        for key in values:
            item.set(key, values[key])
    for part: Node3D in _rest:
        part.transform = _rest[part][0]
        part.visible = _rest[part][1]
    actor._model.transform = actor._upright_model
    actor._daily = Actor._DAILY.new()
    actor._props_stowed = false
    actor._resident_lids = Vector3.INF
    actor._resident_jaw = Vector3.INF
    if actor._courier:
        actor._courier._lids = Vector3.INF
    _frame = -1


## Frame zero is the first visible frame. A finite options.target is a
## world-space point of interest, including while stepping backwards.
func sample(clip: String, frame: int, options: Dictionary = {}) -> void:
    if not is_instance_valid(actor): return
    if not _takes.has(clip): clip = "idle"
    var take: Dictionary = _takes[clip]
    var target: Vector3 = options.get("target", Vector3.INF)
    frame = clampi(frame, 0, take.frames - 1)
    var stride := clip in ["walk", "run", "startled_run"]
    if clip != _clip or frame <= _frame or target != _target or actor.global_transform != _stage:
        _rewind()
        _clip = clip
        _stage = actor.global_transform
        _target = target
        if stride:
            _frame -= WARMUP
    while _frame < frame:
        _frame += 1
        _step(take, stride)


func _step(take: Dictionary, stride: bool) -> void:
    var action := ""
    var pace := .0
    var point := _target
    var t := _frame
    if stride:
        # Bring the treadmill up to speed off camera. Move the ground
        # beneath planted feet by exactly one frame's travel.
        var key := "walk_speed" if _clip == "walk" else "run_speed"
        var rate := Actor.Config.number("world.movement", key, 2.94 if _clip == "walk" else 5.45, 1.5, 8.)
        var scale := actor._model.global_basis.y.length()
        pace = rate if actor.kind == "player" else rate * scale
        var shift := actor.global_basis.z.normalized() * pace * DT
        actor._gait._previous_origin -= shift
        for foot in actor._gait.feet:
            foot.mark -= shift
    elif _clip in Actor.PHOTO_POSES or _clip in ["phone", "inspect_wrist"]:
        if t >= 6 and t < take.frames - 34:
            action = _clip
    elif _clip == "smile":
        actor._daily.expression.x = smoothstep(10.,42.,t) * (1. - smoothstep(64.,98.,t))
    elif _clip == "wink":
        actor._daily.expression.x = .66 * smoothstep(10.,27.,t) * (1. - smoothstep(86.,105.,t))
    elif _clip == "look" and not point.is_finite():
        if t >= 124 and t < 150: point = actor._model.to_global(Vector3(.21, .38, 1.43))
        elif t >= 88 and t < 124: point = actor._model.to_global(Vector3(1.44, 1.34, 1.46))
        elif t >= 46 and t < 88: point = actor._model.to_global(Vector3(-.34, 2.36, 1.51))
        elif t >= 8 and t < 46: point = actor._model.to_global(Vector3(-1.42, 1.06, 1.42))
    elif t == 6 and (REACH.has(_clip) or _clip == "message"):
        var goal := actor._model.to_global(REACH[_clip]) if REACH.has(_clip) else Vector3.INF
        actor.gesture(_clip, goal)
    if _clip == "startled_run":
        if t == -WARMUP: actor.set_assignment(_clip)
    elif Actor._TASK.ACTIONS.has(_clip):
        if t == 6:
            actor.set_assignment(_clip)
            if _clip == "fairy_bottle":
                actor._field.fairy.camera = actor.get_viewport().get_camera_3d()
        if t == take.frames - 24: actor.set_assignment("")
        if _clip == "confirm" and t == 55: actor._field.kit.clicked(true)
    # Run the regular lid curves once in slow motion and once at full speed.
    actor._blink = INF
    if _clip == "blink" and t >= 12 and t < 36:
        actor._blink = actor._age + DT - .158 * (t - 12) / 24.
    elif _clip == "blink" and t >= 55 and t < 65:
        actor._blink = actor._age + DT - DT * (t - 55)
    elif _clip == "idle" and t >= 101 and t < 111:
        actor._blink = actor._age + DT - DT * (t - 101)
    actor.set_interest(point)
    actor.pose(pace, action, DT, false, -1., _clip == "fall" and t >= 8 and t < 83)
    if _clip == "asymmetric": _brows(t)
    if _clip == "wink":
        var left := smoothstep(21.,30.,t) * (1. - smoothstep(36.,51.,t))
        var right := smoothstep(68.,77.,t) * (1. - smoothstep(83.,98.,t))
        if actor._courier:
            actor._courier.look(Vector2(left, right), .8, _gaze(), Vector2(right, left) * .66)
        elif actor._agent_surface:
            var face = actor._agent_surface
            face.expression(Vector3(left, right, .0), actor._daily.expression.x, face._face.w)
    if _clip == "smile" and _messenger and actor._agent_surface:
        var face = actor._agent_surface
        face.expression(actor._resident_lids, actor._daily.expression.x, face._face.w)
    if _borrowed_pencil and actor._remote < .54:
        actor._part.Pencil.hide()


# Keep the gaze from the live eye solver when testing a wink or brow lift.
# Its blend weights already account for the head following a moving target.
func _gaze() -> Vector2:
    var face := actor._courier.face
    return Vector2(
        face.get_blend_shape_value(Actor.Courier.RIGHT) - face.get_blend_shape_value(Actor.Courier.LEFT),
        face.get_blend_shape_value(Actor.Courier.UP) - face.get_blend_shape_value(Actor.Courier.DOWN))


func _brows(t: int) -> void:
    var first := smoothstep(12.,30.,t) * (1. - smoothstep(44.,62.,t))
    var second := smoothstep(62.,85.,t) * (1. - smoothstep(97.,116.,t))
    if actor._courier:
        actor._courier.look(Vector2.ZERO, .0, _gaze(), Vector2(first, second))
    else:
        for i in 2:
            var lift := .017 * (first if i else second)
            var brow := actor._rig_sides[i].brow
            brow.position += Vector3(.0, lift, -.4 * lift)
        if _messenger and actor.has_method("_expression"):
            actor.call("_expression", .0)


func joints() -> Dictionary:
    if not is_instance_valid(actor): return {}
    var points := {"Head": actor.head_center(), "Neck": actor._part.Head.global_position}
    for key in Actor.Courier.JOINTS:
        if key != &"Head":
            points[String(key)] = actor._part[key].global_position
    points.TargetL = actor._model.to_global(actor._gait.feet[0].target)
    points.TargetR = actor._model.to_global(actor._gait.feet[1].target)
    return points


func focus(part: String) -> Vector3:
    if not is_instance_valid(actor): return Vector3.ZERO
    var mesh := actor._part
    match part:
        "head": return actor.head_center()
        "face", "eyes", "mouth":
            var eyes: Vector3
            var mouth: Vector3
            if actor._courier:
                # Eye and lip centres in Kitt's head space.
                eyes = mesh.Head.to_global(Vector3(.0,.143,.195))
                mouth = mesh.Head.to_global(Vector3(.0,.045,.205))
            else:
                var head: Node3D = _messenger if _messenger else mesh.Head
                eyes = head.get_node("EyeL").global_position.lerp(head.get_node("EyeR").global_position, .5)
                var lips: MeshInstance3D = head.get_node("Smile" if head.has_node("Smile") else "Beak")
                mouth = lips.to_global(lips.get_aabb().get_center())
            if part == "eyes": return eyes
            if part == "mouth": return mouth
            return eyes.lerp(mouth, .36)
        "hands": return focus("hand_l").lerp(focus("hand_r"), .5)
        "feet": return focus("foot_l").lerp(focus("foot_r"), .5)
        "hand_l", "hand_r":
            return actor._model.to_global(actor._palms[0 if part == "hand_l" else 1])
        "foot_l", "foot_r":
            return mesh[&"FootL" if part == "foot_l" else &"FootR"].global_position
    if actor._knockout > .0: return actor.pick_bounds().get_center()
    var height := actor.pick_height()
    return actor.to_global(Vector3.UP * height * .5)
