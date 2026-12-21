extends SceneTree
## No network, credentials, native clipboard writes or saved conversations.
## Optional "--captures" writes PNGs under the test output directory.
const U=preload("res://ui/paint.gd")
const Reply=preload("res://ui/reply.gd")
const M=preload("res://ui/reply/markdown.gd")
const SAMPLE="""# A tide chart for Puffin Bay
The new **harbor map** highlights *low tide* walks. Use `tide_at(hour)` to plan a route from the ferry to the lighthouse.

- [x] Added the [weather legend](https://example.org/guide) to the shore.
- [ ] Pick a color for the path.
  - Check the **sunset** and *dusk* palettes.

## Reading the water
| Time | Tide | Coast |
|:-------|:-------:|------:|
| 07:20 | Low | Open |
| 12:10 | High | Wet |
| 18:55 | **Low** | Walk |

> The rocks stay wet after a storm. Check the [notes](https://example.org) before setting off.

```gdscript
# Mark safe times on the map.
func is_open(height: float) -> bool:
    return height <= 1.5 and tide.name == "low"
```
See the [route guide](https://example.org/?q=a&b=c) or use `toggle_chart()` to hide the tides."""

class Host:
    extends RefCounted
    var navigation:=[]
    var copied:=[]
    func open(page:String,data:Dictionary):
        navigation.append([page,data])
    func copy(text:String):
        copied.append(text)

var app=Host.new()
var stage:Control
var passed:=0
var failed:=0

func _initialize():
    _run.call_deferred()

func _check(ok:bool,what:String):
    if ok:
        passed+=1
    else:
        failed+=1
        print("FAIL ",what)

func _run():
    if DisplayServer.get_name()=="headless":root.size=Vector2i(1440,1080)
    stage=Control.new()
    stage.theme=U.theme()
    root.add_child(stage)
    U.fill(stage)
    _parse()
    await _actions()
    await _widths()
    await _nested()
    await _scrolling()
    await _stress()
    print("Reply QA  ",passed," passed, ",failed," failed")
    quit(1 if failed else 0)

func _parse():
    var blocks=M.blocks(SAMPLE)
    _check(blocks.map(func(b):return b.kind)==["title","body","item","item","item","title","table","quote","code","body"],"native block sequence")
    _check(blocks[2].marker=="✓" and blocks[3].marker=="○" and blocks[4].indent==2,"checklist and indentation")
    _check(blocks[6].rows.size()==4 and blocks[6].align==[0,1,2],"table alignment")
    _check(M.blocks("## C#")[0].text=="C#","hash suffix")
    _check(M.blocks("~~~sh\nx\n~~\ny\n~~~")[0].text=="x\n~~\ny","tilde fence")
    _check(M.blocks("````\n```\n\n````")[0].text=="```\n","fence length and trailing newline")
    _check(M.blocks("```py\n    x = 3")[0].text=="    x = 3","incomplete fence retains indentation")
    _check(M.blocks("a | b\n---|---\n`x|y` | a\\|b")[0].rows[1].size()==2,"escaped table separators")
    _check(M.blocks("a | b\n---|bad")[0].kind=="body","prose pipes do not create a table")
    _check(M.blocks("1. First\n  more\n2) Second")[0].text=="First\nmore","ordered lists")
    var escaped=M.spans("\\*plain\\* and `**raw**`")
    _check(escaped.back().flags==M.CODE and escaped.back().text=="**raw**","opaque inline code")
    _check("".join(escaped.map(func(seg):return seg.text))=="*plain* and **raw**","literal escapes")
    _check(M.spans("file_name_here")[0].text=="file_name_here","snake case")
    _check(M.spans("**strong and *soft* words**")[1].flags==(M.BOLD|M.ITALIC),"nested emphasis")
    _check(M.spans("~~gone~~")[0].flags==M.STRIKE,"strikethrough")
    _check(M.spans("*a **b** c*")[1].flags==(M.BOLD|M.ITALIC),"nested strong")
    _check(M.spans("**a *b***")[1].flags==(M.BOLD|M.ITALIC),"adjacent closing emphasis markers")
    _check(M.blocks("## Shore ##")[0].text=="Shore","ATX closing markers")
    _check(M.blocks("~~~rust\r\nlet x = 1;\r\nlet y = 2;\r\n~~~")[0].text=="let x = 1;\r\nlet y = 2;","Windows code line endings")
    _check(M.spans("[a](https://[::1]:8080/foo_(bar))")[0].url=="https://[::1]:8080/foo_(bar)","bracketed IPv6 token")
    _check(M.spans("[path](/c:/work/src.rs)").all(func(s):return not s.url),"local Markdown is text")
    _check(M.spans("[internal](res://ui/paint.gd)").all(func(s):return not s.url),"resource links are text")
    _check(M.spans("**[doc](https://example.org)**")[0].flags==M.BOLD,"styled link label")
    _check(M.spans("`[fake](https://example.org)`")[0].url=="","no links in inline code")
    _check(M.spans("[name](https://example.net/fn(x) \"Title\")")[0].url=="https://example.net/fn(x)","balanced destination and title")
    _check(M.spans("Visit https://example.org/a_(b).")[1].url=="https://example.org/a_(b)","bare link punctuation")
    _check(M.spans("<https://example.com>")[0].url=="https://example.com","angle link")
    _check(M.http("HTTPS://example.org/A?x=1#b")=="https://example.org/A?x=1#b","HTTP scheme normalization")
    for url in ["https://example.com","http://localhost:8080","https://[::1]:443/","https://xn--e1afmkfd.xn--p1ai/path"]:
        _check(M.http(url)==url,"allowed "+url)
    for url in ["file:///C:/local.txt","res://ui/ink.gd","javascript:alert(1)","data:text/plain,hello","//host","https:///host","https://","https://user:pass@example.org","https://foo@bar","https://example.com:0","http://host:65536","https://[::not_ip]","https://[]","https://a..b","https://-bad.example","http://bad-.host","https://bad\\path","http://bad\thost","http://x/\u202ey","http://foo/\n","https://host/"+"a".repeat(4096)]:
        _check(M.http(url).is_empty(),"blocked "+url.left(55))

