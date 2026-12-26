extends RefCounted
## Spatial index. A floor location is absolute to an island or room. A supported
## item is relative to the table/wall. A stored item follows its slot's owner.
## Rust validates the whole operation and durably commits before the scene moves.
signal changed(ids: Array, tile_keys: Array)
signal contents_dropped(groups: Dictionary)
signal corner_changed(previous: String, current: String)

const TELEVISIONS=["tv","wall_cinema"]
const PLAYERS=TELEVISIONS+["radio"]
const PHOTO_FRAMES=["frame","wall_frame","wall_cinema"]
# Keep the saved holder key for unnumbered items in existing islands.
const UNNUMBERED_POCKETS := "@locker"
const MAX_POCKETS := 10
const POCKET_FULL := "Numbered pocket slots are full. Free a slot or add one."
# The parcel mesh and native placement use the same physical dimensions in metres.
const ROLE_FIELDS := ["capacity", "accept", "surface", "shelves"]
const PACKED_PROP := {"name":"Packed item","size":[.48,.38,.26],"small":true}
const Config := preload("res://config/game_config.gd")
const StartupChoices := preload("res://plugins/host/startup_choices.gd")
const SharedObjects := preload("res://features/objects/shared_objects.gd")
const PLACE_LOCATIONS := ["island", "office"]
var shared_objects := SharedObjects.new()
var link_icons := preload("res://features/objects/link_icons.gd").new()
var pocket_slots := 6
var auto_graphics_quality := -1

var native
var root: String
var catalog: Dictionary
var active_plugins: Dictionary = {}
# Areas supplied by active first-party locations. The native save retains their
# objects when an extension is unavailable, just like a disabled collection.
var location_areas: Dictionary = {}
var _restricted_items := {}
var _checked_area := ""
var _checked_revision := -1
# Bundled Builder collections can close without invalidating saved catalog IDs.
var build_collections: Dictionary = {}
var objects: Dictionary
var archive: Dictionary = {}
var tiles: Dictionary
## Plugin pieces that work like a base piece: kind → base kind ("computer"…).
var roles: Dictionary = {}
var islands: Dictionary={}
var location_instances: Dictionary = {}
var revision := 0
var info: Dictionary
var settings: Dictionary
var _preference_jobs: Dictionary[String, bool] = {}
var _queued_preferences: Dictionary[String, Dictionary] = {}
var settings_autosaving: bool:
    get: return _preference_jobs.has("settings")
var projects: Dictionary
var devices: Dictionary
var journal: Dictionary
var player := Vector2(0.16, 4.95)
var heading := 0.02
var area := "bay"
var hand := ""
var active := "studio":
    set(key):
        if key==active:return
        var previous:=active
        active=key
        corner_changed.emit(previous,key)
var warning := ""
var debug_console_delivery := ""
var undo_stack: Array = []
var redo_stack: Array = []

func setup(folder: String, practice := false) -> String:
    if preload("res://desktop/platform.gd").hosted():
        native = load("res://desktop/presenter.gd").new()
    elif ClassDB.class_exists("IslandBridge"):
        native = ClassDB.instantiate("IslandBridge")
    else:
        return L10n.text("The Rust extension is missing. Run Setup to build the game.")
    root = folder
    link_icons.directory = root.path_join("Favicons")
    var ready: Dictionary = JSON.parse_string(native.configure(folder))
    if ready.has("error"): return ready.error
    catalog = JSON.parse_string(native.catalog())
    info = _setup_info()
    var load_result: Dictionary = JSON.parse_string(native.load_island())
    if load_result.has("error"): return load_result.error
    objects = load_result.objects
    archive = load_result.get("archive", {})
    tiles = load_result.tiles
    islands = load_result.get("islands",{})
    location_instances = load_result.get("locations", {})
    revision = int(load_result.revision)
    shared_objects.setup(root)
    refresh_shared_objects()
    for item: Dictionary in objects.values():
        if item.has("shared_size") and item.kind.begins_with(SharedObjects.PREFIX) and not catalog.has(item.kind):
            catalog[item.kind] = {"name": item.name if item.name else "Shared object",
                "size": item.shared_size, "section": item.kind.get_slice(".", 0) + "." + item.kind.get_slice(".", 1),
                "shared_missing": true}
    if load_result.recovered: warning = "Recovered the last good save. Check your pockets for recovered files."
    var aside = load_result.get("set_aside")
    if aside is Dictionary and aside: warning = set_aside_notice(aside)
    settings = prefs("settings")
    projects = prefs("projects")
    devices = prefs("devices")
    journal = prefs("journal")
    if not projects.has("studio"):
        projects.studio = project_entry(L10n.text("Seaside Studio"), info.studio)
    if not projects.has("paper"):
        projects.paper = project_entry(L10n.text("Field Notes"), root.path_join("Field Notes"))
        DirAccess.make_dir_recursive_absolute(projects.paper.path)
    active = settings.get("corner","studio")
    if not projects.has(active): active="studio"
    # A local slicer profile is only a suggestion. Keep previously paired devices.
    if not devices.has("printers"): devices.printers = []
    if not devices.has("hubs"): devices.hubs = []
    if revision == 0:
        pocket_slots = Config.integer("game.new_island","pocket_slots",6,4,MAX_POCKETS)
        var recipes := preload("res://runtime/seed.gd")
        var seed: Dictionary = recipes.landing(self) if practice else recipes.make(self)
        seed.pocket_slots = pocket_slots
        var problem: String = change(seed,false)
        if problem: return "Couldn’t place the first furniture. "+problem
        settings.tutorial_step = 0
        settings.debug_console_delivered = true
        persist("settings", settings)
        persist("projects",projects)
        persist("devices",devices)
    elif load_result.has("pocket_slots"):
        pocket_slots = int(load_result.pocket_slots)
    else:
        var problem := _migrate_pockets()
        if problem: return "Couldn’t organize your pockets. "+problem
    var onboarding := StartupChoices.read(folder)
    if onboarding.get("onboarding", false):
        settings.tutorial_step = 7 # Tutorial.Step.DONE
        if onboarding.get("tutorial_agent", ""):
            settings.tutorial_agent = onboarding.tutorial_agent
        if onboarding.get("app_theme") in ["dark", "light", "system"]:
            settings.app_theme = onboarding.app_theme
        if not settings.has(L10n.KEY) and onboarding.get(L10n.KEY) in L10n.MODES:
            settings[L10n.KEY] = onboarding[L10n.KEY]
        if not persist("settings", settings): return L10n.text("Couldn’t save your completed tutorial.")
    _deliver_debug_console()
    var saved: Array = settings.get("where",[])
    # Location plugins register after the stage is ready. Start from a safe
    # island position in case the last destination is no longer installed.
    if saved.size()==4 and not area_available(saved[0]):
        saved=settings.get("location_returns",{}).get("island",[])
    if saved.size()==4 and area_available(saved[0]):
        area = saved[0]
        player = Vector2(saved[1],saved[2])
        heading = saved[3]
    hand = settings.get("hand","")
    if not objects.has(hand) or objects[hand].holder!="bag" or not item_available(hand): hand=""
    return ""

