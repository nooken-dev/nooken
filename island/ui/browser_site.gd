extends RefCounted
## One short-lived panel per visible WebView document. Browser callbacks can
## arrive after the user opens another tab, so every request has a ticket.
const U=preload("res://ui/paint.gd")
const KINDS={"microphone":"Microphone","camera":"Camera","location":"Location","notifications":"Notifications","clipboard":"Read clipboard","downloads":"Multiple downloads"}
const OPTIONS={"default":"Default","block":"Block","allow":"Allow"}
var browser
var source:=-1
var address:=""
var origin:=""
var ticket:=0
var ready:=false
var changing:=false
var cookie_count:=-1
var states:Dictionary={}
var rows:VBoxContainer
var cookie_btn:Button
var prompt:PanelContainer
var apply_btn:Button
var cancel_btn:Button
var summary:Label
var note:Label
var controls:Dictionary={}
var request:Dictionary={}
var reload:Button
var confirming:=""

func setup(host):
    browser=host

func _scope()->String:
    return "only in this corner" if browser.state.get("profile","") else "in all corners with shared sign-ins"

func visible()->bool:
    return browser.focused and browser.side=="site" and is_instance_valid(rows) and rows.is_inside_tree()

func current()->bool:
    return visible() and not browser.empty and browser.active_tab().get("id",-1)==source and browser.active_tab().get("url","")==address

func sync():
    if visible() and not current():browser.panel("")

func panel(stack:Control,col:Control):
    var tab:Dictionary=browser.active_tab()
    if not tab or browser.empty:
        U.wrap(U.txt(stack,"Open a web page first.",18,U.SOFT,780))
        return
    source=int(tab.id)
    address=tab.url
    ticket+=1
    ready=false
    changing=false
    cookie_count=-1
    confirming=""
    request.clear()
    states.clear()
    origin=address.get_slice("/",0)+"//"+address.get_slice("/",2)
    var header=U.col(U.sheet(stack,U.WHITE,18,13,11,0),6)
    var line=U.row(header,8)
    U.glyph(line,"lock" if address.begins_with("https:") else "browser",24,U.PINE)
    U.wrap(U.txt(line,origin,18,U.DARK,900))
    U.trim(U.txt(header,browser._tab_title(tab),16,U.SOFT,710)).tooltip_text=address
    if not address.begins_with("https:"):U.txt(header,"HTTP · Unencrypted",15,U.CORAL,830)
    if tab.get("loading",false) or not browser._http(address):
        U.wrap(U.txt(stack,"Let the page finish loading before managing site access.",17,U.SOFT,760))
        U.button(col,"Try again",browser.panel.bind("site",true),U.MINT,U.PINE,"reload")
        return
    var line2=U.row(stack,7)
    U.stretch(U.button(line2,"Copy link",browser.perform.bind("copy"),U.FOG,U.INK,"copy",40,9,14,16))
    U.stretch(U.button(line2,"Open externally",browser.perform.bind("external"),U.FOG,U.INK,"launch",40,9,14,16))
    U.gap(stack,0.,3.)
    cookie_btn=browser._menu_item(stack,"Cookies","file",_review_remove)
    cookie_btn.disabled=true
    var title=U.row(stack,8)
    U.trim(U.txt(title,"Site access",19,U.DARK,930))
    U.round_btn(title,"reload","Refresh settings",browser.panel.bind("site",true),34,U.FOG)
    summary=U.wrap(U.txt(stack,"Checking the browser profile…",15,U.SOFT,760))
    rows=U.col(stack,7)
    prompt=U.sheet(col,U.WHITE,18,14,11,0)
    prompt.visible=false
    note=U.wrap(U.txt(col,"",15,U.PINE,790))
    note.visible=false
    reload=U.button(col,"Reload page",_reload,U.PINE,U.WHITE,"reload",46)
    reload.visible=false
    U.gap(stack,0.,4.)
    browser._menu_item(stack,"Save page as PDF","file",browser.perform.bind("save_pdf")).disabled=browser.state.get("printing",0)>0
    browser._menu_item(stack,"Save as a prop","location",browser.pin_to_island)
    _command({"operation":"cookies"})
    _command({"operation":"permissions"})

