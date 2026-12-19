extends Node
## Optional Home Assistant panel. Bindings live in devices preferences. Live
## readings only drive the current scene, never the island's object history.
const U=preload("res://ui/paint.gd")
const PAGES=["home_assistant","home_reconnect","home_disconnect","home_link"]
const LIGHTS=["lamp_desk","lamp","wall_light"]
const WARM=&"smarthome.warm"
const PEACH=&"smarthome.peach"
const BRICK=&"smarthome.brick"
const COOL=&"smarthome.cool"
const REFRESH_MS=25000
const STALE_MS=90000
var app
var ui
var db
var site:=""
var address:=""
var links:Dictionary={}
var devices:Dictionary={}
var selected:=""
var context:=""
var busy:=""
var checked:=false
var error:=""
var pair_error:=""
var query:=""
var poll_at:=0
var listed_at:=-REFRESH_MS
var follow_at:=0
var follow_entity:=""
var driven:Dictionary={}
var spinners:Dictionary={}
var list_limit:=40
var icons:Dictionary={}
var form_url:LineEdit
var form_token:LineEdit
var form_consent:CheckBox
var form_warning:HBoxContainer
var form_submit:Button
var form_feedback:Label
var cards:VBoxContainer
var detail:VBoxContainer
var indicator:Label
var reload_button:Button
var reconnect_button:Button
var disconnect_button:Button
var slider:HSlider
var chosen_level:Label
var set_button:Button
var edit_level:=-1

func setup(controller):
    app=controller
    ui=app.ui
    db=app.db
    app.pages.merge({"home_assistant":show_devices,"home_reconnect":_reconnect,
        "home_link":_link_picker,"home_disconnect":_disconnect})
    app.stage.regenerated.connect(_sync)
    app.tick.connect(_tick)
    app.screen_change.connect(_change)
    var saved=db.devices.get("home")
    if saved is Dictionary and saved.get("site","") is String and saved.get("links") is Dictionary:
        site=saved.site
        for key in saved.links:
            var entity=saved.links[key]
            if key is String and entity is String and _compatible(key,entity):
                links[key]=entity
        if site and links:
            _missing_links(-REFRESH_MS)
            _request("status")

func _change(before:String,after:String):
    if before in PAGES:
        if is_instance_valid(form_token):form_token.text=""
        if after not in PAGES:
            query=""
            list_limit=40
            context=""
            edit_level=-1
            pair_error=""

func _kind(id:String)->String:
    if not db.objects.has(id):return ""
    var kind:String=db.objects[id].kind
    if kind=="fan":return "fan"
    return "light" if kind in LIGHTS else ""

func _compatible(id:String,entity:String)->bool:
    var kind:=_kind(id)
    return not kind.is_empty() and entity.begins_with(kind+".")

func linked(id:String)->bool:
    return not site.is_empty() and links.has(id) and _compatible(id,links[id])

func label_for(id:String)->String:
    if not linked(id):return ""
    var data:Dictionary=devices.get(links[id],{})
    return "Control · "+str(data.get("name",db.title(id))).left(32)

func _save()->bool:
    var content:Dictionary=db.devices.duplicate(true)
    if site:
        content.home={"site":site,"links":links.duplicate()}
    else:
        content.erase("home")
    if content==db.devices:return true
    if not db.persist("devices",content):
        app.toast("Couldn’t save these device links.","help")
        return false
    db.devices=content
    return true

func _bind(id:String,entity:String):
    if busy or not site or not devices.has(entity) or not _compatible(id,entity):return
    if db.objects[id].get("holder","") or links.has(id) or links.find_key(entity)!=null:return
    var previous:=links.duplicate()
    links[id]=entity
    if not _save():
        links=previous
        return
    _sync()
    app.toast("Linked "+db.title(id)+" · "+devices[entity].name,"link")
    app.back()

func _unlink(id:String):
    if busy or not links.has(id):return
    var previous:String=links[id]
    links.erase(id)
    if not _save():
        links[id]=previous
        return
    _sync()
    _update()
    app.toast("Link removed. Your real device hasn’t changed.","link")