func _deliver_debug_console() -> void:
    if settings.get("debug_console_delivered",false): return
    var problem := replace_debug_console()
    if problem:
        push_warning("Couldn’t deliver the Debug Console. "+problem)
        return
    settings.debug_console_delivered = true
    persist("settings",settings)

func has_debug_console() -> bool:
    return objects.values().any(func(item): return item.kind=="debug_console")

func replace_debug_console() -> String:
    if not has_debug_console():
        var console := incoming(create("debug_console"))
        # A delivery changes stored slots and can succeed even when the old
        # starting point is covered by furniture on a customized island.
        var problem := change({"pocket_slots":pocket_slots,"put":[console]})
        if problem: return problem
        debug_console_delivery = console.holder
    return ""

# WSLg may need mailbox mode, while the Windows development view can
# synchronize directly to its physical output. Remember each independently.
func vsync_enabled() -> bool:
    var hosted := preload("res://desktop/platform.gd").hosted()
    var key := "host_vsync" if hosted else "vsync"
    var mode := Config.text("preferences.display",key,"auto",["auto","on","off"])
    if settings.has(key) and (mode == "auto" or not Config.prefers_file("preferences.display",key)):
        return settings[key]
    if mode != "auto": return mode == "on"
    return hosted or OS.get_environment("NOOKEN_WSLG") != "1" or RenderingServer.get_current_rendering_method() != "gl_compatibility"

func store_vsync(value: bool) -> void:
    settings["host_vsync" if preload("res://desktop/platform.gd").hosted() else "vsync"] = value

func frame_limit() -> int:
    return clampi(int(Config.preferred(settings,"preferences.display","frame_limit",0)),0,240)

func graphics_quality_setting() -> int:
    var selected := int(Config.preferred(settings,"preferences.display","quality",-1))
    return -1 if selected == -1 else clampi(selected,0,3)

func graphics_quality() -> int:
    var selected := graphics_quality_setting()
    if selected != -1: return selected
    if auto_graphics_quality != -1: return auto_graphics_quality
    return 0 if preload("res://world/light.gd").compact_gpu() else 2

func _setup_info() -> Dictionary:
    return JSON.parse_string(native.setup_info())

func project_entry(label_text: String, path: String) -> Dictionary:
    return {"name":label_text,"path":path,"thread":"","files":[],"notes":""}

func project_path_label(folder:String)->String:
    if folder.replace("\\","/").begins_with(root.replace("\\","/")+"/"):
        return "On this island   /   "+folder.get_file()
    return folder

func project() -> Dictionary:
    return projects[active]

## Pieces of the save that could not load were set aside so the rest could.
## Their saved JSON stays in the save folder, named in the notice.
func set_aside_notice(aside: Dictionary) -> String:
    var names: Array = aside.get("objects", []).map(func(o: Dictionary): return o.get("name", "A piece"))
    var tiles := int(aside.get("tiles", 0))
    if tiles: names.append("%d floor tile%s" % [tiles, "" if tiles == 1 else "s"])
    var shown := ", ".join(names.slice(0, 3)) + (" and %d more" % (names.size() - 3) if names.size() > 3 else "")
    return "%s couldn’t load, so %s set aside. Everything else loaded. %s kept in %s in your save folder." % [
        shown, "it was" if names.size() == 1 else "they were", "It is" if names.size() == 1 else "They are", aside.get("file", "quarantine")]

func prefs(group: String) -> Dictionary:
    if _queued_preferences.has(group): persist(group, _queued_preferences[group])
    var result: Dictionary = JSON.parse_string(native.prefs(group,""))
    if result.has("error"):
        warning = "Couldn’t read %s settings. %s"%[group,result.error]
        return {}
    return result

