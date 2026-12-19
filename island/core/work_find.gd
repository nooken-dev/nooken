extends RefCounted
## A disposable index of window metadata and Puffin's own chat titles.
## The compositor is only consulted when the palette opens or is refreshed.
const Apps = preload("res://desktop/linux_apps.gd")
const Work = preload("res://core/worker_activity.gd")

static func rebuild(index, app) -> void:
    var space = app.monitors.workspace
    var sessions = space.sessions
    var seen := {}
    var all: Array = app.modules.studio.workspaces.refresh()
    for info: Dictionary in all:
        var owner: String = info.computer
        var slot: int = space.slot_for(info.token)
        var status := Apps.status(info,slot != -1)
        var item := _entry(info,space,status)
        item.token = info.token
        item.action = "Reattach" if slot == -1 else ("Restore" if status == "Minimized" else "Focus")
        var rank := 62 if owner == space.computer else 51
        var activity: String = app.modules.crew.reported_activity(info.token)
        var terms := "running window windows "
        if activity:
            item.detail += "   ·   "+status+"   ·   "+Work.label(activity)
            if activity=="question":
                item.tag = "Needs input"
                terms += "waiting question questions answer "
                rank = 99
            elif activity=="done":
                item.tag = "New reply"
                rank = 81
            elif activity not in ["stopping","failed"]:
                item.tag = "Working"
                rank = 86
        index.add(item,terms + Apps.keywords(info) + " " + info.get("exe","") + " " + info.get("title",""),rank)
        seen[[owner,info.kind,int(info.instance)]] = true
    for owner: String in [""] + sessions.records.keys():
        for saved: Dictionary in sessions.recent(owner):
            if sessions.app_owner(saved.kind,owner) != owner: continue
            if not Apps.valid(saved) or seen.has([owner,saved.kind,int(saved.instance)]): continue
            var info := saved.duplicate()
            info.computer = owner
            var item := _entry(info,space,"Recent")
            item.action = "Reopen"
            index.add(item,"closed window windows profile session " + Apps.keywords(info),15 if owner == space.computer else 8)
    # A direct Personal route keeps profiles made before corners accessible
    # even when neither the dock nor any Personal window is open.
    index.add({"type":"personal","tag":"Personal","symbol":"desktop_browser","title":"Personal apps",
        "detail":"Open the personal app picker outside work corners","action":"Choose app"},"personal computer profile browser t3 phone",16)
    index.add({"type":"app","tag":"Tool","symbol":"desktop_browser","title":"All apps","page":"app_library",
        "detail":"Find installed Linux applications on this computer","action":"Browse"},"app library launcher programs installed linux applications",23)
    for item in Apps.entries():
        var owner: String = space.launch_owner()
        index.add({"type":"launcher","tag":"App","symbol":item[2],"title":Apps.display_name(item[0]),"kind":item[0],"owner":owner,
            "detail":space.title(owner)+"   ·   Open or resume","action":"Open"},Apps.keywords({"kind":item[0]})+" linux launch app",25)
    for tool in [["Pip chat","agent","codex","codex assistant chats prompt conversations"],["Pip tasks","work","codex_tasks","codex activity jobs workers running agent tasks"]]:
        index.add({"type":"app","tag":"Tool","symbol":tool[1],"title":tool[0],"page":tool[2],"action":"Open",
            "detail":app.db.project().name if tool[2]=="codex" else "All corners"},tool[3],24)

static func _entry(info: Dictionary, space, status: String) -> Dictionary:
    var owner: String = info.computer
    var key: String = space.sessions.corner(owner)
    var title: String = space.sessions.window_title(info)
    var detail: String = space.title(owner)
    if owner: detail += "   ·   " + space.sessions.description(owner)
    var result := {"type":"window","tag":status,"symbol":Apps.choice(info.kind)[2],"title":title,"detail":detail,
        "owner":owner,"kind":info.kind,"instance":int(info.get("instance",0)),"app_name":Apps.name_of(info)}
    if key: result.key = key
    if space.sessions.linked(owner):
        var id: String = space.sessions.desk_id(owner)
        if not space.desk.app.db.stored(id): result.visit = id
    return result

static func chats(index, app, key: String, project: Dictionary, offset: int) -> void:
    var conversations: Dictionary = project.get("chats",{})
    var active: String = app.service.turns.get(key,{}).get("task",{}).get("chat","")
    var order := conversations.keys()
    order.sort_custom(func(a,b): return conversations[a].get("last",0) > conversations[b].get("last",0))
    for id in order:
        var chat: Dictionary = conversations[id]
        var tag := "Pip chat"
        var rank := 31 + offset
        if id == active:
            var question: bool = app.service.turns[key].has("question")
            tag = "Needs input" if question else "Working"
            rank = 99 if question else 89
        elif app.service.has_update(key,id):
            tag = "New reply"
            rank = 81
        elif app.service.chats.draft(key,id) or app.modules.studio.prompt.files.has_items(key,id): tag = "Draft"
        var title: String = chat.get("name","Conversation")
        var activity := "running" if id == active else ("unread" if tag == "New reply" else "")
        if tag=="Needs input": activity += " waiting question questions answer"
        index.add({"type":"chat","key":key,"chat":id,"title":title,"tag":tag,"action":"View chat",
            "detail":project.name+"   ·   Pip with Codex","symbol":"agent"},"conversation thread prompt chat chats agent agents workers task "+activity,rank)
