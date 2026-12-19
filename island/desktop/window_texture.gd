extends Texture2DRD
## A native-resolution RGBA texture, shared by flat and 3D views.
## Linux and macOS can upload a changed region into the existing texture.
const USAGE := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
const DEST := USAGE | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT

var sequence := 0
var patch_count := 0
var _storage := RID()
var _upload_lock := Mutex.new()
var _completed_upload := {}


static func supported() -> bool:
    if OS.get_environment("PUFFIN_WINDOW_DAMAGE")=="0":
        return false
    if OS.get_name()!="Linux" and not RenderingServer.is_on_render_thread():
        return false
    var rd := RenderingServer.get_rendering_device()
    return rd != null and rd.texture_is_format_supported_for_usage(RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM,DEST)


static func _create(rd:RenderingDevice, size:Vector2i, data:PackedByteArray, target:bool) -> RID:
    var description := RDTextureFormat.new()
    description.width = size.x
    description.height = size.y
    description.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
    description.usage_bits = DEST if target else USAGE
    if target:
        # Canvas items sample the original bytes. Spatial materials also need
        # an sRGB view for their linear lighting pipeline.
        description.add_shareable_format(description.format)
        description.add_shareable_format(RenderingDevice.DATA_FORMAT_R8G8B8A8_SRGB)
    return rd.texture_create(description,RDTextureView.new(),[data])


func upload(packet:Array) -> bool:
    if not _write(packet,sequence): return false
    confirm_upload(packet)
    return true


func queue_upload(packet:Array) -> void:
    # The queued command holds the texture through close and resize, even
    # if the feed drops the pending frame before the renderer runs it.
    RenderingServer.call_on_render_thread(_upload_on_renderer.bind(packet,sequence,self))


func _upload_on_renderer(packet:Array, previous:int, _keepalive:RefCounted) -> void:
    var start := Time.get_ticks_usec()
    var written := _write(packet,previous)
    var metadata := packet.duplicate()
    # Let the native bridge reuse the pixel array after upload. The game
    # only needs the frame metadata and the number of transferred bytes.
    metadata[1] = packet[1].size()
    var elapsed := Time.get_ticks_usec()-start
    _upload_lock.lock()
    _completed_upload = {"packet":metadata,"written":written,"upload_usec":elapsed}
    _upload_lock.unlock()


func take_upload() -> Dictionary:
    _upload_lock.lock()
    var result := _completed_upload
    _completed_upload = {}
    _upload_lock.unlock()
    return result


func update_full(packet:Array) -> bool:
    var size:Vector2i = packet[0]
    var image := Image.create_from_data(size.x,size.y,false,Image.FORMAT_RGBA8,packet[1])
    if not image: return false
    # The standard ImageTexture upload also works on this texture's view.
    # A full-frame video update does not need a separate damage command.
    RenderingServer.texture_2d_update(get_rid(),image,0)
    confirm_upload(packet)
    return true


func confirm_upload(packet:Array) -> void:
    sequence = packet[2]
    if packet.size()>5: patch_count += 1


func _write(packet:Array, previous:int) -> bool:
    var rd := RenderingServer.get_rendering_device()
    if not rd or not RenderingServer.is_on_render_thread(): return false
    var size:Vector2i = packet[0]
    var data:PackedByteArray = packet[1]
    if packet.size()>5:
        var rect:Rect2i = packet[5]
        if not _storage.is_valid() or previous+1!=packet[2] or Vector2i(get_size())!=size: return false
        if not rect.has_area() or not Rect2i(Vector2i.ZERO,size).encloses(rect): return false
        if data.size()!=rect.get_area()*4: return false
        var part := _create(rd,rect.size,data,false)
        if not part.is_valid(): return false
        var result := rd.texture_copy(part,_storage,Vector3.ZERO,Vector3(rect.position.x,rect.position.y,0),
            Vector3(rect.size.x,rect.size.y,1),0,0,0,0)
        rd.free_rid(part)
        if result!=OK: return false
    elif not _storage.is_valid():
        _storage = _create(rd,size,data,true)
        if not _storage.is_valid(): return false
        texture_rd_rid = _storage
        if Vector2i(get_size())!=size: return false
    elif rd.texture_update(_storage,0,data)!=OK:
        return false
    return true


func _notification(what:int) -> void:
    if what==NOTIFICATION_PREDELETE and _storage.is_valid():
        # Texture2DRD owns the shared view but the caller owns its storage.
        texture_rd_rid = RID()
        var storage := _storage
        RenderingServer.call_on_render_thread(func() -> void:
            var rd := RenderingServer.get_rendering_device()
            if rd: rd.free_rid(storage))
        _storage = RID()
