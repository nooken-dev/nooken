extends RefCounted
## Only loaded by the opt-in WSL view. Keep Linux paths in the Linux save,
## translating directory fields only at the Windows file API boundary.
var link = ClassDB.instantiate("PuffinLink")
var share := "//wsl.localhost/" + OS.get_environment("PUFFIN_DISTRO")
const LOST := '{"error":"Lost the Puffin Linux connection. Reopen the island."}'

const INVALID_PATH := '{"error":"Choose a local drive or a folder in this Linux distribution."}'

func _linux(path: String) -> String:
    path = path.replace("\\","/")
    if path.begins_with("//"):
        for prefix in [share+"/", "//wsl$/"+OS.get_environment("PUFFIN_DISTRO")+"/"]:
            if path.to_lower().begins_with(prefix.to_lower()):
                return path.substr(prefix.length()-1)
        # Never let another share turn into a root-relative Linux path.
        return ""
    if path.length() >= 3 and path.substr(1,2) == ":/" and path.left(1).to_lower() in "abcdefghijklmnopqrstuvwxyz":
        return "/mnt/"+path.left(1).to_lower()+path.substr(2)
    return path

func host_path(path: String) -> String:
    if path.begins_with("/mnt/") and path.length() >= 7 and path[6] == "/" and path[5] in "abcdefghijklmnopqrstuvwxyz":
        return path[5].to_upper()+":"+path.substr(6)
    if path.begins_with("/") and not path.begins_with("//"): return share+path
    return path

func _text(method: String, args: Array = []) -> String:
    var value = link.exchange(method,args)
    return value if value is String else LOST

func configure(directory: String) -> String:
    var path := _linux(directory)
    if not path.begins_with("/") or path.begins_with("//") or path.begins_with("/mnt/"):
        return '{"error":"Use the Puffin Linux launcher and a Linux save path."}'
    if OS.get_environment("PUFFIN_APP_HZ").is_empty():
        var hz := roundi(DisplayServer.screen_get_refresh_rate())
        OS.set_environment("PUFFIN_APP_HZ",str(hz if hz >= 30 else 60))
    return _text("configure",[path])

func setup_info() -> String:
    var info: Dictionary = JSON.parse_string(_text("setup_info"))
    if info.has("studio"): info.studio = host_path(info.studio)
    return JSON.stringify(info)

func _projects(data: String, to_host: bool) -> String:
    var items = JSON.parse_string(data)
    if not items is Dictionary: return data
    for item in items.values():
        if item is Dictionary and item.get("path") is String:
            var value := host_path(item.path) if to_host else _linux(item.path)
            if not value and item.path: return INVALID_PATH
            item.path = value
    return JSON.stringify(items)

func prefs(key: String, body: String) -> String:
    if key=="projects" and body:
        body = _projects(body,false)
        if body == INVALID_PATH: return body
    var value := _text("prefs",[key,body])
    return _projects(value,true) if key=="projects" and not body else value

func start(job: String, body: String) -> String:
    # Answers have no host paths. Keep the job ID as an integer through JSON.
    if job == "codex_answer": return _text("start",[job,body])
    var data = JSON.parse_string(body)
    if data is Dictionary:
        for key in ["path","project","destination","folder"]:
            if data.get(key) is String and data[key]:
                data[key] = _linux(data[key])
                if not data[key]: return INVALID_PATH
        if data.get("paths") is Array:
            data.paths = data.paths.map(_linux)
            if data.paths.has(""): return INVALID_PATH
        body = JSON.stringify(data)
    return _text("start",[job,body])

func desktop_command(_game,action,slot,argument):
    if action == "launch":
        var launch = JSON.parse_string(argument)
        if launch is Dictionary and launch.has("folder"):
            # Godot JSON parses all numbers as floats. Rust expects an integer slot.
            if launch.has("instance"): launch.instance = int(launch.instance)
            launch.folder = _linux(launch.folder)
            if not launch.folder: return INVALID_PATH
            argument = JSON.stringify(launch)
    var result := _text("desktop_command",[0,action,slot,argument])
    if action in ["bind","release","suspend","resume"]: link.reset_slot(slot)
    return result

func desktop_frame(slot): return link.surface(slot)
func desktop_pointer(slot,code,at,buttons): return link.exchange("desktop_pointer",[slot,code,at,buttons]) == true
func desktop_key(slot,key,unicode,down,modifiers,echo): return link.exchange("desktop_key",[slot,key,unicode,down,modifiers,echo]) == true
func desktop_text(slot,text): return link.exchange("desktop_text",[slot,text]) == true

func open_inbox(): return link.exchange("open_inbox",[]) == true
func close_inbox(): link.exchange("close_inbox",[])
func publish_plugins(ids: Array): link.exchange("publish_plugins",[ids])
func take_request(): return link.exchange("take_request",[])
func send_result(result): link.exchange("send_result",[result])

func uid(): return _text("uid")
func catalog(): return _text("catalog")
func load_island(): return _text("load_island")
func change(patch,commit): return _text("change",[patch,commit])
func home_plots(area,at,yaw):
    var result = link.exchange("home_plots",[area,at,yaw])
    return result if result is PackedVector2Array else PackedVector2Array()
func can_stand(area,at,radius): return link.exchange("can_stand",[area,at,radius]) == true
func walk(area,at,delta,radius):
    var result = link.exchange("walk",[area,at,delta,radius])
    return result if result is Vector2 else at
func request_path(area,from,to,radius,coast): link.exchange("request_path",[area,from,to,radius,coast])
func poll_path(): return link.exchange("poll_path",[])
func worker_path(area,from,to,radius,coast): return link.exchange("worker_path",[area,from,to,radius,coast])
func poll_worker_path(): return link.exchange("poll_worker_path",[])
func cancel_path(): link.exchange("cancel_path",[])
func cancel(id): link.exchange("cancel",[id])
func poll():
    var events := _text("poll")
    return "[]" if events == LOST else events
func launch(app,project):
    var path := _linux(project)
    if project and not path: return INVALID_PATH
    return _text("launch",[app,path])
func print_photo(title,size,rgb): return _text("print_photo",[title,size,rgb])
func media(cmd,param): return _text("media",[cmd,param])
func frame():
    var data = link.exchange("frame",[])
    return data if data is PackedByteArray else PackedByteArray()

# The Linux bridge owns the availability/status responses for legacy views.
func t3_window(id,cmd,sel,area): return _text("t3_window",[id,cmd,sel,area])
func editor(id,cmd,param,area): return _text("editor",[id,cmd,param,area])
func reader(id,cmd,param,area): return _text("reader",[id,cmd,param,area])
func web(id,cmd,param,area): return _text("web",[id,cmd,param,area])
func handoff(mode,assets): return _text("handoff",[mode,assets])
func web_photo(corner,id,url): return _text("web_photo",[corner,id,url])
func send_screen(source): return _text("send_screen",[source])
func read_screen(): return link.exchange("read_screen",[])
func read_photo(): return link.exchange("read_photo",[])
func app_frame(): return link.exchange("app_frame",[])
func app_pointer(event,point,keys): return link.exchange("app_pointer",[event,point,keys])
func cancel_photo(): link.exchange("cancel_photo",[])
