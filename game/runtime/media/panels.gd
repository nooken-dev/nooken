extends RefCounted
## Lightweight overlays on top of the active transport. Searching and
## rearranging the queue never reload the video or move data themselves.
const U = preload("res://ui/paint.gd")
const W = preload("res://runtime/media/widgets.gd")
const Config = preload("res://config/game_config.gd")
const LANG = {
    "eng":"English", "spa":"Spanish", "fre":"French", "fra":"French",
    "deu":"German", "ger":"German", "ita":"Italian", "jpn":"Japanese",
    "por":"Portuguese", "chi":"Chinese", "zho":"Chinese", "cmn":"Mandarin",
    "yue":"Cantonese", "kor":"Korean", "pol":"Polish", "rus":"Russian",
    "ara":"Arabic", "hin":"Hindi", "nld":"Dutch", "swe":"Swedish", "und":""
}
var m
var db
var mask: ColorRect
var stack: VBoxContainer
var list: VBoxContainer
var scroller: ScrollContainer
var tabs: HBoxContainer
var search: LineEdit
var notice: Label
var count: Label
var panel := ""
var tab := ""
var limit := 48


func _init(controller):
    m = controller
    db = m.db


func visible() -> bool:
    return is_instance_valid(mask) and mask.is_inside_tree() and not mask.is_queued_for_deletion()


func dismiss():
    if is_instance_valid(mask):
        m.controls.dock(.0)
        mask.hide()
        mask.queue_free()
    mask = null
    list = null
    tabs = null
    search = null
    notice = null
    count = null
    panel = ""
    tab = ""


func show(kind: String, collection := false) -> void:
    dismiss()
    if not m.device and kind != "library":
        return
    panel = kind
    limit = _batch_size()
    tab = kind
    if kind == "library":
        m.deck.prune()
        tab = "queue" if m.device and m.deck.queue and not collection else "all"
    mask = ColorRect.new()
    mask.name = "PlaybackPanel"
    var preview: bool = m.app.mode == "cinema" and is_instance_valid(m.controls.view)
    U.bind_color(mask, ^"color", U.CLEAR if preview else &"media.library_shade")
    if preview:
        # The picture and transport controls remain usable beside the panel.
        mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
    m.ui.overlay.add_child(mask)
    U.fill(mask)
    mask.gui_input.connect(_outside)
    var card := U.sheet(mask, U.PAPER, U.R_DIALOG, U.XL, U.XL)
    card.mouse_filter = Control.MOUSE_FILTER_STOP
    var inset := .0
    var height := minf(714., m.ui.screen.size.y - 56.)
    var width := _panel_width(preview)
    if preview:
        inset = -22.
        height = maxf(420., minf(height, m.ui.screen.size.y - 265.))
        m.controls.dock(width)
    if kind == "speed":
        height = minf(536., height)
    U.anchor(card, Control.PRESET_CENTER_RIGHT, Vector2(width, height), Vector2(-24, inset))
    stack = U.col(card, U.MD)
    var top := U.row(stack, U.SM)
    var heading := L10n.text("Audio & captions") if m.is_movie else L10n.text("Recording")
    if kind == "library":
        heading = L10n.text("Tape collection") if db.objects[m.deck.device].kind in db.TELEVISIONS else L10n.text("Record collection")
    elif kind == "speed":
        heading = L10n.text("Playback")
    U.stretch(U.txt(top, heading, U.TITLE, U.INK, U.HEAVY))
    U.round_btn(top, "close", L10n.text("Back to player   Esc"), dismiss, U.TOOL, U.FOG).name = "PlaybackDismiss"
    if kind != "speed":
        tabs = U.row(stack, U.SM)
    if kind == "library":
        search = U.input(stack, L10n.text("Search by title or location"), "", U.ACTION)
        search.name = "PlaybackSearch"
        search.text_changed.connect(func(_s):
            limit = _batch_size()
            scroller.scroll_vertical = 0
            refresh()
        )
        notice = U.wrap(U.txt(stack, "", U.CAPTION, U.SOFT, U.REGULAR))
    scroller = U.scroll(stack)
    list = U.col(scroller, U.SM)
    U.stretch(list)
    if kind == "library":
        var footer := U.row(stack)
        count = U.trim(U.txt(footer, "", U.CAPTION, U.SOFT))
        U.button(footer, L10n.text("Bring files"), m.app.import_files, U.MINT, U.PINE, "download", U.TOOL)
    refresh()
    m.ui.open_popup(mask,card)


func _outside(event: InputEvent):
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        dismiss()
        m.wake()


