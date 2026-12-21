extends RefCounted
## Small, non-executing Markdown dialect for completed chat turns.
## The parser emits literal text and style flags. Nothing produces markup,
## resource paths, application commands or externally supplied style names.

const BOLD=1
const ITALIC=2
const STRIKE=4
const CODE=8
const STYLES={
    "***":BOLD|ITALIC,"___":BOLD|ITALIC,"**":BOLD,"__":BOLD,
    "*":ITALIC,"_":ITALIC,"~~":STRIKE,
}

# Limit both native controls and style runs. Everything past a budget is
# retained as selectable plain text, including the tail of a huge reply.
const MAX_CHARS=98304
const BLOCK_BUDGET=144
const MAX_CELLS=84
const MAX_MARKERS=256
static var _fence=RegEx.create_from_string(r"^(`{3,}|~{3,})(.*)$")
static var _title=RegEx.create_from_string(r"^(#{1,6})[ \t]+(.+)$")
static var _item=RegEx.create_from_string(r"^([ \t]*)([-+*]|\d{1,5}[.)])[ \t]+(?:\[([ xX])\][ \t]+)?(.+)$")
static var _divider=RegEx.create_from_string(r"^(?:-{3,}|_{3,}|\*{3,})$")
static var _align=RegEx.create_from_string(r"^:?-+:?$")
static var _pipe=RegEx.create_from_string(r"\\\||`+|\|")

static func blocks(source:String)->Array:
    if source.length()>MAX_CHARS:return [{"kind":"plain","text":source}]
    var eol="\r\n" if "\r\n" in source else "\n"
    var lines=source.replace("\r\n","\n").replace("\r","\n").split("\n")
    var result:=[]
    var buffer:=PackedStringArray()
    var left:=BLOCK_BUDGET
    var i:=0
    while i<lines.size():
        if left<=0:
            buffer.append_array(lines.slice(i))
            result.append({"kind":"plain","text":"\n".join(buffer)})
            return result
        var line=lines[i].strip_edges()
        var first=line[0] if line else " "
        var fence=_fence.search(line) if first in "`~" else null
        var title=_title.search(line) if first=="#" else null
        var item=_item.search(lines[i]) if first in "-+*0123456789" else null
        var quote=first==">"
        var rule=_divider.search(line) if first in "-_*" else null
        var table:={}
        if "|" in line and i+1<lines.size() and "|" in lines[i+1] and "-" in lines[i+1] and not fence:
            table=_table(lines,i)
        if line and not (fence or title or rule or quote or item or table):
            buffer.append(lines[i])
            i+=1
            continue
        if buffer:
            result.append({"kind":"body","text":"\n".join(buffer)})
            buffer.clear()
            left-=1
        i+=1
        if not line:continue
        left-=1
        if fence:
            var marker:String=fence.get_string(1)
            var label:String=fence.get_string(2).strip_edges().get_slice(" ",0).left(32)
            var start:=i
            while i<lines.size():
                var trimmed=lines[i].strip_edges()
                if trimmed.begins_with(marker) and trimmed.trim_prefix(marker).lstrip(marker[0]).is_empty():
                    break
                i+=1
            result.append({"kind":"code","language":label,"text":eol.join(lines.slice(start,i))})
            left-=4
            i+=1
        elif table:
            result.append(table)
            left-=table.rows.size()*table.align.size()
            i+=table.rows.size()
        elif title:
            var heading=title.get_string(2)
            var trimmed=heading.rstrip("#")
            if trimmed.ends_with(" ") or trimmed.ends_with("\t"):heading=trimmed.strip_edges()
            result.append({"kind":"title","level":title.get_string(1).length(),"text":heading})
        elif rule:
            result.append({"kind":"rule"})
        elif quote:
            var body:=PackedStringArray([line.substr(1).strip_edges()])
            while i<lines.size() and lines[i].strip_edges().begins_with(">"):
                body.append(lines[i].strip_edges().substr(1).strip_edges())
                i+=1
            result.append({"kind":"quote","text":"\n".join(body)})
        elif item:
            var marker:String=item.get_string(2)
            if marker.length()==1:marker="•"
            var task=item.get_string(3)
            if task:marker="✓" if task.to_lower()=="x" else "○"
            var indent=mini(item.get_string(1).replace("\t","  ").length(),6)
            var body:=PackedStringArray([item.get_string(4)])
            while i<lines.size() and (lines[i].begins_with("  ") or lines[i].begins_with("\t")):
                var next=lines[i].strip_edges()
                if not next or _item.search(lines[i]) or _fence.search(next) or next.begins_with(">"):break
                body.append(next)
                i+=1
            result.append({"kind":"item","marker":marker,"indent":indent,"text":"\n".join(body)})
            left-=1
    if buffer:result.append({"kind":"body","text":"\n".join(buffer)})
    return result

