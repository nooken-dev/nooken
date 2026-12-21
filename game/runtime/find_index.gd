extends RefCounted
## Built on demand from names the player can already see in the game.
## Nothing from a folder, tab body or chat transcript is fetched for search.
const Work=preload("res://runtime/work_find.gd")
const Apps=preload("res://desktop/linux_apps.gd")
const Boards=preload("res://features/board/cards.gd")
const Desktop=preload("res://ui/desktop_apps.gd")
const NATIVE_TERMS={
    "t3":"t3code nightly desktop app native window desk",
    "browser":"desktop browser windows native chrome edge internet browser picker",
    "wechat":"weixin 微信 desktop windows messenger messages chat",
}
const TOOLS=[
    ["Browser","browser","browser","internet search web site new tab"],
    ["Codex","agent","codex","Pip assistant chat tasks agent prompt"],
    ["Project files","work","drawer","source import copy drawer export"],
    ["Research board","board","board","notes references pins cards"],
    ["Pockets","bag","bag","inventory held items"],
    ["Builder","build","build","design house construction furniture walls"],
    ["Camera","camera","camera","photo screenshot"],
    ["Photo album","album","album","images gallery photographs"],
    ["Devices","devices","devices","3D printer paired devices"],
    ["Desk keys","keypad","keypad","keyboard shortcuts macros"],
    ["Island archive","cabinet","archive","recover restore files"],
    ["Cove Radio","tuner","tuner","songs music stations mix soundtrack ambient sound stereo"],
    ["Footsteps & desk keys","settings","sound_detail","keyboard typing switches walking footsteps sound"],
    ["Write a note","bag","note","create new text document pocket note compass"],
    ["Map & islands","find","islands","travel visit landscape"],
    ["Guide","puffin","help","controls Skipper help keyboard"],
    ["Settings","settings","settings","appearance controls graphics frame rate resolution display weather lighting volume sound audio plugins connectivity HUD system"],
    ["Outfits","style","style","clothes appearance hair hat"]
]
const FILTERS=["All","Corners","Files","Web","Island","Tools"]
const WORK_FILTERS=["All","Windows","Chats","Corners","Files","Web","Island","Tools"]
const ACTIONS := [
    ["All apps","grid","grid","app library programs installed linux applications"],
    ["Keyboard shortcuts","keys","keyboard","hotkeys bindings guide"],
    ["Focus mode","focus","moon","quiet freeze performance work pause mute"],
    ["Files","files","folder","finder folders file manager explorer documents"],
    ["Dwindle layout","dwindle","dwindle","split tiling"],
    ["Floating layout","floating","floating","float"],
    ["Tiled layout","tiled","tiled","tile"],
    ["Niri layout","niri","niri","scroll scrolling columns tiling"]
]
var rows:Array[Dictionary]=[]
var current:=""

func add(record:Dictionary,terms:String,base:int):
    record.order=rows.size()
    record.rank=base
    record.name_key=record.title.to_lower()
    record.terms=(record.name_key+" "+record.tag+" "+record.detail+" "+terms).to_lower()
    if record.type in ["window","launcher"]:
        record.usage_key = "app:" + record.kind
    elif record.type == "app":
        record.usage_key = "native:" + record.native if record.has("native") else "tool:" + record.page
    rows.append(record)