func _card(text:String,width:int,compact:=false,x:=16)->PanelContainer:
    var card=U.sheet(stage,U.WHITE,20,16,12,0)
    card.position=Vector2(x,16)
    card.size=Vector2(width,0)
    var column=U.col(card,6)
    var head=U.row(column,9)
    U.txt(head,"Codex",18,U.DARK,940)
    U.badge(head,"Complete",U.MINT,U.PINE,14)
    Reply.render(column,app,text,compact,app.copy)
    return card

func _frames():
    for _i in 5:await process_frame

func _capture(name_:String):
    if DisplayServer.get_name()=="headless" or "--captures" not in OS.get_cmdline_user_args():return
    await RenderingServer.frame_post_draw
    var dir=ProjectSettings.globalize_path("res://../target/godot").simplify_path()
    DirAccess.make_dir_recursive_absolute(dir)
    var path=dir.path_join("reply-"+name_+".png")
    _check(root.get_texture().get_image().save_png(path)==OK,"capture "+name_)
    print(ProjectSettings.globalize_path(path))

func _click(control:Control,offset:Vector2):
    var point=control.get_global_transform_with_canvas()*offset
    var motion=InputEventMouseMotion.new()
    motion.position=point
    root.push_input(motion,true)
    for down in [true,false]:
        var mouse=InputEventMouseButton.new()
        mouse.position=point
        mouse.button_index=MOUSE_BUTTON_LEFT
        mouse.pressed=down
        root.push_input(mouse,true)

