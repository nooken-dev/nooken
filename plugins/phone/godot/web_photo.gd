extends Node
## Browser captures, explicitly pasted images and local film stills share
## this in-memory preview. Saving sends only RGB pixels inside the crop
## to the island import worker. No caller has to write a temporary image.
const U=preload("res://ui/paint.gd")
const Crop=preload("res://ui/crop_region.gd")
const RATIOS=[0.,1.,1.5,16./9.]
const LABELS=["Free","Square","3:2","16:9"]
var app
var db
var browser
var sheet:Crop
var filename:LineEdit
var pixels:Label
var zoom:Button
var shapes:Array[Button]=[]
var saving:=false
var source:Image
var title:="Page photo"
var default_name:="Web photo"
var latest:=""
var project:=""
var _acquiring:=false
var _active := true
var _epoch:=0
var _decode:Thread
# Keep the picture here, never in the navigation trail. Only the temporary
# confirmation sheet may obscure a preview without releasing its pixels.
var _hold:Dictionary={}

func setup(controller):
    app=controller
    db=app.db
    app.screen_change.connect(_leave)
    app.get_window().focus_exited.connect(_focus_out)

func _focus_out():
    if is_instance_valid(sheet):sheet.cancel()

func _leave(prev:String,next:String):
    if prev=="browser" and _acquiring:
        _epoch+=1
        db.native.cancel_photo()
    var review:=prev=="web_photo" and next!="web_photo"
    if review and next=="confirm_quit" and source and is_instance_valid(sheet):
        sheet.cancel()
        _hold={"name":filename.text,"ratio":sheet.ratio,"rect":sheet.selected,
            "zoom":sheet.zoom,"pan":sheet.pan}
        sheet=null
        filename=null
        shapes.clear()
        return
    if review or (_hold and next not in ["web_photo","confirm_quit"]):
        _epoch+=1
        source=null
        _hold.clear()
        shapes.clear()
        sheet=null
        filename=null
        if app.trail and app.trail.back()[0]=="web_photo":app.trail.pop_back()

func pending()->bool:
    return source!=null and (app.mode=="web_photo" or not _hold.is_empty())

func _identity(tab:int,page:String)->bool:
    if app.mode!="browser" or not browser.focused or not browser.state.visible or browser.empty:return false
    if project!=db.active or project!=browser.current_workspace:return false
    if int(browser.active_tab().get("id",-1))!=tab and browser.compare.target!=tab:return false
    var index:int=browser.compare.index(tab)
    if index<0:return false
    var record:Dictionary=browser.state.tabs[index]
    return not record.loading and record.url==page

func _fail(epoch:int,reason:String):
    _acquiring=false
    db.native.cancel_photo()
    if epoch==_epoch and app.mode=="browser":app.toast(reason,"help")

