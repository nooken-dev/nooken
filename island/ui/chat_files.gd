extends RefCounted
## Reading a selection is local. The player chooses Add, reviews the item
## chips in the composer, and presses Send before data leaves the game.
const U=preload("res://ui/paint.gd")
var app
var db
var owner
var trays:={}
var search_box
var listing
var detail
var current:=""
var current_data:={}
var add_button
var controls:={}
var tray_panel
var chips:Dictionary={}
var inspected:TextEdit
var apply_excerpt:Button
var show_full:=false
var excerpt:TextEdit
var seen:=0

func setup(controller,host):
    app=controller
    db=app.db
    owner=host
    app.pages["codex_files"]=files
    app.pages["chat_preview"]=inspect_attachment

func address(key:String,chat_id:Variant=null)->String:
    return key+"@"+(db.projects[key].get("chat","") if chat_id==null else chat_id)

func has_items(key:String,chat_id:String)->bool:
    return not trays.get(address(key,chat_id),[]).is_empty()

func tray(key:String)->Array:
    var id=address(key)
    if not trays.has(id):trays[id]=[]
    return trays[id]

func relocate(old:String,key:String):
    var target=address(key)
    if old!=target and trays.has(old):trays[target]=trays[old];trays.erase(old)

func add_editor(key:String,params:Dictionary):
    var items=tray(key)
    var data={"editor":true,"web":params.get("web",false),"id":"@web" if params.get("web",false) else "editor","title":params.get("file","").get_file(),"file":params.get("file",""),"text":params.get("selection","")}
    if data.web:data.title="Web excerpt" if params.get("excerpt",true) else "Page link"
    elif not data.title:data.title="Selection"
    for i in items.size():
        if items[i].id==data.id:items[i]=data;return
    items.push_front(data)

func expand(key:String)->Dictionary:
    var extra=""
    var photos=[]
    var labels=[]
    for item in tray(key):
        if item.get("editor",false):
            if item.file:extra+=("\n\nWeb reference: " if item.get("web",false) else "\n\nEditor file: ")+item.file
            if item.text:extra+="\n\nSelected text:\n"+item.text
        elif item.has("photo"):photos.append(item.photo)
        else:extra+="\n\nIsland file: "+item.title+"\n"+item.text
        labels.append(item.title)
    return {"extra":extra,"photos":photos,"labels":labels}

func render(key:String,target):
    tray_panel=target
    chips.clear()
    U.clear(target)
    var items=tray(key)
    target.visible=not items.is_empty()
    if not target.visible:return
    var grid=U.grid(target,mini(items.size(),2 if owner.desk.active() else 3),U.XS)
    for item in items:
        var group=U.sheet(grid,U.WHITE,U.R_SMALL,U.XXS,U.XXS)
        U.stretch(group)
        var row=U.row(group,U.XXS)
        var icon:Variant=U.Art.item(db,db.objects[item.id]) if item.has("photo") and db.objects.has(item.id) else ("browser" if item.get("web",false) else "file")
        var chip=U.button(row,item.title,app.open.bind("chat_preview",{"id":item.id}),U.CLEAR,U.PINE,icon,U.DENSE,U.XS)
        chip.clip_text=true
        chip.alignment=HORIZONTAL_ALIGNMENT_LEFT
        chip.tooltip_text="Review before sending  ·  "+item.title
        U.stretch(chip)
        chips[item.id]=chip
        U.round_btn(row,"close","Remove "+item.title,_discard.bind(key,item.id,item),U.DENSE,U.CLEAR)

func _discard(key:String,id:String,expected:Dictionary={}):
    if key!=db.active:return
    var items=tray(key)
    for entry in items:
        if entry.id==id and (not expected or is_same(expected,entry)):
            items.erase(entry)
            render(key,tray_panel)
            return

