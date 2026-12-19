extends RefCounted
## Two lightweight Vorbis voices. Music belongs to the island, so walking
## through a doorway or checking a message doesn't restart the song.
signal changed
const Config = preload("res://config/game_config.gd")
const TRACKS={
    "sprout":["First Sprout","Marimba and piano"],
    "postcard":["Postcard from the Pier","Seaside bossa"],
    "low_tide":["Low Tide","Morning jazz"],
    "cove":["Cove Walk","Fingerstyle guitar"],
    "paperboats":["Paper Boats","Pizzicato and wood"],
    "tidepool":["Tidepool","Island original"],
    "docklights":["Dock Lights","Evening trio"],
    "lanterns":["Lantern Lane","Vibraphone"],
    "ink":["India Ink","Late afternoon beats"],
    "blueprint":["Blueprint Blue","Soft electronics"],
    "dew":["Morning Dew","Felt piano"],
    "fog":["In the Mist","Acoustic ballad"],
    "stargaze":["Low Orbit","Dreamy ambience"],
}
const LISTS={
    "island":["sprout","postcard","low_tide","paperboats","cove","tidepool","ink","docklights","dew","lanterns","blueprint","fog","stargaze"],
    "sun":["postcard","sprout","cove","paperboats","low_tide","tidepool"],
    "jazz":["docklights","low_tide","lanterns","postcard","sprout"],
    "studio":["ink","blueprint","tidepool","stargaze","docklights"],
    "quiet":["dew","fog","stargaze","lanterns"]
}
const NAMES={"island":"Island mix","sun":"Daytrip","jazz":"Blue Hour","studio":"Studio","quiet":"Stillwater"}
const COLOUR={"sun":"ffdb8b","jazz":"e3d8f6","studio":"b1e7ee","quiet":"c8edda","island":"faebca"}
const FIRST={"build":"paperboats","rain":"fog","winter":"dew","indoors":"tidepool","evening":"docklights","night":"lanterns","day":"sprout"}
var channel:="island"
var mood:="day"
var current:=""
var paused:=false
var media:=false
var desk:=false
var volume:=0.
var position:=0.
var duration:=0.
var _players:Array[AudioStreamPlayer]=[]
var _active:=0
var _gain:=[0.,0.]
var _tried:={}
var _worker:Thread
var _working_on:=""
var _pending:=""
var _pending_pos:=0.
var _crossfade:=.84
var _pause_fade:=.19
var _track_tail:=.95

func apply_config() -> void:
    _crossfade = Config.number("audio.radio", "crossfade_seconds", .84, .01, 8.)
    _pause_fade = Config.number("audio.radio", "pause_fade_seconds", .19, .01, 4.)
    _track_tail = Config.number("audio.radio", "advance_early_seconds", .95, 0., 3.)

static func path(key:String)->String:
    if key=="tidepool":return "res://art/samples/Tidepool.bin"
    return "res://audio/songs/"+key+".ogg"

static func art(key:String)->Texture2D:
    var f:="res://audio/art/"+key+".png"
    return load(f) if ResourceLoader.exists(f) else null

func setup(a:AudioStreamPlayer,b:AudioStreamPlayer):
    _players=[a,b]
    for player in _players:
        player.finished.connect(_end.bind(player))

func _end(source:AudioStreamPlayer):
    if source==_players[_active] and not _pending:step(1)

func ready()->bool:
    return not _pending and duration>0. and current!=""

func quiet()->bool:
    return paused or volume<=.0001 or desk or media

func prime(selection:String,theme:String,keep:String="",offset:=0.):
    mood=theme
    channel=selection if selection in LISTS else "island"
    var pick:String=LISTS[channel][0] if channel!="island" else FIRST.get(theme,"sprout")
    if keep in LISTS[channel]:pick=keep
    start(pick,offset)

