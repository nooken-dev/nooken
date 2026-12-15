extends Node
## One local palette for the whole game. Selecting a search result can open
## a tool. It cannot send a message, export a file or operate an appliance.
const U=preload("res://ui/paint.gd")
const Index=preload("res://core/find_index.gd")
const FROM=["","browser","editor","t3","phone","search","projects","computer","codex","bag","islands","tuner"]
const CHUNK:=18
var app
var ui
var db
var index:=Index.new()
var query:LineEdit
var list:VBoxContainer
var scroll:ScrollContainer
var count:Label
var action:Button
var visit:Button
var chips:={}
var results:=[]
var buttons:Array[Button]=[]
var selected:=0
var filter:="All"

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    app.pages.quick_find=present
    app.screen_change.connect(_changing)

func toggle():
    if app.busy or not app.initialized:return
    if app.mode=="quick_find":
        app.back()
    elif app.mode in FROM:
        app.open("quick_find")

func _changing(before:String,after:String):
    if before=="browser" and after=="quick_find":
        # Distinguish the new tab page from the last live page under it.
        if app.modules.browser.empty and app.trail and app.trail.back()[0]=="browser":
            app.trail.back()[1].start_page=true
    if before=="quick_find":
        index.rows.clear()
        results.clear()
        chips.clear()
        buttons.clear()

func present(params:Dictionary):
    ui.dim(.38)
    var shell:=U.sheet(ui.overlay,U.PAPER,34,24,21,13)
    U.anchor(shell,Control.PRESET_CENTER,Vector2(850,765))
    shell.name="QuickFind"
    var box:=U.col(shell,12)
    var top:=U.row(box,10)
    U.texture(top,ui.badge("find"),54)
    U.txt(top,"Quick find",29,U.INK,960)
    U.key(top,"Ctrl  Alt  K",U.FOG,U.SOFT)
    U.gap(top)
    U.trim(U.txt(top,db.project().name,17,U.PINE,800,HORIZONTAL_ALIGNMENT_RIGHT),94.)
    U.round_btn(top,"close","Go back    Esc",app.back,42,U.FOG)
    query=U.input(box,"Find a corner, tab, file, card, place or tool",params.get("query",""),55)
    query.name="Query"
    query.max_length=200
    query.add_theme_font_size_override("font_size",21)
    var categories:=U.row(box,6)
    chips={}
    for k in Index.FILTERS:
        chips[k]=U.button(categories,k,choose.bind(k),U.FOG,U.PINE,"",37,13,14,16)
    U.gap(categories)
    count=U.txt(categories,"",16,U.SOFT,840)
    var pad:=U.sheet(box,U.WHITE,19,8,8,0)
    U.stretch(pad,true)
    scroll=U.scroll(pad)
    list=U.col(scroll,4)
    U.stretch(list)
    var foot:=U.row(box,8)
    U.key(foot,"↑ ↓",U.FOG,U.INK)
    U.txt(foot,"Move",16,U.SOFT,760)
    U.gap(foot,4)
    U.key(foot,"Tab",U.FOG,U.INK)
    U.txt(foot,"Filter",16,U.SOFT,760)
    U.gap(foot)
    visit=U.button(foot,"Visit",follow.bind(true),U.MINT,U.PINE,"location",48,16,16,17)
    visit.name="GoThere"
    visit.tooltip_text="Walk over to this object    Ctrl + Enter"
    action=U.button(foot,"Open",follow.bind(false),U.PINE,U.WHITE,"right",48,18,16,17)
    action.name="OpenResult"
    action.tooltip_text="Open the highlighted match    Enter"
    index.rebuild(app)
    query.text_changed.connect(_find)
    query.text_submitted.connect(func(_v):follow(false))
    choose(params.get("filter","All"))
    query.grab_focus()
    query.caret_column=query.text.length()
    U.pop(shell,Vector2(0,9),.14)

func choose(target:String):
    filter=target if target in Index.FILTERS else "All"
    for category in chips:
        chips[category].add_theme_stylebox_override("normal",U.plate(U.PINE if category==filter else U.FOG,14,13,0))
        chips[category].add_theme_color_override("font_color",U.WHITE if category==filter else U.PINE)
        chips[category].tooltip_text="Search "+category.to_lower()
    _find(query.text)
    query.grab_focus()

func _find(value:String):
    if app.mode!="quick_find":return
    app.args.query=value
    app.args.filter=filter
    results=index.find(value,filter)
    U.clear(list)
    buttons.clear()
    scroll.scroll_vertical=0
    count.text="%d match%s"%[results.size(),"" if results.size()==1 else "es"]
    selected=-1
    if not results:
        var placeholder:=U.center(list)
        placeholder.custom_minimum_size.y=320.
        var help:=U.col(placeholder,8,BoxContainer.ALIGNMENT_CENTER)
        U.texture(help,U.Art.icon("puffin"),95).size_flags_horizontal=U.MID
        U.txt(help,"Nothing here yet",23,U.INK,920,HORIZONTAL_ALIGNMENT_CENTER)
        U.txt(help,"Try a shorter name or switch to All.",17,U.SOFT,710)
        U.button(help,"Clear search",_clear,U.MINT,U.PINE,"find",41)
        visit.visible=false
        action.disabled=true
        action.text="Open"
        return
    _append()
    _select(0,false)

func _clear():
    query.text=""
    choose("All")

func _symbol(r:Dictionary)->Texture2D:
    if r.type in ["file","thing"]:
        var obj:Dictionary=db.objects.get(r.id,{})
        if obj:return U.Art.item(db,obj)
    var symbol:String=r.get("symbol","find")
    return U.Art.icon(symbol) if symbol in U.Art.IDS else ui.badge(symbol)

