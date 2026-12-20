extends RefCounted
## Local conversation, excerpt and activity for the isolated UI captures and guide.

const CHAT_NAME := "North pier survey"
const FILE_NAME := "north-pier.txt"
const EXCERPT := "North pier survey\n\nThe lower steps are exposed at low tide.\nStart with the railing bolts at the shore end."
const PROMPT := "Summarize the north pier survey and list the next checks."
const PAGES := {
    "rename": ["chats", "rename_chat"],
    "attachment": ["codex", "chat_preview"],
    "activity": ["codex", "pip_activity"],
}

var _game: Node
var _key := ""
var _conversation := ""
var _job := 0
var _next_job := 914207100
var _project := {}
var _apps := {}
var _tasks: Variant
var _unread := {}
var _unseen := {}


func setup(game: Node) -> void:
    _game = game


func open(page: String, scenario: Variant) -> bool:
    if not scenario is String or not is_instance_valid(_game) or not _game.qa_path: return false
    var pages: Array = PAGES.get(scenario, [])
    if page not in pages: return false
    _game.close_all()
    reset()
    var db = _game.db
    var jobs = _game.service
    var key: String = db.active
    if jobs.turn_id(key): return false
    _key = key
    _project = db.projects[key].duplicate(true)
    _apps = db.info.apps.duplicate()
    _tasks = db.tasks[key].duplicate() if db.tasks.has(key) else null
    _unread = jobs._unread.get(key, {}).duplicate()
    _unseen = jobs.unseen.get(key, {})
    db.info.apps.codex = false
    db.info.apps.erase("claude")
    db.info.apps.erase("editor")
    jobs.chats.switch_provider(key, "codex")
    _conversation = jobs.chats.create(key, CHAT_NAME)
    db.projects[key].chats[_conversation].last = 0.0
    var args := {}
    match scenario:
        "rename": args = {"id":_conversation}
        "attachment":
            _game.modules.prompt.files.add_editor(key, {"file":FILE_NAME, "selection":EXCERPT})
            args = {"id":"editor"}
        "activity":
            _next_job += 1
            _job = _next_job
            jobs._begin_turn(key, _job, PROMPT, PROMPT, false, [], [], true)
            jobs._agent_step({"activity":"plan", "model":"Offline sample", "state":"Working"}, key, _job)
            jobs._agent_step({"activity":"read", "file":FILE_NAME}, key, _job)
            jobs._agent_step({"activity":"carry", "count":2}, key, _job)
            jobs.turns[key].task.when = 0.0
            db.projects[key].chats[_conversation].last = 0.0
            args = {"key":key, "job":_job}
    _game.open(pages[0], {}, false)
    if page == pages[1]: _game.open(page, args)
    return _game.mode == page


func reset() -> void:
    if _key.is_empty() or not is_instance_valid(_game): return
    _game.close_all()
    var jobs = _game.service
    var db = _game.db
    var files = _game.modules.prompt.files
    files.trays.erase(files.address(_key, _conversation))
    if _job and jobs.turn_id(_key) == _job: jobs.turns.erase(_key)
    if _tasks is Array: db.tasks[_key] = _tasks
    else: db.tasks.erase(_key)
    if _unread: jobs._unread[_key] = _unread
    else: jobs._unread.erase(_key)
    if _unseen: jobs.unseen[_key] = _unseen
    else: jobs.unseen.erase(_key)
    db.projects[_key] = _project
    db.info.apps = _apps
    db.persist("projects", db.projects)
    db.persist("tasks", db.tasks)
    jobs.work_changed.emit(_key)
    jobs.agent_changed.emit(_key)
    _job = 0
    _key = ""
