extends RefCounted
## A source belongs to one live client or one local player. Monitor numbers
## change when a window is detached, so actions always resolve the token again.
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const RECORD := "island-media"
var dock
var space
var game
var sources := {}
var _next := 0
var _button: Button
var _playing := 0
var _kept := {}

func setup(shelf) -> void:
    dock = shelf
    space = dock.space
    game = space.desk.app

func _open() -> bool:
    return is_instance_valid(dock.menu) and dock.menu.name=="SoundMenu"

func _local(items: Dictionary) -> void:
    if game.work_focus.active or not game.modules.has("media"): return
    var player = game.modules.media
    if player.device and player.ready() and not player.player.get("ended",false):
        items[RECORD] = {"name":game.db.title(player.device),"title":game.db.title(player.source),
            "icon":"tape" if player.is_movie else "disc","playing":not player.waiting(),"id":player.source,
            "muted":player.gain<=0.,"can_pause":true,"can_mute":true}
    game.plugins.call_hook(&"sound_sources", [items])

func _apps(items: Dictionary) -> void:
    if not space.feeds._has_apps: return
    var streams: Array = space.feeds._call("audio").get("sources",[])
    var detached := {}
    for item: Dictionary in streams:
        var token: String = item.token
        if not item.playing and not _kept.has(token) and not (_open() and sources.has(token)): continue
        var slot: int = space.slot_for(token)
        if slot<0 and not detached:
            for info: Dictionary in space.all_windows(): detached[info.token] = info
        var window: Dictionary = space.feeds.info(slot) if slot>=0 else detached.get(token,{})
        if not Apps.running(window): continue
        var alias: String = space.sessions.nickname(window)
        item.name = alias if alias else Apps.window_name(window)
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
    if _open():
        if sources: _populate()
        else: dock.dismiss()

func button(row: Control) -> void:
    _button = U.button(row,"",_toggle,U.CLEAR,U.INK,"",dock.item_size,0,U.R_CONTROL)
    _button.name = "SoundSources"
    U.min_width(_button, U.LARGE)
    _button.draw.connect(_wave.bind(_button))
    _update_button()

func _update_button() -> void:
    if not is_instance_valid(_button) or not sources: return
    var lines := PackedStringArray(["Sound sources"])
    for item: Dictionary in sources.values():
        lines.append(item.name+"  ·  "+_status(item))
    _button.tooltip_text = "\n".join(lines)
    _button.accessibility_name = _button.tooltip_text
    U.style_button(_button,U.CLEAR,&"desktop.dock_playing_ink" if _playing>0 else U.INK,U.R_SMALL)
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
    U.stretch(U.txt(head,L10n.text("Sound sources"),U.LEAD,U.INK,U.HEAVY))
    if _playing: U.badge(head,str(_playing)+L10n.text(" playing"),U.MINT,U.PINE,U.CAPTION)
    U.round_btn(head,"close",L10n.text("Close"),dock.dismiss,U.MINI)
    var rows := list
    if sources.size()>4:
        rows = U.col(U.scroll(list,minf(368.,dock.size.y-220.)),U.SM)
        U.stretch(rows)
    for token: String in sources: _row(rows,token,sources[token])
    dock._position_menu(_button)
    dock._arrange.call_deferred()

func _row(parent: Control, token: String, item: Dictionary) -> Control:
    var card := U.sheet(parent,U.WHITE,U.R_CONTROL,U.SNUG,U.SNUG)
    card.name = "SoundRow"
    card.set_meta("token",token)
    var row := U.row(card,U.SNUG)
    var jump_action := _jump.bind(token,item)
    var jump := U.button(row,"",jump_action,U.CLEAR,U.PINE,"",U.ROW_SM,0,U.R_CONTROL)
    jump.name = "SoundJump"
    U.stretch(jump)
    var body := U.row(jump,U.GAP)
    U.fill(body,U.SNUG)
    U.texture(body,space.desk.controls._icon(item.icon) if item.has("owner") else
        game.ui.badge(item.icon),U.ICON_XL)
    var lines := U.col(body,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(lines)
    var where := item.name as String
    if item.has("owner"):
        where += "  ·  "+str(space.title(item.owner)).get_slice("  ·  ",0)
        if item.page: where += "  ·  Workspace "+str(item.page)
        else: where += "  ·  Detached"
    var title: String = item.title if item.title else item.name
    U.trim(U.txt(lines,title,U.SMALL,U.INK,U.HEAVY)).name = "SoundTitle"
    var detail := where if item.title else where.trim_prefix(item.name+"  ·  ")
    if item.muted or not item.playing: detail = _status(item)+"  ·  "+detail
    U.trim(U.txt(lines,detail,U.CAPTION,U.SOFT)).name = "SoundWhere"
    U.glyph(body,"launch",U.ICON_SM,U.PINE)
    jump.tooltip_text = L10n.text("Go to ")+where+"\n"+title
    jump.accessibility_name = jump.tooltip_text
    if item.get("can_mute",false):
        var mute_action := _act.bind(token,item,"unmute" if item.muted else "mute")
        var mute := U.round_btn(row,"mute" if item.muted else "volume",(L10n.text("Unmute ") if item.muted else L10n.text("Mute "))+where,
            mute_action,U.COMPACT,U.FOG,U.PINE)
        mute.name = "SoundMute"
        mute.accessibility_name = mute.tooltip_text
    if item.can_pause:
        var pause_action := _act.bind(token,item,"pause" if item.playing else "play")
        var pause := U.round_btn(row,"pause" if item.playing else "play",(L10n.text("Pause ") if item.playing else L10n.text("Resume "))+title+"\n"+where,
            pause_action,U.ACTION,U.PINE,U.WHITE)
        pause.name = "SoundPause"
        pause.accessibility_name = pause.tooltip_text
    U.gap(row,U.HAIR)
    return card

func _jump(token: String, item: Dictionary) -> void:
    if sources.get(token)!=item: return
    dock.dismiss()
    if true in game.plugins.call_hook(&"sound_source_open", [token,item]): return
    match token:
        RECORD: game.open("media")
        _:
            if not space.find_window(token):
                game.toast(L10n.text("That window has closed."),"volume")
            else:
                if space.attach(token,-1,true) and item.can_raise: _send(token,"raise")

func _act(token: String, item: Dictionary, action: String) -> void:
    if sources.get(token)!=item: return
    match token:
        RECORD:
            var player = game.modules.media
            if player.source!=item.id: return
            if action in ["mute","unmute"]: player._mute()
            elif player.waiting()==(action=="play"): player.pause()
        _:
            if true not in game.plugins.call_hook(&"sound_source_action", [token,item,action]):
                if _send(token,action) and action=="pause": _kept[token] = Time.get_ticks_msec()+1800
    _next = 0

func _send(token: String, action: String) -> bool:
    var reply: Dictionary = space.feeds._call("audio_action",-1,JSON.stringify({"token":token,"action":action}))
    if reply.has("error"): game.toast(reply.error,"volume")
    return reply.get("ok",false)
