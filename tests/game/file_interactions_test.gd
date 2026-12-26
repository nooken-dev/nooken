extends "res://qa/ui_test.gd"

const U := preload("res://ui/paint.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const FILENAME := "Island notes.md"
var _opened := ""
var _association := ""
var _links := ""


func _install_handler(directory: String) -> void:
    _association = directory
    var data := directory.path_join("applications")
    DirAccess.make_dir_recursive_absolute(data)
    OS.set_environment("XDG_DATA_HOME",directory)
    OS.set_environment("XDG_CONFIG_HOME",directory)
    OS.set_environment("XDG_DATA_DIRS",directory + ":/usr/share")
    _opened = directory.path_join("opened.txt")
    var record := directory.path_join("reader.py")
    _write(record,"""import os, sys, gi
gi.require_version('Gtk', '3.0')
from gi.repository import Gtk
title = 'Portal Markdown reader' if sys.argv[2].endswith('/Portal notes.md') else 'Island Markdown reader'
window = Gtk.Window(title=sys.argv[3] if len(sys.argv) > 3 else title)
window.set_default_size(360, 240)
window.connect('destroy', Gtk.main_quit)
with open(sys.argv[1], 'a') as log:
    print(sys.argv[2], file=log)
    print(os.environ.get('WAYLAND_DISPLAY', ''), file=log)
window.show_all()
Gtk.main()
""")
    _write(data.path_join("puffin-test-markdown.desktop"),
        "[Desktop Entry]\nType=Application\nName=QA Markdown reader\nMimeType=text/markdown;\n" +
        "DBusActivatable=true\nExec=/usr/bin/python3 \"%s\" \"%s\" %%f\n" % [record,_opened])
    _write(directory.path_join("mimeapps.list"),
        "[Default Applications]\ntext/markdown=puffin-test-markdown.desktop;\napplication/json=puffin-test-host.desktop;\n" +
        "x-scheme-handler/puffin-link=puffin-test-links.desktop;\n")
    _links = directory.path_join("links.jsonl")
    var linked := "/usr/bin/python3 \"%s\" \"%s\"" % [ProjectSettings.globalize_path("res://qa/fixtures/link_app.py"),_links]
    _write(data.path_join("puffin-test-links.desktop"),
        "[Desktop Entry]\nType=Application\nName=QA links\nMimeType=x-scheme-handler/puffin-link;\nExec=%s \"--name=QA links\" %%u\n" % linked)
    _write(data.path_join("puffin-test-sender.desktop"),
        "[Desktop Entry]\nType=Application\nName=QA sender\nExec=%s \"--name=QA sender\"\n" % linked)
    var host_opener := directory.path_join("wslview")
    _write(host_opener,"#!/bin/sh\ntouch '%s'\n" % directory.path_join("host-launched"))
    OS.execute("/bin/chmod",["700",host_opener])
    _write(data.path_join("puffin-test-host.desktop"),
        "[Desktop Entry]\nType=Application\nName=QA host opener\nMimeType=application/json;\nExec=\"%s\" %%f\n" % host_opener)


func _write(path: String, content: String) -> void:
    var output := FileAccess.open(path,FileAccess.WRITE)
    output.store_string(content)
    output.close()


func _job(operation: String, args: Dictionary) -> Dictionary:
    var reply: Array[Dictionary] = []
    game.service.request(operation,args,func(result: Dictionary): reply.append(result))
    var until := Time.get_ticks_msec() + 5000
    while reply.is_empty() and Time.get_ticks_msec() < until: await process_frame
    return reply[0] if reply else {"error":"Job timed out."}


func _opened_files(count: int) -> PackedStringArray:
    var paths := PackedStringArray()
    var until := Time.get_ticks_msec() + 5000
    while paths.size() < count and Time.get_ticks_msec() < until:
        if FileAccess.file_exists(_opened):paths = FileAccess.get_file_as_string(_opened).split("\n",false)
        if paths.size() < count:await process_frame
    return paths


func _reader_ready() -> int:
    var until := Time.get_ticks_msec() + 4500
    while Time.get_ticks_msec() < until:
        for slot: int in game.feeds.clients:
            var window: Dictionary = game.feeds.info(slot)
            if window.get("state") == "live" and window.get("title") == "Island Markdown reader": return slot
        await process_frame
    return -1


func _reject_host_opener() -> void:
    var document := _association.path_join("Host only.json")
    _write(document,"{\"enabled\":true}\n")
    check(game.monitors.workspace.open_path(document),"Check the registered JSON handler")
    var refused := false
    var until := Time.get_ticks_msec()+5000
    while Time.get_ticks_msec() < until:
        var window: Dictionary = game.feeds.info(game.monitors.selected)
        if window.get("kind") == "default_app" and window.get("state") == "error":
            refused = true
            break
        await process_frame
    check(refused and not FileAccess.file_exists(_association.path_join("host-launched")),
        "A host-only association reports an error without invoking the host opener")


func _terminal_launches(document: String) -> void:
    var script := _association.path_join("openprobe")
    var session := _association.path_join("terminal.env")
    var record := _association.path_join("terminal-opened.txt")
    var reader := _association.path_join("reader.py")
    var portal_file := _association.path_join("Portal notes.md")
    _write(portal_file,"# Portal sample\n")
    _write(script,"""#!/bin/sh
printf '%%s\\n' "$WAYLAND_DISPLAY" "$DISPLAY" "$XAUTHORITY" "$DBUS_SESSION_BUS_ADDRESS" > '%s'
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \\
    --method org.freedesktop.DBus.GetId >> '%s'
/usr/bin/python3 '%s' '%s' '%s' 'Wayland from Terminal' &
GDK_BACKEND=x11 /usr/bin/python3 '%s' '%s' '%s' 'X11 from Terminal' &
xdg-open '%s' &
gio open '%s' &
/usr/bin/python3 -c 'import sys; from gi.repository import Gio; Gio.AppInfo.launch_default_for_uri(Gio.File.new_for_path(sys.argv[1]).get_uri(), None)' '%s' &
wait
""" % [session,session,reader,record,document,reader,record,document,document,document,portal_file])
    OS.execute("/bin/chmod",["700",script])
    OS.set_environment("PATH",_association+":"+OS.get_environment("PATH"))
    var workspace = game.monitors.workspace
    check(workspace.launch("terminal",workspace.launch_owner(),true),"Open the game’s Terminal")
    var terminal := -1
    var until := Time.get_ticks_msec()+6000
    while terminal < 0 and Time.get_ticks_msec() < until:
        for slot: int in game.feeds.clients:
            var info: Dictionary = game.feeds.info(slot)
            if info.get("kind") == "terminal" and info.get("state") == "live": terminal = slot
        await process_frame
    check(terminal >= 0,"Terminal maps its own managed window")
    if terminal < 0: return
    check(game.feeds.focus(terminal),"Focus the terminal’s private input seat")
    var keys := "OPENPROBE".to_ascii_buffer()
    keys.append(13)
    for key in keys:
        for down in [true,false]:
            db.native.desktop_key(terminal,key,0,down,0,false)
            await process_frame

    var counts := {}
    until = Time.get_ticks_msec()+6000
    while Time.get_ticks_msec() < until:
        counts.clear()
        for slot: int in game.feeds.clients:
            var info: Dictionary = game.feeds.info(slot)
            var title: String = info.get("title","")
            if info.get("state") == "live" and (info.get("opener") or title == "Portal Markdown reader"):
                counts[title] = int(counts.get(title,0))+1
        if counts.get("Island Markdown reader",0) == 2 and counts.has("Wayland from Terminal") \
            and counts.has("X11 from Terminal") and counts.has("Portal Markdown reader"): break
        await process_frame
    check(counts.has("Wayland from Terminal"),"A direct Wayland command creates a managed window")
    check(counts.has("X11 from Terminal"),"An X11 command creates a managed window through private Xwayland")
    check(counts.get("Island Markdown reader",0) == 2,"xdg-open and gio open create managed document windows")
    check(counts.has("Portal Markdown reader"),"A GIO file-open request through the private portal creates a managed window")
    var environment := FileAccess.get_file_as_string(session).split("\n",false)
    check(environment.size() == 5 and environment[0].ends_with("/wayland") and environment[1] != OS.get_environment("DISPLAY")
        and environment[2] != OS.get_environment("XAUTHORITY") and environment[3].begins_with("unix:")
        and environment[3] != OS.get_environment("DBUS_SESSION_BUS_ADDRESS") and environment[4].begins_with("('"),
        "Terminal inherits a private display, Xwayland cookie and working D-Bus session")


func _link_events(event: String, app: String, count: int) -> Array[Dictionary]:
    var found: Array[Dictionary] = []
    var until := Time.get_ticks_msec()+8000
    while found.size() < count and Time.get_ticks_msec() < until:
        found.clear()
        for line in FileAccess.get_file_as_string(_links).split("\n",false) if FileAccess.file_exists(_links) else []:
            var entry: Dictionary = JSON.parse_string(line)
            if entry.event == event and entry.name == app: found.append(entry)
        if found.size() < count: await process_frame
    return found


func _live_window(title: String) -> int:
    var until := Time.get_ticks_msec()+6000
    while Time.get_ticks_msec() < until:
        for slot: int in game.feeds.clients:
            var info: Dictionary = game.feeds.info(slot)
            if info.get("state") == "live" and info.get("title") == title: return slot
        await process_frame
    return -1


func _app_links() -> void:
    var workspace = game.monitors.workspace
    var kinds := {}
    for entry: Array in Apps.entries(): kinds[entry[1]] = entry[0]
    check(kinds.has("QA sender") and workspace.launch(kinds["QA sender"],workspace.launch_owner(),true),"Open an app that sends links")
    var senders := await _link_events("start","QA sender",1)
    var sender := await _live_window("QA sender")
    check(senders.size() == 1 and sender >= 0,"The sender maps its own window")
    if senders.is_empty() or sender < 0: return
    await _send_link(senders[0].folder,sender,1,"A link starts its app with the profile from the app picker")
    var target := await _live_window("QA links")
    if target < 0: return
    game.feeds.close_app(target)
    var until := Time.get_ticks_msec()+6000
    while game.feeds.info(target).get("title") == "QA links" and Time.get_ticks_msec() < until: await process_frame
    check(workspace.launch(kinds["QA links"],workspace.launch_owner(),true),"Open the same app from the picker")
    check((await _link_events("start","QA links",2)).size() == 2 and await _live_window("QA links") >= 0,"The app maps its own window")
    await _send_link(senders[0].folder,sender,2,"A link reaches the copy opened from the picker")
    check((await _link_events("start","QA links",2)).size() == 2,"The link starts no other copy")


func _send_link(folder: String, sender: int, count: int, message: String) -> void:
    var link := "puffin-link://sign-in/%d" % count
    game.monitors.workspace.attach(game.feeds.info(sender).token)
    await process_frame
    _write(folder.path_join("open"),link)
    var received := await _link_events("link","QA links",count)
    check(received.size() == count and received[-1].link == link and "/sessions/" in received[-1].folder,message)
    var target := await _live_window("QA links")
    var until := Time.get_ticks_msec()+3000
    while game.monitors.selected != target and Time.get_ticks_msec() < until: await process_frame
    check(target >= 0 and game.monitors.selected == target,"Link %d brings its app forward" % count)


func _point(id: String) -> Vector2:
    return game.stage.camera.unproject_position(game.stage.boxes[id].center)


func _button(panel: Control, label: String) -> Button:
    for button in panel.find_children("*","Button",true,false):
        if button.text == label:return button
    return null


func exercise() -> void:
    root.size = Vector2i(1920,1080)
    var profile := profile_root().path_join("file-actions-%d" % Time.get_ticks_usec())
    var native_open := OS.get_name() == "Linux"
    if native_open:_install_handler(profile.path_join("association"))
    await boot(profile.path_join("island"))
    game.force_input = true
    var result := await _job("import",{"name":FILENAME,"text":"# Bay\n"})
    check(not result.has("error"),"Import a Markdown file into the island vault")
    if result.has("error"):
        await done()
        return
    var item: Dictionary = db.file_item(result)
    var id: String = item.id
    var land := "bay_" + str(db.native.uid())
    item.merge({"area":land,"x":0.,"z":-2.},true)
    check(not db.change({"islands":{land:{"name":"File actions","style":"alpine"}},"put":[item]}),"Leave the file on the floor")
    game.stage.arrive(land,Vector2.ZERO,PI)
    game.stage.pitch = 42.
    game.stage.zoom = 13.
    game.stage.snap_view()
    await process_frame
    check(game.stage.pick(_point(id)) == id,"The floor file is under the pointer")

    if native_open:
        await hit(_point(id))
        var slot := await _reader_ready()
        check(slot >= 0,"Left-click opens a rendered Markdown app window inside Landside")
        var opened := await _opened_files(2)
        check(opened.size() == 2 and opened[0].get_file() == FILENAME and opened[0].begins_with(db.root)
            and opened[1] != OS.get_environment("WAYLAND_DISPLAY") and opened[1].ends_with("/wayland"),
            "The default app receives the island copy on a private display")
        if slot >= 0:
            game.feeds.close_app(slot)
            game.monitors.leave()

    for size in [Vector2i(1920,1080),Vector2i(1000,654)]:
        root.size = size
        await process_frame
        for appearance in ["light","dark"]:
            U.apply_theme(appearance)
            await hit(_point(id),MOUSE_BUTTON_RIGHT)
            await create_timer(.26).timeout
            var panel := game.ui.overlay.find_child("FileDetails",true,false) as Control
            check(game.mode == "item" and game.args.id == id and panel != null,
                "Right-click opens the standalone file popup at %s in %s" % [size,appearance])
            if panel:
                check(root.get_visible_rect().grow(1).encloses(panel.get_global_rect()),"File details fit inside the viewport")
                check(not _button(panel,"Read text") and not _button(panel,"Version history"),"File details omit text and history viewers")
                check(not _button(panel,"Attach to Codex"),"File details omit the removed built-in chat action")
                for label in ["Open in default app","Hold","Pocket","Rename","Archive","Move"]:
                    var action := _button(panel,label)
                    var style := action.get_theme_stylebox("normal") as StyleBoxFlat if action else null
                    check(style and style.border_width_top > 0,"%s uses an outlined action" % label)
                if DisplayServer.get_name() != "headless" and "--capture-file-details" in OS.get_cmdline_user_args():
                    await capture("file-details-%d-%s" % [root.size.x,appearance])
                await keyboard(KEY_TAB)
                var focused := root.gui_get_focus_owner()
                check(game.mode == "item" and focused and panel.is_ancestor_of(focused),"Tab stays in file details")
            await keyboard(KEY_ESCAPE)
            check(not game.mode,"Escape closes file details")
    if native_open:
        check(FileAccess.get_file_as_string(_opened).split("\n",false).size() == 2,"Inspecting a file does not launch it")
        # The display server owns the real mouse position, even during viewport input replay.
        game.mouse_id = id
        await keyboard(KEY_E)
        check((await _opened_files(4)).size() == 4 and not game.mode,"E opens the file without a popup")
        game.monitors.leave()
    game.mouse_id = id
    await keyboard(KEY_F)
    check(game.mode == "item" and game.args.id == id,"F opens file details from the keyboard")
    var open := game.ui.overlay.find_child("OpenFile",true,false) as Button
    if open and native_open:
        await click(open)
        check((await _opened_files(6)).size() == 6 and not game.mode,"Open in default app launches the same handler")
    var original := await _job("read",{"asset":item.asset})
    var changed := await _job("write",{"asset":item.asset,"text":"# New notes\n","hash":original.get("hash","")})
    check(not changed.has("error") and not DirAccess.dir_exists_absolute(db.root.path_join("Objects").path_join(item.asset).path_join("Versions")),
        "Saving the file does not create version history")
    if native_open:
        var document: String = db.root.path_join("Objects").path_join(item.asset).path_join("content").path_join(FILENAME)
        await _terminal_launches(document)
        await _app_links()
        await _reject_host_opener()
    await done()