func persist(group: String, data: Dictionary, background := false) -> bool:
    if background and native.has_method("write_preferences"):
        # Keep just the latest pending snapshot while an earlier one is writing.
        if _preference_jobs.has(group):
            _queued_preferences[group] = data
            return true
        var queued: Dictionary = JSON.parse_string(native.write_preferences(group, JSON.stringify(data)))
        if queued.get("ok", false):
            _preference_jobs[group] = true
            return true
    var saved := _saved(group, JSON.parse_string(native.prefs(group, JSON.stringify(data))))
    if saved: _queued_preferences.erase(group)
    return saved

func _saved(group: String, result: Dictionary) -> bool:
    if result.has("error"):
        warning = "Couldn’t save %s. %s"%[group,result.error]
        push_error(warning)
        return false
    return true

func poll_preferences() -> void:
    if _preference_jobs.is_empty(): return
    for group: String in _preference_jobs.keys():
        var result: String = native.poll_preferences(group)
        if result.is_empty(): continue
        _preference_jobs.erase(group)
        _saved(group, JSON.parse_string(result))
        if _queued_preferences.has(group):
            var data: Dictionary = _queued_preferences[group]
            _queued_preferences.erase(group)
            persist(group, data, true)

func remember(background := false) -> bool:
    settings.where=[area,player.x,player.y,heading]
    settings.hand=hand
    settings.corner=active
    return persist("settings", settings, background)

func spec(id: String) -> Dictionary:
    if id=="bag":return {"capacity":pocket_slots}
    if not objects.has(id):return {}
    var item:Dictionary=objects[id]
    return PACKED_PROP if item.get("packed",false) and not item.holder else item_spec(item)

func item_spec(o:Dictionary) -> Dictionary:
    var desc:Dictionary=catalog[o.kind]
    if o.has("shared_size") and o.kind.begins_with(SharedObjects.PREFIX):
        return with_role(desc, o.get("acts_as", "")).merged({"size": o.shared_size}, true)
    if not desc.get("resizable",false):return desc
    return desc.merged({"size":preload("res://features/objects/furniture/kit.gd").item_size(o,desc)},true)

func build_kind_enabled(kind:String,place:="") -> bool:
    var target:=place if place else area
    return (kind_available(kind,place) and catalog[kind].has("section")
        and not catalog[kind].get("shared_missing",false)
        and (outdoors(target) or not catalog[kind].get("yard",false))
        and catalog[kind].get("place",location_of(target))==location_of(target))

## The display name of a plugin place, or "" while it isn't installed.
func place_name(key:String)->String:
    for entry:Dictionary in location_areas.values():
        if entry.get("location")==key:return entry.get("name","")
    return ""

func refresh_shared_objects(force := "") -> Array[String]:
    var kinds := shared_objects.refresh(force)
    apply_shared_objects(kinds)
    return kinds

func apply_shared_objects(kinds: Array[String]) -> void:
    if kinds.is_empty(): return
    for kind: String in kinds:
        if shared_objects.entries.has(kind):
            var entry: Dictionary = shared_objects.entries[kind].spec
            catalog[kind] = with_role(entry, entry.get("acts_as", ""))
        else:
            # Keep saved pieces and undo history usable with a placeholder.
            catalog[kind] = catalog[kind].merged({"shared_missing": true}, true)
    for section: String in build_collections.keys():
        if section.begins_with(SharedObjects.PREFIX): build_collections.erase(section)
    for id: String in shared_objects.collections:
        var collection: Dictionary = shared_objects.collections[id]
        if not collection.kinds: continue
        var place: String = collection.get("place", "")
        var section: String = SharedObjects.PREFIX + (place if place else id)
        if not build_collections.has(section):
            build_collections[section] = {"name": collection.name, "layouts": []}
        if place: build_collections[section].place = place
    var ids := []
    for item: Dictionary in objects.values():
        if item.kind in kinds: ids.append(item.id)
    if ids: changed.emit(ids, [])

## Pieces built before their collection gave them a role take it on. Runs once the
## island is up, so the save's player position is already in place.
func give_roles(kinds: Array = []) -> void:
    var pending := []
    for item: Dictionary in objects.values():
        if kinds and item.kind not in kinds: continue
        if not item.kind.begins_with(SharedObjects.PREFIX) or not catalog.has(item.kind) or catalog[item.kind].get("shared_missing", false): continue
        var base: String = catalog[item.kind].get("acts_as", "")
        if not base or (item.get("acts_as", "") == base and item.get("tabletop") == catalog[item.kind].get("tabletop")): continue
        var patch := item.merged({"acts_as": base}, true)
        if catalog[item.kind].has("tabletop"): patch.tabletop = catalog[item.kind].tabletop
        else: patch.erase("tabletop")
        pending.append(patch)
    if pending.is_empty() or change({"put": pending}).is_empty(): return
    # One piece the save can't take now (its place is off) must not hold back the rest;
    # it gets its role when its place returns.
    var left := 0
    for patch: Dictionary in pending:
        if change({"put": [patch]}): left += 1
    if left: print("Nooken: %d collection pieces get their role when their place is back" % left)

func kind_available(kind:String,place:="") -> bool:
    var spec:Dictionary=catalog.get(kind,{})
    if spec.is_empty() or (spec.has("plugin") and not active_plugins.has(spec.plugin)):return false
    var target := place if place else area
    if not spec.has("locations"):return true
    if spec.get("room",false) and objects.has(target) and location_areas.has(region_of(target)):return false
    return location_accepts(target, spec.locations)

