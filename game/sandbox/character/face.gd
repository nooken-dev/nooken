extends Node3D
## The courier's face, looking down local +Z. Horizontal sections are in
## millimetres: elevation, half width, front edge and back of the skull.
const SECTIONS := [
    [-168,  0,  74,  74], [-166, 17,  88,  54], [-159, 35, 101,  32],
    [-149, 56, 113,   3], [-137, 77, 121, -25], [-122, 96, 128, -53],
    [-113,106, 131, -67], [-104,114, 133, -78], [ -96,120, 134, -86],
    [ -85,128, 135, -96], [ -77,132, 137,-103], [ -73,134, 138,-106],
    [ -69,136, 139,-109], [ -66,137, 140,-111], [ -62,138, 141,-114],
    [ -56,140, 142,-117], [ -47,142, 143,-121], [ -32,144, 145,-127],
    [ -16,145, 146,-131], [   0,146, 147,-135], [  23,145, 147,-138],
    [  45,143, 145,-137], [  68,136, 140,-131], [  85,128, 132,-124],
    [ 103,114, 118,-111], [ 121, 97, 101, -96], [ 137, 76,  80, -78],
    [ 149, 55,  57, -60], [ 157, 31,  33, -38], [ 160,  0,  -2,  -2],
]
const SIDES := 64
const BLINKS := [2.48, 5.62, 9.15, 12.93]

var _skin := ShaderMaterial.new()
var _time := 0.
var _idle := 0.
var _pose := Vector4.ZERO


func _init() -> void:
    _skin.shader = preload("res://sandbox/character/face.gdshader")
    var ink := ShaderMaterial.new()
    ink.shader = preload("res://sandbox/character/ink.gdshader")
    _skin.next_pass = ink
    var face := MeshInstance3D.new()
    face.name = "Portrait"
    face.mesh = _sculpt()
    face.material_override = _skin
    add_child(face)


func _sculpt() -> ArrayMesh:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in SECTIONS.size():
        var section: Array = SECTIONS[i]
        var y := float(section[0])
        for j in SIDES:
            # Denser samples at the bridge and tip of the nose.
            var angle := TAU * j / SIDES
            angle -= .58 * sin(angle)
            var front := cos(angle)
            # Use the same point at each pole so indexing joins the cap.
            var x := float(section[1]) * sin(angle) if section[1] > 0 else 0.
            var z := lerpf(section[3], section[2], .5 + .5 * front)
            if front > 0. and section[1] > 0:
                z += 32. * front * (1. - front * front) * exp(-pow(y / 73., 2.))
                # Round cheeks, shallow eye sockets, lips and a button nose.
                z += _volume(absf(x) - 78., y + 61., 39., 29.) * 4.7
                z -= _volume(absf(x) - 62., y + 13., 35., 30.) * 2.6
                z += _volume(x, y + 103., 34., 15.) * 2.5
                z += _volume(x, y + 47., 13., 31.) * 8.
                z += _volume(x, y + 66., 15., 10.) * 17.
            surface.add_vertex(Vector3(x, y, z) * .001)
    for i in SECTIONS.size() - 1:
        for j in SIDES:
            var a := i * SIDES + j
            var b := i * SIDES + (j + 1) % SIDES
            if i > 0:
                surface.add_index(a)
                surface.add_index(a + SIDES)
                surface.add_index(b)
            if i < SECTIONS.size() - 2:
                surface.add_index(b)
                surface.add_index(a + SIDES)
                surface.add_index(b + SIDES)
    surface.generate_normals()
    return surface.commit()


func _volume(x: float, y: float, width: float, height: float) -> float:
    return exp(-pow(x / width, 2.) - pow(y / height, 2.))


func animate(delta: float, speed: float, reduced_motion: bool) -> void:
    if speed >= .05:
        _idle = 0.
    elif not reduced_motion:
        _idle = fmod(_idle + delta, 14.)
    if reduced_motion:
        _time = 0.
        _pose = Vector4.ZERO
        _skin.set_shader_parameter("expression", _pose)
        return
    _time = fmod(_time + delta, 14.)
    # The gaze leads the two little head turns in the idle cycle.
    var look := smoothstep(3.27, 3.52, _idle) - smoothstep(4.93, 5.42, _idle)
    look -= smoothstep(9.33, 9.6, _idle) - smoothstep(10.94, 11.32, _idle)
    # Let the cheeks follow the glance and settle a beat after the eyes.
    var smile := smoothstep(3.55, 4.25, _idle) - smoothstep(4.91, 5.68, _idle)
    smile += .8 * (smoothstep(9.58, 10.3, _idle) - smoothstep(10.95, 11.74, _idle))
    var down := 0.
    for start in BLINKS:
        var t: float = _time - start
        down += smoothstep(0., .065, t) - smoothstep(.083, .191, t)
    # Ease back to the walking expression if movement interrupts a glance.
    _pose.x = move_toward(_pose.x, look * 4., delta * 27.)
    _pose.y = move_toward(_pose.y, 2. * smoothstep(.1, 4.8, speed), delta * 13.)
    _pose.z = down
    _pose.w = move_toward(_pose.w, smile, delta * 3.6)
    _skin.set_shader_parameter("expression", _pose)
