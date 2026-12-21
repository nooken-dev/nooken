extends SceneTree
## Run in an isolated copy. Default mode uses a fake read-only service and
## a loopback camera, never contacting a printer. Pass -- --live-u1
## to check the first configured U1 with no screenshots or identifying output.
## Pass -- --local-webview to test one dashboard with an isolated loopback
## HTTP fixture instead of intercepting the browser page route.
const App=preload("res://runtime/island.gd")
const Links=preload("res://features/devices/links.gd")
const Reading=preload("res://plugins/external/snapmaker/reading.gd")
const Instrument=preload("res://plugins/external/snapmaker/instrument.gd")
const Poll=preload("res://plugins/external/snapmaker/poll.gd")
const Diagram=preload("res://plugins/external/snapmaker/printer_diagram.gd")
const U=preload("res://ui/paint.gd")
const SNAPMAKER="puffin.snapmaker"
var OUTPUT := ProjectSettings.globalize_path("res://../target/devices").simplify_path()+"/"
const PREVIEW="""<svg xmlns="http://www.w3.org/2000/svg" width="336" height="336" viewBox="0 0 336 336">
<defs>
 <linearGradient id="stem" x1="0" y1="0" x2=".96" y2=".1">
  <stop stop-color="#b38361"/><stop offset=".4" stop-color="#ffedb9"/><stop offset=".78" stop-color="#f1c885"/><stop offset="1" stop-color="#995338"/>
 </linearGradient>
 <radialGradient id="cap" cx=".4" cy=".26" r=".81">
  <stop stop-color="#ffb348"/><stop offset=".54" stop-color="#f8673d"/><stop offset="1" stop-color="#a93129"/>
 </radialGradient>
</defs>
<ellipse fill="#15645a" cx="168" cy="287" rx="100" ry="29"/>
<ellipse fill="#349d7e" cx="168" cy="276" rx="100" ry="29"/>
<path fill="url(#stem)" d="M117 134H218Q210 183 239 239C264 320 77 316 99 240Q119 183 117 134Z"/>
<ellipse fill="#ae6849" cx="168" cy="133" rx="129" ry="52"/>
<path fill="url(#cap)" d="M168 24C94 24 5 119 55 150C101 182 243 182 282 146C319 109 242 24 168 24Z"/>
<ellipse fill="#fff0bf" cx="102" cy="98" rx="26" ry="23"/>
<ellipse fill="#ffebaa" cx="198" cy="64" rx="27" ry="19"/>
<ellipse fill="#ffda91" cx="226" cy="128" rx="22" ry="18"/>
<path fill="#995634" d="M138 224L138 286Q167 296 198 286V224A30 30 0 0 0 138 224Z"/>
<circle fill="#ffcb5f" cx="168" cy="224" r="17"/>
<path stroke="#83411a" stroke-width="4" d="M151 224H185M168 207V241"/>
<circle fill="#ffdc67" cx="186" cy="260" r="5"/>
</svg>"""

class FixtureState extends "res://runtime/state.gd":
    func _setup_info()->Dictionary:
        return {"studio":root.path_join("Studio"),"apps":{"codex":false,"t3":false,"editor":""},
            "printers":[{"name":"Already paired","host":"127.0.0.1:7125"},
                {"name":"Workshop","host":"127.0.0.2:7181"},
                {"name":"Another printer","host":"127.0.0.3:7125"},
                {"name":"Duplicate","host":"127.0.0.3"},
                {"name":"Invalid","host":"invalid.example"}]}

    func prefs(group:String)->Dictionary:
        var result:=super.prefs(group)
        if group=="devices" and not result.has("printers"):
            result.printers=[{"name":"Snapmaker U1","host":"127.0.0.1","type":"moonraker"}]
        return result

class FixtureService extends "res://runtime/services.gd":
    var hosts:=[]
    var answer:Dictionary={}
    var pause:=false
    var pending_reads:Array[Callable]=[]
    func request(job:String,args:Dictionary,complete:Callable,progress:Callable=Callable())->int:
        if job=="printer_suggestions":
            complete.call_deferred({"printers":db.info.printers})
            return 0
        if job!="printer":return super.request(job,args,complete,progress)
        hosts.append(args.host)
        if pause:pending_reads.append(complete)
        else:complete.call_deferred(answer.duplicate(true))
        return hosts.size()

var game
var db
var devices
var printer_status
var actual:=false
var external:=false
var server:TCPServer
var bad:=0
var checked:=0
var page:Dictionary={}
var path:=OUTPUT.path_join("case-%s-%s"%[Time.get_ticks_usec(),randi()])
var fixture:Dictionary={}

func _initialize():
    external="--local-webview" in OS.get_cmdline_user_args()
    actual="--live-u1" in OS.get_cmdline_user_args()
    call_deferred("run")

func check(condition:bool,message:String):
    checked+=1
    if condition:print("PASS ",message)
    else:
        bad+=1
        printerr("FAIL ",message)

func boot():
    game=App.new()
    if not actual:
        game.service.free()
        game.service=FixtureService.new()
        game.db=FixtureState.new()
        if not external: game.feeds.nested=false
    game.qa_path=path
    root.add_child(game)
    await game.started
    for i in 100:
        if not game.service.first_install:break
        await create_timer(.05).timeout
    await create_timer(.62).timeout
    db=game.db
    devices=game.modules.devices
    printer_status=game.plugins.plugin(SNAPMAKER).status