func take(id:=-1):
    if _acquiring or saving:
        app.toast(L10n.text("Finishing the previous photo…"),"camera")
        return
    if not _active or app.mode!="browser":return
    browser=app.modules.browser
    if browser.empty:return
    project=db.active
    var tab:int=id if id>=0 else int(browser.active_tab().get("id",-1))
    var index:int=browser.compare.index(tab)
    if index<0:return
    var page:String=browser.state.tabs[index].url
    if not _identity(tab,page):
        app.toast(L10n.text("Let the page finish loading before taking a photo."),"camera")
        return
    _epoch+=1
    var epoch:=_epoch
    _acquiring=true
    # Let the menu close and the live page settle at its full reading width.
    if browser.side:
        browser.panel("")
        await get_tree().create_timer(.19).timeout
    if not _active:return
    if epoch!=_epoch or not _identity(tab,page):
        _fail(epoch,L10n.text("The page changed. Take another photo when you’re ready."))
        return
    var response:Dictionary=JSON.parse_string(db.native.web_photo(project,tab,page))
    if response.has("error"):
        _fail(epoch,response.error)
        return
    var bytes:=PackedByteArray()
    var deadline:=Time.get_ticks_msec()+8000
    while epoch==_epoch and bytes.is_empty() and Time.get_ticks_msec()<deadline:
        await get_tree().process_frame
        if not _active:return
        if epoch!=_epoch or not _identity(tab,page):
            _fail(epoch,L10n.text("The page changed. The photo was discarded."))
            return
        bytes=db.native.read_photo()
    # The runtime generated this PNG. Bound the decoded dimensions as well
    # as the compressed stream to avoid large allocations on very wide screens.
    if bytes.size()<33 or bytes[0]!=137:
        _fail(epoch,L10n.text("This page couldn’t be photographed."))
        return
    var w:=_u32(bytes,16)
    var h:=_u32(bytes,20)
    if w<8 or h<8 or w>10000 or h>5760 or w*h>24000000:
        _fail(epoch,L10n.text("Resize the page before taking a photo."))
        return
    _decode=Thread.new()
    var image:Image
    if _decode.start(_unpack.bind(bytes))==OK:
        while _decode.is_alive():
            await get_tree().process_frame
            if not _active:return
        image=_decode.wait_to_finish()
    else:image=_unpack(bytes)
    _decode=null
    if epoch==_epoch:browser.command("status")
    if not image or epoch!=_epoch or not _identity(tab,page):
        _fail(epoch,L10n.text("Couldn’t keep the photo. Check the tab and try again."))
        return
    _acquiring=false
    var _reference:int=browser.compare.target
    if _reference>=0:app.args.reference=browser.compare.index(_reference)
    _preview(image,L10n.text("Page photo"),"Web photo")

func from_local(image:Image,film:=false)->bool:
    if not _active:return false
    if _acquiring or saving:
        app.toast(L10n.text("Finishing the previous photo…"),"camera")
        return false
    if film:
        if app.mode!="cinema":return false
    elif app.mode not in ["","bag","album"]:return false
    if not image or image.is_empty() or image.is_compressed():
        app.toast(L10n.text("Couldn’t read this image. Try a PNG or JPEG file."),"help")
        return false
    var size:=image.get_size()
    if size.x<8 or size.y<8 or size.x>10000 or size.y>5760 or size.x*size.y>24000000:
        app.toast(L10n.text("Try a smaller picture with at least 8 pixels on each side."),"help")
        return false
    # Read into a fresh image. Composite transparent artwork onto white
    # paper, so neither hidden pixels nor an alpha channel are carried over.
    var rgb:Image
    if not film and image.detect_alpha()!=Image.ALPHA_NONE:
        rgb=Image.create_empty(size.x,size.y,false,image.get_format())
        rgb.fill(Color.WHITE)
        rgb.blend_rect(image,Rect2i(Vector2i.ZERO,size),Vector2i.ZERO)
    else:rgb=image.get_region(Rect2i(Vector2i.ZERO,size))
    rgb.convert(Image.FORMAT_RGB8)
    rgb.generate_mipmaps()
    return _preview(rgb,L10n.text("Film still") if film else L10n.text("Paste photo"),"Still" if film else "Photo")

func _preview(image:Image,heading:String,prefix:String)->bool:
    source=image
    title=heading
    project=db.active
    default_name=prefix
    app.sound.cue("camera")
    app.open("web_photo")
    if app.mode=="web_photo":return true
    source=null
    return false

static func _u32(b:PackedByteArray,at:int)->int:
    return (b[at]<<24)|(b[at+1]<<16)|(b[at+2]<<8)|b[at+3]

static func _unpack(bytes:PackedByteArray)->Image:
    var image:=Image.new()
    if image.load_png_from_buffer(bytes)!=OK:return null
    image.convert(Image.FORMAT_RGB8)
    image.generate_mipmaps()
    return image

