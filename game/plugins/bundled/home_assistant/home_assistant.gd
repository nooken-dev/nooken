extends Node
## Owns pairing, device panels and live prop state. Keep the saved device links
## in their existing format so disabling the plugin only pauses their use.
const ID := "puffin.home_assistant"
const PAGE := "home_assistant"
const MANIFEST := {"id": ID, "name": "Home Assistant", "version": "1.0.0",
    "description": "Control paired lights and fans and link them to island props.", "permissions": []}
const U=preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const PAGES=[PAGE,"home_reconnect","home_disconnect","home_link"]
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
var _active := false
var _job := 0
var transport: Callable
var clock_source: Callable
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
var form_consent:Button
var _allow_http := false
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

func activate(controller, manager) -> void:
    app=controller
    ui=app.ui
    db=app.db
    _active = true
    manager.register_page(ID,PAGE,show_devices)
    manager.register_page(ID,"home_reconnect",_reconnect)
    manager.register_page(ID,"home_link",_link_picker)
    manager.register_page(ID,"home_disconnect",_disconnect)
    manager.add_hook(ID,&"devices_header",_devices_header)
    manager.add_hook(ID,&"hud_actions",func(): return {PAGE: ["Home Assistant", "home", "", "device"]})
    manager.add_hook(ID,&"find_tools",func():
        return ["Home Assistant","home",PAGE,"smart home lights fans brightness"])
    manager.add_hook(ID,&"object_action",_object_action)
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


func deactivate() -> void:
    _active = false
    app.stage.regenerated.disconnect(_sync)
    app.tick.disconnect(_tick)
    app.screen_change.disconnect(_change)
    if _job: app.service.cancel(_job)
    if is_instance_valid(form_token): form_token.text = ""
    for id: String in driven.keys(): _release(id)


func _devices_header(directory) -> void:
    var button: Button = directory.plugin_device(ID, L10n.text("Home Assistant"), L10n.text("Smart home devices"), "home")
    button.name = "DeviceHomeAssistant"


func draw_plugin_settings(page, parent: Control) -> void:
    var pairing: VBoxContainer = page.section(parent, L10n.text("Connection"))
    U.wrap(U.txt(pairing,L10n.text("Pair a server, update your token or manage your linked props."),U.SMALL,U.SOFT))
    page.link(pairing, L10n.text("Open Home Assistant"), "home", PAGE).name = "OpenHomeAssistant"


func _object_action(id: String) -> Dictionary:
    if not _kind(id): return {}
    return {"page": PAGE, "label": "Home Assistant", "icon": "wifi", "world_label": label_for(id)}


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
    # The sample transport keeps device links in this session.
    if not transport.is_valid() and not db.persist("devices",content):
        app.toast(L10n.text("Couldn’t save these device links."),"help")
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
    app.toast(L10n.text("Linked ")+db.title(id)+" · "+devices[entity].name,"link")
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
    app.toast(L10n.text("Link removed. Your real device hasn’t changed."),"link")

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
        preload("res://features/interiors/interiors.gd").set_lit(item.node,local.get("lit",true))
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
            if kind=="wall_light":preload("res://features/interiors/interiors.gd").set_lit(node,amount>0.)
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
    if not _active or busy:return
    busy=op
    var args:Dictionary=data.duplicate()
    args.op=op
    args.site=site
    var entity:String=args.get("entity","")
    if app.mode=="home_assistant" and is_instance_valid(reload_button):
        reload_button.disabled=true
        reconnect_button.disabled=true
        disconnect_button.disabled=true
        if op=="control":indicator.text=L10n.text("Waiting for Home Assistant…")
        elif op in ["read","refresh"]:indicator.text=L10n.text("Checking…")
    var reply := _finished.bind(op,entity)
    if transport.is_valid(): transport.call(args,reply)
    else: _job=app.service.request("home",args,reply)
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
    data.stamp=clock_source.call() if clock_source.is_valid() else Time.get_time_string_from_system()
    devices[data.entity]=data

func _finished(result:Dictionary,op:String,entity:String):
    _job=0
    if not _active:return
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
            app.toast(L10n.text("Disconnected from Home Assistant."),"check")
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
        app.toast(L10n.text("Home Assistant connected."),"check")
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
        app.toast(L10n.text("Refresh this device first."),"reload")
        return
    _request("control",{"entity":entity,"action":action,"level":level})
    _details()


