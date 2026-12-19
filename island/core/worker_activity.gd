extends RefCounted
## Display metadata lives only on an active turn. No shell command, request ID,
## option, answer or filename is added to the saved task history by this class.
const LABELS := {
    "ready":["Ready","agent"],
    "start":["Getting ready","agent"], "think":["Thinking","agent"],
    "plan":["Planning","list"], "search":["Finding files","find"],
    "read":["Reading a file","file"], "carry":["Gathering files","folder"],
    "edit":["Editing files","edit"], "command":["Running a command","terminal"],
    "tool":["Using a tool","work"], "web":["Searching the web","browser"],
    "reply":["Writing a reply","edit"], "question":["Needs your input","help"],
    "done":["Done","check"], "failed":["Task stopped","help"],
    "retry":["Trying again","history"], "stopping":["Stopping…","stop"]
}

static func label(activity: String) -> String:
    # Only the island can see whether a live page is available. Keep this
    # visual state out of the activities that an agent can report.
    if activity=="browse": return "Browsing"
    return LABELS.get(activity,LABELS.think)[0]

static func glyph(activity: String) -> String:
    if activity=="browse": return LABELS.web[1]
    return LABELS.get(activity,LABELS.think)[1]

static func helper_active(activity: String) -> bool:
    return LABELS.has(activity) and activity not in ["ready","done","failed","stopping"]

# Older app-servers send a fixed status string. Never classify prompt text,
# arbitrary terminal output or deltas as a tool, approval or input request.
static func classify(data: Dictionary) -> String:
    var activity = data.get("activity","")
    if activity is String and LABELS.has(activity): return activity
    match data.get("state",""):
        "Retrying": return "retry"
        "Reading": return "read"
        "Editing": return "edit"
        "Thinking": return "think"
        "Searching": return "search"
    match data.get("note",""):
        "Task accepted", "Working on the task": return "think"
        "Running a command": return "command"
        "Editing files": return "edit"
        "Searching the web": return "web"
        "Using a connected tool": return "tool"
        "Planning": return "plan"
        "Writing a reply": return "reply"
    if data.has("delta") or data.has("response"): return "reply"
    return ""

static func display(turn: Dictionary) -> String:
    if turn.get("stopping",false): return "stopping"
    if turn.get("question",{}): return "question"
    return turn.get("activity","start")

static func update(turn: Dictionary, data: Dictionary) -> void:
    if turn.stopping: return
    if data.has("question"):
        var q = data.question
        if q is Dictionary and q.get("request","") and q.get("questions",[]) is Array and q.questions:
            if turn.get("question",{}).get("request","") != q.request:
                turn.question = q
                turn.erase("choices")
                turn.erase("quiet_until")
        else:
            clear_question(turn)
    var action := classify(data)
    if not action: return
    if action == "question" and not turn.has("question"): return
    var file := str(data.get("file","")).get_file().strip_edges().left(90)
    var task := {"action":action, "file":file, "count":clampi(int(data.get("count",0)),0,10000)}
    for key in ["browser","source"]:
        var handle = data.get(key,"")
        if handle is String and handle.length()==24 and handle.is_valid_hex_number(false):
            task[key] = handle
    var steps: Array = turn.get("steps",[])
    if action != "question": turn.activity = action
    if steps and steps.back() == task: return
    steps.append(task)
    if steps.size() > 12: steps.pop_front()
    turn.steps = steps
    turn.serial = turn.get("serial",0) + 1

static func clear_question(turn: Dictionary) -> void:
    turn.erase("question")
    turn.erase("choices")
    turn.erase("quiet_until")

# An affirmative is a real single-choice answer supplied by the live turn.
# Never infer it from prose, option order or an application's window title.
static func confirmation(turn: Dictionary) -> Dictionary:
    if turn.get("stopping",false): return {}
    var pending: Dictionary = turn.get("question",{})
    var questions: Array = pending.get("questions",[])
    if not pending.get("request","") or questions.size()!=1: return {}
    var q: Dictionary = questions[0]
    var choices: Array = q.get("options",[])
    if choices.size()!=2 or not q.get("id","") or not q.get("question","").strip_edges(): return {}
    var yes := ""
    var no := ""
    for choice: Dictionary in choices:
        var label: String = choice.get("label","")
        match label.strip_edges().to_lower():
            "yes","confirm","accept","approve","allow once","proceed","continue","ok": yes = label
            "no","cancel","decline","reject","deny","stop","not now": no = label
    if not yes or not no: return {}
    return {"request":pending.request,"id":q.id,"label":yes,"negative":no,"prompt":q.question}

# Some agents finish with an ordinary question in their reply. That is
# already a completed turn. Reading it never sends an answer or resumes it.
static func asks_for_reply(task: Dictionary) -> bool:
    if task.get("state","") != "Done" or not task.get("unread",false): return false
    var last := str(task.get("response","")).strip_edges().rsplit("\n",true,1)[-1].strip_edges()
    if last.begins_with(">") or last.begins_with("`") or last.length() < 3: return false
    return last.ends_with("?") or last.ends_with("？")
