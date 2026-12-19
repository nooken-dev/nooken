extends RefCounted
## Bookmarks are shared intentionally across corners. Reading them never
## visits a site. Opening only happens from a deliberate user action.
const U=preload("res://ui/paint.gd")
var browser
var app
var data
var busy:=false
var strip:Panel
var links:HBoxContainer
var filter:LineEdit
var edit_collection:LineEdit

func setup(owner):
    browser=owner
    app=owner.app
    data=owner.data

func attach(page:Control):
    strip=U.panel(page,&"bookmarks.strip",0)
    U.fill(strip)
    strip.anchor_bottom=0.
    strip.offset_top=108.
    strip.offset_bottom=149.
    var line=U.row(strip,6)
    U.fill(line,4)
    U.gap(line,6)
    var scroll=U.scroll(line,0,true)
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
    scroll.gui_input.connect(func(e):
        if e is InputEventMouseButton and e.pressed:
            if e.button_index==MOUSE_BUTTON_WHEEL_UP:scroll.scroll_horizontal-=140
            elif e.button_index==MOUSE_BUTTON_WHEEL_DOWN:scroll.scroll_horizontal+=140)
    links=U.row(scroll,6)
    U.round_btn(line,"right","All favorites   Ctrl + Shift + O",browser.panel.bind("favorites"),32,U.CLEAR)
    strip.visible=false
    rebuild()

func rebuild():
    if not browser.focused or not is_instance_valid(links):return
    U.clear(links)
    if not data.get("favorites_bar",false):return
    if not data.stars:
        U.txt(links,"Press Ctrl + D to save a page here.",16,U.SOFT,730)
        U.button(links,"Import favorites",pick.bind(false),U.WHITE,U.INK,"folder",32,9,12,16)
    for i in mini(80,data.stars.size()):
        var item:Dictionary=data.stars[i]
        var title:String=item.title if item.title else item.url.get_slice("/",2)
        var btn=U.button(links,title.left(24)+("…" if title.length()>24 else ""),browser.navigate.bind(item.url),&"bookmarks.button",U.INK,"pin",32,10,12,15)
        btn.tooltip_text=title+"\n"+item.url.left(240)
        btn.gui_input.connect(_alt.bind(i))

func _alt(event:InputEvent,index:int):
    if not event is InputEventMouseButton or not event.pressed:return
    if event.button_index==MOUSE_BUTTON_MIDDLE:browser.navigate(data.stars[index].url,true)
    if event.button_index==MOUSE_BUTTON_RIGHT:browser._rename_favorite(index)

func toggle():
    data.favorites_bar=not data.get("favorites_bar",false)
    browser._needs_save=true
    browser._save()
    rebuild()
    browser._layout()
    if browser.side in ["favorites","prefs"]:browser.panel(browser.side,true)

func toolbar(container:Control):
    var row=U.row(container,6)
    var btn=U.button(row,"Import",pick.bind(false),U.WHITE,U.PINE,"download",42,10,13,16)
    btn.disabled=busy
    U.stretch(btn)
    btn=U.button(row,"Export",pick.bind(true),U.WHITE,U.PINE,"upload",42,10,13,16)
    btn.disabled=busy or not data.stars
    U.stretch(btn)
    var shown:bool=data.get("favorites_bar",false)
    U.round_btn(row,"eye","Hide favorites bar    Ctrl + Shift + B" if shown else "Show favorites bar    Ctrl + Shift + B",toggle,43,U.TEAL if shown else U.WHITE,U.WHITE if shown else U.PINE)
    if busy:U.txt(container,"Moving favorites…",16,U.SOFT,760)
    elif not data.stars:U.wrap(U.txt(container,"Bring a bookmarks HTML file from another browser or press Ctrl + D to save a site.",17,U.SOFT,720))

func collections(box:Control,query:LineEdit):
    filter=query
    var names:={}
    for item:Dictionary in data.stars:
        var label:String=item.get("folder","")
        if label:names[label]=true
        if names.size()>=24:break
    if names.is_empty():return
    var areas=U.scroll(box,42,true)
    areas.size_flags_vertical=Control.SIZE_SHRINK_BEGIN
    var row=U.row(areas,6)
    U.button(row,"All",_select.bind(""),U.WHITE,U.PINE,"",35,10,12,15)
    for key in names:
        var chip=U.button(row,key.split(" / ")[-1].left(26),_select.bind(key),U.MINT,U.PINE,"folder",35,10,12,15)
        chip.tooltip_text=key

func _select(name:String):
    filter.text=name
    filter.text_changed.emit(name)

func pick(exporting:bool):
    var mode=FileDialog.FILE_MODE_SAVE_FILE if exporting else FileDialog.FILE_MODE_OPEN_FILE
    app.file_dialog(mode,"Export favorites" if exporting else "Import a bookmarks file",transfer.bind(exporting),
        "Puffin Bay favorites.html" if exporting else "",PackedStringArray(["*.html,*.htm ; Bookmarks HTML"]))

func transfer(path:String,exporting:bool):
    if busy:return
    var params={"path":path}
    if exporting:params.items=data.stars
    busy=true
    app.service.request("bookmarks",params,_done)
    if browser.focused and browser.side=="favorites":browser.panel("favorites",true)

func _done(result:Dictionary):
    busy=false
    var message:="Favorites exported"
    var icon:="check"
    if result.has("error"):
        message=result.error
        icon="help"
    elif result.has("entries"):
        var seen:={}
        for star in data.stars:seen[star.url]=true
        var count:=0
        var skipped:=int(result.get("skipped",0))
        for entry in result.entries:
            if seen.has(entry.url):skipped+=1;continue
            seen[entry.url]=true
            data.stars.append(entry)
            count+=1
        browser._needs_save=true
        browser._save()
        rebuild()
        message="%d favorites added"%count
        if skipped:message+="   ·   %d skipped"%skipped
    if browser.focused:
        var reopen:bool=browser.side=="favorites"
        if browser.empty:browser.new_home()
        if reopen:browser.panel("favorites",true)
        browser.sync()
    app.toast(message,icon)

