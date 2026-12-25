extends RefCounted
## Built on demand from names the player can already see in the game.
## Nothing from a folder, tab body or chat transcript is fetched for search.
const Work=preload("res://runtime/work_find.gd")
const Apps=preload("res://desktop/linux_apps.gd")
const Boards=preload("res://features/board/cards.gd")
const Desktop=preload("res://ui/desktop_apps.gd")
const Destinations=preload("res://ui/settings/destinations.gd")
const NATIVE_TERMS={
    "t3":"t3code nightly desktop app native window desk",
    "browser":"desktop browser windows native chrome edge internet browser picker",
    "wechat":"weixin 微信 desktop windows messenger messages chat",
}
const TOOLS=[
    ["Browser","browser","browser","internet search web site new tab"],
    ["Project files","work","drawer","source import copy drawer export"],
    ["Research board","board","board","notes references pins cards"],
    ["Pockets","bag","bag","inventory held items"],
    ["Builder","build","build","design house construction furniture walls"],
    ["Island archive","cabinet","archive","recover restore files"],
    ["Travel","location","islands","map islands office moon visit landscape"],
    ["Guide","puffin","help","controls Skipper help keyboard"],
    ["Settings","settings","settings","preferences options"]
]
const FILTERS=["All","Files","Web","Island","Tools"]
const WORK_FILTERS=["All","Windows","Agents","Files","Web","Island","Tools"]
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
    if linux:
        var launch_owner: String = app.monitors.workspace.launch_owner()
        var windows: Array = app.monitors.workspace.all_windows()
        Work.rebuild(self,app,windows,launch_owner)
        for item in ACTIONS:
            if item[1] == "files" and Apps.available("nautilus"): continue
            add({"type":"command","command":item[1],"tag":"Action","symbol":item[2],"title":L10n.text(item[0]),
                "detail":app.monitors.workspace.title(launch_owner),"action":L10n.text("Open")},item[3]+" "+item[0],23)
    for key in db.projects:
        var project:Dictionary=db.projects[key]
        var name:String=project.name
        var here:bool=key==current
        var offset := 8 if here else 0
        if linux:
            add({"type":"folder","key":key,"tag":"Project folder","symbol":"folder","title":name,
                "detail":"Project files    ·    "+project.path.get_file(),"action":L10n.text("Browse files")},"drawer browse folder project files",12+offset)
        for entry in project.get("files",[]):
            # Older saves stored filenames directly, before line/column data.
            var rel:String=entry if entry is String else (entry.get("relative","") if entry is Dictionary else "")
            if not rel:continue
            add({"type":"code","tag":"Project file","key":key,"relative":rel,"symbol":"editor","title":rel.get_file(),
                "detail":name+"    ·    "+rel,"action":L10n.text("Open file")},"code project editor file",20+offset)
        if project.has("board"):
            for card in Boards.read(db,key).cards:
                var web:bool=card.get("kind","")=="web"
                add({"type":"card","key":key,"tag":"Web link" if web else "Research","title":Boards.title(db,card),
                    "detail":name+"    ·    Research board","card":card.uid,"action":L10n.text("View card"),"symbol":"board","web":web},
                    "web links site board reference" if web else "note board reference",12+offset)
    for o in db.objects.values():
        if not db.item_available(o.id):continue
        var source:bool=o.kind=="code_pin"
        var file:bool=db.file_or_link(o)
        var title:String=db.title(o.id)
        var tag:String=db.catalog[o.kind].name
        var place:String=db.location(o.id)
        if source:place=db.source_name(o)+"    ·    "+place
        var go:String=o.id if not db.stored(o.id) else ""
        var action:=L10n.text("Open live file") if source else (L10n.text("Open") if file else L10n.text("Details"))
        var extra:String=o.kind.replace("_"," ")+" "+o.get("filename","")
        if o.kind=="computer":
            extra+=" workstation desk"
        add({"type":"file" if file else "thing","id":o.id,"title":title,"detail":place,
            "tag":tag,"action":action,"visit":go},extra,22 if source else (9 if file else 0))
    for id in db.archive:
        var o:Dictionary=db.archive[id].item
        add({"type":"archive","id":id,"tag":"Archived","symbol":"cabinet","title":db.title(id),
            "detail":db.catalog[o.kind].name+"    ·    "+db.archive[id].place,"action":L10n.text("Show in archive")},db.source_name(o)+" "+o.get("filename",""),-4)
    for native in ([] if linux else Desktop.APPS.keys()):
        var entry:Dictionary=Desktop.APPS[native]
        add({"type":"app","tag":"Windows","symbol":entry.badge,"title":entry.title,"page":"t3",
            "native":native,"action":L10n.text("Open"),"detail":"Desktop"},NATIVE_TERMS[native],24)
    var tools := TOOLS.duplicate()
    for entry in app.plugins.call_hook(&"find_tools"):
        if entry is Array and entry.size() == 4: tools.append(entry)
    for tool in tools:
        if linux and tool[2]=="browser":continue
        add({"type":"app","tag":"Tool","symbol":tool[1],"title":L10n.text(tool[0]),
            "page":tool[2],"action":L10n.text("Open"),"detail":db.project().name if tool[2] in ["browser","board","drawer"] else "Landside"},
            tool[3]+" "+tool[0],24)
    Destinations.add_to(self,app,true)

func _matches_filter(record:Dictionary,filter:String)->bool:
    match filter:
        "Windows":return record.type=="window"
        "Agents":return record.get("kind","") in Apps.AGENTS
        "Files":return record.type in ["file","code","archive","folder"]
        "Web":return Apps.browser(record.get("kind","")) or record.get("web",false) or record.get("page","")=="browser"
        "Island":return record.type in ["thing","file"]
        "Tools":return record.type in ["app","launcher","personal","command","setting"]
    return true

# Match dropped letters inside one word. For abbreviations spanning words,
# start at each word's first letter, as in "vsc" for Visual Studio Code.
static func _abbreviation(word: String, label: String) -> bool:
    if not word.is_subsequence_of(label): return false
    var offset := 0
    for part in label.replace("-", " ").replace("_", " ").replace("(", " ").split(" ",false):
        if word.is_subsequence_of(part): return true
        if not part.begins_with(word[offset]): continue
        for letter in part:
            if word[offset] == letter:
                offset += 1
                if offset == word.length(): return true
    return false


func find(value:String,filter:String,usage:={})->Array:
    var hits:=[]
    var words:=value.strip_edges().to_lower().replace("\\","/").split(" ",false)
    var needle := " ".join(words)
    var suggestions := needle.is_empty() and filter in ["All","Tools"]
    for record in rows:
        if record.type=="setting" and not needle:continue
        if filter!="All" and not _matches_filter(record,filter):continue
        if record.type=="window" and not Apps.numbers_match(record,words):continue
        var score:int=record.rank
        var app_name: String = record.get("app_name", "").to_lower()
        var name_key: String = record.name_key
        var fuzzy: bool = record.type in ["window","launcher","app","command"]
        var match_all:=true
        for word in words:
            if not word in record.terms:
                if not fuzzy or word.length() < 2 or not (_abbreviation(word,name_key) or _abbreviation(word,app_name)):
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
            var category_match: bool = record.type=="setting" and not record.destination and needle==record.category
            exact = needle in [name_key, app_name] or app_alias or category_match
            if exact:score+=150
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
    if a.exact:
        var a_app: bool = a.type == "launcher" and a.tag == "App"
        var b_app: bool = b.type == "launcher" and b.tag == "App"
        if a_app != b_app: return a_app
    if a.score != b.score: return a.score > b.score
    return a.order < b.order

