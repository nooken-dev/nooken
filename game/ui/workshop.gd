extends Node
## Machines are regular, movable pieces of furniture. Routes hold stable object
## IDs, so an island redesign can't silently redirect someone's documents.
const U=preload("res://ui/paint.gd")
const Kit=preload("res://features/workshop/kit.gd")
const Props=preload("res://world/props.gd")
const TYPES={"photo":"Photographs","tape":"Videos","disc":"Audio","code":"Code","paper":"Documents","model":"3D models","archive":"Other files","link":"Web links"}
const SHAPES={"original":"Original","square":"1∶1","portrait":"4∶5","landscape":"3∶2","wide":"16∶9"}
const FINISHES={"natural":"Pure","honey":"Honey","blue":"Sea","paper":"Sepia","mono":"B&W"}
var app
var db
var ui
var jobs:Dictionary={}
var result:Dictionary={}
var hover:=""
var cursor:=Vector2.ZERO
var ink:Control
var hint:Label
var proof:TextureRect
var recipe:Dictionary={}
var last_source:=""
var print_size:Label
var go:Button
var routes_scroll:=0
var scroll:ScrollContainer

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    app.pages.merge({"machine":machine,"route":route,"wire":wire})
    app.service.arrived.connect(_incoming)
    app.service.inventory_changed.connect(_inventory)

func _inventory():
    if app.mode=="machine":app.redraw()

func _pulse(id:String,picture:Texture2D=null):
    if app.stage.nodes.has(id):
        var obj=app.stage.nodes[id]
        if picture:Kit.set_print(obj,picture)
        Kit.pulse(obj)

func update(id:String,key:String,value:Variant)->bool:
    if not db.objects.has(id):return false
    var changed:Dictionary=db.objects[id].duplicate(true)
    changed[key]=value
    var issue:String=db.change({"put":[changed]},true)
    if issue:app.toast(issue,"help");return false
    return true

func _type(kind:String)->String:
    return "paper" if kind in ["mail","pdf","sheet"] else kind

func _can(id:String,kind:String)->bool:
    var k:String=db.objects.get(id,{}).get("kind","")
    return k!="" and k!="sorter" and db.accepts(id,{"kind":kind,"id":""})

func _incoming(id:String,items:Array):
    if db.objects.get(id,{}).get("kind")!="sorter":return
    _pulse(id)
    if db.objects[id].get("automatic",false):distribute(id,items)

func distribute(id:String,only:Array=[])->int:
    if not db.objects.has(id):return 0
    var config:Dictionary=db.objects[id].get("routes",{})
    var free:Dictionary={}
    var moves:=[]
    var waiting:=0
    var tray:Array=only if only else db.inside(id)
    for item in tray:
        if not db.objects.has(item.id) or db.objects[item.id].holder!=id:continue
        var dst:String=config.get(_type(item.kind),"")
        if not _can(dst,item.kind):
            waiting+=1
            continue
        if not free.has(dst):
            var slots:Array=range(int(db.spec(dst).capacity))
            for existing in db.inside(dst):slots.erase(int(existing.slot))
            free[dst]=slots
        if not free[dst]:
            waiting+=1
            continue
        moves.append(db.at_slot(item,dst,free[dst].pop_front()))
    if moves:
        var issue:String=db.change({"put":moves},true)
        if issue:
            app.toast(issue,"help")
            return 0
        for destination in free:
            if db.objects[destination].kind in ["nas","plotter"]:_pulse(destination)
        _pulse(id)
        app.sound.cue("drop")
        app.service.inventory_changed.emit()
    var label:=L10n.text("Sorted %d")%moves.size() if moves else L10n.text("No free destination")
    if waiting:label+=L10n.text("  ·  %d left in the tray")%waiting
    app.toast(label,"check" if moves else "folder")
    return moves.size()

