extends "res://qa/ui_test.gd"
## Bake previews from real rooms in a temporary island. Run -- bake to write
## the three contact sheets, otherwise keep QA screenshots under target.
const House=preload("res://runtime/project_home.gd")
const THUMB=Vector2i(480,302)
func exercise():
    await boot()
    var stage=game.stage
    var bake="bake" in OS.get_cmdline_user_args()
    var land="bay_"+db.native.uid()
    var info={"name":"Gallery","style":"coral","created":Time.get_unix_time_from_system()}
    var issue:String=db.change({"islands":{land:info}})
    check(not issue,"New island for room renders")
    game.ui.visible=false
    stage.player.hide()
    for i in 3:
        var atlas:=Image.create_empty(THUMB.x*3,THUMB.y*2,false,Image.FORMAT_RGB8)
        var good:=true
        for paint in 6:
            if not bake and paint>0:break
            db.area=land
            var shell=House.outside(db,"gallery",Vector2(-6,-5),0.,paint,i)
            var patch=House.new().furnish(db,shell,i)
            var remove:=[]
            for item in db.objects.values():
                if item.id=="gallery" or item.area=="gallery":remove.append(item.id)
            if remove:patch.remove=remove
            issue=db.change(patch)
            check(not issue,House.LABELS[i]+" · "+str(paint)+" · "+issue)
            if issue:good=false;break
            stage.arrive("gallery",Vector2(0.,3.8),PI)
            stage.editing=true
            stage.plan_center=Vector2(0.,-.18)
            stage.plan_zoom=17.85
            stage.plan_pitch=47.
            stage.snap_view()
            await create_timer(.23).timeout
            await RenderingServer.frame_post_draw
            var img=root.get_texture().get_image()
            if paint==0:img.save_png(OUT+"room_plan_"+str(i)+".png")
            img.convert(Image.FORMAT_RGB8)
            img.resize(THUMB.x,THUMB.y,Image.INTERPOLATE_LANCZOS)
            atlas.blit_rect(img,Rect2i(Vector2i.ZERO,THUMB),Vector2i(paint%3,paint/3)*THUMB)
        if bake and good:check(atlas.save_jpg("res://assets/art/plans/"+str(i)+".jpg",.94)==OK,"Wrote "+House.LABELS[i])
    await done()

