extends Node
## Suggestions are local. No search text leaves the game until navigation.
## This popup is a native, non-activating window so it can overlap a child
## WebView2 without moving the page, stealing the caret or taking keyboard focus.
const U=preload("res://ui/paint.gd")
var browser
var popup:Window
var frame:PanelContainer
var column:VBoxContainer
var results:Array=[]
var buttons:Array=[]
var selected:=-1
var source:LineEdit
var original:=""
var last_frame:=Rect2i()
var closing:=false

func setup(parent):
    browser=parent

func attach(box:LineEdit):
    box.text_changed.connect(_changed.bind(box))
    box.focus_exited.connect(_blur.bind(box))

func _blur(box:LineEdit):
    if source!=box:return
    closing=true
    await get_tree().create_timer(.11).timeout
    if closing and source==box and (not is_instance_valid(box) or not box.has_focus()):close()

func _create():
    popup=Window.new()
    popup.visible=false
    popup.force_native=true
    popup.title=L10n.text("Local suggestions")
    popup.borderless=true
    popup.unfocusable=true
    popup.transient=true
    popup.unresizable=true
    popup.content_scale_mode=Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    popup.content_scale_aspect=Window.CONTENT_SCALE_ASPECT_EXPAND
    popup.close_requested.connect(close)
    add_child(popup)
    frame=U.sheet(popup,U.WHITE,0,U.XS,U.XS)
    frame.theme=U.theme()
    U.fill(frame)
    column=U.col(frame,U.HAIR)

func _changed(text:String,box:LineEdit):
    if not browser.focused or not is_instance_valid(box) or not box.has_focus():return
    var term=text.to_lower().strip_edges()
    if term.is_empty() or not browser.data.get("suggestions",true):
        close()
        return
    closing=false
    original=text
    source=box
    results.clear()
    var seen:={}
    for group in [browser.data.stars,browser.activity.visits]:
        var favorite:bool=is_same(group,browser.data.stars)
        for saved in group:
            var address:String=saved.url
            if seen.has(address):continue
            var host=address.get_slice("/",2).to_lower().trim_prefix("www.")
            var title:String=saved.title
            if term in title.to_lower() or term in address.to_lower():
                var score=5 if host.begins_with(term) else (3 if title.to_lower().begins_with(term) else 1)
                results.append({"title":title,"url":address,"icon":"pin" if favorite else "history","score":score+int(favorite)})
                seen[address]=true
            if results.size()>=25:break
    if not results:
        close()
        return
    results.sort_custom(func(a,b):return a.score>b.score)
    if results.size()>6:results.resize(6)
    if not is_instance_valid(popup):_create()
    U.clear(column)
    buttons.clear()
    selected=-1
    for i:int in results.size():
        var saved:Dictionary=results[i]
        var button=U.button(column,"",_navigate.bind(i),U.CLEAR,U.INK,"",U.LARGE,0)
        button.focus_mode=Control.FOCUS_NONE
        var line=U.row(button,U.GAP)
        U.fill(line,U.SM)
        U.glyph(line,saved.icon,U.ICON_MD,U.PINE)
        var title=U.trim(U.txt(line,saved.title,U.SMALL))
        title.size_flags_stretch_ratio=.84
        U.trim(U.txt(line,saved.url,U.SMALL,U.SOFT,U.REGULAR))
        buttons.append(button)
    _place()
    if not popup.visible:popup.show()

func _place():
    var view=get_window()
    var region=U.pixel_rect(source)
    var scale:float=float(view.size.x)/maxf(1.,browser.sheet.size.x)
    var location=view.position+region.position+Vector2i(0,region.size.y+3)
    var logical:=Vector2i(maxi(366,int(region.size.x/scale)),10+52*results.size())
    popup.content_scale_size=logical
    popup.size=Vector2i((Vector2(logical)*scale).round())
    popup.position=location
    last_frame=Rect2i(view.position,view.size)

func update():
    if not showing():return
    var win=get_window()
    if not is_instance_valid(source) or not source.is_visible_in_tree() or not win.has_focus():
        close()
    elif last_frame!=Rect2i(win.position,win.size):_place()

func _navigate(i:int):
    if i<0 or i>=results.size():return
    var address:String=results[i].url
    close()
    browser.navigate(address)

func showing()->bool:
    return is_instance_valid(popup) and popup.visible

func shortcut(e:InputEventKey)->bool:
    if not showing():return false
    var code=e.keycode
    if e.ctrl_pressed or e.alt_pressed:return false
    if code==KEY_ESCAPE:
        if is_instance_valid(source):source.text=original;source.caret_column=original.length()
        close()
        return true
    if code in [KEY_ENTER,KEY_KP_ENTER] and selected>=0:
        _navigate(selected)
        return true
    if code not in [KEY_UP,KEY_DOWN]:return false
    if not is_instance_valid(source):close();return false
    selected=posmod(selected+1+(-1 if code==KEY_UP else 1),results.size()+1)-1
    for i in buttons.size():buttons[i].add_theme_stylebox_override("normal",U.plate(U.MINT if selected==i else U.CLEAR,U.R_SMALL))
    source.text=original if selected<0 else results[selected].url
    source.caret_column=source.text.length()
    return true

func close():
    if is_instance_valid(popup):popup.hide()
    source=null
    selected=-1
    closing=false

func shutdown():
    close()
    if is_instance_valid(popup):
        popup.queue_free()
        popup=null