func rebuild(app):
    rows.clear()
    var db=app.db
    current=db.active
    var linux:bool=app.feeds.nested
    var corners = app.work_corners()
    if linux:
        var launch_owner: String = app.monitors.workspace.launch_owner()
        var windows: Array = app.monitors.workspace.all_windows()
        if corners: corners.workspaces.set_snapshot(windows)
        Work.rebuild(self,app,windows,launch_owner)
        for item in ACTIONS:
            if item[1] == "files" and Apps.available("nautilus"): continue
            add({"type":"command","command":item[1],"tag":"Action","symbol":item[2],"title":item[0],
                "detail":app.monitors.workspace.title(launch_owner),"action":"Open"},item[3],23)
    var browser=app.modules.browser
    var live:Dictionary=browser._other_sessions()
    if browser.current_workspace:live[browser.current_workspace]=browser.state
    var first_desk: Dictionary = corners.search_desks() if corners else {}
    var sequence: Array = corners.order.duplicate() if corners else []
    for key in db.projects:
        if not sequence.has(key):sequence.append(key)
    for key in sequence:
        if not db.projects.has(key):continue
        var project:Dictionary=db.projects[key]
        var name:String=project.name
        var here:bool=key==current
        var offset:int=8 if here else (-7 if corners and corners.corners.away.has(key) else 0)
        if corners: corners.index_corner(self,key,name,first_desk.get(key,""),offset)
        Work.chats(self,app,key,project,offset)
        if linux:
            add({"type":"folder","key":key,"tag":"Project folder","symbol":"folder","title":name,
                "detail":"Project files    ·    "+project.path.get_file(),"action":"Browse files"},"drawer browse folder project files",12+offset)
        for entry in project.get("files",[]):
            # Older saves stored filenames directly, before line/column data.
            var rel:String=entry if entry is String else (entry.get("relative","") if entry is Dictionary else "")
            if not rel:continue
            add({"type":"code","tag":"Project file","key":key,"relative":rel,"symbol":"editor","title":rel.get_file(),
                "detail":name+"    ·    "+rel,"action":"Open file"},"code project editor file",20+offset)
        if project.has("board"):
            for card in Boards.read(db,key).cards:
                var web:bool=linux and card.get("kind","")=="web"
                add({"type":"card","key":key,"tag":"Web link" if web else "Research","title":Boards.title(db,card),
                    "detail":name+"    ·    Research board","card":card.uid,"action":"View card","symbol":"board","web":web},
                    "web links site board reference" if web else "note board reference",12+offset)
        if linux or (not corners and not here):continue
        var workspace: String = key if corners else app.desktop_workspace()
        var tabs:Array=[]
        if live.has(workspace):
            tabs=live[workspace].tabs
        elif not browser.started.get(workspace,false):
            var data:Dictionary=browser.data.sessions.get(workspace,{})
            var urls:Array=data.get("urls",[])
            var titles:Array=data.get("titles",[])
            for n in urls.size():
                if browser._http(urls[n]):
                    tabs.append({"url":urls[n],"title":titles[n] if n<titles.size() else "","pending":true})
        for n in tabs.size():
            var tab:Dictionary=tabs[n]
            if not browser._http(tab.url):continue
            var target={"index":n,"url":tab.url}
            if tab.has("id"):target.id=int(tab.id)
            var title:String=browser._tab_title(tab)
            var origin:String=tab.url.get_slice("/",2)
            add({"type":"tab","key":key,"tag":"Browser tab","title":title,"detail":(name if corners else "Desktop")+"    ·    "+origin,
                "target":target,"symbol":"browser","action":"Go to tab"},tab.url.get_slice("?",0).get_slice("#",0),18+offset)
    for page in browser.data.get("stars",[]):
        if not browser._http(page.get("url","")):continue
        var site:String=page.url.get_slice("/",2)
        var collection:String=page.get("folder","")
        var subtitle=collection+"    ·    "+site if collection else site
        add({"type":"star","tag":"Favorite","title":page.get("title",site) if page.get("title","") else site,
            "detail":subtitle,"url":page.url,"symbol":"link","action":"Open site"},"bookmark "+page.url.get_slice("?",0).get_slice("#",0),10)
    for o in db.objects.values():
        var source:bool=o.kind=="code_pin"
        var file:bool=db.file_or_link(o)
        var title:String=db.title(o.id)
        var tag:String=db.catalog[o.kind].name
        var place:String=db.location(o.id)
        if source:place=db.source_name(o)+"    ·    "+place
        var go:String=o.id if not db.stored(o.id) else ""
        var action:="Open live file" if source else ("Open" if file else "Details")
        var extra:String=o.kind.replace("_"," ")+" "+o.get("filename","")
        if o.kind=="computer":
            extra+=" workstation desk"
            if corners: extra+=" "+db.projects.get(o.get("project",""),{}).get("name","")
        add({"type":"file" if file else "thing","id":o.id,"title":title,"detail":place,
            "tag":tag,"action":action,"visit":go},extra,22 if source else (9 if file else 0))
    for id in db.archive:
        var o:Dictionary=db.archive[id].item
        add({"type":"archive","id":id,"tag":"Archived","symbol":"cabinet","title":db.title(id),
            "detail":db.catalog[o.kind].name+"    ·    "+db.archive[id].place,"action":"Show in archive"},db.source_name(o)+" "+o.get("filename",""),-4)
    for native in ([] if linux else Desktop.APPS.keys()):
        var entry:Dictionary=Desktop.APPS[native]
        add({"type":"app","tag":"Windows","symbol":entry.badge,"title":entry.title,"page":"t3",
            "native":native,"action":"Open","detail":db.project().name if corners else "Desktop"},NATIVE_TERMS[native],24)
    var tools := TOOLS.duplicate()
    for entry in app.plugins.call_hook(&"find_tools"):
        if entry is Array and entry.size() == 4: tools.append(entry)
    for tool in tools:
        if linux and tool[2] in ["browser","codex"]:continue
        add({"type":"app","tag":"Tool","symbol":tool[1],"title":tool[0],"page":tool[2],"action":"Open",
            "detail":db.project().name if tool[2] in ["browser","codex","board","drawer","keypad"] else "Puffin Bay"},tool[3],24)

