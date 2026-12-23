extends Node
const U=preload("res://ui/paint.gd")
const DEFAULT_VOLUME := .42
const SOURCE_ID := "island-radio"
const Config=preload("res://config/game_config.gd")
const Deck=preload("res://plugins/external/phone/deck.gd")
const Sleeve=preload("res://plugins/external/phone/sleeve.gd")
var app
var db
var ui
var sound
var deck := Deck.new()
var phone_track:Label
var phone_state:Label
var phone_toggle:Button
var phone_art:TextureRect
var cover:Sleeve
var play:Button
var seek:HSlider
var elapsed:Label
var total:Label
var song:Label
var status:Label
var work:Button
var personal:Button
var caption:Label
var level:HSlider
var level_text:Label
var stations:={}
var playlist:VBoxContainer
var roll:ScrollContainer
var rows:={}
var collect:={}
var pending:={}
var _last_art:=""
var _last_status:=""
var _frame:=.0
var _check_save:=.0
var _drag:=false
var _active := true
var _play_at_work := false
var _things:Dictionary={}
var _lit:StandardMaterial3D
var _dark:StandardMaterial3D

func setup(game):
    app=game
    ui=app.ui
    db=game.db
    sound=app.sound
    setup_playback()
    _lit=StandardMaterial3D.new()
    _lit.albedo_color=Color("aaffcd")
    _lit.emission_enabled=true
    _lit.emission=Color("27dbb4")
    _lit.emission_energy_multiplier=1.38
    _dark=StandardMaterial3D.new()
    _dark.albedo_color=Color("4e7567")
    _dark.roughness=.31
    deck.paused=_paused_preference()
    if not db.settings.get("radio_corners") is Dictionary:db.settings.radio_corners={}
    _listen(db.active)
    _focus_changed()
    db.corner_changed.connect(_follow)
    game.stage.regenerated.connect(_refresh_places)
    db.changed.connect(_edited)
    _refresh_places()
    app.screen_change.connect(_change)
    app.applied_settings.connect(_environment)
    Config.watch(self,["audio.radio","preferences.sound","profile"],_apply_radio_config)

func setup_playback() -> void:
    var players: Array[AudioStreamPlayer] = []
    for voice in ["DeckA", "DeckB"]:
        var player := AudioStreamPlayer.new()
        player.name = voice
        player.volume_db = -80.
        add_child(player)
        players.append(player)
    deck.setup(players[0], players[1])
    deck.apply_config()
    sync_volume()

func _apply_radio_config() -> void:
    deck.apply_config()
    sync_volume()
    deck.paused=_paused_preference()
    if _station_preference(db.active)!=deck.channel:
        _listen(db.active)
        if app.mode=="tuner" and is_instance_valid(playlist):_songs()
    _focus_changed()
    if app.mode=="tuner" and is_instance_valid(work):
        _work_button()
        _sync_volume.call_deferred()
        for station: Button in stations.values():station.disabled=Config.prefers_file("audio.radio","station")
    _last_status=""
    _frame=.0

func _paused_preference() -> bool:
    return Config.preferred(db.settings,"audio.radio","radio_paused",false)

func _mood()->String:
    if app.stage.night>=.78:return "night"
    if app.stage.night>=.4:return "evening"
    if app.mode=="build":return "build"
    if not db.outdoors(db.area):return "indoors"
    var weather=app.stage.weather.mode
    if weather=="Snow":return "winter"
    if weather=="Rain":return "rain"
    return "day"

func _environment():
    var scene=_mood()
    # Only an explicit weather or light change retunes a playing station.
    # Wandering across a threshold is seamless.
    if deck.channel=="island" and deck.mood!=scene and not deck.quiet():
        deck.start(Deck.FIRST[scene])
    deck.mood=scene

func _edited(ids:Array,_tiles:Array):
    if ids:_refresh_places.call_deferred()

func _refresh_places():
    if not _active: return
    _things.clear()
    for id in app.stage.nodes:
        if db.objects.get(id, {}).get("kind") == "tuner":
            var led: MeshInstance3D = app.stage.nodes[id].get_node_or_null("Indicator")
            if led: _things[id] = led
    _update_indicators()