## A buildable plugin place takes island and office pieces alike.
func location_accepts(place:String, locations:Array) -> bool:
    if location_areas.get(region_of(place),{}).get("buildable",false):
        return locations.any(func(where):return where in PLACE_LOCATIONS)
    return catalog_location(place) in locations

func item_available(id:String) -> bool:
    if not objects.has(id):return false
    # Keep occupied slots stable. An incompatible item also reserves its
    # container and any packed group, even if the outer prop is portable.
    if _checked_area!=area or _checked_revision!=revision:
        _checked_area=area
        _checked_revision=revision
        _restricted_items.clear()
        var groups:={}
        for item:Dictionary in objects.values():
            var desc:Dictionary=catalog[item.kind]
            if desc.has("locations") and not location_accepts(area, desc.locations):
                var key:String=item.id
                while objects.has(key) and not _restricted_items.has(key):
                    _restricted_items[key]=true
                    var parent_item:Dictionary=objects[key]
                    if parent_item.group:groups[parent_item.group]=true
                    key=parent_item.holder if parent_item.holder else parent_item.on
        if groups:
            for item:Dictionary in objects.values():
                if groups.has(item.group):_restricted_items[item.id]=true
    var outer:=outermost(id)
    if _restricted_items.has(id) or _restricted_items.has(outer):return false
    return outer in ["bag",UNNUMBERED_POCKETS] or (objects.has(outer) and area_available(objects[outer].area))

func lookup_item(id:String)->Dictionary:
    # A board, device key or download can follow an item into the archive.
    # Only a live item can be held, moved or visited.
    return archive[id].item if archive.has(id) else objects.get(id,{})

func title(id: String) -> String:
    if id in ["bag",UNNUMBERED_POCKETS]:return L10n.text("Pockets")
    if id=="bay":return L10n.text("Island")
    if location_areas.has(id):return L10n.text(location_areas[id].name)
    if islands.has(id):return islands[id].name
    var item:Dictionary=lookup_item(id)
    if not item:return ""
    return item.name if not item.name.is_empty() else catalog_name(item.kind)


func catalog_name(kind: String) -> String:
    var words: String = catalog.get(kind, {}).get("name", "")
    return words if kind.begins_with(SharedObjects.PREFIX) else L10n.text(words)

## A support's tabletop: its width and depth, and the height things stand at.
func tabletop_size(id:String) -> Array:
    var size: Array = spec(id).size.duplicate()
    var ratio: Variant = objects.get(id, {}).get("tabletop")
    if (ratio is float or ratio is int) and ratio > 0. and ratio <= 1.: size[2] = size[2] * ratio
    return size

## What a placed piece (a Dictionary) or a kind (a String) does: a collection piece's `acts_as`
## base, else the role a plugin gave its kind (an office desk works as a "computer"), else the kind.
func role(o: Variant) -> String:
    if not o is Dictionary: return roles.get(str(o), str(o))
    var kind: String = o.get("kind", "")
    var base: String = o.get("acts_as", "")
    if base and kind.begins_with(SharedObjects.PREFIX) and catalog.has(base): return base
    return roles.get(kind, kind)

## A Nooken piece a collection piece may act as: one that holds things or has a tabletop,
## or the research board. The save layer applies the same rule (layout.rs shared_role_base).
func role_base(base:String) -> bool:
    if not base or base.begins_with(SharedObjects.PREFIX) or not catalog.has(base): return false
    var spec:Dictionary = catalog[base]
    if spec.has("plugin") or not spec.get("locations", []).is_empty(): return false
    if ["room","roof","segment","paint","yard"].any(func(flag): return spec.get(flag,false)): return false
    return int(spec.get("capacity",0)) > 0 or spec.get("surface",false) or base == "board"

## A collection piece that acts as a Nooken piece holds things the way that piece does:
## its slots and what they take, its tabletop and its shelves.
func with_role(desc:Dictionary, base:String) -> Dictionary:
    if not role_base(base):
        if not desc.has("acts_as"): return desc
        var plain := desc.duplicate()
        plain.erase("acts_as")
        return plain
    var acting := desc.duplicate()
    for field in ROLE_FIELDS:
        if catalog[base].has(field): acting[field] = catalog[base][field]
    acting.acts_as = base
    return acting

func create(kind: String, id: String="", at:=Vector2.ZERO, yaw:=0.0, style:=0, where:="") -> Dictionary:
    var item := {"id":id if id else native.uid(),"kind":kind,"area":where if where else area,
        "x":at.x,"y":2.64 if catalog[kind].get("roof",false) else 0.,"z":at.y,"yaw":yaw,
        "name":"","on":"","holder":"","group":"","slot":0,"style":style,"open":false}
    if kind.begins_with(SharedObjects.PREFIX):
        item.shared_size = catalog[kind].size.duplicate()
        item.name = catalog[kind].name
        if catalog[kind].get("acts_as", ""): item.acts_as = catalog[kind].acts_as
        if catalog[kind].has("tabletop"): item.tabletop = catalog[kind].tabletop
    return item

func file_item(meta: Dictionary) -> Dictionary:
    var item=create(meta.kind)
    for k in ["name","filename","bytes","asset","text"]:
        if meta.has(k): item[k]=meta[k]
    return item

# A background job has already copied the file into the managed vault.
# Keep that copy accessible if the last pocket filled while it was working.
func incoming(item: Dictionary) -> Dictionary:
    var slot := next_slot("bag")
    return at_slot(item,"bag",slot) if slot<pocket_slots else at_slot(item,UNNUMBERED_POCKETS)

