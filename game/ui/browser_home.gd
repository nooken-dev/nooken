extends RefCounted
## Customization belongs to the project. Images are local textures, never sent
## to a website. Shortcuts resolve only when the player chooses to open one.
const U=preload("res://ui/paint.gd")
const Props=preload("res://world/props.gd")
const Actions=preload("res://features/keypad/actions.gd")
const Cards=preload("res://features/board/cards.gd")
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
            var bytes=FileAccess.get_file_as_bytes("res://assets/art/samples/"+VIEWS[choice]+".bin")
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
    var frame=U.sheet(center,&"browser.home_panel",U.R_FRAME,U.SECTION,U.XXL)
    content=U.col(frame,U.LG)
    var top=U.row(content)
    U.texture(top,app.ui.badge("browser"),U.BADGE)
    title=U.trim(U.txt(top,db.project().name,U.DISPLAY,U.DARK,U.HEAVY))
    title.tooltip_text=db.project().name
    configure=U.button(top,L10n.text("Customize"),customize,U.MINT,U.PINE,"settings",U.TOOL)
    configure.tooltip_text=L10n.text("Background and shortcuts for this work corner")
    var parent=U.sheet(content,U.WHITE,U.R_DIALOG,U.LG,U.SNUG)
    parent.add_theme_stylebox_override("panel",U.plate(U.WHITE,U.R_FRAME,U.LG,U.SNUG,0,&"browser.home_search_border",U.FOCUS))
    var bar=U.row(parent)
    U.glyph(bar,"find",U.ICON,U.PINE)
    var find=U.input(bar,L10n.text("Search the web"),"",U.LARGE)
    browser.search=find
    find.add_theme_stylebox_override("normal",U.plate(U.CLEAR,U.R_CARD,U.SM,0))
    find.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
    U.type_size(find, U.LEAD)
    browser.hints.attach(find)
    find.text_submitted.connect(browser._typed)
    U.round_btn(bar,"right",L10n.text("Go"),_go,U.ACTION,U.PINE,U.WHITE)
    shortcuts=U.grid(content,3)
    var items=links()
    for i in items.size():
        var link:Dictionary=items[i]
        var tile=U.button(shortcuts,link.title,browser.navigate.bind(link.url,false),&"browser.home_shortcut",U.DARK,link.get("icon","browser"),U.HERO,U.LG,U.R_CARD,U.SMALL)
        tile.tooltip_text=link.title+"\n"+link.url+L10n.text("\nRight-click to edit")
        tile.alignment=HORIZONTAL_ALIGNMENT_LEFT
        tile.clip_text=true
        tile.gui_input.connect(_tile_event.bind(i))
        U.stretch(tile)
    add=U.button(shortcuts,L10n.text("Add shortcut"),edit.bind(-1,{}),&"browser.home_add_shortcut",U.INK,"plus",U.HERO,U.LG,U.R_CARD,U.SMALL)
    add.alignment=HORIZONTAL_ALIGNMENT_LEFT
    add.clip_text=true
    U.stretch(add)
    favorites=null
    if browser.data.stars and options().get("favorites",true):
        var row=U.row(content,U.SM)
        U.trim(U.txt(row,L10n.text("Favorites"),U.BODY,U.DARK,U.HEAVY))
        U.button(row,L10n.text("View all"),browser.panel.bind("favorites"),U.CLEAR,U.PINE,"right",U.COMPACT)
        favorites=U.grid(content,3,U.SM)
        for fav in browser.data.stars.slice(0,6):
            var btn=U.button(favorites,fav.title,browser.navigate.bind(fav.url,false),U.WHITE,U.INK,"pin", U.ACTION)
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
    configure.text=L10n.text("Customize") if available>=465. else ""
    configure.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT if configure.text else HORIZONTAL_ALIGNMENT_CENTER
    configure.expand_icon=configure.text.is_empty()
    U.min_width(configure, U.TOOL)
    U.type_size(title, U.DISPLAY if available>=510. else U.HEADING)
    browser.search.placeholder_text=L10n.text("Search with ")+browser.data.provider+L10n.text(" or enter a web address") if available>581. else L10n.text("Search or enter address")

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
        app.toast(L10n.text("Couldn’t save start page changes."),"help")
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
    U.trim(U.txt(box,db.project().name,U.BODY,U.DARK,U.HEAVY)).tooltip_text=db.project().name
    U.txt(box,L10n.text("Background"),U.SMALL,U.PINE)
    var choices=U.row(box,U.SM)
    for id in VIEWS:
        var holder=U.col(choices,U.XS)
        U.stretch(holder)
        var selected=key==id
        var tile=U.button(holder,"",_choose.bind(id),U.MINT,U.PINE,"",U.ROW_SM,0,U.R_CONTROL)
        var frame=U.panel(tile,&"browser.home_background",U.R_CHIP)
        U.fill(frame,U.XS)
        frame.mouse_filter=Control.MOUSE_FILTER_IGNORE
        frame.clip_contents=true
        if id!="plain":_bg(frame,_art(id,true))
        if selected:
            var spot=U.panel(tile,U.PINE,U.R_SMALL)
            U.anchor(spot,Control.PRESET_BOTTOM_RIGHT,Vector2(28,28),Vector2(-4,-4))
            spot.mouse_filter=Control.MOUSE_FILTER_IGNORE
            U.fill(U.glyph(spot,"check",U.ICON_SM,U.WHITE),U.XS)
        picks[id]=tile
        U.txt(holder,VIEWS[id],U.CAPTION,U.PINE if selected else U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
    var own:bool=not VIEWS.has(key)
    user_photo=U.button(box,L10n.text("Change photo") if own else L10n.text("Choose island photo"),browser.panel.bind("home_photo"),U.MINT if own else U.WHITE,U.PINE,"camera", U.TOOL)
    var show:bool=options().get("favorites",true)
    favorite_toggle=U.button(box,L10n.text("Hide favorites") if show else L10n.text("Show favorites"),_toggle_favorites,U.WHITE,U.INK,"eye", U.TOOL)
    favorite_toggle.tooltip_text=L10n.text("Show up to six shared favorites on this corner’s start page")
    var row=U.row(box,U.SM)
    U.trim(U.txt(row,L10n.text("Shortcuts"),U.BODY,U.PINE,U.HEAVY))
    U.round_btn(row,"plus",L10n.text("New shortcut"),edit.bind(-1,{}),U.TOOL,U.MINT)
    var list=links()
    for i in list.size():
        var item:Dictionary=list[i]
        var line=U.row(box,U.XS)
        var btn=U.button(line,item.title,edit.bind(i,item),U.WHITE,U.DARK,item.get("icon","browser"),U.TOOL)
        btn.clip_text=true
        btn.tooltip_text=item.url
        btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
        U.stretch(btn)
        var up=U.round_btn(line,"up",L10n.text("Move earlier"),_move.bind(i,-1),U.COMPACT,U.WHITE)
        var down=U.round_btn(line,"down",L10n.text("Move later"),_move.bind(i,1),U.COMPACT,U.WHITE)
        up.disabled=i==0
        down.disabled=i+1==list.size()
        edit_rows.append({"button":btn,"up":up,"down":down})
    reset=U.button(box,L10n.text("Restore default shortcuts"),ask_restore,U.FOG,U.INK,"undo",U.TOOL)
    reset.disabled=links()==INITIAL
    U.wrap(U.txt(box,L10n.text("Changes apply to this corner. Your shared favorites stay intact."),U.SMALL,U.SOFT,U.REGULAR))

 
func ask_restore():
    browser.panel("home_reset")

func restore(box:Control):
    U.wrap(U.txt(box,L10n.text("Replace this corner’s shortcuts with the five original links? Your favorites and background will stay as they are."),U.SMALL))
    U.button(box,L10n.text("Keep my shortcuts"),customize,U.MINT,U.PINE)
    U.button(box,L10n.text("Restore original links"),func():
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
        icon_buttons[code].add_theme_stylebox_override("normal",U.plate(U.SUN if code==symbol else U.WHITE,U.R_SMALL,U.SNUG,0))

func _set_icon(code:String):
    symbol=code
    _icons()

func editor(box:Control):
    symbol=original.get("icon","browser")
    U.trim(U.txt(box,db.project().name,U.BODY,U.PINE,U.HEAVY))
    U.txt(box,L10n.text("Shortcut name"),U.SMALL)
    edit_name=U.input(box,L10n.text("Use site name"),str(original.get("title","")).left(64),U.ACTION)
    edit_name.max_length=64
    edit_name.text_submitted.connect(func(_s):edit_url.grab_focus())
    U.txt(box,L10n.text("Web address"),U.SMALL)
    edit_url=U.input(box,"https://…",original.get("url",""),U.ACTION)
    edit_url.max_length=32768
    edit_url.text_submitted.connect(func(_s):_save_link())
    U.txt(box,L10n.text("Icon"),U.SMALL)
    var grid=U.grid(box,6,U.SNUG)
    icon_buttons.clear()
    for code in ICONS:
        var button=U.round_btn(grid,code,code.capitalize(),_set_icon.bind(code),U.ACTION,U.WHITE,U.INK)
        icon_buttons[code]=button
    _icons()
    error=U.wrap(U.txt(box,"",U.SMALL,&"browser.home_error_text"))
    error.visible=false
    edit_url.text_changed.connect(func(_text):error.visible=false)
    var row=U.row(box,U.SM)
    U.stretch(U.button(row,L10n.text("Cancel"),customize,U.FOG,U.INK,""))
    save=U.button(row,L10n.text("Save") if slot>=0 else L10n.text("Add shortcut"),_save_link,U.PINE,U.WHITE,"check", U.TOOL)
    U.stretch(save)
    erase=null
    if slot>=0:erase=U.button(box,L10n.text("Remove shortcut"),_remove,U.WHITE,&"browser.home_remove_text","trash", U.TOOL)
    edit_name.grab_focus.call_deferred()

func _problem(words:String):
    error.text=words
    error.visible=true
    edit_url.grab_focus()

func _save_link():
    if edit_url.text.length()>4096:
        _problem(L10n.text("Use an address with at most 4,096 characters."))
        return
    var name=edit_name.text.strip_edges()
    var url=edit_url.text.strip_edges()
    if url and not "://" in url:
        var domain=url.get_slice("/",0).get_slice(":",0).to_lower()
        if domain=="localhost" or domain.is_valid_ip_address():
            url="http://"+url
        elif "." in domain:url="https://"+url
    if not Actions.web_address(url):
        _problem(L10n.text("Enter an HTTP or HTTPS address without spaces or login details."))
        return
    if not name:name=Cards.host(url).trim_prefix("www.").left(64)
    var items=links().duplicate(true)
    for i in items.size():
        if i!=slot and items[i].url==url:
            _problem(L10n.text("This address is already on your start page."))
            return
    var updated={"title":name,"url":url,"icon":symbol}
    if slot<0:items.append(updated)
    elif slot<items.size():items[slot]=updated
    else:return
    if _write("links",items):
        if browser.empty:customize()
        else:
            browser.panel("")
            app.toast(L10n.text("Shortcut saved to ")+db.project().name,"check")

func _remove():
    var items=links().duplicate(true)
    if slot<0 or slot>=items.size():return
    items.remove_at(slot)
    if _write("links",items):customize()

func photos(box:Control,col:Control):
    U.wrap(U.txt(box,L10n.text("Choose a photograph you keep on the island. Only this corner shows it."),U.SMALL,U.INK,U.REGULAR))
    photo_find=U.input(box,L10n.text("Search photos"), "",U.ACTION)
    photo_find.text_changed.connect(_find_photos)
    photo_list=U.col(box,U.SM)
    U.stretch(photo_list)
    U.button(col,L10n.text("Back to start page"),customize,U.FOG,U.INK,"back")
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
        U.wrap(U.txt(photo_list,L10n.text("No matching photos. Bring a photo to the island or take one with C."),U.SMALL,U.SOFT,U.REGULAR))
    for id in photo_ids.slice(photo_page*12,photo_page*12+12):
        var u=U.button(photo_list,"",_choose.bind(id),U.MINT if view_id==id else U.WHITE,U.INK,"",U.ROW_MD,0,U.R_CONTROL)
        var line=U.row(u)
        U.fill(line,U.SM)
        U.texture(line,_art(id,true),83,56)
        var label=U.col(line,0,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(label)
        U.trim(U.txt(label,db.title(id),U.SMALL))
        U.trim(U.txt(label,db.location(id),U.CAPTION,U.SOFT,U.REGULAR))
        photo_controls[id]=u
    if photo_ids.size()>12:
        var row=U.row(photo_list,U.SNUG)
        U.round_btn(row,"back",L10n.text("Previous photos"),_turn.bind(-1),U.TOOL,U.FOG).disabled=photo_page==0
        U.trim(U.txt(row,L10n.text("Photos    %d / %d")%[photo_page+1,ceili(photo_ids.size()/12.)],U.SMALL,U.INK,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
        U.round_btn(row,"right",L10n.text("More photos"),_turn.bind(1),U.TOOL,U.FOG).disabled=photo_page*12+12>=photo_ids.size()

func _turn(direction:int):
    photo_page+=direction
    _photo_rows()
    photo_list.get_parent().get_parent().scroll_vertical=0