func _batch_size() -> int:
    return Config.integer("media.library", "results_per_page", 48, 12, 120)


func _panel_width(preview: bool) -> float:
    var width := Config.number("media.library", "panel_width_px", 566., 420., 760.)
    # Preserve space for the movie rectangle when a settings card is open.
    var room: float = m.ui.screen.size.x - (400. if preview else 48.)
    return minf(width, maxf(420., room))


func _switch(to: String) -> void:
    tab = to
    limit = _batch_size()
    if is_instance_valid(search):
        search.clear()
        search.release_focus()
    scroller.scroll_vertical = 0
    refresh()


func _tab(label: String, id: String) -> void:
    var current := tab == id
    var choice := U.button(tabs, label, _switch.bind(id), U.PINE if current else U.FOG,
        U.WHITE if current else U.INK, "", U.TOOL)
    choice.name = "Tab" + id.capitalize()
    U.stretch(choice)


func refresh() -> void:
    if not visible():
        return
    if is_instance_valid(tabs):
        U.clear(tabs)
    U.clear(list)
    if panel == "library":
        if not db.objects.has(m.deck.device):
            dismiss()
            return
        _library()
        return
    if not m.device:
        dismiss()
        return
    if panel == "speed":
        _speed()
        return
    if m.is_movie:
        _tab(L10n.text("Captions"), "captions")
    _tab(L10n.text("Audio"), "audio")
    if m.metadata.get("chapters", []):
        _tab(L10n.text("Chapters"), "chapters")
    if not m.ready():
        U.wrap(U.txt(list, L10n.text("Open a playable recording to choose tracks."), U.SMALL, U.SOFT))
        return
    match tab:
        "captions": _captions()
        "audio": _audio()
        "chapters": _chapters()


func _label(words: String) -> void:
    U.txt(list, words, U.SMALL, U.PINE, U.HEAVY)


func _more():
    limit += _batch_size()
    refresh()


func _reserve(id: String):
    var warning: String = m.deck.reserve(id)
    if warning:
        m.app.toast(warning, "help")
    refresh()
    m.controls.refresh()


func _release(id: String):
    m.deck.remove(id)
    refresh()
    m.controls.refresh()


func _first(id: String):
    m.deck.reserve(id, true)
    refresh()
    m.controls.refresh()


func _clear():
    m.deck.clear()
    refresh()
    m.controls.refresh()


