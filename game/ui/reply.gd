extends RefCounted
## Render a completed turn. The host keeps the outer card, conversation
## scroller, original Markdown and whole-reply actions. Streaming stays plain.
const U=preload("res://ui/paint.gd")
const M=preload("res://ui/reply/markdown.gd")
const Code=preload("res://ui/reply/code.gd")
static var _mono:SystemFont
static var _italic:Dictionary={}

# Pass a clipboard callback in isolated QA to avoid changing the OS clipboard.
static func render(parent:Control,app,text:String,compact:bool=false,copy:Callable=Callable()):
    if not text:return
    var body=U.col(parent,U.SM if compact else U.GAP)
    U.stretch(body)
    var size := U.SMALL if compact else U.BODY
    var link=_link.bind(app,compact)
    # Keep adjacent headings, list rows and paragraphs in one selectable
    # surface. A conversation can contain dozens of these cards.
    var prose:RichTextLabel
    for block in M.blocks(text):
        if block.kind in ["body","title","item"]:
            if not prose:
                prose=_label(body,size)
                U.separation(prose, U.XS if compact else U.SNUG, &"paragraph_separation")
                prose.add_theme_constant_override("table_v_separation",0)
                prose.add_theme_constant_override("table_h_separation",0)
            else:prose.newline()
            match block.kind:
                "body":_append(prose,block.text,size,link)
                "item":_item(prose,block,size,link)
                "title":
                    var steps := [size,U.HEADING,U.LEAD,U.BODY,size,size,size]
                    _append(prose,block.text,steps[block.level],link,true)
            continue
        prose=null
        match block.kind:
            "plain":
                _label(body,size).add_text(block.text)
            "rule":
                U.sheet(body,&"reply.render_panel",U.R_TRACK,0,U.HAIR)
            "quote":
                var quote=U.sheet(body,&"reply.render_panel_2",U.R_SMALL,U.MD,U.SM)
                var style=quote.get_theme_stylebox("panel")
                U.bind_color(style,^"border_color",&"reply.render_border","border")
                U.bind_appearance(style,^"border_width_left",U.px.bind(U.XS))
                _append(_label(quote,size,U.DARK),block.text,size,link)
            "table":
                _table(body,link,block,compact)
            "code":
                var copy_code=copy if copy.is_valid() else _copy.bind(app)
                var label=_label(null,U.CAPTION if compact else U.SMALL,U.WHITE)
                label.add_theme_font_override("normal_font",_mono_font())
                Code.render(body,block.language,block.text,compact,label,copy_code)

static func _mono_font()->SystemFont:
    if not _mono:
        _mono=SystemFont.new()
        _mono.font_names=PackedStringArray(["Cascadia Mono","Consolas","Courier New","DejaVu Sans Mono"])
        _mono.fallbacks=[U.font(U.REGULAR)]
    return _mono

static func _slant(weight:int)->Font:
    if not _italic.has(weight):
        var font=U.font(weight).duplicate()
        font.variation_transform=Transform2D(Vector2(1,.185),Vector2.DOWN,Vector2.ZERO)
        _italic[weight]=font
    return _italic[weight]

static func _label(parent:Control,px:StringName,ink:=U.INK)->RichTextLabel:
    var label=RichTextLabel.new()
    label.bbcode_enabled=false
    label.resource_access_flags=0
    label.fit_content=true
    label.scroll_active=false
    label.selection_enabled=true
    label.context_menu_enabled=true
    label.mouse_filter=Control.MOUSE_FILTER_PASS
    label.focus_mode=Control.FOCUS_CLICK
    label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    label.begin_bulk_theme_override()
    label.add_theme_font_override("normal_font",U.font(U.REGULAR))
    U.type_size(label, px, &"normal_font_size")
    U.font_color(label,ink,&"default_color")
    U.bind_color(label,^"theme_override_colors/selection_color",&"reply.label_paint")
    U.separation(label, U.XXS, &"line_separation")
    label.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
    label.end_bulk_theme_override()
    U.stretch(U.attach(parent,label))
    return label