func run():
    DirAccess.make_dir_recursive_absolute(path)
    await boot()
    if actual:await live()
    else:await scenarios()
    print("DEVICE QA: ",checked," checks, ",bad," failures")
    game.quittable=true
    await game.shutdown()
    quit(1 if bad else 0)

func settle():
    await create_timer(.29).timeout
    if DisplayServer.get_name() != "headless": await RenderingServer.frame_post_draw

func capture(tag:String):
    if actual:return
    await settle()
    if DisplayServer.get_name() != "headless": root.get_texture().get_image().save_png(OUTPUT+tag+".png")
    var bounds:=root.get_visible_rect()
    var overflow:=[]
    _bounds(game.ui.overlay,bounds,overflow)
    check(overflow.is_empty(),"Visible controls stay in viewport · "+tag)
    if overflow:print(overflow.slice(0,4))

func _bounds(node:Control,rect:Rect2,overflow:Array):
    if not node.is_visible_in_tree():return
    if not rect.grow(1.).encloses(node.get_global_rect()):
        overflow.append([node.get_class(),node.get_global_rect()])
    if node is ScrollContainer:
        for child in node.get_children():
            if not child is ScrollBar and child is Control and child.size.x>node.size.x+1.:
                overflow.append(["content wider than scroll area",child.size,node.size])
        return
    for kid in node.get_children():
        if kid is Control:_bounds(kid,rect,overflow)

func find_button(key:String)->Button:
    for btn in game.ui.overlay.find_children("*","Button",true,false):
        if btn.is_visible_in_tree() and key in [btn.text,btn.tooltip_text,btn.accessibility_name]: return btn
    return null

func click(key:String):
    await settle()
    var target:=find_button(key)
    check(target!=null,"Find "+key)
    if target:await press(target)

func press(control:Control):
    var target := control
    var parent := control.get_parent()
    while parent:
        if parent is ScrollContainer:
            parent.ensure_control_visible(target)
            target = parent
        parent = parent.get_parent()
    await process_frame
    var p:=control.get_global_rect().get_center()
    var motion:=InputEventMouseMotion.new()
    motion.position=p
    motion.global_position=p
    root.push_input(motion,true)
    await process_frame
    # Send each button tap in one frame, as the shared UI test helper does.
    # A focus restore between press and release otherwise cancels the tap.
    for down in [true,false]:
        var e:=InputEventMouseButton.new()
        e.button_index=MOUSE_BUTTON_LEFT
        e.pressed=down
        e.position=p
        e.global_position=p
        root.push_input(e,true)
        if not down: await process_frame

func fake_reading()->Dictionary:
    var image_path:=path.path_join("preview.png")
    var preview:=Image.new()
    preview.load_svg_from_string(PREVIEW)
    preview.save_png(image_path)
    return {"file":"Toadstool cottage.gcode","state":"printing","progress":.681,
        "seconds":3825.,"layer":582,"layers":811,"speed":1.08,
        "bed":{"temperature":57.4,"target":58.},
        "tools":[{"temperature":37.7,"target":0.},{"temperature":213.9,"target":215.},
                 {"temperature":39.4,"target":0.},{"temperature":26.5,"target":0.}],
        "head":{"position":[168.,114.,150.,1.],"extruder":"extruder1"},
        "filament":{"filament_exist":[true,true,true,true],"filament_type":["PLA","PETG","PLA+","PLA"],
            "filament_color_rgba":["FFF2BFFF","27B4E2FF","2B9686FF","EE5A64FF"],
            "filament_color_multi":[{},{},{},{"colors":["EE5A64","F5B453"]}],
            "extruder_map_table":[1,0,2,3]},
        "model":{"image":image_path,"estimated":5800.,"height":209.,"layer_height":.26,
                 "materials":"PLA;PLA;PLA+;PETG","colours":"#fff2bf;#ff793b;#2b9686;#ac6242"}}

func simulate(data:Dictionary,index:=0):
    var record: Dictionary = db.devices.printers[index]
    printer_status.poll.readings[record.id] = {"host": record.host, "data": data}
    printer_status._received(record.id,data)

func scenarios():
    fixture=fake_reading()
    game.service.answer=fixture
    if not external:game.pages.browser=func(args):page=args
    simulate(fixture)
    await exercise_widget()
    await press(game.ui.phone_btn)
    await click("Island")
    await click("Devices")
    check(game.mode=="devices","Open from phone")
    await capture("devices")
    await check_device_directory()
    check(find_button("View printer camera") != null, "Devices also offers the camera")
    await click("Enlarge slicer preview")
    check(game.mode=="device_preview","Open thumbnail at full size")
    await capture("model")
    game.back()
    await click("Refresh")
    check(game.service.hosts==["127.0.0.1"],"Refresh uses the printer service")
    game.close_all()
    await create_timer(.75).timeout
    var printer:Node3D=game.stage.nodes.u1
    check(not printer.get_node("Dock1").visible and printer.get_node("Dock0").visible,"Active tool leaves the dock")
    check(printer.has_node("Bed/Print") and printer.get_node("Screen").material_override!=null,"Physical layers and printer display")
    game.stage.set_process(false)
    game.set_process(false)
    game.ui.play.visible=false
    game.stage.camera.position=printer.to_global(Vector3(.52,.96,2.24))
    game.stage.camera.look_at(printer.to_global(Vector3(0.,.675,.07)))
    game.stage.light.focus(2.,false)
    await capture("printer-live")
    game.set_process(true)
    game.stage.set_process(true)
    game.stage.snap_view()
    game.use("u1")
    check(game.mode == "device_detail" and devices.selected == devices.links.linked("u1"), "Open the matching physical printer")
    await settle()
    var panel: Control = devices.details.get_parent()
    check(not game.ui.overlay.find_child("DeviceDirectory", true, false) and
        panel.get_global_rect().get_center().is_equal_approx(game.ui.overlay.get_global_rect().get_center()),
        "The physical printer opens one centered panel")
    simulate({"state":"standby","tools":fixture.tools,"bed":fixture.bed,"head":{"extruder":"extruder"}})
    await capture("idle")
    simulate({"error":"Printer unavailable. Check its address and power, then retry."})
    await capture("offline")
    simulate(fixture)
    await click("Edit printer")
    await capture("edit")
    check(devices.details.find_child("ShowPrinter",true,false) != null, "The edit form exposes printer widget settings")
    game.back()
    await exercise_print()
    await pair_printer()
    await network_console()
    validate_inputs()
    await plugin_toggle()

