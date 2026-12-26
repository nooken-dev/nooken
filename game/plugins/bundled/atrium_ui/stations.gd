extends RefCounted
## The Atrium stations Nooken can show, and how to read Gideon's snapshot for each.
## Everything here only reads. There is no write path: no complete, reopen, assign or timer.

const LIST := [
	{"id": "today", "key": "today", "name": "Morning briefing", "title": "Today", "glyph": "sun",
		"verb": "Today's plan", "empty": "Nothing planned for today."},
	{"id": "needs", "key": "needs", "name": "Needs you", "title": "Needs", "glyph": "bell",
		"verb": "What is waiting on you", "empty": "Nothing is waiting on you."},
	{"id": "documents", "key": "documents", "name": "Document archive", "title": "Documents", "glyph": "folder",
		"verb": "Kept documents", "empty": "No documents kept yet."},
	{"id": "skills", "key": "skills", "name": "Skills library", "title": "Skills", "glyph": "library",
		"verb": "Skills the agents can use", "empty": "No skills yet."},
	{"id": "agents", "key": "agents", "name": "Agent desk", "title": "Agents", "glyph": "agent",
		"verb": "Agents and their computers", "empty": "No agents are set up."},
]
const TITLE_KEYS := ["title", "name", "label", "subject", "summary", "text", "file", "filename", "id"]
const DETAIL_KEYS := ["company", "project", "status", "state", "kind", "type", "agent", "owner", "due", "when", "model"]
const NESTED_KEYS := ["items", "tasks", "picks", "list", "entries", "rows", "records"]


static func find(id: String) -> Dictionary:
	for s: Dictionary in LIST:
		if s.id == id: return s
	return {}


## A feed is any object with snapshot() and a changed signal.
static func is_feed(value: Variant) -> bool:
	return value is Object and is_instance_valid(value) and value.has_method("snapshot")


static func online(snapshot: Dictionary) -> bool:
	if snapshot.is_empty(): return false
	if snapshot.get("online", true) == false: return false
	for s: Dictionary in LIST:
		if snapshot.has(s.key): return true
	return false


static func _row(value: Variant) -> Dictionary:
	if value is Dictionary: return value
	if value == null: return {}
	return {"title": str(value)}


## The rows a station shows, from its snapshot value: a list, a list inside a record, or a record of records.
static func items(snapshot: Dictionary, station: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var value: Variant = snapshot.get(station.get("key", ""), [])
	if value is Dictionary:
		var found := false
		for key in NESTED_KEYS:
			if value.get(key) is Array:
				value = value[key]
				found = true
				break
		if not found:
			var records: Array = value.values().filter(func(v: Variant) -> bool: return v is Dictionary)
			value = records if records.size() == value.size() and records.size() > 0 else [value]
	if value is Array:
		for v: Variant in value:
			var row := _row(v)
			if not row.is_empty(): out.append(row)
	return out


static func text(value: Variant) -> String:
	if value is String or value is StringName: return str(value).strip_edges()
	if value is int or value is float: return str(value)
	if value is bool: return "Yes" if value else "No"
	return ""


static func title(row: Dictionary) -> String:
	for key in TITLE_KEYS:
		var words := text(row.get(key))
		if words: return words
	return "Untitled"


static func status(row: Dictionary) -> String:
	return text(row.get("status", row.get("state", "")))


static func detail(row: Dictionary) -> String:
	var parts: PackedStringArray = []
	var head := title(row)
	for key in DETAIL_KEYS:
		if key in ["status", "state"]: continue
		var words := text(row.get(key))
		if words and words != head: parts.append(words)
		if parts.size() >= 3: break
	return "  ·  ".join(parts)


static func matches(row: Dictionary, query: String) -> bool:
	var words := query.strip_edges().to_lower()
	if not words: return true
	return words in (title(row) + " " + detail(row) + " " + status(row)).to_lower()


## Every field a row carries, in a readable order, for the read-only detail view.
static func fields(row: Dictionary) -> Array[Array]:
	var out: Array[Array] = []
	var keys: Array = row.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool:
		var ia := DETAIL_KEYS.find(str(a))
		var ib := DETAIL_KEYS.find(str(b))
		if ia < 0: ia = 99
		if ib < 0: ib = 99
		return ia < ib if ia != ib else str(a) < str(b))
	for key: Variant in keys:
		var value: Variant = row[key]
		var words := text(value)
		if value is Array: words = "%d items" % value.size()
		elif value is Dictionary: words = "%d fields" % value.size()
		if not words or str(key) in ["title", "name"]: continue
		out.append([str(key).capitalize(), words])
	return out


static func updated(snapshot: Dictionary, now := -1.) -> String:
	var value: Variant = snapshot.get("updated", null)
	if value == null: return ""
	var at := -1.
	if value is int or value is float: at = float(value)
	elif value is String and value:
		at = Time.get_unix_time_from_datetime_string(value) if "T" in value or "-" in value else value.to_float()
	if at <= 0.: return ""
	if at > 1e12: at /= 1000.
	if now < 0.: now = Time.get_unix_time_from_system()
	var ago := now - at
	if ago < 60.: return "Updated just now"
	if ago < 3600.: return "Updated %d min ago" % int(ago / 60.)
	if ago < 86400.: return "Updated %d h ago" % int(ago / 3600.)
	return "Updated " + Time.get_datetime_string_from_unix_time(int(at)).replace("T", " ").left(16)