func _update_indicators() -> void:
    var material := _lit if not deck.quiet() and deck.ready() else _dark
    for led in _things.values():
        if is_instance_valid(led) and led.material_override != material:
            led.material_override = material


func _focus_changed():
    _play_at_work = _allow()
    deck.desk = sound.working and not _play_at_work


func stop() -> void:
    _active = false
    set_process(false)
    for player: AudioStreamPlayer in get_children():
        player.stop()
        player.stream = null
    deck.close()
    deck.paused = true
    _update_indicators()


func _exit_tree() -> void:
    deck.close()


func _change(_was:String,now:String):
    if _was=="tuner":_drag=false
    if now in ["tuner","phone"]:
        _last_status=""
        _last_art=""
        _frame=0.

func _allow()->bool:
    var selection: Variant=db.settings.get("radio_desks",{}).get(db.active)
    return Config.preferred({"play_at_work":selection},"audio.radio","play_at_work",false)

# By default all projects share a continuous playhead. A project that opts
# in gets its own station and playhead, including across app restarts. The
# user's pause, mute and volume choices apply to every project.
func _separate(key:String)->bool:
    return db.settings.radio_corners.get(key) is Dictionary

func _tuning(key:String)->Dictionary:
    return db.settings.radio_corners[key] if _separate(key) else db.settings

func _station_preference(key: String) -> String:
    var station: String=Config.preferred(_tuning(key),"audio.radio","station","island",Deck.LISTS.keys())
    return station if station in Deck.LISTS else "island"

func _listen(key:String):
    var data:=_tuning(key)
    var selection:=_station_preference(key)
    var song_id:String=data.get("song","")
    var offset:float=data.get("song_at",0.) if song_id in Deck.LISTS.get(selection,[]) else 0.
    deck.prime(selection,_mood(),song_id,offset)
    _last_art=""
    _last_status=""

func _follow(previous:String,next:String):
    if previous==next:return
    if _separate(previous) or _separate(next):
        _remember(previous)
        _listen(next)
    _focus_changed()

func _personal():
    var key:String=db.active
    if _separate(key):
        db.settings.radio_corners.erase(key)
        _listen(key)
    else:
        _remember(key)
        db.settings.radio_corners[key]={} if Config.prefers_file("audio.radio","station") else {"station":deck.channel}
    _keep()
    _work_button()
    _songs()
    _sync()

func _switch_desk():
    if Config.prefers_file("audio.radio","play_at_work"):return
    var on:=not _allow()
    var desks:Dictionary=db.settings.get("radio_desks",{})
    desks[db.active]=on
    db.settings.radio_desks=desks
    _focus_changed()
    _work_button()
    _keep()

func _work_button():
    var enabled:=_allow()
    work.text=L10n.text("Play at work")
    U.glyph_icon(work,"check" if enabled else "minus",U.PINE)
    work.add_theme_stylebox_override("normal",U.plate(U.MINT if enabled else U.FOG,U.R_CONTROL,U.MD))
    work.disabled=Config.prefers_file("audio.radio","play_at_work")
    work.tooltip_text=L10n.text("While using work apps in ")+db.project().name+", "+(L10n.text("fade the radio out.") if enabled else L10n.text("let the station keep playing."))
    if Config.flag("audio.ducking","pause_for_media",true):work.tooltip_text+=L10n.text(" Videos always take priority.")
    work.accessibility_name=L10n.text("Keep playing at work. ")+(L10n.text("On") if enabled else L10n.text("Off"))
    var own:=_separate(db.active)
    U.glyph_icon(personal,"check" if own else "minus",U.PINE)
    personal.add_theme_stylebox_override("normal",U.plate(U.MINT if own else U.FOG,U.R_CONTROL,U.MD))
    personal.tooltip_text=L10n.text("Return to the shared station and song.") if own else L10n.text("Remember the station, song and position for this corner.")
    personal.accessibility_name=L10n.text("Remember station in this corner. ")+(L10n.text("On") if own else L10n.text("Off"))
    caption.text=L10n.text("Own station and listening position") if own else L10n.text("Playing the shared island station")

func _keep():
    remember()
    _check_save=.32
    _frame=0.

func remember():
    _remember(db.active)

