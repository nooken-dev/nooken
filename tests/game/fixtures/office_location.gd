extends RefCounted

const Provider := preload("res://plugins/host/location/provider.gd")
const PLUGIN := "nooken.office"
const RECEPTION := "@waterfront_reception"
const STUDIO := "@waterfront_studio"


static func kind() -> String:
    return Provider.place_id(PLUGIN, "office")


static func destination() -> String:
    return Provider.default_id(kind())


static func floor(template: String) -> String:
    return template + "~" + destination()


static func furnishing(id: String, template := RECEPTION, instance := "") -> String:
    var area: String = template + "~" + (instance if instance else destination())
    return area.sha256_text().left(24) + "_" + id
