extends Node
## Explicit stills and an opt-in mirror of one work surface. A desktop app
## shares its texture only with the selected monitor, never the still archive.
var app
var db
# Priority on a physical monitor: live mirror, user still, task postcard,
# then an illustration for the selected desktop app.
const Desktop=preload("res://ui/desktop_apps.gd")
const T3_SUNSET=preload("res://activity/t3_sunset.svg")
const WALLPAPERS={
    "t3":T3_SUNSET,
    "browser":preload("res://activity/browser_bay.svg"),
    "wechat":preload("res://activity/wechat_bay.svg"),
}
var cards:=preload("res://activity/postcards.gd").new()
var activity:Dictionary={}
var screens:Dictionary={}
var flying:Dictionary={}
var frame:=0
var post_time:=0.
var shots:Dictionary={}
var displayed:Dictionary={}
var pending:=""
var timeout:=0.
var live:=""
var linked:=""
var surface:=""
var start_key:=""
var next_frame:=0.
var started:=false
var frames:=0
var local_image:ImageTexture

func setup(controller):
    app=controller
    db=controller.db
    app.tick.connect(_tick)
    db.changed.connect(_refresh)
    app.service.agent_changed.connect(_on_agent)
    _update()

func default_app(id:String)->String:
    return Desktop.first(db.objects.get(id,{}))

func is_t3(id:String)->bool:
    return default_app(id)=="t3"

func has_shot(key:String)->bool:
    return shots.has(key) or pending==key

func clear(key:String):
    shots.erase(key)
    if pending==key:pending=""
    _update()
    if app.mode=="computer":app.redraw()
    app.toast("Cleared screens in "+db.projects[key].name,"eye")

func send_to_desks(source:String):
    if mirroring():stop_mirror()
    if pending:app.toast("Finishing the previous still.","eye");return
    var reply:Dictionary=JSON.parse_string(db.native.send_screen(source))
    if reply.has("error"):
        app.toast(reply.error,"help")
        return
    pending=db.active
    timeout=11.
    if source=="browser":app.modules.browser.panel("")
    app.toast("Preparing a still for "+db.project().name+"…","eye")

func mirroring()->bool:
    return not live.is_empty()

func _identity()->String:
    if surface!=app.mode or not app.modules.island_view.showing:return ""
    if surface=="t3":
        var client=app.modules.t3
        if not client.joined or not client.live_texture:return ""
        return client.selection
    if surface=="browser":
        var web=app.modules.browser
        if not web.focused or web.empty or not web.state.visible:return ""
        var current:Dictionary=web.active_tab()
        if not current or current.get("loading",true):return ""
        return str(current.id)+" "+current.url
    var editor=app.modules.editor
    if surface=="editor" and editor.showing and editor.active_key==db.active:
        var project:Dictionary=db.project()
        var documents:Array=project.get("files",[])
        var current:int=project.get("current",0)
        return "editor "+(JSON.stringify(documents[current]) if current>=0 and current<documents.size() else "scratch")
    return ""

func start_mirror(source:String,id:String):
    if pending:app.toast("Finishing the previous still.","eye");return
    if mirroring():stop_mirror()
    if not app.stage.nodes.has(id) or db.objects.get(id,{}).get("project","")!=db.active:return
    surface=source
    start_key=_identity()
    if not start_key:
        app.toast("Open the page or editor first.","eye")
        return
    live=db.active
    linked=id
    started=false
    next_frame=0.
    frames=0

func stop_mirror():
    if not mirroring():return
    var old:=linked
    live=""
    surface=""
    linked=""
    started=false
    local_image=null
    _paint(old)

func _live_tick(dt:float):
    if live!=db.active or not app.stage.nodes.has(linked) or _identity()!=start_key:
        stop_mirror()
        return
    if surface=="t3":
        # The same GPU texture is sampled by both the desk and 3D material.
        # The client window itself is never captured twice or saved as a still.
        var client=app.modules.t3
        if local_image!=client.live_texture:
            local_image=client.live_texture
            app.stage.set_screen(linked,local_image)
        frames=client.presented
        return
    if not started:
        next_frame-=dt
        if next_frame>0.:return
        var reply:Dictionary=JSON.parse_string(db.native.send_screen(surface))
        if reply.has("error"):stop_mirror();return
        started=true
        timeout=6.
        return
    var bytes:PackedByteArray=db.native.read_screen()
    timeout-=dt
    if bytes.is_empty() and timeout>0.:return
    started=false
    next_frame=.95
    var img=Image.new()
    if bytes.size()<3 or img.load_jpg_from_buffer(bytes)!=OK:
        stop_mirror()
        app.toast("This view could not be mirrored.","help")
        return
    img.generate_mipmaps()
    if local_image and local_image.get_size()==Vector2(img.get_size()):
        local_image.update(img)
    else:
        local_image=ImageTexture.create_from_image(img)
        app.stage.set_screen(linked,local_image)
    frames+=1

func _tick(dt:float):
    if flying and not get_viewport().disable_3d:
        post_time+=dt
        if post_time>=.25:
            post_time=fmod(post_time,.25)
            frame=(frame+1)%8
            for id in flying:
                if id!=linked and app.stage.nodes.has(id):_paint(id)
    if mirroring():
        if not app.work_focus.active:_live_tick(dt)
        return
    if not pending:return
    var bytes:PackedByteArray=db.native.read_screen()
    timeout-=dt
    if bytes.is_empty() and timeout>0.:return
    var key=pending
    pending=""
    var img=Image.new()
    if bytes.size()<3 or img.load_jpg_from_buffer(bytes)!=OK:
        app.toast("This surface could not be shown.","help")
        return
    img.generate_mipmaps()
    shots[key]=ImageTexture.create_from_image(img)
    _update()
    var count=0
    for k in displayed.values():
        if k==key:count+=1
    if count:app.toast("Still on %d screen%s  ·  Clear from any linked computer"%[count,"" if count==1 else "s"],"eye")
    else:app.toast("Still ready  ·  Assign a computer to this corner.","eye")

func _refresh(ids:Array,_tiles:Array):
    for id in ids:
        if screens.has(id) or db.objects.get(id,{}).get("kind")=="computer":
            _update()
            return

func _on_agent(key:String):
    var state:=""
    if app.service.turns.has(key):state="busy"
    elif app.service.unseen.has(key):state="new" if app.service.unseen[key].state=="Done" else "stopped"
    if activity.get(key,"")==state:return
    if state:activity[key]=state
    else:activity.erase(key)
    _update()

func _paint(id:String):
    if id==linked and local_image:return
    var key:String=screens.get(id,"")
    var desired:Texture2D=shots.get(key)
    if desired==null and activity.has(key):
        desired=cards.picture(activity[key],int(db.objects[id].style),frame)
    if desired==null:desired=WALLPAPERS.get(default_app(id))
    if app.stage.screen_source.get(id)!=desired:app.stage.set_screen(id,desired)

func _update():
    var previous:=screens
    screens={}
    displayed.clear()
    flying.clear()
    for o in db.objects.values():
        if o.kind!="computer":continue
        var key:String=o.get("project","")
        if shots.has(key):displayed[o.id]=key
        elif activity.has(key):
            if activity[key]=="busy":flying[o.id]=true
        elif not default_app(o.id):continue
        screens[o.id]=key
        _paint(o.id)
    for id in previous:
        if not screens.has(id):_paint(id)
    if not activity:cards.clear()