func _remember(key:String):
    if db.settings.has("radio_paused") and not Config.prefers_file("audio.radio","radio_paused"):
        db.settings.radio_paused=deck.paused
    if Config.prefers_file("audio.radio","station"):return
    var save:=_tuning(key)
    if deck.current in Deck.TRACKS:
        save.song=deck.current
        save.song_at=deck.position

func _process(dt: float) -> void:
    deck.media = sound.media_ducked
    deck.desk = sound.working and not _play_at_work
    deck.tick(dt)
    deck.mood = _mood()
    _update_indicators()
    if _check_save>0.:
        _check_save-=dt
        if _check_save<=0.:db.remember()
    if app.work_focus.active:return
    if app.mode not in ["phone","tuner"]:return
    _frame-=dt
    if _frame>0.:return
    _frame=.10
    _sync()

func sound_source(items: Dictionary) -> void:
    var audio = app.monitors.workspace.dock.audio
    if deck.ready() and (not deck.quiet() or (audio._open() and deck.paused and audio.sources.has(SOURCE_ID))):
        items[SOURCE_ID] = {"name": "Cove Radio", "title": Deck.TRACKS[deck.current][0], "icon": "radio",
            "playing": not deck.quiet(), "muted": false, "can_pause": true, "id": deck.current}


func open_source(token: String, _item: Dictionary) -> bool:
    if token != SOURCE_ID: return false
    app.open("tuner")
    return true


func act_on_source(token: String, item: Dictionary, action: String) -> bool:
    if token != SOURCE_ID: return false
    if deck.current == item.id and action in ["play", "pause"]: _toggle()
    return true


func _track()->Array:
    return Deck.TRACKS.get(deck.current,["Cove Radio","Tuning…"])

func _sync():
    var phone:bool=app.mode=="phone"
    if phone and not is_instance_valid(phone_track):return
    if not phone and not is_instance_valid(cover):return
    var silent:=deck.paused or deck.volume==0.
    if not phone:_update_prints()
    var flag:="Paused" if deck.paused else ("Muted" if deck.volume==0. else ("Listening to media" if deck.media else ("Playing" if deck.ready() else "Tuning…")))
    if _last_art!=deck.current:
        _last_art=deck.current
        var label:String=_track()[0]
        var img=Deck.art(deck.current)
        if not img:img=U.Art.icon("tuner")
        if phone:
            phone_track.text=label
            phone_art.texture=img
        else:
            song.text=label
            cover.display(img,deck.channel)
        _last_status=""
    if flag!=_last_status:
        _last_status=flag
        var button:=phone_toggle if phone else play
        var name:="Play" if silent else "Pause"
        U.glyph_icon(button,name.to_lower(),U.WHITE,silent)
        button.disabled=Config.prefers_file("audio.radio","radio_paused")
        button.tooltip_text=name+L10n.text(" Cove Radio")
        button.accessibility_name=button.tooltip_text
        if phone:
            phone_state.text=L10n.text("Cove Radio  ·  ")+flag
        else:
            status.text=flag+"   ·   "+Deck.NAMES[deck.channel]
            cover.playing=not deck.quiet() and deck.ready()
            for key in rows:
                var active:bool=key==deck.current
                rows[key].button.add_theme_stylebox_override("normal",U.plate(U.MINT if active else U.WHITE,U.R_CONTROL))
                rows[key].dot.visible=active
                if active:_scroll_to.call_deferred(key)
    if not phone:
        if not _drag:
            seek.editable=deck.duration>0.
            seek.max_value=maxf(deck.duration,1.)
            seek.set_value_no_signal(deck.position)
            elapsed.text=U.num_time(deck.position)
        total.text=U.num_time(deck.duration)

func _scroll_to(key:String):
    if app.mode=="tuner" and rows.has(key) and is_instance_valid(roll):
        roll.ensure_control_visible(rows[key].button)

func _unmute():
    if not Config.prefers_file("audio.radio","radio_paused"):db.settings.radio_paused=false
    deck.paused=_paused_preference()
    if not deck.volume:
        var volume:=Config.number("preferences.sound","music",DEFAULT_VOLUME,0.,1.)
        _volume(roundf((volume if volume > .0 else DEFAULT_VOLUME)*100.))

