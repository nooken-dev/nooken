extends RefCounted
## A key is a single explicit action. Its editable fields can only select a
## corner, island ID, web address or unsent text. There is no command parser.
const Layout = preload("res://features/keypad/layout.gd")
const Links = preload("res://features/board/cards.gd")
const Desktop = preload("res://ui/desktop_apps.gd")
const LOCAL_PAGES := {
    "browser": "browser", "editor": "editor", "codex": "codex", "board": "board",
    "drawer": "drawer", "projects": "projects", "bag": "bag", "find": "search", "album": "album",
}
const OPEN_NATIVE := {"t3": "t3", "desktop_browser": "browser", "wechat": "wechat", "native": "editor"}
const LINUX_HELP := {
    "browser":"Open Firefox on this computer.",
    "codex":"Continue a Pip chat for this corner.",
    "draft":"Add to your Pip draft for review before sending.",
    "drawer":"Browse this corner’s project files.",
    "editor":"Open Mousepad in the project folder.",
    "split":"Tile Mousepad and Firefox on this desk.",
    "t3":"Open this computer’s T3 Code profile.",
    "desktop_browser":"Open Firefox on this computer.",
    "native":"Open Mousepad for this project.",
    "find":"Search windows, chats and island objects.",
    "web":"Open up to four links together in one Firefox window."
}
const TARGETS := ["item", "corner", "visit"]
const DESTINATIONS := {
    "computer": "Computers", "desk": "Desks", "workbench": "Desks",
    "board": "Studio", "plotter": "Studio", "printer": "Studio", "sorter": "Studio",
    "nas": "Studio", "toolbox": "Studio", "tuner": "Media", "radio": "Media", "tv": "Media", "wall_cinema": "Media",
}
const MAX_TABS := 4
const MAX_DRAFT := 4096
var app
var db
var launch: Callable
var navigate: Callable

func _init(controller) -> void:
    app = controller
    db = app.db
    launch = _launch
    navigate = _navigate

func _launch(which: String) -> void:
    if which in Desktop.APPS:
        app.open("t3", Desktop.options(which))
    elif which == "editor":
        app.modules.computer.launch_native(which)

func _navigate(address: String, fresh: bool) -> void:
    app.modules.browser.navigate(address, fresh)

static func web_address(address: String) -> bool:
    if not Links.url_ok(address):
        return false
    var host := Links.host(address)
    if host.contains("%") or host.contains("..") or host.begins_with("."):
        return false
    if host.begins_with("["):
        var suffix := host.substr(host.find("]") + 1)
        return not suffix or suffix.begins_with(":")
    return not host.contains("[") and not host.contains("]")

static func urls(key: Dictionary) -> PackedStringArray:
    var result := PackedStringArray()
    for line in str(key.get("addresses", "")).split("\n", false):
        var address := line.strip_edges()
        if address:
            result.append(address)
    return result

func recent_tabs(corner: String) -> Array:
    # Explicitly picking a tab copies just its URL. Never persist history or
    # browser state in the layout, or pull tabs from another project.
    var browser = app.modules.browser
    var list := []
    if browser.current_workspace == corner:
        for tab in browser.state.tabs:
            if web_address(tab.url):
                list.append({"url": tab.url, "title": tab.get("title", "")})
    else:
        var session: Dictionary = browser.data.get("sessions", {}).get(corner, {})
        var titles: Array = session.get("titles", [])
        var pages: Array = session.get("urls", [])
        for i in pages.size():
            if web_address(pages[i]):
                list.append({"url": pages[i], "title": titles[i] if i < titles.size() else ""})
    return list

func explanation(action:String) -> String:
    if app.feeds.nested and LINUX_HELP.has(action): return LINUX_HELP[action]
    return Layout.ACTIONS[action][3]

