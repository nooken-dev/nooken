extends RefCounted
## Built on demand from names the player can already see in the game.
## Nothing from a folder, tab body or chat transcript is fetched for search.
const Work=preload("res://core/work_find.gd")
const Apps=preload("res://desktop/linux_apps.gd")
const Boards=preload("res://board/cards.gd")
const Desktop=preload("res://ui/desktop_apps.gd")
const NATIVE_TERMS={
    "t3":"t3code nightly desktop app native window desk",
    "browser":"desktop browser windows native chrome edge internet browser picker",
    "wechat":"weixin 微信 desktop windows messenger messages chat",
}
const TOOLS=[
    ["Browser","browser","browser","internet search web site new tab"],
    ["Workbench","editor","editor","code terminal shell editor programming"],
    ["Codex","agent","codex","Pip assistant chat tasks agent prompt"],
    ["Work corners","work","projects","project workspace new folder"],
    ["Project files","work","drawer","source import copy drawer export"],
    ["Research board","board","board","notes references pins cards"],
    ["Pockets","bag","bag","inventory held items"],
    ["Builder","build","build","design house construction furniture walls"],
    ["Camera","camera","camera","photo screenshot"],
    ["Photo album","album","album","images gallery photographs"],
    ["Project postcards","camera","postcards","print work corner photo collection milestones"],
    ["Devices","devices","devices","3D printer home assistant lights fan"],
    ["Desk keys","keypad","keypad","keyboard shortcuts macros"],
    ["Island archive","cabinet","archive","recover restore files"],
    ["Cove Radio","tuner","tuner","songs music stations mix soundtrack ambient sound stereo"],
    ["Steps & keys","settings","sound_detail","keyboard typing switches walking footsteps sound"],
    ["Write a note","bag","note","create new text document pocket note compass"],
    ["Map & islands","find","islands","travel visit landscape"],
    ["Guide","puffin","help","controls Skipper help keyboard"],
    ["Settings","settings","settings","sound brightness weather quality"],
    ["Outfits","style","style","clothes appearance hair hat"]
]
const FILTERS=["All","Corners","Files","Web","Island","Tools"]
const WORK_FILTERS=["All","Windows","Chats","Corners","Files","Web","Island","Tools"]
var rows:Array[Dictionary]=[]
var current:=""

func add(record:Dictionary,terms:String,base:int):
    record.order=rows.size()
    record.rank=base
    record.name_key=record.title.to_lower()
    record.terms=(record.name_key+" "+record.tag+" "+record.detail+" "+terms).to_lower()
    rows.append(record)

