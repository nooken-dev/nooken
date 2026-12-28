extends "res://qa/ui_test.gd"
## Install a location as an ordinary community package without sensitive access.
const Provider := preload("res://plugins/host/location/provider.gd")
const ID := "example.field-office"
const LOCATION := "field-office"


func _package(path: String, destination: String) -> void:
    var zip := ZIPPacker.new()
    zip.open(path)
    zip.start_file("plugin.json")
    zip.write_file(JSON.stringify({"id": ID, "name": "Field Office", "version": "1.0.0",
        "api": 1, "min_game_version": "0.1.0-beta", "locations": ["locations/rooms.json"]}).to_utf8_buffer())
    zip.close_file()
    zip.start_file("locations/rooms.json")
    zip.write_file(JSON.stringify({"id": LOCATION, "name": "Field Office", "environment": "waterfront",
        "entrance": "lower", "floors": [
            {"id": "lower", "name": "Lower", "size": [16, 12], "spawn": [0, 7], "elevator_to": destination,
                "furnishings": [{"id": "desk", "kind": "office_desk", "position": [1, 0, 2]}]},
            {"id": "upper", "name": "Upper", "size": [16, 12], "spawn": [0, 7]},
        ]}).to_utf8_buffer())
    zip.close_file()
    zip.close()


func exercise() -> void:
    await boot()
    var path: String = db.root.path_join("field-office.zip")
    _package(path, "missing")
    check(not game.plugins.install_package(path).is_empty(), "Reject an elevator link outside the package floors")
    _package(path, "upper")
    var problem: String = game.plugins.install_package(path)
    check(problem.is_empty(), "Install a location from an ordinary ZIP. " + problem)
    problem = game.plugins.set_enabled(ID, true)
    check(problem.is_empty(), "Enable the package. " + problem)
    var kind := Provider.place_id(ID, LOCATION)
    var instance := Provider.default_id(kind)
    if failures:
        await done()
        return
    var plugin: Dictionary = game.plugins.list_plugins().filter(func(entry): return entry.id == ID).front()
    check(plugin.active and not plugin.bundled and plugin.permissions.is_empty(), "Active location requests no sensitive permissions")
    await game.locations.choose(instance)
    var floor: String = game.locations.instance_area(instance, "@waterfront_lower")
    var desk := floor.sha256_text().left(24) + "_desk"
    check(db.area == floor and db.objects.has(desk), "Visit a saved room with editable furniture")
    game.busy = true
    check(not game.plugins.set_enabled(ID, false).is_empty() and game.plugins.plugin(ID) != null,
        "Keep the location active during a transition")
    game.busy = false
    check(game.plugins.set_enabled(ID, false).is_empty() and game.locations.current() == "island",
        "Disabling returns to the island")
    check(db.objects.has(desk) and game.locations.destination(instance).is_empty(), "Keep the floor and hide its destination")
    await done()
