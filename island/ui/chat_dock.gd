extends RefCounted
## A live view into the same conversation shown on the phone. Keep it in
## Godot chrome, outside the child webview's physical bounds and IPC context.
const U=preload("res://ui/paint.gd")
const BAR:=11.
const MIN_SIZE:=444.
const DEFAULT_SIZE:=508.
var owner
var app
var db
var surface:=""
var panel:PanelContainer
var grip:Panel
var quote:Button
var code_quote:Button
var help_text:Label
var expand:Button
var shut:Button
var size:=DEFAULT_SIZE
var resizing:=false

func setup(prompt):
    owner=prompt
    app=owner.app
    db=owner.db

func active(which:="")->bool:
    return not surface.is_empty() and (not which or surface==which)

func toggle():
    if active():close()
    else:open()

func open():
    if active() or app.mode not in ["editor","browser"]:return
    var room=app.modules[app.mode]
    if not is_instance_valid(room.dock):return
    if app.mode=="browser":
        if room.browser_full:room._fullscreen(false,true)
        room.hints.close()
        if room.side:room.panel("")
    elif not room.showing:return
    surface=app.mode
    size=clampf(float(db.project().get("chat_width",DEFAULT_SIZE)),MIN_SIZE,784.)
    var parent=room.dock.get_parent()
    panel=U.sheet(parent,U.PAPER,0,U.LG,U.MD)
    panel.mouse_filter=Control.MOUSE_FILTER_STOP
    U.fill(panel)
    panel.anchor_left=1.
    grip=U.panel(parent,U.DARK,0)
    grip.mouse_filter=Control.MOUSE_FILTER_STOP
    grip.mouse_default_cursor_shape=Control.CURSOR_HSIZE
    grip.gui_input.connect(_resize)
    grip.anchor_bottom=1.
    grip.anchor_left=1.
    grip.anchor_right=1.
    grip.tooltip_text="Drag to resize chat. Double-click to reset."
    var thumb=U.panel(grip,U.MINT,U.R_TRACK)
    U.anchor(thumb,Control.PRESET_CENTER,Vector2(4.,57.))
    _remember(true)
    if surface=="browser":room._layout()
    else:layout()
    if surface=="editor" or not room.empty:room.command("address")
    _mount()

func layout():
    if not active() or not is_instance_valid(panel):return
    var room=app.modules[surface]
    if not is_instance_valid(room.dock):return
    panel.offset_top=room.dock.offset_top
    grip.offset_top=panel.offset_top
    panel.offset_left=-size
    grip.offset_left=-size-BAR
    grip.offset_right=-size
    if surface=="editor":room.dock.offset_right=grip.offset_left
    _adapt_quote()
    app.modules.island_view.layout()
    if (surface=="editor" and room.showing) or (surface=="browser" and room.state.visible):
        room.command("resize")

func _resize(event:InputEvent):
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        if event.pressed and event.double_click:
            resizing=false
            set_size(DEFAULT_SIZE)
        elif event.pressed:resizing=true
        elif resizing:
            resizing=false
            set_size(size)
    if event is InputEventMouseMotion and resizing and event.button_mask&MOUSE_BUTTON_MASK_LEFT:
        set_size(size-event.relative.x,false)

func set_size(value:float,persist:=true):
    if not active():return
    size=roundf(clampf(value,MIN_SIZE,784.))
    if surface=="browser":app.modules.browser._layout()
    else:layout()
    if persist and size!=db.project().get("chat_width",DEFAULT_SIZE):
        db.project().chat_width=size
        db.persist("projects",db.projects)

func _remember(on:bool):
    if on:app.args.companion=true
    else:app.args.erase("companion")
    owner.studio.remember(surface,app.args)

func close():
    if not active():return
    var room=app.modules[surface]
    var browser=surface=="browser"
    _remember(false)
    leave()
    if not is_instance_valid(room.dock):return
    if browser:room._layout()
    else:
        room.dock.offset_right=0.
        app.modules.island_view.layout()
        room.command("resize")
    if not browser or not room.empty:room.command("focus")

func leave():
    if not active():return
    owner.save_draft()
    owner.clear_session()
    code_quote=null
    help_text=null
    surface=""
    resizing=false
    for child in [panel,grip]:
        if is_instance_valid(child):
            child.hide()
            child.queue_free()
    panel=null
    grip=null

func include(params:Dictionary):
    if not active() or owner.key!=db.active:return
    if not params.get("file","") and not params.get("selection",""):
        app.toast("Select code or open a project file first.","agent")
        return
    owner.files.add_editor(owner.key,params)
    owner.files.render(owner.key,owner.attach)
    if params.get("from","")=="editor" and app.modules.editor.showing:app.modules.editor.command("address")
    else:app.modules[surface].command("address")
    owner.field.grab_focus()

func collect():
    if surface=="browser":
        var web=app.modules.browser
        if web.empty:app.toast("Open a page to include its address and selection.","browser")
        else:web.command("clip","dock")
    elif surface=="editor":app.modules.editor.command("select_for_chat")

func collect_code():
    if surface=="browser" and app.modules.editor.paired:
        app.modules.editor.command("select_for_chat")

