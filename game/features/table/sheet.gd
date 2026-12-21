extends RefCounted
## A session owns one table. Row arrays become immutable once published.
## Snapshots share unchanged rows, even when the player sorts or pastes.
const MAX_ROWS := 50000
const MAX_COLS := 512
const MAX_CELLS := 250000
const MAX_FIELD := 256 * 1024
const LIMIT := "Tables supports 50,000 rows, 512 columns and 250,000 cells per file."
const FIELD_LIMIT := "A cell can hold up to 256 KiB of text."

var id: String
var asset: String
var filename: String
var digest: String
var style: Dictionary
var rows: Array = []
var origins := PackedInt32Array()
var source_positions: Dictionary = {}
var next_id := 0
var width := 1
var header := false
var anchor := Vector2i.ZERO
var cursor := Vector2i.ZERO
var scroll := Vector2.ZERO
var sizes: Dictionary = {}
var query := ""
var matches := PackedInt32Array()
var undo_stack: Array = []
var redo_stack: Array = []
var next_rev := 1
var revision := 0
var saved := 0
var pending := ""
var drafting := false
var draft := ""
var conflict := false
var message := ""
var sort_col := -1
var ascending := true

func load_data(o: Dictionary, data: Dictionary) -> void:
    id = o.id
    asset = o.asset
    filename = data.name
    digest = data.hash
    style = data.style
    rows = data.rows
    origins.resize(rows.size())
    next_id = rows.size()
    for i in rows.size():
        origins[i] = i
        width = maxi(width, rows[i].size())
    header = rows.size() > 1 and rows[0].size() > 1
    for value: String in rows[0]:
        if value.strip_edges().is_valid_float():
            header = false

func dirty() -> bool:
    return drafting or saved != revision or not pending.is_empty()

func bounds() -> Vector2i:
    # Blank cells are navigable without changing the file's dimensions.
    return Vector2i(mini(MAX_COLS, maxi(10, width + 1)), mini(MAX_ROWS, maxi(26, rows.size() + 1)))

func first() -> Vector2i:
    return anchor.min(cursor)

func last() -> Vector2i:
    return anchor.max(cursor)

func select(cell: Vector2i, extend := false) -> void:
    cursor = cell.clamp(Vector2i.ZERO, bounds() - Vector2i.ONE)
    if not extend:
        anchor = cursor

func all() -> void:
    anchor = Vector2i.ZERO
    cursor = Vector2i(width - 1, rows.size() - 1)

func value(x: int, y: int) -> String:
    if y < rows.size() and y >= 0 and x >= 0 and x < rows[y].size():
        return rows[y][x]
    return ""

func active() -> String:
    return value(cursor.x, cursor.y)

static func letter(index: int) -> String:
    var text := ""
    while index >= 0:
        text = String.chr(65 + index % 26) + text
        index = index / 26 - 1
    return text

static func label(cell: Vector2i) -> String:
    return letter(cell.x) + str(cell.y + 1)

func address() -> String:
    if anchor == cursor:
        return label(cursor)
    return label(first()) + ":" + label(last())

func locate(text: String) -> bool:
    var token := text.strip_edges().to_upper()
    var col := 0
    var i := 0
    while i < token.length() and token.unicode_at(i) >= 65 and token.unicode_at(i) <= 90:
        col = col * 26 + token.unicode_at(i) - 64
        if col > MAX_COLS:
            return false
        i += 1
    var row := token.substr(i)
    if col == 0 or not row.is_valid_int() or int(row) < 1 or int(row) > bounds().y or col > bounds().x:
        return false
    select(Vector2i(col - 1, int(row) - 1))
    return true

func _snapshot(weight := 0) -> Dictionary:
    return {"rows": rows, "origins": origins, "width": width, "anchor": anchor, "cursor": cursor,
        "revision": revision, "weight": weight, "sort_col": sort_col, "ascending": ascending}

func _replace(changed: Array, ids: PackedInt32Array, columns: int, weight: int) -> void:
    var cost := weight + rows.size() * 28
    undo_stack.append(_snapshot(cost))
    var total := 0
    for entry in undo_stack:
        total += entry.weight
    while undo_stack.size() > 1 and (total > 16 * 1024 * 1024 or undo_stack.size() > 50):
        total -= undo_stack.pop_front().weight
    redo_stack.clear()
    revision = next_rev
    next_rev += 1
    sort_col = -1
    width = columns
    rows = changed
    origins = ids
    find(query)

func history(forward: bool) -> void:
    var source := redo_stack if forward else undo_stack
    var target := undo_stack if forward else redo_stack
    if source.is_empty():
        return
    var entry: Dictionary = source.pop_back()
    target.append(_snapshot(entry.weight))
    rows = entry.rows
    origins = entry.origins
    width = entry.width
    anchor = entry.anchor
    cursor = entry.cursor
    revision = entry.revision
    sort_col = entry.sort_col
    ascending = entry.ascending
    find(query)

static func _check(cols: int, height: int) -> String:
    if cols > MAX_COLS or height > MAX_ROWS or cols * height > MAX_CELLS:
        return LIMIT
    return ""

static func _empty(count: int) -> Array:
    var data := []
    data.resize(count)
    data.fill("")
    return data

