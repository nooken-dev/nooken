extends Node
## Shared device directory. Providers own their network, UI, and props.
const U = preload("res://ui/paint.gd")
const Links = preload("res://devices/links.gd")
const Dashboard = preload("res://devices/dashboard.gd")

var app
var ui
var db
var links := Links.new()
var providers: Dictionary[String, Node] = {}
var selected := ""
var context := ""
var cards: Dictionary = {}
var details: VBoxContainer
var live: VBoxContainer

func setup(controller) -> void:
    app = controller
    ui = app.ui
    db = app.db
    app.pages.merge({"devices":devices,"device_edit":edit,"device_link":choose_prop})
    links.setup(db)
    var dashboard := Dashboard.new()
    add_child(dashboard)
    dashboard.app = app
    dashboard.links = links
    register_provider("hub", dashboard)
    app.stage.regenerated.connect(_world)

func register_provider(kind: String, provider: Node) -> void:
    providers[kind] = provider
    links.register(kind, provider.source())
    _world()

func unregister_provider(kind: String, redraw: bool) -> void:
    if redraw and app.mode in ["device_edit", "device_link"] and app.args.get("kind") == kind:
        app.back()
    providers.erase(kind)
    links.unregister(kind)
    for index in range(app.trail.size() - 1, -1, -1):
        var step: Array = app.trail[index]
        if step[0] in ["device_edit", "device_link"] and step[1].get("kind") == kind: app.trail.remove_at(index)
    if redraw and app.initialized and app.mode == "devices": app.redraw()

func handles(id: String) -> bool:
    return not links.prop_kind(id).is_empty()

func _world(only := "") -> void:
    for id: String in app.stage.nodes:
        var kind := links.prop_kind(id)
        if not kind: continue
        var uid := links.linked(id)
        if only and uid != only: continue
        providers[kind].update_prop(app.stage.nodes[id], uid, not only.is_empty())

func provider_updated(uid: String) -> void:
    _world(uid)
    if app.mode != "devices": return
    _update_rows()

func _paint(kind: String, role: StringName) -> StringName:
    return U.scoped(links.sources.get(kind, {}).get("palette", ""), role)

func _pale(kind: String) -> StringName:
    return &"devices.pale" if kind == "hub" or not kind else _paint(kind, &"pale")

func _rust(kind: String) -> StringName:
    return &"devices.rust" if kind == "hub" or not kind else _paint(kind, &"rust")

func _pink(kind: String) -> StringName:
    return &"devices.pink" if kind == "hub" or not kind else _paint(kind, &"pink")

func _pair(kind:String):
    var here:=context if links.prop_kind(context)==kind else ""
    app.open("device_edit",{"kind":kind,"prop":here})

func devices(params:Dictionary):
    context=params.get("id","")
    var wanted:=links.prop_kind(context)
    selected=params.get("device",links.linked(context))
    if not links.entry(selected) or (wanted and links.kind_for(selected) != wanted):
        selected=""
        for kind in links.kinds:
            if wanted and kind!=wanted:continue
            if links.items(kind):
                selected=links.items(kind)[0].id
                break
    app.args.device=selected
    var viewport:=get_viewport().get_visible_rect().size
    var frame:VBoxContainer=ui.window("Devices",mini(1080,int(viewport.x)-50),mini(720,int(viewport.y)-50),"",false,links.sources.get(wanted,{}).get("palette",""))
    var header:=frame.get_child(0)
    var emblem:=U.texture(header,ui.badge("devices"),U.ICON_HERO)
    header.move_child(emblem,1 if app.trail else 0)
    app.plugins.call_hook(&"devices_header",[header])
    if app.pages.has("home_assistant"):
        var home:=U.button(header,"Home Assistant",app.open.bind("home_assistant"),U.MINT,U.PINE,"home")
        header.move_child(home,header.get_child_count()-2)
    var body:=U.row(frame,U.XL)
    U.stretch(body,true)
    var side:=U.col(body)
    side.custom_minimum_size.x=278 if viewport.x>=1120 else 244
    var menu:=U.scroll(side,110)
    var rows:=U.col(menu,U.SM)
    U.stretch(rows)
    cards.clear()
    for kind in links.kinds:
        if links.items(kind).is_empty():continue
        if cards:U.gap(rows,U.XXS,U.XS)
        var heading:=U.row(rows,U.SNUG)
        U.txt(heading,links.sources[kind].title,U.BODY,U.SOFT,U.HEAVY)
        U.gap(heading)
        U.txt(heading,str(links.items(kind).size()),U.SMALL,U.SOFT,U.HEAVY)
        for record in links.items(kind):_row(rows,record,kind)
    if cards.is_empty():
        var note:=U.col(rows,U.SNUG)
        U.txt(note,"Pair your first device",U.LEAD,U.INK,U.HEAVY)
        U.wrap(U.txt(note,"Save a device from your local network.",U.SMALL,U.SOFT,U.REGULAR))
    for kind: String in links.kinds:
        var source := links.sources[kind]
        U.button(side,source.pair,_pair.bind(kind),_paint(kind,U.SEA if kind=="hub" else U.PINE),
            _paint(kind,U.DARK if kind=="hub" else U.WHITE),source.icon,U.LARGE)
    var panel:=U.sheet(body,_paint(wanted,U.WHITE),U.R_GROUP,U.XL,U.LG)
    U.stretch(panel,true)
    details=U.col(panel,U.MD)
    _show()