func _actions():
    var unsafe="[b]Hello[/b] [img]res://assets/art/fonts/Nunito.ttf[/img] <img src=\"https://example.org/hidden\"> [bad](file:///local) ![img](https://example.org/image)"
    var raw="    var café = \"[b]木[/b]\"\n"+"    print(café)\n".repeat(16)+"    # End"
    var card=_card("[Open guide](https://example.org/?test=1)\n\n"+unsafe+"\n\n```gdscript\n"+raw+"\n```",330,true)
    await _frames()
    var labels=card.find_children("*","RichTextLabel",true,false)
    _check(labels.size()==2,"continuous selectable prose and separate code")
    var link=labels[0]
    var code=labels[1]
    _check(labels.all(func(label):return label.selection_enabled and not label.bbcode_enabled and label.resource_access_flags==0),"no BBCode or external resources")
    _check(link.get_parsed_text().ends_with(unsafe),"HTML, image, file and BBCode remain literal")
    _check(M.spans(unsafe).all(func(seg):return seg.url==""),"inert markup has no link actions")
    _check(app.navigation.is_empty() and app.copied.is_empty(),"no actions on load")
    _check(code.get_parsed_text()=="\n".join(raw.split("\n").slice(0,9)),"collapsed initial view")
    link.meta_clicked.emit("javascript:void(0)")
    link.meta_clicked.emit({"url":"https://example.org/"})
    _check(app.navigation.is_empty(),"click revalidates type and scheme")
    _click(link,Vector2(18,41))
    _check(app.navigation.is_empty(),"click on literal markup is inert")
    _click(link,Vector2(18,10))
    _check(app.navigation==[["browser",{"url":"https://example.org/?test=1","companion":true}]],"compact pointer opens browser with companion")
    var buttons=card.find_children("*","Button",true,false)
    _check(buttons.size()==2,"copy and fold buttons")
    _click(buttons[0],buttons[0].size*.5)
    _check(app.copied==[raw],"copies full folded body without fences")
    var short_height=code.size.y
    _click(buttons[1],buttons[1].size*.5)
    await _frames()
    _check(code.get_parsed_text()==raw and code.size.y>short_height,"expand without loss")
    code.select_all()
    _check(code.get_selected_text()==raw,"selection preserves indentation and Unicode")
    code.deselect()
    await _capture("actions")
    _click(buttons[1],buttons[1].size*.5)
    await _frames()
    _check(code.size.y==short_height,"fold again")
    card.free()


func _fits(card:Control,width:int):
    _check(card.size.x<=width and card.get_combined_minimum_size().x<=width,"outer width %d"%width)
    for label in card.find_children("*","RichTextLabel",true,false):
        _check(label.size.x>0 and label.size.y>=label.get_content_height()-1,"height %d  %s"%[width,label.get_parsed_text().left(16)])
        _check(label.get_content_width()<=label.size.x+1,"width %d  %s  %d/%d"%[width,label.get_parsed_text().left(24),label.get_content_width(),label.size.x])

func _widths():
    var slim=_card(SAMPLE,330,true)
    var wide=_card(SAMPLE,900,false,364)
    await _frames()
    _fits(slim,330)
    _fits(wide,900)
    _check(slim.get_global_rect().end.x<wide.get_global_rect().position.x,"side-by-side panel bounds")
    var guide=wide.find_children("*","RichTextLabel",true,false).back()
    _click(guide,Vector2(98,12))
    _check(app.navigation.back()==["browser",{"url":"https://example.org/?q=a&b=c"}],"standard link opens browser without companion")
    await _capture("widths")
    slim.free()
    wide.free()
    var id="abC37-_".repeat(22)
    var text="## Long lines\n`"+id+"`\n\n| Station | Level | Reading | Foam | Color | Range |\n| -- | -- | -- | -- | -- | -- |\n| Gull | Low | 04:45 | 白色 | Green | 4 km |\n\n```json\n{\"id\": \""+id+"\"}\n```\n\nhttps://example.org/"+id+"\n\n港口地图  波止場  해안  Café"
    var card=_card(text,900)
    for width in [900,490,330,780]:
        card.size.x=width
        card.size.y=0
        await _frames()
        _fits(card,width)
        var scroll=card.find_children("*","ScrollContainer",true,false)[0]
        _check(scroll.get_h_scroll_bar().visible==(width<700),"only wide tables scroll at %d"%width)
        if width==330:await _capture("overflow")
    card.free()

func _nested():
    # Each table and the surrounding prose use native rich-text runs. Verify
    # links really work in a cell and in hanging lists at both widths.
    var source="- [Harbor](https://example.org/list)\n- **Bold**\n\n| Bay | Sea |\n|---|---|\n| [Pier](http://example.org/table) | Open |\n\n> [Notes](https://example.org/quote)"
    for compact in [true,false]:
        var width=330 if compact else 900
        var card=_card(source,width,compact)
        await _frames()
        _fits(card,width)
        var labels=card.find_children("*","RichTextLabel",true,false)
        _check(labels.size()==3,"list, table and quote surfaces")
        var points=[Vector2(42,12),Vector2(20,50),Vector2(15,12)]
        var urls=["https://example.org/list","http://example.org/table","https://example.org/quote"]
        for index in 3:
            var before=app.navigation.size()
            _click(labels[index],points[index])
            var payload={"url":urls[index]}
            if compact:payload.companion=true
            _check(app.navigation.size()==before+1 and app.navigation.back()==["browser",payload],"embedded link "+urls[index])
        labels[0].select_all()
        _check("Harbor" in labels[0].get_selected_text() and "Bold" in labels[0].get_selected_text(),"selection across list rows")
        card.free()

