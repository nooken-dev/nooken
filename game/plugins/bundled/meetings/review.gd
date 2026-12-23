extends RefCounted
## Player controls. No host file paths or browser credentials are accepted here.
const U := preload("res://ui/paint.gd")
const Banner := preload("res://plugins/bundled/meetings/banner.gd")
const Editor := preload("res://plugins/bundled/meetings/whiteboard.gd")
const Board := preload("res://plugins/bundled/meetings/whiteboard_data.gd")
const TITLES := {"meeting_tv":"Presentation","whiteboard":"Whiteboard","meeting_banner":"Banner","handout":"Handout"}

var app
var db
var room


func setup(controller) -> void:
    room = controller
    app = room.app
    db = room.db


func _title(item: Dictionary) -> String:
    var title: String = item.get("meeting",{}).get("title","")
    return title if title else (item.name if item.name else TITLES[item.kind])


func library(params: Dictionary) -> void:
    room.dismiss()
    var box = app.ui.window("Meetings",720,675,"Present a deck, review a board or visit a room")
    var list := U.col(U.stretch(U.scroll(box),true),U.MD)
    U.stretch(list)
    var groups := {}
    for o: Dictionary in db.objects.values():
        if o.holder or not TITLES.has(o.kind): continue
        var key: String = o.get("meeting_group",o.id)
        if not groups.has(key): groups[key] = []
        if o.kind == "meeting_tv" or o.id == params.get("id"): groups[key].push_front(o)
        else: groups[key].append(o)
    if not groups:
        U.wrap(U.txt(list,L10n.text("No meetings yet. Place a whiteboard or a meeting TV in Build, or ask an agent to prepare the room."),U.LEAD,U.SOFT))
    var pick: Dictionary = db.objects.get(params.get("id",""),{})
    var first: String = pick.get("meeting_group",params.get("id",""))
    var order := groups.keys()
    if first in order:
        order.erase(first)
        order.push_front(first)
    for key in order:
        var group: Array = groups[key]
        var main: Dictionary = group[0]
        var card := U.col(U.sheet(list,U.WHITE,U.R_CARD,U.LG,U.LG),U.MD)
        var header := U.row(card)
        var info := U.col(header,U.XXS)
        U.stretch(info)
        U.trim(U.txt(info,_title(main),U.HEADING))
        var place: String = db.objects.get(main.area,{}).get("name","")
        if not place: place = "Outdoors" if db.outdoors(main.area) else "Studio"
        U.trim(U.txt(info,L10n.text("Here") if db.area == main.area else place,U.SMALL,U.SOFT))
        if db.area != main.area and not db.outdoors(main.area):
            U.button(header,L10n.text("Visit room"),app.enter_room.bind(main.area),U.MINT,U.DARK,"location",U.TOOL).name = "VisitRoom"
        var row := HFlowContainer.new()
        card.add_child(row)
        U.separation(row, U.SM, &"h_separation")
        var counts := {}
        for member: Dictionary in group: counts[member.kind] = counts.get(member.kind,0) + 1
        var indices := {}
        for item: Dictionary in group:
            var active: bool = item.kind == "meeting_tv"
            var jump: Callable = app.open.bind("meeting",{"id":item.id})
            var label: String = TITLES[item.kind]
            if counts[item.kind] > 1:
                indices[item.kind] = indices.get(item.kind,0) + 1
                label += " %d" % indices[item.kind]
                if _title(item) != _title(main): label += " · " + _title(item).left(24)
            U.button(row,label,jump,U.PINE if active else U.FOG,
                U.WHITE if active else U.INK,"", U.TOOL).name = "Open_" + item.kind


func open(params: Dictionary) -> void:
    var item: Dictionary = db.objects.get(params.get("id"),{})
    if not item or item.kind not in TITLES:
        app.back()
        return
    var tv: bool = item.kind == "meeting_tv"
    if tv and params.get("sources",false):
        _sources(item)
        return
    var full: bool = tv and params.get("full",false)
    app.ui.dim(.75)
    var panel := U.sheet(app.ui.overlay, U.DARK if full else U.PAPER, U.R_GROUP, U.LG, U.MD)
    U.fill(panel, U.SNUG if full else U.SECTION)
    var body := U.col(panel)
    var bar := U.row(body,U.GAP)
    if app.trail: U.round_btn(bar,"back",L10n.text("Back"),app.back,U.TOOL)
    U.trim(U.txt(bar,_title(item),U.HEADING,U.WHITE if full else U.INK,U.HEAVY))
    if tv: _tv(item,bar,body,full)
    elif item.kind == "whiteboard": _board(item,bar,body)
    elif item.kind == "meeting_banner":
        var banner := Banner.new()
        banner.name = "BannerPreview"
        body.add_child(banner)
        U.stretch(banner,true)
        banner.setup(room,item,bar,_save)
    else: _handout(item,bar,body)
    U.round_btn(bar,"close",L10n.text("Close    Esc"),app.back,U.TOOL).name = "CloseMeeting"