# Scene instances are recreated when a prop moves or the player changes rooms.
# Keep the original materials intact for all other props of the same style.
func _release(id:String):
    var item:Dictionary=driven[id]
    driven.erase(id)
    spinners.erase(id)
    if not is_instance_valid(item.node) or app.stage.nodes.get(id)!=item.node:return
    var local:Dictionary=db.objects.get(id,{})
    if item.kind=="fan":
        if local.get("lit",false):app.stage.rotating[id]=item.rotor
        else:app.stage.rotating.erase(id)
    elif item.kind=="wall_light":
        item.bulb.light_energy=.77
        preload("res://interiors/interiors.gd").set_lit(item.node,local.get("lit",true))
    elif item.kind=="lamp":
        item.node.material_override=item.original
        item.bulb.light_energy=item.power*float(app.stage.night)
        item.bulb.visible=app.stage.night>.05
    else:
        item.bulb.visible=true
        item.bulb.light_energy=.47 if local.get("lit",true) else 0.

func _sync():
    for id in driven.keys():
        var item:Dictionary=driven[id]
        if not is_instance_valid(item.node) or not linked(id) or app.stage.nodes.get(id)!=item.node or item.entity!=links[id]:
            _release(id)
    for id in links:
        if not linked(id) or not app.stage.nodes.has(id):continue
        var data:Dictionary=devices.get(links[id],{})
        if data.get("state","unavailable")=="unavailable":continue
        var node:Node3D=app.stage.nodes[id]
        var kind:String=db.objects[id].kind
        if not driven.has(id):
            var item={"node":node,"kind":kind,"entity":links[id]}
            if kind=="fan":
                item.rotor=node.get_node_or_null("Rotor")
                if not item.rotor:continue
                app.stage.rotating.erase(id)
            else:
                var lights:=node.find_children("*","OmniLight3D",false,false)
                if lights.is_empty():continue
                item.bulb=lights[0]
                item.power=.77 if kind=="wall_light" else .47
                if kind=="lamp":
                    item.power=float(item.bulb.get_meta("strength",1.38))
                    if not node is MeshInstance3D:continue
                    item.original=(node as MeshInstance3D).material_override
                    if not item.original is ShaderMaterial:continue
                    (node as MeshInstance3D).material_override=item.original.duplicate()
            driven[id]=item
        var part:Dictionary=driven[id]
        var amount:=clampf(float(data.level)*.01,.01,1.) if data.state=="on" else 0.
        if kind=="fan":
            if amount>0.:spinners[id]=10.6*(.18+.82*amount)
            else:spinners.erase(id)
        else:
            part.amount=amount
            if kind=="wall_light":preload("res://interiors/interiors.gd").set_lit(node,amount>0.)
            _apply_light(part)
            if kind=="lamp":(node as MeshInstance3D).material_override.set_shader_parameter("evening",amount)

func _apply_light(part:Dictionary):
    var amount:float=part.amount
    var bulb:OmniLight3D=part.bulb
    var energy:float=part.power*amount
    if not is_equal_approx(bulb.light_energy,energy):bulb.light_energy=energy
    if bulb.visible!=(amount>0.):bulb.visible=amount>0.

func _animate(dt:float):
    for id in spinners:
        var rotor:Node3D=driven[id].rotor
        if is_instance_valid(rotor):rotor.rotate_z(dt*float(spinners[id]))
    # The daylight system can reset outdoor bulbs on a clock tick. Reassert
    # changed levels without modifying global materials or writing preferences.
    for id in driven:
        var item:Dictionary=driven[id]
        if item.kind=="lamp" and item.has("amount") and is_instance_valid(item.bulb):
            _apply_light(item)

func _tick(dt:float):
    if not site:return
    if not app.work_focus.active:_animate(dt)
    if busy or not checked:return
    var now:=Time.get_ticks_msec()
    if follow_entity and now>=follow_at:
        var target:=follow_entity
        follow_entity=""
        _request("read",{"entity":target})
        return
    if now<poll_at or error or app.mode in ["home_disconnect","home_reconnect","home_link"]:return
    if app.mode=="home_assistant":
        if edit_level>=0 and _stale(devices.get(selected,{})):edit_level=-1
        if edit_level<0:
            _request("refresh")
            _update()
    elif app.service.auto_query and db.settings.get("query_devices",true):
        # Only poll one explicitly linked, visible prop between visits.
        poll_at=now+6000
        var oldest:=now-REFRESH_MS
        var target:=""
        for id in links:
            if not app.stage.nodes.has(id):continue
            var seen:=int(devices.get(links[id],{}).get("seen",-REFRESH_MS))
            if seen<=oldest:
                oldest=seen
                target=links[id]
        if target:_request("read",{"entity":target})