func rebuild(app):
    rows.clear()
    var db=app.db
    current=db.active
    var linux:bool=app.feeds.nested
    if linux:Work.rebuild(self,app)
    var browser=app.modules.browser
    var live:Dictionary=browser._other_sessions()
    if browser.current_workspace:live[browser.current_workspace]=browser.state
    var studio=app.modules.studio
    var first_desk:={}
    for o in db.objects.values():
        if o.kind=="computer" and o.has("project") and not db.stored(o.id):
            if not first_desk.has(o.project) or o.area==db.area:first_desk[o.project]=o.id
    var sequence:Array=studio.corners.all.duplicate()
    for key in db.projects:
        if not sequence.has(key):sequence.append(key)
    for key in sequence:
        if not db.projects.has(key):continue
        var project:Dictionary=db.projects[key]
        var name:String=project.name
        var here:bool=key==current
        var offset:int=8 if here else (-7 if studio.corners.away.has(key) else 0)
        var info:Dictionary=studio.last_view(key)
        var label:String=studio.surface_title(info)
        if info.get("paired",false):label="Browser and Workbench"
        if info.get("companion",false):label+=" with Codex"
        var status:="Current corner" if here else ("Put away" if offset<0 else "Work corner")
        var verb:String=info.get("verb","Open" if linux and not info else "Resume")
        if linux and first_desk.has(key):
            var desk_sessions=studio.workspaces.sessions
            var owner:String=desk_sessions.preferred(key)
            if desk_sessions.linked(owner) and not db.stored(desk_sessions.desk_id(owner)):
                first_desk[key]=desk_sessions.desk_id(owner)
        add({"type":"corner","tag":status,"title":name,"detail":verb+" "+label,"key":key,
            "symbol":"desk","visit":first_desk.get(key,""),"action":verb}, "project workspace "+project.path.get_file(),30+offset)
        Work.chats(self,app,key,project,offset)
        if linux:
            add({"type":"folder","key":key,"tag":"Project folder","symbol":"folder","title":name,
                "detail":"Project files    ·    "+project.path.get_file(),"action":"Browse files"},"drawer browse folder project files",12+offset)
        for entry in project.get("files",[]):
            # Older saves stored filenames directly, before line/column data.
            var rel:String=entry if entry is String else (entry.get("relative","") if entry is Dictionary else "")
            if not rel:continue
            add({"type":"code","tag":"Project file" if linux else "Workbench","key":key,"relative":rel,"symbol":"editor","title":rel.get_file(),
                "detail":name+"    ·    "+rel,"action":"Open file"},"code project editor file",20+offset)
        if project.has("board"):
            for card in Boards.read(db,key).cards:
                var web:bool=linux and card.get("kind","")=="web"
                add({"type":"card","key":key,"tag":"Web link" if web else "Research","title":Boards.title(db,card),
                    "detail":name+"    ·    Research board","card":card.uid,"action":"View card","symbol":"board","web":web},
                    "web links site board reference" if web else "note board reference",12+offset)
        if linux:continue
        var tabs:Array=[]
        if live.has(key):
            tabs=live[key].tabs
        elif not browser.started.get(key,false):
            var data:Dictionary=browser.data.sessions.get(key,{})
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
            add({"type":"tab","key":key,"tag":"Browser tab","title":title,"detail":name+"    ·    "+origin,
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
        if o.kind=="computer":extra+=" "+db.projects.get(o.get("project",""),{}).get("name","")+" workstation desk"
        add({"type":"file" if file else "thing","id":o.id,"title":title,"detail":place,
            "tag":tag,"action":action,"visit":go},extra,22 if source else (9 if file else 0))
    for id in db.archive:
        var o:Dictionary=db.archive[id].item
        add({"type":"archive","id":id,"tag":"Archived","symbol":"cabinet","title":db.title(id),
            "detail":db.catalog[o.kind].name+"    ·    "+db.archive[id].place,"action":"Show in archive"},db.source_name(o)+" "+o.get("filename",""),-4)
    for native in ([] if linux else Desktop.APPS.keys()):
        var entry:Dictionary=Desktop.APPS[native]
        add({"type":"app","tag":"Windows","symbol":entry.badge,"title":entry.title,"page":"t3",
            "native":native,"action":"Open","detail":db.project().name},NATIVE_TERMS[native],24)
    var tools := TOOLS.duplicate()
    for entry in app.plugins.call_hook(&"find_tools"):
        if entry is Array and entry.size() == 4: tools.append(entry)
    for tool in tools:
        if linux and tool[2] in ["browser","editor","codex"]:continue
        add({"type":"app","tag":"Tool","symbol":tool[1],"title":tool[0],"page":tool[2],"action":"Open",
            "detail":db.project().name if tool[2] in ["browser","editor","codex","board","drawer","keypad","postcards"] else "Puffin Bay"},tool[3],24)

func _matches_filter(record:Dictionary,filter:String)->bool:
    match filter:
        "Windows":return record.type=="window"
        "Chats":return record.type=="chat" or record.get("kind","") in Apps.AGENTS or record.get("page","") in ["codex","codex_tasks"]
        "Corners":return record.type in ["corner","card"]
        "Files":return record.type in ["file","code","archive","folder"]
        "Web":return record.type in ["tab","star"] or record.get("kind","") in ["firefox","chrome"] or record.get("web",false)
        "Island":return record.type in ["thing","file"]
        "Tools":return record.type in ["app","launcher","personal"]
    return true

func find(value:String,filter:String,corner:="")->Array:
    var hits:=[]
    var needle:=value.strip_edges().to_lower().replace("\\","/")
    var words:=needle.split(" ",false)
    for record in rows:
        if corner and record.get("key","")!=corner:continue
        if filter!="All" and not _matches_filter(record,filter):continue
        if record.type=="window" and not Apps.numbers_match(record,words):continue
        var score:int=record.rank
        var match_all:=true
        for word in words:
            if not word in record.terms:
                match_all=false
                break
            if record.name_key.begins_with(word):score+=49
            elif word in record.name_key:score+=25
        if not match_all:continue
        if needle:
            if record.type=="window" and record.has("token") and needle in [record.kind,Apps.choice(record.kind)[1].to_lower()]:
                # A named or numbered live app is still a better match than
                # a similarly named launcher, even on another computer.
                score+=181
                if record.get("app_name","").to_lower()==needle:score+=8
            elif record.name_key==needle or record.get("app_name","").to_lower()==needle:score+=150
            elif record.name_key.begins_with(needle):score+=60
            elif needle in record.name_key:score+=22
        record.score=score
        hits.append(record)
    hits.sort_custom(func(a,b):return a.score>b.score if a.score!=b.score else a.order<b.order)
    return hits

