extends SceneTree
## The bundled test picture is an ordinary local image. Repeated crops cover
## movement in both directions, including the largest cached photo size.
const Photo := preload("res://patterns/photo.gd")


func _initialize() -> void:
    var source := Image.new()
    if source.load_jpg_from_buffer(FileAccess.get_file_as_bytes("res://art/samples/Spring.bin")) != OK:
        quit(1)
        return
    for side in [768,1536,3072]:
        var data := source.duplicate() as Image
        data.resize(side,side,Image.INTERPOLATE_BILINEAR)
        var times := []
        for i in 49:
            var rect := Photo.crop(data.get_size(), Vector2(.0,-.07), 1.+(i%4)*.0625)
            var t := Time.get_ticks_usec()
            var value := Photo.convert(data, "North Point",rect)
            if not Photo.Design.valid(value):
                quit(1)
                return
            if i >= 3:
                times.push_back((Time.get_ticks_usec()-t)*.001)
        times.sort()
        print("Photo at ",side,"px, median ",times[23]," ms, p95 ",times[43]," ms")
    quit()
