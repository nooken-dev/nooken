extends RefCounted
## Customization belongs to the project. Images are local textures, never sent
## to a website. Shortcuts resolve only when the player chooses to open one.
const U=preload("res://ui/paint.gd")
const Props=preload("res://world/props.gd")
const Actions=preload("res://keypad/actions.gd")
const Cards=preload("res://board/cards.gd")
const INITIAL=[
    {"title":"DuckDuckGo","url":"https://duckduckgo.com/","icon":"find"},
    {"title":"Wikipedia","url":"https://en.wikipedia.org/","icon":"file"},
    {"title":"GitHub","url":"https://github.com/","icon":"terminal"},
    {"title":"YouTube","url":"https://www.youtube.com/","icon":"play"},
    {"title":"Godot Docs","url":"https://docs.godotengine.org/","icon":"help"}
]
const ICONS=["browser","work","terminal","play","find","file","help","pin","location","note","camera","link"]
const VIEWS={"pier":"Pier","garden":"Spring","plain":"Plain"}
var app
var browser
var db
var art:Dictionary={}
var image:TextureRect
var title:Label
var content:VBoxContainer
var configure:Button
var add:Button
var favorites:GridContainer
var shortcuts:GridContainer
var picks:Dictionary={}
var edit_rows:Array=[]
var icon_buttons:Dictionary={}
var slot:=-1
var edit_name:LineEdit
var edit_url:LineEdit
var symbol:="browser"
var error:Label
var save:Button
var erase:Button
var reset:Button
var favorite_toggle:Button
var user_photo:Button
var photo_controls:Dictionary={}
var photo_find:LineEdit
var source_add:Button
var photo_list:VBoxContainer
var photo_page:=0
var photo_ids:Array=[]
var view_id:=""
var original:={}

func setup(controller):
    browser=controller
    app=controller.app
    db=controller.db

func options()->Dictionary:
    return db.project().get("start_page",{})

func links()->Array:
    return options().get("links",INITIAL)

func _art(choice:String,small:=false)->Texture2D:
    if choice=="plain":return null
    if VIEWS.has(choice):
        if not art.has(choice):
            var im:=Image.new()
            var bytes=FileAccess.get_file_as_bytes("res://art/samples/"+VIEWS[choice]+".bin")
            if im.load_jpg_from_buffer(bytes)!=OK:return null
            im.generate_mipmaps()
            art[choice]=ImageTexture.create_from_image(im)
        return art[choice]
    var item:Dictionary=db.lookup_item(choice)
    if item.get("kind")!="photo":return null
    return Props.image(db.image_path(item,small))

func _bg(c:Control,tex:Texture2D)->TextureRect:
    var pic=TextureRect.new()
    pic.mouse_filter=Control.MOUSE_FILTER_IGNORE
    pic.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    pic.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
    pic.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    pic.texture=tex
    c.add_child(pic)
    U.fill(pic)
    return pic

