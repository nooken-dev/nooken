extends RefCounted
## A source belongs to one live client or one local player. Monitor numbers
## change when a window is detached, so actions always resolve the token again.
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const RADIO := "island-radio"
const RECORD := "island-media"
const MEETING := "meeting-tv"
var dock
var space
var game
var sources := {}
var _next := 0
var _marks := {}
var _button: Button
var _playing := 0
var _kept := {}

func setup(shelf) -> void:
    dock = shelf
    space = dock.space
    game = space.desk.app

func _open() -> bool:
    return is_instance_valid(dock.menu) and dock.menu.name=="SoundMenu"

func _phone_open() -> bool:
    return game.mode == "phone" and game.args.get("phone_tab") == "controls"

func _local(items: Dictionary) -> void:
    if game.work_focus.active or not game.modules.has("tuner"): return
    var radio = game.sound.deck
    if radio.ready() and (not radio.quiet() or (_open() and radio.paused and sources.has(RADIO))):
        items[RADIO] = {"name":"Cove Radio","title":radio.TRACKS[radio.current][0],"icon":"radio",
            "playing":not radio.quiet(),"muted":false,"can_pause":true,"id":radio.current}
    var player = game.modules.media
    if player.device and player.ready() and not player.player.get("ended",false):
        items[RECORD] = {"name":game.db.title(player.device),"title":game.db.title(player.source),
            "icon":"tape" if player.is_movie else "disc","playing":not player.waiting(),"id":player.source,
            "muted":player.gain<=0.,"can_pause":true,"can_mute":true}
    var av = game.modules.meeting.av
    if av._tv and av.video(av._tv):
        items[MEETING] = {"name":game.db.title(av._tv),"title":game.db.title(av.video(av._tv)),
            "icon":"meeting_tv","playing":av.playing(av._tv),"muted":false,"can_pause":true,"id":av._tv}

func _apps(items: Dictionary) -> void:
    if not space.feeds._has_apps: return
    var streams: Array = space.feeds._call("audio").get("sources",[])
    var detached := {}
    for item: Dictionary in streams:
        var token: String = item.token
        if not item.playing and not _kept.has(token) and not ((_open() or _phone_open()) and sources.has(token)): continue
        var slot: int = space.slot_for(token)
        if slot<0 and not detached:
            for info: Dictionary in space.all_windows(): detached[info.token] = info
        var window: Dictionary = space.feeds.info(slot) if slot>=0 else detached.get(token,{})
        if not Apps.running(window): continue
        var alias: String = space.sessions.nickname(window)
        item.name = alias if alias else Apps.name_of(window)
        item.icon = Apps.choice(window.kind)[2]
        item.owner = window.computer
        item.page = space.pages.number(slot) if slot>=0 else 0
        if not item.title: item.title = Apps.caption(window)
        items[token] = item
        if _kept.has(token):
            if not item.playing: _kept[token] = 0
            elif Time.get_ticks_msec()>=_kept[token]: _kept.erase(token)

func poll(now: int) -> void:
    if is_instance_valid(_button) and _button.is_visible_in_tree() and _playing: _button.queue_redraw()
    if now<_next: return
    _next = now+240
    var items := {}
    _apps(items)
    _local(items)
    for token: String in _kept.keys():
        if not items.has(token): _kept.erase(token)
    if items==sources: return
    # Hold positions steady while native streams start, stop or change order.
    var next := {}
    for token: String in sources:
        if items.has(token): next[token] = items[token]
    next.merge(items)
    sources = next
    _playing = 0
    for item: Dictionary in sources.values():
        if item.playing and not item.muted: _playing += 1
    dock.refresh()
    _update_button()
    for token: String in _marks.keys():
        if not is_instance_valid(_marks[token]): _marks.erase(token)
        else: _mark_state(_marks[token],token)
    if _open():
        if sources: _populate()
        else: dock.dismiss()

func button(row: Control) -> void:
    _button = U.button(row,"",_toggle,U.GHOST,U.MINT,"",dock.item_size,0,U.R_SMALL)
    _button.name = "SoundSources"
    _button.custom_minimum_size.x = 50
    _button.draw.connect(_wave.bind(_button))
    _update_button()