func image_path(o: Dictionary, small:=true) -> String:
    if not o.has("asset"):return ""
    return root.path_join("Objects").path_join(o.asset).path_join("thumb.png" if small else "preview.png")

func inside(holder: String) -> Array:
    var items: Array=[]
    for item: Dictionary in objects.values():
        if item.holder==holder:items.append(item)
    items.sort_custom(func(a,b):return a.slot<b.slot)
    return items

func pocket_items() -> Array:
    return inside("bag")+inside(UNNUMBERED_POCKETS)

func mounted(on: String) -> Array:
    var items: Array=[]
    for item: Dictionary in objects.values():
        if item.on==on:items.append(item)
    return items

func _occupied_slots(holder: String) -> Dictionary:
    var used: Dictionary={}
    for item in inside(holder):used[int(item.slot)]=true
    return used

func next_slot(holder: String) -> int:
    var used:=_occupied_slots(holder)
    var s:=0
    while used.has(s):s+=1
    return s

# The slot stored on an object is also the circle and number key. Empty
# strings are real holes. Never rebuild the bar from a compacted item list.
func pocket_bar() -> Array:
    var bar := []
    bar.resize(pocket_slots)
    bar.fill("")
    for o: Dictionary in objects.values():
        if o.holder=="bag":bar[int(o.slot)]=o.id
    return bar

func _migrate_pockets() -> String:
    # Reproduce the old HUD order exactly once, including the held item.
    var order := []
    for id in settings.get("quick",[]):
        if order.size()>=pocket_slots:break
        if objects.get(id,{}).get("holder")=="bag" and id not in order:order.append(id)
    var carried := inside("bag")
    for o: Dictionary in carried:
        if order.size()>=pocket_slots:break
        if o.id not in order:order.append(o.id)
    var held: String = settings.get("hand","")
    if objects.get(held,{}).get("holder")=="bag" and held not in order:
        if order.size()>=pocket_slots:order.pop_back()
        order.append(held)
    var patch := _resize_plan(pocket_slots,order)
    var problem := change(patch)
    if problem:return problem
    settings.erase("quick")
    if inside(UNNUMBERED_POCKETS) and not warning:warning=L10n.text("Your earlier items are in Pockets.")
    return ""

# Resize and store the excess in the same island revision. A group cannot
# be split between two holders, even if the boundary cuts through it.
func _resize_plan(count: int, order: Array) -> Dictionary:
    var updates := []
    var groups := {}
    var items := inside("bag")
    for o: Dictionary in items:
        if o.group and o.id not in order:groups[o.group]=true
    var n := 0
    for o: Dictionary in inside(UNNUMBERED_POCKETS):n=maxi(n,int(o.slot)+1)
    for o: Dictionary in items:
        var index := order.find(o.id)
        if index<0 or groups.has(o.group):
            var stored := o.duplicate(true)
            stored.holder=UNNUMBERED_POCKETS
            stored.slot=n
            updates.append(stored)
            n+=1
        elif int(o.slot)!=index:
            var moved := o.duplicate(true)
            moved.slot=index
            updates.append(moved)
    return {"pocket_slots":count,"put":updates}

func pocket_resize(count: int) -> Dictionary:
    return _resize_plan(count,pocket_bar().slice(0,count))

func pocket_move(id: String, slot: int) -> Dictionary:
    if slot<0 or slot>=pocket_slots or not objects.has(id):return {"error":L10n.text("Choose a pocket slot.")}
    var item: Dictionary=objects[id]
    var other: String=pocket_bar()[slot]
    if other==id:return {"error":L10n.text("Already in this slot")}
    if other and item.holder!="bag":return {"error":L10n.text("Choose an empty pocket slot.")}
    if item.group and item.holder!="bag":return {"error":L10n.text("Move the group together in Build.")}
    # Reordering does not separate grouped pieces or change their metadata.
    var moved := item.duplicate(true) if item.holder=="bag" else at_slot(item,"bag",slot)
    moved.slot=slot
    var updates := [moved]
    if other:
        var swapped:Dictionary=objects[other].duplicate(true)
        swapped.slot=item.slot
        updates.append(swapped)
    return {"put":updates}

func move_stored_group(id:String,holder:String)->String:
    var source:=parent(id)
    if source not in ["bag",UNNUMBERED_POCKETS] or holder not in ["bag",UNNUMBERED_POCKETS] or source==holder or not objects[id].group:
        return L10n.text("That group has moved.")
    var used:={}
    for o in inside(holder):used[int(o.slot)]=true
    var slot:=0
    var updates:=[]
    for o in inside(source):
        if o.group!=objects[id].group:continue
        while used.has(slot):slot+=1
        if holder=="bag" and slot>=pocket_slots:return POCKET_FULL
        var moved:Dictionary=o.duplicate(true)
        moved.holder=holder
        moved.slot=slot
        updates.append(moved)
        slot+=1
    return change({"put":updates})

func accepts(holder: String, item: Dictionary) -> bool:
    if holder in ["bag",UNNUMBERED_POCKETS]:return true
    if not objects.has(holder) or holder==item.id:return false
    var a: Array=spec(holder).get("accept",[])
    var desc: Dictionary=catalog[item.kind]
    return item.kind in a or ("file" in a and desc.get("file",false)) or ("small" in a and desc.get("small",false))