func check_device_directory() -> void:
    var book = devices._book
    var directory: ScrollContainer = devices._directory.scroll
    var field: LineEdit = devices._directory.search
    var first: String = devices.selected
    var wide: bool = book.panel.visible and book.sheet.visible
    if wide:
        check(book.panel.size == book.size and book.panel.position.y == 0 and book.panel.position.x > book.size.x,
            "The two matching sheets sit side by side")
        check(not book.sheet.is_ancestor_of(devices.details) and book.sheet.is_ancestor_of(book.actions) and
            find_button("Manage plugins") == null and find_button("Add dashboard") == null,
            "Pair printer belongs to the directory")
    var rect := directory.get_global_rect()
    field.text = "wat"
    field.text_changed.emit(field.text)
    field.text_submitted.emit(field.text)
    await settle()
    check(game.mode == "devices" and book.panel.visible and devices.details.find_child("WatchStrap",true,false),
        "Search opens the first matching plugin in the details sheet")
    check(wide == book.sheet.visible, "Only compact layouts hide the directory")
    if not wide: game.back()
    await settle()
    check(field.text == "wat" and directory.get_global_rect() == rect, "The directory and search stay in place")
    field.text = ""
    field.text_changed.emit("")
    await settle()
    await press(devices.cards[first].tile)
    check(devices.selected == first and book.panel.visible, "Switch back to the paired printer without leaving Devices")


