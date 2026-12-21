extends SceneTree
## Isolated Home Assistant end-to-end fixture. Never reads the user's island.
## All API traffic stays on a fresh 127.0.0.1 port. The bridge automatically
## gives these roots a distinct test credential, cleared on completion.
const Page=preload("res://plugins/bundled/home_assistant/home_assistant.gd")
const U=preload("res://ui/paint.gd")
const HUD=preload("res://ui/hud.gd")
const Props=preload("res://world/props.gd")
const Service=preload("res://runtime/services.gd")

class Memory extends RefCounted:
    var native
    var settings={"query_devices":false}
    var devices={"printers":[],"hubs":[{"name":"Fixture hub"}]}
    var objects:Dictionary={}
    var writes:Array=[]
    func title(id:String)->String:
        return "Puffin Bay" if id=="bay" else objects.get(id,{}).get("name",id)
    func persist(key:String,val:Dictionary)->bool:
        writes.append([key,val.duplicate(true)])
        return true

class Stage extends Node:
    signal regenerated
    var nodes:Dictionary={}
    var rotating:Dictionary={}
    var night:=.4

class Harness extends Node:
    signal tick(delta:float)
    signal screen_change(previous:String,next:String)
    var db:=Memory.new()
    var stage:=Stage.new()
    var ui:=HUD.new()
    var service:=Service.new()
    var work_focus := {"active":false}
    var home:=Page.new()
    var pages:Dictionary={}
    var mode:=""
    var args:Dictionary={}
    var trail:Array=[]
    var notices:Array=[]
    func setup(native):
        db.native=native
        add_child(stage)
        add_child(ui)
        add_child(service)
        service.db=db
        service.auto_query=false
        ui.app=self
        ui.db=db
        ui.screen=U.layer(ui)
        ui.screen.theme=U.theme()
        ui.overlay=U.layer(ui.screen)
        ui.notices=U.layer(ui.screen)
        add_prop("desk","lamp_desk","Reading lamp",1)
        add_prop("fan","fan","Seabreeze fan",0)
        add_prop("pier","lamp","Pier lantern",0)
        add_prop("path","lamp","Garden lantern",0)
        db.objects["stored"]={"id":"stored","name":"In transit","kind":"lamp_desk","holder":"bag"}
        add_child(home)
        home.activate(self,self)
    func register_page(_plugin:String,route:String,draw:Callable):
        pages[route]=draw
    func add_hook(_plugin:String,_hook:StringName,_callback:Callable):
        pass
    func add_prop(id:String,kind:String,title:String,style:int):
        if stage.nodes.has(id):stage.nodes[id].free()
        var obj:=Props.make(kind,style)
        stage.add_child(obj)
        db.objects[id]={"id":id,"kind":kind,"style":style,"name":title,"holder":"","on":"",
            "area":"bay","x":db.objects.size()*1.53,"z":3.,"lit":false}
        stage.nodes[id]=obj
        if kind=="lamp_desk":
            var bulb:=OmniLight3D.new()
            bulb.light_energy=0.
            obj.add_child(bulb)
    func open(page:String,params:Dictionary={}):
        if mode and mode!=page:trail.append([mode,args])
        _go(page,params)
    func _go(page:String,params:Dictionary):
        var old:=mode
        mode=page
        args=params
        screen_change.emit(old,mode)
        redraw()
    func back():
        if trail:
            var prev=trail.pop_back()
            _go(prev[0],prev[1])
        else:close_all()
    func redraw():
        U.clear(ui.overlay)
        if pages.has(mode):pages[mode].call(args)
    func close_all():
        trail.clear()
        _go("",{})
    func toast(message:String,glyph:=""):
        notices.append([message,glyph])
    func _process(delta:float):
        tick.emit(delta)

var host:=Harness.new()
var server:=TCPServer.new()
var stream:StreamPeerTCP
var incoming:=""
var token:=""
var requests:=0
var changes:Array=[]
var errors:=0
var checks:=0
var delayed:=false
var screenshot_dir:=""
var states:={
    "light.desk":{"entity_id":"light.desk","state":"on","attributes":{"friendly_name":"Reading nook",
        "brightness":153,"supported_color_modes":["brightness"]}},
    "fan.bay":{"entity_id":"fan.bay","state":"on","attributes":{"friendly_name":"Studio fan",
        "supported_features":1,"percentage":50,"percentage_step":25}},
    "light.salt":{"entity_id":"light.salt","state":"unavailable","attributes":{"friendly_name":"Salt lamp"}},
    "lock.shed":{"entity_id":"lock.shed","state":"locked","attributes":{"friendly_name":"Shed"}},
}

func _initialize():
    _run.call_deferred()

