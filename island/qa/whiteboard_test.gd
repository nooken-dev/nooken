extends SceneTree
const Editor = preload("res://meeting/whiteboard.gd")
const Paint = preload("res://ui/paint.gd")
const Canvas = preload("res://meeting/whiteboard_canvas.gd")
var editor: Editor
var failures := 0

func _initialize() -> void:
    call_deferred("run")

func check(ok: bool, title: String) -> void:
    if not ok:
        failures += 1
        printerr("FAIL ", title)
    else:
        print("PASS ", title)

func mouse(pos: Vector2, pressed: bool, twice := false) -> void:
    var event := InputEventMouseButton.new()
    event.position = pos
    event.button_index = MOUSE_BUTTON_LEFT
    event.pressed = pressed
    event.double_click = twice
    root.push_input(event, true)

func drag(a: Vector2, b: Vector2, twice := false) -> void:
    var rect := editor._surface.get_global_rect()
    mouse(rect.position + rect.size * a / Editor.Data.EXTENT, true, twice)
    var event := InputEventMouseMotion.new()
    event.button_mask = MOUSE_BUTTON_MASK_LEFT
    event.position = rect.position + rect.size * b / Editor.Data.EXTENT
    root.push_input(event, true)
    mouse(event.position, false)

func key(code: Key, command := false) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = true
    event.ctrl_pressed = command
    root.push_input(event, true)

func click(button: Button) -> void:
    var pos := button.get_global_rect().get_center()
    mouse(pos, true)
    mouse(pos, false)