func desktop_available(action: String) -> bool:
    if app.feeds.nested:return action in ["t3","desktop_browser","native"]
    # A desk key can always show the chooser or setup instructions. Only
    # the separate desktop IDE action launches an application immediately.
    if OPEN_NATIVE.get(action, "") in Desktop.APPS: return true
    if action == "native" and db.info.apps.get("editor", false): return true
    return false

func validate(key: Dictionary) -> String:
    var target := str(key.get("target", ""))
    var obj: Dictionary = db.objects.get(target, {})
    if key.action in ["projects","resume","corner","app_set"] and not app.work_corners():
        return "Enable Work Corners in Plugins to use this key."
    match key.action:
        "app_set":
            if not app.feeds.nested:return "App sets are available in the Linux workspace."
        "split":
            if not app.feeds.nested:return "Tiling apps is available in the Linux workspace."
        "item":
            if db.archive.has(target):return ""
            if not obj:
                return "Choose an island item." if not target else "That item is gone. Pick another."
            if obj.kind == "link" and not web_address(obj.get("url", "")):
                return "That bookmark has no valid web address."
        "visit":
            if obj.get("kind") not in DESTINATIONS:
                return "Choose a destination." if not target else "That destination is gone. Pick another."
            if db.stored(target):
                return "Place that stored item on the island first."
        "corner":
            if not db.projects.has(target):
                return "Choose a work corner." if not target else "That corner is gone. Pick another."
        "web":
            if str(key.get("addresses", "")).length() > MAX_TABS * 4098:
                return "Keep each link to 4096 characters."
            var sites := urls(key)
            if sites.size() < 1 or sites.size() > MAX_TABS:
                return "Enter one to four web addresses, one per line."
            for i in sites.size():
                if not web_address(sites[i]):
                    return "Link %d needs http:// or https:// without credentials." % (i + 1)
        "draft":
            var text := str(key.get("body", "")).strip_edges()
            if not text:
                return "Write a Codex draft first."
            if text.length() > MAX_DRAFT:
                return "Keep the draft to %d characters." % MAX_DRAFT
        "t3", "desktop_browser", "wechat", "native":
            if not desktop_available(key.action):
                return "This desktop app isn’t available."
        _:
            if not Layout.ACTIONS.has(key.action):
                return "Choose an action."
    return ""

func split_label() -> String:
    return "Tile with Mousepad"

func describe(key: Dictionary) -> String:
    var issue := validate(key)
    if issue:
        return issue
    match key.action:
        "item", "visit": return "%s  ·  %s" % [db.title(key.target), db.location(key.target)]
        "corner": return "Resume %s" % db.projects[key.target].name
        "web":
            var count := urls(key).size()
            return "%s%s%s" % [Links.host(urls(key)[0]), "  +  %d more" % (count - 1) if count > 1 else "", "   ·   " + split_label() if app.feeds.nested and key.get("paired", false) else ""]
        "native":
            if not app.feeds.nested: return "Open project in %s" % db.info.apps.editor
    return explanation(key.action)

