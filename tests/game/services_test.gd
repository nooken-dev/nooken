extends SceneTree
## Real isolated island records. No device discovery, external app or network IO.
class Profile extends "res://runtime/state.gd":
    func _setup_info()->Dictionary:
        return {"studio":root.path_join("Studio"),"apps":{"codex":false,"t3":false,"editor":""}}

var db:=Profile.new()
var service:=preload("res://runtime/services.gd").new()
var notices:=[]
var arrivals:=[]
var changes:=0
var checks:=0
var failures:=0

func _initialize():
    var folder:=OS.get_environment("NOOKEN_QA_PROFILES")
    if not folder.is_absolute_path():folder=ProjectSettings.globalize_path("res://../target/services").simplify_path()
    var path:=folder.path_join("profile-%s-%s"%[Time.get_ticks_usec(),randi()])
    var issue:=db.setup(path)
    check(issue.is_empty(),"Isolated profile starts "+issue)
    if not issue:
        check(not db.change(db.pocket_resize(10)),"Reserve six slots for the delivery fixtures")
        db.settings.souvenirs=true
        service.setup(db,false)
        deliveries()
        locations()
        direct_drop_undo()
        missing_welcome()
    print("SERVICE QA: ",checks," checks, ",failures," failures")
    service.free()
    quit(1 if failures else 0)

func check(condition:bool,message:String):
    checks+=1
    if condition:print("PASS ",message)
    else:
        failures+=1
        printerr("FAIL ",message)

func missing_welcome():
    db.settings.erase("souvenirs")
    service.first_install=true
    deliver("bag",[file("paper","Already here.txt")])
    check(service.first_install and not db.settings.has("souvenirs"),"A user delivery during recovery cannot skip the welcome set")
    service._welcome_started=true
    service.pending={"holder":"bag","id":"gift_letter","quiet":true}
    service._delivered({"error":"Not enough space."})
    check(not service.first_install and not db.settings.has("souvenirs"),"One failed starter item remains eligible for a fresh attempt")
    service.first_install=true
    for id in service.WELCOME_IDS:
        var o:=db.file_item(file("paper",id+".txt"))
        o.id=id
        db.change({"put":[db.incoming(o)]})
    check(not db.shelve({"gift_letter":db.parent("gift_letter")}),"A starter item may move to the archive during recovery")
    service._souvenirs()
    check(not service.first_install and db.settings.souvenirs and not service.deliveries,"Existing and archived starter files are never replaced")

func file(kind:String,label:String)->Dictionary:
    return {"kind":kind,"name":label,"filename":label,"asset":db.native.uid(),"bytes":64}

func deliver(holder:String,items:Array):
    service.pending={"holder":holder}
    service._delivered({"items":items})

func deliveries():
    service.notice.connect(func(message,_icon):notices.append(message))
    service.arrived.connect(func(holder,items):arrivals.append([holder,items]))
    service.inventory_changed.connect(func():changes+=1)
    var before:=db.revision
    deliver("daylight",[file("paper","Letter.txt"),file("photo","Gulls.png"),file("photo","Pier.png")])
    check(db.revision==before+1 and changes==1,"Mixed batch commits and announces inventory exactly once")
    check(notices==["1 in The first day · 2 in Pockets"],"Counts distinguish a full photo stand from pocket fallback")
    check(arrivals.size()==1 and arrivals[0][0]=="daylight" and arrivals[0][1].size()==1 and arrivals[0][1][0].name=="Gulls.png",
        "A rejected first item leaves the stand free for the first photo")
    var pockets:=db.inside("bag")
    check(pockets.any(func(o):return o.name=="Letter.txt") and pockets.any(func(o):return o.name=="Pier.png"),
        "Both the incompatible document and excess photo go to distinct pocket slots")
    var occupied:=[]
    var limit:=int(db.spec("sort_machine").capacity)
    for slot in limit:
        if slot in [1,limit-2]:continue
        occupied.append(db.at_slot(db.create("link"),"sort_machine",slot))
    check(not db.change({"put":occupied}),"Seed a sorter with scattered free slots")
    var trio:=[file("paper","One.txt"),file("paper","Two.txt"),file("paper","Three.txt")]
    deliver("sort_machine",trio)
    var event:Array=arrivals.back()
    check(event[0]=="sort_machine" and event[1].size()==2 and event[1][0].slot==1 and event[1][1].slot==limit-2,
        "Only the two objects in the real tray reach its arrival event")
    check(notices.back()=="2 in Post sorter · 1 in Pockets" and changes==2,"A split delivery reports each count")
    deliver("sort_machine",[file("paper","Overflow.txt")])
    check(arrivals.size()==2 and notices.back()=="Overflow.txt · Pockets","A full tray gets no phantom arrival")
    deliver("removed_tray",[file("paper","A.txt"),file("paper","B.txt")])
    check(arrivals.size()==2 and notices.back()=="2 items · Pockets","A removed tray quietly falls back to pockets")
    service.pending={"holder":"pocket_usb","id":"fixed_gift","quiet":true}
    service._delivered(file("paper","Quiet.txt"))
    check(arrivals.size()==2 and notices.size()==4 and changes==5 and db.objects.fixed_gift.holder=="pocket_usb",
        "Quiet deliveries preserve their stable ID, inventory signal and destination")
    service.pending={"holder":"pocket_usb","id":"trunk"}
    service._delivered(file("paper","Rejected.txt"))
    check(arrivals.size()==2 and notices.size()==5 and changes==5 and db.objects.trunk.kind=="case",
        "A rejected commit never signals a successful arrival or inventory change")

