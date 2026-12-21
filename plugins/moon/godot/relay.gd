extends Node3D
## A short, symmetric transfer for enclosed spaces. Stay at the saved spot
## and keep the player's view axis, even in a furnished corner.
signal finished
const Kit := preload("res://plugins/external/moon/kit.gd")
const HALF := .72
var elapsed := 0.
var _stage
var _arrival: Callable
var _rate := 1.
var _pilot: Transform3D
var _camera: Transform3D
var _pad: Node3D
var _beam := ShaderMaterial.new()
var _screen := MeshInstance3D.new()
var _lamp := OmniLight3D.new()


func _ready() -> void:
    hide()
    _pad = Kit.relay_pad()
    add_child(_pad)
    _lamp.light_color = Color("65dcff")
    _lamp.omni_range = 2.8
    _lamp.light_specular = .4
    add_child(_lamp)
    _beam.shader = preload("res://plugins/external/moon/relay.gdshader")
    _beam.render_priority = 124
    _screen.mesh = QuadMesh.new()
    _screen.material_override = _beam
    _screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(_screen)


func warm_graphics() -> void:
    # Submit the transparent pipeline under the same startup curtain.
    _beam.set_shader_parameter("phase",.4)
    show()


func start(app, land: Callable) -> void:
    elapsed = 0.
    _stage = app.stage
    _arrival = land
    _rate = GameConfig.number("world.animation","travel_speed",1.,.5,3.)
    _stage.stand(true)
    _stage.velocity = Vector2.ZERO
    _stage.player.set_interest()
    _stage.travel_director = self
    if app.feeds.nested: app.monitors.workspace.refresh_dock()
    _capture()
    _stage.sound.cue("pickup")
    show()
    advance(0.)


func _capture() -> void:
    _pilot = _stage.player.transform
    _camera = _stage.camera.transform
    _pad.position = _pilot.origin+Vector3.UP*.042
    _lamp.position = _pilot.origin+Vector3.UP*.55


func _restore() -> void:
    _stage.player.transform = _pilot
    _stage.camera.transform = _camera


func advance(delta: float) -> void:
    elapsed += minf(delta,.075)*_rate
    if _arrival.is_valid() and elapsed>=HALF:
        _restore()
        _arrival.call()
        _arrival = Callable()
        _capture()
        _stage.sound.cue("success")
    if elapsed>=2.*HALF:
        _restore()
        _stage.travel_director = null
        _stage.snap_view()
        hide()
        _stage = null
        finished.emit()
        return

    var phase := 1.-absf(1.-elapsed/HALF)
    var glow := smoothstep(.02,.72,phase)
    var rise := smoothstep(.25,.94,phase)
    _pad.scale = Vector3.ONE*maxf(.001,smoothstep(.0,.31,phase))
    _pad.rotation.y = elapsed*1.3
    _lamp.light_energy = glow*1.68
    _stage.player.position = _pilot.origin+Vector3.UP*(.042*glow+.44*rise)
    var eye: Camera3D = _stage.camera
    var subject := _pilot.origin+Vector3.UP*(.94+.28*rise)
    var axis := _camera.basis.z
    var look := Transform3D(_camera.basis,subject+axis*minf(_stage.distance,5.9))
    eye.transform = _camera.interpolate_with(look,smoothstep(0.,.87,phase))
    _screen.transform = eye.transform.translated_local(Vector3.FORWARD)
    var size := eye.get_viewport().get_visible_rect().size
    var origin := eye.unproject_position(_pilot.origin)/size
    var crown := eye.unproject_position(_pilot.origin+Vector3.UP*2.4)/size
    _beam.set_shader_parameter("anchor",Vector3(origin.x,origin.y,maxf(.09,origin.y-crown.y)))
    _beam.set_shader_parameter("phase",phase)
    _beam.set_shader_parameter("clock",elapsed)
    _stage.light.focus(_stage.distance,false,false)
    _stage._occlusion(delta)
