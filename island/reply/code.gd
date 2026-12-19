extends RefCounted
## Fenced examples never become an editable script or syntax resource.
## The entire body stays on the copy action even when the sample is folded.
const U=preload("res://ui/paint.gd")
const NAMES={
    "gd":"GDScript","gdscript":"GDScript","py":"Python","python":"Python",
    "ts":"TypeScript","typescript":"TypeScript","js":"JavaScript","javascript":"JavaScript",
    "cpp":"C++","c++":"C++","cs":"C#","c#":"C#","c":"C","rust":"Rust","rs":"Rust",
    "go":"Go","java":"Java","json":"JSON","jsonc":"JSONC","sql":"SQL","sh":"Shell",
    "powershell":"PowerShell","ps1":"PowerShell","bash":"Bash","zsh":"Zsh",
}
const COLORS=[&"reply.code_comment",&"reply.code_string",&"reply.code_keyword",&"reply.code_value",&"reply.code_escape"]
static var _tag=RegEx.create_from_string(r"^[a-zA-Z0-9_+#.-]{1,24}$")
# Small fixed vocabulary. Leave unknown or huge samples alone. Limit
# decoration both for deeply fragmented source and pathological input.
static var _token=RegEx.create_from_string(r"""(//[^\n]*|#[ \t][^\n]*)|("(?:[^"\\\n]|\\.)*+"|'(?:[^'\\\n]|\\.)*+')|\b(if|else|elif|while|for|fn|let|mut|pub|func|function|const|var|return|def|async|await|match|from|enum|as|in|import|class|extends|export|static|switch|case|break|continue|type|use|new|impl|struct|try|catch|except|raise|throw|void|self|this|and|or|not)\b|\b(true|false|null|True|False|None|[0-9]+(?:\.[0-9]+)?)\b|(\\.)""")

static func render(parent:Control,language:String,raw:String,compact:bool,label:RichTextLabel,copy:Callable):
    var panel=U.sheet(parent,U.NIGHT,U.R_SMALL,U.GAP if compact else U.LG,U.GAP)
    var body=U.col(panel,U.SM)
    var bar=U.row(body,U.SNUG)
    var tag=language.to_lower() if _tag.search(language) else ""
    U.glyph(bar,"terminal",U.ICON_SM,U.SEA)
    U.trim(U.txt(bar,NAMES.get(tag,language if tag else "Code"),U.CAPTION,U.SEA,U.HEAVY))
    var button=U.button(bar,"Copy code",copy.bind(raw),U.GHOST,U.WHITE,"copy",U.DENSE)
    button.tooltip_text="Copy the full example"
    button.disabled=raw.is_empty()
    label.autowrap_trim_flags=0
    label.tab_size=4
    U.font_color(label,&"reply.code_selection",&"selection_color")
    body.add_child(label)
    var text=raw.replace("\r\n","\n").replace("\r","\n")
    var lines=text.count("\n")+1
    var limit=9 if compact else 14
    var chars=650 if compact else 1250
    if lines>limit or text.length()>chars:
        var sample="\n".join(text.split("\n",true,limit).slice(0,limit)).left(chars)
        var caption="Show all %d lines"%lines if lines>limit else "Show full code"
        var more=U.button(body,caption,Callable(),U.GHOST,U.SEA,"down",U.DENSE)
        more.toggle_mode=true
        more.toggled.connect(_fold.bind(more,label,tag,text,sample,caption))
        U.watch_palette(label,func(): _draw(label,tag,text if more.button_pressed else sample))
        _fold(false,more,label,tag,text,sample,caption)
    else:
        _draw(label,tag,text)
        U.watch_palette(label,func(): _draw(label,tag,text))

static func _fold(expanded:bool,button:Button,label:RichTextLabel,tag:String,text:String,sample:String,caption:String):
    button.text="Show less" if expanded else caption
    U.glyph_icon(button,"up" if expanded else "down",U.SEA)
    _draw(label,tag,text if expanded else sample)

static func _draw(label:RichTextLabel,tag:String,text:String):
    label.clear()
    if not NAMES.has(tag) or text.length()>8192:
        label.add_text(text)
        return
    var pos:=0
    for _step in 256:
        var token=_token.search(text,pos)
        if not token:break
        if token.get_start()>pos:label.add_text(text.substr(pos,token.get_start()-pos))
        for i in COLORS.size():
            if token.get_start(i+1)<0:continue
            label.push_color(U.foreground(COLORS[i]))
            label.add_text(token.get_string())
            label.pop()
            break
        pos=token.get_end()
    if pos<text.length():label.add_text(text.substr(pos))

