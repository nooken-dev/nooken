extends Node
## Session-only player consent and the settings panels that manage it.
const U := preload("res://ui/paint.gd")
const Sources := preload("res://plugins/bundled/meetings/sources.gd")

var app
var source_container := ""
var source_salt := ""
var source_members := {}
var source_request := ""
var source_thread := Thread.new()


func setup(controller) -> void:
    app = controller
    set_process(false)


func call_tool(tool: String, args: Dictionary) -> Dictionary:
    return Sources.call_tool(app.db, self, tool, args)


func resolve(token: String) -> Dictionary:
    return Sources.resolve(app.db, self, token)


func revoke() -> void:
    source_container = ""
    source_salt = ""
    source_members.clear()
    source_request = ""


func deactivate() -> void:
    revoke()
    if source_thread.is_alive() and not app.busy: set_process(true)
    else: queue_free()


func _process(_delta: float) -> void:
    if not source_thread.is_alive(): queue_free()


func _exit_tree() -> void:
    if source_thread.is_started(): source_thread.wait_to_finish()


func controls(body: Control) -> void:
    U.gap(body,0,U.SNUG)
    var row := U.row(body,U.GAP)
    U.txt(row,L10n.text("Meeting sources"),U.LEAD,U.DARK,U.HEAVY)
    U.badge(row,L10n.text("Shared") if source_container else L10n.text("Off"),U.MINT if source_container else U.FOG,U.PINE,U.SMALL)
    U.gap(row)
    if source_container:
        _private_button(U.button(row,L10n.text("Stop sharing"),_share_sources.bind(""),U.SUN,U.DARK,""),"RevokeMeetingSources")
        U.trim(U.txt(body,app.db.title(source_container)+"   ·   "+app.db.location(source_container),U.BODY,U.PINE,U.HEAVY))
    else:
        _private_button(U.button(row,L10n.text("Choose storage"),app.open.bind("meeting_sources"),U.PINE,U.WHITE,"folder"),"ChooseMeetingSources")
    U.wrap(U.txt(body,L10n.text("Share copies in one labelled container with connected agents. They can read text, view PDFs, photos and video frames, and use them in a meeting. Project folders and Pockets stay private."),U.SMALL,U.INK,U.REGULAR))


func present(params: Dictionary) -> void:
    var review: String = params.get("review", "")
    var root = app.ui.window("Meeting sources",738,604,"Read only   ·   This play session")
    var files := Sources.members(app.db,review) if review else {}
    if files:
        U.trim(U.txt(root,app.db.title(review)+"   ·   "+app.db.location(review),U.LEAD,U.DARK,U.HEAVY))
        U.wrap(U.txt(root,L10n.text("All connected agents can read these files, including later edits. New files stay private until you share again."),U.SMALL,U.INK,U.REGULAR))
        var filenames := U.col(U.scroll(root),U.SNUG)
        U.stretch(filenames)
        for id in files:
            U.wrap(U.txt(filenames,app.db.objects[id].filename,U.SMALL,U.PINE))
        var action := U.row(root)
        U.button(action,L10n.text("Back to storage"),app.open.bind("meeting_sources",{},false),U.FOG,U.PINE,"back")
        U.gap(action)
        var share := L10n.plural("Share %d file", "Share %d files", files.size()) % files.size()
        U.button(action,share,_share_sources.bind(review,files),U.PINE,U.WHITE,"check").name = "ShareMeetingSources"
        return
    U.wrap(U.txt(root,L10n.text("Choose one labelled container to review the files inside. Only copies stored directly in it can be shared."),U.SMALL,U.INK,U.REGULAR))
    var list := U.col(U.scroll(root),U.SM)
    U.stretch(list)
    var options := Sources.options(app.db)
    if not options:
        U.wrap(U.txt(list,L10n.text("Label a storage item and put text, CSV, PDF, photo or video files directly inside it. Place the storage on the island or in a room."),U.BODY,U.SOFT))
    for option: Dictionary in options:
        var row := U.row(U.sheet(list,U.FOG,U.R_CONTROL,U.MD,U.GAP))
        var info := U.col(row,U.HAIR)
        U.stretch(info)
        U.trim(U.txt(info,option.name,U.BODY,U.DARK,U.HEAVY))
        U.trim(U.txt(info,option.location,U.SMALL,U.SOFT))
        var label := L10n.plural("Review %d file", "Review %d files", option.count) % option.count
        var action: Callable = app.open.bind("meeting_sources",{"review":option.id},false)
        U.button(row,label,action,U.PINE,U.WHITE,"").name = "ReviewMeetingSources"
    U.button(root,L10n.text("Cancel"),app.back,U.FOG,U.PINE,"back")

func _share_sources(id: String, listed: Dictionary = {}) -> void:
    var files := Sources.members(app.db,id) if id else {}
    if id and (not files or (listed and listed != files)):
        app.toast(L10n.text("Storage changed. Check the files and try again."),"folder")
        app.redraw()
        return
    source_container = id
    source_members = files
    source_salt = Crypto.new().generate_random_bytes(16).hex_encode() if id else ""
    source_request = ""
    if app.mode == "meeting_sources": app.back()
    else: app.redraw()

func _private_button(button: Button, id: String) -> void:
    button.name = id
    button.set_meta(&"agent_private", true)
