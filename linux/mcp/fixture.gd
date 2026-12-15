extends SceneTree
## Test the real island index and main-loop adapter without loading the game,
## opening windows or using the player's saved island.
class Screen extends Node3D:
    const RIM := .038
    var aperture := Vector2(3.2,1.8)
    var id := 0
    var area := "bay"

class Worker:
    var nested := true
    var reports := []
    func info(id: int) -> Dictionary:
        return {"kind":"t3","token":"b".repeat(32),"state":"live"} if id==0 else {}
    func find_window(token: String) -> Dictionary:
        return info(0) if token=="b".repeat(32) else {}
    func external(client: Dictionary, action: String, reported: bool) -> bool:
        if not reported or client!=info(0): return false
        reports.append(action)
        return true

class Stand extends Node3D:
    var workspace
    enum Mode { WALK, PICK, USE, EDIT }
    var screens := {}
    var mode := Mode.WALK
    var selected := 0
    var spatial
    var camera := Camera3D.new()
    func busy(): return false
    func is_focused(): return false
    func altitude(_point): return 0.

var stage := Stand.new()
var monitors := stage
var feeds := Worker.new()
var modules := {"crew":feeds}
var db
var bridge
var initialized := true
var busy := false
var mode := ""
var carry := {"source":""}

func toast(text, _icon): print(text)

func _initialize():
    call_deferred("boot")

func boot():
    var here: String = get_script().resource_path.get_base_dir()
    var scratch := OS.get_environment("PUFFIN_MCP_TEST_ROOT")
    if not scratch.is_absolute_path() or scratch != OS.get_environment("XDG_RUNTIME_DIR"):
        quit(2)
        return
    db = load("res://core/state.gd").new()
    var msg: String = db.setup(scratch.path_join("profile"))
    if msg:
        printerr(msg)
        quit(2)
        return
    root.add_child(stage)
    stage.add_child(stage.camera)
    stage.camera.position = Vector3(0,2,9)
    stage.spatial = stage
    stage.workspace = feeds
    var screen := Screen.new()
    stage.add_child(screen)
    screen.position = Vector3(0,2,0)
    stage.screens[0] = screen
    bridge = load(here.path_join("../../island/desktop/agent_bridge.gd").simplify_path()).new()
    root.add_child(bridge)
    bridge.setup(self)
    screen.hide()
    var hidden_move = bridge._call_tool("puffin_move_screen",{"screen":1,"x":1.,"y":2.,"z":1.})
    if not bridge._scene().screens.is_empty() or not hidden_move.has("error"):
        printerr("Hidden screens must not appear in the world or receive spatial edits")
        quit(2)
        return
    screen.show()
    print("Fixture ready")
    if not bridge.inbox:
        quit(2)
        return
    # Check defense in depth even for a directly written request.
    for args in [{"kind":"usb","x":0,"z":0},{"kind":"flowers","x":INF,"z":1}]:
        if not bridge._call_tool("puffin_place_decor",args).has("error"):
            quit(2)
            return
    for body in [{"status":"unknown"},{"status":"read","screen":1.5},{"status":"tool","screen":1,"text":"invalid"},{"status":"carry","_client":"not an id"},{"status":"read"}]:
        if not bridge._call_tool("puffin_activity",body).has("error"):
            quit(2)
            return
    for i in 300:
        await create_timer(.05).timeout
        if FileAccess.file_exists(scratch.path_join("end")):
            var good: bool = screen.position.is_equal_approx(Vector3(1.,2.,1.)) and db.undo_stack.size() == 1 and db.undo(true,db.area).is_empty()
            good = good and feeds.reports == ["search","carry","command","question","done","idle","edit","done"]
            stage.spatial = null
            quit(0 if good else 1)
            return
    quit(2)