func _update_button() -> void:
    if not is_instance_valid(_button) or not sources: return
    var lines := PackedStringArray(["Sound sources"])
    for item: Dictionary in sources.values():
        lines.append(item.name+"  ·  "+_status(item))
    _button.tooltip_text = "\n".join(lines)
    _button.accessibility_name = _button.tooltip_text
    var active := _playing > 0
    U.style_button(_button,U.GOLD if active else U.GHOST,U.GOLD_INK if active else U.MINT,U.R_SMALL)
    _button.queue_redraw()

func _wave(target: Button) -> void:
    var active := _playing>0
    var ink := target.get_theme_color("font_color")
    var count := _playing if active else sources.size()
    var center := target.size*.5
    if count>1:
        target.draw_string(U.font(U.HEAVY),center+Vector2(3,5),str(count),HORIZONTAL_ALIGNMENT_CENTER,20,U.px(U.CAPTION),ink)
        center.x -= 9.
    var t := Time.get_ticks_msec()*.007
    for i in 5:
        var x := center.x+(i-2)*4.5
        var span := 1.6+(5.-absf(i-2))*(1.+.6*sin(t+i*2.4)) if active else 1.3
        target.draw_line(Vector2(x,center.y-span),Vector2(x,center.y+span),ink,2.65,true)

func mark(badge: TextureRect, token: String) -> void:
    var speaker := U.panel(badge,U.GOLD,U.R_CHIP)
    speaker.name = "AudioBadge"
    U.anchor(speaker,Control.PRESET_BOTTOM_RIGHT,Vector2(16,16),Vector2(4,4))
    U.anchor(U.glyph(speaker,"volume",U.ICON_XS,U.GOLD_INK),Control.PRESET_CENTER,Vector2(12,12))
    _marks[token] = speaker
    _mark_state(speaker,token)

func _mark_state(speaker: Control, token: String) -> void:
    var item: Dictionary = sources.get(token,{})
    speaker.visible = item.get("playing",false) and not item.get("muted",false)

func _status(item: Dictionary) -> String:
    if not item.playing: return "Paused"
    return "Muted" if item.muted else "Playing"

func _toggle() -> void:
    if dock._menu("SoundMenu"): _populate()

func _populate() -> void:
    var menu: PanelContainer = dock.menu
    U.clear(menu)
    var list := U.col(menu)
    list.custom_minimum_size.x = minf(428.,dock.size.x-52.)
    var head := U.row(list,U.SM)
    U.glyph(head,"volume",U.ICON_MD,U.PINE)
    U.stretch(U.txt(head,"Sound sources",U.LEAD,U.INK,U.HEAVY))
    if _playing: U.badge(head,str(_playing)+" playing",U.MINT,U.PINE,U.CAPTION)
    U.round_btn(head,"close","Close",dock.dismiss,U.MINI)
    var rows := list
    if sources.size()>4:
        rows = U.col(U.scroll(list,minf(368.,dock.size.y-220.)),U.SM)
        U.stretch(rows)
    for token: String in sources: _row(rows,token,sources[token])
    dock._position_menu(_button)
    dock._arrange.call_deferred()

func draw_phone_source(parent: Control, token: String, item: Dictionary) -> Control:
    return _row(parent, token, item, true)

func update_phone_source(card: Control, item: Dictionary) -> void:
    var title: String = item.title if item.title else item.name
    var detail: String = item.name
    if not item.playing or item.muted: detail = _status(item) + "  ·  " + detail
    card.find_child("SoundTitle", true, false).text = title
    card.find_child("SoundWhere", true, false).text = detail
    var jump := card.find_child("SoundJump", true, false) as Button
    jump.tooltip_text = title
    jump.accessibility_name = title
    var pause := card.find_child("SoundPause", true, false) as Button
    if pause:
        U.glyph_icon(pause,"pause" if item.playing else "play",U.WHITE)
        pause.tooltip_text = ("Pause " if item.playing else "Resume ") + title
        pause.accessibility_name = pause.tooltip_text
    var mute := card.find_child("SoundMute", true, false) as Button
    if mute:
        U.glyph_icon(mute,"mute" if item.muted else "volume",U.PINE)
        mute.tooltip_text = ("Unmute " if item.muted else "Mute ") + item.name
        mute.accessibility_name = mute.tooltip_text

