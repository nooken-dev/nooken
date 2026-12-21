extends RefCounted
## Local conversations, activity and assistant settings for the isolated UI captures and guide.

const Characters := preload("res://world/character_rules.gd")

const CHAT_NAME := "North pier survey"
const FILE_NAME := "north-pier.txt"
const EXCERPT := "North pier survey\n\nThe lower steps are exposed at low tide.\nStart with the railing bolts at the shore end."
const PROMPT := "Summarize the north pier survey and list the next checks."
const QUESTION := {"request":"sample-pier-check", "questions":[{
    "id":"rail", "question":"Which rail should we check first?", "isOther":false,
    "options":[{"label":"North rail", "description":"Start at the outer steps."},
                {"label":"South rail", "description":"Start at the landing."}],
}]}
const MODELS := [
    {"model":"harbor-reasoner", "name":"Harbor Reasoner", "description":"A sample model for longer project work.",
        "efforts":["low","medium","high"], "selected":true, "vision":true},
    {"model":"pier-mini", "name":"Pier Mini", "description":"A sample model for short questions.",
        "efforts":["low","medium"]},
]
const CLAUDE_FOLDER := "/sample/North pier survey"
const PAGES := {
    "rename": ["chats", "rename_chat"],
    "attachment": ["codex", "chat_preview"],
    "activity": ["codex", "pip_activity"],
    "activity-question": ["codex", "pip_activity"],
    "models": ["codex", "models"],
    "claude": ["codex", "claude_profile"],
    "worker-active": ["worker_menu"],
    "worker-helper": ["worker_menu"],
    "worker-failed": ["worker_menu"],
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
var _crew_observed := {}
var _worker_cast := false
var _character_rules: Variant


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
    jobs.chats.switch_provider(key, "claude" if scenario == "claude" else "codex")
    _conversation = jobs.chats.create(key, CHAT_NAME)
    db.projects[key].chats[_conversation].last = 0.0
    var args := {}
    match scenario:
        "rename": args = {"id":_conversation}
        "models":
            db.projects[key].model = MODELS[0].model
            db.projects[key].effort = "medium"
            _game.modules.prompt.history.set_model_source(_model_catalog)
        "claude":
            db.projects[key].chats[_conversation].source_folder = CLAUDE_FOLDER
            _claude_history(db, key)
        "attachment":
            _game.modules.prompt.files.add_editor(key, {"file":FILE_NAME, "selection":EXCERPT})
            args = {"id":"editor"}
        "activity", "activity-question", "worker-active", "worker-helper", "worker-failed":
            _next_job += 1
            _job = _next_job
            _crew_observed = _game.modules.crew.observed_characters.duplicate(true)
            jobs._begin_turn(key, _job, PROMPT, PROMPT, false, [], [], true)
            jobs.turns[key].task.when = 0.0
            db.projects[key].chats[_conversation].last = 0.0
            if scenario.begins_with("worker-"): return await _worker_menu(scenario)
            jobs._agent_step({"activity":"plan", "model":"Offline sample", "state":"Working"}, key, _job)
            jobs._agent_step({"activity":"read", "file":FILE_NAME}, key, _job)
            jobs._agent_step({"activity":"carry", "count":2}, key, _job)
            if scenario == "activity-question":
                jobs._agent_step({"activity":"question", "question":QUESTION}, key, _job)
            args = {"key":key, "job":_job}
    _game.open(pages[0], {}, false)
    if page == pages[1]: _game.open(page, args)
    return _game.mode == page


func _worker_menu(scenario: String) -> bool:
    var jobs = _game.service
    var crew = _game.modules.crew
    var job := _job
    var identity := "pip:" + _key
    var preferences: Dictionary = _game.db.settings
    _character_rules = preferences.get(Characters.KEY)
    _worker_cast = true
    # Fresh characters use the normal arrival path, independent of the
    # position of the existing otter, who wanders around the island.
    preferences[Characters.KEY] = [
        {"app":"pip", "model":MODELS[0].model, "characters":["fox"]},
        {"app":"pip", "model":MODELS[1].model, "characters":["owl"]},
    ]
    jobs._agent_step({"activity":"think", "state":"Working", "model":MODELS[0].model}, _key, job)
    if scenario == "worker-helper":
        jobs._agent_step({"subagents":{"1":{"activity":"think", "model":MODELS[1].model}}}, _key, job)
        identity = "helper:%s:%d:1" % [_key, job]
    # Crew's arrival and Courtesy's fade advance on game frames. A frame
    # budget gives slower offline renderers the same chance to reach the tag.
    for frame in 180:
        await _game.get_tree().process_frame
        if _job != job or _game.mode: return false
        var work = crew.workers.get(identity)
        if not work or not work.selectable() or not is_instance_valid(work.badge) or not work.badge.is_visible_in_tree():
            continue
        if scenario == "worker-failed" and jobs.turn_id(_key) == job:
            jobs._agent_end({"error":"The sample tide note is unavailable."}, _key, job)
            continue
        if scenario == "worker-failed" and work.live != "failed": return false
        work.badge.name = "SampleWorker"
        # The projected tag receives the same right click as it does on the island.
        var badge: Button = work.badge
        var viewport := badge.get_viewport()
        var anchor := (badge.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, badge.size)).get_center()
        if not viewport.get_visible_rect().has_point(anchor): continue
        var motion := InputEventMouseMotion.new()
        motion.position = anchor
        motion.global_position = anchor
        viewport.push_input(motion, true)
        var hover := viewport.gui_get_hovered_control()
        if not hover or (hover != badge and not badge.is_ancestor_of(hover)): continue
        for pressed: bool in [true, false]:
            var click := InputEventMouseButton.new()
            click.button_index = MOUSE_BUTTON_RIGHT
            click.button_mask = MOUSE_BUTTON_MASK_RIGHT if pressed else 0
            click.position = anchor
            click.global_position = anchor
            click.pressed = pressed
            viewport.push_input(click, true)
        if _game.mode == "worker_menu" and _game.args.get("visitor") == work.name and _game.args.get("job") == job:
            return true
    return false


