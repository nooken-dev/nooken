extends SceneTree
## No scene or second rendering loop. The bridge lives on its owning thread.
func _initialize():
    if OS.get_name() != "Linux" or OS.get_environment("NOOKEN_SERVE") != "1" or DisplayServer.get_name() != "headless":
        quit(2)
        return
    var bridge = ClassDB.instantiate("IslandBridge")
    var inbox := preload("res://desktop/agent_inbox.gd").new()
    var status: int = bridge.serve_presenter(inbox)
    inbox.close_inbox()
    quit(status)