func exercise_widget():
    var widget: Button = game.ui.widgets._cards.get("printer")
    check(widget != null, "The paired printer is registered in the HUD")
    if not widget: return
    var title := widget.find_child("PrinterWidgetTitle",true,false) as Label
    var camera := widget.find_child("PrinterWidgetCamera",true,false) as Button
    var progress := widget.find_child("PrinterWidgetProgress",true,false) as Label
    var meter := widget.find_child("PrinterWidgetProgressBar",true,false) as ProgressBar
    var state := widget.find_child("PrinterWidgetState",true,false) as Label
    var diagram := widget.find_child("PrinterDiagram",true,false) as Diagram
    var slots := widget.find_child("PrinterWidgetSlots",true,false) as Diagram
    var highlighted := func(index: int) -> bool:
        var paint := slots.reels[index].material as ShaderMaterial
        return paint.get_shader_parameter("accent") != paint.get_shader_parameter("hub")
    check(widget.is_visible_in_tree() and progress.text=="68%" and state.text=="Printing"
        and meter.visible and is_equal_approx(meter.value, .681)
        and "Spool 2 · PETG · #27B4E2 · In use" in widget.tooltip_text,
        "Widget shows progress and keeps the active material in the tooltip")
    var labels := widget.find_children("*","Label",true,false)
    check(not labels.any(func(label:Label):return label.visible and ("Spool" in label.text or "PETG" in label.text)),
        "The printer face uses the four colors without a spool or material label")
    check("Layer 582 of 811" in widget.accessibility_name and fixture.file in widget.tooltip_text,
        "Layer and filename remain available in the printer details")
    check(diagram.is_visible_in_tree() and "Spool 1 · PLA · #FFF2BF" in widget.tooltip_text
        and "Spool 3 · PLA+ · #2B9686" in widget.accessibility_name,
        "The printer illustration includes the other loaded spools")
    await capture("printer-widget")
    var action := camera.get_global_rect()
    check(camera.accessibility_name.contains(title.text) and title.get_global_rect().end.x <= action.position.x
        and absf(title.get_global_rect().get_center().y - action.get_center().y) <= 1.
        and action.end.y <= progress.get_global_rect().position.y,
        "The camera has a named action beside the printer title, above progress")
    check(not state.get_global_rect().intersects(progress.get_global_rect())
        and progress.get_global_rect().end.y <= meter.get_global_rect().position.y
        and meter.get_global_rect().end.y <= slots.get_global_rect().position.y,
        "The progress bar and four spools fit below the status and percentage")
    var spool_face := slots.reels[1].material as ShaderMaterial
    check(slots.reels.size() == 4 and is_equal_approx(slots.reels[1].size.x, slots.reels[1].size.y)
        and spool_face.get_shader_parameter("front_facing") and spool_face.get_shader_parameter("spool_photo") != null
        and highlighted.call(1) and not highlighted.call(0),
        "Four front-facing spool photographs mark the second holder in use")
    check(widget.size.x==game.ui.widgets.actual_width and widget.get_theme_stylebox("normal").expand_margin_top<0
        and diagram.get_global_rect().end.x<=progress.get_global_rect().position.x,
        "The wider widget leaves the cable loops above the surface and clear of the readout")
    check(await turning_spools(diagram)==[1],"Only the feeding spool turns")
    var next := fixture.duplicate(true)
    next.head.extruder = "extruder3"
    simulate(next)
    check(await turning_spools(diagram)==[3],"A tool change moves the animation to the far side")
    check(highlighted.call(3) and not highlighted.call(1) and await turning_spools(slots)==[3],
        "The illustrated spool row highlights and turns the active reel")
    widget.hide()
    check(not diagram.is_processing(),"A hidden widget stops animating")
    widget.show()
    db.settings.reduced_motion = true
    game.apply_settings()
    check(not diagram.is_processing() and not slots.is_processing() and highlighted.call(3)
        and "Spool 4 · PLA" in widget.accessibility_name,
        "Reduce Motion stops the reels and keeps the active color marked")
    db.settings.reduced_motion = false
    game.apply_settings()
    check(diagram.is_processing(),"Turning off Reduce Motion restarts the active spool")
    next.filament.filament_exist[3] = false
    simulate(next)
    check(not diagram.is_processing() and not slots.is_processing() and not highlighted.call(3),
        "An empty holder cannot feed filament")
    next.erase("head")
    simulate(next)
    check(not diagram.is_processing() and "Active spool unavailable" in widget.tooltip_text,"No spinning without a known tool")
    var paused := fixture.duplicate(true)
    paused.state = "paused"
    paused.head.extruder = "extruder3"
    simulate(paused)
    check(state.text=="Paused" and not diagram.is_processing() and highlighted.call(3)
        and "Spool 4 · PLA · #EE5A64 / #F5B453" in widget.tooltip_text,"A tool change updates both colors of the active spool")
    var far_side := diagram.reels[3].material as ShaderMaterial
    var bands: PackedColorArray = far_side.get_shader_parameter("filament")
    check(far_side.get_shader_parameter("bands")==2 and bands[0].to_html(false)=="ee5a64"
        and bands[1].to_html(false)=="f5b453","Both filament colors reach the illustrated reel")
    paused.filament.filament_exist[3] = false
    simulate(paused)
    check("Spool 4 · No filament" in widget.tooltip_text and not "#EE5A64" in widget.tooltip_text,
        "An empty spool clears the previous color")
    var partial := fixture.duplicate(true)
    partial.filament.filament_type[1] = "NONE"
    partial.filament.filament_color_rgba[1] = "FFFFFFFF"
    partial.erase("progress")
    simulate(partial)
    check(not progress.visible and not meter.visible and is_zero_approx(meter.value)
        and "Spool 2 · Slicer PLA · #FFF2BF" in widget.tooltip_text,
        "The widget labels a mapped slicer color and leaves unavailable progress blank")
    partial.filament.extruder_map_table[1] = 1
    simulate(partial)
    check("Spool 2 · Color unavailable" in widget.tooltip_text and "Spool 1 · PLA · #FFF2BF" in widget.tooltip_text,
        "An ambiguous slicer mapping does not guess the loaded color")
    simulate({"state":"standby","filament":fixture.filament})
    await settle()
    check(camera.is_visible_in_tree() and camera.get_global_rect().is_equal_approx(action),
        "The camera stays in the same place between jobs")
    check(state.text=="Ready" and diagram.is_visible_in_tree() and not diagram.is_processing() and not highlighted.call(3)
        and "Spool 2 · PETG · #27B4E2" in widget.tooltip_text,
        "The widget shows loaded spools while the printer is idle")
    simulate({"state":"complete","filament":fixture.filament,"head":fixture.head})
    check(progress.text=="100%" and not diagram.is_processing(),"The last spool stops when the print finishes")
    simulate({"error":"Printer unavailable."})
    check(state.text=="Offline" and not diagram.is_processing() and not highlighted.call(3) and not progress.visible
        and not meter.visible,
        "An offline printer clears old progress and filament")
    simulate(fixture)
    await settle()
    check(game.ui.clock.get_global_rect().position.y > widget.get_global_rect().end.y
        and game.ui.clock.size.x == widget.size.x, "Printer and clock fill the same column without overlapping")
    await exercise_camera(camera)
    await press(widget)
    check(game.mode=="devices" and devices.selected==db.devices.printers[0].id,
        "The printer widget opens the matching device")
    game.close_all()
    await create_timer(.35).timeout

func exercise_camera(button: Button):
    var listener := TCPServer.new()
    var started := listener.listen(0, "127.0.0.1")
    check(started == OK, "Start an isolated U1 camera")
    if started != OK: return
    var record: Dictionary = db.devices.printers[0]
    var original: String = record.host
    record.host = "127.0.0.1:%d" % listener.get_local_port()
    var previous := 0 if U.Palette.dark else 1
    for appearance in [1, 0]:
        game.modules.options.set_theme_index(appearance)
        await settle()
        var theme := "light" if appearance else "dark"
        var ink := button.get_theme_color("font_color")
        for mode in ["normal", "hover", "pressed", "hover_pressed"]:
            var face := button.get_theme_stylebox(mode) as StyleBoxFlat
            var bg := face.bg_color.srgb_to_linear().get_luminance()
            var fg := face.bg_color.blend(ink).srgb_to_linear().get_luminance()
            check((maxf(bg, fg) + .05) / (minf(bg, fg) + .05) >= 3.,
                "Camera icon contrast in %s appearance during %s" % [theme, mode])
        await press(button)
        var viewer = game.ui.overlay.find_child("PrinterCamera",true,false)
        check(viewer != null and game.mode == "printer_camera" and game.args.device == record.id,
            "The camera button opens the paired printer in " + theme)
        if viewer and appearance == 1:
            await camera_frames(listener,viewer)
        game.close_all()
        if viewer:
            check(not viewer.is_processing() and not viewer._pending and not viewer._photo.texture,
                "Closing the camera stops requests and drops the frame in " + theme)
        await settle()
    game.modules.options.set_theme_index(previous)
    listener.stop()
    record.host = original
    await settle()

