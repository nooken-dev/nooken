extends RefCounted
## The default features every playable character must support. A package whose
## character fails any of them is refused at install with the full list, so a
## plugin can never quietly switch off the headset, the camera, seats or carrying.

## The crew's own scale. A plugin's "scale" multiplies it.
const CREW_SCALE := .841
## Hip height of every rig in model units. Assets checks the joint is there.
const HIP := .437

## Kitt, the default character, measured in game: height in metres, and head
## height and shoulder width as shares of that height.
const KITT := {"height": 1.74, "head": .527, "shoulders": .191}
## Height as a multiple of Kitt's. A character marked "child" uses the lower band.
const ADULT_HEIGHT := Vector2(.8, 1.15)
const CHILD_HEIGHT := Vector2(.55, .9)
## Head and shoulder shares as multiples of Kitt's.
const HEAD_SHARE := Vector2(.4, 1.6)
const SHOULDER_SHARE := Vector2(.6, 1.6)

## Each feature, the plain-English name the player sees, and the rule.
const FEATURES := [
    ["headset", "VR headset and hats", "Give Head a visible mesh from 0.08 to 0.9 metres wide."],
    ["camera", "Camera framing and name tag", "Keep the character's height, head, shoulders and eyes within the size band."],
    ["seats", "Sitting at desks and on seats", "Keep the hips from 0.2 to 1 metre above the ground at its scale."],
    ["walk", "Walking and standing", "Let each foot's mesh reach within 0.06 of the ground so the soles land."],
    ["carry", "Carrying and holding items", "Give each arm at least 0.1 metres of reach and keep the hands off the ground."],
]


## Check a playable character's imported scene at its manifest scale.
## Returns the features it fails, each as "Feature: what to change". Empty means it conforms.
static func character(scene: Node3D, scale: float, name := "This character", child := false) -> Array[String]:
    var failures: Array[String] = []
    var size := CREW_SCALE * scale
    var head := _box(scene, "Head", false)
    if not head.has_surface() or not _within(head.size.x * size, .08, .9):
        failures.append(_failure("headset"))
    var top := 0.
    for node: Node in scene.find_children("*", "MeshInstance3D", true, false):
        top = maxf(top, _model_box(scene, node as MeshInstance3D).end.y)
    for problem in _proportions(scene, top, size, name, child):
        failures.append("%s. %s" % [_failure("camera").get_slice(".", 0), problem])
    if not _within(HIP * size, .2, 1.):
        failures.append(_failure("seats"))
    for side in ["L", "R"]:
        var foot := _box(scene, "Foot" + side, true)
        if not foot.has_surface() or foot.position.y > .06:
            failures.append(_failure("walk"))
            break
    for side in ["L", "R"]:
        var forearm := _part(scene, "Forearm" + side)
        var hand := _part(scene, "Hand" + side)
        var reach := (forearm.position.length() + hand.position.length()) * size if forearm and hand else 0.
        if reach < .1 or not hand or _origin(scene, hand).y < .05:
            failures.append(_failure("carry"))
            break
    return failures


## Height, head, shoulders and eyes against Kitt. The camera, name tag, seats
## and headset all follow from these, so they must stay in a band around Kitt.
static func _proportions(scene: Node3D, top: float, size: float, name: String, child: bool) -> Array[String]:
    var problems: Array[String] = []
    if top <= 0.: return ["%s has no visible body." % name]
    var band := CHILD_HEIGHT if child else ADULT_HEIGHT
    var height := top * size / KITT.height
    if not _within(height, band.x, band.y):
        problems.append("%s is %.2f× Kitt's height; %s characters must be %s–%s×." % [
            name, height, "child" if child else "playable", _number(band.x), _number(band.y)])
    var head := _box(scene, "Head", false)
    var share := head.size.y / top / KITT.head
    if not _within(share, HEAD_SHARE.x, HEAD_SHARE.y):
        problems.append("%s's head is %.2f× Kitt's share of its height; keep it %s–%s×." % [
            name, share, _number(HEAD_SHARE.x), _number(HEAD_SHARE.y)])
    var left := _part(scene, "ArmL")
    var right := _part(scene, "ArmR")
    share = (_origin(scene, left).distance_to(_origin(scene, right)) / top / KITT.shoulders) if left and right else 0.
    if not _within(share, SHOULDER_SHARE.x, SHOULDER_SHARE.y):
        problems.append("%s's shoulders are %.2f× as wide as Kitt's for its height; keep them %s–%s×." % [
            name, share, _number(SHOULDER_SHARE.x), _number(SHOULDER_SHARE.y)])
    for side in ["L", "R"]:
        var eye := _part(scene, "Eye" + side)
        var y := _origin(scene, eye).y if eye else -1.
        if not head.has_surface() or y < head.position.y or y > head.end.y:
            problems.append("%s's eyes must sit inside its head." % name)
            break
    return problems


