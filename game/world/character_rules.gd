extends RefCounted
## Character rules match the host app, the reported model and an optional runtime.
const Config := preload("res://config/game_config.gd")
const Appearance := preload("res://world/worker_appearance.gd")
const SECTION := "preferences.agents"
const KEY := "agent_characters"
const APPS := {"t3":"T3 Code", "opencode":"OpenCode", "codex":"Codex CLI",
    "claude":"Claude Code"}
const RUNTIMES := {"t3":["codex","claude","opencode"]}
const CHARACTERS := {"fox":"Fox", "owl":"Owl", "axolotl":"Axolotl", "red_panda":"Red panda",
    "rabbit":"Rabbit", "otter":"Otter", "puffin":"Puffin", "bramble":"Nooked"}


static func managed() -> bool:
    return Config.prefers_file(SECTION,KEY)


static func key(rule: Dictionary) -> Array:
    return [rule.app,rule.model,rule.runtime]


static func active(settings: Dictionary) -> Array[Dictionary]:
    var result: Array[Dictionary] = []
    var seen := {}
    var stored: Variant = Config.preferred(settings,SECTION,KEY,[])
    if not stored is Array: return result
    for entry: Variant in stored:
        if not entry is Dictionary or not APPS.has(entry.get("app")): continue
        var model := Appearance.identifier(entry.get("model",""))
        var runtime := Appearance.harness_id(Appearance.identifier(entry.get("runtime","")))
        if (model.is_empty() and entry.get("model","") != "") or (runtime.is_empty() and entry.get("runtime","") != ""):
            continue
        var pool: Variant = entry.get("characters")
        if not pool is Array: continue
        var characters: Array[String] = []
        for value: Variant in pool:
            # Keep the existing save and rig ID for Nooked.
            var kind: Variant = "bramble" if value is String and value == "nooked" else value
            if CHARACTERS.has(kind) and not kind in characters: characters.append(kind)
        if characters.is_empty(): continue
        var rule := {"app":entry.app,"model":model,"runtime":runtime,"characters":characters}
        var id := key(rule)
        if seen.has(id): continue
        seen[id] = true
        result.append(rule)
    return result


static func target(work) -> Dictionary:
    return {"app":work.agent_kind,
        "model":work.model_id,"runtime":Appearance.harness_id(work.harness)}


static func match_rule(rules: Array[Dictionary], worker: Dictionary) -> Dictionary:
    var best := {}
    var rank := -1
    for rule: Dictionary in rules:
        if rule.app != worker.app or (rule.model and rule.model != worker.model) or (rule.runtime and rule.runtime != worker.runtime):
            continue
        var specificity := 2 * int(not rule.model.is_empty()) + int(not rule.runtime.is_empty())
        if specificity > rank:
            rank = specificity
            best = rule
    return best


static func choose(rule: Dictionary, id: Array, visitors: Array) -> String:
    var unused: Array = rule.characters.duplicate()
    for visitor in visitors:
        if visitor.character_rule == id: unused.erase(visitor.model)
    return (rule.characters if unused.is_empty() else unused).pick_random()