func _toggle():
    if Config.prefers_file("audio.radio","radio_paused"):return
    if deck.paused or not deck.volume:_unmute()
    else:
        db.settings.radio_paused=true
        deck.paused=_paused_preference()
    _keep()
    _sync()

func _station(key:String):
    if key==deck.channel or Config.prefers_file("audio.radio","station"):return
    _unmute()
    sound.cue("dial")
    _tuning(db.active).station=key
    deck.change(_station_preference(db.active))
    _keep()
    _songs()
    _sync()

func _choose(key:String):
    _unmute()
    if key!=deck.current:deck.start(key)
    else:deck.seek(0.)
    _keep()
    _sync()

func _step(amount:int):
    _unmute()
    deck.step(amount)
    _keep()
    _sync()

func _volume(value:float):
    if Config.prefers_file("preferences.sound","music"):return
    db.settings.music=value*.01
    sync_volume()
    _keep()

func sync_volume() -> void:
    deck.volume = clampf(Config.preferred(db.settings, "preferences.sound", "music", DEFAULT_VOLUME), 0., 1.)
    _sync_volume()
    _last_status = ""

func _sync_volume() -> void:
    if is_instance_valid(level):
        level.editable=not Config.prefers_file("preferences.sound","music")
        level.set_value_no_signal(deck.volume*100.)
    if is_instance_valid(level_text):level_text.text="%d%%"%roundi(deck.volume*100.)

func _dragging():
    _drag=true

func _scrubbed(_changed:bool):
    if not _drag:return
    _drag=false
    deck.seek(seek.value)
    _keep()

func _seek_to(v:float):
    elapsed.text=U.num_time(v)
    if not _drag and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
        deck.seek(v)
        _keep()

func shortcut(e:InputEventKey)->bool:
    if e.ctrl_pressed or e.alt_pressed or e.shift_pressed or _drag:return false
    if get_viewport().gui_get_focus_owner() is HSlider and e.keycode!=KEY_SPACE:return false
    match e.keycode:
        KEY_SPACE:_toggle()
        KEY_LEFT:_step(-1)
        KEY_RIGHT:_step(1)
        _:return false
    return true