func at_slot(item: Dictionary, holder: String, slot:=-1) -> Dictionary:
    var copy=item.duplicate(true)
    copy.erase("packed")
    copy.merge({"holder":holder,"slot":next_slot(holder) if slot<0 else slot,"on":"","group":"","x":0.,"y":0.,"z":0.,"yaw":0.,"area":"bay"},true)
    return copy

func transfer(id: String, holder: String, replace:=false) -> String:
    var patch=transfer_plan(id,holder,replace)
    if patch.has("error"):return patch.error
    return change(patch)

func transfer_to_pockets(id: String) -> String:
    var patch:=transfer_to_pockets_plan(id)
    if patch.has("error"):return patch.error
    return change(patch)

func transfer_to_pockets_plan(id: String) -> Dictionary:
    if objects.get(id,{}).get("holder") in ["bag",UNNUMBERED_POCKETS]:
        return {"error":L10n.text("Already in Pockets.")}
    return transfer_plan(id,"bag" if next_slot("bag")<pocket_slots else UNNUMBERED_POCKETS)

# The pointer preview and ordinary insert action share slot allocation,
# including the transfer of a displaced photo or recording back to Pockets.
func transfer_plan(id:String,holder:String,replace:=false)->Dictionary:
    if not objects.has(id):return {"error":L10n.text("Pick something up first.")}
    var item: Dictionary=objects[id]
    if not accepts(holder,item):return {"error":L10n.text("This doesn’t fit in ")+title(holder)+"."}
    if item.group:return {"error":L10n.text("Ungroup the pieces before separating them.")}
    var updates: Array=[]
    var slot:=next_slot(holder)
    if holder=="bag" and slot>=pocket_slots:return {"error":POCKET_FULL}
    if holder not in ["bag",UNNUMBERED_POCKETS] and slot>=int(spec(holder).capacity):
        if not replace or int(spec(holder).capacity)>1:return {"error":title(holder)+" is full."}
        # If the incoming item is in Pockets, reuse the slot it vacates.
        var displaced:Dictionary=inside(holder)[0]
        if item.holder in ["bag",UNNUMBERED_POCKETS]:
            updates.append(at_slot(displaced,item.holder,int(item.slot)))
        else:
            updates.append(incoming(displaced))
        slot=0
    updates.append(at_slot(item,holder,slot))
    return {"put":updates}

func source_name(item:Dictionary)->String:
    if item.kind!="code_pin":return ""
    return projects.get(item.project,{}).get("name","Missing corner")+"  ·  "+item.relative

func file_or_link(item:Dictionary)->bool:
    return item.kind in ["link","code_pin"] or catalog[item.kind].get("file",false)

# A pin reserves only a spatial slot. No source bytes, directory enumeration
# or Windows paths cross into the island save. Multi-pin moves are atomic.
func pin_sources(key:String,requests:Array,holder:="bag")->Dictionary:
    if not projects.has(key) or not requests:return {"error":L10n.text("Choose a file from an existing corner.")}
    if holder!="bag" and objects.get(holder,{}).get("kind","")!="usb":
        return {"error":L10n.text("Choose Pockets or an available USB drive.")}
    var slots:={}
    for item in inside(holder):slots[int(item.slot)]=true
    var slot:=0
    var updates:=[]
    for req in requests:
        while slots.has(slot):slot+=1
        if slot>=int(spec(holder).capacity):
            return {"error":POCKET_FULL if holder=="bag" else L10n.text("Choose a drive with enough free slots.")}
        var relative:String=req.relative.replace("\\","/")
        var cursor:Dictionary=req.get("cursor",{})
        var marker=create("code_pin")
        marker.project=key
        marker.relative=relative
        marker.line=int(cursor.get("line",1))
        marker.column=int(cursor.get("column",1))
        var filename:=relative.get_file()
        marker.name=filename.left(65)+("  ·  L%d"%marker.line if marker.line>1 else "")
        marker.style=posmod(key.hash(),6)
        updates.append(at_slot(marker,holder,slot))
        slot+=1
    var problem=change({"put":updates})
    if problem:return {"error":problem}
    return {"pins":updates}

func transfer_files(selection:Dictionary,holder:String)->Dictionary:
    if not selection:return {"error":L10n.text("Select a file first.")}
    if holder!="bag" and not objects.has(holder):return {"error":L10n.text("That storage is no longer here.")}
    var target:=holder
    var slots:=_occupied_slots(target)
    var cap:int=int(spec(holder).get("capacity",0))
    var updates:=[]
    var slot:=0
    for id in selection:
        if not objects.has(id) or parent(id)!=selection[id]:
            return {"error":L10n.text("A file moved since you selected it. Check its location.")}
        var file:Dictionary=objects[id]
        if file.holder==holder or (holder=="bag" and file.holder==UNNUMBERED_POCKETS):continue
        if file.group:return {"error":L10n.text("Ungroup ")+title(id)+" before moving it."}
        if not file_or_link(file):return {"error":L10n.text("Choose files, bookmarks or source pins.")}
        if not accepts(holder,file):return {"error":title(id)+" doesn’t fit here."}
        while slots.has(slot):slot+=1
        if target!=UNNUMBERED_POCKETS and slot>=cap:
            if holder!="bag":return {"error":L10n.text("There isn’t enough room for the selection.")}
            target=UNNUMBERED_POCKETS
            slots=_occupied_slots(target)
            slot=0
            while slots.has(slot):slot+=1
        updates.append(at_slot(file,target,slot))
        slot+=1
    if not updates:return {"error":L10n.text("These are already in ")+title(holder)+"."}
    var error:=change({"put":updates},true)
    return {"error":error} if error else {"items":updates}