func _append(more:Button=null):
    if more and is_instance_valid(more):
        list.remove_child(more)
        more.queue_free()
    var until:=mini(results.size(),buttons.size()+CHUNK)
    for n in range(buttons.size(),until):
        var r:Dictionary=results[n]
        var btn:=U.button(list,"",_open.bind(n),U.WHITE,U.INK,"",70,0,16)
        U.stretch(btn)
        btn.name="Hit"+str(n)
        btn.tooltip_text=r.title+"\n"+r.detail
        var row:=U.row(btn,12)
        U.fill(row,7.)
        U.texture(row,_symbol(r),53)
        var labels:=U.col(row,-1,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(labels)
        U.trim(U.txt(labels,r.title,19,U.INK,910))
        U.trim(U.txt(labels,r.detail,16,U.SOFT,715))
        var badge:Color=U.SEA if r.type in ["tab","star"] else U.FOG
        if r.type=="corner":badge=U.MINT
        if r.type=="file" and db.objects.get(r.id,{}).get("kind")=="code_pin":badge=Color("ffdfad")
        U.badge(row,r.tag.left(25),badge,U.INK,15)
        if r.get("visit",""):
            U.round_btn(row,"location","Visit "+r.title,_go.bind(n),40,U.MINT,U.PINE)
        else:
            var next:=U.glyph(row,"right",23,U.SOFT)
            next.custom_minimum_size.x=40.
        U.gap(row,3)
        buttons.append(btn)
    if until<results.size():
        var next:=U.button(list,"More results",Callable(),U.FOG,U.INK,"down",44,12,15,17)
        next.name="More"
        next.pressed.connect(_append.bind(next))

func _select(n:int,reveal:=true):
    if not results:return
    n=clampi(n,0,results.size()-1)
    while n>=buttons.size():_append(list.get_node_or_null("More"))
    if selected>=0 and selected<buttons.size():buttons[selected].add_theme_stylebox_override("normal",U.plate(U.WHITE,16))
    selected=n
    buttons[n].add_theme_stylebox_override("normal",U.plate(U.MINT,16,0,0,0,U.TEAL,2))
    action.text=results[n].action+"    ↵"
    action.disabled=false
    visit.visible=not results[n].get("visit","").is_empty()
    if reveal:
        query.grab_focus()
        _reveal.call_deferred(n)

func _reveal(n:int):
    if app.mode=="quick_find" and n==selected and n<buttons.size():
        scroll.ensure_control_visible(buttons[n])

func _go(n:int):
    _select(n,false)
    follow(true)

func _open(n:int):
    _select(n,false)
    follow(false)

func shortcut(e:InputEventKey)->bool:
    match e.keycode:
        KEY_UP,KEY_DOWN,KEY_PAGEDOWN,KEY_PAGEUP:
            var step:=6 if e.keycode in [KEY_PAGEDOWN,KEY_PAGEUP] else 1
            _select(selected+(-step if e.keycode in [KEY_UP,KEY_PAGEUP] else step))
        KEY_TAB:
            if not e.echo:choose(Index.FILTERS[posmod(Index.FILTERS.find(filter)+(-1 if e.shift_pressed else 1),Index.FILTERS.size())])
        KEY_ENTER,KEY_KP_ENTER:
            if not e.echo:follow(e.ctrl_pressed)
        KEY_ESCAPE:
            if not e.echo:app.back()
        _:
            return false
    return true


func _no_more():
    index.rebuild(app)
    _find(query.text)
    app.toast("That result changed. Please choose again.","find")

func follow(go:bool):
    if app.mode!="quick_find" or selected<0 or selected>=results.size():return
    var r:Dictionary=results[selected]
    var key:String=r.get("key",db.active)
    if not db.projects.has(key):_no_more();return
    if go:
        var id:String=r.get("visit","")
        if not id:return
        if not db.objects.has(id) or db.outermost(id)=="bag":_no_more();return
        app.modules.pockets.visit(id)
        return
    var studio=app.modules.studio
    match r.type:
        "corner":studio.resume(key)
        "card":
            if not Index.Boards.find(Index.Boards.read(db,key),r.card):_no_more();return
            studio.activate(key,"board",{"card":r.card})
            if app.mode=="board" and app.modules.board.selected!=r.card:
                app.modules.board._reveal(r.card)
        "code":studio.activate(key,"editor",{"relative":r.relative})
        "tab":
            var browser=app.modules.browser
            if r.target.has("id"):
                var active=browser.state if browser.current_workspace==key else browser._other_sessions().get(key,{})
                var found:=false
                for t in active.get("tabs",[]):
                    if int(t.id)==r.target.id:found=true;break
                if not found:_no_more();return
            var last:Dictionary=studio.last_view(key)
            var opts={"find_tab":r.target}
            if last.get("page","")=="browser":
                opts.paired=last.get("paired",false)
                opts.companion=last.get("companion",false)
            studio.activate(key,"browser",opts)
        "star":
            if app.modules.browser.saved_index(r.url)<0:_no_more();return
            studio.activate(key,"browser",{"url":r.url})
        "archive":
            if not db.archive.has(r.id):_no_more();return
            app.open("archive",{"ids":[r.id]},false)
        "thing","file":
            if not db.objects.has(r.id):_no_more();return
            if r.type=="thing":
                app.open("item",{"id":r.id},false)
            else:
                app.close_all()
                app.modules.keypad.actions.run(key,{"action":"item","target":r.id})
        "app":
            var options:={"address":true} if r.page=="browser" else {}
            if r.has("native"):options.native=r.native
            app.open(r.page,options,false)