func _window(title:String,width:int,height:int)->VBoxContainer:
    var frame:VBoxContainer=ui.window(title,width,height)
    var head:=frame.get_child(0)
    var picture:=U.texture(head,ui.badge("home"),U.ICON_HERO)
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
    var side := U.px(U.ICON)
    var cached: Array = icons.get(key, [])
    if not cached.is_empty() and cached[0] == geometry and cached[1].get_width() == side: return cached[1]
    var mark := Image.new()
    mark.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 26 26" width="%d" height="%d">' % [side,side] + geometry+'</svg>')
    mark.fix_alpha_edges()
    var texture: ImageTexture = cached[1] if not cached.is_empty() else ImageTexture.create_from_image(mark)
    if not cached.is_empty(): texture.set_image(mark)
    icons[key] = [geometry,texture]
    return texture

func _pair_form():
    var frame:=_window(L10n.text("Reconnect Home Assistant") if site else L10n.text("Home Assistant"),U.px(U.BOOK_WIDTH),U.px(U.BOOK_HEIGHT))
    var scroll:=U.scroll(frame)
    var body:=U.col(scroll)
    U.stretch(body)
    var banner:=U.sheet(body,COOL,U.R_GROUP,U.LG,U.GAP)
    var row:=U.row(banner)
    U.texture(row,U.Art.icon("lamp_desk",1),U.EMBLEM)
    var intro:=U.col(row,U.XXS)
    U.stretch(intro)
    U.txt(intro,L10n.text("Your lights and fans"),U.HEADING,U.DARK,U.HEAVY)
    U.wrap(U.txt(intro,L10n.text("Check paired devices or link them to lamps and fans around the island."),U.SMALL,U.DARK,U.REGULAR))
    U.gap(body,U.HAIR,U.HAIR)
    U.txt(body,L10n.text("Server address"),U.BODY,U.INK,U.HEAVY)
    form_url=U.input(body,L10n.text("%s or %s") % ["https://home.example.org", "http://homeassistant.local:8123"],address)
    form_url.name="HomeAddress"
    form_url.max_length=512
    form_url.text_changed.connect(_scheme)
    form_url.text_submitted.connect(func(_value):form_token.grab_focus())
    U.txt(body,L10n.text("Long-lived access token"),U.BODY,U.INK,U.HEAVY)
    form_token=U.input(body,L10n.text("Paste your token here"))
    form_token.name="HomeToken"
    form_token.secret=true
    form_token.max_length=2048
    form_token.text_submitted.connect(func(_value):_pair())
    U.wrap(U.txt(body,L10n.text("In Home Assistant, go to your profile → Security → Long-lived access tokens. Your token is stored locally on this computer."),U.SMALL,U.SOFT,U.REGULAR))
    form_warning=U.row(body,U.SM)
    var warning := U.wrap(U.txt(form_warning,L10n.text("I trust this private network. HTTP sends my token without encryption."),U.SMALL,BRICK))
    U.stretch(warning)
    form_consent=U.toggle(form_warning,L10n.text("Trust this private network"),false,_trust_network)
    form_consent.name="TrustLan"
    form_consent.accessibility_description=warning.text
    form_feedback=U.wrap(U.txt(body,"",U.SMALL,BRICK))
    var actions:=Layout.flow(frame,U.GAP)
    if not address and error:
        U.button(actions,L10n.text("Clear saved connection"),app.open.bind("home_disconnect"),PEACH,BRICK,"trash",U.LARGE)
    else:
        U.button(actions,L10n.text("Back"),app.back,U.FOG,U.INK,"back",U.LARGE)
    form_submit=U.button(actions,L10n.text("Connect"),_pair,U.PINE,U.WHITE,"link",U.LARGE)
    form_submit.name="ConnectHome"
    _scheme(form_url.text)
    _form_state(not busy.is_empty())
    if not form_submit.disabled:
        if address:form_token.grab_focus.call_deferred()
        else:form_url.grab_focus.call_deferred()

func _scheme(value:String):
    form_warning.visible=value.strip_edges().to_lower().begins_with("http://")
    _allow_http=false
    U.set_toggle(form_consent,false)

func _trust_network():
    _allow_http=not _allow_http
    U.set_toggle(form_consent,_allow_http)

func _form_state(pending:bool):
    form_url.editable=not pending and address.is_empty()
    form_token.editable=not pending
    form_consent.disabled=pending
    form_submit.disabled=pending
    form_submit.text=L10n.text("Checking…") if pending else ("Update token" if address else "Connect")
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
    elif form_warning.visible and not _allow_http:
        pair_error="Use HTTPS or confirm that you trust this private network."
    if pair_error:
        _form_state(false)
        return
    var input:={"url":form_url.text.strip_edges(),"token":form_token.text.strip_edges(),
        "allow_http":form_warning.visible and _allow_http}
    form_token.text=""
    _form_state(true)
    _request("pair",input)
    input.clear()

