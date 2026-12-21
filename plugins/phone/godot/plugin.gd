extends Node
## Owns the handset, photo tools and music for one island session.
const U := preload("res://ui/paint.gd")
const Book := preload("res://ui/menu_book.gd")
const Handset := preload("res://plugins/external/phone/phone.gd")
const Camera := preload("res://plugins/external/phone/camera.gd")
const Album := preload("res://plugins/external/phone/album.gd")
const WebPhoto := preload("res://plugins/external/phone/web_photo.gd")
const Tuner := preload("res://plugins/external/phone/tuner.gd")
const Agent := preload("res://plugins/external/phone/agent.gd")
const ID := "puffin.phone"
const FIND_TOOLS := [
    ["Camera", "camera", "camera", "photo screenshot"],
    ["Photo album", "album", "album", "images gallery photographs"],
    ["Cove Radio", "tuner", "tuner", "songs music stations mix soundtrack ambient sound stereo"]
]

var app
var handset := Handset.new()
var camera := Camera.new()
var album := Album.new()
var web_photo := WebPhoto.new()
var radio := Tuner.new()
var _hud_slot: Control
var _settings_sections: Array
var _active := false
var _refresh_pending := false


func activate(controller, manager) -> void:
    app = controller
    _settings_sections = manager.settings_sections(ID)
    _active = true
    handset.app = app
    handset.ui = app.ui
    handset.radio = radio
    album.app = app
    add_child(camera)
    camera.setup(app)
    add_child(web_photo)
    web_photo.setup(app)
    add_child(radio)
    radio.setup(app)
    manager.register_page(ID, "phone", handset.draw)
    manager.register_page(ID, "camera", _camera)
    manager.register_page(ID, "album", album.draw)
    manager.register_page(ID, "web_photo", web_photo.compose)
    manager.register_page(ID, "tuner", radio.present)
    manager.register_page(ID, "phone_defaults", _defaults)

    manager.add_hook(ID, &"hud_actions", _hud_actions)
    manager.add_hook(ID, &"hud_keys_changed", _refresh_key)
    for entry: Array in FIND_TOOLS:
        manager.add_hook(ID, &"find_tools", func(): return entry)
    manager.add_hook(ID, &"object_action", _object_action)
    manager.add_hook(ID, &"island_shortcut", _island_shortcut)
    manager.add_hook(ID, &"early_panel_shortcut", _edit_shortcut)
    manager.add_hook(ID, &"panel_shortcut", _radio_shortcut)
    manager.add_hook(ID, &"save_preferences", radio.remember)
    manager.add_hook(ID, &"sound_settings", radio.sync_volume)
    manager.add_hook(ID, &"work_audio_page", _work_audio_page)
    manager.add_hook(ID, &"sound_preview", _preview_music)
    manager.add_hook(ID, &"sound_sources", radio.sound_source)
    manager.add_hook(ID, &"sound_source_open", radio.open_source)
    manager.add_hook(ID, &"sound_source_action", radio.act_on_source)
    manager.add_hook(ID, &"preview_photo", web_photo.from_local)
    manager.add_hook(ID, &"page_photo", web_photo.take)
    manager.add_hook(ID, &"quit_warnings", _warnings)
    manager.add_hook(ID, &"agent_radio", Agent.change.bind(radio))
    manager.add_hook(ID, &"agent_settings", Agent.describe.bind(radio))

    app.screen_change.connect(_screen_changed)
    app.tick.connect(handset.tick)
    app.service.inventory_changed.connect(_inventory_changed)
    var ui = app.ui
    ui.clock_changed.connect(handset.update_clock)
    ui.agent_status_changed.connect(handset.update_tasks)
    ui.notice_posted.connect(handset.notice)
    _hud_slot = ui.play_motion.slot(ui._left)
    ui._left.move_child(_hud_slot, 0)
    ui.phone_btn = ui._shortcut(_hud_slot, "phone", "Tab", app.open.bind("phone"), "Open your phone", true, false, true)
    ui.phone_btn.name = "HudPhone"
    _refresh_key()


