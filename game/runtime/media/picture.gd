extends Window
## An always-on-top preview. Input and controls operate the same
## transport as the TV. Closing this window leaves the tape running.
const U = preload("res://ui/paint.gd")
const W = preload("res://runtime/media/widgets.gd")
const Config = preload("res://config/game_config.gd")

var m
var view: TextureRect
var play_button: Button
var mute_button: Button
var caption_button: Button
var prev_button: Button
var next_button: Button
var volume: HSlider
var progress: HSlider
var time: Label


func setup(controller):
    m = controller
    visible = false
    # Wayland has no xdg-toplevel always-on-top flag. Keep playback inside
    # the game viewport there, where Godot owns its stacking order.
    var main: Window = m.app.get_window()
    force_native = DisplayServer.get_name() != "Wayland" or not main.gui_embed_subwindows
    _apply_window_options()
    min_size = Vector2i(318, 224)
    var initial := Config.vector2("media.picture", "initial_size_px", Vector2(570, 383))
    size = Vector2i(initial.clamp(Vector2(min_size), Vector2(1600, 1200)))
    if not force_native: size = size.min(Vector2i(main.get_visible_rect().size) - Vector2i(16, 40)).max(min_size)
    if not force_native:
        position = Vector2i(main.get_visible_rect().size) - size - Vector2i(24, 74)
        _keep_in_view(main)
        main.size_changed.connect(_keep_in_view.bind(main))
    else:
        position = main.position + main.size - size - Vector2i(26, 42)
        if m.app.qa_path:
            position = Vector2i(4930, 505)
        else:
            var area := DisplayServer.screen_get_usable_rect(main.current_screen)
            position = position.clamp(area.position + Vector2i(0, 36), (area.end - size).max(area.position + Vector2i(0, 36)))
    theme = U.theme()
    m.add_child(self)
    Config.watch(self, ["media.picture"], _apply_window_options)
    var black := ColorRect.new()
    U.bind_color(black, ^"color", &"media.video_backdrop")
    add_child(black)
    U.fill(black)
    var layout := U.col(black, 0)
    U.fill(layout)
    view = U.texture(layout, m.frame, 0)
    U.stretch(view, true)
    view.mouse_filter = Control.MOUSE_FILTER_STOP
    view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    view.gui_input.connect(_tap)
    var edge := U.sheet(layout, W.NIGHT, 0, U.SM, U.XS)
    var tray := U.col(edge, U.HAIR)
    progress = W.timeline(tray, m, true, true)
    var row := U.row(tray, U.XS)
    prev_button = W.button(row, "previous", "Previous   B", m.previous, U.DENSE, U.CLEAR, W.LIGHT)
    play_button = W.button(row, "play", "Play or pause    Space", m.pause, U.COMPACT, U.SUN)
    play_button.name = "FloatPlay"
    next_button = W.button(row, "next", "Next in queue   N", _next, U.DENSE, U.CLEAR, W.LIGHT)
    next_button.name = "FloatNext"
    time = U.trim(U.txt(row, "", U.CAPTION, W.LIGHT, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER))
    mute_button = W.button(row, "volume", "Mute   M", m._mute, U.DENSE, U.CLEAR, W.LIGHT)
    mute_button.name = "FloatMute"
    volume = W.volume(row, m, true, 69)
    caption_button = W.button(row, "captions", "Captions   C", m.captions.bind(true), U.DENSE, U.CLEAR, W.LIGHT)
    W.button(row, "full", "Return to player   P", m._expand_pip, U.COMPACT, U.GHOST, W.LIGHT).name = "FloatExpand"
    W.button(row, "close", "Return video to TV   Esc", m._close_pip, U.COMPACT, U.GHOST, W.LIGHT).name = "FloatClose"
    close_requested.connect(m._close_pip)
    window_input.connect(_keyboard)
    size_changed.connect(_layout)
    new_source()
    show()
    m.app.windows.restore(m.app.windows.FILM, self)
    _layout()


func _apply_window_options() -> void:
    always_on_top = Config.flag("media.picture", "always_on_top", true)


func _keep_in_view(main: Window) -> void:
    var margin := Vector2i(8, 32)
    var extent := Vector2i(main.get_visible_rect().size)
    position = position.clamp(margin, (extent - size - Vector2i(8, 8)).max(margin))


func new_source() -> void:
    title = L10n.text("GameOS   ·   ") + m.db.title(m.source)
    set_frame(m.frame)
    refresh()


func set_frame(texture):
    view.texture = texture


func _next():
    if not m.deck.queue:
        m._expand_pip()
    m.next()


func _layout():
    if is_queued_for_deletion():
        return
    volume.visible = size.x >= 490
    m.sync_quality()


func _keyboard(event: InputEvent):
    if event is InputEventKey and event.pressed:
        if event.keycode == KEY_ESCAPE:
            m._close_pip()
        elif not m.key(event, true):
            return
        set_input_as_handled()


func _tap(event: InputEvent):
    if event is InputEventMouseButton and event.pressed:
        match event.button_index:
            MOUSE_BUTTON_LEFT: m.pause()
            MOUSE_BUTTON_WHEEL_UP: m.volume_step(1.)
            MOUSE_BUTTON_WHEEL_DOWN: m.volume_step(-1.)


func tick():
    progress.set_value_no_signal(m.position())


func refresh():
    W.update(progress, m)
    var waiting: bool = m.waiting()
    var action := "reload" if m.player.get("ended", false) or m.player.has("error") else ("play" if waiting else "pause")
    W.paint_icon(play_button, action, U.INK)
    play_button.tooltip_text = (L10n.text("Play") if waiting else L10n.text("Pause")) + L10n.text("    Space")
    prev_button.tooltip_text = (L10n.text("Previous") if m.deck.previous else L10n.text("Restart")) + "    B"
    next_button.tooltip_text = (L10n.text("Next") if m.deck.queue else L10n.text("Choose what plays next")) + "    N"
    time.text = W.clocks(m) if size.x >= 391 else U.num_time(m.position())
    volume.set_value_no_signal(m.gain)
    W.paint_icon(mute_button, "mute" if m.gain == .0 else "volume", W.LIGHT)
    mute_button.tooltip_text = (L10n.text("Unmute") if m.gain == .0 else L10n.text("Mute")) + "    M"
    mute_button.disabled = m.preference_managed("volume")
    volume.editable = not mute_button.disabled
    W.paint_icon(caption_button, "captions", W.ACTIVE if int(m.player.get("subtitle", 0)) > 0 else W.LIGHT)