func _wheel(point:Vector2):
    var move=InputEventMouseMotion.new()
    move.position=point
    root.push_input(move,true)
    for down in [true,false]:
        var event=InputEventMouseButton.new()
        event.position=point
        event.button_index=MOUSE_BUTTON_WHEEL_DOWN
        event.pressed=down
        root.push_input(event,true)

func _scrolling():
    var scroll=U.scroll(stage)
    scroll.position=Vector2(16,16)
    scroll.size=Vector2(330,420)
    var feed=U.col(scroll,12)
    U.stretch(feed)
    var card=U.sheet(feed,U.WHITE,20,16,12,0)
    var body=U.col(card,6)
    Reply.render(body,app,SAMPLE,true,app.copy)
    Reply.render(body,app,"```sh\n"+"echo example\n".repeat(36)+"```",true,app.copy)
    await _frames()
    _check(scroll.get_v_scroll_bar().visible and not scroll.get_h_scroll_bar().visible,"only vertical chat scrolling")
    _fits(card,330)
    _wheel(Vector2(80,80))
    await _frames()
    _check(scroll.scroll_vertical>0,"text wheel reaches conversation")
    var table=card.find_children("*","ScrollContainer",true,false)[0]
    scroll.scroll_vertical=int(table.global_position.y-scroll.global_position.y+scroll.scroll_vertical-28)
    await _frames()
    var first=scroll.scroll_vertical
    _wheel(table.global_position+Vector2(28,20))
    await _frames()
    _check(scroll.scroll_vertical>first,"table wheel reaches conversation")
    scroll.scroll_vertical=int(scroll.get_v_scroll_bar().max_value)
    await _frames()
    var buttons=card.find_children("*","Button",true,false)
    var more=buttons.back()
    var previous=scroll.get_v_scroll_bar().max_value
    _check(scroll.get_global_rect().encloses(more.get_global_rect()),"fold action within conversation bounds")
    _click(more,more.size*.5)
    await _frames()
    _check(scroll.get_v_scroll_bar().max_value>previous and more.button_pressed,"expanded code grows scrolling content")
    scroll.scroll_vertical=int(scroll.get_v_scroll_bar().max_value)
    await _frames()
    _click(more,more.size*.5)
    await _frames()
    _check(scroll.get_v_scroll_bar().max_value==previous and not more.button_pressed,"conversation resizes after fold")
    scroll.free()

func _stress():
    var tail=M.blocks("## Tide\n".repeat(2300)+"last paragraph")
    _check(tail.size()<=M.BLOCK_BUDGET+1 and tail.back().kind=="plain" and tail.back().text.ends_with("last paragraph"),"huge block count retains text within budget")
    var huge="**Sample**\n".repeat(10000)
    var plain=M.blocks(huge)
    _check(plain.size()==1 and plain[0].kind=="plain" and plain[0].text==huge,"huge reply stays selectable as plain text")
    var many="**A** ".repeat(6000)
    var fragments=M.spans(many)
    _check(fragments.size()<=M.MAX_MARKERS+4 and fragments.back().text.ends_with("**A** "),"fragmented input bounded")
    var dense="[bad](".repeat(3100)
    var start=Time.get_ticks_usec()
    _check(M.spans(dense)[0].text==dense,"broken links remain visible")
    print("Incomplete links ",(Time.get_ticks_usec()-start)/1000.0," ms")
    var set_:=[]
    start=Time.get_ticks_usec()
    for _index in 24:
        set_.append(_card(SAMPLE,720))
    print("24 full markdown cards ",(Time.get_ticks_usec()-start)/1000.0," ms before layout")
    for item in set_:item.free()
    await _frames()