func _matches_filter(record:Dictionary,filter:String)->bool:
    match filter:
        "Windows":return record.type=="window"
        "Chats":return record.type=="chat" or record.get("kind","") in Apps.AGENTS or record.get("page","") in ["codex","codex_tasks"]
        "Corners":return record.type in ["corner","card"]
        "Files":return record.type in ["file","code","archive","folder"]
        "Web":return record.type in ["tab","star"] or record.get("kind","") in ["firefox","chrome"] or record.get("web",false)
        "Island":return record.type in ["thing","file"]
        "Tools":return record.type in ["app","launcher","personal","command"]
    return true

func find(value:String,filter:String,corner:="",usage:={})->Array:
    var hits:=[]
    var words:=value.strip_edges().to_lower().replace("\\","/").split(" ",false)
    var needle := " ".join(words)
    var suggestions := needle.is_empty() and corner.is_empty() and filter in ["All","Tools"]
    for record in rows:
        if corner and record.get("key","")!=corner:continue
        if filter!="All" and not _matches_filter(record,filter):continue
        if record.type=="window" and not Apps.numbers_match(record,words):continue
        var score:int=record.rank
        var app_name: String = record.get("app_name", "").to_lower()
        var name_key: String = record.name_key
        var fuzzy: bool = record.type in ["window","launcher","app","command"]
        var match_all:=true
        for word in words:
            if not word in record.terms:
                if not fuzzy or word.length() < 2 or not (word.is_subsequence_of(name_key) or word.is_subsequence_of(app_name)):
                    match_all=false
                    break
                score -= 24
            if name_key.begins_with(word):score+=49
            elif word in name_key:score+=25
        if not match_all:continue
        var exact := false
        var weight: float = usage.get(record.get("usage_key",""),0.)
        if needle:
            var app_alias: bool = needle == record.get("kind") or (needle == "finder" and
                (record.get("kind") == "nautilus" or record.get("command") == "files"))
            exact = needle in [name_key, app_name] or app_alias
            if record.type=="window" and record.has("token") and needle in [record.kind,Apps.choice(record.kind)[1].to_lower()]:
                # A named or numbered live app is still a better match than
                # a similarly named launcher, even on another computer.
                score+=181
                if record.get("app_name","").to_lower()==needle:score+=8
            elif exact:score+=150
            elif name_key.begins_with(needle):score+=60
            elif needle in name_key:score+=22
            score += int(minf(36., 12. * log(1. + weight)))
        record.exact = exact
        record.suggestion = weight if suggestions and weight >= .25 and record.type in ["launcher","app"] else 0.
        record.quick_access = suggestions and (record.type in ["launcher","app"] or record.has("token"))
        record.score=score
        hits.append(record)
    hits.sort_custom(_before)
    return hits


func _before(a: Dictionary, b: Dictionary) -> bool:
    if a.suggestion != b.suggestion: return a.suggestion > b.suggestion
    if a.quick_access != b.quick_access: return a.quick_access
    if a.exact != b.exact: return a.exact
    if a.score != b.score: return a.score > b.score
    return a.order < b.order

