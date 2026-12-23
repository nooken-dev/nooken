extends Node
## Static prints redraw once on a page/content change. Only a linked app or
## playing movie needs a live texture. Do not keep off-island viewports alive.
const U := preload("res://ui/paint.gd")
const Props := preload("res://world/props.gd")
const Kit := preload("res://plugins/bundled/meetings/kit.gd")
const Board := preload("res://plugins/bundled/meetings/whiteboard_canvas.gd")
const Page := preload("res://plugins/bundled/meetings/page.gd")
const Review := preload("res://plugins/bundled/meetings/review.gd")
const Art := preload("res://plugins/bundled/meetings/artwork.gd")
const Agent := preload("res://plugins/bundled/meetings/agent.gd")
const Share := preload("res://plugins/bundled/meetings/source_access.gd")
const ID := "puffin.meetings"
const MANIFEST := {"id":ID, "name":"Meetings", "version":"1.0.0",
    "description":"Draw on whiteboards, present slides and let connected agents prepare meeting rooms.",
    "permissions":[]}
const LABELS := {"meeting_tv":"Present","whiteboard":"Draw on whiteboard",
    "handout":"Read handout","meeting_banner":"View banner"}
const SOUND_SOURCE := "meeting-tv"

var app
var db
var av := preload("res://plugins/bundled/meetings/av.gd").new()
var exporter := preload("res://plugins/bundled/meetings/export.gd").new()
var review := Review.new()
var uploads := Art.new()
var source_access := Share.new()
var pages := {}
var prints := {}
var _written := {}
var _invitation: Control
var _invited := ""


func activate(game, manager) -> void:
    app = game
    db = game.db
    add_child(av)
    av.setup(app)
    app.service.add_child(exporter)
    exporter.setup(app, _slide_image)
    app.service.add_child(source_access)
    source_access.setup(app)
    review.setup(self)
    manager.register_page(ID, "meeting", review.open)
    manager.register_page(ID, "meetings", review.library)
    manager.register_item_views(ID, "meeting", LABELS, "edit")
    manager.add_hook(ID, &"phone_tools", _phone_entry)
    manager.add_hook(ID, &"panel_shortcut", shortcut)
    manager.add_hook(ID, &"sound_sources", _sound_sources)
    manager.add_hook(ID, &"sound_source_open", _open_sound)
    manager.add_hook(ID, &"sound_source_action", _act_on_sound)
    manager.add_hook(ID, &"agent_tool", _agent_tool)
    manager.add_hook(ID, &"agent_panels", func(): return ["meetings"])
    manager.add_hook(ID, &"agent_source", source_access.resolve)
    if OS.get_name() == "Linux":
        manager.register_page(ID, "meeting_sources", source_access.present)
        manager.add_hook(ID, &"agent_access_controls", source_access.controls)
    app.stage.regenerated.connect(_refresh)
    app.stage.area_changed.connect(_area_changed)
    av.changed.connect(_source_changed)
    _refresh()
    app.build_ui.queue()


func deactivate() -> void:
    app.stage.regenerated.disconnect(_refresh)
    app.stage.area_changed.disconnect(_area_changed)
    av.changed.disconnect(_source_changed)
    av.shutdown()
    exporter.deactivate()
    source_access.deactivate()
    dismiss()
    for id: String in app.stage.nodes:
        if Kit.SCREENS.has(db.objects.get(id, {}).get("kind")):
            Kit.display(app.stage.nodes[id], null)
    app.build_ui.queue()


func draw_plugin_settings(page, parent: Control) -> void:
    var card: VBoxContainer = page.section(parent, "Recordings")
    if app.pages.has("meeting_sources"):
        page.link(card, "Recording sources", "settings", "meeting_sources")
    page.link(card, "Open meetings", "eye", "meetings")


func _phone_entry() -> Array:
    return ["Meetings", "board", "meetings"]


func _agent_tool(tool: String, args: Dictionary) -> Dictionary:
    var result := Agent.call_tool(self, tool, args)
    return result if result else source_access.call_tool(tool, args)


func _sound_sources(items: Dictionary) -> void:
    var tape := av.video(av._tv)
    if tape:
        items[SOUND_SOURCE] = {"name":db.title(av._tv), "title":db.title(tape), "icon":"meeting_tv",
            "playing":av.playing(av._tv), "muted":false, "can_pause":true, "id":av._tv}


func _open_sound(token: String, item: Dictionary) -> bool:
    if token != SOUND_SOURCE: return false
    if av.video(item.id): app.open("meeting", {"id":item.id})
    return true


func _act_on_sound(token: String, item: Dictionary, action: String) -> bool:
    if token != SOUND_SOURCE: return false
    if action in ["pause", "play"] and av.paused(item.id) == (action == "play"):
        av.toggle_pause(item.id)
    return true


func remember(item: Dictionary) -> void:
    # Only echo content back to the agent while it matches their own write.
    _written[item.id] = JSON.stringify(item.meeting).sha256_text()


func authored(item: Dictionary) -> bool:
    return _written.has(item.id) and item.has("meeting") and _written[item.id] == JSON.stringify(item.meeting).sha256_text()


func count(item: Dictionary) -> int:
    return item.get("meeting", {}).get("slides", []).size()


func index(item: Dictionary) -> int:
    return clampi(pages.get(item.id, 0), 0, maxi(count(item) - 1, 0))


func reset(id: String) -> void:
    pages.erase(id)
    av.stop(id)
    _attach(id)


