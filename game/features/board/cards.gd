extends RefCounted
## A board holds references and annotations in its work corner. It never
## relocates island items, duplicates assets or fetches a pinned URL.
const SIZE := Vector2(1056, 660)
const PAPER := Vector2(184, 136)
const MARGIN := Vector2(11, 12)
const ACROSS := 5
const DOWN := 4
const PER_PAGE := ACROSS * DOWN
# Loose ideas gather around the middle first. Tidy uses the same safe areas
# in ordinary reading order and straightens the offsets.
const SPOTS := [6, 8, 2, 12, 0, 10, 4, 14, 17, 1, 3, 11, 13, 5, 7, 9, 15, 16, 18, 19]
const MAX_SHEETS := 10
const MAX_CARDS := PER_PAGE * MAX_SHEETS
const MAX_TEXT := 8000
const MAX_QUOTE := 6000
const HUES := [Color("ffeda2"), Color("ffd1b1"), Color("c5efd0"), Color("bde7f5"), Color("e8d9ff"), Color("fffdf2")]
const HUE_NAMES := ["Butter", "Apricot", "Mint", "Sky", "Lilac", "Cream"]
const CONNECT := "Select a second card to join them. Repeat to remove the thread."

static func empty() -> Dictionary:
    return {"version": 1, "page": 0, "cards": [], "threads": []}

static func read(db, project: String) -> Dictionary:
    var data: Variant = db.projects.get(project, {}).get("board")
    if not data is Dictionary or not data.get("cards") is Array or not data.get("threads") is Array:
        return empty()
    return data

static func find(data: Dictionary, uid: String) -> Dictionary:
    if not uid:
        return {}
    for card in data.cards:
        if card.uid == uid:
            return card
    return {}

static func pages(data: Dictionary) -> int:
    var total := 1
    for card in data.cards:
        total = maxi(total, int(card.page) + 1)
    return total

static func visible(data: Dictionary, page: int) -> Array:
    var items := []
    for card in data.cards:
        if int(card.page) == page:
            items.append(card)
    return items

static func point(card: Dictionary) -> Vector2:
    return Vector2(card.x, card.y)

static func within(pos: Vector2) -> Vector2:
    return pos.round().clamp(MARGIN, SIZE - PAPER - MARGIN)

static func grid(slot: int) -> Vector2:
    var cell := SIZE / Vector2(ACROSS, DOWN)
    return within((Vector2(slot % ACROSS, slot / ACROSS) + Vector2(0.5, 0.5)) * cell - PAPER * 0.5)

static func next_page(data: Dictionary) -> int:
    for offset in MAX_SHEETS:
        var index := posmod(int(data.page) + offset, MAX_SHEETS)
        if visible(data, index).size() < PER_PAGE:
            return index
    return -1

static func place(data: Dictionary, card: Dictionary, page: int) -> void:
    var current := visible(data, page)
    var best := -1.0
    var selected := grid(0)
    for i in SPOTS:
        var nudge := Vector2(posmod(i * 8 + 5, 17) - 8, posmod(i * 7 + 4, 19) - 9)
        var point_here := within(grid(i) + nudge)
        var clearance := 1.0
        for other in current:
            var distance := (point(other) - point_here).abs() / PAPER
            clearance = minf(clearance, maxf(distance.x, distance.y))
        if clearance > best:
            best = clearance
            selected = point_here
            if best == 1.0:
                break
    card.page = page
    card.x = selected.x
    card.y = selected.y
    data.page = page
    data.cards.append(card)

static func move_to(data: Dictionary, uid: String, destination: Vector2) -> void:
    var card := find(data, uid)
    if card.is_empty():
        return
    data.cards.erase(card)
    var pos := within(destination)
    card.x = pos.x
    card.y = pos.y
    data.cards.append(card)

static func tidy(data: Dictionary) -> void:
    var slot := 0
    for card in visible(data, int(data.page)):
        var here := grid(slot)
        card.x = here.x
        card.y = here.y
        slot += 1

static func remove(data: Dictionary, uid: String) -> void:
    var card := find(data, uid)
    if not card:
        return
    var page := int(card.page)
    data.cards.erase(card)
    data.threads = data.threads.filter(func(pair): return uid not in pair)
    if not visible(data, page):
        for other in data.cards:
            if other.page > page:
                other.page = int(other.page) - 1
    data.page = mini(int(data.page), pages(data) - 1)

static func connect_pair(data: Dictionary, first: String, second: String) -> void:
    if first == second:
        return
    var a := find(data, first)
    var b := find(data, second)
    if not a or not b or a.page != b.page:
        return
    for pair in data.threads:
        if first in pair and second in pair:
            data.threads.erase(pair)
            return
    data.threads.append([first, second])

static func url_ok(url: String) -> bool:
    if url.length() > 4096 or not (url.begins_with("https://") or url.begins_with("http://")):
        return false
    for i in url.length():
        var ch := url.unicode_at(i)
        if ch <= 32 or ch == 127 or ch in [34, 60, 62, 92]:
            return false
    var authority := host(url)
    if not authority or authority.contains("@") or authority.begins_with(":"):
        return false
    if authority.begins_with("["):
        var end := authority.find("]")
        if end < 2 or not authority.substr(1, end-1).is_valid_ip_address():
            return false
        authority = "v6" + authority.substr(end + 1)
    if authority.contains(":"):
        var port := authority.get_slice(":", 1)
        if authority.count(":") > 1 or not port.is_valid_int() or int(port) < 1 or int(port) > 65535:
            return false
    return true