static func _table(lines:PackedStringArray,index:int)->Dictionary:
    var header=_cells(lines[index])
    var rules=_cells(lines[index+1])
    if not header or header.size()!=rules.size() or rules.size()>10:return {}
    var align:=[]
    for spec in rules:
        if not _align.search(spec):return {}
        var a=HORIZONTAL_ALIGNMENT_LEFT
        if spec.ends_with(":"):a=HORIZONTAL_ALIGNMENT_CENTER if spec.begins_with(":") else HORIZONTAL_ALIGNMENT_RIGHT
        align.append(a)
    var rows:=[header]
    for i in range(index+2,lines.size()):
        if "|" not in lines[i] or (rows.size()+1)*align.size()>MAX_CELLS:break
        var row=_cells(lines[i])
        if row.size()!=header.size():break
        rows.append(row)
    return {"kind":"table","rows":rows,"align":align}

static func _cells(raw:String)->PackedStringArray:
    if raw.length()>4096:return PackedStringArray()
    var line=raw.strip_edges().trim_prefix("|")
    if not line.ends_with("\\|"):line=line.trim_suffix("|")
    var cells:=PackedStringArray()
    var ticks:=""
    var pos:=0
    var start:=0
    while true:
        var part=_pipe.search(line,pos)
        if not part:break
        var token=part.get_string()
        pos=part.get_end()
        if token.begins_with("`"):
            if not ticks:ticks=token
            elif ticks==token:ticks=""
        elif token=="|" and not ticks:
            cells.append(line.substr(start,part.get_start()-start).strip_edges().replace("\\|","|"))
            start=pos
            if cells.size()>10:return PackedStringArray()
    cells.append(line.substr(start).strip_edges().replace("\\|","|"))
    return cells

# Never pass schemes or credentials through to the game browser. A link
# destination may contain balanced parentheses. Hosts use DNS/IDNA ASCII
# labels or a bracketed IPv6 literal, with an optional explicit TCP port.
static var _address=RegEx.create_from_string(r"""\A(?i:(https?))://(\[[a-fA-F0-9:.]{2,45}\]|[a-zA-Z0-9.-]{1,254})(?::([0-9]{1,5}))?(?:[/?#][^\x00-\x20\x7f<>"`\\\x{200b}-\x{200f}\x{202a}-\x{202e}\x{2066}-\x{2069}]*)?\z""")

static func http(value:String)->String:
    if value.length()>4096:return ""
    var m=_address.search(value)
    if not m:return ""
    var host=m.get_string(2)
    if host.begins_with("["):
        var ip=host.substr(1,host.length()-2)
        if ":" not in ip or not ip.is_valid_ip_address():return ""
    else:
        for label in host.trim_suffix(".").split("."):
            if not label or label.length()>63 or label.begins_with("-") or label.ends_with("-"):return ""
    var port=m.get_string(3)
    if port and (port.to_int()<1 or port.to_int()>65535):return ""
    return m.get_string(1).to_lower()+"://"+value.substr(m.get_start(2))

static var _marker=RegEx.create_from_string(r"""\\[\\`*_~\[\](){}>#|.!+-]|`+|\*{1,3}|_{1,3}|~~|!?\[[^\[\]\n]{0,512}\]\(|(?i:<?https?://)[^\s\\<>"'`]+""")
static var _boundary=RegEx.create_from_string(r"[\p{L}\p{N}_]")
static var _title_suffix=RegEx.create_from_string(r"""\s+("[^"]*"|'[^']*')$""")