func _phone_action(token: String, action: String) -> void:
    var item: Dictionary = sources.get(token, {})
    if item.is_empty(): return
    match action:
        "jump": _jump(token, item)
        "pause":
            if item.can_pause: _act(token, item, "pause" if item.playing else "play")
        "mute":
            if item.get("can_mute", false): _act(token, item, "unmute" if item.muted else "mute")

func _row(parent: Control, token: String, item: Dictionary, compact := false) -> Control:
    var card := U.sheet(parent,U.WHITE,U.R_CONTROL,U.SNUG,U.SNUG)
    card.name = "SoundRow"
    card.set_meta("token",token)
    var row := U.row(card,U.SNUG)
    var jump_action := _phone_action.bind(token,"jump") if compact else _jump.bind(token,item)
    var jump := U.button(row,"",jump_action,U.CLEAR,U.PINE,"",U.LARGE if compact else U.ROW_SM,0,U.R_CONTROL)
    jump.name = "SoundJump"
    U.stretch(jump)
    var body := U.row(jump,U.GAP)
    U.fill(body,U.SNUG)
    U.texture(body,space.desk.controls._icon(item.icon) if item.has("owner") else
        game.ui.badge("radio" if token==RADIO else item.icon),U.ICON_LG if compact else U.ICON_XL)
    var lines := U.col(body,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(lines)
    var where := item.name as String
    if item.has("owner"):
        where += "  ·  "+str(space.title(item.owner)).get_slice("  ·  ",0)
        if not compact:
            if item.page: where += "  ·  Workspace "+str(item.page)
            else: where += "  ·  Detached"
    var title: String = item.title if item.title else item.name
    U.trim(U.txt(lines,title,U.SMALL,U.INK,U.HEAVY)).name = "SoundTitle"
    var detail := where if item.title else where.trim_prefix(item.name+"  ·  ")
    if item.muted or not item.playing: detail = _status(item)+"  ·  "+detail
    U.trim(U.txt(lines,detail,U.CAPTION,U.SOFT)).name = "SoundWhere"
    U.glyph(body,"launch",U.ICON_SM,U.PINE)
    jump.tooltip_text = "Go to "+where+"\n"+title
    jump.accessibility_name = jump.tooltip_text
    if item.get("can_mute",false):
        var mute_action := _phone_action.bind(token,"mute") if compact else _act.bind(token,item,"unmute" if item.muted else "mute")
        var mute := U.round_btn(row,"mute" if item.muted else "volume",("Unmute " if item.muted else "Mute ")+where,
            mute_action,U.COMPACT,U.FOG,U.PINE)
        mute.name = "SoundMute"
        mute.accessibility_name = mute.tooltip_text
    if item.can_pause:
        var pause_action := _phone_action.bind(token,"pause") if compact else _act.bind(token,item,"pause" if item.playing else "play")
        var pause := U.round_btn(row,"pause" if item.playing else "play",("Pause " if item.playing else "Resume ")+title+"\n"+where,
            pause_action,U.ACTION,U.PINE,U.WHITE)
        pause.name = "SoundPause"
        pause.accessibility_name = pause.tooltip_text
    U.gap(row,U.HAIR)
    return card

func _jump(token: String, item: Dictionary) -> void:
    if sources.get(token)!=item: return
    dock.dismiss()
    match token:
        RADIO: game.open("tuner")
        RECORD: game.open("media")
        MEETING: game.open("meeting",{"id":item.id})
        _:
            if not space.find_window(token):
                game.toast("That window has closed.","volume")
            else:
                if game.mode == "phone": game.close_all()
                if space.attach(token,-1,true) and item.can_raise: _send(token,"raise")

func _act(token: String, item: Dictionary, action: String) -> void:
    if sources.get(token)!=item: return
    match token:
        RADIO:
            if game.sound.deck.current==item.id: game.modules.tuner._toggle()
        RECORD:
            var player = game.modules.media
            if player.source!=item.id: return
            if action in ["mute","unmute"]: player._mute()
            elif player.waiting()==(action=="play"): player.pause()
        MEETING:
            game.modules.meeting.av.toggle_pause(item.id)
        _:
            if _send(token,action) and action=="pause": _kept[token] = Time.get_ticks_msec()+1800
    _next = 0

func _send(token: String, action: String) -> bool:
    var reply: Dictionary = space.feeds._call("audio_action",-1,JSON.stringify({"token":token,"action":action}))
    if reply.has("error"): game.toast(reply.error,"volume")
    return reply.get("ok",false)