func draw(start:Control):
    U.clear(start)
    var plain=U.panel(start,&"browser.home_background",0)
    U.fill(plain)
    view_id=options().get("view","pier")
    image=_bg(start,_art(view_id))
    if image.texture:
        var wash=U.panel(start,&"browser.home_wallpaper_wash",0)
        wash.mouse_filter=Control.MOUSE_FILTER_IGNORE
        U.fill(wash)
    var scroll=U.scroll(start)
    U.fill(scroll)
    var center=U.center(scroll)
    U.stretch(center,true)
    var frame=U.sheet(center,&"browser.home_panel",35,32,27,9)
    content=U.col(frame,15)
    var top=U.row(content,13)
    U.texture(top,app.ui.badge("browser"),56)
    title=U.trim(U.txt(top,db.project().name,31,U.DARK,950))
    title.tooltip_text=db.project().name
    configure=U.button(top,"Customize",customize,U.MINT,U.PINE,"settings",41,14,16,16)
    configure.tooltip_text="Background and shortcuts for this work corner"
    var parent=U.sheet(content,U.WHITE,29,15,6,0)
    parent.add_theme_stylebox_override("panel",U.plate(U.WHITE,31,15,6,0,&"browser.home_search_border",2))
    var bar=U.row(parent,12)
    U.glyph(bar,"find",25,U.PINE)
    var find=U.input(bar,"Search the web","",50)
    browser.search=find
    find.add_theme_stylebox_override("normal",U.plate(U.CLEAR,20,8,0))
    find.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
    find.add_theme_font_size_override("font_size",20)
    browser.hints.attach(find)
    find.text_submitted.connect(browser._typed)
    U.round_btn(bar,"right","Go",_go,43,U.PINE,U.WHITE)
    shortcuts=U.grid(content,3,10)
    var items=links()
    for i in items.size():
        var link:Dictionary=items[i]
        var tile=U.button(shortcuts,link.title,browser.navigate.bind(link.url,false),&"browser.home_shortcut",U.DARK,link.get("icon","browser"),56,15,17,17)
        tile.tooltip_text=link.title+"\n"+link.url+"\nRight-click to edit"
        tile.alignment=HORIZONTAL_ALIGNMENT_LEFT
        tile.clip_text=true
        tile.gui_input.connect(_tile_event.bind(i))
        U.stretch(tile)
    add=U.button(shortcuts,"Add shortcut",edit.bind(-1,{}),&"browser.home_add_shortcut",U.INK,"plus",56,15,17,17)
    add.alignment=HORIZONTAL_ALIGNMENT_LEFT
    add.clip_text=true
    U.stretch(add)
    favorites=null
    if browser.data.stars and options().get("favorites",true):
        var row=U.row(content,9)
        U.trim(U.txt(row,"Favorites",19,U.DARK,900))
        U.button(row,"View all",browser.panel.bind("favorites"),U.CLEAR,U.PINE,"right",36,6,15,16)
        favorites=U.grid(content,3,9)
        for fav in browser.data.stars.slice(0,6):
            var btn=U.button(favorites,fav.title,browser.navigate.bind(fav.url,false),U.WHITE,U.INK,"pin",48,12,15,16)
            btn.clip_text=true
            btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
            btn.tooltip_text=fav.url
            U.stretch(btn)
    fit()

func _go():
    if is_instance_valid(browser.search):browser.navigate(browser.search.text,false)

func fit():
    if not is_instance_valid(content) or not is_instance_valid(browser.dock) or not is_instance_valid(browser.search):return
    var available:float=clampf(browser.dock.size.x-138.,255.,790.)
    content.custom_minimum_size.x=available
    var columns=clampi(int(available/215.),1,3)
    shortcuts.columns=columns
    if favorites:favorites.columns=columns
    configure.text="Customize" if available>=465. else ""
    configure.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT if configure.text else HORIZONTAL_ALIGNMENT_CENTER
    configure.expand_icon=configure.text.is_empty()
    configure.custom_minimum_size.x=42.
    title.add_theme_font_size_override("font_size",31 if available>=510. else 24)
    browser.search.placeholder_text="Search with "+browser.data.provider+" or enter a web address" if available>581. else "Search or enter address"

func _tile_event(e:InputEvent,i:int):
    if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_RIGHT:
        browser.app.consume()
        edit(i,links()[i])

func customize():
    browser.hints.close()
    browser.panel("personalize",true)

func _write(key:String,value)->bool:
    var before:Dictionary=options()
    var changed:Dictionary=before.duplicate(true)
    changed[key]=value
    db.project().start_page=changed
    if not db.persist("projects",db.projects):
        db.project().start_page=before
        app.toast("Couldn’t save start page changes.","help")
        return false
    if browser.empty and is_instance_valid(browser.start):
        var text:String=browser.search.text if is_instance_valid(browser.search) else ""
        browser.hints.close()
        draw(browser.start)
        browser.search.text=text
    return true

func _choose(id:String):
    if _write("view",id):customize()

func _toggle_favorites():
    if _write("favorites",not options().get("favorites",true)):customize()

func _move(index:int,by:int):
    var items=links().duplicate(true)
    var at=index+by
    if at<0 or at>=items.size():return
    items.insert(at,items.pop_at(index))
    if _write("links",items):customize()