func put(start: Vector2i, block: Array, select_block := true) -> String:
    if block.is_empty() or start.x < 0 or start.y < 0:
        return ""
    var extent := 1
    for line: Array in block:
        extent = maxi(extent, line.size())
    var columns := maxi(width, start.x + extent)
    var height := maxi(rows.size(), start.y + block.size())
    var issue := _check(columns, height)
    if issue:
        return issue
    var changed := rows.duplicate()
    var ids := origins.duplicate() if height > rows.size() else origins
    var cost := 0
    while changed.size() < height:
        changed.append([""])
        ids.append(next_id)
        next_id += 1
        cost += 32
    for j in block.size():
        var y := start.y + j
        var incoming: Array = block[j]
        var row: Array = changed[y].duplicate()
        var touched := false
        for i in incoming.size():
            var x := start.x + i
            var text: String = incoming[i]
            if text.length() > MAX_FIELD or text.to_utf8_buffer().size() > MAX_FIELD:
                return FIELD_LIMIT
            if x < row.size() and row[x] == text:
                continue
            while row.size() <= x:
                row.append("")
            cost += (text.length() + row[x].length()) * 4 + 32
            row[x] = text
            touched = true
        if touched:
            cost += row.size() * 24
            changed[y] = row
    if cost:
        _replace(changed, ids, columns, cost)
    if select_block:
        cursor = start
        anchor = start + Vector2i(extent - 1, block.size() - 1)
    return ""

func clear_cells() -> void:
    var a := first()
    var b := last()
    var changed := rows.duplicate()
    var cost := 0
    for y in range(a.y, mini(b.y + 1, rows.size())):
        var row: Array = rows[y].duplicate()
        for x in range(a.x, mini(b.x + 1, row.size())):
            if not row[x].is_empty():
                cost += row[x].length() * 4 + 32
                row[x] = ""
        changed[y] = row
    if cost:
        _replace(changed, origins, width, cost)

func append_row() -> String:
    return put(Vector2i(0, rows.size()), [_empty(width)], false)

func append_column() -> String:
    var issue := _check(width + 1, rows.size())
    if issue:
        return issue
    var changed := []
    for r in rows:
        var row: Array = r.duplicate()
        while row.size() <= width:
            row.append("")
        changed.append(row)
    _replace(changed, origins, width + 1, rows.size() * (width + 1) * 24)
    return ""

func sort_records(increasing: bool) -> void:
    var col := cursor.x
    var fixed := 1 if header else 0
    if col >= width or rows.size() - fixed < 2:
        return
    apply_order(order_rows(rows, origins, col, fixed, increasing), col, increasing)

# Sort a snapshot off the main thread. Editors replace complete rows, so a
# new edit can safely coexist with this immutable view of the previous grid.
static func order_rows(records: Array, origin_ids: PackedInt32Array, col: int, fixed: int, increasing: bool) -> Dictionary:
    var keys := []
    for y in range(fixed, records.size()):
        var row: Array = records[y]
        var s: String = row[col].strip_edges() if col < row.size() else ""
        var number := s.is_valid_float() and is_finite(float(s))
        keys.append([y, s, number, float(s) if number else 0.0])
    keys.sort_custom(func(a, b):
        if a[1].is_empty() != b[1].is_empty():
            return b[1].is_empty()
        var order: int
        if a[2] != b[2]:
            order = -1 if a[2] else 1
        elif a[2]:
            order = signf(a[3] - b[3])
        else:
            order = a[1].naturalnocasecmp_to(b[1])
        if order == 0:
            return a[0] < b[0]
        return order < 0 if increasing else order > 0)
    var sorted := records.slice(0, fixed)
    var ids := origin_ids.slice(0, fixed)
    var moved := false
    for key in keys:
        if sorted.size() != key[0]:
            moved = true
        sorted.append(records[key[0]])
        ids.append(origin_ids[key[0]])
    return {"rows": sorted, "ids": ids, "moved": moved}

func apply_order(order: Dictionary, col: int, increasing: bool) -> void:
    if order.moved:
        _replace(order.rows, order.ids, width, 0)
    sort_col = col
    ascending = increasing

func find(term: String) -> void:
    query = term
    matches.clear()
    if term.is_empty():
        return
    for y in rows.size():
        var row: Array = rows[y]
        for x in row.size():
            if row[x].containsn(term):
                matches.append(y * MAX_COLS + x)

func match_number() -> int:
    var at := cursor.y * MAX_COLS + cursor.x
    var index := matches.bsearch(at)
    return index + 1 if index < matches.size() and matches[index] == at else 0

func step_match(step: int) -> void:
    if matches.is_empty():
        return
    var at := cursor.y * MAX_COLS + cursor.x
    var index := matches.bsearch(at, step <= 0)
    if step < 0:
        index -= 1
    var key := matches[posmod(index, matches.size())]
    select(Vector2i(key % MAX_COLS, key / MAX_COLS))

func clipboard_text() -> String:
    var a := first()
    var b := last()
    if a == b and not active().contains("\n") and not active().contains("\r") and not active().contains("\t"):
        return active()
    var lines := PackedStringArray()
    for y in range(a.y, b.y + 1):
        var cells := PackedStringArray()
        for x in range(a.x, b.x + 1):
            var field := value(x, y)
            var empty_line := a.x == b.x and y == b.y and field.is_empty()
            if field.contains("\t") or field.contains("\n") or field.contains("\r") or field.contains('"') or empty_line:
                field = '"' + field.replace('"', '""') + '"'
            cells.append(field)
        lines.append("\t".join(cells))
    return "\r\n".join(lines)

func save_args(duplicate_file: bool) -> Dictionary:
    var mapping := PackedInt32Array()
    for id_value in origins:
        if source_positions.is_empty():
            mapping.append(id_value)
        else:
            mapping.append(source_positions.get(id_value, -1))
    return {"action": "duplicate" if duplicate_file else "save", "asset": asset,
        "hash": digest, "style": style, "rows": rows, "origins": Array(mapping)}

func mark_saved(data: Dictionary, version: int, order: PackedInt32Array) -> void:
    digest = data.hash
    saved = version
    source_positions.clear()
    for i in order.size():
        source_positions[order[i]] = i
    conflict = false
    message = ""
