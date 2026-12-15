extends RefCounted
## One set of names for the launcher, picker, dock, saved windows and search.
const APPS := [
    ["t3", "T3 Code", "t3"], ["firefox", "Firefox", "desktop_browser"],
    ["codex", "Codex CLI", "agent"], ["opencode", "OpenCode", "work"],
    ["calculator", "Calculator", "calculator"], ["editor", "Mousepad", "mousepad"],
    ["terminal", "Terminal", "editor"], ["animation", "Fishbowl", "browser"]
]
const TERMS := {
    "firefox":"browser browsers internet web tabs websites research",
    "editor":"editor text code notes",
    "terminal":"console shell command line linux",
    "calculator":"calc maths",
    "t3":"t3code agent coding chat conversations prompts developer",
    "codex":"agent coding prompt terminal chat command line",
    "opencode":"agent coding prompt terminal chat open code",
    "animation":"gtk demo"
}
const AGENTS := ["t3","codex","opencode"]
const FOLDER_APPS := ["terminal","codex","opencode","editor"]

static func choice(kind: String) -> Array:
    for item in APPS:
        if item[0] == kind: return item
    return [kind,kind.capitalize(),"laptop"]

static func name_of(info: Dictionary) -> String:
    var index := int(info.get("instance",0))
    return choice(info.get("kind",""))[1] + (" " + str(index+1) if index else "")

# Keep the useful part of a live window title. Preserve the full original
# for search, including executable names and application-specific suffixes.
static func caption(info: Dictionary) -> String:
    var text: String = info.get("title","").strip_edges()
    if not text: return ""
    match info.get("kind",""):
        "firefox": text = text.trim_suffix(" — Mozilla Firefox")
        "editor": text = text.trim_suffix(" - Mousepad")
    if text.nocasecmp_to(info.get("exe","")) == 0 or text.nocasecmp_to(choice(info.kind)[1]) == 0: return ""
    if text.to_lower() in ["galculator","xfce4-terminal","mozilla firefox"]: return ""
    return text.left(180)

static func valid(info: Dictionary) -> bool:
    return TERMS.has(info.get("kind","")) and int(info.get("instance",0)) in range(10)

static func keywords(info: Dictionary) -> String:
    var terms := "%s %s %s" % [name_of(info),info.get("kind",""),TERMS.get(info.get("kind",""),"")]
    terms += " app apps applications"
    if info.kind in AGENTS: terms += " agents chats workers"
    if info.has("instance"): terms += " profile "+str(int(info.instance)+1)
    return terms

# A query like "Desk 2 Firefox 1" must not match Firefox 2 on Desk 1.
# Leave years and other title words to the regular substring search.
static func numbers_match(info: Dictionary, words: PackedStringArray) -> bool:
    for i in range(1,words.size()):
        if not words[i].is_valid_int(): continue
        var previous := words[i-1]
        var number := int(words[i])
        if previous == "desk":
            var line: String = info.get("detail","").to_lower()
            if "desk "+words[i]+" " not in line+" ": return false
        elif previous in ["profile","firefox","browser","mousepad","editor","calculator","terminal","opencode","codex","cli","t3","fishbowl"] and number >= 1 and number <= 10:
            if int(info.instance)+1 != number: return false
    return true

static func running(info: Dictionary) -> bool:
    return info.get("state","") in ["live","starting"]

static func status(info: Dictionary, attached: bool) -> String:
    if not attached: return "Detached"
    if info.get("suspended",false) or info.get("minimized",false): return "Minimized"
    return "Starting" if info.get("state") == "starting" else "Open"