static func spans(text:String)->Array:
    var output:=[]
    _parse(output,text,0,"",0)
    return output

static func _emit(out:Array,body:String,flags:int,url:String):
    if body:out.append({"text":body,"flags":flags,"url":url})

static func _parse(out:Array,text:String,flags:int,url:String,depth:int):
    if depth>=4 or text.length()>MAX_CHARS:
        _emit(out,text,flags,url)
        return
    var pos:=0
    var copied:=0
    var budget:=MAX_MARKERS
    while pos<text.length() and budget>0 and out.size()<MAX_MARKERS:
        var match_=_marker.search(text,pos)
        if not match_:break
        var start=match_.get_start()
        var mark=match_.get_string()
        pos=match_.get_end()
        budget-=1
        var inner:=""
        var href=url
        var style=flags
        var nested:=false
        if mark[0]=="\\":
            inner=mark[1]
        elif mark[0]=="`":
            var end=text.find(mark,pos)
            if end<0:continue
            inner=text.substr(pos,end-pos).replace("\n"," ")
            if inner.begins_with(" ") and inner.ends_with(" ") and inner.strip_edges():inner=inner.substr(1,inner.length()-2)
            pos=end+mark.length()
            style|=CODE
        elif mark.ends_with("]("):
            var end=_end_of_link(text,pos)
            if end<0:continue
            var dest=_title_suffix.sub(text.substr(pos,end-pos).strip_edges(),"").trim_prefix("<").trim_suffix(">")
            pos=end+1
            var address=http(dest)
            if not address or url or mark[0]=="!":continue
            href=address
            inner=mark.substr(1,mark.length()-3)
            if not inner.strip_edges():inner=address
            nested=true
        elif STYLES.has(mark):
            if pos>=text.length() or text[pos].strip_edges().is_empty():continue
            if mark[0]=="_" and start>0 and _boundary.search(text[start-1]):continue
            var end=_end_of_style(text,mark,pos)
            if end<=pos:continue
            inner=text.substr(pos,end-pos)
            pos=end+mark.length()
            style|=STYLES[mark]
            nested=true
        else:
            if url or (start>0 and text[start-1] not in " \n\t([<{"):continue
            var angle=mark[0]=="<" and pos<text.length() and text[pos]==">"
            if mark[0]=="<" and not angle:continue
            inner=mark.substr(1) if angle else _trim_bare(mark)
            href=http(inner)
            if not href:continue
            pos=pos+1 if angle else start+inner.length()
        _emit(out,text.substr(copied,start-copied),flags,url)
        if nested:_parse(out,inner,style,href,depth+1)
        else:_emit(out,inner,style,href)
        copied=pos
    _emit(out,text.substr(copied),flags,url)

static func _end_of_link(text:String,start:int)->int:
    var first_close=text.find(")",start)
    if first_close<0 or first_close>start+4096:return -1
    var level:=0
    for i in range(start,mini(text.length(),start+4100)):
        match text[i]:
            "\n":break
            "(":
                level+=1
                if level>8:return -1
            ")":
                if not level:return i
                level-=1
    return -1

static func _end_of_style(text:String,mark:String,start:int)->int:
    var next=start
    for _attempt in 16:
        var end=text.find(mark,next)
        if end<0:return -1
        next=end+mark.length()
        while next<text.length() and next-end<4 and text[next]==mark[0]:next+=1
        if end==start or text[end-1] in " \n\t\\":continue
        if mark[0]=="_" and next<text.length() and _boundary.search(text[next]):continue
        # A pair inside single emphasis can delimit a nested strong span.
        # With three closing markers, keep the inner delimiters inside.
        if next-end==mark.length():return end
        if next-end==3 and mark[0]!="~":return next-mark.length()
    return -1

static func _trim_bare(token:String)->String:
    var value=token.rstrip(".,!?:;")
    for pair in ["()","[]","{}"]:
        var excess=value.count(pair[1])-value.count(pair[0])
        if excess>0:
            var stripped=value.rstrip(pair[1])
            value=value.left(maxi(stripped.length(),value.length()-excess))
    return value