func camera_frames(listener: TCPServer, viewer):
    var ws := WebSocketPeer.new()
    var http: StreamPeerTCP
    var image := Image.create_empty(320,180,false,Image.FORMAT_RGB8)
    var cached := image.save_jpg_to_buffer()
    image.fill(Color.CORNFLOWER_BLUE)
    var fresh := image.save_jpg_to_buffer()
    var count := 0
    var first_request := 0
    var monitoring := false
    var deadline := Time.get_ticks_msec() + 8000
    while Time.get_ticks_msec() < deadline:
        await process_frame
        if listener.is_connection_available():
            var client := listener.take_connection()
            if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED: ws.accept_stream(client)
            else: http = client
        ws.poll()
        while ws.get_available_packet_count():
            var request: Dictionary = JSON.parse_string(ws.get_packet().get_string_from_utf8())
            monitoring = request.method == "camera.start_monitor" and request.params.domain == "lan"
            ws.send_text(JSON.stringify({"jsonrpc":"2.0","id":request.id,"result":true}))
        if http:
            http.poll()
            if not http.get_available_bytes(): continue
            check(http.get_utf8_string(http.get_available_bytes()).begins_with("GET /server/files/camera/monitor.jpg "),
                "Request a local U1 camera image")
            count += 1
            if count == 1: first_request = Time.get_ticks_msec()
            if count == 3: check(not viewer._photo.texture, "A repeated cached image is never shown as live")
            var body := cached if count < 3 else fresh
            if count == 3: body = fresh.slice(0, fresh.size() - 2)
            var header := "HTTP/1.1 200 OK\r\nContent-Type: image/jpeg\r\nConnection: close\r\nContent-Length: %d\r\n\r\n" % body.size()
            http.put_data(header.to_utf8_buffer() + body)
            http.disconnect_from_host()
            http = null
        if viewer._photo.texture: break
    check(monitoring and viewer._photo.texture and viewer._photo.texture.get_size() == Vector2(320,180),
        "A changed JPEG reaches the camera viewer after an incomplete snapshot")
    check(count >= 4 and Time.get_ticks_msec() - first_request < 2500, "The camera requests several snapshots per second")
    if not viewer._photo.texture: return
    var matte: PanelContainer = viewer._photo.get_parent()
    check(matte.clip_children == CanvasItem.CLIP_CHILDREN_AND_DRAW and
        matte.get_theme_stylebox("panel").corner_radius_top_left == U.px(U.R_CONTROL),
        "Camera pixels stay inside the Paint corners")
    await capture("camera")
    viewer._last_change -= viewer.STALE_MS
    await settle()
    check(not viewer._photo.texture and viewer._retry.visible, "A frozen feed clears the image and offers Retry")
    await capture("camera-stalled")
    await press(viewer._retry)
    check(viewer.is_processing() and not viewer._retry.visible, "Retry reconnects without leaving the camera")

func turning_spools(diagram:Diagram)->Array:
    var angles := diagram.reels.map(func(reel:ColorRect): return reel.material.get_shader_parameter("angle"))
    await process_frame
    await process_frame
    var moving := []
    for i in diagram.reels.size():
        if diagram.reels[i].material.get_shader_parameter("angle")!=angles[i]:moving.append(i)
    return moving

func plugin_toggle():
    var uid: String = devices.links.linked("u1")
    var count: int = game.service.hosts.size()
    var prop: Node3D = game.stage.nodes.u1
    game.use("u1")
    game.service.pause = true
    printer_status.poll.query(uid)
    var pending: Callable = game.service.pending_reads.pop_front()
    check(game.plugins.set_enabled(SNAPMAKER,false).is_empty(),"Disable Snapmaker while a status request is active")
    pending.call(fixture)
    await create_timer(.4).timeout
    check(game.service.hosts.size()==count+1 and not prop.has_meta("snapshot")
        and not prop.has_node("Bed/Print") and devices.links.linked("u1")==uid
        and not game.ui.widgets._cards.has("printer"),
        "Disabling removes the widget, stops polling, restores the prop, and retains its pairing")
    var reel := prop.get_node("Spool3") as MeshInstance3D
    check(reel.visible and reel.get_instance_shader_parameter(&"printer_filament_bands") == 0,
        "Disabling restores the neutral 3D spool")
    check(devices.links.kinds == ["hub"] and game.mode.is_empty(), "Disabling the printer closes its panel")
    game.service.pause = false
    check(game.plugins.set_enabled(SNAPMAKER,true).is_empty(),"Re-enable Snapmaker")
    printer_status=game.plugins.plugin(SNAPMAKER).status
    printer_status.poll.query(uid)
    await create_timer(.35).timeout
    check(printer_status._reading(uid).state=="printing" and prop.has_node("Bed/Print"),"The retained pairing and live display work after re-enable")
    var restored: Control = game.ui.widgets._cards.get("printer")
    check(restored != null and restored.visible, "Re-enabling restores the paired printer widget")