func _board(item: Dictionary, bar: Control, body: Control) -> void:
    var editor := Editor.new()
    editor.name = "BoardEditor"
    var current := {"item":item}
    var content: Dictionary = item.get("meeting",{})
    editor.setup(content.get("elements",[]),content.get("infinite",false))
    editor.task_changed.connect(_save_task.bind(current))
    body.add_child(editor)
    U.stretch(editor,true)
    var save := func():
        var data: Dictionary = current.item.get("meeting",{}).duplicate(true)
        data.elements = editor.elements()
        data.infinite = editor.infinite
        var problem := Board.validate(data.elements,editor.infinite)
        if problem: app.toast(problem,"help")
        else: _save(current.item,data)
    U.button(bar,L10n.text("Save board"),save,U.PINE,U.WHITE,"check").name = "SaveBoard"


func _save_task(index: int, task: Dictionary, current: Dictionary) -> void:
    # Save progress on existing tasks without committing an unfinished drawing.
    var item: Dictionary = current.item
    if db.objects.get(item.id,{}) != item:
        app.toast(L10n.text("Board changed. Reopen it before ticking a task."),"help")
        return
    var tasks: Array = item.get("meeting",{}).get("elements",[])
    var original := task.merged({"checked":false},true)
    if index >= tasks.size() or tasks[index].merged({"checked":false},true) != original:
        # Moving layers can shift a task without changing it. Never guess
        # between duplicate tasks or persist edits to the rest of the board.
        index = -1
        for i in tasks.size():
            if tasks[i].type != "check" or tasks[i].merged({"checked":false},true) != original: continue
            if index >= 0:
                index = -1
                break
            index = i
    if index < 0:
        app.toast(L10n.text("Save the board to keep this new or edited task."),"check")
        return
    var copy := item.duplicate(true)
    copy.meeting.elements[index].checked = task.get("checked",false)
    var issue: String = db.change({"put":[copy]},true,false,false,{"direct":true})
    if issue: app.toast(issue,"help")
    else: current.item = db.objects[item.id]


func _save(item: Dictionary, content: Dictionary) -> void:
    if db.objects.get(item.id,{}) != item:
        app.toast(L10n.text("This item changed. Reopen it to continue."),"help")
        return
    var copy := item.duplicate(true)
    copy.meeting = content
    if content.get("title",""): copy.name = content.title.left(60)
    var issue: String = db.change({"put":[copy]},true,false,false,{"direct":true}) if copy != item else ""
    if issue:
        app.toast(issue,"help")
        return
    app.back()
    app.toast(L10n.text("Saved to the island"),"check")


func _toggle(key: String) -> void:
    app.args[key] = not app.args.get(key,false)
    app.redraw()


