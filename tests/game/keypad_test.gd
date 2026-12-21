extends SceneTree
## Desk keypad regression suite. Runs in an isolated island. Only the optional
## --native test opens WebView2, against a local, synthetic HTTP fixture.
const App = preload("res://runtime/island.gd")
const Layout = preload("res://features/keypad/layout.gd")
const Kit = preload("res://features/keypad/kit.gd")
var OUT:=ProjectSettings.globalize_path("res://../target/keypad").simplify_path()+"/"
var game
var pad
var path := OUT.path_join("case-%s-%s" % [Time.get_ticks_usec(), randi()])
var checked := 0
var bad := 0
var desk_id := ""
var calls := []
var server := TCPServer.new()
var native := "--native" in OS.get_cmdline_user_args()
var base := "https://example.invalid/"

func _initialize() -> void:
    call_deferred("run")

func check(condition: bool, message: String) -> void:
    checked += 1
    if condition:
        print("PASS ", message)
    else:
        bad += 1
        printerr("FAIL ", message)

func run() -> void:
    DirAccess.make_dir_recursive_absolute(path)
    game = App.new()
    game.qa_path = path
    root.add_child(game)
    await game.started
    for i in 160:
        if not game.service.first_install:
            break
        await create_timer(0.04).timeout
    await create_timer(0.64).timeout
    pad = game.modules.keypad
    for item in game.db.objects.values():
        if item.kind == "keypad" and item.get("computer", "") == "shore":
            desk_id = item.id
    if native:
        check(server.listen(0, "127.0.0.1") == OK, "Synthetic browser fixture on loopback")
        base = "http://127.0.0.1:%d/" % server.get_local_port()
    await scenarios()
    if server.is_listening():
        server.stop()
    print("KEYPAD QA: ", checked, " checks, ", bad, " failures")
    game.quittable = true
    await game.shutdown()
    quit(1 if bad else 0)

func settle() -> void:
    await create_timer(0.22).timeout
    await RenderingServer.frame_post_draw

func wait_for_trip() -> void:
    var deadline := Time.get_ticks_msec()+7500
    while (game.busy or game.stage.footpath.active) and Time.get_ticks_msec()<deadline:
        await process_frame
    await settle()

func capture(tag: String) -> void:
    await settle()
    root.get_texture().get_image().save_png(OUT + tag + ".png")
    var overflow := []
    bounds(game.ui.overlay, root.get_visible_rect(), overflow)
    check(overflow.is_empty(), "Controls fit · " + tag)
    if overflow:
        print(overflow.slice(0, 6))

func bounds(c: Control, area: Rect2, overflow: Array) -> void:
    if not c.is_visible_in_tree():
        return
    if not area.grow(1.0).encloses(c.get_global_rect()):
        overflow.append([c.get_class(), c.get_global_rect()])
    if c is ScrollContainer or c is TextEdit:
        return
    for child in c.get_children():
        if child is Control:
            bounds(child, area, overflow)

func button(key: String) -> Button:
    for btn in game.ui.overlay.find_children("*", "Button", true, false):
        if btn.is_visible_in_tree() and (btn.text == key or btn.tooltip_text == key):
            return btn
    return null

func click(key: String) -> void:
    await process_frame
    var target := button(key)
    check(target != null, "Find " + key)
    if target:
        await hit(target.get_global_rect().get_center())

func press(p: Vector2, down: bool, twice := false) -> void:
    var event := InputEventMouseButton.new()
    event.button_index = MOUSE_BUTTON_LEFT
    event.pressed = down
    event.position = p
    event.global_position = p
    event.double_click = twice
    root.push_input(event, true)

func hit(p: Vector2, double := false) -> void:
    motion(p)
    await process_frame
    press(p, true, double)
    await process_frame
    press(p, false)
    await process_frame

func motion(p: Vector2, delta := Vector2.ZERO, mask := 0) -> void:
    var event := InputEventMouseMotion.new()
    event.position = p
    event.global_position = p
    event.relative = delta
    event.button_mask = mask
    root.push_input(event, true)

func drag(start: Vector2, end: Vector2) -> void:
    motion(start)
    await process_frame
    press(start, true)
    await process_frame
    motion(start + Vector2(0, 22), Vector2(0, 22), MOUSE_BUTTON_MASK_LEFT)
    await process_frame
    motion(end, end - start - Vector2(0, 22), MOUSE_BUTTON_MASK_LEFT)
    await process_frame
    press(end, false)
    await process_frame