func _request(op:String,data:Dictionary={}):
    if busy:return
    busy=op
    var args:Dictionary=data.duplicate()
    args.op=op
    args.site=site
    var entity:String=args.get("entity","")
    if app.mode=="home_assistant" and is_instance_valid(reload_button):
        reload_button.disabled=true
        reconnect_button.disabled=true
        disconnect_button.disabled=true
        if op=="control":indicator.text="Waiting for Home Assistant…"
        elif op in ["read","refresh"]:indicator.text="Checking…"
    app.service.request("home",args,_finished.bind(op,entity))
    # Keep credentials out of callbacks and page history.
    args.erase("token")

func _missing_links(seen:int):
    for prop in links:
        var id:String=links[prop]
        if not devices.has(id):
            devices[id]={"entity":id,"name":id,"kind":_kind(prop),"state":"unavailable",
                "level":0,"step":1,"adjustable":false,"seen":seen,"stamp":"Not listed"}

func _remember(data:Dictionary):
    if not data.get("entity",""):return
    data.seen=Time.get_ticks_msec()
    data.stamp=Time.get_time_string_from_system()
    devices[data.entity]=data

func _finished(result:Dictionary,op:String,entity:String):
    busy=""
    if op=="status":checked=true
    if result.has("error"):
        var reason:String=result.error
        if op=="pair":
            pair_error=reason
            if is_instance_valid(form_feedback) and form_feedback.is_inside_tree():_form_state(false)
            elif app.mode in PAGES:app.toast(reason,"help")
            return
        if op=="forget":
            if app.mode=="home_disconnect":app.redraw()
            app.toast(reason,"help")
            return
        error=reason
        follow_entity=""
        if op=="status":_redraw()
        else:_update()
        return
    error=""
    pair_error=""
    if not result.get("paired",false):
        site=""
        address=""
        links.clear()
        devices.clear()
        selected=""
        follow_entity=""
        _sync()
        _save()
        if op=="forget":
            app.toast("Disconnected from Home Assistant.","check")
            if app.mode=="home_disconnect":app.back()
            else:_redraw()
        else:_redraw()
        return
    if op in ["pair","status"]:
        if site!=result.site:
            links.clear()
            devices.clear()
            selected=""
            follow_entity=""
        site=result.site
        address=result.url
        checked=true
        _save()
    elif result.get("site","")!=site:return
    if result.has("devices"):
        listed_at=Time.get_ticks_msec()
        devices.clear()
        for item in result.devices:_remember(item)
        _missing_links(listed_at)
    if result.has("device"):_remember(result.device)
    if op=="control":
        edit_level=-1
        if result.get("pending",false):
            follow_entity=entity
            follow_at=Time.get_ticks_msec()+1500
    poll_at=Time.get_ticks_msec()+(REFRESH_MS if app.mode=="home_assistant" else 6000)
    _sync()
    if op=="pair":
        app.toast("Home Assistant connected.","check")
        if app.mode=="home_reconnect":app.back()
        else:_redraw()
    elif op=="status":
        if app.mode=="home_assistant":_redraw()
        else:poll_at=0
    else:_update()

func _redraw():
    if app.mode=="home_assistant":app.redraw()

func _stale(item:Dictionary)->bool:
    return not error.is_empty() or Time.get_ticks_msec()-int(item.get("seen",0))>STALE_MS

func _send(entity:String,action:String,level:=0):
    if app.mode!="home_assistant" or busy or selected!=entity:return
    var item:Dictionary=devices.get(entity,{})
    if not item or _stale(item) or item.state=="unavailable" or follow_entity==entity:
        app.toast("Refresh this device first.","reload")
        return
    _request("control",{"entity":entity,"action":action,"level":level})
    _details()