func panel(box:Control):
    picks.clear()
    edit_rows.clear()
    var key:String=options().get("view","pier")
    U.trim(U.txt(box,db.project().name,19,U.DARK,930)).tooltip_text=db.project().name
    U.txt(box,"Background",17,U.PINE,830)
    var choices=U.row(box,8)
    for id in VIEWS:
        var holder=U.col(choices,5)
        U.stretch(holder)
        var selected=key==id
        var tile=U.button(holder,"",_choose.bind(id),U.MINT,U.PINE,"",68,0,14)
        var frame=U.panel(tile,&"browser.home_background",10)
        U.fill(frame,4)
        frame.mouse_filter=Control.MOUSE_FILTER_IGNORE
        frame.clip_contents=true
        if id!="plain":_bg(frame,_art(id,true))
        if selected:
            var spot=U.panel(tile,U.PINE,14)
            U.anchor(spot,Control.PRESET_BOTTOM_RIGHT,Vector2(28,28),Vector2(-4,-4))
            spot.mouse_filter=Control.MOUSE_FILTER_IGNORE
            U.fill(U.glyph(spot,"check",16,U.WHITE),5)
        picks[id]=tile
        U.txt(holder,VIEWS[id],15,U.PINE if selected else U.INK,800,HORIZONTAL_ALIGNMENT_CENTER)
    var own:bool=not VIEWS.has(key)
    user_photo=U.button(box,"Change photo" if own else "Choose island photo",browser.panel.bind("home_photo"),U.MINT if own else U.WHITE,U.PINE,"camera",43,12,14,16)
    var show:bool=options().get("favorites",true)
    favorite_toggle=U.button(box,"Hide favorites" if show else "Show favorites",_toggle_favorites,U.WHITE,U.INK,"eye",43,12,14,16)
    favorite_toggle.tooltip_text="Show up to six shared favorites on this corner’s start page"
    var row=U.row(box,9)
    U.trim(U.txt(row,"Shortcuts",18,U.PINE,860))
    U.round_btn(row,"plus","New shortcut",edit.bind(-1,{}),40,U.MINT)
    var list=links()
    for i in list.size():
        var item:Dictionary=list[i]
        var line=U.row(box,5)
        var btn=U.button(line,item.title,edit.bind(i,item),U.WHITE,U.DARK,item.get("icon","browser"),43,11,13,16)
        btn.clip_text=true
        btn.tooltip_text=item.url
        btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
        U.stretch(btn)
        var up=U.round_btn(line,"up","Move earlier",_move.bind(i,-1),36,U.WHITE)
        var down=U.round_btn(line,"down","Move later",_move.bind(i,1),36,U.WHITE)
        up.disabled=i==0
        down.disabled=i+1==list.size()
        edit_rows.append({"button":btn,"up":up,"down":down})
    reset=U.button(box,"Restore default shortcuts",ask_restore,U.FOG,U.INK,"undo",43,11,14,16)
    reset.disabled=links()==INITIAL
    U.wrap(U.txt(box,"Changes apply to this corner. Your shared favorites stay intact.",16,U.SOFT,710))

 
func ask_restore():
    browser.panel("home_reset")

func restore(box:Control):
    U.wrap(U.txt(box,"Replace this corner’s shortcuts with the five original links? Your favorites and background will stay as they are.",17,U.INK,770))
    U.button(box,"Keep my shortcuts",customize,U.MINT,U.PINE)
    U.button(box,"Restore original links",func():
        if _write("links",INITIAL.duplicate(true)):customize()
    ,U.WHITE,U.INK,"undo")

func pin_page():
    var tab:Dictionary=browser.active_tab()
    if not tab or browser.empty:return
    var items=links()
    for i in items.size():
        if items[i].url==tab.url:
            edit(i,items[i])
            return
    edit(-1,{"title":browser._tab_title(tab),"url":tab.url})

func edit(index:int,item:Dictionary):
    browser.hints.close()
    slot=index
    original=item
    browser.panel("shortcut",true)

func _icons():
    for code in icon_buttons:
        icon_buttons[code].add_theme_stylebox_override("normal",U.plate(U.SUN if code==symbol else U.WHITE,13,6,0))

func _set_icon(code:String):
    symbol=code
    _icons()

func editor(box:Control):
    symbol=original.get("icon","browser")
    U.trim(U.txt(box,db.project().name,19,U.PINE,910))
    U.txt(box,"Shortcut name",17,U.INK,820)
    edit_name=U.input(box,"Use site name",str(original.get("title","")).left(64),46)
    edit_name.max_length=64
    edit_name.text_submitted.connect(func(_s):edit_url.grab_focus())
    U.txt(box,"Web address",17,U.INK,820)
    edit_url=U.input(box,"https://…",original.get("url",""),46)
    edit_url.max_length=32768
    edit_url.text_submitted.connect(func(_s):_save_link())
    U.txt(box,"Icon",17,U.INK,820)
    var grid=U.grid(box,6,7)
    icon_buttons.clear()
    for code in ICONS:
        var button=U.round_btn(grid,code,code.capitalize(),_set_icon.bind(code),43,U.WHITE,U.INK)
        icon_buttons[code]=button
    _icons()
    error=U.wrap(U.txt(box,"",16,&"browser.home_error_text",770))
    error.visible=false
    edit_url.text_changed.connect(func(_text):error.visible=false)
    var row=U.row(box,8)
    U.stretch(U.button(row,"Cancel",customize,U.FOG,U.INK,"",46))
    save=U.button(row,"Save" if slot>=0 else "Add shortcut",_save_link,U.PINE,U.WHITE,"check",46,14,16,17)
    U.stretch(save)
    erase=null
    if slot>=0:erase=U.button(box,"Remove shortcut",_remove,U.WHITE,&"browser.home_remove_text","trash",44,13,15,16)
    edit_name.grab_focus.call_deferred()