func run(corner: String, key: Dictionary, computer := "") -> bool:
    if not db.projects.has(corner):
        app.toast("That work corner is no longer here.", "help")
        return false
    var issue := validate(key)
    if issue:
        app.toast(issue, "help")
        return false
    var studio = app.work_corners()
    # Assignments follow the project, but a key pressed at a specific desk
    # must use that computer's app data even when its sibling is active.
    if app.feeds.nested and key.action not in ["visit","corner","clear"]:
        var space = app.monitors.workspace
        var owner: String = space.sessions.for_desk(computer) if computer else space.sessions.portable(corner)
        if space.sessions.corner(owner) != corner: owner = space.sessions.portable(corner)
        if not space.select_computer(owner): return false
        if key.action=="app_set":
            if studio.workspaces._set_for(corner):
                studio.workspaces.open_set(corner,owner)
            else:
                app.open("corner_preset",{"key":corner})
            return true
        if key.action in ["web","split"]:
            var targets := urls(key) if key.action=="web" else PackedStringArray()
            return space.open_web(owner,targets,key.action=="split" or key.get("paired",false))
        if key.action == "browser": return space.launch(space.browser(owner),owner)
        if key.action in ["t3","desktop_browser","editor","native"]:
            return space.launch({"t3":"t3","desktop_browser":"firefox","editor":"editor","native":"editor"}[key.action],owner)
        if key.action=="find":
            app.open("quick_find")
            return true
    match key.action:
        "resume", "corner":
            studio.resume(key.target if key.action == "corner" else corner)
            return true
        "visit":
            var target: Dictionary = db.objects[key.target]
            var project: String = target.get("project", corner)
            if target.kind in ["desk", "workbench"]:
                for device in db.objects.values():
                    if device.on == target.id and device.kind == "computer":
                        project = device.get("project", project)
                        break
            if studio: studio.visit(project if db.projects.has(project) else corner, key.target)
            else: app.modules.pockets.visit(key.target)
            return true
        "clear":
            return false
    if db.active != corner:
        app.open_project(corner)
    if key.action in LOCAL_PAGES:
        app.open(LOCAL_PAGES[key.action])
    elif key.action in OPEN_NATIVE:
        launch.call(OPEN_NATIVE[key.action])
    else:
        match key.action:
            "item":
                if db.archive.has(key.target):app.open("archive", {"ids":[key.target]})
                else:_open_item(db.objects[key.target])
            "web":
                var sites := urls(key)
                app.open("browser", {"url": sites[0]})
                for i in range(1, sites.size()):
                    if app.mode != "browser":
                        return false
                    navigate.call(sites[i], true)
            "draft": return _insert_draft(str(key.body).strip_edges())
            _: return false
    return true

func _insert_draft(body: String) -> bool:
    app.open("codex")
    var panel = app.modules.prompt
    if app.mode != "codex" or not is_instance_valid(panel.field) or panel.key != db.active:
        return false
    var input: TextEdit = panel.field
    var current := input.text
    if current != body and not current.ends_with("\n\n" + body):
        var combined := current + ("\n\n" if current else "") + body
        # The chat store accepts up to 128 KiB. Above that size, protect the
        # existing draft rather than risking a silent truncation on Save.
        if combined.to_utf8_buffer().size() > 131072:
            app.toast("The existing draft is full. Your text was left intact.", "help")
            return false
        input.deselect()
        input.set_caret_line(input.get_line_count() - 1)
        input.set_caret_column(input.get_line(input.get_caret_line()).length())
        input.insert_text_at_caret(combined.substr(current.length()))
        panel.save_draft()
    input.grab_focus()
    app.toast("Draft ready for review. Nothing sent.", "edit")
    return true

func _open_item(item: Dictionary) -> void:
    var id: String = item.id
    var params := {"id": id}
    # Restrict the interaction to opening a view. In particular, don't call
    # app.use on furniture. It may accept a held item or switch real hardware.
    if db.file_or_link(item):
        if item.kind in ["disc", "tape"] and db.objects.get(item.holder, {}).get("kind") in db.PLAYERS:
            app.modules.media.play(item.holder, true)
        elif not db.spec(id).get("accept", []):
            app.use(id)
        else:
            app.open("item", params)
        return
    match item.kind:
        "tuner":
            if app.pages.has("tuner"): app.open("tuner", params)
        "board": app.open("board", params)
        "computer": app.open("computer", params)
        "plotter", "sorter", "nas", "toolbox": app.open("machine", params)
        "tv", "wall_cinema", "radio":
            if db.inside(id):
                app.modules.media.play(id, true)
            else:
                app.open("storage", params)
        "frame", "wall_frame":
            var contents: Array = db.inside(id)
            if contents:
                app.open("photo", {"id": contents[0].id, "frame": id})
            else:
                app.open("storage", params)
        "usb", "shelf", "basket", "case", "tea_table", "workbench", "book_divider":
            app.open("storage", params)
        _: app.open("item", params)