# Keep the original, exportable Ogg stream in the game pack. The same
# file can become a record in Pockets. Parsing runs off the render thread.
static func _read(f:String)->AudioStreamOggVorbis:
    var data:=FileAccess.get_file_as_bytes(f)
    return AudioStreamOggVorbis.load_from_buffer(data) if data.size() else null

func _load(key:String)->bool:
    if _worker:return true
    var f=path(key)
    if not FileAccess.file_exists(f):return false
    _worker=Thread.new()
    _working_on=key
    if _worker.start(_read.bind(f))==OK:return true
    _worker=null
    return false

func close()->void:
    if _worker:
        _worker.wait_to_finish()
        _worker=null
    _pending=""

func start(key:String,from:=0.):
    if key not in TRACKS:return
    if current==key and not _pending and _players[_active].stream:
        seek(from)
        return
    if key==_pending:
        _pending_pos=from
        position=from
        return
    _tried.clear()
    _queue(key,from)

func _queue(key:String,from:float):
    current=key
    _pending=key
    _pending_pos=from
    position=from
    duration=0.
    if not _load(key):
        _missing(key)
        return
    changed.emit()

func _missing(key:String):
    _tried[key]=true
    _pending=""
    for k in LISTS[channel]:
        if k not in _tried:
            _queue(k,0.)
            return
    current=""
    changed.emit()

func _loaded():
    var id=_pending
    if not _worker or _worker.is_alive():return
    var song=_worker.wait_to_finish() as AudioStreamOggVorbis
    _worker=null
    if id!=_working_on:
        if not _load(id):_missing(id)
        return
    if not song or song.get_length()<1.:
        _missing(id)
        return
    _active=1-_active
    var p=_players[_active]
    p.stop()
    p.stream=song
    p.volume_db=-80.
    _gain[_active]=0.
    duration=song.get_length()
    position=clampf(_pending_pos,0.,maxf(0.,duration-.6))
    p.stream_paused=false
    p.play(position)
    if quiet():p.stream_paused=true
    _pending=""
    changed.emit()

func change(selection:String):
    if selection not in LISTS:return
    var pick:String=FIRST.get(mood,"sprout") if selection=="island" else LISTS[selection][0]
    channel=selection
    if current not in LISTS[channel] or current!=pick:start(pick)
    else:changed.emit()

func step(amount:int):
    var order:Array=LISTS[channel]
    var index:=order.find(current)
    start(order[posmod(index+amount,order.size())])

func seek(seconds:float):
    if not ready():return
    position=clampf(seconds,0.,maxf(0.,duration-.12))
    var p=_players[_active]
    if p.playing and not p.stream_paused and not quiet():
        p.seek(position)
    else:
        # The native player ignores seek() while paused. Start silent at the
        # requested sample, then freeze it before the next mix callback.
        p.stop()
        p.volume_db=-80.
        _gain[_active]=0.
        p.stream_paused=false
        p.play(position)
        if quiet():p.stream_paused=true
    changed.emit()

func tick(dt:float):
    if _pending:_loaded()
    if not duration:return
    var silent:=quiet()
    var active=_players[_active]
    if active.playing:
        position=active.get_playback_position()
        # Leave a soft tail when switching between recordings with silence at the end.
        if not silent and duration - position < minf(_track_tail, duration * .25) and not _pending:
            step(1)
    for i in 2:
        var p=_players[i]
        # Godot reports playing=false while a live stream is paused.
        if not p.playing and not p.stream_paused:continue
        var goal:=volume if i==_active and not silent else 0.
        var seconds:=_pause_fade if media or paused or volume<=0. else _crossfade
        var gain:=move_toward(float(_gain[i]),goal,maxf(.28,maxf(float(_gain[i]),volume))*dt/seconds)
        if gain<=.0001 and goal==0.:
            if i==_active:
                if not p.stream_paused:p.stream_paused=true
            else:
                p.stop()
                p.stream=null
        elif p.stream_paused:p.stream_paused=false
        if _gain[i]!=gain:
            p.volume_db=linear_to_db(maxf(.0001,gain))
            _gain[i]=gain


