extends RefCounted
## Test capture of the game viewport including the overlapping native child.
## WebView2's own CapturePreview handles GPU compositing of the web content.
static func save(target:Node, module, file:String, output:String)->bool:
    var path=target.db.root.path_join(file)
    var reply:Dictionary=module.command("capture")
    if reply.has("error"):return false
    for i in 50:
        await target.get_tree().create_timer(.042).timeout
        if not FileAccess.file_exists(path):continue
        var stream=FileAccess.open(path,FileAccess.READ)
        if not stream:continue
        var raw=stream.get_buffer(stream.get_length())
        stream.close()
        if raw.size()<128 or raw.decode_u32(raw.size()-8)!=0x444e4549:continue
        var child=Image.new()
        if child.load_png_from_buffer(raw)!=OK:return false
        await RenderingServer.frame_post_draw
        var vp=target.get_viewport().get_texture().get_image()
        var b:Rect2i=module.last_bounds
        if b.size!=child.get_size() or target.get_window().size!=vp.get_size():
            printerr("Mismatched child bounds ",b," to ",child.get_size()," or viewport ",vp.get_size())
            return false
        child.convert(vp.get_format())
        vp.blit_rect(child,Rect2i(Vector2i.ZERO,b.size),b.position)
        return vp.save_png(output)==OK
    return false

