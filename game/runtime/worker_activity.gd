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
    "done":["Done","check"], "failed":["Task failed","error"],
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

static func helper_visible(activity: String) -> bool:
    return LABELS.has(activity) and activity not in ["ready","done","stopping"]
