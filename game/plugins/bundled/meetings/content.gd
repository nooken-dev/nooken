extends RefCounted
## Validate at the game boundary too. Source grants are short-lived and never
## become paths, URLs or executable links in a saved presentation.
const Board := preload("res://plugins/bundled/meetings/whiteboard_data.gd")
const FIELDS := {
    "whiteboard":["elements","infinite"], "meeting_tv":["slides","video"],
    "handout":["markdown", "photo"], "meeting_banner":["image","fit","width","height"]
}
const COMMON := ["title", "subtitle", "accent"]
const SLIDE := ["title", "subtitle", "notes", "bullets", "table", "elements", "photo","image","fit","infinite"]


static func _text(value, limit: int) -> bool:
    return value is String and value.length() <= limit


static func _strings(values, count: int, limit: int) -> bool:
    if not values is Array or values.is_empty() or values.size() > count: return false
    for value in values:
        if not _text(value, limit): return false
    return true


static func _photo(room, data: Dictionary) -> String:
    if not data.has("photo"): return ""
    if _text(data.photo, 24):
        var file: Dictionary = room.source_access.resolve(data.photo)
        if file.get("kind") == "photo":
            data.photo = file.id
            return ""
    return L10n.text("Choose a photo from the currently shared drawer.")


static func _image(room, data: Dictionary) -> String:
    if data.get("fit","contain") not in ["contain","cover","stretch"]:
        return L10n.text("Choose contain, cover or stretch.")
    if not data.has("image"): return L10n.text("Choose an image before setting its fit.")
    if not _text(data.image,24): return L10n.text("Supply an artwork or shared photo ID.")
    var assets: Dictionary = room.uploads.assets
    if assets.has(data.image):
        data.image = assets[data.image]
        return ""
    var shared: Dictionary = room.source_access.resolve(data.image)
    if shared.get("kind")!="photo": return L10n.text("Upload artwork or choose a currently shared photo.")
    data.shared_image = shared.id
    data.erase("image")
    return ""


static func _slide(room, slide) -> String:
    if not slide is Dictionary or not _text(slide.get("title","" if slide.has("image") else null), 140):
        return L10n.text("Supply a title for each slide.")
    for key in slide:
        if key not in SLIDE: return L10n.text("Unknown slide field.")
    if not _text(slide.get("subtitle", ""), 280) or not _text(slide.get("notes", ""), 4000):
        return L10n.text("Shorten the subtitle or speaker notes.")
    if slide.has("infinite") and (not slide.has("elements") or not slide.infinite is bool):
        return L10n.text("Use infinite only on a diagram slide.")
    if slide.has("image") or slide.has("fit"):
        for field in ["elements","photo","table","bullets","subtitle"]:
            if slide.has(field): return L10n.text("A full slide image can have a title and notes only.")
        if not slide.has("title"): slide.title = ""
        return _image(room,slide)
    if slide.has("bullets") and not _strings(slide.bullets, 8, 320):
        return L10n.text("Use one to eight short bullets.")
    if slide.has("table"):
        if not slide.table is Array or slide.table.size() not in range(1, 7):
            return L10n.text("Use one to six rows.")
        for row in slide.table:
            if not _strings(row, 4, 100): return L10n.text("Use one to four short cells per row.")
    if slide.has("elements"):
        if slide.has("photo") or slide.has("table") or slide.has("bullets"):
            return L10n.text("Use either a diagram or a formatted slide.")
        return Board.validate(slide.elements,slide.get("infinite",false))
    return _photo(room, slide)