func _tv(item: Dictionary, bar: Control, body: Control, full: bool) -> void:
    var id: String = item.id
    var count: int = room.count(item)
    var page: int = room.index(item)
    var source: String = room.av.source(id)
    var notes: String = item.meeting.slides[page].get("notes","") if count else ""
    if not full:
        if count and not source:
            if notes: U.button(bar,L10n.text("Notes"),_toggle.bind("notes"),U.MINT if app.args.get("notes",false) else U.FOG)
            U.button(bar,L10n.text("Export PPTX"),_export.bind(item)).name = "ExportPPTX"
        if app.stage.nodes.has(id):
            var recording: String = item.get("meeting",{}).get("video","")
            if not source and db.objects.has(recording):
                U.button(bar,L10n.text("Play video"),_share.bind(id,recording,false),U.PINE,U.WHITE).name = "PlayRecording"
            U.button(bar,L10n.text("Share screen"),_toggle.bind("sources"),U.MINT,U.DARK).name = "TVSources"
    U.button(bar,L10n.text("Exit full screen") if full else L10n.text("Full screen"),_toggle.bind("full")).name = "Fullscreen"
    var frame := U.sheet(body,&"meeting.screen_backdrop",U.R_CONTROL,U.SNUG,U.SNUG)
    U.stretch(frame,true)
    if source:
        var feed := TextureRect.new()
        feed.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        feed.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        feed.texture = room.av.texture(id)
        frame.add_child(feed)
    elif count:
        var fit := AspectRatioContainer.new()
        fit.ratio = 16./9.
        frame.add_child(fit)
        fit.add_child(room.artwork(item.kind,item.meeting,page))
    else:
        var msg := "Play the attached recording." if item.get("meeting",{}).has("video") else "Share an open app or video here, or ask your agent to prepare slides."
        if not app.stage.nodes.has(id): msg = "Visit this room to share an open app or video."
        var label := U.txt(frame,msg,U.LEAD,U.WHITE,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
        label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    if notes and not source and not full and app.args.get("notes",false):
        var strip := U.scroll(U.sheet(body,U.WHITE,U.R_CONTROL,U.LG,U.SM),84)
        U.wrap(U.txt(strip,notes,U.BODY,U.INK,U.REGULAR))
    var nav := U.row(body,U.LG,BoxContainer.ALIGNMENT_CENTER)
    if source:
        if source == "video":
            U.button(nav,L10n.text("Play") if room.av.paused(id) else L10n.text("Pause"),room.av.toggle_pause.bind(id),U.MINT)
        U.button(nav,L10n.text("Stop sharing"),room.av.stop.bind(id),U.PINE,U.WHITE)
    elif count:
        var prev := U.button(nav,L10n.text("Previous"),room.go.bind(id,page-1))
        prev.disabled = page == 0
        prev.name = "PreviousSlide"
        U.txt(nav,"%d   /   %d" % [page+1,count],U.BODY,U.WHITE if full else U.INK)
        var next := U.button(nav,L10n.text("Next slide"),room.go.bind(id,page+1),U.PINE,U.WHITE)
        next.disabled = page+1 >= count
        next.name = "NextSlide"


func _sources(item: Dictionary) -> void:
    var body = app.ui.window("Share on the TV",660,650,"This room only  ·  Sharing stops when you leave")
    var list := U.col(U.stretch(U.scroll(body),true),U.SM)
    U.stretch(list)
    U.txt(list,L10n.text("Open apps"),U.LEAD)
    U.wrap(U.txt(list,L10n.text("For a live call, open Meet in your browser and choose that window here. Anyone viewing this TV can see the window."),U.SMALL,U.SOFT))
    var windows: Array = room.av.windows()
    if not windows: U.txt(list,L10n.text("No open app on this desk."),U.SMALL,U.SOFT)
    for row in windows:
        U.button(list,row.name,_share.bind(item.id,row.id,true),U.MINT,U.DARK)
    U.txt(list,L10n.text("Island videos"),U.LEAD)
    var found := false
    for file: Dictionary in db.objects.values():
        if file.kind != "tape": continue
        found = true
        var button := U.button(list,file.name if file.name else L10n.text("Video"),_share.bind(item.id,file.id,false))
        button.clip_text = true
    if not found: U.txt(list,L10n.text("Import a video to play it here."),U.SMALL,U.SOFT)
    U.button(body,L10n.text("Back to presentation"),_toggle.bind("sources"),U.PINE,U.WHITE)


func _share(id: String, source: String, window: bool) -> void:
    app.args.sources = false
    var issue: String = room.av.bind_window(id,source) if window else room.av.play_video(id,db.objects.get(source,{}))
    if issue:
        app.args.sources = true
        app.toast(issue,"help")


func _export(item: Dictionary) -> void:
    var issue: String = room.exporter.start(item)
    if issue: app.toast(issue,"help")
    else: app.toast(L10n.text("Preparing a copy for Pockets…"),"check")


func _handout(item: Dictionary, bar: Control, body: Control) -> void:
    var data: Dictionary = item.get("meeting",{}).duplicate(true)
    var split := U.row(body,U.XXL)
    U.stretch(split,true)
    var preview: Control = room.artwork(item.kind,data,0)
    U.stretch(preview,true)
    split.add_child(preview)
    var fields := U.col(split,U.GAP,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(fields,true)
    for key: String in ["title","subtitle"]:
        U.txt(fields,key.capitalize(),U.SMALL,U.SOFT)
        var edit := U.input(fields,key.capitalize(),data.get(key,""))
        edit.max_length = 140 if key == "title" else 280
        edit.text_changed.connect(func(value):
            data[key] = value
            preview.queue_redraw())
    U.txt(fields,L10n.text("Markdown"),U.SMALL,U.SOFT)
    var copy := U.text_box(fields,L10n.text("Write an agenda, checklist or proposal…"))
    copy.name = "HandoutText"
    copy.text = data.get("markdown","")
    U.stretch(copy,true)
    copy.text_changed.connect(func():
        data.markdown = copy.text
        preview.queue_redraw())
    var export_draft := func():
        if data.get("markdown","").length() > 48000:
            app.toast(L10n.text("Use up to 48,000 characters."),"help")
            return
        _export(item.merged({"meeting":data},true))
    U.button(bar,L10n.text("Export Markdown"),export_draft).name = "ExportMarkdown"
    var save := func():
        if data.get("markdown","").length() > 48000:
            app.toast(L10n.text("Use up to 48,000 characters."),"help")
            return
        _save(item,data)
    U.button(bar,L10n.text("Save"),save,U.PINE,U.WHITE,"check").name = "SavePrint"
