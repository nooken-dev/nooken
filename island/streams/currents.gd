extends RefCounted
## One byte map per brush edit, with a two-cell dry margin. Channels encode
## ford/deck, local water or meadow palette and signed flow velocity X/Z.
const SIZE := Vector2i(42,34)
const ORIGIN := Vector2i(21,17)
const N := SIZE.x*SIZE.y
const AROUND := [-42,1,42,-1,-41,43,41,-43]
const DIR := [Vector2.UP,Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT,Vector2(1.,-1.),
    Vector2(1.,1.),Vector2(-1.,1.),Vector2(-1.,-1.)]


static func layout(tiles: Dictionary) -> Image:
    var data := PackedByteArray()
    data.resize(N*4)
    var depth := PackedInt32Array()
    depth.resize(N)
    depth.fill(-1)
    var sources := PackedInt32Array()
    var crossing := false
    for p: Vector2i in tiles:
        var key := p+ORIGIN
        var k := key.x+SIZE.x*key.y
        var code: int = tiles[p]
        if code<6:
            data[k*4] = code+1
            if code<3:
                data[k*4+1] = code+1
                sources.append(k)
            else:
                crossing = true
            depth[k] = -2
        else:
            data[k*4+1] = code-5
    # A long crossing inherits the colour of the closest open water.
    if not crossing:
        if sources.is_empty():
            return Image.create_from_data(SIZE.x,SIZE.y,false,Image.FORMAT_RGBA8,data)
        sources.clear()
    else:
        sources.sort()
    var read := 0
    while read<sources.size():
        var pos := sources[read]
        read += 1
        for offset: int in AROUND:
            var k := pos+offset
            if data[4*k]>=4 and data[4*k+1]==0:
                data[4*k+1] = data[4*pos+1]
                sources.append(k)
    # A breadth-first potential is deterministic across rebuilds and undo.
    # Include diagonal brush strokes so a curved stream never loses its flow.
    var queue := PackedInt32Array()
    read = 0
    for i in N:
        if depth[i]!=-2:
            continue
        queue.append(i)
        depth[i] = 0
        while read<queue.size():
            var pos := queue[read]
            read += 1
            for offset: int in AROUND:
                var k := pos+offset
                if depth[k]==-2:
                    queue.append(k)
                    depth[k] = depth[pos]+1
    for k in queue:
        # Gradient of the travel distance. On a dry neighbour the normal
        # difference is zero, which turns the current around a bend.
        var here := depth[k]
        var n := depth[k-SIZE.x]
        var e := depth[k+1]
        var s := depth[k+SIZE.x]
        var w := depth[k-1]
        var ne := depth[k-SIZE.x+1]
        var se := depth[k+SIZE.x+1]
        var sw := depth[k+SIZE.x-1]
        var nw := depth[k-SIZE.x-1]
        var x := (e if e>=0 else here)-(w if w>=0 else here)
        var z := (s if s>=0 else here)-(n if n>=0 else here)
        var across := (se if se>=0 else here)-(nw if nw>=0 else here)
        var back := (ne if ne>=0 else here)-(sw if sw>=0 else here)
        var flow := Vector2(x+.513*(across+back),z+.513*(across-back))
        if flow.is_zero_approx():
            flow = Vector2(.877,.48)
        else:
            flow = flow.normalized()
        data[k*4+2] = roundi(flow.x*127.)+128
        data[k*4+3] = roundi(flow.y*127.)+128
        if data[k*4+1]==0:
            data[k*4+1] = 1
    return Image.create_from_data(SIZE.x,SIZE.y,false,Image.FORMAT_RGBA8,data)