func _library() -> void:
    var active: bool = not m.device.is_empty()
    if active:
        _tab(L10n.text("Up next   %d") % m.deck.queue.size(), "queue")
    _tab(L10n.text("Pockets"), "bag")
    _tab(L10n.text("Collection"), "all")
    var queued := tab == "queue"
    search.visible = not queued
    var ids: Array = []
    if queued:
        ids.assign(m.deck.queue)
    else:
        var q := search.text.strip_edges().to_lower()
        for id in db.objects:
            if not m.deck.available(id) or tab == "bag" and db.objects[id].holder != "bag":
                continue
            if q and q not in (db.title(id) + " " + db.location(id)).to_lower():
                continue
            ids.append(id)
        ids.sort_custom(func(a, b): return db.title(a).naturalnocasecmp_to(db.title(b)) < 0)
    if active and m.repeat and m.deck.queue:
        notice.text = L10n.text("Repeat is on. Turn it off to continue through the queue.")
    elif active or db.inside(m.deck.device):
        notice.text = L10n.text("Switching sends the current recording back to pockets.")
    else:
        notice.text = L10n.text("Choose what to load into ") + db.title(m.deck.device) + "."
    for i in mini(ids.size(), limit):
        _item(ids[i], i)
    if ids.size() > limit:
        U.button(list, L10n.text("Show more"), _more, U.FOG, U.INK, "", U.TOOL)
    if not ids:
        var center := U.col(list, U.MD, BoxContainer.ALIGNMENT_CENTER)
        U.gap(center, 0, U.XXL)
        var image := U.texture(center, U.Art.icon("tape" if db.objects[m.deck.device].kind in db.TELEVISIONS else "disc"), 108)
        image.size_flags_horizontal = U.MID
        var status := L10n.text("The queue is empty") if queued else (L10n.text("Nothing in pockets") if tab == "bag" else L10n.text("No matching recordings"))
        U.txt(center, status, U.LEAD, U.INK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
        if queued or tab == "bag":
            U.button(center, L10n.text("Browse collection"), _switch.bind("all"), U.MINT, U.PINE, "find")
        elif not search.text:
            U.wrap(U.txt(center, L10n.text("Bring a local file or eject one from another player."), U.SMALL, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
    count.text = L10n.text("%d recordings") % ids.size() if ids.size() != 1 else L10n.text("One recording")
    if queued and ids:
        U.button(list, L10n.text("Clear queue"), _clear, U.FOG, U.INK, "close", U.TOOL).name = "ClearQueue"


func _item(id: String, index: int):
    var row := U.row(U.sheet(list, U.WHITE, U.R_CARD, U.GAP, U.SM), U.SM)
    var o: Dictionary = db.objects[id]
    var queued := tab == "queue"
    if queued:
        U.txt(row, str(index + 1), U.CAPTION, U.SOFT, U.HEAVY)
    U.texture(row, U.Art.icon(o.kind, int(o.style)), U.ICON_HERO)
    var copy := U.col(row, U.TIGHT)
    U.stretch(copy)
    var caption := U.trim(U.txt(copy, db.title(id), U.SMALL, U.INK, U.HEAVY))
    caption.tooltip_text = db.title(id)
    caption.mouse_filter = Control.MOUSE_FILTER_PASS
    var detail: String = db.location(id)
    var mark: float = db.journal.positions.get(id, .0)
    if m.resume and mark >= 1.25:
        detail = U.num_time(mark) + "   ·   " + detail
    U.trim(U.txt(copy, detail, U.CAPTION, U.SOFT, U.REGULAR))
    if queued:
        if index:
            W.button(row, "up", "Move to first", _first.bind(id), U.COMPACT, U.FOG).name = "First_" + id
        W.button(row, "close", "Remove from queue", _release.bind(id), U.COMPACT, U.FOG).name = "Remove_" + id
    elif m.device:
        var on_list: bool = id in m.deck.queue
        var reserve := U.button(row, L10n.text("Queued") if on_list else L10n.text("Queue"),
            _release.bind(id) if on_list else _reserve.bind(id),
            U.MINT if on_list else U.FOG, U.PINE, "check" if on_list else "plus", U.COMPACT, U.SM)
        reserve.tooltip_text = L10n.text("Remove from queue") if on_list else L10n.text("Add to queue")
        reserve.name = "Queue_" + id
    W.button(row, "play", "Play now on " + db.title(m.deck.device), m.select.bind(id), U.TOOL, U.SUN).name = "Play_" + id


func _speed() -> void:
    _label(L10n.text("Playback speed"))
    var grid := U.grid(list, 4, U.SNUG)
    for i in m.rates.size():
        var value: float = m.rates[i]
        var active := is_equal_approx(value, m.rate)
        var b := U.button(grid, str(value) + L10n.text("×"), m.set_speed.bind(value),
            U.PINE if active else U.WHITE, U.WHITE if active else U.INK, "", U.TOOL)
        b.name = "Rate" + str(i)
        b.disabled = m.rate_managed()
        U.stretch(b)
    U.gap(list, 0, U.XS)
    _toggle(L10n.text("Repeat this recording"), m.repeat, m._loop, "RepeatChoice")
    _toggle(L10n.text("Remember my place"), m.resume, m.toggle_resume, "ResumeChoice")
    U.gap(list, 0, U.XXS)
    _label(L10n.text("Keyboard"))
    var seconds := String.num(m.skip_seconds(), 2)
    U.wrap(U.txt(list, L10n.text("Space   Pause     ·     M   Mute     ·     ↑ ↓   Volume\nJ / L   Skip %s s     ·     B / N   Previous and next\n0–9   Jump by 10%%     ·     [ ]   Speed     ·     Q   Queue") % seconds +
        ("\nC   Captions     ·     P   Float     ·     F   Controls" if m.is_movie else ""), U.SMALL, U.SOFT, U.REGULAR))


func _toggle(words: String, on: bool, action: Callable, id: String):
    var row := U.row(U.sheet(list, U.WHITE, U.R_CONTROL, U.LG, U.SNUG), U.SM)
    U.stretch(U.txt(row, words, U.SMALL))
    var b := U.button(row, L10n.text("On") if on else L10n.text("Off"), action, U.MINT if on else U.FOG,
        U.PINE if on else U.SOFT, "check" if on else "", U.COMPACT)
    b.custom_minimum_size.x = 77
    var key: String = {"RepeatChoice":"repeat", "ResumeChoice":"media_resume", "LargeText":"media_large_text"}.get(id, "")
    if key: b.disabled = m.preference_managed(key)
    b.name = id


func _entry(label: String, sub: String, selected: bool, action: Callable, id: String, cue := "check"):
    var row := U.row(U.sheet(list, U.MINT if selected else U.WHITE, U.R_CONTROL, U.MD, U.SM), U.SM)
    var text := U.col(row, U.TIGHT)
    U.stretch(text)
    U.trim(U.txt(text, label, U.SMALL, U.INK, U.HEAVY))
    if sub:
        U.trim(U.txt(text, sub, U.CAPTION, U.SOFT, U.REGULAR))
    var mark := "check" if selected else cue
    var choose := W.button(row, mark, label, action, U.COMPACT, U.PINE if selected else U.FOG, U.WHITE if selected else U.PINE)
    choose.name = id
    var sheet: PanelContainer = row.get_parent()
    sheet.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    sheet.gui_input.connect(func(e):
        if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
            action.call()
    )


func _track(track: Dictionary, mode: String) -> void:
    var id := int(track.id)
    var current := int(m.player.get(mode, 0)) == id
    var lang: String = LANG.get(track.language.to_lower(), track.language.to_upper())
    var name: String = track.title if track.title else (lang if lang else "Track %d" % id)
    var info := PackedStringArray()
    if lang and lang != name:
        info.append(lang)
    if track.codec:
        info.append(track.codec.to_upper())
    if track.channels and not track.channels.begins_with("unknown"):
        info.append(track.channels)
    if track.external:
        info.append("Island file")
    _entry(name, "   ·   ".join(info), current, m.choose.bind(mode, str(id)), "Track_" + mode + str(id), "right")


func _captions() -> void:
    _entry(L10n.text("Off"), "", not int(m.player.get("subtitle", 0)), m.choose.bind("subtitle", "0"), "CaptionsOff", "right")
    var attached := []
    for track in m.tracks("sub"):
        _track(track, "subtitle")
        if track.external:
            attached.append(track.get("asset", ""))
    _toggle(L10n.text("Larger captions"), m.large_text, m.toggle_text, "LargeText")
    var delay: float = m.player.get("delay", .0)
    var row := U.row(U.sheet(list, U.WHITE, U.R_CONTROL, U.MD, U.SNUG), U.SM)
    U.stretch(U.txt(row, L10n.text("Timing   %+.2f s") % delay, U.SMALL))
    W.button(row, "minus", "Show earlier", m.choose.bind("delay", str(delay - .25)), U.DENSE, U.FOG).name = "CaptionEarlier"
    U.button(row, L10n.text("Reset"), m.choose.bind("delay", "0"), U.FOG, U.INK, "", U.COMPACT)
    W.button(row, "plus", "Show later", m.choose.bind("delay", str(delay + .25)), U.DENSE, U.FOG).name = "CaptionLater"
    _label(L10n.text("From your collection"))
    var found := 0
    for o in db.objects.values():
        var file: String = o.get("filename", "")
        if not o.get("asset", "") or file.get_extension().to_lower() not in ["srt", "vtt"] or o.asset in attached:
            continue
        found += 1
        if found <= limit:
            _entry(db.title(o.id), db.location(o.id), false, m.choose.bind("sidecar", o.asset), "Attach_" + o.id, "plus")
    if found > limit:
        U.button(list, L10n.text("Show more"), _more)
    if found == 0:
        U.wrap(U.txt(list, L10n.text("Bring a UTF-8 SRT or WebVTT file up to 4 MB to add a caption track."), U.SMALL, U.SOFT, U.REGULAR))
    U.button(list, L10n.text("Bring files"), m.app.import_files, U.MINT, U.PINE, "download", U.TOOL)


func _audio() -> void:
    var tracks: Array = m.tracks("audio")
    if not tracks:
        U.wrap(U.txt(list, L10n.text("No audio tracks in this recording."), U.SMALL, U.SOFT))
    for t in tracks:
        _track(t, "audio")
    if m.metadata.get("title"):
        _label(L10n.text("Recording"))
        U.wrap(U.txt(list, m.metadata.title))
        for field in ["artist", "album"]:
            if m.metadata.get(field):
                U.wrap(U.txt(list, m.metadata[field], U.SMALL, U.SOFT, U.REGULAR))


func _chapters():
    var chapters: Array = m.metadata.chapters
    var current := m.position() as float
    for i in mini(chapters.size(), limit):
        var row: Dictionary = chapters[i]
        var active: bool = current >= row.time and (i + 1 == chapters.size() or current < chapters[i + 1].time)
        var label: String = row.title if row.title else L10n.text("Chapter %d") % (i + 1)
        _entry(label, U.num_time(row.time), active, _jump.bind(row.time), "Chapter_" + str(i), "play")
    if chapters.size() > limit:
        U.button(list, L10n.text("Show more"), _more)


func _jump(to: float):
    dismiss()
    m.seek(to)
