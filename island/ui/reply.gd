extends RefCounted
## Render a completed turn. The host keeps the outer card, conversation
## scroller, original Markdown and whole-reply actions. Streaming stays plain.
const U=preload("res://ui/paint.gd")
const M=preload("res://reply/markdown.gd")
const Code=preload("res://reply/code.gd")
static var _mono:SystemFont
static var _italic:Dictionary={}

# Pass a clipboard callback in isolated QA to avoid changing the OS clipboard.
static func render(parent:Control,app,text:String,compact:bool=false,copy:Callable=Callable()):
    if not text:return
    var body=U.col(parent,8 if compact else 11)
    U.stretch(body)
    var size=16 if compact else 19
    var link=_link.bind(app,compact)
    # Keep adjacent headings, list rows and paragraphs in one selectable
    # surface. A conversation can contain dozens of these cards.
    var prose:RichTextLabel
    for block in M.blocks(text):
        if block.kind in ["body","title","item"]:
            if not prose:
                prose=_label(body,size)
                prose.add_theme_constant_override("paragraph_separation",4 if compact else 6)
                prose.add_theme_constant_override("table_v_separation",0)
                prose.add_theme_constant_override("table_h_separation",0)
            else:prose.newline()
            match block.kind:
                "body":_append(prose,block.text,size,link)
                "item":_item(prose,block,size,link)
                "title":
                    var extra=[0,7,4,2,1,0,0][block.level]
                    _append(prose,block.text,size+extra,link,true)
            continue
        prose=null
        match block.kind:
            "plain":
                _label(body,size).add_text(block.text)
            "rule":
                U.sheet(body,&"reply.render_panel",1,0,1,0)
            "quote":
                var quote=U.sheet(body,&"reply.render_panel_2",11,14,8,0)
                var style=quote.get_theme_stylebox("panel")
                style.border_color=U.color(&"reply.render_border")
                style.border_width_left=4
                _append(_label(quote,size-1,U.DARK),block.text,size-1,link)
            "table":
                _table(body,link,block,compact)
            "code":
                var copy_code=copy if copy.is_valid() else _copy.bind(app)
                var label=_label(null,14 if compact else 16,U.WHITE)
                label.add_theme_font_override("normal_font",_mono_font())
                Code.render(body,block.language,block.text,compact,label,copy_code)

static func _mono_font()->SystemFont:
    if not _mono:
        _mono=SystemFont.new()
        _mono.font_names=PackedStringArray(["Cascadia Mono","Consolas","Courier New","DejaVu Sans Mono"])
        _mono.fallbacks=[U.font(690)]
    return _mono

static func _slant(weight:int)->Font:
    if not _italic.has(weight):
        var font=U.font(weight).duplicate()
        font.variation_transform=Transform2D(Vector2(1,.185),Vector2.DOWN,Vector2.ZERO)
        _italic[weight]=font
    return _italic[weight]

static func _label(parent:Control,px:int,ink:=U.INK)->RichTextLabel:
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
    label.add_theme_font_override("normal_font",U.font(675))
    label.add_theme_font_size_override("normal_font_size",px)
    U.font_color(label,ink,&"default_color")
    label.add_theme_color_override("selection_color",U.color(&"reply.label_paint"))
    label.add_theme_constant_override("line_separation",3 if px>17 else 2)
    label.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
    label.end_bulk_theme_override()
    U.stretch(U.attach(parent,label))
    return label

static func _append(label:RichTextLabel,source:String,px:int,link:Callable,heading:=false):
    if heading:
        label.push_font(U.font(930),px)
        label.push_color(U.foreground(U.DARK))
    var linked:=false
    for part in M.spans(source):
        if not part.flags and not part.url:
            label.add_text(part.text)
            continue
        label.push_context()
        if part.flags&M.CODE:
            label.push_font(_mono_font(),maxi(13,px-2))
            label.push_bgcolor(U.background(&"reply.append_background"))
            label.push_color(U.foreground(U.DARK))
        elif part.flags&M.ITALIC:
            label.push_font(_slant(930 if heading or part.flags&M.BOLD else 675),px)
        elif part.flags&M.BOLD:
            label.push_font(U.font(930),px)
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

static func _item(label:RichTextLabel,block:Dictionary,px:int,link:Callable):
    label.push_table(2)
    label.set_table_column_expand(1,true,1,false)
    label.push_cell()
    label.set_cell_border_color(U.color(U.CLEAR))
    label.set_cell_row_background_color(U.color(U.CLEAR),U.color(U.CLEAR))
    var marker=block.marker+" "
    var width=U.font(900).get_string_size(marker,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    label.set_cell_padding(Rect2(4+block.indent*6,0,maxf(px-width,4),0))
    label.push_font(U.font(900),px)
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
    var px=15 if compact else 17
    var label=_label(scroller,px)
    label.custom_minimum_size.x=(88 if compact else 95)*columns
    label.add_theme_constant_override("table_h_separation",1)
    label.add_theme_constant_override("table_v_separation",1)
    label.push_table(columns)
    for i in columns:label.set_table_column_expand(i,true,1,false)
    for y in block.rows.size():
        var tint=U.background(U.SEA if y==0 else (&"reply.table_background" if y%2 else &"reply.table_background_2"))
        for x in columns:
            label.push_cell()
            label.set_cell_row_background_color(tint,tint)
            label.set_cell_border_color(U.background(U.WHITE))
            var pad=7 if compact else 10
            label.set_cell_padding(Rect2(pad,6,pad,6))
            label.push_paragraph(block.align[x])
            _append(label,block.rows[y][x],px,link,y==0)
            label.pop()
            label.pop()
    label.pop()
    # Only round the outer corners, preserving the native table's cell hit
    # testing, text selection, column alignment and variable row heights.
    var rim=U.panel(label,U.CLEAR,22)
    var style=U.plate(U.CLEAR,22,0,0,0,U.WHITE,11)
    style.set_expand_margin_all(11)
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
