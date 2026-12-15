extends "res://qa/editor_test.gd"

func exercise():
    await boot()
    desk=game.modules.editor
    save("island.ts","// Morning tide\nexport const period = 12.42\nexport function waterLevel(hour: number) {\n  const t = hour * 2 * Math.PI / period\n  return Math.round(100 * Math.cos(t))\n}\n")
    game.open("editor",{"relative":"island.ts"})
    if not await until(READY,8000):await done();return
    var island=game.modules.island_view
    island.toggle()
    island._seat()
    await create_timer(.4).timeout
    island._mirror()
    await create_timer(.48).timeout
    var results=Image.create(4*340,3*614,false,Image.FORMAT_RGB8)
    for i in 12:
        var angle:float=[-1.43,-1.21,-.95,-.73,-.52,.52,.74,.89,1.1,1.3,1.47,1.68][i]
        var stage=game.stage
        stage.work_view.yaw=stage.nodes.shore_desk.rotation.y+angle
        stage.work_view.pitch=24.
        stage.work_view.distance=6.47
        stage.snap_view()
        await create_timer(.22).timeout
        await RenderingServer.frame_post_draw
        var img=island.view.get_texture().get_image()
        img.resize(340,614,Image.INTERPOLATE_LANCZOS)
        img.convert(Image.FORMAT_RGB8)
        results.blit_rect(img,Rect2i(Vector2i.ZERO,img.get_size()),Vector2i((i%4)*340,(i/4)*614))
    results.save_png(OUT+"seat_angles.png")
    await done()