func exercise_print():
    var node:Node3D=game.stage.nodes.u1
    var moving:=fixture.duplicate(true)
    moving.head.position=[-20.,400.,305.]
    moving.head.extruder="extruder3"
    simulate(moving)
    await create_timer(.82).timeout
    var carriage: MeshInstance3D = node.get_node("Carriage")
    var bed: MeshInstance3D = node.get_node("Bed")
    var parked: MeshInstance3D = node.get_node("Dock3")
    var tether: MeshInstance3D = node.get_node("Tube3")
    var corner := bed.position - Vector3(1., 0., 1.) * Instrument.BED_TRAVEL * .5
    check(is_equal_approx(carriage.position.x, corner.x) and is_equal_approx(carriage.position.z, corner.z),
        "Measured positions clamp to the rear-left corner of the PEI sheet")
    check(is_equal_approx(node.get_node("Rails").position.z,carriage.position.z),"The rails follow the carriage")
    check(is_equal_approx(bed.position.y,Instrument.BED_CEILING - Instrument.BED_TRAVEL),"Bed stays above lower chassis")
    var mounted := carriage.get_node_or_null("CarriedToolhead") as MeshInstance3D
    check(mounted and mounted.visible and mounted.mesh == parked.mesh and not parked.visible and node.get_node("Dock1").visible,
        "The selected head moves from its dock onto the carriage")
    var shift: Variant = tether.get_instance_shader_parameter(&"printer_tether_shift")
    check(shift is Vector3 and shift.is_equal_approx(carriage.position - tether.position),
        "The selected head's tether follows the carriage")
    var other:Dictionary=db.objects.u1.duplicate(true)
    other.style=2
    check(not db.change({"put":[other]}),"Restyle the live machine")
    node=game.stage.nodes.u1
    check(node.has_node("Bed/Print") and not node.get_node("Dock3").visible,"A regenerated prop keeps its reading")
    exercise_world_spools(node)
    var paused:=moving.duplicate(true)
    paused.head.position=[137.,116.,170.]
    paused.state="paused"
    paused.file="Mushroom cottage ".repeat(13)+".gcode"
    paused.model.materials="PLA-extended-label;PLA;PLA-extended-label;PLA"
    simulate(paused)
    await capture("paused")
    simulate({"state":"printing","progress":0.,"layer":null,"speed":null,"tools":[],"model":null,"bed":null,"head":null})
    check(not node.has_node("Bed/Print"),"An absent thumbnail never shows the previous print")
    check(node.get_node("Dock3").visible and not node.get_node("Carriage/CarriedToolhead").visible,
        "A reading without a selected tool returns all four heads to their docks")
    await capture("incomplete")
    simulate(fixture)

func exercise_world_spools(node: Node3D) -> void:
    var reels: Array[MeshInstance3D] = []
    for index in 4:
        var reel := node.get_node("Spool%d" % index) as MeshInstance3D
        reels.append(reel)
        var color := Color.html(["fff2bf", "27b4e2", "2b9686", "ee5a64"][index]).srgb_to_linear()
        check(reel.visible and reel.get_instance_shader_parameter(&"printer_filament_band_1")
            == Vector3(color.r, color.g, color.b), "3D spool %d uses its reported color" % (index + 1))
    var gold := Color.html("f5b453").srgb_to_linear()
    check(reels[3].get_instance_shader_parameter(&"printer_filament_bands") == 2
        and reels[3].get_instance_shader_parameter(&"printer_filament_band_2") == Vector3(gold.r, gold.g, gold.b),
        "The 3D winding uses both reported bands")

    var next := fixture.duplicate(true)
    next.head.extruder = "extruder2"
    next.filament.filament_exist[1] = false
    next.filament.filament_type[2] = "NONE"
    next.filament.filament_color_rgba[2] = "FFFFFFFF"
    simulate(next)
    check(reels[0].visible and not reels[1].visible and reels[2].visible and reels[3].visible,
        "Unloading removes only the matching reel and strand")
    check(reels[2].get_instance_shader_parameter(&"printer_filament_bands") == 0,
        "The 3D reel stays neutral when only a slicer color is available")
    next.filament.filament_exist[1] = true
    next.filament.filament_color_rgba[1] = "FF0000FF"
    simulate(next)
    check(reels[1].visible and reels[1].get_instance_shader_parameter(&"printer_filament_band_1") == Vector3.RIGHT,
        "Reloading restores the same reel with the new filament color")

func device_fields() -> Array:
    # The directory can stay open beside the connection form.
    return game.ui.overlay.find_children("*","LineEdit",true,false).filter(
        func(edit:LineEdit): return edit.is_visible_in_tree() and edit.name != "DirectorySearch")

func fields(label:String,address:String):
    var edits:=device_fields()
    check(edits.size()==2,"Name and address fields present")
    if edits.size()!=2:return
    edits[0].text=label
    edits[1].text=address

