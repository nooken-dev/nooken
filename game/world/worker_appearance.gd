extends RefCounted
## Pick a silhouette when a visitor arrives. Keep it for the visit, even if
## the harness reports a model later or the player moves the conversation.
const Actor = preload("res://world/people/actor.gd")
const ANIMALS := ["owl", "axolotl", "otter", "fox", "puffin", "rabbit", "red_panda", "bramble"]
const ACCESSORIES := {"codex":4, "claude":2, "opencode":1, "t3":3}

static func identifier(value: Variant) -> String:
    if not value is String: return ""
    var id: String = value.strip_edges()
    if id.length()>128: return ""
    for ch: String in id:
        if not (ch.is_valid_ascii_identifier() or ch.is_valid_int() or ch in "-./:@+[] "): return ""
    return id

static func harness_id(value: String) -> String:
    match value.to_lower():
        "openai-codex", "codex-app-server": return "codex"
        "claude-code", "claude-agent": return "claude"
        _: return value.to_lower()

static func harness_name(value: String) -> String:
    match harness_id(value):
        "codex": return "Codex"
        "claude": return "Claude Code"
        "opencode": return "OpenCode"
        "t3": return "T3 Code"
        _: return value

static func details(work) -> String:
    var harness := harness_name(work.harness)
    if not work.model_id: return harness
    return work.model_id+"   ·   "+harness if harness else work.model_id

static func _seed(work) -> int:
    return hash([work.agent_kind,work.harness.to_lower(),work.model_id.to_lower()])

static func preferred_animal(work) -> String:
    if not work.model_id or (not work.is_helper() and work.agent_kind not in ["t3","opencode"]):
        return work.model
    var id: String = work.model_id.to_lower().get_file()
    if work.agent_kind == "t3" and not work.is_helper() and id == "gpt-6.3-astra":
        return "bramble"
    if id.begins_with("gpt") or "codex" in id or id.get_slice("-",0) in ["o1","o3","o4"]:
        return "owl" if work.is_helper() or "astra" in id else "fox"
    if "claude" in id or id.get_slice("-",0) in ["opus","sonnet","haiku"]: return "puffin"
    if "gemini" in id or "mimo" in id: return "axolotl"
    if "gemma" in id: return "rabbit"
    if "qwen" in id or "deepseek" in id: return "red_panda"
    return ANIMALS[posmod(hash(id),ANIMALS.size())]

static func animal(work, parent: String, visitors: Array) -> String:
    var preferred := preferred_animal(work)
    if not work.is_helper(): return preferred
    var start := ANIMALS.find(preferred)
    if preferred==parent:
        start += 1+posmod(_seed(work)+work.session.hash(),ANIMALS.size()-1)
    var counts := {}
    for visitor in visitors:
        counts[visitor.model] = counts.get(visitor.model,0)+1
    var best := preferred
    var least := visitors.size()+1
    for i in ANIMALS.size():
        var candidate: String = ANIMALS[posmod(start+i,ANIMALS.size())]
        var count: int = counts.get(candidate,0)
        if candidate==parent or count>=least: continue
        best = candidate
        least = count
    return best

static func outfit(work, visitors: Array) -> Vector2i:
    var used := {}
    var colors := {}
    var accessories := {}
    for visitor in visitors:
        if visitor==work or visitor.model!=work.model: continue
        var look := Vector2i(visitor.palette,visitor.accessory)
        used[look] = used.get(look,0)+1
        colors[look.x] = true
        accessories[look.y] = true
    var helper: bool = work.is_helper()
    if work.model == "bramble" and used.is_empty() and not helper:
        return Vector2i(-1,0)
    var resident: bool = work.name=="otter"
    var default_harness: bool = not work.token or work.harness==work.agent_kind
    if not work.model_id and not helper and (resident or (used.is_empty() and default_harness)):
        return Vector2i(-1,0)
    var seed := _seed(work)
    var color_start := posmod(seed+work.outfit,Actor.AGENT_PALETTES)
    var first_accessory := 1 if helper else 0
    var accessory_count := 1 if resident else Actor.AGENT_ACCESSORIES-first_accessory
    var runtime: String = harness_name(work.harness)
    var accessory_start: int = ACCESSORIES.get(runtime.to_lower().get_slice(" ",0),seed)
    if helper: accessory_start += maxi(0,int(work.session)-1)
    var best := Vector2i.ZERO
    var best_score := 100000
    for i in Actor.AGENT_PALETTES:
        var palette := posmod(color_start+i,Actor.AGENT_PALETTES)
        for j in accessory_count:
            var accessory := first_accessory+posmod(accessory_start-first_accessory+j,accessory_count)
            var look := Vector2i(palette,accessory)
            var score: int = used.get(look,0)*100 + int(colors.has(palette))*16 + int(accessories.has(accessory))*8 + i+j
            if score>=best_score: continue
            best = look
            best_score = score
    return best
