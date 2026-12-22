extends SceneTree
## Exercise the session grant, its revocation and asynchronous file reader
## against a disposable island. Run with test_sources.py.
class AccessHooks extends RefCounted:
    var share: Node
    func call_hook(_name: StringName, args: Array) -> Array:
        share.controls(args[0])
        return []

class IslandLocation extends RefCounted:
    func current() -> String:
        return "island"
    func current_entry() -> Dictionary:
        return preload("res://runtime/locations.gd").ISLAND

var share := preload("res://plugins/bundled/meetings/source_access.gd").new()
var plugins := AccessHooks.new()
var access := preload("res://desktop/agent_access.gd").new()
var db := preload("res://runtime/state.gd").new()
var locations := IslandLocation.new()
var feeds := {"nested":false}
var modules := {"agent_access":access}
var pages := {}
var trail := []
var ui := preload("res://ui/hud.gd").new()
var mode := "agent_access"
var args := {}
var failures := 0

func open(page: String, params := {}, _remember := true) -> void:
    mode = page
    args = params
    ui.U.clear(ui.overlay)
    pages[page].call(params)

func back() -> void:
    open("agent_access")

func redraw() -> void:
    open(mode)

func close_all() -> void:
    mode = ""

func check(ok: bool, description: String) -> void:
    if ok: return
    failures += 1
    printerr("FAILED ",description)

func call_source(tool: String, args := {}) -> Dictionary:
    return share.call_tool("puffin_"+tool,JSON.parse_string(JSON.stringify(args)))

func read(args: Dictionary) -> Dictionary:
    for i in 100:
        var result := call_source("read_source",args)
        if not result.has("pending"): return result
        await create_timer(.05).timeout
    return {"error":"Timeout"}

func _initialize() -> void:
    call_deferred("exercise")

func exercise() -> void:
    var scratch := OS.get_environment("PUFFIN_MCP_TEST_ROOT")
    if not scratch.is_absolute_path() or scratch!=OS.get_environment("XDG_RUNTIME_DIR") or db.setup(scratch):
        quit(2)
        return
    root.add_child(access)
    access.setup(self)
    root.add_child(share)
    share.setup(self)
    plugins.share = share
    pages.meeting_sources = share.present
    root.add_child(ui)
    ui.set_process(false)
    ui.app = self
    ui.overlay = ui.U.layer(ui)
    ui.overlay.theme = ui.U.theme()
    var drawer := db.create("case","test_container",Vector2.ZERO,0.,0,"cottage")
    drawer.name = "Client ABC"
    db.objects[drawer.id] = drawer
    var records := [["paper","brief.md"],["sheet","notes.csv"],["photo","icon.png"],
        ["pdf","report.pdf"],["tape","demo.mp4"],["paper","symlink.md"],["mail","private.eml"]]
    for index in records.size():
        var record: Array = records[index]
        var props := {"kind":record[0],"name":record[1],"filename":record[1],
            "asset":str(index+1).repeat(32)}
        var item := db.at_slot(db.file_item(props),drawer.id,index)
        db.objects[item.id] = item
    check(call_source("unknown").is_empty(),"Other tools fall through")
    check(call_source("meeting_sources").has("error"),"Private by default")
    access.enabled = true
    check(call_source("meeting_sources").has("error"),"Panel access cannot disclose files")
    open("agent_access")
    for button in ["ChooseMeetingSources","ReviewMeetingSources","ShareMeetingSources"]:
        check(access.inspect({}).controls.is_empty(),"No permission button accessible")
        check(call_source("meeting_sources").has("error"),"No permission before final approval")
        ui.overlay.find_child(button,true,false).pressed.emit()
    access.enabled = false
    var result := call_source("meeting_sources",{"query":"cLiEnt abc"})
    check(result.total==1 and result.containers[0].name==drawer.name,"Named storage in another room")
    check(call_source("meeting_sources",{"query":"other"}).total==0,"Unrelated label")
    var id: String = result.containers[0].container
    var rows := call_source("meeting_sources",{"container":id,"limit":2})
    check(rows.total==6 and rows.next_offset==2 and rows.sources.size()==2,"Paginated file listing")
    var files: Array = call_source("meeting_sources",{"container":id}).sources
    var public := JSON.stringify(files)
    check("private" not in public and "asset" not in public and scratch not in public,"No private fields")
    check(call_source("meeting_sources",{"container":id,"offset":200}).sources.is_empty(),"Beyond last file")
    var token: String = files[0].source
    for malformed in [{"source":token,"offset":true},{"source":token,"path":scratch},
            {"source":token,"page":1},{"source":token,"seconds":2},{"source":drawer.id}]:
        check(call_source("read_source",malformed).has("error"),"Reject inappropriate arguments")
    var text := await read({"source":token})
    check(text.get("next_offset")==12000 and text.text.begins_with("Résumé"),"Unicode text chunk")
    var tail := await read({"source":token,"offset":12000})
    check(tail.get("text")=="end","Character offsets")
    var photo := await read({"source":files[2].source})
    check(photo.get("image",{}).get("mimeType")=="image/jpeg","Photo preview")
    var report := await read({"source":files[3].source})
    check("Proposal" in report.get("text","") and report.get("pages")==1,"PDF page text")
    var scan := await read({"source":files[3].source,"view":"image"})
    check(scan.get("image",{}).get("mimeType")=="image/jpeg","PDF page image")
    var clip := await read({"source":files[4].source,"seconds":0.5})
    check(clip.has("image") and clip.get("seconds")==0.5,"Timed video sample")
    var link := await read({"source":files[5].source})
    check(link.has("error") and scratch not in JSON.stringify(link),"No symlinks or paths")
    var file := share.resolve(token)
    file.holder = "bag"
    check(share.resolve(token).is_empty(),"A move revokes the source")
    var late := file.duplicate()
    late.id = "added_later"
    late.holder = drawer.id
    db.objects[late.id] = late
    check(call_source("meeting_sources",{"container":id}).total==5,"New arrivals stay private")
    check(call_source("read_source",{"source":files[1].source}).has("pending"),"Read in progress")
    ui.overlay.find_child("RevokeMeetingSources",true,false).pressed.emit()
    check(call_source("read_source",{"source":files[1].source}).has("error"),"Revoke during read")
    share._share_sources(drawer.id)
    check(call_source("meeting_sources",{"container":id}).has("error"),"Old container handle expired")
    check(share.resolve(files[1].source).is_empty(),"File handles rotate on regrant")
    print("Meeting sources issues ",failures)
    quit(1 if failures else 0)