func machine(p:Dictionary):
    var id:String=p.get("id","")
    if not db.objects.has(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    match o.kind:
        "sorter":_sorter(o)
        "plotter":_plotter(o)
        "nas":_storage(o)
        "toolbox":_caddy(o)
        _:app.back.call_deferred()

func _controls(root:Control,o:Dictionary)->HBoxContainer:
    var line=U.row(root,U.SM)
    U.round_btn(line,"more",L10n.text("Item options"),app.open.bind("item",{"id":o.id}))
    if o.kind!="toolbox":
        U.button(line,L10n.text("Tray") if o.kind=="sorter" else (L10n.text("Change photo") if o.kind=="plotter" else L10n.text("Files")),app.open.bind("storage",{"id":o.id}),U.MINT,U.PINE,"folder")
        U.button(line,L10n.text("Import"),app.import_files.bind(o.id),U.FOG,U.INK,"download")
    U.gap(line)
    return line

func _sorter(o:Dictionary):
    var id:String=o.id
    var items:Array=db.inside(id)
    var root=ui.window(db.title(id),934,753,"Connect each kind of delivery to a place on your island.")
    var bar=U.row(U.sheet(root,U.SEA,U.R_GROUP,U.LG,U.SM))
    U.texture(bar,U.Art.item(db,o),99,91)
    var text=U.col(bar,U.HAIR)
    U.stretch(text)
    U.trim(U.txt(text,db.project().name,U.LEAD,U.DARK,U.HEAVY))
    var incoming:bool=app.service.inbox()==id
    U.trim(U.txt(text,L10n.text("Drops and downloads arrive here") if incoming else L10n.text("Drops and downloads go to ")+db.title(app.service.inbox()),U.SMALL,U.DARK,U.REGULAR))
    if db.stored(id):U.badge(bar,L10n.text("Place on island"),U.PAPER,U.DARK)
    else:U.button(bar,L10n.text("Use pockets") if incoming else L10n.text("Receive here"),_set_inbox.bind("" if incoming else id),U.WHITE,U.PINE,"download")
    var head=U.row(root)
    U.txt(head,L10n.text("Delivery routes"),U.LEAD,U.INK,U.HEAVY)
    U.badge(head,L10n.text("%d in tray")%items.size(),U.FOG,U.INK)
    U.gap(head)
    var auto:bool=o.get("automatic",false)
    U.button(head,L10n.text("Sort on arrival") if auto else L10n.text("Sort by hand"),_automatic.bind(id,not auto),U.MINT if auto else U.FOG,U.PINE if auto else U.INK,"check" if auto else "pointer",U.TOOL,null,null,U.BODY)
    scroll=U.scroll(root,290.)
    var stack=U.col(scroll,U.SNUG)
    U.stretch(stack)
    for kind in TYPES:
        var dst:String=o.get("routes",{}).get(kind,"")
        var linked:bool=_can(dst,kind)
        var row=U.row(U.sheet(stack,U.WHITE,U.R_CONTROL,U.GAP,U.XS),U.GAP)
        U.texture(row,U.Art.icon(kind),54,49)
        U.txt(row,TYPES[kind],U.BODY,U.INK,U.HEAVY).custom_minimum_size.x=138
        U.glyph(row,"forward",U.ICON,U.SOFT)
        if linked:
            U.texture(row,U.Art.item(db,db.objects[dst]),55,48)
            U.trim(U.txt(row,db.title(dst),U.BODY,U.PINE,U.HEAVY))
            var n:int=db.inside(dst).size()
            var cap:int=db.spec(dst).capacity
            U.badge(row,"%d / %d"%[n,cap],U.SUN if n>=cap else U.MINT,U.DARK,U.CAPTION)
        else:
            U.trim(U.txt(row,L10n.text("No connection") if not dst else L10n.text("Missing destination"),U.SMALL,U.SOFT,U.REGULAR))
        U.button(row,L10n.text("Change") if linked else L10n.text("Connect"),_choose.bind(id,kind,"route"),U.FOG if linked else U.MINT,U.PINE,"", U.COMPACT,null,null,U.SMALL)
        U.round_btn(row,"pointer",L10n.text("Pick a destination in the world"),_choose.bind(id,kind,"wire"),U.COMPACT,U.SEA,U.DARK)
    scroll.set_deferred("scroll_vertical",routes_scroll)
    var foot=_controls(root,o)
    U.button(foot,L10n.text("Sort tray"),distribute.bind(id),U.PINE,U.WHITE,"send").disabled=items.is_empty()

func _set_inbox(id:String):
    db.project().inbox=id
    if db.persist("projects",db.projects):app.redraw()
    else:app.toast(db.warning,"help")

func _automatic(id:String,value:bool):
    if update(id,"automatic",value):app.redraw()

func _choose(id:String,kind:String,page:String):
    if is_instance_valid(scroll):routes_scroll=scroll.scroll_vertical
    app.open(page,{"id":id,"kind":kind})

func route(p:Dictionary):
    var root=ui.window("Send "+TYPES[p.kind].to_lower()+" to…",732,720,"A full destination leaves deliveries in the tray.")
    var stack=U.col(U.scroll(root,311),U.SM)
    U.stretch(stack)
    var options:Array=[]
    for it in db.objects:
        if _can(it,p.kind):options.append(it)
    options.sort_custom(func(a,b):return db.title(a).naturalnocasecmp_to(db.title(b))<0)
    for dst in options:
        var row=U.row(U.sheet(stack,U.WHITE,U.R_CARD,U.MD,U.XS))
        U.texture(row,U.Art.item(db,db.objects[dst]),73,63)
        var details=U.col(row,0)
        U.stretch(details)
        U.trim(U.txt(details,db.title(dst),U.LEAD,U.INK,U.HEAVY))
        U.trim(U.txt(details,db.location(dst),U.SMALL,U.SOFT,U.REGULAR))
        var count:int=db.inside(dst).size()
        var cap:int=db.spec(dst).capacity
        U.badge(row,"%d / %d"%[count,cap],U.SUN if count>=cap else U.MINT,U.DARK)
        U.round_btn(row,"send",L10n.text("Connect"),connect_route.bind(p,dst),U.TOOL,U.PINE,U.WHITE)
    var footer=U.row(root)
    U.button(footer,L10n.text("Disconnect"),connect_route.bind(p,""),U.FOG,U.INK,"close")
    U.gap(footer)
    U.button(footer,L10n.text("Pick on island"),_swap.bind("wire",p),U.MINT,U.PINE,"pointer")

func _swap(page:String,p:Dictionary):
    app._navigate(page,p)

func connect_route(p:Dictionary,dest:String):
    if not db.objects.has(p.id):app.close_all();return
    if dest and not _can(dest,p.kind):app.toast(L10n.text("Choose a container that fits ")+TYPES[p.kind].to_lower()+".","help");return
    var routes:Dictionary=db.objects[p.id].get("routes",{}).duplicate()
    if dest:routes[p.kind]=dest
    else:routes.erase(p.kind)
    if update(p.id,"routes",routes):
        app.back()
        _pulse(p.id)
        app.toast(L10n.text("Connected · ")+db.title(dest) if dest else L10n.text("Disconnected"),"link")

func wire(p:Dictionary):
    ink=U.layer(ui.overlay)
    ink.draw.connect(_draw)
    U.watch_draw(ink)
    var capsule=U.sheet(ui.overlay,U.PAPER,U.R_GROUP,U.XL,U.GAP)
    U.anchor(capsule,Control.PRESET_CENTER_TOP,Vector2(803,85),Vector2(0,30))
    var bar=U.row(capsule)
    U.texture(bar,U.Art.icon(p.kind),68,62)
    var tags=U.col(bar,0)
    U.stretch(tags)
    U.trim(U.txt(tags,TYPES[p.kind]+L10n.text("  ·  Pick a destination"),U.LEAD,U.INK,U.HEAVY))
    hint=U.trim(U.txt(tags,L10n.text("Move with WASD, then click a place to connect."),U.SMALL,U.SOFT,U.REGULAR))
    U.button(bar,L10n.text("All places"),_swap.bind("route",p),U.MINT,U.PINE,"list")
    U.round_btn(bar,"close",L10n.text("Cancel"),app.back)

func point(pos:Vector2,blocked:bool):
    cursor=pos
    hover="" if blocked else app.stage.pick(cursor)
    if _can(hover,app.args.kind):hint.text=db.title(hover)+L10n.text(" · Click to connect")
    else:hint.text=L10n.text("Move with WASD, then click a place to connect.")
    ink.queue_redraw()

func wire_click(id:String):
    if id:connect_route(app.args,id)

func _draw():
    if app.mode!="wire":return
    var from=Vector2(ink.size.x*.5,113.)
    var valid=_can(hover,app.args.kind)
    var colour := U.color(U.SUN if valid else U.KEYCAP)
    var edge := U.color(U.FRAME_RIM)
    if app.stage.nodes.has(app.args.id):
        var pos:Vector2=app.stage.screen_anchor(app.args.id)
        if ink.get_rect().has_point(pos):from=pos
    var delta:=fmod(Time.get_ticks_msec()*.001,1.)
    var n=maxi(1,ceili(from.distance_to(cursor)/18.))
    for i in n:
        var weight=(i+delta)/n
        var pos=from.lerp(cursor,weight)-Vector2(0.,sin(weight*PI)*minf(74.,n*2.))
        ink.draw_circle(pos,4.4,edge,true,-1.,true)
        ink.draw_circle(pos,3.1,colour,true,-1.,true)
    ink.draw_arc(cursor,21.,0.,TAU,56,edge,6.,true)
    ink.draw_arc(cursor,21.,0.,TAU,56,colour,3.,true)


func _plotter(o:Dictionary):
    var id:String=o.id
    var pages:Array=db.inside(id)
    var root=ui.window(db.title(id),965,686 if pages else 507,"Adjust a copy of your photo. The original stays in the tray.")
    if not pages:
        var header=U.row(U.sheet(root,U.SEA,U.R_CARD,U.LG,U.SNUG))
        U.texture(header,U.Art.item(db,o),137,113)
        var copy=U.col(header,U.XXS)
        U.txt(copy,L10n.text("Choose a photo from your pockets"),U.LEAD,U.DARK,U.HEAVY)
        U.txt(copy,L10n.text("You can also insert a picture by hand."),U.SMALL,U.DARK,U.REGULAR)
        var grid=U.grid(U.scroll(root,97.,true),1)
        grid.columns=200
        for it in db.inside("bag"):
            if it.kind=="photo":app.modules.pockets._tile(grid,it,app.modules.pockets._insert.bind(it.id,id),"",132,125)
        if grid.get_child_count()==0:U.txt(grid,L10n.text("No photos here yet. Import a picture or take a camera shot."),U.BODY,U.SOFT)
        _controls(root,o)
        return
    var original:Dictionary=pages[0]
    var thumb:Texture2D=Props.image(db.image_path(original))
    if not thumb:
        U.txt(root,L10n.text("This picture has no preview. Try a PNG or JPEG."),U.SMALL,U.SOFT)
        _controls(root,o)
        return
    if last_source!=original.id:
        recipe={"name":original.filename.get_basename()+" print","shape":"original","finish":"natural","edge":3072,"jpeg":false,"rotation":0}
        last_source=original.id
    var middle=U.row(root,U.XL)
    U.stretch(middle,true)
    var paper=U.col(U.sheet(middle,&"workshop.plotter_panel",U.R_CARD,U.LG,U.LG))
    var paper_title=U.row(paper,U.SNUG)
    U.trim(U.txt(paper_title,db.title(original.id),U.BODY,U.DARK,U.HEAVY))
    U.round_btn(paper_title,"rotate",L10n.text("Rotate clockwise"),_turn,U.TOOL,U.WHITE,U.DARK)
    var mount=U.sheet(paper,U.WHITE,U.R_SMALL,U.GAP,U.GAP)
    U.stretch(mount,true)
    proof=U.texture(mount,null,374,308)
    U.stretch(proof,true)
    proof.material=ShaderMaterial.new()
    proof.material.shader=preload("res://assets/shaders/proof.gdshader")
    print_size=U.txt(paper,"",U.SMALL,U.DARK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
    var controls=U.col(middle,U.SM,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(controls)
    U.txt(controls,L10n.text("New file"),U.BODY,U.DARK,U.HEAVY)
    var file=U.input(controls,L10n.text("Print name"),recipe.name,U.ACTION)
    file.max_length=120
    file.text_changed.connect(func(t):recipe.name=t)
    _choice(controls,L10n.text("Center crop"),"shape",SHAPES)
    _choice(controls,L10n.text("Finish"),"finish",FINISHES)
    _choice(controls,L10n.text("Longest edge"),"edge",{512:"512 px",1024:"1,024 px",2048:"2,048 px",3072:"3,072 px"})
    _choice(controls,L10n.text("File type"),"jpeg",{false:"PNG",true:"JPEG"})
    var foot=_controls(root,o)
    if db.objects.has(result.get(id,"")):U.button(foot,L10n.text("Last print"),app.open.bind("item",{"id":result[id]}),U.MINT,U.PINE,"eye")
    go=U.button(foot,L10n.text("Printing…") if jobs.has(id) else L10n.text("Print to pockets"),make_print.bind(id),U.PINE,U.WHITE,"camera",U.LARGE)
    go.disabled=jobs.has(id)
    _update_proof(original)

func _turn():
    recipe.rotation=(int(recipe.rotation)+1)%4
    app.redraw()

func _choice(parent:Control,title:String,key:String,values:Dictionary):
    U.txt(parent,title,U.BODY,U.DARK,U.HEAVY)
    var row=U.row(parent,U.XS)
    for option in values:
        var on:bool=recipe[key]==option
        var btn=U.button(row,values[option],_option.bind(key,option),U.PINE if on else U.FOG,U.WHITE if on else U.INK,"",U.TOOL)
        U.stretch(btn)

func _option(key:String,value):
    recipe[key]=value
    app.redraw()

func _update_proof(original:Dictionary):
    var image:Image=Props.image(db.image_path(original)).get_image()
    for i in int(recipe.rotation):image.rotate_90(CLOCKWISE)
    var w:=image.get_width()
    var h:=image.get_height()
    var ratio:float={"square":1.,"portrait":.8,"landscape":1.5,"wide":16./9.}.get(recipe.shape,float(w)/h)
    var cut:=Vector2i(maxi(1,roundi(minf(w,h*ratio))),maxi(1,roundi(minf(h,w/ratio))))
    image=image.get_region(Rect2i(Vector2i((w-cut.x)/2,(h-cut.y)/2),cut))
    proof.texture=ImageTexture.create_from_image(image)
    proof.material.set_shader_parameter("finish",FINISHES.keys().find(recipe.finish))
    print_size.text=L10n.text("Centered  ·  ")+SHAPES[recipe.shape]+"  ·  "+str(90*int(recipe.rotation))+"°  ·  "+(L10n.text("JPEG") if recipe.jpeg else L10n.text("PNG"))

func make_print(id:String):
    var photo:Array=db.inside(id)
    if not photo or photo[0].kind!="photo" or jobs.has(id):return
    var params:Dictionary=recipe.duplicate()
    params.asset=photo[0].asset
    params.name=params.name.strip_edges().validate_filename()
    if not params.name:app.toast(L10n.text("Choose a name for your print."),"help");return
    jobs[id]=app.service.request("print",params,_printed.bind(id))
    if is_instance_valid(go):
        go.disabled=true
        go.text=L10n.text("Printing…")
    _pulse(id,Props.image(db.image_path(photo[0])))

func _printed(response:Dictionary,id:String):
    jobs.erase(id)
    if response.has("error"):
        _inventory()
        app.toast(response.error,"help")
        return
    var item:Dictionary=db.incoming(db.file_item(response))
    var issue:String=db.change({"put":[item]})
    if issue:app.toast(issue,"help");return
    result[id]=item.id
    app.service.inventory_changed.emit()
    _pulse(id,Props.image(db.image_path(item)))
    app.sound.cue("pickup")
    app.toast(L10n.text("Printed ")+item.filename+"  ·  "+db.title(item.holder),"bag")

func _storage(o:Dictionary):
    var id:String=o.id
    var contents:Array=db.inside(id)
    var root=ui.window(db.title(id),780,602,"Keep copies in a local folder or a mapped network drive.")
    var cap:int=db.spec(id).capacity
    var used:=0
    for entry in contents:used+=int(entry.get("bytes",0))
    var banner=U.row(U.sheet(root,U.SEA,U.R_GROUP,U.XL,U.SM))
    U.texture(banner,U.Art.item(db,o),132,120)
    var text=U.col(banner,U.XXS)
    U.stretch(text)
    U.txt(text,L10n.text("%d of %d slots")%[contents.size(),cap],U.HEADING,U.DARK,U.HEAVY)
    U.txt(text,String.humanize_size(used)+L10n.text("  ·  Stored on the island"),U.SMALL,U.DARK)
    var row=U.row(root)
    U.txt(row,L10n.text("Backup folder"),U.LEAD,U.INK,U.HEAVY)
    U.gap(row)
    U.button(row,L10n.text("Choose folder"),_choose_dir.bind(id),U.MINT,U.PINE,"folder")
    var saved:String=o.get("backup","")
    var path=U.trim(U.txt(U.sheet(root,U.WHITE,U.R_CONTROL,U.LG,U.MD),saved if saved else L10n.text("No destination selected"),U.SMALL,U.DARK,U.REGULAR))
    path.tooltip_text=saved
    U.wrap(U.txt(root,L10n.text("Each backup creates a new ZIP with the files in this machine. Use Open ZIP to bring back copies. Existing files stay in place."),U.SMALL,U.SOFT,U.REGULAR))
    if result.has(id):
        var label=U.trim(U.txt(root,L10n.text("Last backup · ")+result[id].get_file(),U.SMALL,U.PINE,U.HEAVY))
        label.tooltip_text=result[id]
    U.gap(root)
    var foot=_controls(root,o)
    U.button(foot,L10n.text("Open ZIP"),app.import_files.bind(id,true),U.FOG,U.INK,"folder")
    U.button(foot,L10n.text("Backing up…") if jobs.has(id) else L10n.text("Back up"),backup.bind(id),U.PINE,U.WHITE,"upload").disabled=not saved or not contents or jobs.has(id)

func _choose_dir(id:String):
    app.file_dialog(FileDialog.FILE_MODE_OPEN_DIR,"Choose a backup folder",set_folder.bind(id))

func set_folder(path:String,id:String):
    if update(id,"backup",path):_inventory()

func backup(id:String):
    if jobs.has(id) or not db.objects.has(id):return
    var folder:String=db.objects[id].get("backup","")
    if not folder:return
    var stamp=Time.get_datetime_string_from_system(false,true).replace(":","-")
    var label:String=str(db.title(id)).validate_filename()+" "+stamp+" "+str(db.native.uid()).left(6)+".zip"
    jobs[id]=app.service.request("export",{"items":db.inside(id),"path":folder.path_join(label)},_saved.bind(id))
    _inventory()
    _pulse(id)

func _saved(response:Dictionary,id:String):
    jobs.erase(id)
    if response.has("path"):result[id]=response.path
    _inventory()
    if response.has("error"):app.toast(response.error,"help")
    else:
        _pulse(id)
        app.toast(L10n.text("Backed up ")+response.path.get_file(),"check")

func _caddy(o:Dictionary):
    var root=ui.window(db.title(o.id),727,664,"Choose a set to place and customize. Each piece is usable.")
    var stack=U.col(U.scroll(root,180.))
    U.stretch(stack)
    for plan in [["station","computer","Work corner","Computer, lamp, keyboard, USB and chair"],["atelier","plotter","Print shop","Connected sorter, photo plotter and storage"],["screening","tv","Movie night","TV, stereo, sofa and a media case"],["room","house","Quick room","Walls, windows, entrance and optional roof"]]:
        var line=U.row(U.sheet(stack,U.WHITE,U.R_CARD,U.MD,U.SNUG))
        U.texture(line,U.Art.icon(plan[1],int(o.style)),94,85)
        var copy=U.col(line,U.XXS)
        U.stretch(copy)
        U.trim(U.txt(copy,plan[2],U.LEAD,U.INK,U.HEAVY))
        U.trim(U.txt(copy,plan[3],U.SMALL,U.SOFT,U.REGULAR))
        U.button(line,L10n.text("Place"),app.open.bind("build",{"kind":plan[0]}),U.PINE,U.WHITE,"build")
    var foot=_controls(root,o)
    U.button(foot,L10n.text("Your layouts"),app.modules.plans.library,U.MINT,U.PINE,"folder")
    U.button(foot,L10n.text("All pieces"),app.open.bind("build"),U.MINT,U.PINE,"grid")

