extends "res://qa/carry_test.gd"
## Place actual photos, tapes and a drive at equal XZ positions on three
## different boards. Both the rack close-up and island use the real transforms.
const ID="window_shelf"
var rack
var parent
var original_photo:=""

func wait_ui(t:=.19):
    await create_timer(t).timeout
    await RenderingServer.frame_post_draw

func at(point:Vector3)->Vector2:
    return rack.view.global_position+rack.view.project(point)

func on_shelf(id:String)->Vector2:
    var height=db.spec(id).size[2]*.5
    return at(rack.view.pieces[id].transform*Vector3(0.,height,0.))

func in_bag(id:String)->Vector2:
    return rack.controls[id].get_global_rect().get_center()

func put(p0:Vector2,p1:Vector2):
    await move(p0)
    await button(p0,true)
    await move(p0.lerp(p1,.42),true)
    await move(p1,true)
    await wait_ui(.06)
    await button(p1,false)
    await wait_ui()

func exercise():
    var second="--restore" in OS.get_cmdline_user_args()
    var path=profile_root().path_join("display_check.txt")
    var dir=FileAccess.get_file_as_string(path) if second else ""
    await boot(dir)
    if not second:prepare_pockets(["gift_tape","gift_record","frame","gift_snap","gift_letter"])
    c=game.carry
    stage=game.stage
    rack=game.modules.display
    suffix="_small" if root.size.x<1200 else ""
    if second:
        check(db.objects.has(ID) and db.mounted(ID).size()==7,"Seven placements return from disk")
        if not failures:
            var photo=db.objects.gift_snap
            check(photo.on==ID and is_equal_approx(photo.y,1.02) and photo.z<0. and photo.x<-.4,"Remember shelf, offset and depth")
            check(FileAccess.file_exists(db.image_path(photo)),"The mounted photo still has its own image")
            check(is_equal_approx(db.objects[ID].yaw,-.49) and db.objects.gift_tape.on==ID,"Rack orientation persisted")
            game.use(ID)
            await wait_ui(.44)
            check(rack.view.pieces.size()==7 and rack.view.pieces.gift_snap.get_node("Screen").material_override!=null,"Reconstruct all three-dimensional contents and real picture")
        await done()
        return
    var note=FileAccess.open(path,FileAccess.WRITE)
    note.store_string(db.root)
    note.close()
    parent=db.create("display_rack",ID,Vector2(13.6,6.),.23,0)
    var extra=db.create("tuner","tuner_one",Vector2.ZERO,0.,3)
    extra.holder="bag"
    extra.slot=db.next_slot("bag")
    var plant=db.create("plant","sprout_pot",Vector2.ZERO,0.,1)
    plant.holder="bag"
    plant.slot=extra.slot+1
    var result=db.change({"put":[parent,plant,extra]})
    check(result.is_empty(),"Place a new rack and two accessories  "+result)
    if failures:await done();return
    stage.arrive("bay",Vector2(12.88,8.05),PI)
    stage.pitch=18.
    stage.zoom=7.
    stage.orbit=.23
    stage.snap_view()
    await wait_ui(.48)
    var support=db.world_transform(parent)
    var site=plane(support*Vector3(0.,.46,0.))
    check(stage.pick(site)==ID,"Empty openings belong to the display")
    await hit(site)
    await wait_ui(.4)
    check(game.mode=="display" and rack.view,"Open a rack from the island")
    if failures:await done();return
    check(rack.controls.has("gift_snap") and rack.controls.has("frame") and not rack.controls.has("travel"),"Choose files and small props, leave bulky items in Pockets")
    original_photo=FileAccess.get_sha256(db.image_path(db.objects.gift_snap))
    for entry in [["gift_tape",.30],["gift_snap",1.02],["pocket_usb",1.74]]:
        var id=entry[0]
        var h=float(entry[1])
        await put(in_bag(id),at(Vector3(-.52,h+.18,0.)))
        var o:Dictionary=db.objects[id]
        check(o.on==ID and is_equal_approx(o.y,h) and absf(o.x+.52)<.014 and is_zero_approx(o.z),"Place "+id+" at height "+str(h))
        if failures:
            print("Failed pose ",o," detail=",rack.detail.text," selected ",rack.selected)
            await capture("inspect_failed"+suffix)
            await done()
            return
    check(db.location("gift_snap").begins_with("Middle shelf"),"The locator describes a real tier")
    var previous=db.revision
    await put(in_bag("frame"),at(Vector3(.42,.51,0.)))
    check(db.objects.frame.holder=="bag" and db.revision==previous and "tall" in rack.detail.text,"A frame cannot intersect the board above")
    await put(in_bag("gift_letter"),on_shelf("gift_snap"))
    check(db.objects.gift_letter.holder=="bag" and db.revision==previous,"Two files cannot share the same physical volume")
    await hit(in_bag("tuner_one"))
    await hit(at(Vector3(.43,1.24,0.)))
    await wait_ui()
    check(db.objects.tuner_one.on==ID and db.objects.tuner_one.y==1.02,"Click from Pockets, then click the target shelf")
    await put(on_shelf("pocket_usb"),at(Vector3(.51,.40,0.)))
    check(is_equal_approx(db.objects.pocket_usb.y,.30),"Rearrange in depth without intermediate pickups")
    await click(rack.undo_btn)
    await wait_ui()
    check(is_equal_approx(db.objects.pocket_usb.y,1.74),"Undo the rearrangement")
    await keyboard(KEY_Y,true)
    await wait_ui()
    check(is_equal_approx(db.objects.pocket_usb.y,.30),"Redo an arrangement")
    await put(on_shelf("gift_tape"),rack.bag.get_global_rect().get_center())
    check(db.objects.gift_tape.holder=="bag" and rack.controls.has("gift_tape"),"Drag the videotape back to Pockets")
    await keyboard(KEY_Z,true)
    await wait_ui()
    check(db.objects.gift_tape.on==ID,"Restore the videotape by shortcut")
    await put(in_bag("frame"),at(Vector3(-.44,1.90,0.)))
    check(db.objects.frame.on==ID,"Use the top shelf for a tall item")
    await put(in_bag("sprout_pot"),at(Vector3(.53,2.0,0.)))
    check(db.objects.sprout_pot.on==ID,"Add a live plant beside the frame")
    await put(in_bag("gift_record"),at(Vector3(.03,.48,0.)))
    check(db.objects.gift_record.on==ID,"Place a record between the tape and the drive")
    if failures:await capture("inspect_failed"+suffix);await done();return
    var pos=on_shelf("gift_snap")
    await move(pos)
    await button(pos,true)
    await move(pos+Vector2(15,0),true)
    await move(pos,true)
    await button(pos,true,MOUSE_BUTTON_WHEEL_UP)
    await button(pos,false,MOUSE_BUTTON_WHEEL_UP)
    await button(pos,false)
    await wait_ui()
    check(db.objects.gift_snap.z<0. and db.objects.gift_snap.x<-.4,"Wheel changes local depth without changing tier or lateral spot")
    var before_insert=db.revision
    await put(on_shelf("gift_snap"),on_shelf("frame"))
    check(db.objects.gift_snap.holder=="frame" and rack.view.pieces.frame.get_node("Screen").material_override!=null,"Frame a real photo on the rack")
    await keyboard(KEY_Z,true)
    await wait_ui()
    check(db.objects.gift_snap.on==ID and db.revision==before_insert+2,"Undo a frame insertion")
    await put(on_shelf("gift_tape"),on_shelf("pocket_usb"))
    check(db.objects.gift_tape.holder=="pocket_usb" and db.objects.pocket_usb.on==ID,"Move a tape directly into a drive on display")
    await keyboard(KEY_Z,true)
    await wait_ui()
    if failures:await done();return
    await hit(on_shelf("pocket_usb"))
    await keyboard(KEY_R)
    await wait_ui()
    check(is_equal_approx(db.objects.pocket_usb.yaw,-PI*.5),"Rotate in place with the keyboard")
    await keyboard(KEY_Z,true)
    await wait_ui()
    await click(rack.face_btn)
    await wait_ui(.52)
    check(rack.view.rear and rack.view.hit(on_shelf("gift_snap")-rack.view.global_position)=="gift_snap","Use the back of the display")
    await keyboard(KEY_V)
    await wait_ui(.5)
    await hit(on_shelf("gift_snap"))
    await wait_ui()
    check(rack.selected=="gift_snap","Select a real photo by clicking its 3D bounds")
    await capture("display_case"+suffix)
    await click(rack.use_btn)
    await wait_ui(.3)
    check(game.mode=="photo","Open the actual picture from the shelf")
    game.close_all()
    await wait_ui(.28)
    check(FileAccess.get_sha256(db.image_path(db.objects.gift_snap))==original_photo,"Moving the print never changes its pixels")
    for id in ["gift_tape","gift_snap","gift_record","frame","tuner_one"]:
        var hit_id=stage.pick(pixel(id))
        check(hit_id==id,"Pick "+id+" through the open front   "+hit_id)
    await capture("display_scene"+suffix)
    var before=db.world_transform(db.objects.gift_snap)
    var moved=parent.duplicate(true)
    moved.yaw=-.49
    moved.x=14.
    check(db.change({"put":[moved]},true).is_empty(),"Move and rotate the full display")
    var changed=db.world_transform(db.objects.gift_snap)
    check(not changed.is_equal_approx(before) and changed.origin.distance_to(stage.nodes.gift_snap.position)<.012,"Mounted meshes follow their physical support")
    await done()