func _release_workers() -> void:
    if not _job: return
    var crew = _game.modules.crew
    for identity: String in crew.workers.keys():
        var work = crew.workers[identity]
        if work.job == _job and work.project == _key and work.token.is_empty():
            crew._release(identity)
    for identity: String in crew._archived.keys():
        if crew._archived[identity] == _job: crew._archived.erase(identity)
    crew.observed_characters = _crew_observed
    if _worker_cast:
        var preferences: Dictionary = _game.db.settings
        if _character_rules == null: preferences.erase(Characters.KEY)
        else: preferences[Characters.KEY] = _character_rules
        _character_rules = null
        _worker_cast = false


func _model_catalog(reply: Callable) -> void:
    reply.call_deferred({"models":MODELS.duplicate(true)})


func _claude_history(db, key: String) -> void:
    var tasks: Array = db.tasks.get(key, [])
    tasks.append({
        "prompt":PROMPT, "plain":PROMPT, "response":"Check the railing bolts when the tide is out.",
        "state":"Done", "note":"Task finished", "provider":"claude", "pending":false, "edit":false,
        "when":0., "model":"Harbor Reader", "changed":[], "chat":_conversation, "photos":[], "labels":[], "thread":"",
        "mcp_servers":["Island notebook"], "skills":["coastal-notes","survey-check"],
    })
    db.tasks[key] = tasks


func reset() -> void:
    if _key.is_empty() or not is_instance_valid(_game): return
    _game.close_all()
    var jobs = _game.service
    var db = _game.db
    _game.modules.prompt.history.set_model_source(Callable())
    var files = _game.modules.prompt.files
    files.trays.erase(files.address(_key, _conversation))
    if _job and jobs.turn_id(_key) == _job: jobs.turns.erase(_key)
    _release_workers()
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