static func assign(room, item: Dictionary, raw) -> String:
    if not raw is Dictionary or not FIELDS.has(item.kind): return L10n.text("Choose a meeting display or handout.")
    for key in raw:
        if key not in COMMON and key not in FIELDS[item.kind]: return L10n.text("Unsupported content for this object.")
    var data: Dictionary = raw.duplicate(true)
    if not _text(data.get("title", ""), 140) or not _text(data.get("subtitle", ""), 280):
        return L10n.text("Shorten the title or subtitle.")
    var color = data.get("accent", "#147870")
    if not _text(color, 7) or color.length() != 7 or not color.begins_with("#") or not color.is_valid_html_color():
        return L10n.text("Use a #RRGGBB accent.")
    var error := ""
    match item.kind:
        "whiteboard":
            if not data.get("infinite",false) is bool: return L10n.text("Use a boolean infinite setting.")
            error = Board.validate(data.get("elements", []),data.get("infinite",false))
        "meeting_banner":
            for field in ["width","height"]:
                var length = data.get(field,item.get("meeting",{}).get(field,.88 if field=="width" else 1.76))
                if not (length is float or length is int) or not is_finite(length) or length<.4 or length>(5.28 if field=="width" else 3.52):
                    return L10n.text("Use banner widths of 0.4–5.28 m and heights of 0.4–3.52 m.")
                data[field] = length
            if data.has("image") or data.has("fit"): error = _image(room,data)
        "handout":
            if not _text(data.get("markdown", ""), 48000): return L10n.text("Use up to 48,000 characters for a handout.")
            error = _photo(room, data)
        "meeting_tv":
            if data.has("video"):
                if not _text(data.video,24): return L10n.text("Supply a shared video ID.")
                var tape: Dictionary = room.source_access.resolve(data.video)
                if tape.get("kind") != "tape": return L10n.text("Choose a video from the currently shared drawer.")
                data.video = tape.id
            var slides = data.get("slides",[])
            if not slides is Array or (slides.is_empty() and not data.has("video")) or slides.size() > 30:
                return L10n.text("Supply a shared video or a deck of 1 to 30 slides.")
            for i in slides.size():
                error = _slide(room, slides[i])
                if error: return "Slide %d · %s" % [i + 1, error]
    if error: return error
    item.meeting = data
    if data.get("title", "").strip_edges(): item.name = data.title.strip_edges().left(60)
    return ""


static func agenda(title: String) -> Array:
    return [
        {"type":"text","x":55,"y":45,"w":1160,"h":90,"size":44,"text":title},
        {"type":"rect","x":55,"y":195,"w":315,"h":150,"fill":"#d5f2e8","text":"Our goal","size":36},
        {"type":"arrow","x":383,"y":270,"w":80,"h":0},
        {"type":"rect","x":480,"y":195,"w":315,"h":150,"fill":"#fff0bf","text":"Options","size":36},
        {"type":"arrow","x":810,"y":270,"w":80,"h":0},
        {"type":"rect","x":905,"y":195,"w":315,"h":150,"fill":"#dbeafe","text":"Decision","size":36},
        {"type":"check","x":75,"y":435,"w":1100,"h":65,"size":31,"text":"Agree on the outcome"},
        {"type":"check","x":75,"y":515,"w":1100,"h":65,"size":31,"text":"Identify risks and open questions"},
        {"type":"check","x":75,"y":595,"w":1100,"h":65,"size":31,"text":"Set owners and dates"}
    ]


static func materials(args: Dictionary) -> Dictionary:
    var title: String = args.topic.strip_edges()
    var common := {"title":title, "subtitle":args.get("subtitle", L10n.text("Project review")),
        "accent":args.get("accent", "#147870")}
    var diagram = args.get("elements", agenda(title))
    var deck = args.get("slides", [
        {"title":title, "subtitle":common.subtitle,
            "bullets":["What do we want to achieve?", "What do we need to decide today?"]},
        {"title":"Discussion", "elements":diagram, "infinite":args.get("infinite",false)},
        {"title":"Next steps","bullets":["Record the decision", "Assign each action", "Set a date to follow up"]}
    ])
    var brief := common.merged({"markdown":args.get("markdown",
        "# " + title + "\n\n## Decision\n\n## Open questions\n\n## Actions\n\n- [ ] Owner and due date\n")})
    if args.has("photo"): brief.photo = args.photo
    var display := common.merged({"slides":deck})
    if args.has("video"): display.video = args.video
    var board := common.merged({"elements":diagram})
    if args.has("infinite"): board.infinite = args.infinite
    var banner := common.duplicate()
    for key in ["image","width","height","fit"]:
        if args.has(key): banner[key] = args[key]
    return {"board":board, "display":display, "handout":brief, "banner":banner}