func compose(_args:Dictionary):
    if not source or project!=db.active:
        app.back.call_deferred()
        return
    var background=U.panel(app.ui.overlay,&"capture.editor_background",0)
    background.mouse_filter=Control.MOUSE_FILTER_STOP
    U.fill(background)
    var body=U.col(background,0)
    U.fill(body)
    var top=U.row(U.pad(U.sheet(body,U.PAPER,0,0,0),U.XXL,U.MD),U.GAP)
    U.round_btn(top,"back",L10n.text("Cancel and return   Esc"),app.back,U.ACTION,U.FOG,U.PINE)
    U.texture(top,app.ui.badge("camera"),U.ICON_FEATURE)
    U.txt(top,title,U.HEADING,U.INK,U.HEAVY)
    U.gap(top)
    shapes.clear()
    for i in RATIOS.size():
        var shape=U.button(top,LABELS[i],set_ratio.bind(i),U.FOG,U.INK,"",U.TOOL)
        shape.name="Shape"+str(i)
        shapes.append(shape)
    U.button(top,L10n.text("Reset crop"),reset,U.FOG,U.INK,"undo",U.TOOL).tooltip_text=L10n.text("Select all the visible pixels again. Double-click the picture to reset.")
    U.gap(top)
    U.round_btn(top,"minus",L10n.text("Zoom out"),magnify.bind(false),U.TOOL)
    zoom=U.button(top,L10n.text("Fit"),fit,U.FOG,U.PINE,"",U.TOOL)
    zoom.tooltip_text=L10n.text("Fit in view")
    U.min_width(zoom, U.SHORT)
    U.round_btn(top,"plus",L10n.text("Zoom in"),magnify.bind(true),U.TOOL)
    U.gap(top,U.MD)
    pixels=U.txt(top,"",U.SMALL,U.SOFT,U.HEAVY,HORIZONTAL_ALIGNMENT_RIGHT)
    U.min_width(pixels, U.WIDE)
    sheet=Crop.new()
    sheet.name="Crop"
    body.add_child(sheet)
    U.stretch(sheet,true)
    sheet.configure(ImageTexture.create_from_image(source))
    var tips=U.row(U.pad(body,U.SECTION,U.GAP),U.GAP,BoxContainer.ALIGNMENT_CENTER)
    U.txt(tips,L10n.text("Drag to crop   ·   Pull the handles to resize   ·   Arrows to nudge   ·   Scroll to zoom   ·   Middle drag to pan"),U.SMALL,U.WHITE)
    var bottom=U.row(U.pad(U.sheet(body,U.PAPER,0,0,0),U.XXL,U.LG))
    U.txt(bottom,L10n.text("Name"),U.SMALL,U.SOFT,U.HEAVY)
    var stamp=Time.get_time_string_from_system().replace(":",".")
    filename=U.input(bottom,L10n.text("Photo name"),default_name+" "+stamp,U.LARGE)
    filename.max_length=64
    filename.custom_minimum_size.x=294
    filename.select_all_on_focus=true
    filename.text_submitted.connect(func(_title):save(false))
    filename.name="PhotoName"
    var label=U.trim(U.txt(bottom,L10n.text("Only the selected pixels go into the PNG."),U.SMALL,U.SOFT,U.REGULAR))
    U.stretch(label)
    var cancel=U.button(bottom,L10n.text("Cancel"),app.back,U.FOG,U.INK)
    cancel.name="Discard"
    var pin=U.button(bottom,L10n.text("Pin to board"),save.bind(true),U.SUN,U.INK,"pin")
    pin.name="SavePin"
    pin.tooltip_text=L10n.text("Save a picture in Pockets and pin it to ")+db.projects[project].name
    var keep=U.button(bottom,L10n.text("Save to Pockets"),save.bind(false),U.PINE,U.WHITE,"bag")
    keep.name="SavePhoto"
    keep.tooltip_text=L10n.text("Keep the cropped picture as a PNG   Ctrl + S")
    sheet.changed.connect(refresh)
    if _hold:
        filename.text=_hold.name
        sheet.ratio=_hold.ratio
        sheet.selected=_hold.rect
        _restore_view(sheet,_hold.zoom,_hold.pan)
        _hold.clear()
    refresh()