func _row(parent:Control,record:Dictionary,kind:String):
    var tile:=U.button(parent,"",_select.bind(record.id),_paint(kind,U.WHITE),_paint(kind,U.INK),"",U.ROW_LG,0,U.R_CONTROL)
    tile.tooltip_text=record.name
    var line:=U.row(tile,U.SM)
    U.fill(line,U.GAP)
    U.texture(line,U.Art.icon(kind),U.BADGE)
    var text:=U.col(line,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(text)
    U.trim(U.txt(text,record.name,U.BODY,_paint(kind,U.DARK),U.HEAVY))
    var caption:=U.trim(U.txt(text,"",U.CAPTION,U.SOFT))
    U.glyph(line,"right",U.ICON_SM,_paint(kind,U.PINE))
    cards[record.id]={"tile":tile,"caption":caption,"kind":kind}

func _select(uid:String):
    if selected==uid:return
    selected=uid
    app.args.device=uid
    _show()

func _update_rows():
    for uid in cards:
        var card:Dictionary=cards[uid]
        var on:bool=uid==selected
        var kind: String = card.kind
        var fill := _paint(kind, U.MINT if on else U.WHITE)
        var trim := _paint(kind, U.TEAL)
        card.tile.add_theme_stylebox_override("normal",U.plate(fill,U.R_CARD,0,0,0,trim,U.FOCUS if on else 0))
        card.tile.add_theme_stylebox_override("hover",U.plate(fill if on else _pale(kind),U.R_CARD,0,0,0,trim,U.FOCUS))
        var summary: Array = providers[kind].summary(links.entry(uid))
        card.caption.text = summary[0]
        U.font_color(card.caption,summary[1])

func _show() -> void:
    _update_rows()
    U.clear(details)
    live = null
    var record := links.entry(selected)
    if record.is_empty():
        _welcome()
        return
    var kind := links.kind_for(selected)
    var header := U.row(details,U.GAP)
    var title := U.col(header,0)
    U.stretch(title)
    U.trim(U.txt(title,record.name,U.TITLE,_paint(kind,U.INK),U.HEAVY))
    U.trim(U.txt(title,links.sources[kind].subtitle,U.SMALL,_paint(kind,U.SOFT),U.REGULAR))
    var provider := providers[kind]
    provider.header(header,selected)
    U.round_btn(header,"edit","Edit or remove",app.open.bind("device_edit",{"device":selected,"kind":kind}),U.ACTION,_paint(kind,U.FOG),_paint(kind,U.INK))
    live = U.col(U.scroll(details,120),U.MD)
    U.stretch(live,true)
    provider.draw(live,record)
    _location(kind)

func _welcome() -> void:
    var kind := links.prop_kind(context)
    var source: Dictionary = links.sources.get(kind,{})
    var middle := U.col(details,U.MD,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(middle,true)
    var art := U.row(middle,U.LG,BoxContainer.ALIGNMENT_CENTER)
    for k: String in links.kinds:
        if not kind or k == kind: U.texture(art,U.Art.icon(k),168)
    U.txt(middle,source.get("welcome","Bring your workshop to the island"),U.HEADING,_paint(kind,U.INK),U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    var inset := U.pad(middle,U.GUTTER,U.HAIR)
    U.wrap(U.txt(inset,source.get("welcome_note","Visit a saved device from your phone or link it to an object on the island."),
        U.BODY,_paint(kind,U.SOFT),U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
    if kind:
        U.button(middle,source.pair,_pair.bind(kind),_paint(kind,U.PINE),_paint(kind,U.WHITE),"plus",U.LARGE).size_flags_horizontal = U.MID

func _location(kind:String):
    var props:=links.attached(selected)
    var here:bool=links.prop_kind(context)==kind
    var prop:String=context if here else (props.front() if props else "")
    var linked:bool=prop and prop in props
    var base:=U.row(details,U.SM)
    U.glyph(base,"home",U.ICON,_paint(kind,U.PINE))
    var where:=U.col(base,U.TIGHT)
    U.stretch(where)
    var type_name: String = links.sources[kind].label
    U.trim(U.txt(where,db.title(prop) if prop else "Phone only",U.BODY,_paint(kind,U.INK),U.HEAVY))
    var subtitle:String=db.location(prop) if prop else "Link a "+type_name+" on the island"
    if props.size()>1 and not here:subtitle+="   +%d more"%(props.size()-1)
    U.trim(U.txt(where,subtitle,U.CAPTION,_paint(kind,U.SOFT),U.REGULAR))
    if linked and app.modules.has("travel"):
        var travel_label:String=app.modules.travel.label(prop)
        if travel_label:U.round_btn(base,"location",travel_label,app.modules.travel.visit.bind(prop),U.ACTION,_pale(kind),_paint(kind,U.PINE))
    if here and not linked:
        U.button(base,"Link here",_attach.bind(prop,selected),_paint(kind,U.PINE),_paint(kind,U.WHITE),"link", U.TOOL)
    else:
        U.button(base,"Links" if props else "Link object",app.open.bind("device_link",{"device":selected,"kind":kind}),_paint(kind,U.FOG),_paint(kind,U.INK),"link", U.TOOL)

func edit(params:Dictionary):
    var uid:String=params.get("device","")
    var previous:=links.entry(uid)
    var kind: String = params.get("kind",links.kind_for(uid))
    if not providers.has(kind):
        app.back.call_deferred()
        return
    var prop: String = params.get("prop","")
    var source := links.sources[kind]
    var frame: VBoxContainer = ui.window("Edit device" if previous else source.pair,641,572,"",false,source.palette)
    var body := U.sheet(frame,_pale(kind),U.R_CARD,U.MD,U.SM)
    var row := U.row(body,U.GAP)
    U.texture(row,U.Art.icon(kind),88)
    var copy := U.col(row,U.HAIR,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(copy)
    U.txt(copy,source.subtitle,U.BODY,_paint(kind,U.DARK),U.HEAVY)
    var note: String = source.get("edit_note",source.form_note) if previous else source.form_note
    U.wrap(U.txt(copy,note,U.SMALL,_paint(kind,U.INK),U.REGULAR))
    var fields := U.col(frame,U.SM)
    U.txt(fields,"Device name",U.SMALL,_paint(kind,U.INK),U.HEAVY)
    var label := U.input(fields,source.example_name,previous.get("name",""),U.LARGE,source.palette)
    label.max_length = 48
    U.gap(fields,0,U.XXS)
    U.txt(fields,source.address_label,U.SMALL,_paint(kind,U.INK),U.HEAVY)
    var address := U.input(fields,source.example_address,previous.get(source.address_field,""),U.LARGE,source.palette)
    address.max_length = source.address_length
    label.text_submitted.connect(func(_value): address.grab_focus())
    if not previous and providers[kind].has_method("suggest"):
        providers[kind].suggest(fields,label,address)
    var issue:=U.wrap(U.txt(frame,"",U.SMALL,_rust(kind)))
    if prop:
        issue.text="This will link to "+db.title(prop).left(36)+" on the island."
        U.font_color(issue,_paint(kind,U.PINE))
    U.gap(frame)
    var foot:=U.row(frame,U.SM)
    var submit:=_save.bind(kind,uid,label,address,prop,issue)
    if previous:
        U.button(foot,"Remove",_confirm_remove.bind(uid,foot,issue,kind),_pink(kind),_rust(kind),"trash",U.LARGE)
    U.gap(foot)
    U.button(foot,"Cancel",app.back,_paint(kind,U.FOG),_paint(kind,U.INK))
    U.button(foot,"Save" if previous else source.submit,submit,_paint(kind,U.PINE),_paint(kind,U.WHITE),"check")
    address.text_submitted.connect(func(_value):submit.call())
    label.grab_focus.call_deferred()
    if previous:label.select_all()

func _save(kind:String,uid:String,label:LineEdit,address:LineEdit,prop:String,issue:Label):
    var response:=links.save(kind,uid,label.text,address.text,prop)
    if response.has("error"):
        issue.text=response.error
        U.font_color(issue,_rust(kind))
        return
    if response.changed and providers[kind].has_method("address_saved"):
        providers[kind].address_saved(response.id)
    _world()
    _return_to(response.id)

func _return_to(uid:String):
    if app.trail and app.trail[-1][0]=="devices":
        app.trail[-1][1]["device"]=uid
        app.back()
    else:app.open("devices",{"device":uid},false)

func _confirm_remove(uid:String,row:Control,issue:Label,kind: String):
    U.clear(row)
    issue.text="Remove this saved device and its island links? Your real device won’t change."
    U.font_color(issue,_rust(kind))
    U.gap(row)
    U.button(row,"Keep device",app.back,U.FOG,U.INK)
    U.button(row,"Remove device",_remove.bind(uid),_rust(kind),_paint(kind,U.WHITE),"trash")

func _remove(uid:String):
    if not links.remove(uid):
        app.toast("Couldn’t remove this device.","help")
        return
    _world()
    _return_to("")

func choose_prop(params:Dictionary):
    var uid:String=params.device
    var kind:String=params.kind
    if not providers.has(kind):
        app.back.call_deferred()
        return
    var source := links.sources[kind]
    var title: String = source.link_title
    var frame:VBoxContainer=ui.window(title,678,558,links.entry(uid).get("name",""),false,source.palette)
    var menu:=U.scroll(frame,190)
    var list:=U.col(menu)
    U.stretch(list)
    for item:Dictionary in db.objects.values():
        if item.kind!=kind:continue
        var linked:=links.linked(item.id)
        var row:=U.row(U.sheet(list,_paint(kind,U.WHITE),U.R_CARD,U.MD,U.SM),U.GAP)
        U.texture(row,U.Art.item(db,item),U.EMBLEM)
        var title_col:=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(title_col)
        U.trim(U.txt(title_col,db.title(item.id),U.LEAD,_paint(kind,U.INK),U.HEAVY))
        U.trim(U.txt(title_col,db.location(item.id),U.CAPTION,_paint(kind,U.SOFT),U.REGULAR))
        if linked:
            var device:=links.entry(linked)
            U.trim(U.txt(title_col,"Linked to "+device.get("name","another device"),U.CAPTION,_paint(kind,U.PINE)))
        if linked==uid:
            U.button(row,"Unlink",_attach.bind(item.id,""),_paint(kind,U.FOG),_paint(kind,U.INK),"minus")
        else:
            U.button(row,"Replace link" if linked else "Link",_attach.bind(item.id,uid),_paint(kind,U.PINE),_paint(kind,U.WHITE),"link")
    var has_props:=list.get_child_count()>0
    if not has_props:
        U.texture(list,U.Art.icon(kind),124)
        U.txt(list,"No matching object yet.",U.LEAD,_paint(kind,U.SOFT),U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
    var footer:=U.row(frame,U.GAP)
    U.button(footer,"Build another" if has_props else "Build one",app.open.bind("build",{"kind":kind}),_paint(kind,U.MINT),_paint(kind,U.PINE),"build")
    U.gap(footer)
    U.button(footer,"Done",app.back,_paint(kind,U.FOG),_paint(kind,U.INK),"check")

func _attach(prop:String,uid:String):
    if not links.attach(prop,uid):
        app.toast("Couldn’t update the link.","help")
        return
    _world()
    if app.mode=="device_link":app.back()
    else:_show()
