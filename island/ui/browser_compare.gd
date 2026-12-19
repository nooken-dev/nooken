extends RefCounted
## Show a second live WebView without cloning or navigating the selected tab.
## The ID remains stable when chips are pinned, moved or closed.
const U=preload("res://ui/paint.gd")
var browser
var target:=-1
var primary:=-1
var last_bounds:=Rect2i()
var top:Panel
var dock:Control
var back:Button
var forward:Button
var reload:Button
var address:LineEdit
var last_slot:=-1

func setup(parent):
    browser=parent

func active()->bool:return target>0

func index(which:int)->int:
    for i in browser.state.tabs.size():
        if int(browser.state.tabs[i].id)==which:return i
    return -1

func compose(pane:Control):
    dock=U.layer(pane)
    dock.offset_top=58.
    top=U.panel(pane,U.MINT,0)
    U.fill(top)
    top.anchor_bottom=0.
    top.offset_bottom=58.
    var bar=U.row(top,U.XS)
    U.fill(bar,U.SM)
    back=U.round_btn(bar,"back","Back on the right",run.bind("back"),U.COMPACT,U.CLEAR)
    forward=U.round_btn(bar,"forward","Forward on the right",run.bind("forward"),U.COMPACT,U.CLEAR)
    reload=U.round_btn(bar,"reload","Reload this page",run.bind("reload"),U.COMPACT,U.CLEAR)
    address=U.input(bar,"Another page","",U.TOOL)
    U.type_size(address, U.SMALL)
    address.select_all_on_focus=true
    address.text_submitted.connect(navigate)
    U.round_btn(bar,"move","Swap pages",swap,U.COMPACT,U.WHITE)
    U.round_btn(bar,"close","Return to one page   Ctrl + Shift + S",stop,U.COMPACT,U.WHITE)
    top.hide()

func start(slot:=-1):
    if not browser.focused:return
    if browser.state.tabs.size()<2:
        browser.app.toast("Open two tabs first. Right-click a tab to compare it.","split")
        return
    var current:=int(browser.state.current)
    if slot<0 or slot>=browser.state.tabs.size() or slot==current:
        slot=current-1 if current>0 else 1
    if browser.side:browser.panel("")
    if browser.browser_full:browser._fullscreen(false,true)
    if browser.empty:browser._tab(current)
    browser.paired=false
    browser.app.modules.editor.leave_split()
    primary=int(browser.active_tab().id)
    target=int(browser.state.tabs[slot].id)
    last_slot=-1
    browser.last_ui=""
    browser._layout()
    browser.sync()
    if active():browser.command("focus")

func toggle():
    if active():stop()
    else:start()

func detach():
    if browser.state.get("reference"):browser.command("reference")
    if is_instance_valid(top):top.hide()
    last_bounds=Rect2i()

func forget():
    detach()
    primary=-1
    target=-1
    last_slot=-1

func stop():
    forget()
    if browser.focused:
        browser.last_ui=""
        browser._layout()
        browser.app.args={"paired":false}
        browser.app.modules.studio.remember("browser",browser.app.args)
        browser.sync()
        if browser.state.visible:browser.command("focus")

func swap():
    var slot=index(target)
    if slot>=0:browser._tab(slot)
    else:stop()

func run(action:String):
    if not active():return
    if action in ["back","forward","reload"] and address.has_focus():
        address.release_focus()
        browser.command("ref_focus")
    if action=="reload" and index(target)>=0 and browser.state.tabs[index(target)].loading:action="stop"
    browser.command("ref_"+action)

func navigate(value:String):
    if not value.strip_edges() or not active():return
    var response:Dictionary=browser.command("ref_go",value)
    if response.has("error"):return
    address.release_focus()
    browser.command("ref_focus")
    sync()

func key(action:String):
    if not active():return
    match action:
        "address":
            run("address")
            address.grab_focus()
            address.select_all()
        "hide","compare":stop()
        "mute":browser.toggle_sound(target)
        "photograph":browser.app.modules.web_photo.take(target)
        "close":browser.close_tab(index(target))
        "larger","smaller","normal","reload","back","forward","print","devtools":run(action)
        "find","find_next","find_prev","theater","pip","pin","save_pdf","copy","external":
            swap()
            browser.perform(action)
        _:browser.perform(action)

func sync():
    if not active() or not browser.focused:return
    var main:=int(browser.active_tab().get("id",-1))
    if target==main:
        target=primary
        browser.last_ui=""
    primary=main
    var slot:=index(target)
    if slot<0 or main<=0 or target==main:
        # stop also refreshes selection and toolbar, but cannot recurse
        # because it clears target before the next sync.
        stop()
        return
    if slot!=last_slot:
        last_slot=slot
        browser.app.args={"paired":false,"reference":slot}
        if browser.app.modules.studio.prompt.desk.active("browser"):browser.app.args.companion=true
        browser.app.modules.studio.remember("browser",browser.app.args)
    if browser.browser_full or browser.side or browser.find_bar.visible or browser.app.modules.studio.prompt.desk.active("browser"):
        detach()
        return
    top.visible=true
    var area:Rect2i=U.pixel_rect(dock)
    if area.size.x<10 or area.size.y<10:return
    if area!=last_bounds or not browser.state.get("reference") or int(browser.state.reference.id)!=target:
        last_bounds=area
        var result:Dictionary=browser.command("reference",str(target),null,area)
        if result.has("error"):
            stop()
            return
    var ref:Dictionary=browser.state.reference
    var tab:Dictionary=browser.state.tabs[slot]
    if ref.full and not browser.browser_full:
        swap()
        return
    back.disabled=not ref.back
    forward.disabled=not ref.forward
    U.glyph_icon(reload,"close" if tab.loading else "reload",U.INK)
    address.tooltip_text=browser._tab_title(tab)+"\n"+tab.url.left(320)
    if not address.has_focus() and address.text!=tab.url:
        address.text=tab.url
        address.caret_column=0

func command(action:String)->Dictionary:
    return browser.command("ref_"+action)