func _check(good:bool,caption:String):
    checks+=1
    if not good:
        errors+=1
        push_error("Home fixture failed · "+caption)

func _finish(status:int,body:Variant):
    var data:=JSON.stringify(body).to_utf8_buffer()
    var head:="HTTP/1.1 %d Result\r\nConnection: close\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n"%[status,data.size()]
    var response:=head.to_ascii_buffer()
    response.append_array(data)
    stream.put_data(response)
    stream.disconnect_from_host()
    stream=null
    incoming=""

func _serve():
    if not server.is_listening():return
    if not stream:
        if not server.is_connection_available():return
        stream=server.take_connection()
        incoming=""
    stream.poll()
    if stream.get_status()!=StreamPeerTCP.STATUS_CONNECTED:
        stream=null
        return
    var n:=stream.get_available_bytes()
    if n>0:incoming+=stream.get_utf8_string(n)
    if not "\r\n\r\n" in incoming:return
    var parts:=incoming.split("\r\n\r\n",true,1)
    var size:=0
    var authorized:=false
    for line in parts[0].split("\r\n"):
        if line.to_lower().begins_with("content-length:"):size=int(line.get_slice(":",1))
        if line.to_lower().begins_with("authorization:"):
            authorized=line.get_slice(":",1).strip_edges()=="Bearer "+token
    if parts[1].length()<size:return
    requests+=1
    if not authorized:
        _finish(401,{"message":"Unauthorized"})
        return
    var verb:=parts[0].get_slice(" ",0)
    var path:=parts[0].get_slice(" ",1)
    if verb=="GET" and path=="/api/states":
        _finish(200,states.values())
        return
    if verb=="GET" and path.begins_with("/api/states/"):
        var id:=path.trim_prefix("/api/states/")
        _finish(200 if states.has(id) else 404,states.get(id,{}))
        return
    if verb=="POST" and path.begins_with("/api/services/"):
        var payload:Dictionary=JSON.parse_string(parts[1])
        var id:String=payload.entity_id
        changes.append([path,payload])
        if not states.has(id):
            _finish(404,{})
            return
        var device:Dictionary=states[id]
        match path:
            "/api/services/light/turn_on","/api/services/fan/turn_on":
                device.state="on"
                if payload.has("brightness"):device.attributes.brightness=int(payload.brightness)
            "/api/services/light/turn_off","/api/services/fan/turn_off":device.state="off"
            "/api/services/fan/set_percentage":device.attributes.percentage=int(payload.percentage)
            _:
                _finish(400,{})
                return
        _finish(200,[] if delayed else [device])
        return
    _finish(404,{})

func _idle():
    var due:=Time.get_ticks_msec()+9000
    await process_frame
    while host.home.busy and Time.get_ticks_msec()<due:await process_frame
    _check(not host.home.busy,"native response timeout")
    await process_frame

func _snap(label:String):
    if screenshot_dir.is_empty() or DisplayServer.get_name()=="headless":return
    await create_timer(.35).timeout
    await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_png(screenshot_dir.path_join(label+".png"))

func _control(id:String)->Control:
    return host.ui.overlay.find_child(id,true,false) as Control

func _press(id:String):
    var button:=_control(id) as Button
    _check(button!=null and button.is_visible_in_tree() and not button.disabled,"press "+id)
    if button and not button.disabled:button.pressed.emit()
    await _idle()

func _select(entity:String):
    var name:String=states[entity].attributes.friendly_name
    for row in host.home.cards.get_children():
        if row is Button and row.tooltip_text.begins_with(name+"\n"):
            row.pressed.emit()
            break
    _check(host.home.selected==entity,"select "+entity)

func _verify_cleanup():
    var results:Array=[]
    host.service.request("home",{"op":"status"},func(data):results.append(data))
    var due:=Time.get_ticks_msec()+7000
    while not results and Time.get_ticks_msec()<due:await process_frame
    _check(not results.is_empty() and results[0].get("paired",true)==false,"cleared credential")
    if results and results[0].get("paired",false):
        host.service.request("home",{"op":"forget","site":results[0].site},func(data):results.append(data))
        while results.size()<2 and Time.get_ticks_msec()<due:await process_frame

func _done():
    if server.is_listening():server.stop()
    await _verify_cleanup()
    host.free()
    await process_frame
    print("Home Assistant fixture · %d checks, %d errors"%[checks,errors])
    quit(1 if errors else 0)