func inspect_attachment(params:Dictionary):
    var item:Dictionary={}
    for entry in tray(db.active):
        if entry.id==params.id:item=entry;break
    if not item:app.back.call_deferred();return
    var image:bool=item.has("photo")
    var root=app.ui.window("Review attachment",920,779,db.project().name)
    var head=U.row(root)
    U.glyph(head,"camera" if image else ("browser" if item.get("web",false) else "file"),U.ICON_LG,U.PINE)
    var name:String=item.get("file",item.title)
    U.trim(U.txt(head,name if name else item.title,U.LEAD,U.DARK,U.HEAVY)).tooltip_text=name
    inspected=null
    if image:
        var photo=preload("res://world/props.gd").image(db.image_path(db.objects.get(item.id,{}),false))
        if photo:
            U.stretch(U.texture(root,photo,230,296),true)
            U.wrap(U.txt(root,"Only the %d × %d preview is attached. The original stays on the island."%[photo.get_width(),photo.get_height()],U.SMALL,U.SOFT,U.REGULAR))
        else:U.wrap(U.txt(root,"This preview is unavailable. Remove it and choose another picture.",U.BODY,U.CORAL))
    else:
        U.wrap(U.txt(root,"Your draft includes the name above and the text below. Edit this excerpt without changing the original.",U.SMALL,U.SOFT,U.REGULAR))
        inspected=U.text_box(root,"Leave blank to include only the name.",U.EDIT_PAGE)
        inspected.name = "AttachmentExcerpt"
        inspected.text=item.get("text","")
        U.stretch(inspected,true)
    var buttons=U.row(root,U.GAP)
    U.button(buttons,"Remove from draft",remove_reviewed.bind(item),U.FOG,U.INK,"close", U.ACTION)
    U.gap(buttons)
    if image:apply_excerpt=U.button(buttons,"Back to draft",app.back,U.PINE,U.WHITE,"back",U.LARGE)
    else:
        var count=U.txt(buttons,"",U.SMALL,U.SOFT,U.REGULAR)
        U.button(buttons,"Cancel",app.back,U.WHITE,U.INK,"",U.LARGE)
        apply_excerpt=U.button(buttons,"Use excerpt",_update_excerpt.bind(item),U.PINE,U.WHITE,"check",U.LARGE)
        var validate=func():
            var bytes=inspected.text.to_utf8_buffer().size()
            apply_excerpt.disabled=bytes>63000 or (not name and inspected.text.strip_edges().is_empty())
            count.text=String.humanize_size(bytes)+" / 61.5 KiB"
            count.modulate=U.CORAL if apply_excerpt.disabled else U.color(&"chat_files.inspect_attachment_paint")
        inspected.text_changed.connect(validate)
        validate.call()
        inspected.grab_focus()

func remove_reviewed(item:Dictionary):
    tray(db.active).erase(item)
    app.back()

func _update_excerpt(item:Dictionary):
    if item in tray(db.active) and inspected.text.to_utf8_buffer().size()<=63000:
        item.text=inspected.text
        app.back()

func files(params:Dictionary):
    var claude:bool=app.service.chats.provider(db.active)=="claude"
    var root=app.ui.window("Attach to Claude" if claude else "Attach to Pip chat",1090,805,"Choose text or an image preview. Only the attachments you add will be included when you send your message.")
    var body=U.row(root,U.LG)
    U.stretch(body,true)
    var nav=U.col(body)
    nav.custom_minimum_size.x=393
    search_box=U.input(nav,"Find island files…")
    search_box.text_changed.connect(_populate)
    listing=U.col(U.scroll(nav),U.SNUG)
    U.stretch(listing)
    var pane=U.sheet(body,U.WHITE,U.R_CARD,U.LG,U.MD)
    U.stretch(pane,true)
    detail=U.col(pane)
    current=""
    current_data={}
    _populate("")
    var target:String=params.get("id",db.hand)
    if controls.has(target):_preview(target)
    elif controls:_preview(controls.keys()[0])
    search_box.grab_focus()

func _selected(id:String)->bool:
    for entry in tray(db.active):
        if entry.id==id:return true
    return false

func _populate(q:String):
    U.clear(listing)
    controls.clear()
    var results:=[]
    var term=q.strip_edges().to_lower()
    for item in db.objects.values():
        if not item.has("asset") or not item.get("text",false) and item.kind!="photo":continue
        if term and not term in item.filename.to_lower() and not term in db.title(item.id).to_lower():continue
        results.append(item)
    results.sort_custom(func(a,b):
        if a.id==db.hand:return true
        if b.id==db.hand:return false
        if (a.holder=="bag")!=(b.holder=="bag"):return a.holder=="bag"
        return a.filename.naturalnocasecmp_to(b.filename)<0)
    for i in mini(80,results.size()):
        var o=results[i]
        var btn=U.button(listing,"",_preview.bind(o.id),U.MINT if current==o.id else U.WHITE,U.INK,"",U.ROW_MD,0,U.R_CONTROL)
        U.stretch(btn)
        var row=U.row(btn,U.GAP)
        U.fill(row,U.SM)
        U.texture(row,U.Art.item(db,o),U.BADGE)
        var text=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(text)
        U.trim(U.txt(text,o.filename,U.BODY,U.INK,U.HEAVY))
        U.trim(U.txt(text,db.location(o.id),U.CAPTION,U.SOFT,U.REGULAR))
        if _selected(o.id):U.glyph(row,"check",U.ICON_MD,U.PINE)
        controls[o.id]=btn
    if not results:U.txt(listing,"No matching text or photos",U.SMALL,U.SOFT)
    elif results.size()>80:U.txt(listing,"Search to narrow the list.",U.SMALL,U.SOFT)
    _highlight()

