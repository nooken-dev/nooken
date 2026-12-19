extends Node
const U=preload("res://ui/paint.gd")
const Config=preload("res://config/game_config.gd")
const Deck=preload("res://audio/deck.gd")
const Sleeve=preload("res://audio/sleeve.gd")
const DESKS=["t3","browser","web_photo","editor","codex","chats","chat_preview","models","message_content","codex_tasks","codex_files","review_patch","board","reader","table","drawer","document_link","rename_chat"]
const SHEETS=["quick_find","projects","corner_form","corner_sites","confirm_quit","help","item","send_to","versions","rename","search","organize","shelve","archive"]
var app
var db
var ui
var sound
var deck:Deck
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
var _next_scan:=.0
var _check_save:=.0
var _drag:=false
var _things:Dictionary={}
var _lit:StandardMaterial3D
var _dark:StandardMaterial3D
var _last_zone:=""
var _wind_timer:=0.
var _close_shrub:=false
var _printer_range:=Vector2(1.55,6.)
var _pond_range:=Vector2(1.4,5.)
var _chime_range:=Vector2(1.,7.)
var _water_range:=Vector2(.85,2.95)
var _shrub_distance:=1.04
var _scan_interval:=.085
var _desk_scan_interval:=.24

func setup(game):
    app=game
    ui=app.ui
    db=game.db
    sound=app.sound
    deck=sound.deck
    app.pages.tuner=present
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
    db.corner_changed.connect(_follow)
    game.tick.connect(_tick)
    game.stage.regenerated.connect(_refresh_places)
    db.changed.connect(_edited)
    _refresh_places()
    app.screen_change.connect(_change)
    if app.feeds.nested:app.monitors.mode_changed.connect(_focus_changed)
    app.applied_settings.connect(_environment)
    _apply_spatial_config()
    Config.watch(self,["audio.spatial"],_apply_spatial_config)
    Config.watch(self,["audio.radio","preferences.sound","profile"],_apply_radio_config)

func _apply_spatial_config() -> void:
    _printer_range=_hearing_range("printer_range_m",Vector2(1.55,6.))
    _pond_range=_hearing_range("pond_range_m",Vector2(1.4,5.))
    _chime_range=_hearing_range("chime_range_m",Vector2(1.,7.))
    _water_range=_hearing_range("water_range_m",Vector2(.85,2.95))
    _shrub_distance=Config.number("audio.spatial","foliage_rustle_distance_m",1.04,0.,4.)
    _scan_interval=Config.number("audio.spatial","island_scan_seconds",.085,.04,1.)
    _desk_scan_interval=Config.number("audio.spatial","workspace_scan_seconds",.24,.04,2.)
    _next_scan=.0

func _hearing_range(key: String, fallback: Vector2) -> Vector2:
    var distance:=Config.vector2("audio.spatial",key,fallback).clamp(Vector2.ZERO,Vector2(10,10))
    return Vector2(minf(distance.x,maxf(0.,distance.y-.01)),maxf(distance.y,.01))

func _apply_radio_config() -> void:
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
    if not is_instance_valid(app) or not is_instance_valid(app.stage):return
    _things.clear()
    for id in app.stage.nodes:
        var k=db.objects.get(id,{}).get("kind","")
        if k in ["printer","tuner","koi_pond","rose_arch","bush","hedge"]:
            _things[id]=k
    _next_scan=.0