func _run():
    var native=ClassDB.instantiate("IslandBridge")
    if not native or server.listen(0,"127.0.0.1")!=OK:
        push_error("Home fixture requires IslandBridge and a loopback socket.")
        quit(1)
        return
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--shots="):
            screenshot_dir=arg.trim_prefix("--shots=")
    var base:=ProjectSettings.globalize_path("res://../target/godot/home_test").simplify_path()
    if screenshot_dir:base=screenshot_dir
    var dir:=base.path_join("PuffinBayHomeFixture-"+str(native.uid()))
    DirAccess.make_dir_recursive_absolute(dir)
    var reply:Dictionary=JSON.parse_string(native.configure(dir))
    if not reply.get("ready",false):
        push_error("No isolated fixture root.")
        quit(1)
        return
    token="puffin-fixture-"+str(native.uid())
    process_frame.connect(_serve)
    root.add_child(host)
    host.setup(native)
    create_timer(28.).timeout.connect(func():
        _check(false,"fixture timeout")
        _done()
    )
    host.open("home_assistant")
    await _idle()
    var home:=host.home
    _check(home.form_token!=null and home.form_token.secret,"masked new credential")
    _check(requests==0 and host.db.writes.is_empty(),"no auto-pairing or preference churn")
    if not home.form_token:
        await _done()
        return
    home.form_url.text="http://127.0.0.1:%d"%server.get_local_port()
    home.form_url.text_changed.emit(home.form_url.text)
    await _snap("pair")
    home.form_token.text="puffin-fixture-wrong"
    await _press("ConnectHome")
    _check(requests==0 and home.pair_error!="","HTTP consent before network")
    await _press("TrustLan")
    await _press("ConnectHome")
    _check(requests==1 and home.pair_error.contains("token") and home.form_token.text.is_empty(),"invalid credentials erased")
    home.form_token.text=token
    await _press("ConnectHome")
    _check(home.site!="" and home.address.begins_with("http://127.0.0.1:"),"valid server")
    if not home.site:
        print("Pairing error · ",home.pair_error)
        await _done()
        return
    _check(home.devices.size()==3 and not home.devices.has("lock.shed"),"allowed entities only")
    _check(host.db.devices.hubs.size()==1 and not JSON.stringify(host.db.writes).contains(home.address),"endpoint stored only in credential")
    _check(not JSON.stringify([host.db.writes,host.notices,host.args,host.trail,home.devices]).contains(token),"secret absent from preferences and UI state")
    _check(_control("TogglePower")!=null,"device detail controls")
    if not _control("TogglePower"):
        await _done()
        return
    var search:=_control("FindDevice") as LineEdit
    search.text_changed.emit("nothing matches this")
    _check(not home.selected and _control("TogglePower")==null,"empty search never leaves controls for old target")
    search.text_changed.emit("studio")
    _check(home.selected=="fan.bay","find by friendly name")
    search.text_changed.emit("")
    _select("light.salt")
    _check(_control("TogglePower").disabled and _control("LinkProp").disabled,"offline target disabled")
    _select("light.desk")
    _check(home.slider.value==60. and home.set_button.disabled,"current dimmer")
    await _snap("light")
    await _press("LinkProp")
    _check(_control("Bind_stored")==null and _control("Bind_fan")==null,"only compatible placed props")
    await _snap("links")
    await _press("Bind_desk")
    _check(home.linked("desk") and home.label_for("desk").contains("Reading nook") and not home.linked("fan"),"linked lamp action")
    _check(changes.is_empty(),"never switch by linking")
    var bulb:=host.stage.nodes.desk.find_children("*","OmniLight3D",false,false)[0] as OmniLight3D
    _check(is_equal_approx(bulb.light_energy,.47*.60) and not host.db.objects.desk.lit,"desk bulb follows server")
    var before:=host.db.writes.size()
    home.slider.value=80
    _check(changes.is_empty() and not home.set_button.disabled,"requires apply")
    await _press("ApplyLevel")
    _check(changes.size()==1 and changes[-1][0]=="/api/services/light/turn_on" and changes[-1][1].brightness==204 and changes[-1][1].entity_id=="light.desk","dimmer request")
    _check(is_equal_approx(bulb.light_energy,.47*.80),"actual brightness reflected")
    await _press("TogglePower")
    _check(not bulb.visible and changes[-1][0]=="/api/services/light/turn_off","lamp off")
    await _press("TogglePower")
    _check(bulb.visible and changes[-1][0]=="/api/services/light/turn_on","lamp on")
    await _press("RefreshHome")
    _check(host.db.writes.size()==before,"polling and controls never persist live states")
    await _press("UnlinkProp")
    _check(not home.linked("desk") and bulb.light_energy==0. and changes.size()==3,"unlink restores local lamp")
    await _press("LinkProp")
    var original=host.stage.nodes.pier.material_override
    await _press("Bind_pier")
    var override=host.stage.nodes.pier.material_override
    _check(override!=original and host.stage.nodes.path.material_override==original,"independent lamp shader")
    _check(is_equal_approx(float(override.get_shader_parameter("evening")),.8),"lamp shader intensity")
    Props.Pieces.set_time(.0)
    home._tick(.016)
    _check(home.driven.pier.bulb.visible and home.driven.pier.bulb.light_energy>0.,"linked lantern survives daylight update")
    await _press("UnlinkProp")
    _check(host.stage.nodes.pier.material_override==original,"shared material restored")
    _select("fan.bay")
    await _press("LinkProp")
    await _press("Bind_fan")
    _check(home.linked("fan") and changes.size()==3,"fan mapping has no real side effects")
    var rotor:=host.stage.nodes.fan.get_node("Rotor") as Node3D
    var angle:=rotor.rotation.z
    home._tick(.05)
    _check(not is_equal_approx(angle,rotor.rotation.z),"fan spins")
    home.slider.value=81
    _check(home.edit_level==75,"fan snaps to reported steps")
    await _snap("fan")
    await _press("ApplyLevel")
    _check(changes.size()==4 and changes[-1][0]=="/api/services/fan/set_percentage" and changes[-1][1].percentage==75,"fan speed request")
    host.add_prop("fan","fan","New fan style",1)
    host.stage.regenerated.emit()
    _check(home.driven.fan.node==host.stage.nodes.fan,"recreated prop linked")
    delayed=true
    await _press("TogglePower")
    _check(home.follow_entity=="fan.bay" and _control("TogglePower").disabled,"unconfirmed state waits")
    delayed=false
    home.follow_at=0
    home._tick(.01)
    await _idle()
    _check(changes.size()==5 and changes[-1][0]=="/api/services/fan/turn_off" and not home.spinners.has("fan"),"one read-only follow-up, fan stopped")
    await _press("TogglePower")
    _check(changes.size()==6 and changes[-1][0]=="/api/services/fan/turn_on" and home.spinners.has("fan"),"fan on")
    host.close_all()
    var old_requests:=requests
    before=host.db.writes.size()
    home.deactivate()
    _check(home.driven.is_empty() and home.spinners.is_empty() and host.db.devices.has("home"),
        "Disabling releases prop state and keeps the pairing")
    home.free()
    host.pages.clear()
    home=Page.new()
    host.home=home
    host.add_child(home)
    home.activate(host,host)
    await _idle()
    _check(home.linked("fan") and home.address.begins_with("http://127.0.0.1:") and requests==old_requests,"restored links without auto-polling")
    host.service.auto_query=true
    host.db.settings.query_devices=true
    home.poll_at=0
    home._tick(.016)
    await _idle()
    _check(requests==old_requests+1 and home.spinners.has("fan"),"one linked visible prop polled")
    var fan_state:Dictionary=states["fan.bay"]
    states.erase("fan.bay")
    home.poll_at=0
    home.devices["fan.bay"].seen=-30000
    home._tick(.016)
    await _idle()
    _check(not home.error and home.devices["fan.bay"].state=="unavailable","missing entity isolated")
    states["fan.bay"]=fan_state
    host.service.auto_query=false
    host.db.settings.query_devices=false
    _check(host.db.writes.size()==before,"relaunch and automatic updates preserve preferences")
    host.open("home_assistant",{"id":"fan"})
    await _idle()
    _check(home.selected=="fan.bay" and host.mode=="home_assistant","use mapped prop")
    await _press("RefreshHome")
    await _snap("dashboard")
    host.open("home_reconnect")
    _check(home.form_url.text==home.address and not home.form_url.editable and home.form_token.secret,"same-server token replacement")
    await _press("TrustLan")
    home.form_token.text="invalid-replacement-token"
    await _press("ConnectHome")
    _check(home.pair_error.contains("token") and home.linked("fan"),"bad replacement leaves connection active")
    host.back()
    await _press("RefreshHome")
    _check(not home.error and home.devices["fan.bay"].state=="on","previous credential survived")
    host.open("home_reconnect")
    token="puffin-updated-"+str(native.uid())
    await _press("TrustLan")
    home.form_token.text=token
    await _press("ConnectHome")
    _check(host.mode=="home_assistant" and home.linked("fan") and not home.pair_error,"token update preserves links")
    await _press("RefreshHome")
    _check(not home.error and not JSON.stringify(host.db.writes).contains(token),"new credential works, kept out of preferences")
    server.stop()
    await _press("RefreshHome")
    _check(home.error!="" and _control("TogglePower").disabled and home.linked("fan"),"unreachable server disables controls, keeps links")
    await _snap("offline")
    await _press("DisconnectHome")
    await _snap("disconnect")
    await _press("ForgetHome")
    _check(not home.site and not home.links and not home.driven and not host.db.devices.has("home"),"disconnect drops links")
    _check(host.db.devices.hubs.size()==1 and changes.size()==6,"other device preferences intact")
    await _done()