func shelve(selection:Dictionary)->String:
    if not selection:return L10n.text("Choose files to archive.")
    var places:={}
    for id in selection:
        if not objects.has(id) or parent(id)!=selection[id]:
            return L10n.text("A file moved. Check your selection first.")
        var place:=location(id)
        var label:=place.strip_escapes().strip_edges().left(400)
        places[id]=label if label else "Island"
    return change({"shelve":places})

func retrieve(ids:Array,pockets:bool)->String:
    if not ids:return L10n.text("Choose files to restore.")
    var restore:={}
    var used:={}
    var next:=0
    for o in inside("bag"):used[int(o.slot)]=true
    for id in ids:
        if not archive.has(id):return L10n.text("That file has already been restored.")
        if pockets:
            while used.has(next):next+=1
            restore[id]=next
            next+=1
        else:restore[id]=null
    return change({"retrieve":restore})

func parent(id: String) -> String:
    if not objects.has(id):return ""
    var o: Dictionary=objects[id]
    if o.on:return o.on
    if o.holder:return o.holder
    return o.area

func outermost(id: String) -> String:
    for _depth in 12:
        if not objects.has(id):break
        var o: Dictionary=objects[id]
        if o.holder=="bag":return "bag"
        if o.holder:id=o.holder
        elif o.on:id=o.on
        else:break
    return id

func stored(id: String) -> bool:
    return outermost(id) in ["bag",UNNUMBERED_POCKETS]

func location(id: String) -> String:
    if id in ["bag",UNNUMBERED_POCKETS]:return title(id)
    if archive.has(id):return "Island archive"
    # A file in a drive in a case moves with both. Include the objects to
    # look for, including the actual tier if one rests on a display rack.
    var places:=PackedStringArray()
    for _depth in 12:
        if not objects.has(id):return ""
        var o:Dictionary=objects[id]
        if o.holder in ["bag",UNNUMBERED_POCKETS]:
            return title(o.holder) if places.is_empty() else " · ".join(places)+" in "+title(o.holder).to_lower()
        if o.holder or o.on:
            if o.on and spec(o.on).has("shelves"):
                places.append(preload("res://runtime/display_levels.gd").name_of(spec(o.on).shelves,o.y))
            id=parent(id)
            places.append(title(id))
            continue
        var zone:=title(o.area)
        if o.area!=region_of(o.area) and region_of(o.area)!="bay":zone+=" · "+title(region_of(o.area))
        if places.is_empty():return "%s  (%s, %s)"%[zone,snappedf(o.x,0.1),snappedf(o.z,0.1)]
        places.append(zone)
        return " · ".join(places)
    return ""

func group_ids(id: String) -> Array:
    if not objects.has(id):return []
    var tag: String=objects[id].group
    if tag.is_empty():return [id]
    var ids: Array=[]
    for o: Dictionary in objects.values():
        if o.group==tag:ids.append(o.id)
    return ids

func world_transform(o: Dictionary) -> Transform3D:
    var t=Transform3D(Basis(Vector3.UP,o.yaw),Vector3(o.x,o.y,o.z))
    if o.on and objects.has(o.on):return world_transform(objects[o.on])*t
    return t

func outdoors(place:String)->bool:
    return place=="bay" or islands.has(place)

func area_available(place:String)->bool:
    if outdoors(place) or location_areas.has(place):return true
    if not objects.has(place) or not spec(place).get("room",false):return false
    var region:String=objects[place].area
    return outdoors(region) or location_areas.has(region)

func location_of(place:String)->String:
    return location_areas.get(region_of(place),{}).get("location","island")

func catalog_location(place: String) -> String:
    var floor: Dictionary = location_areas.get(region_of(place), {})
    return floor.get("catalog_location", floor.get("location", "island"))

func location_instance_of(place: String) -> String:
    var region := region_of(place)
    return location_areas.get(region, {}).get("instance", region)

func location_template(area_id: String) -> String:
    return location_areas.get(area_id, {}).get("template", area_id)

func region_of(place:String)->String:
    return place if outdoors(place) or location_areas.has(place) else objects.get(place,{}).get("area","bay")

func region_style()->String:
    return islands.get(region_of(area),{}).get("style","bay")

func dimensions(place: String) -> Vector2:
    if outdoors(place):return Vector2(19,15)
    if location_areas.has(place):return location_areas[place].size
    return [Vector2(4,4),Vector2(6,5),Vector2(8,6)][clampi(int(objects[place].get("size",1)),0,2)]

func _opposite(patch: Dictionary) -> Dictionary:
    var out:={"put":[],"remove":[],"tiles":{}}
    if patch.has("islands"):
        out.islands={}
        for key in patch.islands:out.islands[key]=islands.get(key)
    for o in patch.get("put",[]):
        if objects.has(o.id):out.put.append(objects[o.id].duplicate(true))
        else:out.remove.append(o.id)
    for id in patch.get("remove",[]):
        if objects.has(id):out.put.append(objects[id].duplicate(true))
    for key in patch.get("tiles",{}):
        out.tiles[key]=tiles.get(key)
    return out

func _targets(patch:Dictionary)->Dictionary:
    var ids:={}
    for id in patch.get("remove",[]):ids[id]=true
    for o in patch.get("put",[]):ids[o.id]=true
    for k in patch.get("tiles",{}):ids["#"+k]=true
    for k in patch.get("islands",{}):ids[k]=true
    return ids