func _highlight():
    for id in controls:
        controls[id].add_theme_stylebox_override("normal",U.plate(U.MINT if current==id else U.WHITE,U.R_CONTROL,0,0))

func _preview(id:String):
    if not db.objects.has(id):return
    seen+=1
    current=id
    current_data={}
    _highlight()
    U.clear(detail)
    var obj:Dictionary=db.objects[id]
    U.trim(U.txt(detail,obj.filename,U.HEADING,U.INK,U.HEAVY))
    if obj.kind=="photo":
        var image=preload("res://world/props.gd").image(db.image_path(obj,false))
        if not image:
            U.wrap(U.txt(detail,"This picture has no preview.",U.BODY,U.SOFT))
            return
        U.stretch(U.texture(detail,image,230,268),true)
        U.wrap(U.txt(detail,"Send this preview (%d × %d). The original stays on your island."%[image.get_width(),image.get_height()],U.SMALL,U.SOFT,U.REGULAR))
        current_data={"id":id,"title":obj.filename,"photo":obj.asset}
        _buttons()
    else:
        var hint=U.txt(detail,"Opening a local copy…",U.SMALL,U.SOFT)
        app.service.request("read",{"asset":obj.asset},_contents.bind(id,seen,hint))

func _contents(result:Dictionary,id:String,serial:int,hint):
    if app.mode!="codex_files" or serial!=seen or id!=current or not is_instance_valid(hint):return
    if result.has("error"):
        hint.text=result.error
        U.wrap(hint)
        return
    if result.get("text","").length()>250000:
        hint.text="This file is too large to preview. Paste a short excerpt into the chat."
        U.wrap(hint)
        return
    hint.text="Select a passage or include the whole document."
    excerpt=U.text_box(detail,"Empty file",U.EDIT_PAGE)
    excerpt.editable=false
    excerpt.text=result.text
    U.font_color(excerpt,U.INK,&"font_readonly_color")
    excerpt.add_theme_stylebox_override("read_only",U.plate(&"chat_files.contents_panel",U.R_CONTROL,U.MD,U.MD))
    U.stretch(excerpt,true)
    current_data={"id":id,"title":db.objects[id].filename}
    _buttons()
    _size()
    excerpt.caret_changed.connect(_size)
    excerpt.gui_input.connect(func(_e):_size.call_deferred())

func _size():
    if current_data.has("photo") or app.mode!="codex_files" or not is_instance_valid(excerpt) or not is_instance_valid(add_button):return
    var selected=excerpt.has_selection()
    var source=excerpt.get_selected_text() if selected else excerpt.text
    var valid=source.to_utf8_buffer().size()<=63000 and not source.is_empty()
    if not valid:add_button.text="Choose a shorter passage" if source else "Empty document"
    else:add_button.text="Add passage" if selected else "Add document"
    add_button.disabled=not valid

func _buttons():
    var line=U.row(detail,U.GAP)
    U.button(line,"Cancel",app.back,U.FOG,U.INK,"",U.LARGE)
    U.gap(line)
    add_button=U.button(line,"Add picture",_add,U.PINE,U.WHITE,"plus",U.LARGE)

func _add():
    if not current_data or current_data.id!=current:return
    if not current_data.has("photo"):
        _size()
        if add_button.disabled:return
        current_data.text=excerpt.get_selected_text() if excerpt.has_selection() else excerpt.text
    var items=tray(db.active)
    if not _selected(current) and items.size()>=4:
        app.toast("Remove an attachment before adding another.","file")
        return
    for entry in items:
        if entry.id==current:items.erase(entry);break
    items.append(current_data.duplicate())
    if app.trail and (app.trail.back()[0]=="codex" or app.trail.back()[1].get("companion",false)):app.back()
    else:app.open("codex")