func pair_printer():
    var first:String=devices.links.linked("u1")
    game.close_all()
    game.open("devices")
    await click("Pair printer")
    check(printer_status._available_printers(db.info.printers).size()==2,"Offer valid, distinct and unpaired slicer presets")
    await click("Use saved printer from slicer")
    var inputs:=device_fields()
    check(inputs[0].text=="Workshop" and inputs[1].text=="127.0.0.2:7181","Populate editable fields from a saved printer")
    await capture("slicer")
    await click("Next saved printer")
    check(inputs[0].text=="Another printer" and inputs[1].text=="127.0.0.3","Cycle saved printers and normalize the default port")
    check(game.service.hosts.size()==1 and db.prefs("devices").printers.size()==1,"Browsing presets never connects to or pairs a printer")
    fields("Workshop","https://public.example/")
    await click("Pair")
    check(game.mode=="device_edit" and db.devices.printers.size()==1,"Reject non-local printer addresses")
    fields("Workshop","127.0.0.1:7125")
    await click("Pair")
    check(game.mode=="device_edit","Prevent duplicate default ports")
    await click("Next saved printer")
    await click("Pair")
    check(game.mode=="devices" and db.devices.printers.size()==2,"Save a second printer")
    check(game.service.hosts==["127.0.0.1","127.0.0.2:7181"],"Pair reads only the new printer")
    await click("Refresh")
    check(game.service.hosts==["127.0.0.1","127.0.0.2:7181","127.0.0.2:7181"],"Manual refresh checks only the selected printer")
    var second:String=devices.selected
    check(second!=first and devices.links.linked("u1")==first,"Adding on the phone preserves the existing world pairing")
    await click("Link object")
    await capture("bindings")
    await click("Replace link")
    check(devices.links.linked("u1")==second,"Choose another printer for a prop")
    await click("Manage links")
    await click("Unlink")
    check(devices.links.linked("u1").is_empty(),"Unlink keeps saved device")
    game.close_all()
    game.use("u1")
    await capture("unlinked")
    var picker: Array[Node] = devices.details.find_children("*", "OptionButton", true, false)
    check(game.mode == "device_detail" and picker.size() == 1, "An unlinked printer offers saved printers in the centered panel")
    if picker: picker[0].select(1)
    await click("Link printer")
    check(devices.links.linked("u1")==second,"Pair directly from a physical printer")
    var result:=fixture.duplicate(true)
    result.state="complete"
    result.progress=1.
    simulate(result,1)
    game.open("devices")
    await click("Snapmaker U1")
    await click("Edit printer")
    await click("Remove")
    await capture("remove")
    check(db.devices.printers.size()==2,"Removal asks for confirmation")
    await click("Remove device")
    check(db.devices.printers.size()==1 and db.devices.printers[0].id==second and devices.links.linked("u1")==second,"Remove a printer without redirecting the paired prop")
    check(printer_status.poll.readings.get(second,{}).get("data",{}).get("state")=="complete","Moved records keep the correct status")
    check(printer_status._reading(second).state=="complete","The retained printer keeps its reading")
    await click("Edit printer")
    fields("Cove printer","127.0.0.3")
    game.service.pause=true
    printer_status.poll.query(second)
    var stale:Callable=game.service.pending_reads.pop_front()
    game.service.pause=false
    await click("Save")
    check(game.service.hosts.back()=="127.0.0.3","Check a new address immediately while an old reading is pending")
    stale.call({"error":"obsolete"})
    await create_timer(.35).timeout
    check(printer_status._reading(second).state=="printing","An edited address ignores a late reading")
    check(db.devices.printers[0].host=="127.0.0.3" and db.devices.printers[0].id==second,"Editing an endpoint retains its ID")
    await click("Edit printer")
    await click("Remove")
    await click("Remove device")
    await capture("empty")
    check(not db.devices.printers and not devices.links.linked("u1"),"Remove the last printer")
    var widget: Control = game.ui.widgets._cards.get("printer")
    check(not widget or not widget.visible, "Removing the last printer hides its widget")
    check(game.stage.nodes.u1.get_node("Screen").material_override==null and not game.stage.nodes.u1.has_node("Bed/Print"),"Remove clears the physical model")
    game.close_all()
    game.use("u1")
    await click("Pair printer")
    fields("Seaside printer","127.0.0.7")
    await click("Pair")
    check(devices.links.linked("u1")==devices.selected,"Adding from an unpaired printer binds it")

func network_console():
    game.close_all()
    var object:Dictionary=db.create("hub","fixture_console",Vector2(.20,2.42))
    var issue:String=db.change({"put":[object]})
    check(issue.is_empty(),"Place a network console using the spatial database")
    if issue:return
    game.use(object.id)
    await capture("console-empty")
    check(not find_button("Add dashboard") and devices.links.save("hub", "", "Weather station", "https://unit.invalid/", "").has("error"),
        "Dashboard creation is unavailable")
    var address:="https://unit.invalid/weather"
    if external:
        server=TCPServer.new()
        var started:=server.listen(0,"127.0.0.1")
        check(started==OK,"Local browser test fixture started on a private ephemeral port")
        if started!=OK:return
        address="http://127.0.0.1:%d/weather"%server.get_local_port()
    var uid: String = db.native.uid()
    db.devices.hubs.append({"id": uid, "type": "dashboard", "name": "Weather station", "url": address})
    game.redraw()
    await click("Link dashboard")
    check(game.mode == "device_detail" and devices.links.linked(object.id) == uid, "An existing dashboard can still link to a console")
    check(game.stage.nodes[object.id].get_node("Screen").material_override!=null,"Persistent link indicator on the console")
    await capture("dashboard")
    game.open("devices")
    await click("Home Assistant")
    check(game.mode=="devices" and devices.details.find_child("OpenHomeAssistant",true,false),
        "Home Assistant exposes its own connection settings in the panel")
    await click("Open Home Assistant")
    check(game.mode=="home_assistant","Open optional Home Assistant integration")
    game.back()
    await click("Weather station")
    await click("Open dashboard")
    # The native browser consumes its launch URL so back navigation cannot
    # duplicate the page. Inspect the actual tab as well as the HTTP request.
    var opened=game.modules.browser.active_tab().get("url","") if external else game.args.get("url","")
    check(game.mode=="browser" and opened==address,"Dashboard opens the configured browser location")
    if external:await local_dashboard(address)
    else:check(page.get("url")==address,"Route handed off without rewriting the address")
    game.back()
    await click("Edit dashboard")
    fields("Tide gauge",address)
    await click("Save")
    var saved:Dictionary=db.prefs("devices")
    check(saved.hubs.size()==1 and saved.hubs[0].name=="Tide gauge" and saved.bindings[object.id]==uid,"Renaming the dashboard persists without breaking its link")
    game.close_all()
    game.use(object.id)
    check(devices.selected==uid,"Reopening a console selects its own dashboard")
    await click("Manage links")
    await click("Unlink")
    check(not devices.links.linked(object.id),"Console unlinked")
    check(game.stage.nodes[object.id].get_node("Screen").material_override==null,"An unlinked console restores its original display")
    await click("Link dashboard")
    await click("Edit dashboard")
    await click("Remove")
    await click("Remove device")
    saved=db.prefs("devices")
    check(not saved.hubs and not saved.bindings[object.id],"Delete a dashboard and its stored link")

