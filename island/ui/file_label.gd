extends RefCounted
## Fit names into two lines. A photo sequence or a code revision is often
## identified by its suffix. Clip the middle last, leaving the end in view.
const U := preload("res://ui/paint.gd")


static func fit(label: String, typeface: Font, width: float, px := 0) -> String:
    if px == 0: px = U.px(U.SMALL)
    var words := label.replace("\n", " ").replace("\r", " ").replace("\t", " ")
    if _width(typeface, words, px) <= width:return words
    var head := _count(typeface, words, width, px, false)
    var tail := _count(typeface, words, width, px, true)
    if head + tail >= words.length():
        # Keep related portions together when a word break is available.
        for i in range(head, maxi(0, words.length() - tail - 1), -1):
            if words[i-1] in [" ", "-", "_", "/"]:
                return words.left(i).strip_edges()+"\n"+words.substr(i).strip_edges()
        return words.left(head)+"\n"+words.substr(head)
    var room := width - _width(typeface, "…", px) - 1.
    tail = _count(typeface, words, room, px, true)
    return words.left(head).strip_edges() + "\n…" + words.right(tail).strip_edges()


static func _count(typeface: Font, text: String, width: float, px: int, end: bool) -> int:
    var low := 0
    var high := text.length()
    while low < high:
        var mid := (low + high + 1) >> 1
        var piece := text.right(mid) if end else text.left(mid)
        if _width(typeface, piece, px) <= width:low = mid
        else:high = mid - 1
    return low


static func _width(typeface: Font, text: String, px: int) -> float:
    return typeface.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x

