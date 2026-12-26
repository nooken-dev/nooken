extends Node3D
## A rigid brass and enamel pendant that follows the courier’s torso.
const MODEL := preload("res://plugins/external/tailscale/pendant.glb")
const FINISH := preload("res://plugins/external/tailscale/pendant.gdshader")
static var _base: ShaderMaterial
static var _lit: StandardMaterial3D
static var _unlit: StandardMaterial3D
var _network: MeshInstance3D


func _init() -> void:
    name = &"TailscalePendant"
    # Follow the slope of the shirt and leave room for the embroidered pocket.
    position = Vector3(0., .228, .137)
    rotation.x = -.17
    if not _base: _prepare()
    var model := MODEL.instantiate()
    add_child(model)
    var medallion := model.get_node(^"Medallion") as MeshInstance3D
    medallion.material_override = _base
    _network = model.get_node(^"Network") as MeshInstance3D
    connected(false)


func connected(on: bool) -> void:
    _network.material_override = _lit if on else _unlit


static func _prepare() -> void:
    _base = ShaderMaterial.new()
    _base.shader = FINISH
    _lit = _finish(Color("84f4dd"), .18, .32)
    _lit.emission_enabled = true
    _lit.emission = _lit.albedo_color
    _lit.emission_energy_multiplier = .62
    _unlit = _finish(Color("567f78"), .48, .35)


static func _finish(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.metallic = metallic
    material.roughness = roughness
    return material