func locations():
    check(db.location("fixed_gift")=="USB drive in pockets","A directly carried drive stays concise")
    check(not db.transfer("pocket_usb","trunk") and db.location("fixed_gift")==("USB drive · Travel chest · " + db.title("bay")),
        "A nested file names both the drive and the case to visit")
    check(not db.transfer("trunk","bag") and db.location("fixed_gift")=="USB drive · Travel chest in pockets",
        "Moving the case carries the full location with it")
    check(not db.transfer("fixed_gift","press_gallery_stick") and db.location("fixed_gift")=="USB drive · Bottom shelf · Display rack · The Bindery",
        "Files in a displayed drive show the physical shelf and room")
    var bar:=db.pocket_bar()
    var fillers:=[]
    for slot in bar.size():
        if not bar[slot]:fillers.append(db.at_slot(db.create("usb"),"bag",slot))
    check(not db.change({"put":fillers}),"Fill each remaining numbered slot")
    bar=db.pocket_bar()
    var unnumbered:=db.UNNUMBERED_POCKETS
    check(db.transfer("fixed_gift","bag")==db.POCKET_FULL,"Numbered slots keep their capacity")
    check(not db.transfer_to_pockets("fixed_gift") and db.parent("fixed_gift")==unnumbered
        and db.location("fixed_gift")=="Pockets" and db.pocket_bar()==bar,"A direct move keeps the file in Pockets when the slots are full")
    check(not db.transfer("fixed_gift","press_gallery_stick"),"Return the file to its drive for a batch move")
    var moved:=db.transfer_files({"fixed_gift":"press_gallery_stick","frame":unnumbered},"bag")
    check(moved.get("items",[]).size()==1 and db.parent("fixed_gift")==unnumbered and db.pocket_bar()==bar,
        "A batch move accepts overflow and keeps the existing Pockets entries in place")
    check(not db.transfer("trunk",unnumbered),"Clear one numbered slot for a split delivery")
    deliver("bag",[file("paper","Slot.txt"),file("paper","Without a slot.txt")])
    check(notices.back()=="2 items · Pockets" and db.inside("bag").any(func(o):return o.name=="Slot.txt")
        and db.inside(unnumbered).any(func(o):return o.name=="Without a slot.txt"),"One notice covers both kinds of Pockets placement")
    var print_copy:=db.incoming(db.file_item(file("photo","Replacement.png")))
    check(not db.change({"put":[print_copy]}) and not db.transfer(print_copy.id,"daylight",true)
        and db.parent("fixed_gift")==unnumbered and db.inside(unnumbered).any(func(o):return o.name=="Gulls.png" and o.slot==print_copy.slot),
        "A media swap uses the unnumbered slot vacated by the replacement")

func direct_drop_undo():
    var bar:=db.pocket_bar()
    var names:=["Dropped one.txt","Dropped two.txt"]
    var items:=[file("paper",names[0]),file("paper",names[1])]
    service.commit_delivery({"items":items},{"holder":"bag",
        "spot":{"area":"bay","yaw":0.,"floor":Vector2(-1.15,4.95)}})
    var copies:=db.objects.values().filter(func(o):return o.get("filename","") in names)
    var landed:bool=copies.size()==2 and copies.all(func(o):return not o.holder)
    check(landed,"A real landing creates both copies even with all numbered slots occupied")
    if not landed:return
    check(not db.undo() and db.pocket_bar()==bar and copies.all(func(o):
        return db.parent(o.id)==db.UNNUMBERED_POCKETS and db.objects[o.id].asset==o.asset),
        "One undo keeps both copies and their asset identities in Pockets")