func run() -> void:
    var seed := [
        {"type":"text", "x":60, "y":42, "w":900, "h":76, "text":"Island ferry · morning route", "size":48},
        {"type":"ellipse", "x":60, "y":187, "text":"Launch", "color":"#127866"},
        {"type":"arrow", "x":420, "y":240, "w":-140, "h":0},
        {"type":"diamond", "x":430, "y":160, "text":"Clear sky?", "color":"#2c6dae"},
        {"type":"arrow", "x":669, "y":240, "w":160, "h":0, "text":"No"},
        {"type":"rect", "x":840, "y":187, "text":"Delay", "color":"#c24648"},
        {"type":"check", "x":60, "y":400, "text":"Check tides", "checked":true},
        {"type":"check", "x":60, "y":465, "text":"Call the captain"},
        {"type":"sticky", "x":840, "y":385, "text":"Meet at the south pier"},
        {"type":"pen", "points":[[62,117],[215,110],[332,113]], "color":"#127866"},
        {"type":"line", "x":60, "y":620, "w":1150, "h":0, "color":"#2c6dae"},
    ]
    check(Editor.validate(JSON.parse_string(JSON.stringify(seed))).is_empty(), "JSON round-trip of all nine types")
    for invalid in [null, [true], [{"type":"sound"}], [{"type":"rect","x":NAN,"y":1}],
            [{"type":"arrow","x":0,"y":0,"w":-1,"h":1}], [{"type":"pen","points":[[0,0],[1]]}],
            [{"type":"text","x":1,"y":1,"size":12.5}], [{"type":"rect","x":1,"y":1,"color":"#eee"}],
            [{"type":"check","x":1,"y":1,"checked":1}], [{"type":"text","x":1,"y":1,"text":"x".repeat(2001)}]]:
        check(not Editor.validate(invalid).is_empty(), "Reject malformed input")
    var display := Canvas.new()
    root.add_child(display)
    display.setup(seed)
    var sheet := Paint.sheet(root, Paint.PAPER, 20, 30, 40, 0)
    Paint.fill(sheet)
    editor = Editor.new()
    editor.setup(seed)
    sheet.add_child(editor)
    for i in 5:
        await process_frame
    check(editor._surface.size.x > 600 and is_equal_approx(editor._surface.size.aspect(), 16.0 / 9), "Fit the editor to the available area")
    seed[0].text = "Change"
    editor.elements()[9].points[0][0] = 999
    check(display.items[0].text == editor.elements()[0].text and editor.elements()[0].text != "Change" and editor.elements()[9].points[0][0] == 62, "Independent display and edit snapshots")
    if "capture" in OS.get_cmdline_user_args():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png("res://../whiteboard.png")
    drag(Vector2(75,493), Vector2(75,493))
    check(editor.elements()[7].get("checked", false), "Tick a task on the fitted board")
    drag(Vector2(915,220), Vector2(975,240))
    check(editor.elements()[5].x == 900, "Move a remote shape")
    key(KEY_Z, true)
    check(editor.elements()[5].x == 840, "Undo a complete drag")
    key(KEY_Y, true)
    check(editor.elements()[5].x == 900, "Redo a complete drag")
    editor.setup([])
    click(editor._tools.arrow)
    drag(Vector2(480,200), Vector2(220,200))
    var items := editor.elements()
    check(items.size() == 1 and items[0].w == -260, "Create a left-pointing arrow")
    drag(Vector2(220,200), Vector2(240,180))
    items = editor.elements()
    check(items.size() == 1 and items[0].h == -20, "Move the arrowhead")
    click(editor._tools.pen)
    drag(Vector2(50,50), Vector2(180,100))
    check(editor.elements().size() == 2 and editor.elements()[1].points.size() == 2, "Draw a stroke")
    click(editor._tools.bullet)
    drag(Vector2(700,300), Vector2(700,300))
    editor._entry.text = "Ferry\nTickets"
    check(editor.elements().size() == 3 and editor.elements()[2].text == "• Ferry\n• Tickets", "Save active bullet list")
    key(KEY_ENTER, true)
    drag(Vector2(780,330), Vector2(780,330), true)
    editor._entry.text = "Updated"
    key(KEY_ENTER, true)
    check(editor.elements().size() == 3 and editor.elements()[2].text == "• Updated", "Double-click to edit text")
    key(KEY_DELETE)
    check(editor.elements().size() == 2, "Delete the selected element")
    click(editor._tools.rect)
    drag(Vector2(890,400), Vector2(690,300))
    click(editor._fill)
    click(editor._swatches["#127866"])
    var shape: Dictionary = editor.elements().back()
    check(shape.type == "rect" and shape.x == 690 and shape.w == 200 and shape.has("fill"), "Draw backwards and apply a light fill")
    click(editor._swatches["#127866"])
    check(not editor.elements().back().has("fill"), "Clear the fill without changing the stroke")
    click(editor._fill)
    click(editor._swatches["#2c6dae"])
    click(editor._actions.plus)
    check(editor.elements().back().get("color") == "#2c6dae" and editor.elements().back().get("size") == 30, "Set ink and font size")
    click(editor._actions.edit)
    editor._entry.text = "Keep this private"
    key(KEY_ESCAPE)
    check(not editor.elements().back().has("text"), "Cancel a draft label")
    click(editor._actions.copy)
    check(editor.elements().size() == 4, "Duplicate a shape")
    drag(Vector2(800,350), Vector2(1500,950))
    check(Editor.Data.box(editor.elements().back()).end == Editor.Data.EXTENT, "Clamp moves to the board edges")
    drag(Vector2(111,76), Vector2(0,0))
    check(editor.elements()[1].points[0] == [0.0, 0.0], "Move a complete stroke without clipping")
    key(KEY_Z, true)
    check(editor.elements()[1].points[0] == [50.0, 50.0], "Pen history retains the original points")
    check(Editor.validate(editor.elements()).is_empty(), "Manual changes pass the remote schema")
    var excessive := []
    excessive.resize(Editor.Data.MAX_ITEMS + 1)
    excessive.fill({"type":"text", "x":0, "y":0})
    check(not Editor.validate(excessive).is_empty(), "Bound element count")
    var long_note := {"type":"sticky", "x":0, "y":0, "text":"S".repeat(2000)}
    excessive.resize(9)
    excessive.fill(long_note)
    check(not Editor.validate(excessive).is_empty(), "Bound total label length")
    var points := []
    points.resize(Editor.Data.MAX_STROKE)
    points.fill([100, 300])
    excessive.fill({"type":"pen", "points":points})
    check(not Editor.validate(excessive).is_empty(), "Bound total stroke complexity")
    print("Whiteboard failures = ", failures)
    quit(1 if failures else 0)