func _prune(stack:Array,changed:Dictionary):
    # A background download should never throw away an hour of building.
    # Drop only edits that could overwrite newer changes and their dependencies.
    var blocked=changed.duplicate()
    for i in range(stack.size()-1,-1,-1):
        var affected:=_targets(stack[i][1])
        for id in affected:
            if blocked.has(id):
                blocked.merge(affected)
                stack.remove_at(i)
                break

func _record(patch:Dictionary,context:Dictionary):
    var reverse:=_opposite(patch)
    # A new managed file arriving on a surface has no previous world
    # location. Its first Undo must retrieve it, never remove its bytes.
    if context.has("landing"):
        for kept:Dictionary in (context.landing if context.landing is Array else [context.landing]):
            if kept.id in reverse.remove:
                reverse.remove.erase(kept.id)
                reverse.put.append(kept)
        context.erase("landing")
    undo_stack.push_back([reverse,patch.duplicate(true),area,context])
    if undo_stack.size()>80:undo_stack.pop_front()
    redo_stack.clear()

func change(patch: Dictionary, history:=false, preview:=false, replay:=false, context:Dictionary={}) -> String:
    var payload:=patch.duplicate()
    # Slot initialization runs before the saved player location is loaded.
    if not patch.has("pocket_slots"):
        var at: Vector2 = context.get("player_position", player) if preview else player
        payload.player=[area,at.x,at.y]
    payload.revision=revision
    var result: Dictionary=JSON.parse_string(native.change(JSON.stringify(payload),not preview))
    if result.has("error"):return result.error
    if preview:return ""
    if patch.has("pocket_slots"):pocket_slots=int(patch.pocket_slots)
    # Rust returns the exact records it archived or restored. Treat the
    # move like a normal object change for mounts, playback and undo pruning.
    if result.has("archived"):
        archive.merge(result.archived)
        patch={"remove":result.archived.keys()}
        history=false
    if result.has("restored"):
        patch={"put":result.restored}
        for restored in result.restored:archive.erase(restored.id)
        history=false
    # Keep the resolved positions in history. Undo restores the exact slots
    # and redo reuses the same landings, without rolling for new spots.
    if result.has("spilled"):
        patch=patch.duplicate()
        patch.erase("spill")
        patch.put=patch.get("put",[])+result.spilled
    var drops:={}
    if patch.get("remove",[]):
        for o:Dictionary in patch.get("put",[]):
            if o.holder or o.on or not objects.has(o.id):continue
            var old:Dictionary=objects[o.id]
            var source:String=old.holder if old.holder else old.on
            if source and source in patch.remove:
                drops.get_or_add(source,{})[o.id]=world_transform(old) if old.on else null
    if history:
        _record(patch,context)
    elif not replay and (undo_stack or redo_stack):
        var changed_ids=_targets(patch)
        _prune(undo_stack,changed_ids)
        _prune(redo_stack,changed_ids)
    revision=int(result.revision)
    location_instances.merge(patch.get("locations", {}), true)
    var ids: Array=[]
    for key in patch.get("islands",{}):
        if patch.islands[key]==null:islands.erase(key)
        else:islands[key]=patch.islands[key].duplicate(true)
        ids.append(key)
    for id in patch.get("remove",[]):
        if objects.has(id) and objects[id].holder and objects[id].holder!="bag":ids.append(objects[id].holder)
        ids.append(id)
        objects.erase(id)
    for o: Dictionary in patch.get("put",[]):
        if objects.has(o.id) and objects[o.id].holder and objects[o.id].holder!="bag":ids.append(objects[o.id].holder)
        objects[o.id]=o.duplicate(true)
        ids.append(o.id)
    var keys: Array=[]
    for key in patch.get("tiles",{}):
        keys.append(key)
        if patch.tiles[key]==null:tiles.erase(key)
        else:tiles[key]=patch.tiles[key]
    if not objects.has(hand) or objects[hand].holder!="bag":hand=""
    changed.emit(ids,keys)
    if drops:contents_dropped.emit(drops)
    return ""

func history_index(back:bool,place:String)->int:
    var stack=undo_stack if back else redo_stack
    # An item carried from another island may have a newer move there.
    # Keep dependent edits in order without blocking unrelated construction.
    var later:={}
    for i in range(stack.size()-1,-1,-1):
        if not place:return i
        var ids:=_targets(stack[i][1])
        if stack[i][2]==place and not ids.keys().any(func(key):return later.has(key)):return i
        later.merge(ids)
    return -1

func undo(back:=true,place:="") -> String:
    var src:=undo_stack if back else redo_stack
    var dst:=redo_stack if back else undo_stack
    var ix=history_index(back,place)
    if ix<0:return L10n.text("Nothing to undo here.") if back else L10n.text("Nothing to redo here.")
    var entry: Array=src[ix]
    var patch:Dictionary=entry[0 if back else 1].duplicate(true)
    var ids:=_targets(patch)
    var occupied:={}
    var free:=0
    for item in inside("bag"):
        if not ids.has(item.id):occupied[int(item.slot)]=true
    for item in patch.get("put",[]):
        if item.holder!="bag":continue
        if occupied.has(int(item.slot)) or int(item.slot)>=pocket_slots:
            while occupied.has(free):free+=1
            item.slot=free
        occupied[int(item.slot)]=true
    var error:=change(patch,false,false,true) if entry[1] else ""
    if error:return error
    dst.append(src.pop_at(ix))
    return ""