func _window(title:String,width:int,height:int,subtitle:="")->VBoxContainer:
    var screen:=get_viewport().get_visible_rect().size
    var frame:VBoxContainer=ui.window(title,mini(width,int(screen.x)-46),mini(height,int(screen.y)-46),subtitle)
    var head:=frame.get_child(0)
    var picture:=U.texture(head,ui.badge("devices"),51)
    head.move_child(picture,1 if app.trail else 0)
    return frame

func _mark(key:String)->Texture2D:
    const ROLES := {
        "grabber": &"smarthome.grabber",
        "grabber_highlight": &"smarthome.grabber_hover",
        "grabber_disabled": &"smarthome.grabber_disabled",
    }
    var fill := U.svg_color(&"smarthome.control_fill")
    var geometry := '<circle cx="13" cy="13" r="10" fill="%s" stroke="%s" stroke-width="4"/>' % [fill,U.svg_color(ROLES.get(key,ROLES.grabber))]
    if key == "unchecked":
        geometry = '<rect x="3" y="3" width="20" height="20" rx="6" fill="%s" stroke="%s" stroke-width="2"/>' % [fill,U.svg_color(&"smarthome.checkbox_border")]
    if key == "checked":
        geometry = '<rect x="2" y="2" width="22" height="22" rx="6" fill="%s"/><path d="M7 13l4 4 8-9" stroke="%s" stroke-width="3" fill="none" stroke-linecap="round" stroke-linejoin="round"/>' % [U.svg_color(&"smarthome.checkbox_selected"),U.svg_color(&"smarthome.checkbox_tick")]
    var cached: Array = icons.get(key, [])
    if not cached.is_empty() and cached[0] == geometry: return cached[1]
    var mark := Image.new()
    mark.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="26" height="26">'+geometry+'</svg>')
    mark.fix_alpha_edges()
    var texture: ImageTexture = cached[1] if not cached.is_empty() else ImageTexture.create_from_image(mark)
    if not cached.is_empty(): texture.update(mark)
    icons[key] = [geometry,texture]
    return texture

func _pair_form():
    var frame:=_window("Reconnect Home Assistant" if site else "Home Assistant",792,618)
    var scroll:=U.scroll(frame)
    var body:=U.col(scroll,10)
    U.stretch(body)
    var banner:=U.sheet(body,COOL,23,18,10,0)
    var row:=U.row(banner,12)
    U.texture(row,U.Art.icon("lamp_desk",1),86)
    var intro:=U.col(row,2)
    U.stretch(intro)
    U.txt(intro,"Your lights and fans",23,U.DARK,940)
    U.wrap(U.txt(intro,"Check real devices from your phone, or link them to lamps and fans around the island.",17,U.DARK,740))
    U.texture(row,U.Art.icon("fan",0),86)
    U.gap(body,1,1)
    U.txt(body,"Server address",18,U.INK,890)
    form_url=U.input(body,"https://home.example.org  or  http://homeassistant.local:8123",address)
    form_url.name="HomeAddress"
    form_url.max_length=512
    form_url.text_changed.connect(_scheme)
    form_url.text_submitted.connect(func(_value):form_token.grab_focus())
    U.txt(body,"Long-lived access token",18,U.INK,890)
    form_token=U.input(body,"Paste your token here")
    form_token.name="HomeToken"
    form_token.secret=true
    form_token.max_length=2048
    form_token.text_submitted.connect(func(_value):_pair())
    U.wrap(U.txt(body,"In Home Assistant, go to your profile → Security → Long-lived access tokens. The game stores your token in Windows Credential Manager.",16,U.SOFT,730))
    form_warning=U.row(body,8)
    form_consent=CheckBox.new()
    form_consent.name="TrustLan"
    form_consent.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    form_consent.tooltip_text="Allow an unencrypted connection on this private network"
    for state in ["checked","unchecked"]:
        U.bind_appearance(form_consent,NodePath("theme_override_icons/"+state),_mark.bind(state))
        U.bind_appearance(form_consent,NodePath("theme_override_icons/"+state+"_disabled"),_mark.bind(state))
    form_warning.add_child(form_consent)
    var consent_label:=U.wrap(U.txt(form_warning,"I trust this private network. HTTP sends my token without encryption.",16,BRICK,810))
    consent_label.mouse_filter=Control.MOUSE_FILTER_STOP
    consent_label.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    consent_label.gui_input.connect(func(event):
        if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed and not form_consent.disabled:
            form_consent.button_pressed=not form_consent.button_pressed
    )
    form_feedback=U.wrap(U.txt(body,"",16,BRICK,840))
    var actions:=U.row(frame,11)
    if not address and error:
        U.button(actions,"Clear saved connection",app.open.bind("home_disconnect"),PEACH,BRICK,"trash",48)
    else:
        U.button(actions,"Back",app.back,U.FOG,U.INK,"back",48)
    U.gap(actions)
    form_submit=U.button(actions,"Connect",_pair,U.PINE,U.WHITE,"link",51,25)
    form_submit.name="ConnectHome"
    _scheme(form_url.text)
    _form_state(not busy.is_empty())
    if not form_submit.disabled:
        if address:form_token.grab_focus.call_deferred()
        else:form_url.grab_focus.call_deferred()