func key(code: Key, ctrl := false, shift := false, alt := false, text := "") -> void:
    for down in [true, false]:
        var event := InputEventKey.new()
        event.keycode = code
        event.pressed = down
        event.ctrl_pressed = ctrl
        event.shift_pressed = shift
        event.alt_pressed = alt
        if text:
            event.unicode = text.unicode_at(0)
        root.push_input(event, true)
        await process_frame


func center(index: int) -> Vector2:
    return pad.switches[index].get_global_rect().get_center()

func field(line: LineEdit, value: String) -> void:
    line.grab_focus()
    line.text = value
    line.text_changed.emit(value)

func type_area(area: TextEdit, text: String) -> void:
    area.select_all()
    area.insert_text_at_caret(text)
    await process_frame
    await process_frame

func _layout() -> Array:
    return Layout.bank(game.db.projects.studio)

func _choose(which: String) -> void:
    var label: String = Layout.default_label(pad.keys[pad.selected].action)
    await click("Change · " + label)
    check(pad.inspector.page == "actions", "Choose an action from the key editor")
    if which == "web":
        await capture("actions")
    await click("Resume other" if which == "corner" else Layout.default_label(which))
    check(pad.keys[pad.selected].action == which, "Select " + which)

func scenarios() -> void:
    var db = game.db
    var studio = game.work_corners()
    check(desk_id != "" and game.stage.nodes.has(desk_id), "Visible keypad on the seed desk")
    check(not pad.trigger(-1) and not pad.trigger(9), "Ignore invalid shortcut numbers")
    check(_layout().size() == 9 and _layout()[4].action == "board", "Default nine key layout")
    var caps: MultiMesh = game.stage.nodes[desk_id].get_node("Caps").multimesh
    check(caps.instance_count == 9 and caps.get_instance_custom_data(6).a == 6.0, "Nine individually stamped physical keys")
    var origin := caps.get_instance_transform(7).origin
    await key(KEY_0, false, false, true)
    await capture("pad")
    check(game.mode == "keypad" and not pad.editing and pad.corner == "studio", "Alt+0 opens the active bank")
    # Sample the multimesh at the end of the downstroke. A slow frame
    # while opening Pockets may advance the tween past its entire stroke.
    var depths := []
    var action := InputEventKey.new()
    action.keycode = KEY_8
    action.pressed = true
    root.push_input(action, true)
    var model: Node = game.stage.nodes[desk_id].get_node("Caps")
    if model.has_meta("spring_7"):
        var spring: Tween = model.get_meta("spring_7")
        spring.step_finished.connect(func(step):
            if step == 0:
                depths.append(caps.get_instance_transform(7).origin.y))
    await process_frame
    var release := InputEventKey.new()
    release.keycode = KEY_8
    release.pressed = false
    root.push_input(release, true)
    await create_timer(0.41).timeout
    check(game.mode == "bag", "Numeric keys perform the matching action")
    check(depths.size() == 1 and depths[0] < origin.y - 0.012, "Matching 3D cap physically depresses")
    check(caps.get_instance_transform(7).origin.is_equal_approx(origin), "Spring returns to rest")
    game.back()
    await settle()
    await hit(center(4))
    check(game.mode == "board", "Pointer opens project notes in one tap")
    game.back()
    await settle()
    await click("Edit keys")
    await capture("edit")
    check(pad.editing and not pad.dirty(), "Edits are staged separately")
    await drag(center(7), center(8))
    check(pad.keys[7].action == "find" and pad.keys[8].action == "bag", "Pointer drag rearranges physical slots")
    check(pad.dirty() and _layout()[7].action == "bag", "Drag has not changed any live key")
    await click("Swap")
    await hit(center(7))
    check(pad.keys[7].action == "bag" and pad.keys[8].action == "find", "Two-tap swap for keyboard and touch")
    await hit(center(0))
    check(pad.selected == 0, "Click key to edit")
    await _choose("web")
    var inspector = pad.inspector
    await type_area(inspector.fields.addresses, "file:///local/secret\nhttps://valid.example/")
    await click("Save keys")
    check(pad.editing and _layout()[0].action == "resume", "Blocked link stops the entire layout save")
    await type_area(inspector.fields.addresses, base + "studio\n" + base + "research")
    field(inspector.fields.label, "Research")
    if game.feeds.nested:await click("Tile with Mousepad")
    await click("Lilac keycap")
    await click("Bookmark icon")
    check(pad.keys[0].hue == 2 and pad.keys[0].icon == "bookmark" and pad.keys[0].get("paired",false)==game.feeds.nested,
        "Independent tint, engraving and platform app tiling")
    await capture("web")
    await hit(center(1))
    await _choose("draft")
    await type_area(inspector.fields.body, "Summarize the research notes. Hold changes for review.")
    field(inspector.fields.label, "Brief")
    await click("Rose keycap")
    await capture("draft")
    await hit(center(2))
    await _choose("item")
    await click("Files")
    await capture("files")
    field(inspector.fields.search, db.title("gift_snap"))
    await process_frame
    check(inspector.matches.size() == 1 and inspector.matches.front().id == "gift_snap", "Find a real photo in the item picker")
    await key(KEY_ENTER)
    check(pad.keys[2].get("target") == "gift_snap", "Press Enter to pin the filtered result")
    check(pad.keys[2].icon == "camera" and pad.keys[2].label == "South pier", "A photo key defaults to the matching pictogram and filename stem")
    await capture("photo-selection")
    await hit(center(6))
    await _choose("visit")
    await capture("visit")
    var found := false
    for row in inspector.matches:
        if row.id == "writing":
            await click(row.name + "\n" + row.detail)
            found = true
            break
    check(found and pad.keys[6].get("target") == "writing", "Visit a particular indoor computer")
    await hit(center(5))
    await _choose("corner")
    await capture("corner")
    field(inspector.fields.search, db.projects.paper.name)
    await key(KEY_ENTER)
    check(pad.keys[5].get("target") == "paper", "Pick a specific work corner")
    await hit(center(0))
    await key(KEY_S, true)
    await capture("saved")
    check(not pad.editing and not pad.dirty() and _layout()[0].get("addresses") == base + "studio\n" + base + "research", "Ctrl+S commits all nine linked keys")
    check(_layout()[1].get("body", "").begins_with("Summarize") and _layout()[2].get("target") == "gift_snap", "Draft and stable item identifier persisted")
    var restored := Layout.bank(db.prefs("projects").studio)
    check(restored == _layout(), "Layout survives round trip through the Rust store")
    check(caps.get_instance_custom_data(0).a == float(Layout.ICONS.find("bookmark")), "Saved stamp refreshed immediately on the tabletop")
    check(_layout()[0].hue == 2 and Layout.bank(db.projects.paper)[0].action == "resume", "Different corners have independent assignments")
    if _layout()[0].action != "web":
        return
    await interruption()
    await behavior()
    await model()