func _reconnect(_params:Dictionary):
    pair_error=""
    _pair_form()

func _disconnect(_params:Dictionary):
    var frame:=_window(L10n.text("Disconnect this home?"),U.px(U.BOOK_WIDTH),U.px(U.EDIT_PAGE)+U.px(U.ROW_LG))
    var body:=U.col(U.scroll(frame),U.MD)
    U.stretch(body)
    var banner:=U.sheet(body,PEACH,U.R_CARD,U.LG,U.MD)
    var info:=U.row(banner)
    U.glyph(info,"lock",U.ICON_XL,BRICK)
    U.wrap(U.txt(info,L10n.text("This removes the saved token from this PC and unlinks your island props. Your real devices stay as they are."),U.BODY,BRICK))
    if address:U.trim(U.txt(body,address,U.SMALL,U.DARK))
    U.wrap(U.txt(body,L10n.text("You can also revoke this token in your Home Assistant profile under Security."),U.SMALL,U.SOFT,U.REGULAR))
    var buttons:=Layout.flow(frame)
    U.stretch(U.button(buttons,L10n.text("Keep connected"),app.back,U.FOG,U.INK,"back",U.LARGE))
    var remove:=U.button(buttons,L10n.text("Disconnect"),_forget,BRICK,U.WHITE,"trash",U.LARGE)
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
        var waiting:=_window(L10n.text("Home Assistant"),U.px(U.BOOK_WIDTH),U.px(U.EDIT_TALL))
        U.stretch(U.txt(waiting,L10n.text("Checking the saved connection…"),U.BODY,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER),true)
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
    var frame:=_window(L10n.text("Home Assistant"),U.px(U.BOOK_WIDTH)+U.px(U.LIMIT),U.px(U.BOOK_HEIGHT))
    var refresh:=U.row(frame,U.GAP)
    indicator=U.txt(refresh,"",U.SMALL,U.SOFT)
    U.stretch(indicator)
    reload_button=U.button(refresh,L10n.text("Refresh"),_refresh,U.MINT,U.PINE,"reload")
    reload_button.name="RefreshHome"
    var scroll:=U.scroll(frame)
    var body:=BoxContainer.new()
    U.separation(body,U.LG)
    U.attach(scroll,body)
    U.stretch(body)
    U.stretch(body,true)
    var side:=U.col(body)
    var filter:=U.input(side,L10n.text("Find a light or fan"),query,U.ACTION)
    filter.name="FindDevice"
    filter.text_changed.connect(_filter)
    var list_scroll:=U.scroll(side)
    U.min_height(list_scroll,U.EDIT_TALL)
    cards=U.col(list_scroll,U.SNUG)
    U.stretch(cards)
    var panel:=U.sheet(body,U.WHITE,U.R_GROUP,U.XL,U.LG)
    U.stretch(panel)
    U.stretch(panel,true)
    detail=U.col(panel,U.MD)
    U.stretch(detail)
    var window:=get_window()
    var fit:=func():
        var split_width:=U.px(U.BOOK_WIDTH)
        body.vertical=minf(window.size.x,scroll.size.x)<split_width
        side.custom_minimum_size.x=0. if body.vertical else U.px(U.PICKER)
    scroll.resized.connect(fit)
    window.size_changed.connect(fit)
    scroll.tree_exiting.connect(window.size_changed.disconnect.bind(fit),CONNECT_ONE_SHOT)
    U.watch_palette(scroll,fit)
    fit.call()
    var footer:=U.row(frame,U.GAP)
    var insecure:=address.begins_with("http://")
    U.glyph(footer,"wifi" if insecure else "lock",U.ICON_MD,BRICK if insecure else U.PINE)
    var host:=U.trim(U.txt(footer,address,U.SMALL,U.SOFT))
    host.tooltip_text=address
    var actions:=Layout.flow(frame,U.GAP)
    reconnect_button=U.button(actions,L10n.text("Update token"),app.open.bind("home_reconnect"),U.FOG,U.INK,"lock", U.TOOL)
    disconnect_button=U.button(actions,L10n.text("Disconnect"),app.open.bind("home_disconnect"),PEACH,BRICK,"", U.TOOL)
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
    indicator.text=L10n.text("Checking…") if pending else ("Offline" if error else "%d devices"%devices.size())
    reload_button.disabled=pending
    reconnect_button.disabled=pending
    disconnect_button.disabled=pending
    _list()
    _details()