func validate_inputs():
    for item in ["10.0.0.4","172.16.1.1","172.31.0.10:80","192.168.0.30:65535","127.0.0.1"]:
        check(not Poll.printer_host(item).is_empty(),"Accept valid private printer input")
    for item in ["172.32.0.0","172.15.1.3","localhost","10.0.0.01","10.0.0.256","0.0.0.0","203.0.113.1","10.0.0.1:0","127.0.0.1:65536","127.0.0.1:2:3","user@127.0.0.1"]:
        check(Poll.printer_host(item).is_empty(),"Reject invalid printer input")
    for item in ["http://localhost:8123/energy","https://console.home.lan/","http://[::1]:8088/view","https://my-plant.local/soil%20sensor"]:
        check(not Links.dashboard(item).is_empty(),"Accept dashboard address")
    for item in ["file:///abc","ftp://example.org","http://","http://localhost:65536","http:///example","https://host@localhost","https://bad label/","https://-label","https://a.b/secret=123","https://a.b/%3Fkey","https://a.b/#token","https://a.b/%0aheader"]:
        check(Links.dashboard(item).is_empty(),"Reject unsafe dashboard input")

func local_dashboard(address:String):
    var browser=game.modules.browser
    var delivered:=false
    var loaded:=false
    var peers:=[]
    var deadline:=Time.get_ticks_msec()+7000
    while Time.get_ticks_msec()<deadline:
        if server.is_connection_available():peers.append(server.take_connection())
        for peer in peers.duplicate():
            peer.poll()
            if peer.get_status()!=StreamPeerTCP.STATUS_CONNECTED or peer.get_available_bytes()<1:continue
            var line:String=peer.get_utf8_string(peer.get_available_bytes())
            if line.begins_with("GET /weather "):delivered=true
            var body:="<title>Bay test sensor</title>"
            var response:="HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\nContent-Length: %d\r\n\r\n"%body.length()
            peer.put_data((response+body).to_utf8_buffer())
            peer.disconnect_from_host()
            peers.erase(peer)
        browser.command("status")
        var active:Dictionary=browser.active_tab()
        if active.get("title")=="Bay test sensor" and active.get("url")==address and not active.get("loading"):
            loaded=true
            break
        await create_timer(.04).timeout
    server.stop()
    check(delivered and loaded,"The embedded WebView2 loaded the loopback dashboard")

func live():
    var known:Dictionary={}
    var suggestions := []
    game.service.request("printer_suggestions",{},func(result): suggestions.assign(result.get("printers",[])))
    for _frame in 100:
        if suggestions: break
        await create_timer(.05).timeout
    for printer in suggestions:
        if "snapmaker u1" in printer.name.to_lower() and Poll.printer_host(printer.host):
            known=printer.duplicate(true)
            known.id=db.native.uid()
            break
    check(not known.is_empty(),"Local U1 already paired in slicer preferences")
    if not known:return
    # Only the already-configured printer, isolated in this disposable profile.
    db.devices.printers=[known]
    db.devices.bindings={"u1":known.id}
    game.use("u1")
    printer_status.poll.query(known.id)
    for i in 250:
        if printer_status.poll.readings.has(known.id):break
        await create_timer(.05).timeout
    var data:Dictionary=printer_status.poll.readings.get(known.id,{}).get("data",{})
    check(not data.is_empty() and not data.has("error"),"Read-only status received from configured machine")
    if not data or data.has("error"):return
    var s:Reading=printer_status._reading(known.id)
    check(s.tools.size()==4 and s.bed.get("temperature")!=null,"Tool and bed readings received")
    var filament: Dictionary = data.get("filament", {}) if data.get("filament") is Dictionary else {}
    check(filament.get("filament_exist", []).size()==4 and filament.get("filament_color_rgba", []).size()==4,
        "U1 reports the state and color of all four filament slots")
    check(devices.selected==known.id and game.mode=="devices","Live selection reached the device page")
    await create_timer(.78).timeout
    var printer_node:Node3D=game.stage.nodes.u1
    check(printer_node.get_node("Screen").material_override!=null,"Current state reached the in-world display")
    if s.working() and s.position.is_finite():
        check(absf(printer_node.get_node("Carriage").position.x) <= Instrument.BED_TRAVEL * .5 + .001,
            "Measured carriage position within its rails")
    if s.preview and s.has_job():
        check(printer_node.has_node("Bed/Print") and find_button("Enlarge slicer preview")!=null,"Live thumbnail produced a relief and an inspectable preview")
    var overflow:=[]
    _bounds(game.ui.overlay,root.get_visible_rect(),overflow)
    check(overflow.is_empty(),"Live page fits the viewport")