func _mix_places():
    var point:Vector3=app.stage.player.global_position
    var stream:=float(sound._coast)*.8
    var motor:=0.
    var garden:=0.
    # Blend bearings when several sources are nearby. The loudest source
    # controls gain, so filling a room with gadgets cannot add gain forever.
    var right:Vector3=app.stage.camera.global_basis.x
    var shore:=Vector3(signf(point.x)*maxf(0.,absf(point.x)-15.),0.,signf(point.z)*maxf(0.,absf(point.z)-11.))
    var weight:=Vector3(stream*stream,0.,0.)
    var side:=Vector3(.42*weight.x*right.dot(shore.normalized()),0.,0.)
    var shrub:=false
    var audible:=not deck.quiet() and deck.ready()
    for id in _things:
        var node=app.stage.nodes.get(id)
        if not is_instance_valid(node) or not node.is_inside_tree():continue
        var offset:Vector3=node.global_position-point
        var d:=offset.length()
        var bearing:=.63*offset.dot(right)/maxf(1.25,d)
        match _things[id]:
            "printer":
                var live=node.get_meta("snapshot",null) if node.has_meta("snapshot") else null
                if live and live.state=="printing":
                    var level=1.-smoothstep(_printer_range.x,_printer_range.y,d)
                    motor=maxf(motor,level)
                    weight.y+=level*level
                    side.y+=bearing*level*level
            "koi_pond":
                var level=1.-smoothstep(_pond_range.x,_pond_range.y,d)
                stream=maxf(stream,level)
                weight.x+=level*level
                side.x+=bearing*level*level
            "rose_arch":
                var level=1.-smoothstep(_chime_range.x,_chime_range.y,d)
                garden=maxf(garden,level)
                weight.z+=level*level
                side.z+=bearing*level*level
            "bush","hedge":
                if d<_shrub_distance:shrub=true
            "tuner":
                var led:MeshInstance3D=node.get_node_or_null("Indicator")
                if led:
                    var mat:=_lit if audible else _dark
                    if led.material_override!=mat:led.material_override=mat
    if db.outdoors(db.area):
        var grid:Vector2i=Vector2i(floori(point.x),floori(point.z))
        var radius:=floori(_water_range.y)
        for x in range(grid.x-radius,grid.x+radius+1):
            for z in range(grid.y-radius,grid.y+radius+1):
                if db.tiles.get("%s:%d:%d"%[db.area,x,z],{}).get("kind","")=="water":
                    var delta=Vector3(x+.5,point.y,z+.5)-point
                    var level=.72*(1.-smoothstep(_water_range.x,_water_range.y,delta.length()))
                    stream=maxf(stream,level)
                    weight.x+=level*level
                    side.x+=.57*right.dot(delta)/maxf(1.25,delta.length())*level*level
    if shrub and not _close_shrub and _wind_timer<=0. and app.mode=="":
        sound.cue("brush")
        _wind_timer=2.65
    _close_shrub=shrub
    sound.set_places(stream,motor,garden,side/weight.max(Vector3.ONE*.001))

# Sheets opened from a desk inherit the mix of the app underneath them.
# Opening the same sheet from the island should leave the music alone.
func _focus_changed():
    sound.set_focus(_working(app.mode),_allow())

func _working(now:String)->bool:
    if app.feeds.nested:
        if app.monitors.mode==app.monitors.Mode.USE or app.args.has("return_window"):return true
        if now=="window_name" and app.trail and app.trail.back()[1].has("return_window"):return true
    var i:int=app.trail.size()
    while i and now in SHEETS:
        i-=1
        now=app.trail[i][0]
    return now in DESKS

func _change(_was:String,now:String):
    if _was=="tuner":_drag=false
    sound.set_focus(_working(now),_allow())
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
    sound.set_focus(_working(app.mode),_allow())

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
    _work_button()
    _keep()

func _work_button():
    var enabled:=_allow()
    work.text="Play at work"
    U.glyph_icon(work,"check" if enabled else "minus",U.PINE)
    work.add_theme_stylebox_override("normal",U.plate(U.MINT if enabled else U.FOG,17,14))
    work.disabled=Config.prefers_file("audio.radio","play_at_work")
    work.tooltip_text="While using work apps in "+db.project().name+", "+("fade the radio out." if enabled else "let the station keep playing.")
    if Config.flag("audio.ducking","pause_for_media",true):work.tooltip_text+=" Videos always take priority."
    work.accessibility_name="Keep playing at work. "+("On" if enabled else "Off")
    var own:=_separate(db.active)
    U.glyph_icon(personal,"check" if own else "minus",U.PINE)
    personal.add_theme_stylebox_override("normal",U.plate(U.MINT if own else U.FOG,17,13))
    personal.tooltip_text="Return to the shared station and song." if own else "Remember the station, song and position for this corner."
    personal.accessibility_name="Remember station in this corner. "+("On" if own else "Off")
    caption.text="Own station and listening position" if own else "Playing the shared island station"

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

