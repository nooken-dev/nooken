extends RefCounted
## Local chat IDs are stable even before the CLI has accepted a task. A branch
## records its source only until the CLI acknowledges a new, separate thread.
var db
# The on-disk draft limit is in UTF-8 bytes. A long paste can exceed it
# even when its character count looks small. Keep that edit until shortened.
var _long_drafts:={}

func setup(database):
    db=database
    for key in db.projects:ensure(key)

func ensure(key:String):
    var project:Dictionary=db.projects[key]
    if project.has("chats"):return
    project.chats={}
    project.chat=""
    # Migrate saves that used just one flat list of replies per work corner.
    var known:={}
    var legacy:=""
    for item in db.tasks.get(key,[]):
        var thread:String=item.get("thread","")
        if not known.has(thread):
            known[thread]=db.native.uid()
        legacy=known[thread]
        item.chat=legacy
        if not project.chats.has(legacy):
            project.chats[legacy]=_record(item.prompt,item.get("when",0.),thread)
        project.chats[legacy].last=item.get("when",0.)
    var active:String=project.get("thread","")
    if active and not known.has(active):
        known[active]=db.native.uid()
        project.chats[known[active]]=_record("Previous conversation",0.,active)
    if active:project.chat=known[active]

func _record(title:String,stamp:float,thread:="")->Dictionary:
    return {"name":short_label(title),"last":stamp,"thread":thread}

func short_label(text:String)->String:
    var name=text.strip_edges().get_slice("\n",0).strip_edges()
    return (name.left(62)+"…" if name.length()>64 else name) if name else "New conversation"

func current(key:String)->Dictionary:
    ensure(key)
    var project:Dictionary=db.projects[key]
    return project.chats.get(project.chat,{})

func provider(key:String)->String:
    if not db.projects.has(key):return "codex"
    var project:Dictionary=db.projects[key]
    var selected:Dictionary=current(key)
    var name:String=selected.get("provider","codex") if selected else project.get("chat_provider","codex")
    return "claude" if name=="claude" else "codex"

func switch_provider(key:String,value:String):
    if value not in ["claude","codex"] or value==provider(key):return
    var project:Dictionary=db.projects[key]
    project[provider(key)+"_last_chat"]=project.chat
    project.chat_provider=value
    project.chat=""
    var saved:String=project.get(value+"_last_chat","")
    if not project.chats.has(saved) or project.chats[saved].get("provider","codex")!=value:saved=""
    select(key,saved)

func select(key:String,id:String):
    ensure(key)
    var project:Dictionary=db.projects[key]
    if id and not project.chats.has(id):return
    var previous:=provider(key)
    var next:String=project.chats[id].get("provider","codex") if id else previous
    if previous!=next:project[previous+"_last_chat"]=project.chat
    project.chat_provider=next
    project.chat=id
    project.thread=project.chats.get(id,{}).get("thread","")

func create(key:String,label:String,source:="")->String:
    ensure(key)
    var id:String=db.native.uid()
    var project:Dictionary=db.projects[key]
    var chat=_record(label,Time.get_unix_time_from_system())
    if provider(key)=="claude":chat.provider="claude"
    if source and project.chats.has(source):
        var origin:Dictionary=project.chats[source]
        if origin.thread:
            chat.parent=source
            chat.fork=origin.thread
            chat.provider=origin.get("provider","codex")
            if origin.has("source_folder"):chat.source_folder=origin.source_folder
    project.chats[id]=chat
    select(key,id)
    return id

func messages(key:String)->Array:
    ensure(key)
    var id:String=db.projects[key].chat
    if not id:return []
    var items:Array=db.tasks.get(key,[])
    return items.filter(func(item):return item.get("chat","")==id)

func on_start(key:String,label:String)->String:
    var project:Dictionary=db.projects[key]
    ensure(key)
    if not project.chat:create(key,label)
    var chat=current(key)
    chat.last=Time.get_unix_time_from_system()
    chat.erase("draft")
    _long_drafts.erase(key+"@"+project.chat)
    return project.chat

func on_thread(key:String,task:Dictionary,thread:String):
    var project:Dictionary=db.projects[key]
    var chat:Dictionary=project.chats[task.chat]
    chat.thread=thread
    chat.erase("fork")
    if project.chat==task.chat:project.thread=thread
    task.thread=thread

func draft(key:String,id:String)->String:
    return _long_drafts.get(key+"@"+id,db.projects[key].chats.get(id,{}).get("draft",""))

func keep_draft(key:String,body:String)->bool:
    if not key or not db.projects.has(key):return false
    var entry=current(key)
    if not entry:
        if not body.strip_edges():return true
        create(key,body)
        entry=current(key)
    var address:String=key+"@"+db.projects[key].chat
    if body.to_utf8_buffer().size()>131072:
        _long_drafts[address]=body
        return false
    _long_drafts.erase(address)
    if body:entry.draft=body
    else:entry.erase("draft")
    return true