func _row(parent:Control,title:String,info:String,kind:String,style:int,choose:Callable,current:bool)->Button:
    var button:=U.button(parent,"",choose,U.MINT if current else U.WHITE,U.INK,"",U.ROW_LG,0,U.R_CONTROL)
    var line:=U.row(button,U.SM)
    U.fill(line,U.SM)
    U.texture(line,U.Art.icon(kind,style),U.BADGE)
    var words:=U.col(line,U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(words)
    U.trim(U.txt(words,title,U.BODY,U.PINE if current else U.INK,U.HEAVY))
    U.trim(U.txt(words,info,U.CAPTION,U.SOFT,U.REGULAR))
    if current:U.glyph(line,"check",U.ICON,U.PINE)
    button.tooltip_text=title+"\n"+info
    button.accessibility_name=title
    button.accessibility_description=info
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
        U.wrap(U.txt(cards,L10n.text("Looking for devices…") if busy else (L10n.text("No matches") if query else L10n.text("No lights or fans found.")),U.SMALL,U.SOFT))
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
        U.button(cards,L10n.text("Show more"),_more,U.MINT,U.PINE,"down",U.TOOL)

func _more():
    list_limit+=40
    _list()

func _details():
    U.clear(detail)
    if error:
        var warning:=U.row(U.sheet(detail,PEACH,U.R_CONTROL,U.LG,U.GAP),U.SM)
        U.glyph(warning,"wifi",U.ICON,BRICK)
        U.wrap(U.txt(warning,error,U.SMALL,BRICK))
    if not devices.has(selected):
        if error:return
        var empty:=U.col(detail,U.SM,BoxContainer.ALIGNMENT_CENTER)
        U.gap(empty,U.HAIR,U.TOOL)
        var art:=U.row(empty,0,BoxContainer.ALIGNMENT_CENTER)
        U.texture(art,U.Art.icon("lamp_desk",1),U.EMBLEM)
        U.texture(art,U.Art.icon("fan",0),U.EMBLEM)
        var desc:="Pair lights or fans with Home Assistant, then refresh."
        if busy:desc="Checking your home…"
        elif query:desc="Try another name or entity ID."
        U.wrap(U.txt(empty,desc,U.BODY,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
        return
    var data:Dictionary=devices[selected]
    var fan:bool=data.kind=="fan"
    var pending:bool=selected==follow_entity
    var stale:=_stale(data)
    var disabled:bool=stale or pending or data.state=="unavailable" or not busy.is_empty()
    var hero:=U.row(U.sheet(detail,COOL if fan else WARM,U.R_GROUP,U.LG,U.XS))
    U.texture(hero,U.Art.icon("fan" if fan else "lamp_desk",0 if fan else 1),U.EMBLEM)
    var caption:=U.col(hero,U.HAIR,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(caption)
    var name_label:=U.trim(U.txt(caption,data.name,U.HEADING,U.DARK,U.HEAVY))
    name_label.tooltip_text=data.name
    var entity_label:=U.trim(U.txt(caption,data.entity,U.SMALL,U.SOFT,U.REGULAR))
    entity_label.tooltip_text=data.entity
    var flag:=U.row(caption)
    var status:=L10n.text("Waiting for device…") if pending else _state(data)
    U.badge(flag,status,U.WHITE,U.PINE if not stale and data.state=="on" else U.SOFT,U.SMALL)
    var power:=U.row(detail)
    var words:=U.col(power,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(words)
    U.trim(U.txt(words,L10n.text("Real fan") if fan else L10n.text("Real light"),U.LEAD,U.INK,U.HEAVY))
    U.trim(U.txt(words,L10n.text("Checked at ")+data.stamp if data.stamp!="Not listed" else L10n.text("No longer listed"),U.SMALL,U.SOFT,U.REGULAR))
    var on:bool=data.state=="on"
    var toggle:=U.button(power,L10n.text("Turn off") if on else L10n.text("Turn on"),_send.bind(selected,"off" if on else "on"),U.PINE,U.WHITE,"",U.LARGE)
    toggle.name="TogglePower"
    toggle.disabled=disabled
    if data.adjustable and on and float(data.step)<100.:
        var level:=U.col(detail,U.HAIR)
        var tag:=U.row(level,U.SM)
        U.txt(tag,L10n.text("Speed") if fan else L10n.text("Brightness"),U.BODY,U.INK,U.HEAVY)
        chosen_level=U.txt(tag,"",U.BODY,U.PINE,U.HEAVY)
        var adjust:=U.row(level,U.LG)
        slider=HSlider.new()
        slider.name="HomeLevel"
        slider.accessibility_name=L10n.text("Speed") if fan else L10n.text("Brightness")
        slider.min_value=maxf(1.,float(data.step))
        slider.max_value=100
        slider.step=slider.min_value
        for shape in ["grabber","grabber_highlight","grabber_disabled"]:
            U.bind_appearance(slider,NodePath("theme_override_icons/"+shape),_mark.bind(shape))
        U.min_width(slider,U.SHORT)
        U.min_height(slider,U.TOOL)
        slider.add_theme_stylebox_override("slider",U.plate(U.FOG,U.R_TRACK,0,U.XS))
        slider.add_theme_stylebox_override("grabber_area",U.plate(U.TEAL,U.R_TRACK,0,U.XS))
        slider.add_theme_stylebox_override("grabber_area_highlight",U.plate(U.PINE,U.R_TRACK,0,U.XS))
        U.slider_focus(slider)
        slider.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        slider.scrollable=false
        slider.editable=not disabled
        adjust.add_child(slider)
        U.stretch(slider)
        slider.value=edit_level if edit_level>0 else int(data.level)
        chosen_level.text="%d%%"%roundi(slider.value)
        set_button=U.button(adjust,L10n.text("Apply"),_apply_level.bind(selected),U.MINT,U.PINE,"check")
        set_button.name="ApplyLevel"
        set_button.disabled=disabled or roundi(slider.value)==int(data.level)
        slider.value_changed.connect(_level.bind(float(data.step)))
    U.gap(detail,U.HAIR,U.HAIR)
    var linked_id=links.find_key(selected)
    var box:=U.row(U.sheet(detail,COOL,U.R_CONTROL,U.LG,U.MD),U.GAP)
    var info:=U.col(box,U.HAIR,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(info)
    if linked_id!=null:
        var label:=U.trim(U.txt(info,db.title(linked_id) if linked(linked_id) else L10n.text("Missing island prop"),U.BODY,U.DARK,U.HEAVY))
        label.tooltip_text=label.text
        U.trim(U.txt(info,_where(linked_id),U.SMALL,U.SOFT,U.REGULAR))
        var remove:=U.button(box,L10n.text("Unlink"),_unlink.bind(linked_id),U.WHITE,U.INK,"", U.TOOL)
        remove.name="UnlinkProp"
        remove.disabled=not busy.is_empty()
    else:
        U.trim(U.txt(info,L10n.text("On your island"),U.BODY,U.DARK,U.HEAVY))
        U.wrap(U.txt(info,L10n.text("Use a fan to see it spin.") if fan else L10n.text("See its glow on a lamp."),U.SMALL,U.SOFT,U.REGULAR))
        var pick:=U.button(box,L10n.text("Link a prop"),_pick.bind(selected),U.WHITE,U.PINE,"link", U.TOOL)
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
    var frame:=_window(L10n.text("Choose an island fan") if fan else L10n.text("Choose an island lamp"),U.px(U.BOOK_WIDTH),U.px(U.BOOK_HEIGHT))
    if not data:
        U.wrap(U.txt(frame,L10n.text("Refresh your Home Assistant devices first."),U.BODY,U.SOFT))
        return
    var intro:=U.row(U.sheet(frame,COOL,U.R_CARD,U.LG,U.MD))
    U.glyph(intro,"link",U.ICON_LG,U.PINE)
    var heading:=U.col(intro,U.XXS)
    U.stretch(heading)
    U.trim(U.txt(heading,data.name,U.LEAD,U.DARK,U.HEAVY))
    U.wrap(U.txt(heading,L10n.text("Your prop will follow this device. Linking won’t change anything in your home."),U.SMALL,U.DARK,U.REGULAR))
    var choices:=U.col(U.scroll(frame),U.SM)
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
        var hint:=L10n.text("Place a %s with Build to link it here.")%kind
        if used:hint=L10n.text("All matching props are linked. Unlink one first or place another %s.")%kind
        U.wrap(U.txt(choices,hint,U.BODY,U.SOFT))
    for id in ids:
        var obj:Dictionary=db.objects[id]
        var button:=_row(choices,db.title(id),_where(id),obj.kind,int(obj.style),_bind.bind(id,entity),false)
        button.name="Bind_"+id
        U.glyph(button.get_child(0),"forward",U.ICON_MD,U.PINE)
        button.disabled=not busy.is_empty()
    U.button(frame,L10n.text("Cancel"),app.back,U.FOG,U.INK,"back")