func interruption() -> void:
    await click("Edit keys")
    await settle()
    await hit(center(3))
    field(pad.inspector.fields.label, "Unfinished")
    game.open("projects")
    await process_frame
    check(pad.dirty(), "Keep an unfinished layout on navigation")
    game.back()
    await settle()
    await click("Edit draft")
    await settle()
    check(pad.editing and pad.keys[3].label == "Unfinished" and _layout()[3].label == Layout.default_label("codex"), "Reopen staged edits without mutating live keys")
    await click("Cancel")
    await capture("cancel")
    await click("Keep editing")
    check(pad.editing and pad.dirty(), "Keep editing from discard confirmation")
    await click("Cancel")
    await click("Discard changes")
    await capture("revert")
    check(not pad.editing and not pad.dirty() and pad.keys[3].label == Layout.default_label("codex"), "Discard restores the last saved keymap")

func behavior() -> void:
    var db = game.db
    var studio = game.work_corners()
    var actions = pad.actions
    game.close_all()
    await settle()
    game.use("shore_keys")
    await settle()
    check(game.mode == "customize", "Regular keyboard still opens keycap mixing")
    await click("Desk keys")
    await settle()
    check(game.mode == "keypad" and not pad.keys.is_empty() and pad.keys[0].label == "Research", "Regular keyboard reads the same work corner layout")
    game.close_all()
    var issue: String = db.transfer("gift_snap", "shore_stick")
    check(not issue and db.parent("gift_snap") == "shore_stick", "Move the assigned photograph into a USB drive")
    await key(KEY_3, false, false, true)
    await settle()
    check(game.mode == "photo" and game.args.get("id") == "gift_snap", "Alt+3 follows the photograph into its new container")
    game.close_all()
    var shelf := Layout.fresh("item")
    shelf.target = "bookcase"
    game.equip("gift_letter")
    check(actions.run("studio", shelf) and game.mode == "storage", "Open a saved storage prop")
    check(db.objects.gift_letter.holder == "bag" and db.hand == "gift_letter", "Opening a saved shelf never transfers the held file")
    game.equip("")
    var lamp: Dictionary = db.objects.shore_light.duplicate(true)
    shelf.target = "shore_light"
    check(actions.run("studio", shelf) and game.mode == "item" and db.objects.shore_light == lamp, "Real-world linked props open for inspection without switching")
    game.close_all()
    shelf.target = "photo_press"
    check(actions.run("studio", shelf) and game.mode == "machine", "Open the actual print studio appliance")
    game.close_all()
    shelf.target = "gift_table"
    check(actions.run("studio", shelf) and game.mode == "table", "A CSV assignment opens Tables")
    await settle()
    game.close_all()
    shelf.target = "gift_tape"
    check(actions.run("studio", shelf) and game.mode == "item", "A loose VHS must be inserted first")
    game.close_all()
    if native:
        var media = game.modules.media
        check(not db.transfer("gift_tape", "telly"), "Insert the bound tape into the TV")
        check(actions.run("studio", shelf) and game.mode == "cinema" and media.device == "telly", "The saved tape key opens its actual TV")
        var deadline := Time.get_ticks_msec() + 6500
        while Time.get_ticks_msec() < deadline:
            if media.ready() and media.frame_count >= 2:
                break
            if media.player.get("state") == "error":
                break
            await create_timer(0.03).timeout
        if not media.ready() or media.frame_count < 2:
            print("Playback state ", media.player.get("state"), " · ", media.frame_count, " frames · ", media.player.get("error", ""))
        check(media.source == "gift_tape" and media.ready() and media.frame_count >= 2, "Decode the bound island movie using the native player")
        media.stop()
        game.close_all()
    shelf.target = "vanished"
    check(not actions.run("studio", shelf) and game.mode == "", "Removed item fails without a fallback action")
    var malformed := {"desk_keys": [{"action": "shell", "path": "unknown"}, {"action": "editor", "hue": -9, "icon": "invalid"}]}
    var repaired := Layout.bank(malformed)
    check(repaired[0] == Layout.fresh("resume") and repaired[1].icon == "terminal" and repaired[1].hue == 0, "Invalid saved rows cannot add unsupported actions or icons")
    check(not actions.run("studio", {"action": "shell"}) and game.mode == "", "Reject unknown commands before invoking the host")
    var web := Layout.fresh("web")
    for address in ["", "file:///report", "javascript:alert(1)", "https://", "https://a:b@example.invalid", "https://a%40b.invalid", "https://bad host", "http://a:0", "https://[::1]bad", "https://example.invalid\\secret", "data:text/html,bad", "http://bad:90000", "https://a\nhttps://b\nhttps://c\nhttps://d\nhttps://e"]:
        web.addresses = address
        check(not actions.validate(web).is_empty(), "Reject unsafe or incomplete Web set " + str(address.length()))
    web.addresses = "https://example.invalid/new?q=a#ref\nhttp://[::1]:8030/local"
    check(not actions.validate(web), "Allow standard HTTP(S) and local IPv6 addresses")
    var draft := Layout.fresh("draft")
    draft.body = "x".repeat(4097)
    check(not actions.validate(draft).is_empty(), "Bound prompt templates")
    game.service.chats.keep_draft("studio", "An earlier thought.")
    var expected := "An earlier thought.\n\nSummarize the research notes. Hold changes for review."
    var before: int = game.service.running_id
    await key(KEY_2, false, false, true)
    await settle()
    check(game.mode == "codex" and game.modules.prompt.field.text == expected, "Template preserves existing draft text")
    check(game.service.chats.current("studio").get("draft") == expected and game.service.running_id == before, "No Codex turn was submitted")
    game.close_all()
    check(pad.trigger(1) and game.modules.prompt.field.text == expected, "Repeated tap does not duplicate an appended draft")
    game.close_all()
    var apps: Dictionary = db.info.apps.duplicate(true)
    db.info.apps.t3 = true
    db.info.apps.editor = "Test editor"
    actions.launch = func(which): calls.append([which, db.active])
    check(actions.run("studio", Layout.fresh("t3")) and actions.run("studio", Layout.fresh("native")), "Both desktop actions route through the same studio bridge")
    check(calls == [["t3", "studio"], ["editor", "studio"]], "Only fixed launcher identifiers reached the captured host")
    db.info.apps.t3 = false
    check(actions.run("studio", Layout.fresh("t3")) and calls.size() == 3 and calls.back() == ["t3","studio"], "The T3 picker remains accessible without an installation")
    db.info.apps = apps
    db.projects.paper.resume = {"page": "codex"}
    await key(KEY_6, false, false, true)
    await settle()
    check(db.active == "paper" and game.mode == "codex", "Resume the chosen corner’s saved view")
    game.close_all()
    game.use(desk_id)
    await settle()
    check(pad.corner == "studio" and pad.keys[0].icon == "bookmark", "The physical keypad remains paired with its computer")
    await hit(center(6))
    await wait_for_trip()
    check(db.active == "paper" and db.area == db.objects.writing.area and game.mode == "", "Travel to the selected indoor workstation")
    game.use("writing_pad")
    await settle()
    check(pad.corner == "paper" and pad.keys[0].action == "resume", "Arriving at the other station shows its own shortcuts")
    var desk := Layout.fresh("visit")
    desk.target = "shore_desk"
    check(actions.run("paper", desk), "Visit a saved desk from another work corner")
    await wait_for_trip()
    check(db.area == db.objects.shore.area and db.active == "studio", "Desk travel follows its connected computer")
    await extreme_layout()
    if native:
        await live_browser()
    else:
        var previous: Callable = game.pages.browser
        calls = []
        game.pages.browser = func(params): calls.append([params.url, params.get("paired",false)])
        actions.navigate = func(url, fresh): calls.append([url, fresh])
        check(pad.trigger(0) and calls == [[base + "studio", false], [base + "research", true]], "Web set opens both links in order")
        game.close_all()
        game.pages.browser = previous

