extends RefCounted
## Clip a clear bubble and radio earpieces onto the head joint. The
## player's chosen face, hair, hat and outfit remain the ones in the save.
const Parts := preload("res://plugins/external/moon/solids.gd")
const Kit := preload("res://plugins/external/moon/kit.gd")
static var _shell: ArrayMesh
static var _visor: SphereMesh


static func equip(player) -> void:
    var shell := helmet()
    if not player.attach_accessory(&"LunarHelmet",&"Head",shell,true): shell.free()


static func helmet() -> MeshInstance3D:
    if not _shell: _make_shell()
    var shell := MeshInstance3D.new()
    shell.name = "Helmet"
    shell.mesh = _shell
    shell.material_override = Kit._paint(0)
    var dome := MeshInstance3D.new()
    dome.position.y = .32
    dome.mesh = _visor
    dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var glass := ShaderMaterial.new()
    glass.shader = preload("res://plugins/external/moon/visor.gdshader")
    dome.material_override = glass
    shell.add_child(dome)
    return shell


static func _make_shell() -> void:
    var parts := Parts.new()
    parts.spin(Vector3.ZERO,[.39,-.126,.46,-.09,.47,-.04,.45,-.01,.38,.003],0,32)
    parts.spin(Vector3.ZERO,[.43,-.10,.47,-.08,.47,-.06],1,32)
    for side in [-1.,1.]:
        var axis := Basis(Vector3.FORWARD,side*PI*.5)
        var cap := Vector3(.55*side,.27,0.)
        parts.spin(cap,[.14,-.04,.16,0.,.14,.065,.12,.075],0,16,axis)
        parts.spin(cap,[.108,.069,.108,.083,.092,.095],1,16,axis)
        parts.spin(cap,[.05,.086,.05,.102],10,12,axis)
    _shell = parts.finish()
    _visor = SphereMesh.new()
    _visor.radius = .61
    _visor.height = 1.27
    # Build the immutable shell hull once under the startup curtain.
    # A low-poly ellipsoid fits the visor without testing thousands of
    # render vertices when a player brushes past a wall.
    _shell.set_meta(&"clearance_points",_shell.create_convex_shape(true,false).points)
    var fit := SphereMesh.new()
    fit.radius = _visor.radius
    fit.height = _visor.height
    fit.radial_segments = 12
    fit.rings = 7
    _visor.set_meta(&"clearance_points",fit.get_mesh_arrays()[Mesh.ARRAY_VERTEX])
