extends RefCounted
## The offline captures own a bare stage, so they must release playback
## themselves. Match the normal island shutdown before unloading the scene.


static func finish(tree: SceneTree, stage, db) -> void:
    await tree.process_frame
    stage.weather.set_process(false)
    for voice in stage.find_children("*", "AudioStreamPlayer", true, false):
        voice.stop()
        voice.stream = null
    await tree.create_timer(.18).timeout
    db.native.media("shutdown", "")
    stage.queue_free()
    await tree.process_frame