static func _number(value: float) -> String:
    return String.num(value, 2)


## The install message for a character that fails, listing every missing feature.
static func refusal(name: String, failures: Array[String]) -> String:
    return "%s can’t be played because it doesn’t support: %s" % [name, "; ".join(failures)]


static func _failure(id: String) -> String:
    for feature: Array in FEATURES:
        if feature[0] == id: return "%s. %s" % [feature[1], feature[2]]
    return id


static func _within(value: float, low: float, high: float) -> bool:
    return is_finite(value) and value >= low and value <= high


static func _part(scene: Node3D, part: String) -> Node3D:
    return scene.find_child(part, true, false) as Node3D


## The box of one part's own meshes in model space. With `children`, include the
## meshes of non-rig nodes below it too.
static func _box(scene: Node3D, part: String, children: bool) -> AABB:
    var node := _part(scene, part)
    var box := AABB()
    if not node: return box
    var meshes: Array[MeshInstance3D] = []
    if node is MeshInstance3D: meshes.append(node)
    for child: Node in (node.find_children("*", "MeshInstance3D", true, false) if children else node.get_children()):
        if child is MeshInstance3D and not child.name in _RIG_NAMES: meshes.append(child)
    for i in meshes.size():
        var mesh_box := _model_box(scene, meshes[i])
        box = mesh_box if i == 0 else box.merge(mesh_box)
    return box


const _RIG_NAMES := ["Root", "Body", "Head", "Phone", "ArmL", "ForearmL", "HandL", "ArmR", "ForearmR", "HandR",
    "ThighL", "CalfL", "FootL", "ThighR", "CalfR", "FootR", "EyeL", "LashL", "BrowL", "EyeR", "LashR", "BrowR"]


static func _model_box(scene: Node3D, mesh: MeshInstance3D) -> AABB:
    return _to_model(scene, mesh) * mesh.get_aabb()


static func _origin(scene: Node3D, node: Node3D) -> Vector3:
    return _to_model(scene, node).origin


static func _to_model(scene: Node3D, node: Node) -> Transform3D:
    var transform := Transform3D.IDENTITY
    var at: Node = node
    while at and at != scene:
        if at is Node3D: transform = (at as Node3D).transform * transform
        at = at.get_parent()
    return transform


## Text and the surface it sits on. A skin may recolour both, but menus,
## Settings and the dock must stay readable.
## Dark mode draws "ink" on selected items, not on panels, so its pairs differ.
const READABLE := {
    "shared": [["text_primary", "dialog_surface"], ["heading", "dialog_surface"]],
    "light": [["ink", "paper"], ["pine_text", "paper"], ["button_disabled_text", "button_disabled_background"]],
    "dark": [["pine_text", "paper"], ["button_disabled_text", "button_disabled_background"]]}
## The lowest contrast allowed between text and its surface (WCAG large text).
const MIN_CONTRAST := 3.


## Check a skin's colour tables. Returns a plain-English refusal, or empty.
static func skin(colors: Dictionary) -> String:
    var problems: Array[String] = []
    for mode: String in ["shared", "light", "dark"]:
        var table: Dictionary = colors.get(mode, {})
        var shared: Dictionary = colors.get("shared", {})
        for pair: Array in READABLE[mode] + (READABLE.shared if mode != "shared" else []):
            var text: Variant = table.get(pair[0], shared.get(pair[0]))
            var surface: Variant = table.get(pair[1], shared.get(pair[1]))
            if text is String and Color(text).a < .9:
                problems.append("%s text is see-through" % pair[0])
            if text is String and surface is String and contrast(Color(text), Color(surface)) < MIN_CONTRAST:
                problems.append("%s on %s is too faint to read" % [pair[0], pair[1]])
    if problems.is_empty(): return ""
    var unique: Array[String] = []
    for problem in problems:
        if problem not in unique: unique.append(problem)
    return "This skin would make menus hard to read: %s. Keep text at least %d:1 against its background." % ["; ".join(unique), int(MIN_CONTRAST)]


static func contrast(a: Color, b: Color) -> float:
    var high := maxf(_luminance(a), _luminance(b))
    var low := minf(_luminance(a), _luminance(b))
    return (high + .05) / (low + .05)


static func _luminance(color: Color) -> float:
    var linear := color.srgb_to_linear()
    return .2126 * linear.r + .7152 * linear.g + .0722 * linear.b
