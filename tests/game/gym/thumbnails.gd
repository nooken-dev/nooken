extends Node
## One reusable offscreen stage. Only render the cards on the current page.
## Results are bounded and never hold a scene alive after it leaves the page.
const Studio := preload("studio.gd")
const LIMIT := 84

var _stage := Studio.new()
var _cache := {}
var _jobs: Array[Dictionary] = []
var _mounted := ""
var _busy := false


func _ready() -> void:
    add_child(_stage)
    _stage.size = Vector2i(288, 260)
    _stage.setup(true)
    _stage.lens = 76.


func clear_page() -> void:
    _jobs.clear()


func request(target: TextureRect, item: Dictionary, prop: bool, style: int,
        framing: String, clip: String, tick: int, angle := Vector2(-9., 6.)) -> void:
    var subject := "%s|%s|%s" % [prop, item.id, style]
    var key := "%s|%s|%s|%d|%s" % [subject, framing, clip, tick, angle]
    if _cache.has(key):
        target.texture = _cache[key]
        return
    _jobs.append({"target": weakref(target), "item": item, "key": key, "subject": subject,
        "prop": prop, "style": style, "focus": framing, "clip": clip, "tick": tick, "angle": angle})
    if not _busy:
        _busy = true
        _fill.call_deferred()


func _fill() -> void:
    while not _jobs.is_empty():
        var job: Dictionary = _jobs.pop_front()
        if not job.target.get_ref(): continue
        _stage.framing = job.focus
        _stage.orbit = job.angle
        _stage.magnification = .98 if job.focus == "body" else 1.
        if job.subject != _mounted:
            _stage.mount(job.item, job.prop, job.style)
            _mounted = job.subject
        if not _stage.model: continue
        _stage.sample(job.clip, job.tick)
        _stage.render_target_update_mode = SubViewport.UPDATE_ONCE
        await RenderingServer.frame_post_draw
        if not is_inside_tree(): return
        var result := _stage.get_texture().get_image()
        if not result: continue
        result.generate_mipmaps()
        if _cache.size() >= LIMIT: _cache.erase(_cache.keys()[0])
        var texture := ImageTexture.create_from_image(result)
        _cache[job.key] = texture
        var target: TextureRect = job.target.get_ref()
        if target: target.texture = texture
    _busy = false
