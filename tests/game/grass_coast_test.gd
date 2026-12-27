extends SceneTree
## Check the imported meadow independently of the offline bake and any save.

const Bay := preload("res://world/scenery/bay.gd")
const Grass := preload("res://world/scenery/grass.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
    _run.call_deferred()


func _check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", label)


func _run() -> void:
    var bay := Bay.new()
    root.add_child(bay)
    bay.setup()
    var coast := bay.grass._coast
    _check(coast.resource_path == "res://world/scenery/grass_coast.res", "Use the baked shoreline")
    _check(coast.get_size() == Grass.FIELD * Grass.PPM and coast.get_format() == Image.FORMAT_R8
        and not coast.has_mipmaps(), "Grass clearance must be one R8 sample per grid point")
    var original := coast.get_data()
    for region in Bay.Region.IDS:
        bay.set_region(region)
        _check(bay.grass._coast == coast and coast.get_data() == _reference(bay),
            "Stale grass coast for %s. Run scripts/scenery/grass_coast.gd" % region)
    _edit(bay, original)
    bay.free()
    print("Grass coast: %d checks, %d failures" % [checks, failures])
    quit(1 if failures else 0)


func _reference(bay: Bay) -> PackedByteArray:
    # Sample the entire grid, including the level pad, using the walking surface.
    var size := Grass.FIELD * Grass.PPM
    var center := Vector2(size) * .5
    var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
    for y in size.y:
        for x in size.x:
            var point := (Vector2(x + .5, y + .5) - center) / Grass.PPM
            var level := clampf(1. + 7. * bay.ground_height(point), 0., 1.)
            image.set_pixel(x, y, Color(level, 0., 0.))
    return image.get_data()


func _edit(bay: Bay, original: PackedByteArray) -> void:
    var other := Grass.new()
    other.setup(bay)
    var texture := bay.grass.paint.get_shader_parameter("clearance") as ImageTexture
    var separate := other.paint.get_shader_parameter("clearance") as ImageTexture
    _check(other._coast == bay.grass._coast and separate != texture, "Only the base image is shared")
    _check(texture.get_image().get_data() == original, "Upload the full shoreline at setup")
    var tiles := ImageTexture.create_from_image(Image.create_empty(Grass.FIELD.x, Grass.FIELD.y, false, Image.FORMAT_R8))
    var chair := {"kind":"chair", "packed":false, "inv":Transform3D.IDENTITY, "box":AABB(Vector3.ZERO, Vector3.ONE)}
    bay.layout(tiles, {"seat":chair})
    _check(bay.grass.paint.get_shader_parameter("paths") == tiles, "Use the live tile mask")
    _check(bay.grass._coast.get_data() == original, "Furniture must leave the shared shoreline intact")
    # The headless dummy renderer does not implement texture updates.
    if DisplayServer.get_name() != "headless":
        _check(texture.get_image().get_pixelv(texture.get_size() / 2).r == 0., "Clear grass under furniture")
        _check(separate.get_image().get_data() == original, "Edits must stay local to this field")
    bay.layout(tiles, {})
    _check(texture.get_image().get_data() == original, "Removing furniture restores every sample")
    other.free()