func live_browser() -> void:
    var browser = game.modules.browser
    await key(KEY_1, false, false, true)
    var peers := []
    var delivered := {}
    var deadline := Time.get_ticks_msec() + 9000
    while Time.get_ticks_msec() < deadline:
        if server.is_connection_available():
            peers.append(server.take_connection())
        for peer in peers.duplicate():
            peer.poll()
            if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or peer.get_available_bytes() < 1:
                continue
            var request: String = peer.get_utf8_string(peer.get_available_bytes())
            var route := request.get_slice(" ", 1)
            delivered[route] = true
            var title := "Research" if route == "/research" else "Studio"
            var body := "<title>%s</title><h1>Local desk</h1>" % title
            var response := "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\nContent-Length: %d\r\n\r\n" % body.length()
            peer.put_data((response + body).to_utf8_buffer())
            peer.disconnect_from_host()
            peers.erase(peer)
        browser.command("status")
        if delivered.has("/research") and delivered.has("/studio") and browser.active_tab().get("title", "") == "Research":
            break
        await create_timer(0.027).timeout
    check(delivered.has("/research") and delivered.has("/studio"), "WebView2 loaded both requested local documents")
    check(game.mode == "browser" and browser.state.tabs.size() == 2 and browser.active_tab().get("title") == "Research", "The last tab is live and selected")
    check(not game.pages.has("editor") and not browser.split_pane.is_visible_in_tree(),"A legacy split setting opens just the browser on Windows")
    game.close_all()
    game.open("keypad", {"edit": true})
    await settle()
    await click("From open tabs")
    await process_frame
    check(pad.inspector.page == "tabs" and pad.inspector.matches.size() == 2, "Read tab choices from this corner alone")
    await key(KEY_ENTER)
    check(pad.actions.urls(pad.keys[0]).size() == 3, "An explicit selection adds just one tab to a Web set")
    await click("Cancel")
    await click("Discard changes")
    game.close_all()