func _scheme(value:String):
    form_warning.visible=value.strip_edges().to_lower().begins_with("http://")
    form_consent.button_pressed=false

func _form_state(pending:bool):
    form_url.editable=not pending and address.is_empty()
    form_token.editable=not pending
    form_consent.disabled=pending
    form_submit.disabled=pending
    form_submit.text="Checking…" if pending else ("Update token" if address else "Connect")
    form_feedback.text=pair_error if pair_error else (error if not address else "")
    form_feedback.visible=not form_feedback.text.is_empty()

func _pair():
    if busy or app.mode not in ["home_assistant","home_reconnect"]:return
    pair_error=""
    if form_url.text.strip_edges().is_empty():
        pair_error="Enter the address of your Home Assistant server."
        form_url.grab_focus()
    elif form_token.text.strip_edges().is_empty():
        pair_error="Paste your Home Assistant token."
        form_token.grab_focus()
    elif form_warning.visible and not form_consent.button_pressed:
        pair_error="Use HTTPS or confirm that you trust this private network."
    if pair_error:
        _form_state(false)
        return
    var input:={"url":form_url.text.strip_edges(),"token":form_token.text.strip_edges(),
        "allow_http":form_warning.visible and form_consent.button_pressed}
    form_token.text=""
    _form_state(true)
    _request("pair",input)
    input.clear()

func _reconnect(_params:Dictionary):
    pair_error=""
    _pair_form()

func _disconnect(_params:Dictionary):
    var frame:=_window("Disconnect this home?",676,358)
    var body:=U.col(U.scroll(frame),13)
    U.stretch(body)
    var banner:=U.sheet(body,PEACH,22,17,13,0)
    var info:=U.row(banner,12)
    U.glyph(info,"lock",35,BRICK)
    U.wrap(U.txt(info,"This removes the saved token from this PC and unlinks your island props. Your real devices stay as they are.",18,BRICK,810))
    if address:U.trim(U.txt(body,address,17,U.DARK,840))
    U.wrap(U.txt(body,"You can also revoke this token in your Home Assistant profile under Security.",17,U.SOFT,740))
    var buttons:=U.row(frame,12)
    U.stretch(U.button(buttons,"Keep connected",app.back,U.FOG,U.INK,"back",49))
    var remove:=U.button(buttons,"Disconnect",_forget,BRICK,U.WHITE,"trash",49)
    U.stretch(remove)
    remove.name="ForgetHome"
    remove.disabled=not busy.is_empty()

func _forget():
    if app.mode!="home_disconnect" or busy:return
    _request("forget")
    app.redraw()

