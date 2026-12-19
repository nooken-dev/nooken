extends RefCounted
## Work only from the island's local preview, never the source document.
## Downsample first, then cluster at most 576 swatches with a deterministic
## palette. Exact 16-colour source art survives a PNG round trip.
const Design = preload("res://patterns/design.gd")
const WEIGHT = Vector3(.85,1.,.78)
const PAPER = Color("fff3d8")


static func crop(size: Vector2i, offset: Vector2, zoom: float) -> Rect2i:
    var side := maxi(1, roundi(mini(size.x,size.y) / clampf(zoom,1.,12.)))
    var limit := size-Vector2i.ONE*side
    var at := Vector2i((Vector2(limit)*.5 - offset*side).round()).clamp(Vector2i.ZERO,limit)
    return Rect2i(at,Vector2i.ONE*side)


static func _nearest(sample: Vector3, centers: PackedVector3Array) -> int:
    var distance := INF
    var slot := 0
    for j in centers.size():
        var d := sample.distance_squared_to(centers[j])
        if d < distance:
            slot = j
            distance = d
    return slot


static func _colors(samples: PackedVector3Array) -> PackedVector3Array:
    # Starting with the upper-left value keeps the first thread useful as
    # the eraser. Farthest-point sampling retains tiny bright details.
    var centers := PackedVector3Array([samples[0]])
    var nearest := PackedFloat32Array()
    nearest.resize(samples.size())
    nearest.fill(INF)
    for k in 15:
        var best := -1
        var distance := .000001
        for i in samples.size():
            nearest[i] = minf(nearest[i],samples[i].distance_squared_to(centers[k]))
            if nearest[i] > distance:
                distance = nearest[i]
                best = i
        if best == -1:
            return centers
        centers.append(samples[best])
    for _round in 4:
        var sums := PackedVector3Array()
        sums.resize(16)
        var counts := PackedInt32Array()
        counts.resize(16)
        for value in samples:
            var i := _nearest(value,centers)
            sums[i] += value
            counts[i] += 1
        for i in 16:
            if counts[i]:
                centers[i] = sums[i] / float(counts[i])
    return centers


static func _sample(image: Image, rect: Rect2i) -> PackedVector3Array:
    # A 4 × 4 stratified box per stitch. Panning a 3072 px photo visits the
    # same 9,216 texels as a tiny one, with no temporary full-size copies.
    var offsets := PackedInt32Array()
    for i in Design.N * 4:
        offsets.append(floori((i + .5) * rect.size.x / (Design.N * 4.)))
    var colors := PackedVector3Array()
    for y in Design.N:
        for x in Design.N:
            var pixel := Color(0.,0.,0.,0.)
            for v in 4:
                var row := rect.position.y + offsets[y*4+v]
                for u in 4:
                    var c := image.get_pixel(rect.position.x + offsets[x*4+u], row)
                    pixel += c if c.a == 1. else PAPER.blend(c)
            colors.append(Vector3(pixel.r,pixel.g,pixel.b)/16.)
    return colors


static func _vivid(samples: PackedVector3Array) -> PackedVector3Array:
    var result := PackedVector3Array()
    for y in Design.N:
        for x in Design.N:
            var i := y*Design.N+x
            var sum := samples[i-1 if x > 0 else i] + samples[i+1 if x < Design.N-1 else i]
            sum += samples[i-Design.N if y > 0 else i] + samples[i+Design.N if y < Design.N-1 else i]
            var sharpened := samples[i]*1.54 - sum*.135
            var gray := Vector3.ONE * sharpened.dot(Vector3(.27,.60,.13))
            var bright := gray.lerp(sharpened,1.35)*1.094 - Vector3.ONE*.047
            result.append(bright.clamp(Vector3.ZERO,Vector3.ONE))
    return result


static func convert(image: Image, title: String, rect: Rect2i, vivid: bool = false,
        fixed: PackedColorArray = PackedColorArray()) -> Dictionary:
    if not rect.has_area() or not Rect2i(Vector2i.ZERO,image.get_size()).encloses(rect):
        return {}
    var samples := _sample(image,rect)
    if vivid:
        samples = _vivid(samples)
    for i in samples.size():
        samples[i] *= WEIGHT
    var centers := PackedVector3Array()
    var colors := Design.decode_palette(Design.Motifs.PALETTES.Harbour)
    if fixed.size() == 16:
        for dye in fixed:
            centers.append(Vector3(dye.r,dye.g,dye.b)*WEIGHT)
        colors = fixed
    else:
        centers = _colors(samples)
        for i in centers.size():
            var rgb := centers[i]/WEIGHT
            colors[i] = Color(rgb.x,rgb.y,rgb.z)
    var cells := PackedByteArray()
    for value in samples:
        cells.append(_nearest(value,centers))
    return Design.encode(title,colors,cells)
