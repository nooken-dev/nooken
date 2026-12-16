extends Texture2DRD
## A native-resolution RGBA texture, shared by flat and 3D views. Only the
## local Linux compositor can supply a delta. Other backends use ImageTexture.
const USAGE := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
const DEST := USAGE | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT

var sequence := 0
var patch_count := 0
var _storage := RID()


static func supported() -> bool:
    if OS.get_environment("PUFFIN_WINDOW_DAMAGE")=="0" or not RenderingServer.is_on_render_thread():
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
    var rd := RenderingServer.get_rendering_device()
    if not rd or not RenderingServer.is_on_render_thread(): return false
    var size:Vector2i = packet[0]
    var data:PackedByteArray = packet[1]
    if packet.size()>5:
        var rect:Rect2i = packet[5]
        if not _storage.is_valid() or sequence+1!=packet[2] or Vector2i(get_size())!=size: return false
        if not rect.has_area() or not Rect2i(Vector2i.ZERO,size).encloses(rect): return false
        if data.size()!=rect.get_area()*4: return false
        var part := _create(rd,rect.size,data,false)
        if not part.is_valid(): return false
        var result := rd.texture_copy(part,_storage,Vector3.ZERO,Vector3(rect.position.x,rect.position.y,0),
            Vector3(rect.size.x,rect.size.y,1),0,0,0,0)
        rd.free_rid(part)
        if result!=OK: return false
        patch_count += 1
    elif not _storage.is_valid():
        _storage = _create(rd,size,data,true)
        if not _storage.is_valid(): return false
        texture_rd_rid = _storage
        if Vector2i(get_size())!=size: return false
    elif rd.texture_update(_storage,0,data)!=OK:
        return false
    sequence = packet[2]
    return true


func _notification(what:int) -> void:
    if what==NOTIFICATION_PREDELETE and _storage.is_valid():
        # Texture2DRD owns the shared view but the caller owns its storage.
        texture_rd_rid = RID()
        RenderingServer.get_rendering_device().free_rid(_storage)
        _storage = RID()