func show_devices(params:Dictionary):
    context=params.get("id","")
    if not checked:
        var waiting:=_window("Home Assistant",668,240)
        U.stretch(U.txt(waiting,"Checking the saved connection…",19,U.SOFT,780,HORIZONTAL_ALIGNMENT_CENTER),true)
        if not busy:_request("status")
        return
    if not site or not address:
        _pair_form()
        return
    if params.has("entity"):selected=params.entity
    elif linked(context):selected=links[context]
    elif context and _kind(context):
        for id in devices:
            if devices[id].kind==_kind(context):
                selected=id
                break
    var frame:=_window("Home Assistant",1070,658)
    var head:=frame.get_child(0)
    var refresh:=U.row(head,10)
    head.move_child(refresh,head.get_child_count()-2)
    indicator=U.txt(refresh,"",16,U.SOFT,800)
    reload_button=U.button(refresh,"Refresh",_refresh,U.MINT,U.PINE,"reload",44)
    reload_button.name="RefreshHome"
    var body:=U.row(frame,17)
    U.stretch(body,true)
    var side:=U.col(body,11)
    side.custom_minimum_size.x=clampf(get_viewport().get_visible_rect().size.x*.264,230.,316.)
    var filter:=U.input(side,"Find a light or fan",query,45)
    filter.name="FindDevice"
    filter.text_changed.connect(_filter)
    cards=U.col(U.scroll(side,85),7)
    U.stretch(cards)
    var panel:=U.sheet(body,U.WHITE,26,20,17,0)
    U.stretch(panel,true)
    detail=U.col(U.scroll(panel),14)
    U.stretch(detail)
    var footer:=U.row(frame,10)
    var insecure:=address.begins_with("http://")
    U.glyph(footer,"wifi" if insecure else "lock",21,BRICK if insecure else U.PINE)
    var host:=U.trim(U.txt(footer,address,16,U.SOFT,780))
    host.tooltip_text=address
    reconnect_button=U.button(footer,"Update token",app.open.bind("home_reconnect"),U.FOG,U.INK,"lock",43,14,15,16)
    disconnect_button=U.button(footer,"Disconnect",app.open.bind("home_disconnect"),PEACH,BRICK,"",43,14,15,16)
    disconnect_button.name="DisconnectHome"
    if not busy and not error and Time.get_ticks_msec()-listed_at>=REFRESH_MS:
        _request("refresh")
    _update()

func _refresh():
    if busy:return
    edit_level=-1
    follow_entity=""
    _request("refresh")
    _update()

func _filter(text:String):
    query=text
    list_limit=40
    _list()
    _details()

func _select(entity:String):
    selected=entity
    app.args.entity=entity
    edit_level=-1
    _list()
    _details()

func _update():
    if app.mode!="home_assistant" or not is_instance_valid(cards) or not cards.is_inside_tree():return
    var pending:=not busy.is_empty()
    indicator.text="Checking…" if pending else ("Offline" if error else "%d devices"%devices.size())
    reload_button.disabled=pending
    reconnect_button.disabled=pending
    disconnect_button.disabled=pending
    _list()
    _details()

