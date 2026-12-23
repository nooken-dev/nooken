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
        U.wrap(U.txt(stack,L10n.text("Open a web page first."),U.BODY,U.SOFT))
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
    var header=U.col(U.sheet(stack,U.WHITE,U.R_CONTROL,U.MD,U.GAP),U.SNUG)
    var line=U.row(header,U.SM)
    U.glyph(line,"lock" if address.begins_with("https:") else "browser",U.ICON,U.PINE)
    U.wrap(U.txt(line,origin,U.BODY,U.DARK,U.HEAVY))
    U.trim(U.txt(header,browser._tab_title(tab),U.SMALL,U.SOFT,U.REGULAR)).tooltip_text=address
    if not address.begins_with("https:"):U.txt(header,L10n.text("HTTP · Unencrypted"),U.CAPTION,U.CORAL)
    if tab.get("loading",false) or not browser._http(address):
        U.wrap(U.txt(stack,L10n.text("Let the page finish loading before managing site access."),U.SMALL,U.SOFT,U.REGULAR))
        U.button(col,L10n.text("Try again"),browser.panel.bind("site",true),U.MINT,U.PINE,"reload")
        return
    var line2=U.row(stack,U.SNUG)
    U.stretch(U.button(line2,L10n.text("Copy link"),browser.perform.bind("copy"),U.FOG,U.INK,"copy",U.TOOL,U.SM))
    U.stretch(U.button(line2,L10n.text("Open externally"),browser.perform.bind("external"),U.FOG,U.INK,"launch",U.TOOL,U.SM))
    U.gap(stack,0,U.XXS)
    cookie_btn=browser._menu_item(stack,"Cookies","file",_review_remove)
    cookie_btn.disabled=true
    var title=U.row(stack,U.SM)
    U.trim(U.txt(title,L10n.text("Site access"),U.BODY,U.DARK,U.HEAVY))
    U.round_btn(title,"reload",L10n.text("Refresh settings"),browser.panel.bind("site",true),U.DENSE,U.FOG)
    summary=U.wrap(U.txt(stack,L10n.text("Checking the browser profile…"),U.CAPTION,U.SOFT,U.REGULAR))
    rows=U.col(stack,U.SNUG)
    prompt=U.sheet(col,U.WHITE,U.R_CONTROL,U.MD,U.GAP)
    prompt.visible=false
    note=U.wrap(U.txt(col,"",U.CAPTION,U.PINE))
    note.visible=false
    reload=U.button(col,L10n.text("Reload page"),_reload,U.PINE,U.WHITE,"reload")
    reload.visible=false
    U.gap(stack,0,U.XS)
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
        if params.operation=="permissions":summary.text=L10n.text("Couldn’t check this site’s permissions.")

func accept(event:Dictionary):
    if not current() or event.ticket!=ticket or event.source!=source:return
    if event.result==null:
        changing=false
        _feedback(L10n.text("Couldn’t finish this action. Refresh site access to try again."),false)
        if event.part=="permissions":summary.text=L10n.text("Site access unavailable.")
        return
    origin=event.site
    match event.part:
        "cookies":
            cookie_count=int(event.result)
            cookie_btn.disabled=cookie_count==0
            cookie_btn.find_child("MenuTitle",true,false).text=L10n.text("Cookies for this page   ·   %d")%cookie_count
            cookie_btn.tooltip_text=L10n.text("Remove cookies that match this address.") if cookie_count else L10n.text("No matching cookies")
        "permissions":
            ready=true
            changing=false
            states=event.result
            summary.text=L10n.text("These settings apply ")+_scope()+L10n.text(". Default uses the browser’s normal behavior.")
            _draw()
        "removed":
            changing=false
            _feedback(L10n.text("Removed %d matching cookie%s. Reload to see the change.")%[int(event.result),"" if int(event.result)==1 else "s"],true)
            _command({"operation":"cookies"})
        "set":
            _feedback(L10n.text("Site access saved. Reload the page to use it."),true)
            _command({"operation":"permissions"})

func _feedback(message:String,can_reload:bool):
    note.text=message
    note.visible=true
    reload.visible=can_reload

func _draw():
    U.clear(rows)
    controls.clear()
    for key in KINDS:
        var group=U.col(U.sheet(rows,U.WHITE,U.R_CONTROL,U.GAP,U.SM),U.SNUG)
        U.txt(group,KINDS[key],U.SMALL,U.DARK,U.HEAVY)
        var line=U.row(group,U.XS)
        var state=states.get(key,"default")
        controls[key]={}
        for which in OPTIONS:
            var on:bool=state==which
            var bg := U.PINE if on else U.FOG
            var btn=U.button(line,OPTIONS[which],_change.bind(key,which),bg,U.WHITE if on else U.INK,"",U.DENSE,U.SNUG)
            U.stretch(btn)
            if which=="allow" and not origin.begins_with("https://"):
                btn.disabled=true
                btn.tooltip_text=L10n.text("Persistent Allow requires HTTPS.")
            elif on:btn.tooltip_text=L10n.text("Current setting")
            controls[key][which]=btn

func _cancel():
    confirming=""
    request.clear()
    prompt.visible=false
    U.clear(prompt)

func _review_remove():
    if not current() or changing or cookie_count<=0:return
    _confirm("remove",L10n.text("Remove cookies?"),L10n.text("You may be signed out ")+_scope()+L10n.text(". Related subdomains can share these cookies. Other site storage stays."),{"operation":"remove"},L10n.text("Remove"))

func _change(kind:String,value:String):
    if not current() or changing or not ready:return
    _cancel()
    if value==states.get(kind,"default"):return
    var data={"operation":"set","kind":kind,"state":value}
    if value=="allow":
        if not origin.begins_with("https://"):return
        _confirm(kind,L10n.text("Allow ")+KINDS[kind].to_lower()+"?",L10n.text("This site can use this permission again without asking ")+_scope()+L10n.text(". Choose Default to reset it."),data,L10n.text("Allow"))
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
    var col=U.col(prompt,U.SNUG)
    U.txt(col,title,U.BODY,U.DARK,U.HEAVY)
    U.wrap(U.txt(col,origin,U.SMALL,U.PINE))
    U.wrap(U.txt(col,detail,U.CAPTION,U.SOFT,U.REGULAR))
    var line=U.row(col,U.SNUG)
    cancel_btn=U.button(line,L10n.text("Cancel"),_cancel,U.FOG,U.INK,"",U.TOOL)
    apply_btn=U.button(line,label,_apply,U.CORAL if kind=="remove" else U.PINE,U.WHITE,"",U.TOOL)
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