func _adapt_quote():
    if not is_instance_valid(code_quote):return
    var both:bool=surface=="browser" and app.modules.browser.split_pane.visible
    code_quote.visible=both
    quote.text="Add page" if both else "Include selection"
    if is_instance_valid(help_text):
        if both:help_text.text="Add a passage from the page, code from the editor, or both. Check the attachments before sending."
        else:
            var context="Choose text on the page" if surface=="browser" else "Select a few lines in the editor"
            help_text.text=context+" and choose Include selection. Check your draft before sending."

func remount():
    U.clear(panel)
    help_text=null
    _mount()

func _mount():
    owner.key=db.active
    owner.jobs.chats.ensure(owner.key)
    owner.begin_composer()
    var root=U.col(panel)
    var line=U.row(root,U.SNUG)
    U.texture(line,app.ui.badge("claude" if owner.claude else "agent"),U.ICON_FEATURE)
    var title=U.col(line,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(title)
    U.trim(U.txt(title,"Claude Code" if owner.claude else "Pip chat",U.LEAD,U.DARK,U.HEAVY))
    owner.chat_name=U.trim(U.txt(title,"",U.CAPTION,U.PINE))
    owner.add_switch(line,true)
    owner.chat_button=U.round_btn(line,"history","Conversations",app.open.bind("chats"),U.COMPACT,U.FOG)
    owner.start=U.round_btn(line,"plus","New conversation",owner._new_chat,U.COMPACT,U.FOG)
    expand=U.round_btn(line,"full","Open full conversation",app.open.bind("codex"),U.COMPACT,U.FOG)
    shut=U.round_btn(line,"close","Close chat   Ctrl + Shift + J",close,U.COMPACT,U.FOG)
    var bar=U.row(U.sheet(root,owner.CLAUDE_TINT if owner.claude else U.MINT,U.R_CONTROL,U.GAP,U.SM),U.GAP)
    var identity=U.col(bar,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(identity)
    U.trim(U.txt(identity,db.project().name,U.SMALL,U.DARK,U.HEAVY))
    owner.note=U.trim(U.txt(identity,"",U.CAPTION,U.PINE,U.REGULAR))
    owner.status=U.trim(U.txt(bar,"",U.CAPTION,U.PINE,U.HEAVY,HORIZONTAL_ALIGNMENT_RIGHT),78.)
    owner.status.size_flags_stretch_ratio=.51
    owner.activity.add_button(bar)
    owner.elsewhere=U.button(root,"Other tasks",owner.follow_task,U.SUN,U.INK,"agent",U.TOOL)
    owner.elsewhere.clip_text=true
    owner.scroll=U.scroll(root,160.)
    owner.feed=U.col(owner.scroll,U.SM)
    U.stretch(owner.feed)
    owner.compose=U.col(root,U.SM)
    var line2=U.row(owner.compose,U.SM)
    quote=U.button(line2,"Include selection",collect,U.MINT,U.PINE,"browser" if surface=="browser" else "terminal",U.TOOL,U.SM)
    quote.tooltip_text="Add selected page text, title and URL to your draft" if surface=="browser" else "Add the active file name and selected code to your draft"
    code_quote=U.button(line2,"Add code",collect_code,U.MINT,U.PINE,"terminal",U.TOOL,U.SM)
    code_quote.tooltip_text="Add the active file name and selected code to your draft"
    _adapt_quote()
    owner.add_model_button(line2,true)
    owner.attach=U.sheet(owner.compose,U.SEA,U.R_CONTROL,U.SM,U.XS)
    owner.files.render(owner.key,owner.attach)
    owner.field=U.text_box(owner.compose,"Ask about this project…",U.EDIT_SHORT)
    owner.field.text=owner.jobs.chats.draft(owner.key,db.project().chat)
    owner.field.caret_blink=true
    var controls=U.row(owner.compose,U.SM)
    owner.attach_button=U.round_btn(controls,"plus","Attach an island file",app.open.bind("codex_files"),U.ACTION,U.MINT,U.PINE)
    owner.edit=U.button(controls,"Read only",owner._toggle,U.FOG,U.INK,"lock", U.TOOL)
    var tips=U.trim(U.txt(controls,"",U.CAPTION,U.SOFT))
    tips.name="policy"
    owner.send=owner.submit_button(controls,U.TOOL)
    owner.finish_composer()

func welcome():
    var white=U.sheet(owner.feed,U.WHITE,U.R_CARD,U.XL,U.XL)
    var info=U.col(white,U.SM)
    U.wrap(U.txt(info,"What are we working on?",U.LEAD,U.DARK,U.HEAVY))
    help_text=U.txt(info,"",U.SMALL,U.SOFT,U.REGULAR)
    U.wrap(help_text)
    _adapt_quote()
    U.button(info,"Summarize this project",owner._example.bind("Summarize this project and tell me where to start."),U.FOG,U.INK,"spark", U.TOOL)
    U.button(info,"Review recent changes",owner._example.bind("Review the latest changes and suggest tests."),U.FOG,U.INK,"spark", U.TOOL)

