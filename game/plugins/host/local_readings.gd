extends RefCounted
## Bounded, read-only groups for data supplied by local services.
const U := preload("res://ui/paint.gd")


static func facts(parent: Control, source: Variant, prominent := false) -> void:
    if not source is Array or source.is_empty(): return
    var items: Array = source.slice(0, 6).filter(func(item): return item is Dictionary)
    if items.is_empty(): return
    var count := items.size()
    var grid := U.grid(parent, mini(count, 3), U.MD)
    grid.name = "PluginWindowFacts"
    for item: Dictionary in items:
        var cell := U.stretch(U.col(grid, U.XXS))
        U.trim(U.txt(cell, words(item.get("label"), 40), U.CAPTION, U.SOFT))
        var value := words(item.get("value"), 60)
        var text := U.trim(U.txt(cell, value if value else "—", U.BODY if prominent else U.SMALL, U.INK if value else U.SOFT))
        U.interface_text(text)
        text.tooltip_text = value
    var fit := func():
        var available := floori((grid.size.x + U.px(U.MD)) / (U.px(U.TILE_MD) + U.px(U.MD)))
        var columns := clampi(available, 1, mini(count, 3))
        if count % columns: columns = 2 if count % 2 == 0 else 1
        grid.columns = columns
    grid.resized.connect(fit)
    U.watch_palette(grid, fit)


static func table(parent: Control, block: Dictionary) -> void:
    var columns: Variant = block.get("columns")
    var rows: Variant = block.get("rows")
    if not columns is Array or not rows is Array or columns.is_empty(): return
    var headings: Array = columns.slice(0, 4).filter(func(column): return column is Dictionary)
    if headings.is_empty(): return
    var section := U.col(parent, U.SM)
    var title := words(block.get("title"), 60)
    if title: U.wrap(U.txt(section, title, U.LEAD, U.PINE, U.HEAVY))
    var sheet := U.sheet(section, U.WHITE, U.R_CARD, U.SM, U.SM)
    var body := U.col(sheet, U.XXS)
    var head := U.grid(U.pad(body, U.MD, U.XS), headings.size(), U.SM)
    for column: Dictionary in headings:
        _heading(head, column)
    var grids: Array[GridContainer] = []
    var captions: Array[Label] = []
    for row: Variant in rows.slice(0, 10):
        if not row is Dictionary or not row.get("cells") is Array: continue
        var active: bool = row.get("active") == true
        var line := U.sheet(body, U.MINT if active else U.CLEAR, U.R_SMALL, U.MD, U.SNUG)
        var grid := U.grid(line, headings.size(), U.SM)
        grids.append(grid)
        for index in headings.size():
            var column: Dictionary = headings[index]
            var cell := U.stretch(U.col(grid, U.XXS, BoxContainer.ALIGNMENT_CENTER))
            captions.append(_heading(cell, column))
            var value: Variant = row.cells[index] if index < row.cells.size() else null
            _cell(cell, value, column.get("numeric") == true, index == 0)
    var fit := func():
        var narrow := sheet.size.x < U.px(U.NORMAL) * headings.size()
        head.get_parent().visible = not narrow
        for caption: Label in captions: caption.visible = narrow
        for grid: GridContainer in grids:
            grid.columns = mini(headings.size(), 2) if narrow else headings.size()
    sheet.resized.connect(fit)
    U.watch_palette(sheet, fit)
    fit.call()


static func _heading(parent: Control, column: Dictionary) -> Label:
    var align := HORIZONTAL_ALIGNMENT_RIGHT if column.get("numeric") == true else HORIZONTAL_ALIGNMENT_LEFT
    return U.trim(U.txt(parent, words(column.get("label"), 40), U.CAPTION, U.SOFT, U.STRONG, align))


static func _cell(parent: Control, value: Variant, numeric: bool, first: bool) -> void:
    var entry: Dictionary = value if value is Dictionary else {}
    var text := words(entry.get("text", value), 60)
    var color := words(entry.get("color"), 9)
    var badge := words(entry.get("badge"), 24)
    var row := U.row(parent, U.SM)
    if color.begins_with("#") and Color.html_is_valid(color):
        var swatch := U.panel(row, U.CLEAR, U.R_CHIP)
        swatch.add_theme_stylebox_override("panel", U.plate(Color(color), U.R_CHIP, 0, 0, 0, U.CARD_OUTLINE, U.RULE))
        U.min_width(swatch, U.ICON_SM)
        U.min_height(swatch, U.ICON_SM)
        swatch.size_flags_vertical = U.MID
    var label := U.trim(U.txt(row, text if text else "—", U.SMALL, U.INK if text else U.SOFT,
        U.HEAVY if first else U.STRONG, HORIZONTAL_ALIGNMENT_RIGHT if numeric else HORIZONTAL_ALIGNMENT_LEFT))
    label.tooltip_text = text
    if numeric: U.interface_text(label)
    if badge:
        var mark := U.trim(U.txt(row, badge, U.CAPTION, U.PINE, U.HEAVY))
        mark.tooltip_text = badge


static func words(value: Variant, limit: int) -> String:
    return value.strip_escapes().left(limit) if value is String else ""