func model() -> void:
    game.close_all()
    await settle()
    var prop: Node3D = game.stage.nodes[desk_id]
    game.set_process(false)
    game.set_physics_process(false)
    game.stage.set_process(false)
    game.stage.set_physics_process(false)
    game.stage.player.hide()
    game.ui.visible = false
    game.stage.camera.position = prop.to_global(Vector3(0.29, 0.62, 0.54))
    game.stage.camera.look_at(prop.to_global(Vector3(0, 0.07, 0)))
    await capture("desk")
    game.stage.camera.position = prop.to_global(Vector3(0.46, 1.46, 1.85))
    game.stage.camera.look_at(prop.to_global(Vector3(0.88, 0.19, -0.24)))
    await capture("wide")

func extreme_layout() -> void:
    var long_name := "Wide seaside research and correspondence · ".repeat(15)
    var before: String = game.db.projects.studio.name
    game.db.projects.studio.name = long_name
    game.open("keypad", {"id": desk_id, "edit": true})
    await settle()
    field(pad.inspector.fields.label, "W".repeat(22))
    await key(KEY_9, false, false, false, "9")
    check(pad.selected == 0 and game.mode == "keypad", "Typing in the editor does not run a shortcut")
    await capture("long")
    await click("Undo changes to this key")
    check(not pad.dirty(), "Revert an individual key without discarding the whole bank")
    await click("Reset key")
    check(pad.keys[0].action == "resume" and pad.dirty(), "Reset one switch to its original action")
    await _choose("clear")
    await capture("free")
    await click("Cancel")
    await click("Discard changes")
    game.db.projects.studio.name = before
    game.close_all()
