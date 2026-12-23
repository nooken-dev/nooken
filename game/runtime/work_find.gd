extends RefCounted
## A disposable index of running and saved desktop windows.
## The compositor is only consulted when the palette opens or is refreshed.
const Apps = preload("res://desktop/linux_apps.gd")
const Work = preload("res://runtime/worker_activity.gd")

static func rebuild(index, app, windows: Array, launch_owner: String) -> void:
    var space = app.monitors.workspace
    var sessions = space.sessions
    var seen := {}
    for info: Dictionary in windows:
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
    for owner: String in sessions.saved_owners():
        for saved: Dictionary in sessions.recent(owner):
            if sessions.app_owner(saved.kind,owner) != owner: continue
            if not Apps.valid(saved) or seen.has([owner,saved.kind,int(saved.instance)]): continue
            var info := saved.duplicate()
            info.computer = owner
            var item := _entry(info,space,"Recent")
            item.action = "Reopen"
            index.add(item,"closed window windows profile session " + Apps.keywords(info),15 if owner == space.computer else 8)
    app.plugins.call_hook(&"desktop_find_entries", [index])
    for item in Apps.entries():
        index.add({"type":"launcher","tag":"App","symbol":item[2],"title":Apps.display_name(item[0]),
            "kind":item[0],"owner":launch_owner,"detail":space.title(launch_owner),"action":"New window"},
            Apps.keywords({"kind":item[0]})+" linux launch app",25)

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