func _tick(dt):
    if _check_save>0.:
        _check_save-=dt
        if _check_save<=0.:db.remember()
    if app.work_focus.active:return
    _next_scan-=dt
    _wind_timer-=dt
    if _next_scan<=0.:
        _next_scan=_desk_scan_interval if sound.working else _scan_interval
        deck.mood=_mood()
        _mix_places()
    if app.mode not in ["phone","tuner"]:return
    _frame-=dt
    if _frame>0.:return
    _frame=.10
    _sync()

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
        button.tooltip_text=name+" Cove Radio"
        button.accessibility_name=button.tooltip_text
        if phone:
            phone_state.text="Cove Radio  ·  "+flag
        else:
            status.text=flag+"   ·   "+Deck.NAMES[deck.channel]
            cover.playing=not deck.quiet() and deck.ready()
            for key in rows:
                var active:bool=key==deck.current
                rows[key].button.add_theme_stylebox_override("normal",U.plate(U.MINT if active else U.WHITE,15))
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
        var volume:=Config.number("preferences.sound","music",sound.DEFAULT_MUSIC,0.,1.)
        _volume(roundf((volume if volume > .0 else sound.DEFAULT_MUSIC)*100.))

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
    if app.has_method("apply_sound_settings"):
        app.apply_sound_settings()
    else:
        sound.set_mix(Config.preferred(db.settings,"preferences.sound","effects",.73),Config.preferred(db.settings,"preferences.sound","ambience",.57),Config.preferred(db.settings,"preferences.sound","music",.42))
    _sync_volume()
    _keep()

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
    var row:=U.row(parent,7)
    var btn:=U.button(row,"",app.open.bind("tuner"),U.WHITE,U.DARK,"",58,0,17)
    btn.name="PhoneRadio"
    btn.tooltip_text="Tune Cove Radio"
    U.stretch(btn)
    var content:=U.row(btn,11)
    U.fill(content,9)
    phone_art=U.texture(content,U.Art.icon("tuner"),39)
    var copy:=U.col(content,-1,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(copy)
    phone_track=U.trim(U.txt(copy,"Cove Radio",17,U.DARK,905))
    phone_state=U.trim(U.txt(copy,"",13,U.SOFT,800))
    U.glyph(content,"right",16,U.PINE)
    phone_toggle=U.round_btn(row,"play","Play Cove Radio",_toggle,43,U.PINE,U.WHITE)
    phone_toggle.name="PhoneRadioPlay"
    _last_art=""
    _last_status=""
    _sync()


func present(_args:Dictionary):
    ui.dim(.33)
    var sheet:=U.sheet(ui.overlay,U.PAPER,36,25,21,12)
    sheet.name="Radio"
    U.anchor(sheet,Control.PRESET_CENTER,Vector2(934.,766.))
    var box:=U.col(sheet,13)
    var bar:=U.row(box,12)
    U.texture(bar,U.Art.icon("tuner"),69.,58.)
    U.txt(bar,"Cove Radio",30,U.DARK,970)
    U.gap(bar)
    U.key(bar,"Space",U.FOG,U.INK)
    U.txt(bar,"Pause",16,U.SOFT,805)
    U.key(bar,"←  →",U.FOG,U.INK)
    U.txt(bar,"Skip",16,U.SOFT,805)
    U.gap(bar,7)
    U.round_btn(bar,"close","Back    Esc",app.back,43,U.FOG)
    var row:=U.row(box,8)
    stations={}
    for key in Deck.LISTS:
        var btn:=U.button(row,Deck.NAMES[key],_station.bind(key),U.FOG,U.PINE,"",44,8,16,18)
        btn.name="Station"+key
        U.stretch(btn)
        stations[key]=btn
    var parts:=U.row(box,14)
    U.stretch(parts,true)
    var side:=U.sheet(parts,U.DARK,23,18,14,0)
    side.custom_minimum_size.x=416.
    var left:=U.col(side,5,BoxContainer.ALIGNMENT_CENTER)
    cover=Sleeve.new()
    left.add_child(cover)
    song=U.trim(U.txt(left,_track()[0],25,U.WHITE,970,HORIZONTAL_ALIGNMENT_CENTER))
    status=U.trim(U.txt(left,"",17,&"media.radio_status_text",820,HORIZONTAL_ALIGNMENT_CENTER))
    U.gap(left,0,3)
    var scrub:=U.row(left,10)
    elapsed=U.txt(scrub,"0:00",16,U.WHITE,840)
    seek=_slider(scrub,0.,1.)
    seek.name="Seek"
    seek.step=.05
    seek.drag_started.connect(_dragging)
    seek.drag_ended.connect(_scrubbed)
    seek.value_changed.connect(_seek_to)
    total=U.txt(scrub,"0:00",16,U.WHITE,840)
    var transport:=U.row(left,21,BoxContainer.ALIGNMENT_CENTER)
    U.round_btn(transport,"previous","Previous track",_step.bind(-1),46,U.GHOST,U.WHITE).name="Previous"
    play=U.round_btn(transport,"play","Play Cove Radio",_toggle,59,U.TEAL,U.WHITE)
    play.name="RadioPlay"
    U.round_btn(transport,"next","Next track",_step.bind(1),46,U.GHOST,U.WHITE).name="Next"
    U.gap(left,0,4)
    var volume:=U.row(left,12,BoxContainer.ALIGNMENT_CENTER)
    U.gap(volume,29)
    U.glyph(volume,"volume",24,U.WHITE)
    level=_slider(volume,deck.volume*100.,100.)
    level.name="Volume"
    level.tooltip_text="Radio volume"
    level.value_changed.connect(_volume)
    level_text=U.txt(volume,"%d%%"%roundi(level.value),16,U.WHITE,850,HORIZONTAL_ALIGNMENT_RIGHT)
    level_text.custom_minimum_size.x=43.
    _sync_volume()
    U.gap(volume,29)
    var right:=U.sheet(parts,U.WHITE,23,11,12,0)
    U.stretch(right)
    var col:=U.col(right,8)
    var title:=U.row(col,11)
    U.gap(title,4)
    U.txt(title,"Track list",22,U.DARK,920)
    U.gap(title)
    U.txt(title,"Choose a song to play",15,U.SOFT,735)
    U.gap(title,6)
    roll=U.scroll(col)
    U.stretch(roll,true)
    playlist=U.col(roll,4)
    U.stretch(playlist)
    var merch:=U.row(col,6)
    collect={}
    for kind in ["record","art"]:
        var btn:=U.button(merch,"Take record" if kind=="record" else "Print cover",_copy.bind(kind),U.FOG,U.PINE,"note" if kind=="record" else "camera",45,6,15,16)
        btn.name="Collect"+kind
        U.stretch(btn)
        collect[kind]=btn
    var foot:=U.row(box,12)
    U.texture(foot,U.Art.icon("computer",1),52)
    var copy:=U.col(foot,0)
    U.stretch(copy)
    U.trim(U.txt(copy,db.project().name,18,U.INK,915))
    caption=U.trim(U.txt(copy,"",16,U.SOFT,750))
    personal=U.button(foot,"Own station",_personal,U.MINT,U.PINE,"minus",47,13,16,17)
    personal.name="OwnStation"
    work=U.button(foot,"Play at work",_switch_desk,U.MINT,U.PINE,"check",47,14,16,17)
    work.name="Working"
    _work_button()
    U.button(foot,"Place radio",_build,U.PINE,U.WHITE,"plus",47,17,16,17).name="BuildRadio"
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
    slider.custom_minimum_size.y=30.
    U.bind_appearance(slider,^"theme_override_icons/grabber",_slider_thumb.bind(&"media.radio_slider_thumb"))
    U.bind_appearance(slider,^"theme_override_icons/grabber_highlight",_slider_thumb.bind(&"media.radio_slider_thumb_hover"))
    U.bind_appearance(slider,^"theme_override_icons/grabber_disabled",_slider_thumb.bind(&"media.radio_slider_thumb_disabled"))
    var paints := {"slider":&"media.radio_slider_track","grabber_area":&"media.radio_slider_progress",
        "grabber_area_highlight":&"media.radio_slider_progress_hover"}
    for key in ["slider","grabber_area","grabber_area_highlight"]:
        var plate:=U.plate(paints[key],3)
        plate.content_margin_top=3.
        plate.content_margin_bottom=3.
        slider.add_theme_stylebox_override(key,plate)
    slider.focus_mode=Control.FOCUS_CLICK
    parent.add_child(slider)
    U.stretch(slider)
    return slider

func _slider_thumb(paint: StringName) -> Texture2D:
    var fill:=U.color(paint)
    var edge:=U.color(&"media.radio_slider_thumb_edge")
    var handle:=Image.new()
    handle.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="19" height="19"><circle cx="9.5" cy="9.5" r="8.5" fill="#%s" fill-opacity="%s" stroke="#%s" stroke-opacity="%s" stroke-width="2"/></svg>'
        % [fill.to_html(false),fill.a,edge.to_html(false),edge.a])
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
        stations[key].add_theme_stylebox_override("normal",U.plate(U.PINE if selected else U.FOG,16,8))
        stations[key].add_theme_stylebox_override("hover",U.plate(U.TEAL if selected else U.SEA,16,8))
        stations[key].add_theme_stylebox_override("pressed",U.plate(U.DARK,16,8))
        for state in ["font_color","font_hover_color","font_focus_color"]:
            U.font_color(stations[key],U.WHITE if selected else U.PINE,StringName(state))
        U.font_color(stations[key],U.WHITE,&"font_pressed_color")
    for key in Deck.LISTS[deck.channel]:
        var name:String=Deck.TRACKS[key][0]
        var btn:=U.button(playlist,"",_choose.bind(key),U.WHITE,U.INK,"",67,0,15,16)
        U.stretch(btn)
        btn.name="Song"+key
        btn.accessibility_name="Play "+name
        btn.tooltip_text="Play "+name
        var row:=U.row(btn,12)
        U.fill(row,7.)
        var art:=Deck.art(key)
        var thumb:=U.texture(row,art if art else U.Art.icon("tuner"),53.)
        thumb.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        var col:=U.col(row,-1,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(col)
        U.trim(U.txt(col,name,19,U.INK,925))
        U.trim(U.txt(col,Deck.TRACKS[key][1],16,U.SOFT,710))
        var dot:=U.glyph(row,"note",24,U.PINE)
        U.gap(row,6)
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
        var label:="Take record" if kind=="record" else "Print cover"
        var tip:="Add an Ogg file to Pockets. Put it on a stereo to play." if kind=="record" else "Add a PNG to Pockets. Use it on a frame or as a browser background."
        if pending.has(id):
            label="Preparing…"
        elif db.objects.has(id) or db.archive.has(id):
            label="Find "+name
            tip=db.location(id) if db.objects.has(id) else "In the island archive"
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
        app.toast("Your welcome record is on its way.","note")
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
        app.toast("That pressing isn’t available.","help")
        return
    # These names come exclusively from the packaged station catalogue.
    var temp:String=db.root.path_join("Welcome").path_join(db.native.uid())
    var filename:String=Deck.TRACKS[key][0]+(".ogg" if audio else " cover.png")
    var path:=temp.path_join(filename)
    if DirAccess.make_dir_recursive_absolute(temp)!=OK or FileAccess.file_exists(path):
        app.toast("Couldn't prepare a copy.","help")
        return
    var out:=FileAccess.open(path,FileAccess.WRITE)
    if not out:
        DirAccess.remove_absolute(temp)
        app.toast("Couldn't prepare a copy.","help")
        return
    var written:=out.store_buffer(data)
    out.close()
    if not written:
        DirAccess.remove_absolute(path)
        DirAccess.remove_absolute(temp)
        app.toast("Couldn't write the pressing. Check free space.","help")
        return
    pending[id]=true
    _update_prints()
    app.service.request("import",{"path":path},_delivered.bind(path,id,audio))

func _delivered(result:Dictionary,path:String,id:String,audio:bool):
    pending.erase(id)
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
    sound.cue("disc" if audio else "print")
    app.toast(item.filename+"   ·   "+db.title(item.holder),"bag")
    if app.mode=="tuner":_update_prints()

