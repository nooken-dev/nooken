extends RefCounted
## The Table service accepts literal text or tab-separated clipboard cells.

const Sheet := preload("res://features/table/sheet.gd")
const TAB := 9
const LF := 10
const CR := 13
const QUOTE := 34
const LIMIT := 8 * 1024 * 1024


static func decode(value: Variant) -> Dictionary:
    if not value is String: return {"error":"This table contains an invalid value."}
    var bytes: PackedByteArray = value.to_utf8_buffer()
    if bytes.size() > LIMIT: return {"error":"This table is larger than 8 MiB."}
    if bytes.has(0): return {"error":"This table contains an invalid value."}
    if not (value.contains("\t") or value.contains("\r") or value.contains("\n")):
        if bytes.size() > Sheet.MAX_FIELD: return {"error":Sheet.FIELD_LIMIT}
        return {"rows":[[value]]}
    var rows: Array = []
    var row: Array = []
    var width := 0
    var cursor := 0
    while true:
        var start := cursor
        var quoted := cursor < bytes.size() and bytes[cursor] == QUOTE
        if quoted:
            cursor += 1
            while cursor < bytes.size():
                if bytes[cursor] != QUOTE:
                    cursor += 1
                elif cursor + 1 < bytes.size() and bytes[cursor + 1] == QUOTE:
                    cursor += 2
                else:
                    break
            if cursor == bytes.size(): return _bad_quotes(rows.size() + 1)
        else:
            while cursor < bytes.size() and bytes[cursor] not in [TAB, LF, CR]: cursor += 1
        var field := bytes.slice(start + (1 if quoted else 0), cursor).get_string_from_utf8()
        if quoted:
            field = field.replace('""', '"')
            cursor += 1
        if field.to_utf8_buffer().size() > Sheet.MAX_FIELD: return {"error":Sheet.FIELD_LIMIT}
        row.append(field)
        if row.size() > Sheet.MAX_COLS: return {"error":Sheet.LIMIT}
        if cursor < bytes.size() and bytes[cursor] == TAB:
            cursor += 1
            continue
        if cursor < bytes.size():
            if bytes[cursor] not in [LF, CR]: return _bad_quotes(rows.size() + 1)
            if bytes[cursor] == CR and cursor + 1 < bytes.size() and bytes[cursor + 1] == LF: cursor += 1
            cursor += 1
        rows.append(row)
        width = maxi(width, row.size())
        if rows.size() > Sheet.MAX_ROWS or width * rows.size() > Sheet.MAX_CELLS: return {"error":Sheet.LIMIT}
        if cursor == bytes.size(): break
        row = []
    return {"rows":rows}


static func _bad_quotes(row: int) -> Dictionary:
    return {"error":"Check the quotes in row %d. Open the text to correct this table." % row}