func go(id: String, page: int) -> void:
    var item: Dictionary = db.objects.get(id, {})
    if page < 0 or page >= count(item): return
    pages[id] = page
    if av.source(id): av.stop(id)
    else: _source_changed(id)


func shortcut(event: InputEventKey) -> bool:
    if app.mode != "meeting": return false
    var id: String = app.args.get("id","")
    var item: Dictionary = db.objects.get(id,{})
    if not count(item) or av.source(id) or app.args.get("sources",false): return false
    if event.ctrl_pressed or event.alt_pressed or event.meta_pressed: return false
    match event.keycode:
        KEY_LEFT, KEY_PAGEUP: go(id, index(item) - 1)
        KEY_RIGHT, KEY_PAGEDOWN, KEY_SPACE: go(id, index(item) + 1)
        KEY_HOME: go(id, 0)
        KEY_END: go(id, count(item) - 1)
        _: return false
    return true


func _source_changed(id: String) -> void:
    _attach(id)
    if app.mode == "meeting" and app.args.get("id") == id:
        app.redraw()


func _refresh() -> void:
    for id in prints.keys():
        if not app.stage.nodes.has(id) or not db.objects.get(id,{}).has("meeting"): _drop(id)
    if _invited and not db.objects.has(_invited): dismiss()
    for id in app.stage.nodes:
        var item: Dictionary = db.objects.get(id,{})
        if Kit.SCREENS.has(item.get("kind")) and (item.has("meeting") or av.source(id)): _attach(id)


func _area_changed(_previous: String, _current: String) -> void:
    _refresh()


func _drop(id: String) -> void:
    if not prints.has(id): return
    prints[id].view.queue_free()
    prints.erase(id)


func _attach(id: String) -> void:
    var node = app.stage.nodes.get(id)
    if not is_instance_valid(node): return
    var item: Dictionary = db.objects.get(id, {})
    if not item: return
    var surface: Texture2D = av.texture(id)
    if not surface and item.has("meeting"):
        var page := index(item)
        var stamp := hash([item.meeting, page])
        if prints.get(id, {}).get("stamp") != stamp:
            _drop(id)
            prints[id] = {"stamp":stamp,"view":_viewport(item.kind, item.meeting, page)}
        surface = prints[id].view.get_texture()
    Kit.display(node, surface)


func artwork(kind: String, content: Dictionary, page: int, overlay := true) -> Control:
    var data := content
    if kind == "meeting_tv" and content.get("slides", []): data = content.slides[page]
    if kind == "whiteboard" or data.has("elements"):
        var canvas := Board.new()
        canvas.setup(data.get("elements",[]),data.get("infinite",false))
        return canvas
    var doc := Page.new()
    doc.overlay = overlay
    var photo: Texture2D
    if data.has("image"):
        photo = Props.image(Art.path(db.root,data.image))
    else:
        var file: Dictionary = db.objects.get(data.get("shared_image",data.get("photo","")), {})
        if file.get("kind") == "photo": photo = Props.image(db.image_path(file, false))
    doc.setup(kind, content, page, photo)
    return doc


func _viewport(kind: String, content: Dictionary, page: int) -> SubViewport:
    var view := SubViewport.new()
    view.disable_3d = true
    view.gui_disable_input = true
    view.size = Vector2i(Page.FORMATS.get(kind,Vector2(1280,720)))
    if kind == "meeting_banner":
        var face_size := Kit.banner_face(content)
        view.size = Vector2i((face_size * (1280. / maxf(face_size.x,face_size.y))).round())
    view.render_target_update_mode = SubViewport.UPDATE_ONCE
    add_child(view)
    var face := artwork(kind, content, page, false)
    view.add_child(face)
    U.fill(face)
    # UPDATE_ONCE is consumed by the renderer. Clear the scene-side property
    # too so re-entering the tree cannot schedule an old print again.
    _freeze(view)
    return view


func _freeze(view: SubViewport) -> void:
    await RenderingServer.frame_post_draw
    if is_instance_valid(view): view.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _slide_image(content: Dictionary, page: int) -> Image:
    var view := _viewport("meeting_tv",content,page)
    await RenderingServer.frame_post_draw
    var image := view.get_texture().get_image()
    view.queue_free()
    return image


func dismiss() -> void:
    if is_instance_valid(_invitation):
        _invitation.hide()
        _invitation.queue_free()
    _invitation = null
    _invited = ""


func invite(id: String) -> void:
    dismiss()
    _invited = id
    _invitation = U.sheet(app.ui.play_top, U.DARK, U.R_GROUP, U.SM, U.SM)
    _invitation.name = "MeetingReady"
    U.anchor(_invitation, Control.PRESET_CENTER_TOP, Vector2(440,62), Vector2(0,114))
    var bar := U.row(_invitation,U.SNUG)
    var title: String = db.objects[id].get("meeting",{}).get("title","")
    var button := U.button(bar, L10n.text("Review  ·  ") + (title.left(28) if title else L10n.text("Meeting ready")),
        app.open.bind("meetings",{"id":id}), U.MINT, U.DARK, "check")
    button.name = "ReviewMeeting"
    button.clip_text = true
    U.stretch(button)
    U.round_btn(bar,"close",L10n.text("Dismiss"),dismiss,U.TOOL,U.DARK,U.WHITE)
    U.pop(_invitation,Vector2(0,-12))
    app.toast(L10n.text("Your meeting is ready to review."), "check")
