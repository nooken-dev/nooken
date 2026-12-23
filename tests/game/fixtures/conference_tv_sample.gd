extends RefCounted

const ID := "qa_conference_tv"


static func place(game) -> String:
    if game.db.objects.has(ID): return ""
    var item: Dictionary = game.db.create("meeting_tv", ID, Vector2(14., 6.))
    return game.db.change({"put":[item]})
