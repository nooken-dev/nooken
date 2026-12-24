extends RefCounted
## Original geometry for the isolated asset-viewer examples.

const MODEL := "Harbor step.obj"
const TOOLPATH := "Harbor rings.gcode"
const JOBS := {"model":"model", "toolpath":"print_toolpath"}
const FILES := {"model":MODEL, "toolpath":TOOLPATH}
const REPORT_FOLDERS := {"model":"Preview/Models", "toolpath":"Preview/Prints"}
const MAX_GEOMETRY_BYTES := 64 * 1024
const OUTLINE := [
    Vector2(-18, -10), Vector2(13, -10), Vector2(18, -5),
    Vector2(13, 11), Vector2(-13, 11), Vector2(-18, 6),
]


static func deliver(game: Node, viewer: String, source: String) -> Dictionary:
    if not FILES.has(viewer): return {}
    var model := viewer == "model"
    var name: String = FILES[viewer]
    var path := source.path_join(name)
    if DirAccess.make_dir_recursive_absolute(source) != OK: return {}
    var file := FileAccess.open(path, FileAccess.WRITE)
    if not file: return {}
    file.store_string(_mesh() if model else _toolpath())
    file.close()
    game.service.queue_import(PackedStringArray([path]), game.db.UNNUMBERED_POCKETS)
    for attempt in 200:
        for item: Dictionary in game.db.inside(game.db.UNNUMBERED_POCKETS):
            if item.get("filename") == name and item.get("kind") == "model": return item
        await game.get_tree().create_timer(.05).timeout
    return {}


static func bake(game: Node, viewer: String, source: String) -> Dictionary:
    var item := await deliver(game, viewer, source)
    if item.is_empty(): return {}
    var results := []
    var job: String = JOBS[viewer]
    var id: int = game.service.request(job, {"asset":item.asset}, func(data: Dictionary): results.append(data))
    for attempt in 200:
        if not results.is_empty(): break
        await game.get_tree().create_timer(.05).timeout
    if results.is_empty():
        if id: game.service.cancel(id)
        return {}
    var report: Dictionary = results.front()
    if report.has("error"): return {}
    var model := viewer == "model"
    var suffix := ".positions" if model else ".lines"
    var folder: String = game.db.root.path_join(REPORT_FOLDERS[viewer])
    var geometry := _bounded_read(folder.path_join(item.asset + suffix))
    var expected := int(report.get("triangles", 0)) * (72 if report.get("normals", false) else 36) \
        if model else int(report.get("shown", 0)) * 24
    if geometry.is_empty() or geometry.size() != expected: return {}
    report.erase("geometry")
    var sample := {"item":{"asset":item.asset, "filename":item.filename}, "report":report, "geometry":geometry}
    if model and report.get("miniature", false):
        var miniature := _bounded_read(folder.path_join(item.asset + ".mini"))
        if miniature.is_empty(): return {}
        sample.miniature = miniature
    return sample


static func _bounded_read(path: String) -> PackedByteArray:
    var file := FileAccess.open(path, FileAccess.READ)
    if not file or file.get_length() < 1 or file.get_length() > MAX_GEOMETRY_BYTES: return PackedByteArray()
    return file.get_buffer(file.get_length())


static func _mesh() -> String:
    var output := PackedStringArray(["# Puffin Bay original fixture", "o Harbor_step"])
    # A closed six-sided plinth with a sloped, slightly offset top.
    var rings := [Vector3(0, 1, 0), Vector3(3, 1, 0), Vector3(12, .62, 1.6), Vector3(15, .51, 1.8)]
    for ring: Vector3 in rings:
        for point: Vector2 in OUTLINE:
            output.append("v %.3f %.3f %.3f" % [point.x * ring.y + ring.z, point.y * ring.y, ring.x])
    var sides := OUTLINE.size()
    for i in range(1, sides - 1):
        output.append("f 1 %d %d" % [i + 2, i + 1])
    for layer in rings.size() - 1:
        for i in sides:
            var a := layer * sides + i + 1
            var b := layer * sides + (i + 1) % sides + 1
            output.append("f %d %d %d %d" % [a, b, b + sides, a + sides])
    var top := (rings.size() - 1) * sides + 1
    for i in range(1, sides - 1):
        output.append("f %d %d %d" % [top, top + i, top + i + 1])
    return "\n".join(output) + "\n"


static func _toolpath() -> String:
    var output := PackedStringArray(["; Puffin Bay original viewer fixture", "G90", "M83"])
    # Four inset outlines support both an oblique view and the native Top view.
    for layer in 4:
        var scale := 1.0 - layer * .15
        var first: Vector2 = OUTLINE[0] * scale + Vector2(20, 14)
        output.append("G0 X%.3f Y%.3f Z%.3f" % [first.x, first.y, .25 + layer * 1.5])
        for i in range(1, OUTLINE.size() + 1):
            var point: Vector2 = OUTLINE[i % OUTLINE.size()] * scale + Vector2(20, 14)
            output.append("G1 X%.3f Y%.3f E0.25" % [point.x, point.y])
    return "\n".join(output) + "\n"
