extends Node
## Mirror a hosted desktop app on the selected monitor.
var app
var db
# Priority on a physical monitor: live mirror, task postcard,
# then an illustration for the selected desktop app.
const Desktop=preload("res://ui/desktop_apps.gd")
const T3_SUNSET=preload("res://features/activity/t3_sunset.svg")
const WALLPAPERS={
    "t3":T3_SUNSET,
    "browser":preload("res://features/activity/browser_bay.svg"),
    "wechat":preload("res://features/activity/wechat_bay.svg"),
}
var screens:Dictionary={}
var live:=""
var linked:=""
var start_key:=""
var frames:=0
var local_image:ImageTexture

func setup(controller):
    app=controller
    db=controller.db
    app.tick.connect(_tick)
    db.changed.connect(_refresh)
    _update()

func default_app(id:String)->String:
    return Desktop.first(db.objects.get(id,{}))

func is_t3(id:String)->bool:
    return default_app(id)=="t3"

func mirroring()->bool:
    return not live.is_empty()

func _identity()->String:
    if app.mode!="t3" or not app.modules.island_view.showing:return ""
    var client=app.modules.t3
    if not client.joined or not client.live_texture:return ""
    return client.selection

func start_mirror(id:String):
    if mirroring():stop_mirror()
    if not app.stage.nodes.has(id) or db.objects.get(id,{}).get("project","")!=db.active:return
    start_key=_identity()
    if not start_key:
        app.toast(L10n.text("Open a work window first."),"eye")
        return
    live=db.active
    linked=id
    frames=0

func stop_mirror():
    if not mirroring():return
    var old:=linked
    live=""
    linked=""
    local_image=null
    _paint(old)

func _tick(_dt:float):
    if not mirroring() or app.work_focus.active:return
    if live!=db.active or not app.stage.nodes.has(linked) or _identity()!=start_key:
        stop_mirror()
        return
    # The work window and the desk use the same GPU texture.
    var client=app.modules.t3
    if local_image!=client.live_texture:
        local_image=client.live_texture
        app.stage.set_screen(linked,local_image)
    frames=client.presented

func _refresh(ids:Array,_tiles:Array):
    for id in ids:
        if screens.has(id) or db.objects.get(id,{}).get("kind")=="computer":
            _update()
            return

func _paint(id:String):
    if id==linked and local_image:return
    var desired:Texture2D=WALLPAPERS.get(default_app(id))
    if app.stage.screen_source.get(id)!=desired:app.stage.set_screen(id,desired)

func _update():
    var previous:=screens
    screens={}
    for o in db.objects.values():
        if o.kind!="computer":continue
        if not default_app(o.id):continue
        screens[o.id]=true
        _paint(o.id)
    for id in previous:
        if not screens.has(id):_paint(id)