func _command(params:Dictionary):
    if not current():return
    params.merge({"ticket":ticket,"source":source,"url":address},true)
    var result=browser.command("site_control",JSON.stringify(params))
    if result.has("error"):
        _feedback(result.error,false)
        changing=false
        if params.operation=="permissions":summary.text="Couldn’t check this site’s permissions."

func accept(event:Dictionary):
    if not current() or event.ticket!=ticket or event.source!=source:return
    if event.result==null:
        changing=false
        _feedback("Couldn’t finish this action. Refresh site access to try again.",false)
        if event.part=="permissions":summary.text="Site access unavailable."
        return
    origin=event.site
    match event.part:
        "cookies":
            cookie_count=int(event.result)
            cookie_btn.disabled=cookie_count==0
            cookie_btn.find_child("MenuTitle",true,false).text="Cookies for this page   ·   %d"%cookie_count
            cookie_btn.tooltip_text="Remove cookies that match this address." if cookie_count else "No matching cookies"
        "permissions":
            ready=true
            changing=false
            states=event.result
            summary.text="These settings apply "+_scope()+". Default uses the browser’s normal behavior."
            _draw()
        "removed":
            changing=false
            _feedback("Removed %d matching cookie%s. Reload to see the change."%[int(event.result),"" if int(event.result)==1 else "s"],true)
            _command({"operation":"cookies"})
        "set":
            _feedback("Site access saved. Reload the page to use it.",true)
            _command({"operation":"permissions"})

func _feedback(message:String,can_reload:bool):
    note.text=message
    note.visible=true
    reload.visible=can_reload

func _draw():
    U.clear(rows)
    controls.clear()
    for key in KINDS:
        var group=U.col(U.sheet(rows,U.WHITE,15,11,9,0),6)
        U.txt(group,KINDS[key],16,U.DARK,880)
        var line=U.row(group,5)
        var state=states.get(key,"default")
        controls[key]={}
        for which in OPTIONS:
            var on:bool=state==which
            var bg:Color=(U.PINE if on else U.FOG)
            var btn=U.button(line,OPTIONS[which],_change.bind(key,which),bg,U.WHITE if on else U.INK,"",34,6,11,15)
            U.stretch(btn)
            if which=="allow" and not origin.begins_with("https://"):
                btn.disabled=true
                btn.tooltip_text="Persistent Allow requires HTTPS."
            elif on:btn.tooltip_text="Current setting"
            controls[key][which]=btn

func _cancel():
    confirming=""
    request.clear()
    prompt.visible=false
    U.clear(prompt)

func _review_remove():
    if not current() or changing or cookie_count<=0:return
    _confirm("remove","Remove cookies?","You may be signed out "+_scope()+". Related subdomains can share these cookies. Other site storage stays.",{"operation":"remove"},"Remove")

func _change(kind:String,value:String):
    if not current() or changing or not ready:return
    _cancel()
    if value==states.get(kind,"default"):return
    var data={"operation":"set","kind":kind,"state":value}
    if value=="allow":
        if not origin.begins_with("https://"):return
        _confirm(kind,"Allow "+KINDS[kind].to_lower()+"?","This site can use this permission again without asking "+_scope()+". Choose Default to reset it.",data,"Allow")
        return
    changing=true
    _command(data)

func _confirm(kind:String,title:String,detail:String,data:Dictionary,label:String):
    _cancel()
    request=data
    confirming=kind
    note.visible=false
    reload.visible=false
    prompt.visible=true
    var col=U.col(prompt,7)
    U.txt(col,title,18,U.DARK,925)
    U.wrap(U.txt(col,origin,16,U.PINE,820))
    U.wrap(U.txt(col,detail,15,U.SOFT,740))
    var line=U.row(col,7)
    cancel_btn=U.button(line,"Cancel",_cancel,U.FOG,U.INK,"",41,10,14,16)
    apply_btn=U.button(line,label,_apply,U.CORAL if kind=="remove" else U.PINE,U.WHITE,"",41,10,14,16)
    U.stretch(cancel_btn)
    U.stretch(apply_btn)

func _apply():
    if not current() or changing or not request:return
    var data=request.duplicate()
    data.confirm=true
    _cancel()
    changing=true
    _command(data)

func _reload():
    if not current():return
    browser.panel("")
    if not browser.active_tab().get("loading",false):browser.perform("reload")