static func bookmark_url_ok(url: String) -> bool:
    if not url_ok(url):
        return false
    var authority := host(url)
    if authority.contains("%") or authority.contains("..") or authority.begins_with("."):
        return false
    if authority.begins_with("["):
        var suffix := authority.substr(authority.find("]") + 1)
        return not suffix or suffix.begins_with(":")
    return not authority.contains("[") and not authority.contains("]")

static func host(url: String) -> String:
    return url.get_slice("://", 1).get_slice("/", 0).get_slice("?", 0).get_slice("#", 0)

static func headline(value: String) -> String:
    return value.replace("\r", " ").replace("\n", " ").replace("\t", " ").strip_edges().left(170)

static func title(db, card: Dictionary) -> String:
    if card.get("caption", ""):
        return card.caption
    if card.kind == "item" and db.lookup_item(card.item):
        return db.title(card.item)
    return card.title

static func address(db, card: Dictionary) -> String:
    if card.kind == "item":
        var item: Dictionary = db.lookup_item(card.item)
        if item:
            return item.get("url", "")
    return card.get("url", "")


static func search_text(db, card: Dictionary) -> String:
    var result := PackedStringArray([title(db, card), card.get("note", ""), card.get("quote", ""), address(db, card)])
    if card.kind == "item" and db.lookup_item(card.item):
        result.append(db.lookup_item(card.item).get("filename", ""))
        result.append(db.location(card.item))
    return " ".join(result).to_lower()

static func new_card(db, kind: String) -> Dictionary:
    return {"uid": db.native.uid(), "kind": kind, "title": "", "note": "", "hue": 0,
        "added": Time.get_datetime_string_from_system(true) + "Z"}

static func source_item(db, id: String) -> Dictionary:
    var item: Dictionary = db.objects.get(id, {})
    if not item or not (item.get("asset", "") or (item.kind == "link" and url_ok(item.get("url", "")))):
        return {}
    var card := new_card(db, "item")
    card.item = id
    card.title = headline(db.title(id))
    card.filename = item.get("filename", "")
    card.hue = 5
    if item.kind == "link":
        card.url = item.url
    return card

static func source_web(db, url: String, label: String, quote: String) -> Dictionary:
    url = url.strip_edges()
    if not url_ok(url):
        return {}
    var card := new_card(db, "web")
    card.url = url
    card.title = headline(label)
    if not card.title:
        card.title = host(url)
    card.quote = quote.strip_edges().left(MAX_QUOTE)
    card.hue = 3
    return card

static func _plain(value: String) -> String:
    var escaped := value.replace("\r\n", "\n").replace("\r", "\n")
    escaped = escaped.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    for token in ["\\", "*", "_", "[", "]", "#", "\u0060", "|"]:
        escaped = escaped.replace(token, "\\" + token)
    return escaped

static func _ordered(data: Dictionary) -> Array:
    var ordered: Array = data.cards.duplicate()
    ordered.sort_custom(func(a, b):
        if a.page != b.page:
            return a.page < b.page
        var ay := roundi(float(a.y) / 82.5)
        var by := roundi(float(b.y) / 82.5)
        if ay != by:
            return ay < by
        return a.x < b.x if a.x != b.x else a.uid < b.uid)
    return ordered

static func markdown(db, project: String, data: Dictionary) -> String:
    var lines := PackedStringArray(["# " + _plain(headline(db.projects[project].name)), ""])
    var numbers := {}
    var index := 0
    var page := -1
    for card in _ordered(data):
        index += 1
        if page != int(card.page):
            page = int(card.page)
            if pages(data) > 1:
                lines.append("## Sheet %d" % [page + 1])
                lines.append("")
        var heading := "%d. %s" % [index, _plain(headline(title(db, card)))]
        numbers[card.uid] = heading
        lines.append("### " + heading)
        lines.append("")
        if card.kind == "item":
            var item: Dictionary = db.lookup_item(card.item)
            var name: String = item.get("filename", card.get("filename", ""))
            var place: String = db.location(card.item) if item else "No longer on the island"
            lines.append("Island reference · " + (_plain(name) + " · " if name else "") + _plain(place))
            lines.append("")
        if card.get("quote", ""):
            for line in _plain(card.quote).split("\n"):
                lines.append("> " + line)
            lines.append("")
        var url := address(db, card)
        if url_ok(url):
            lines.append("Source · [%s](<%s>) · %s" % [_plain(host(url)), url, card.added])
            lines.append("")
        if card.note:
            lines.append(_plain(card.note))
            lines.append("")
    if data.threads:
        lines.append("## Connections")
        lines.append("")
        for pair in data.threads:
            if numbers.has(pair[0]) and numbers.has(pair[1]):
                lines.append("- " + numbers[pair[0]] + " ↔ " + numbers[pair[1]])
        lines.append("")
    return "\n".join(lines)