static func _append(label:RichTextLabel,source:String,px:StringName,link:Callable,heading:=false):
    if heading:
        label.push_font(U.font(U.HEAVY),U.px(px))
        label.push_color(U.foreground(U.DARK))
    var linked:=false
    for part in M.spans(source):
        if not part.flags and not part.url:
            label.add_text(part.text)
            continue
        label.push_context()
        if part.flags&M.CODE:
            label.push_font(_mono_font(),U.px(U.CAPTION if px==U.SMALL else U.SMALL))
            label.push_bgcolor(U.background(&"reply.append_background"))
            label.push_color(U.foreground(U.DARK))
        elif part.flags&M.ITALIC:
            label.push_font(_slant(U.metric(U.HEAVY if heading or part.flags&M.BOLD else U.REGULAR)),U.px(px))
        elif part.flags&M.BOLD:
            label.push_font(U.font(U.HEAVY),U.px(px))
        if part.flags&M.STRIKE:label.push_strikethrough()
        if part.url:
            linked=true
            var tip:String=part.url if part.url.length()<=100 else part.url.left(99)+"…"
            label.push_meta(part.url,RichTextLabel.META_UNDERLINE_ALWAYS,tip)
            label.push_color(U.foreground(U.PINE))
        label.add_text(part.text)
        label.pop_context()
    if heading:
        label.pop()
        label.pop()
    if linked and not label.meta_clicked.is_connected(link):label.meta_clicked.connect(link)

static func _item(label:RichTextLabel,block:Dictionary,px:StringName,link:Callable):
    label.push_table(2)
    label.set_table_column_expand(1,true,1,false)
    label.push_cell()
    label.set_cell_border_color(U.color(U.CLEAR))
    label.set_cell_row_background_color(U.color(U.CLEAR),U.color(U.CLEAR))
    var marker=block.marker+" "
    var width=U.font(U.HEAVY).get_string_size(marker,HORIZONTAL_ALIGNMENT_LEFT,-1,U.px(px)).x
    label.set_cell_padding(Rect2(U.px(U.XS)+block.indent*U.px(U.SNUG),0,maxf(U.px(px)-width,U.px(U.XS)),0))
    label.push_font(U.font(U.HEAVY),U.px(px))
    label.push_color(U.foreground(U.PINE))
    label.add_text(marker)
    label.pop()
    label.pop()
    label.pop()
    label.push_cell()
    label.set_cell_border_color(U.color(U.CLEAR))
    label.set_cell_row_background_color(U.color(U.CLEAR),U.color(U.CLEAR))
    _append(label,block.text,px,link)
    label.pop()
    label.pop()

static func _table(parent:Control,link:Callable,block:Dictionary,compact:bool):
    # Keep the enclosing conversation anchored. Only a genuinely wide table
    # gets its own horizontal scroller. A cell can wrap even a single long ID.
    var scroller=U.scroll(parent,0,true)
    scroller.size_flags_vertical=Control.SIZE_FILL
    var columns=block.align.size()
    var px := U.CAPTION if compact else U.SMALL
    var label=_label(scroller,px)
    label.custom_minimum_size.x=(88 if compact else 95)*columns
    U.separation(label, U.HAIR, &"table_h_separation")
    U.separation(label, U.HAIR, &"table_v_separation")
    label.push_table(columns)
    for i in columns:label.set_table_column_expand(i,true,1,false)
    for y in block.rows.size():
        var tint=U.background(U.SEA if y==0 else (&"reply.table_background" if y%2 else &"reply.table_background_2"))
        for x in columns:
            label.push_cell()
            label.set_cell_row_background_color(tint,tint)
            label.set_cell_border_color(U.background(U.WHITE))
            var pad := U.px(U.SM if compact else U.GAP)
            label.set_cell_padding(Rect2(pad,U.px(U.SNUG),pad,U.px(U.SNUG)))
            label.push_paragraph(block.align[x])
            _append(label,block.rows[y][x],px,link,y==0)
            label.pop()
            label.pop()
    label.pop()
    # Only round the outer corners, preserving the native table's cell hit
    # testing, text selection, column alignment and variable row heights.
    var rim=U.panel(label,U.CLEAR,U.R_CARD)
    var style=U.plate(U.CLEAR,U.R_CARD,0,0,0,U.WHITE,U.GAP)
    style.set_expand_margin_all(U.px(U.GAP))
    style.draw_center=false
    rim.add_theme_stylebox_override("panel",style)
    U.fill(rim)

static func _link(meta:Variant,app,compact:bool):
    if not meta is String or not is_instance_valid(app):return
    var url=M.http(meta)
    if not url:return
    var params={"url":url}
    if compact:params.companion=true
    app.open("browser",params)

static func _copy(text:String,app):
    DisplayServer.clipboard_set(text)
    if is_instance_valid(app):app.toast("Code copied","copy")