func deactivate() -> void:
    _active = false
    handset.leave()
    app.tick.disconnect(handset.tick)
    app.screen_change.disconnect(_screen_changed)
    app.service.inventory_changed.disconnect(_inventory_changed)
    app.ui.clock_changed.disconnect(handset.update_clock)
    app.ui.agent_status_changed.disconnect(handset.update_tasks)
    app.ui.notice_posted.disconnect(handset.notice)
    _hud_slot.get_parent().remove_child(_hud_slot)
    _hud_slot.queue_free()
    app.ui.phone_btn = null
    camera.stop()
    web_photo.stop()
    radio.remember()
    radio.stop()
    if app.initialized and not app.checking_quit: app.db.remember()


func _screen_changed(previous: String, next: String) -> void:
    if previous == "phone": handset.leave()
    if previous == "camera" and next != "camera": camera.leave()


func _refresh_key() -> void:
    var button: Button = app.ui.phone_btn
    var key: String = app.ui.key_hint("phone", "Tab")
    var cap: Control = button.get_node("Hotkey")
    cap.visible = key.length() in [1, 2, 3, 4]
    cap.get_child(0).text = key
    button.tooltip_text = "Open your phone" + ("    " + key if key else "")
    button.accessibility_name = button.tooltip_text


func _camera(_args: Dictionary) -> void:
    camera.open()


func _inventory_changed() -> void:
    if app.mode != "album" or _refresh_pending: return
    _refresh_pending = true
    _refresh_album.call_deferred()


func _refresh_album() -> void:
    _refresh_pending = false
    if _active and app.mode == "album": app.redraw()


func _hud_actions() -> Dictionary:
    return {"camera": ["Camera", "camera"], "tuner": ["Cove Radio", "radio"], "album": ["Album", "album"]}


func _object_action(id: String) -> Dictionary:
    if app.db.objects.get(id, {}).get("kind") != "tuner": return {}
    return {"label": "Tune Cove Radio", "world_label": "Tune Cove Radio", "page": "tuner", "icon": "note"}


func _island_shortcut(event: InputEventKey) -> bool:
    if app.mode == "camera" and event.keycode in [KEY_SPACE, KEY_ENTER, KEY_C]:
        camera.snapshot()
        return true
    if event.keycode != KEY_TAB: return false
    # Leave Tab available for focus traversal in settings and item menus.
    if app.mode in ["settings", "confirm_quit", "item"] or app.mode in app.modules.pockets.INVENTORY_WINDOWS \
        or Book.OWNERS.has(app.mode): return false
    if app.mode == "phone": app.close_all()
    else: app.open("phone", {}, false)
    return true


func _edit_shortcut(event: InputEventKey) -> bool:
    return app.mode == "web_photo" and web_photo.shortcut(event)


func _radio_shortcut(event: InputEventKey) -> bool:
    return app.mode == "tuner" and radio.shortcut(event)


func _work_audio_page(page: String) -> bool:
    return page == "web_photo"


func _preview_music(channel: String) -> void:
    if channel == "music" and radio.deck.quiet():
        app.sound._play(app.sound._FX.success, 1., radio.deck.volume, "preview_master")


func _warnings() -> Array:
    if camera.saving or web_photo.saving: return ["camera", "A photo is still being saved."]
    if web_photo.pending(): return ["camera", "You have an unsaved picture."]
    return []


func draw_plugin_settings(page, parent: Control) -> void:
    var tools: VBoxContainer = page.section(parent, "Phone tools")
    page.link(tools, "Open phone", "phone", "phone").name = "OpenPhone"
    page.link(tools, "Photo album", "photos", "album").name = "OpenPhotoAlbum"
    page.link(tools, "Cove Radio", "note", "tuner").name = "OpenCoveRadio"
    page.link(parent, "Phone, camera & radio defaults", "sliders", "phone_defaults").name = "OpenPhoneDefaults"


func _defaults(args: Dictionary) -> void:
    args.title = "Phone, camera & radio defaults"
    args.sections = _settings_sections
    app.modules.options.stock_settings(args)
