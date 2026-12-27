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
const FUZZY_TYPES := ["window","launcher","app","command"]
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
            "page":tool[2],"action":L10n.text("Open"),"detail":db.project().name if tool[2] in ["browser","board","drawer"] else "Nooken"},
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


# add() assigns order as it appends. Keep that order within a score and sort
# only the distinct scores in each group, even for hundreds of identical hits.
static func _ranked(groups: Array, hits := []) -> Array:
    for group: Dictionary in groups:
        var scores := group.keys()
        scores.sort()
        scores.reverse()
        for score: int in scores:
            hits.append_array(group[score])
    return hits


static func _suggestion_before(a: Dictionary, b: Dictionary) -> bool:
    if a.suggestion != b.suggestion: return a.suggestion > b.suggestion
    if a.score != b.score: return a.score > b.score
    return a.order < b.order


func _empty_query(filter: String, usage: Dictionary) -> Array:
    var promote := filter in ["All","Tools"]
    var suggested := []
    var quick := {}
    var other := {}
    for record in rows:
        var type: String = record.type
        if type == "setting" or (filter != "All" and not _matches_filter(record,filter)): continue
        var app := promote and (type == "launcher" or type == "app")
        var weight: float = usage.get(record.get("usage_key",""),0.) if app else 0.
        var suggestion := weight if weight >= .25 else 0.
        var quick_access := app or (promote and record.has("token"))
        var score: int = record.rank
        record.exact = false
        record.suggestion = suggestion
        record.quick_access = quick_access
        record.score = score
        if suggestion:
            suggested.append(record)
        else:
            var group := quick if quick_access else other
            if not group.has(score): group[score] = []
            group[score].append(record)
    # Only these apps need comparisons of full-precision, decayed usage.
    suggested.sort_custom(_suggestion_before)
    return _ranked([quick,other],suggested)


func find(value: String, filter: String, usage := {}) -> Array:
    var words := value.strip_edges().to_lower().replace("\\","/").split(" ",false)
    if words.is_empty(): return _empty_query(filter,usage)
    var needle := " ".join(words)
    var single := words.size() == 1
    var exact_apps := {}
    var exact_matches := {}
    var partial := {}
    for record in rows:
        if filter != "All" and not _matches_filter(record,filter): continue
        var terms: String = record.terms
        var match_all := true
        var score := 0
        for word: String in words:
            if terms.contains(word): continue
            if word.length() >= 2 and record.type in FUZZY_TYPES and (
                    _abbreviation(word,record.name_key) or _abbreviation(word,record.get("app_name","").to_lower())):
                score -= 24
                continue
            match_all = false
            break
        if not match_all: continue
        var type: String = record.type
        if not single and type == "window" and not Apps.numbers_match(record,words): continue

        score += record.rank
        var name_key: String = record.name_key
        var position := name_key.find(needle)
        for word: String in words:
            var at := position if single else name_key.find(word)
            if at == 0: score += 49
            elif at > 0: score += 25
        var app_name: String = record.app_name.to_lower() if record.has("app_name") else ""
        var app_alias: bool = needle == record.get("kind") or (needle == "finder" and
            (record.get("kind") == "nautilus" or record.get("command") == "files"))
        var category_match: bool = type == "setting" and not record.destination and needle == record.category
        var exact := needle == name_key or needle == app_name or app_alias or category_match
        if exact: score += 150
        elif position == 0: score += 60
        elif position > 0: score += 22
        var weight: float = usage.get(record.get("usage_key",""),0.)
        if weight: score += int(minf(36., 12. * log(1. + weight)))

        record.exact = exact
        record.suggestion = 0.
        record.quick_access = false
        record.score = score
        var group := partial
        if exact:
            group = exact_apps if type == "launcher" and record.tag == "App" else exact_matches
        if not group.has(score): group[score] = []
        group[score].append(record)
    return _ranked([exact_apps,exact_matches,partial])

