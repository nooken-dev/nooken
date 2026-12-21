extends Node
## Spatial ambience and its work-focus mix run even without a music source.
const Config := preload("res://config/game_config.gd")
const DESKS=["t3","browser","codex","chats","chat_preview","models","message_content","codex_tasks","codex_files","review_patch","board","reader","table","drawer","document_link","rename_chat"]
const SHEETS=["quick_find","projects","corner_form","corner_sites","confirm_quit","help","item","send_to","rename","search","organize","shelve","archive"]
var app
var db
var sound
var _things := {}
var _next_scan := 0.
var _wind_timer:=0.
var _close_shrub:=false
var _pond_range:=Vector2(1.4,5.)
var _chime_range:=Vector2(1.,7.)
var _water_range:=Vector2(.85,2.95)
var _shrub_distance:=1.04
var _scan_interval:=.085
var _desk_scan_interval:=.24


func setup(game) -> void:
    app = game
    db = game.db
    sound = game.sound
    app.stage.regenerated.connect(_refresh_places)
    db.changed.connect(_edited)
    app.screen_change.connect(_screen_changed)
    app.tick.connect(_tick)
    if app.feeds.nested: app.monitors.mode_changed.connect(_focus_changed)
    Config.watch(self, ["audio.spatial"], _apply_spatial_config)
    _apply_spatial_config()
    _refresh_places()


func _screen_changed(_previous: String, _next: String) -> void:
    _focus_changed()


func _tick(delta: float) -> void:
    if app.work_focus.active: return
    _next_scan -= delta
    _wind_timer -= delta
    if _next_scan > 0.: return
    _next_scan = _desk_scan_interval if sound.working else _scan_interval
    _mix_places()


func _apply_spatial_config() -> void:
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

func _edited(ids:Array,_tiles:Array):
    if ids:_refresh_places.call_deferred()

func _refresh_places():
    if not is_instance_valid(app) or not is_instance_valid(app.stage):return
    _things.clear()
    for id in app.stage.nodes:
        var k=db.objects.get(id,{}).get("kind","")
        if k in ["koi_pond","rose_arch","bush","hedge"]:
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
    for source: Vector3 in app.plugins.call_hook(&"mechanical_ambience",[point,right]):
        motor=maxf(motor,source.x)
        weight.y+=source.y
        side.y+=source.z
    var shrub:=false
    for id in _things:
        var node=app.stage.nodes.get(id)
        if not is_instance_valid(node) or not node.is_inside_tree():continue
        var offset:Vector3=node.global_position-point
        var d:=offset.length()
        var bearing:=.63*offset.dot(right)/maxf(1.25,d)
        match _things[id]:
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
    sound.set_focus(_working(app.mode))

func _working(now:String)->bool:
    if app.feeds.nested:
        if app.monitors.mode==app.monitors.Mode.USE or app.args.has("return_window"):return true
        if now=="window_name" and app.trail and app.trail.back()[1].has("return_window"):return true
    var i:int=app.trail.size()
    while i and now in SHEETS:
        i-=1
        now=app.trail[i][0]
    return now in DESKS or true in app.plugins.call_hook(&"work_audio_page", [now])