func _problem(words:String):
    error.text=words
    error.visible=true
    edit_url.grab_focus()

func _save_link():
    if edit_url.text.length()>4096:
        _problem("Use an address with at most 4,096 characters.")
        return
    var name=edit_name.text.strip_edges()
    var url=edit_url.text.strip_edges()
    if url and not "://" in url:
        var domain=url.get_slice("/",0).get_slice(":",0).to_lower()
        if domain=="localhost" or domain.is_valid_ip_address():
            url="http://"+url
        elif "." in domain:url="https://"+url
    if not Actions.web_address(url):
        _problem("Enter an HTTP or HTTPS address without spaces or login details.")
        return
    if not name:name=Cards.host(url).trim_prefix("www.").left(64)
    var items=links().duplicate(true)
    for i in items.size():
        if i!=slot and items[i].url==url:
            _problem("This address is already on your start page.")
            return
    var updated={"title":name,"url":url,"icon":symbol}
    if slot<0:items.append(updated)
    elif slot<items.size():items[slot]=updated
    else:return
    if _write("links",items):
        if browser.empty:customize()
        else:
            browser.panel("")
            app.toast("Shortcut saved to "+db.project().name,"check")

func _remove():
    var items=links().duplicate(true)
    if slot<0 or slot>=items.size():return
    items.remove_at(slot)
    if _write("links",items):customize()

func photos(box:Control,col:Control):
    U.wrap(U.txt(box,"Choose a photograph you keep on the island. Only this corner shows it.",17,U.INK,740))
    photo_find=U.input(box,"Search photos", "",44)
    photo_find.text_changed.connect(_find_photos)
    photo_list=U.col(box,8)
    U.stretch(photo_list)
    U.button(col,"Back to start page",customize,U.FOG,U.INK,"back")
    _find_photos("")

func _find_photos(words:String):
    photo_page=0
    photo_ids=[]
    var query=words.strip_edges().to_lower()
    for item in db.objects.values():
        if item.kind=="photo" and item.has("asset"):
            if query and not query in (db.title(item.id)+" "+item.get("filename","")).to_lower():continue
            photo_ids.append(item.id)
    _photo_rows()

func _photo_rows():
    U.clear(photo_list)
    photo_controls.clear()
    if not photo_ids:
        U.wrap(U.txt(photo_list,"No matching photos. Bring a photo to the island or take one with C.",16,U.SOFT,740))
    for id in photo_ids.slice(photo_page*12,photo_page*12+12):
        var u=U.button(photo_list,"",_choose.bind(id),U.MINT if view_id==id else U.WHITE,U.INK,"",74,0,15)
        var line=U.row(u,12)
        U.fill(line,9)
        U.texture(line,_art(id,true),83,56)
        var label=U.col(line,0,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(label)
        U.trim(U.txt(label,db.title(id),17,U.INK,850))
        U.trim(U.txt(label,db.location(id),15,U.SOFT,750))
        photo_controls[id]=u
    if photo_ids.size()>12:
        var row=U.row(photo_list,7)
        U.round_btn(row,"back","Previous photos",_turn.bind(-1),42,U.FOG).disabled=photo_page==0
        U.trim(U.txt(row,"Photos    %d / %d"%[photo_page+1,ceili(photo_ids.size()/12.)],16,U.INK,760,HORIZONTAL_ALIGNMENT_CENTER))
        U.round_btn(row,"right","More photos",_turn.bind(1),42,U.FOG).disabled=photo_page*12+12>=photo_ids.size()

func _turn(direction:int):
    photo_page+=direction
    _photo_rows()
    photo_list.get_parent().get_parent().scroll_vertical=0