func phone_strip(parent:Control):
    var row:=U.row(parent,U.SNUG)
    var btn:=U.button(row,"",app.open.bind("tuner"),U.WHITE,U.DARK,"",U.HERO,0)
    btn.name="PhoneRadio"
    btn.tooltip_text=L10n.text("Tune Cove Radio")
    U.stretch(btn)
    var content:=U.row(btn,U.GAP)
    U.fill(content,U.SM)
    phone_art=U.texture(content,U.Art.icon("tuner"),U.ICON_FEATURE)
    var copy:=U.col(content,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(copy)
    phone_track=U.trim(U.txt(copy,L10n.text("Cove Radio"),U.SMALL,U.DARK,U.HEAVY))
    phone_state=U.trim(U.txt(copy,"",U.MICRO,U.SOFT))
    U.glyph(content,"right",U.ICON_SM,U.PINE)
    phone_toggle=U.round_btn(row,"play",L10n.text("Play Cove Radio"),_toggle,U.ACTION,U.PINE,U.WHITE)
    phone_toggle.name="PhoneRadioPlay"
    _last_art=""
    _last_status=""
    _sync()


func present(_args:Dictionary):
    ui.dim(.33)
    var sheet:=U.sheet(ui.overlay,U.PAPER,U.R_FRAME,U.XXL,U.XL)
    sheet.name="Radio"
    U.anchor(sheet,Control.PRESET_CENTER,Vector2(934.,766.))
    var box:=U.col(sheet,U.MD)
    var bar:=U.row(box)
    U.texture(bar,U.Art.icon("tuner"),69.,58.)
    U.txt(bar,L10n.text("Cove Radio"),U.TITLE,U.DARK,U.HEAVY)
    U.gap(bar)
    U.key(bar,L10n.text("Space"),U.FOG,U.INK)
    U.txt(bar,L10n.text("Pause"),U.SMALL,U.SOFT)
    U.key(bar,"←  →",U.FOG,U.INK)
    U.txt(bar,L10n.text("Skip"),U.SMALL,U.SOFT)
    U.gap(bar,U.SNUG)
    U.round_btn(bar,"close",L10n.text("Back    Esc"),app.back,U.ACTION,U.FOG)
    var row:=U.row(box,U.SM)
    stations={}
    for key in Deck.LISTS:
        var btn:=U.button(row,Deck.NAMES[key],_station.bind(key),U.FACE,U.INK,"",U.ACTION)
        btn.name="Station"+key
        U.stretch(btn)
        stations[key]=btn
    var parts:=U.row(box)
    U.stretch(parts,true)
    var side:=U.sheet(parts,U.DARK,U.R_GROUP,U.LG,U.MD)
    side.custom_minimum_size.x=416.
    var left:=U.col(side,U.XS,BoxContainer.ALIGNMENT_CENTER)
    cover=Sleeve.new()
    left.add_child(cover)
    song=U.trim(U.txt(left,_track()[0],U.HEADING,U.WHITE,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
    status=U.trim(U.txt(left,"",U.SMALL,&"media.radio_status_text",U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
    U.gap(left,0,U.XXS)
    var scrub:=U.row(left,U.GAP)
    elapsed=U.txt(scrub,"0:00",U.SMALL,U.WHITE)
    seek=_slider(scrub,0.,1.)
    seek.name="Seek"
    seek.accessibility_name=L10n.text("Playback position")
    seek.step=.05
    seek.drag_started.connect(_dragging)
    seek.drag_ended.connect(_scrubbed)
    seek.value_changed.connect(_seek_to)
    total=U.txt(scrub,"0:00",U.SMALL,U.WHITE)
    var transport:=U.row(left,U.XL,BoxContainer.ALIGNMENT_CENTER)
    U.round_btn(transport,"previous",L10n.text("Previous track"),_step.bind(-1),U.ACTION,U.GHOST,U.WHITE).name="Previous"
    play=U.round_btn(transport,"play",L10n.text("Play Cove Radio"),_toggle,U.HERO,U.TEAL,U.WHITE)
    play.name="RadioPlay"
    U.round_btn(transport,"next",L10n.text("Next track"),_step.bind(1),U.ACTION,U.GHOST,U.WHITE).name="Next"
    U.gap(left,0,U.XS)
    var volume:=U.row(left,U.MD,BoxContainer.ALIGNMENT_CENTER)
    U.gap(volume,U.SECTION)
    U.glyph(volume,"volume",U.ICON,U.WHITE)
    level=_slider(volume,deck.volume*100.,100.)
    level.name="Volume"
    level.tooltip_text=L10n.text("Radio volume")
    level.accessibility_name=level.tooltip_text
    level.value_changed.connect(_volume)
    level_text=U.txt(volume,"%d%%"%roundi(level.value),U.SMALL,U.WHITE,U.STRONG,HORIZONTAL_ALIGNMENT_RIGHT)
    U.min_width(level_text, U.ACTION)
    _sync_volume()
    U.gap(volume,U.SECTION)
    var right:=U.sheet(parts,U.WHITE,U.R_GROUP,U.GAP,U.MD)
    U.stretch(right)
    var col:=U.col(right,U.SM)
    var title:=U.row(col,U.GAP)
    U.gap(title,U.XS)
    U.txt(title,L10n.text("Track list"),U.LEAD,U.DARK,U.HEAVY)
    U.gap(title)
    U.txt(title,L10n.text("Choose a song to play"),U.CAPTION,U.SOFT,U.REGULAR)
    U.gap(title,U.SNUG)
    roll=U.scroll(col)
    U.stretch(roll,true)
    playlist=U.col(roll,U.XS)
    U.stretch(playlist)
    var merch:=U.row(col,U.SNUG)
    collect={}
    for kind in ["record","art"]:
        var btn:=U.button(merch,L10n.text("Take record") if kind=="record" else L10n.text("Print cover"),_copy.bind(kind),U.FOG,U.PINE,"note" if kind=="record" else "camera",U.ACTION,U.SNUG,U.R_CONTROL,U.SMALL)
        btn.name="Collect"+kind
        U.stretch(btn)
        collect[kind]=btn
    var foot:=U.row(box)
    U.texture(foot,U.Art.icon("computer",1),U.ICON_HERO)
    var copy:=U.col(foot,0)
    U.stretch(copy)
    U.trim(U.txt(copy,db.project().name,U.BODY,U.INK,U.HEAVY))
    caption=U.trim(U.txt(copy,"",U.SMALL,U.SOFT,U.REGULAR))
    personal=U.button(foot,L10n.text("Own station"),_personal,U.MINT,U.PINE,"minus", U.ACTION)
    personal.name="OwnStation"
    work=U.button(foot,L10n.text("Play at work"),_switch_desk,U.MINT,U.PINE,"check", U.ACTION)
    work.name="Working"
    _work_button()
    U.button(foot,L10n.text("Place radio"),_build,U.PINE,U.WHITE,"plus", U.ACTION).name="BuildRadio"
    _last_art=""
    _last_status=""
    _songs()
    _sync()
    ui.set_window_panel(sheet)

func _slider(parent:Control,v:float,limit:float)->HSlider:
    var slider:=HSlider.new()
    slider.min_value=.0
    slider.max_value=limit
    slider.step=1.
    slider.value=v
    slider.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    U.min_height(slider, U.MINI)
    U.bind_appearance(slider,^"theme_override_icons/grabber",_slider_thumb.bind(&"media.radio_slider_thumb"))
    U.bind_appearance(slider,^"theme_override_icons/grabber_highlight",_slider_thumb.bind(&"media.radio_slider_thumb_hover"))
    U.bind_appearance(slider,^"theme_override_icons/grabber_disabled",_slider_thumb.bind(&"media.radio_slider_thumb_disabled"))
    var paints := {"slider":&"media.radio_slider_track","grabber_area":&"media.radio_slider_progress",
        "grabber_area_highlight":&"media.radio_slider_progress_hover"}
    for key in ["slider","grabber_area","grabber_area_highlight"]:
        var plate:=U.plate(paints[key],U.R_TRACK,0,U.XS)
        slider.add_theme_stylebox_override(key,plate)
    slider.focus_mode=Control.FOCUS_CLICK
    parent.add_child(slider)
    U.stretch(slider)
    return slider

func _slider_thumb(paint: StringName) -> Texture2D:
    var fill:=U.color(paint)
    var edge:=U.color(&"media.radio_slider_thumb_edge")
    var handle:=Image.new()
    handle.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 19 19" width="%d" height="%d"><circle cx="9.5" cy="9.5" r="8.5" fill="#%s" fill-opacity="%s" stroke="#%s" stroke-opacity="%s" stroke-width="2"/></svg>'
        % [U.px(U.ICON_MD),U.px(U.ICON_MD),fill.to_html(false),fill.a,edge.to_html(false),edge.a])
    return ImageTexture.create_from_image(handle)

func _build():
    app.open("build",{"kind":"tuner"})

func _songs():
    U.clear(playlist)
    rows.clear()
    roll.scroll_vertical=0
    for key in stations:
        var selected:bool=deck.channel==key
        stations[key].disabled=Config.prefers_file("audio.radio","station")
        U.set_choice(stations[key],selected)
        stations[key].tooltip_text=L10n.text("Station is managed in the radio settings.") if stations[key].disabled else ""
    for key in Deck.LISTS[deck.channel]:
        var name:String=Deck.TRACKS[key][0]
        var btn:=U.button(playlist,"",_choose.bind(key),U.WHITE,U.INK,"",U.ROW_SM,0,U.R_CONTROL,U.SMALL)
        U.stretch(btn)
        btn.name="Song"+key
        btn.accessibility_name=L10n.text("Play ")+name
        btn.tooltip_text=L10n.text("Play ")+name
        var row:=U.row(btn)
        U.fill(row,U.SM)
        var art:=Deck.art(key)
        U.thumbnail(row,art if art else U.Art.icon("tuner"),U.LARGE)
        var col:=U.col(row,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(col)
        U.trim(U.txt(col,name,U.BODY,U.INK,U.HEAVY))
        U.trim(U.txt(col,Deck.TRACKS[key][1],U.SMALL,U.SOFT,U.REGULAR))
        var dot:=U.glyph(row,"note",U.ICON,U.PINE)
        U.gap(row,U.SNUG)
        rows[key]={"button":btn,"dot":dot}
    _last_status=""


func _item_id(key:String,kind:String)->String:
    if key=="tidepool" and kind=="record":return "gift_record"
    return "cove_"+kind+"_"+key

func _update_prints():
    for kind in collect:
        var btn:Button=collect[kind]
        if not is_instance_valid(btn):continue
        var id=_item_id(deck.current,kind)
        var name:="record" if kind=="record" else "cover"
        var label:=L10n.text("Take record") if kind=="record" else L10n.text("Print cover")
        var tip:=L10n.text("Add an Ogg file to Pockets. Put it on a stereo to play.") if kind=="record" else L10n.text("Add a PNG to Pockets. Use it on a frame or as a browser background.")
        if pending.has(id):
            label=L10n.text("Preparing…")
        elif db.objects.has(id) or db.archive.has(id):
            label=L10n.text("Find ")+name
            tip=db.location(id) if db.objects.has(id) else L10n.text("In the island archive")
        btn.disabled=deck.current not in Deck.TRACKS or pending.has(id)
        if btn.text!=label:
            btn.text=label
            btn.expand_icon=false
        if btn.tooltip_text!=tip:btn.tooltip_text=tip

func _copy(kind:String):
    var key:=deck.current
    var id:=_item_id(key,kind)
    if pending.has(id) or key not in Deck.TRACKS:return
    if db.objects.has(id):
        app.open("item",{"id":id})
        return
    if db.archive.has(id):
        app.open("archive",{"ids":[id]})
        return
    if id=="gift_record" and app.service.first_install:
        app.toast(L10n.text("Your welcome record is on its way."),"note")
        return
    var audio:=kind=="record"
    var data:PackedByteArray
    if audio:data=FileAccess.get_file_as_bytes(Deck.path(key))
    else:
        var texture=Deck.art(key)
        if texture:
            var picture:Image=texture.get_image()
            if picture.has_mipmaps():picture.clear_mipmaps()
            data=picture.save_png_to_buffer()
    if data.is_empty():
        app.toast(L10n.text("That pressing isn’t available."),"help")
        return
    # These names come exclusively from the packaged station catalogue.
    var temp:String=db.root.path_join("Welcome").path_join(db.native.uid())
    var filename:String=Deck.TRACKS[key][0]+(".ogg" if audio else " cover.png")
    var path:=temp.path_join(filename)
    if DirAccess.make_dir_recursive_absolute(temp)!=OK or FileAccess.file_exists(path):
        app.toast(L10n.text("Couldn't prepare a copy."),"help")
        return
    var out:=FileAccess.open(path,FileAccess.WRITE)
    if not out:
        DirAccess.remove_absolute(temp)
        app.toast(L10n.text("Couldn't prepare a copy."),"help")
        return
    var written:=out.store_buffer(data)
    out.close()
    if not written:
        DirAccess.remove_absolute(path)
        DirAccess.remove_absolute(temp)
        app.toast(L10n.text("Couldn't write the pressing. Check free space."),"help")
        return
    pending[id]=true
    _update_prints()
    app.service.request("import",{"path":path},_delivered.bind(app, path, id, audio, weakref(self)))

static func _delivered(result: Dictionary, app, path: String, id: String, audio: bool, owner: WeakRef) -> void:
    var tuner = owner.get_ref()
    if tuner: tuner.pending.erase(id)
    var db = app.db
    DirAccess.remove_absolute(path)
    DirAccess.remove_absolute(path.get_base_dir())
    if result.has("error"):
        app.toast(result.error,"help")
        return
    if db.objects.has(id) or db.archive.has(id):return
    var item:Dictionary=db.file_item(result)
    item.id=id
    item=db.incoming(item)
    var problem:String=db.change({"put":[item]})
    if problem:
        app.toast(problem,"help")
        return
    app.service.inventory_changed.emit()
    app.sound.cue("disc" if audio else "print")
    app.toast(item.filename+"   ·   "+db.title(item.holder),"bag")
    if tuner and app.mode == "tuner": tuner._update_prints()