func _row(parent:Control,title:String,info:String,kind:String,style:int,choose:Callable,current:bool)->Button:
    var button:=U.button(parent,"",choose,U.MINT if current else U.WHITE,U.INK,"",78,0,18)
    var line:=U.row(button,9)
    U.fill(line,8)
    U.texture(line,U.Art.icon(kind,style),58)
    var words:=U.col(line,2,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(words)
    U.trim(U.txt(words,title,18,U.PINE if current else U.INK,900))
    U.trim(U.txt(words,info,15,U.SOFT,760))
    if current:U.glyph(line,"check",23,U.PINE)
    button.tooltip_text=title+"\n"+info
    return button

func _state(data:Dictionary)->String:
    if data.state=="unavailable":return "Unavailable"
    if _stale(data):return "Last seen · "+str(data.stamp)
    if data.state=="off":return "Off"
    return "On · %d%%"%int(data.level) if data.adjustable else "On"

func _list():
    U.clear(cards)
    var visible_ids:Array=[]
    for id in devices:
        var data:Dictionary=devices[id]
        if not query or query.to_lower() in (str(data.name)+" "+id).to_lower():visible_ids.append(id)
    if not visible_ids:
        edit_level=-1
        selected=""
        U.wrap(U.txt(cards,"Looking for devices…" if busy else ("No matches" if query else "No lights or fans found."),17,U.SOFT,770))
        return
    if selected not in visible_ids:
        selected=visible_ids[0]
        edit_level=-1
    var shown:=visible_ids.slice(0,list_limit)
    if selected not in shown:shown.push_front(selected)
    for id in shown:
        var data:Dictionary=devices[id]
        var info:=("Offline" if _stale(data) else _state(data))+("  ·  Linked" if links.find_key(id)!=null else "")
        _row(cards,data.name,info,"fan" if data.kind=="fan" else "lamp_desk",0 if data.kind=="fan" else 1,_select.bind(id),selected==id)
    if shown.size()<visible_ids.size():
        U.button(cards,"Show more",_more,U.MINT,U.PINE,"down",42)

func _more():
    list_limit+=40
    _list()

func _details():
    U.clear(detail)
    if error:
        var warning:=U.row(U.sheet(detail,PEACH,18,16,10,0),9)
        U.glyph(warning,"wifi",24,BRICK)
        U.wrap(U.txt(warning,error,16,BRICK,840))
    if not devices.has(selected):
        if error:return
        var empty:=U.col(detail,9,BoxContainer.ALIGNMENT_CENTER)
        U.gap(empty,1,40)
        var art:=U.row(empty,0,BoxContainer.ALIGNMENT_CENTER)
        U.texture(art,U.Art.icon("lamp_desk",1),126)
        U.texture(art,U.Art.icon("fan",0),126)
        var desc:="Pair lights or fans with Home Assistant, then refresh."
        if busy:desc="Checking your home…"
        elif query:desc="Try another name or entity ID."
        U.wrap(U.txt(empty,desc,18,U.SOFT,830,HORIZONTAL_ALIGNMENT_CENTER))
        return
    var data:Dictionary=devices[selected]
    var fan:bool=data.kind=="fan"
    var pending:bool=selected==follow_entity
    var stale:=_stale(data)
    var disabled:bool=stale or pending or data.state=="unavailable" or not busy.is_empty()
    var hero:=U.row(U.sheet(detail,COOL if fan else WARM,23,17,5,0),12)
    U.texture(hero,U.Art.icon("fan" if fan else "lamp_desk",0 if fan else 1),116)
    var caption:=U.col(hero,1,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(caption)
    var name_label:=U.trim(U.txt(caption,data.name,26,U.DARK,940))
    name_label.tooltip_text=data.name
    var entity_label:=U.trim(U.txt(caption,data.entity,16,U.SOFT,760))
    entity_label.tooltip_text=data.entity
    var flag:=U.row(caption)
    var status:="Waiting for device…" if pending else _state(data)
    U.badge(flag,status,U.WHITE,U.PINE if not stale and data.state=="on" else U.SOFT,16)
    var power:=U.row(detail)
    var words:=U.col(power,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(words)
    U.trim(U.txt(words,"Real fan" if fan else "Real light",20,U.INK,910))
    U.trim(U.txt(words,"Checked at "+data.stamp if data.stamp!="Not listed" else "No longer listed",16,U.SOFT,740))
    var on:bool=data.state=="on"
    var toggle:=U.button(power,"Turn off" if on else "Turn on",_send.bind(selected,"off" if on else "on"),U.PINE,U.WHITE,"",48,23)
    toggle.name="TogglePower"
    toggle.disabled=disabled
    if data.adjustable and on and float(data.step)<100.:
        var level:=U.col(detail,1)
        var tag:=U.row(level,8)
        U.txt(tag,"Speed" if fan else "Brightness",18,U.INK,860)
        chosen_level=U.txt(tag,"",18,U.PINE,940)
        var adjust:=U.row(level,16)
        slider=HSlider.new()
        slider.name="HomeLevel"
        slider.min_value=maxf(1.,float(data.step))
        slider.max_value=100
        slider.step=slider.min_value
        for shape in ["grabber","grabber_highlight","grabber_disabled"]:
            U.bind_appearance(slider,NodePath("theme_override_icons/"+shape),_mark.bind(shape))
        slider.custom_minimum_size=Vector2(84,40)
        slider.add_theme_stylebox_override("slider",U.plate(U.FOG,6,0,5))
        slider.add_theme_stylebox_override("grabber_area",U.plate(U.TEAL,6,0,5))
        slider.add_theme_stylebox_override("grabber_area_highlight",U.plate(U.PINE,6,0,5))
        slider.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        slider.scrollable=false
        slider.editable=not disabled
        adjust.add_child(slider)
        U.stretch(slider)
        slider.value=edit_level if edit_level>0 else int(data.level)
        chosen_level.text="%d%%"%roundi(slider.value)
        set_button=U.button(adjust,"Apply",_apply_level.bind(selected),U.MINT,U.PINE,"check",43)
        set_button.name="ApplyLevel"
        set_button.disabled=disabled or roundi(slider.value)==int(data.level)
        slider.value_changed.connect(_level.bind(float(data.step)))
    U.gap(detail,1,1)
    var linked_id=links.find_key(selected)
    var box:=U.row(U.sheet(detail,COOL,18,16,13,0),11)
    var info:=U.col(box,1,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(info)
    if linked_id!=null:
        var label:=U.trim(U.txt(info,db.title(linked_id) if linked(linked_id) else "Missing island prop",18,U.DARK,900))
        label.tooltip_text=label.text
        U.trim(U.txt(info,_where(linked_id),16,U.SOFT,740))
        var remove:=U.button(box,"Unlink",_unlink.bind(linked_id),U.WHITE,U.INK,"",43,15,16,17)
        remove.name="UnlinkProp"
        remove.disabled=not busy.is_empty()
    else:
        U.trim(U.txt(info,"On your island",18,U.DARK,900))
        U.wrap(U.txt(info,"Use a fan to see it spin." if fan else "See its glow on a lamp.",16,U.SOFT,740))
        var pick:=U.button(box,"Link a prop",_pick.bind(selected),U.WHITE,U.PINE,"link",43,15,16,17)
        pick.name="LinkProp"
        pick.disabled=disabled

func _level(value:float,increment:float):
    if not devices.has(selected):return
    var target:=clampi(roundi(roundf(value/increment)*increment),mini(100,roundi(increment)),100)
    slider.set_value_no_signal(target)
    chosen_level.text="%d%%"%target
    edit_level=target if target!=int(devices[selected].level) else -1
    set_button.disabled=edit_level<0 or not slider.editable

func _apply_level(entity:String):
    if edit_level>0:_send(entity,"level",edit_level)

func _where(id:String)->String:
    var obj:Dictionary=db.objects.get(id,{})
    if not obj:return "Prop unavailable"
    if obj.holder:return "Stored in "+db.title(obj.holder)
    if obj.on:return "%s  ·  On %s"%[db.title(obj.area),db.title(obj.on)]
    return "%s  ·  %.1f, %.1f"%[db.title(obj.area),float(obj.x),float(obj.z)]

func _pick(entity:String):
    if busy or entity!=selected or not devices.has(entity):return
    app.args.entity=entity
    app.open("home_link",{"entity":entity,"id":context})

func _link_picker(params:Dictionary):
    var entity:String=params.get("entity","")
    var data:Dictionary=devices.get(entity,{})
    var fan:bool=data.get("kind","")=="fan"
    var frame:=_window("Choose an island fan" if fan else "Choose an island lamp",738,578)
    if not data:
        U.wrap(U.txt(frame,"Refresh your Home Assistant devices first.",18,U.SOFT))
        return
    var intro:=U.row(U.sheet(frame,COOL,22,16,13,0),12)
    U.glyph(intro,"link",29,U.PINE)
    var heading:=U.col(intro,3)
    U.stretch(heading)
    U.trim(U.txt(heading,data.name,20,U.DARK,930))
    U.wrap(U.txt(heading,"Your prop will follow this device. Linking won’t change anything in your home.",17,U.DARK,740))
    var choices:=U.col(U.scroll(frame),8)
    U.stretch(choices)
    var ids:Array=[]
    var used:=false
    for id in db.objects:
        if not _compatible(id,entity) or db.objects[id].holder:continue
        if links.has(id):
            used=true
            continue
        if id==params.get("id",""):ids.push_front(id)
        else:ids.append(id)
    if not ids:
        var kind:="fan" if fan else "desk lamp or street lamp"
        var hint:="Place a %s with Build to link it here."%kind
        if used:hint="All matching props are linked. Unlink one first or place another %s."%kind
        U.wrap(U.txt(choices,hint,18,U.SOFT,820))
    for id in ids:
        var obj:Dictionary=db.objects[id]
        var button:=_row(choices,db.title(id),_where(id),obj.kind,int(obj.style),_bind.bind(id,entity),false)
        button.name="Bind_"+id
        U.glyph(button.get_child(0),"forward",21,U.PINE)
        button.disabled=not busy.is_empty()
    U.button(frame,"Cancel",app.back,U.FOG,U.INK,"back",45)