func _restore_view(previous:Crop,scale:float,offset:Vector2):
    # Container layout calls home() on first resize. Restore the viewport
    # after layout without transforming the selection in source pixels.
    await RenderingServer.frame_post_draw
    if not is_instance_valid(previous) or previous!=sheet:return
    sheet.zoom=sheet.clamp_zoom(scale)
    sheet.pan=offset
    sheet._limit_pan()
    sheet._refresh()

func refresh():
    var dim=sheet.area().size
    pixels.text=L10n.text("%d × %d px")%[dim.x,dim.y]
    zoom.text=L10n.text("Fit") if sheet.zoom==1. else "%d%%"%roundi(sheet.zoom*100)
    for i in shapes.size():
        var active:bool=is_equal_approx(sheet.ratio,RATIOS[i])
        var button=shapes[i]
        if button.get_meta("highlight",-1)==int(active):continue
        button.set_meta("highlight",int(active))
        button.add_theme_stylebox_override("normal",U.plate(U.PINE if active else U.FOG,U.R_CONTROL,U.LG,0))
        U.font_color(button,U.WHITE if active else U.INK)
        U.font_color(button,U.WHITE if active else U.INK,&"font_focus_color")

func reset():sheet.aspect(0.,true)
func fit():sheet.home()
func magnify(inward:bool):
    var factor:=Crop.Config.number(Crop.SECTION,"button_zoom_factor",1.33333,1.01,3.)
    sheet.magnify(factor if inward else snappedf(1./factor,.00001))
func set_ratio(index:int):sheet.aspect(RATIOS[index])

func shortcut(e:InputEventKey)->bool:
    if not sheet:return false
    if e.ctrl_pressed and not e.alt_pressed and e.keycode==KEY_S:
        if not e.echo:save(false)
        return true
    if filename.has_focus():return false
    var offsets={KEY_RIGHT:Vector2.RIGHT,KEY_LEFT:Vector2.LEFT,KEY_DOWN:Vector2.DOWN,KEY_UP:Vector2.UP}
    if offsets.has(e.keycode):
        sheet.nudge(offsets[e.keycode]*(10. if e.shift_pressed else 1.),e.ctrl_pressed)
        return true
    if e.keycode==KEY_ESCAPE and sheet.action:
        sheet.cancel()
        return true
    return false

func save(pin:bool):
    if saving or not source or not sheet or sheet.action:return
    var label:=filename.text.strip_edges().trim_suffix(".png").strip_edges()
    if not label.is_valid_filename() or not label or label.to_utf8_buffer().size()>192:
        app.toast(L10n.text("Choose a shorter photo name without file path characters."),"help")
        filename.grab_focus()
        return
    var piece:=source.get_region(sheet.area())
    if piece.has_mipmaps():piece.clear_mipmaps()
    var result:Dictionary=JSON.parse_string(db.native.print_photo(label+".png",piece.get_size(),piece.get_data()))
    if result.has("error"):
        app.toast(result.error,"help")
        return
    saving=true
    app.service.callbacks[int(result.id)]=[_ready_print.bind(app,pin,project,weakref(self)),Callable()]
    app.sound.cue("print")
    app.back()

static func _ready_print(meta: Dictionary, app, pin: bool, key: String, owner: WeakRef) -> void:
    var editor = owner.get_ref()
    if editor: editor.saving = false
    var db = app.db
    if meta.has("error"):
        app.toast(meta.error,"help")
        return
    var object:Dictionary=db.incoming(db.file_item(meta))
    var problem:String=db.change({"put":[object]})
    if problem:
        app.toast(problem,"help")
        return
    if editor: editor.latest = object.id
    app.service.inventory_changed.emit()
    if pin and db.projects.has(key):app.modules.board.pin_item(object.id,key)
    else:app.toast(db.title(object.id)+L10n.text("   ·   Saved to ")+db.title(object.holder),"bag")

func stop() -> void:
    _active = false
    if _acquiring: db.native.cancel_photo()
    app.screen_change.disconnect(_leave)
    app.get_window().focus_exited.disconnect(_focus_out)


func _exit_tree():
    if _decode and _decode.is_started():_decode.wait_to_finish()

