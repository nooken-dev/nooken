extends "res://runtime/seed.gd"
## The two floors share a lift shaft and plumbing. Everything inside the
## exterior walls is ordinary, editable furniture, including the partitions.
const NORTH := PI
const EAST := PI / 2.
const WEST := -PI / 2.

var _prefix: String


static func seed(database, area: String) -> Dictionary:
    var floor_plan := new()
    floor_plan.db = database
    floor_plan.where = area
    floor_plan._prefix = area.trim_prefix("@")
    floor_plan._services()
    if area == "@office":
        floor_plan._reception()
        floor_plan._work_floor()
        floor_plan._boardroom()
        floor_plan._kitchen()
    else:
        floor_plan._studio_floor()
        floor_plan._lab()
        floor_plan._screening()
        floor_plan._library()
        floor_plan._lounge()
    return {"put":floor_plan.items}


func _door(key: String, label: String, x: float, z: float, yaw := 0., style := 0, opened := false) -> void:
    add(_prefix + "_door_" + key, "door", x, z, yaw, style, {"name":label, "open":opened})


func _services() -> void:
    var style := 0 if where == "@office" else 2
    add(_prefix + "_lift_west", "office_elevator", -4., 11.08, NORTH, style)
    add(_prefix + "_lift_east", "office_elevator", 4., 11.08, NORTH, style)
    for x in [-6.7, 6.7]:
        add("", "office_plant", x, 11.15, NORTH, style)
    # The smaller washroom gets a wide turning space and a privacy screen
    # between the toilet and the entrance. The larger one has three stalls.
    for x in [11, 13, 15]:
        add("", "wall", x, 2., 0., 4)
        add("", "wall", x, 6., 0., 4)
    for z in [5, 7, 11]:
        add("", "wall", 10., z, WEST, 4)
    _door("access", L10n.text("Private WC"), 10., 3., WEST, 4)
    add("", "wall", 13., 3., WEST, 4)
    add("", "office_sink", 11.52, 5.52, NORTH, 4)
    add("", "office_toilet", 15.34, 3.25, WEST, 4)
    add("", "plant", 15.4, 5.4, WEST)
    _door("washroom", L10n.text("Washroom"), 10., 9., WEST, 4)
    for x in [11.23, 12.73]:
        add("", "office_sink", x, 6.48, 0., 4)
    for z in [8, 10]:
        add("", "wall", 15., z, 0., 4)
    for i in 3:
        var z := 7 + i * 2
        add(_prefix + "_stall_" + str(i + 1), "door", 14., z, WEST, 4)
        add("", "office_toilet", 15.4, z, WEST, 4)
    add("", "office_plant", 10.86, 11.15, EAST, 4)
    add("", "hanging_vines", 12.53, 11.949, NORTH, 4, {"y":1.1})
    # Keep the cross corridor open from the kitchenette to the washrooms.
    for z in [3, 5, 9, 11]:
        add("", "office_divider", -8., z, EAST, style)
    for x in [-15, -13, -9]:
        add("", "wall" if x == -15 else "office_divider", x, 2., 0., style)
    add("", "arch", -11., 2., NORTH, style)
    add("", "office_kitchen", -15.42, 4.24, EAST, style)
    add("", "office_coffee", -15.43, 7.01, EAST, style)
    add("", "office_cooler", -15.52, 8.2, EAST, style)


func _reception() -> void:
    add(_prefix + "_reception", "office_reception", 0., 5.95)
    add("", "office_chair", .2, 4.68, -.13)
    for side in [-1, 1]:
        add("", "office_plant", side * 2.55, 6., 0., 5)
    add("", "sofa", -6.95, 4.5, EAST)
    add("", "rug", -6.15, 4.5, EAST, 4)
    var coffee := add("", "tea_table", -5.45, 4.53, EAST)
    top("", "radio", coffee, -.26, 0., -.07, 4)
    add("", "sofa", 7.35, 6., WEST, 4)
    add("", "rug", 6.55, 6., WEST)
    var papers := add("", "tea_table", 5.86, 6., WEST, 4)
    top("", "plant", papers, .37, 0.)
    add("", "office_cooler", 9.5, 5.1, WEST)
    add("", "office_plant", 9.38, 7., WEST, 5)


func _workstation(number: int, label: String, x: float, z: float, yaw: float, style: int, project := "studio") -> void:
    var id := _prefix + "_pc_" + str(number)
    var desk := add(id + "_desk", "office_desk", x, z, yaw, style)
    top(id, "computer", desk, -.09, -.2, 0., style, {"project":project, "name":label})
    top(id + "_keys", "keyboard", desk, -.19, .35, 0., style, {"computer":id})
    top(id + "_pad", "keypad", desk, -.91, .31, .03, style, {"computer":id})
    top("", "lamp_desk" if number % 3 == 0 else "office_supplies", desk, .82, -.2, -.19, style)
    var at := Vector2(x, z) + Vector2(-.15, 1.17).rotated(-yaw)
    add(id + "_seat", "office_chair", at.x, at.y, yaw + PI + .08, style, {"computer":id})


func _work_floor() -> void:
    # Two face-to-face desk pairs. Their screens leave a continuous centre
    # aisle from reception to the daylight tables at the north windows.
    _workstation(1, L10n.text("West pod 1"), -4.24, .15, EAST, 0)
    _workstation(2, L10n.text("West pod 2"), -5.68, .15, WEST, 4, "paper")
    _workstation(3, L10n.text("East pod 1"), 4.24, .15, WEST, 4)
    _workstation(4, L10n.text("East pod 2"), 5.68, .15, EAST, 0, "paper")
    for x in [-4.96, 4.96]:
        add("", "office_divider", x, .15, EAST)
        add("", "office_cabinet", x, -1.57, NORTH)
        add("", "office_cabinet", x, 1.88)
    for z in [-11, -9, -7, -5]:
        add("", "wall", -10., z, EAST, 2)
        add("", "office_divider", -4., z, EAST, 2)
    _private_office("tide", L10n.text("Tide"), 5, -13., 0, "studio")
    _private_office("cove", L10n.text("Cove"), 6, -7., 2, "paper")
    for x in [-1.4, 3.4]:
        var table := add("", "office_desk", x, -11., 0., 4)
        top("", "office_supplies", table, .75, -.15, -.13, 4)
        top("", "frame" if x < 0 else "fan", table, -.65, -.19, .1)
        add("", "office_chair", x, -9.68, NORTH, 4)
    add("", "floor_plant", 1., -10.95)
    add("", "board", -2.32, -6.5, .28, 0, {"project":"studio"})
    add("", "office_whiteboard", 4.45, -6.5, -.28, 4)
    add("", "book_divider", 1., -7.45, 0., 2)
    # Copy centre and filing wall beside the west windows.
    add("", "office_copier", -15.35, -2.7, EAST)
    add("", "office_cabinet", -15.5, -1.26, EAST, 4)
    add("", "office_cabinet", -15.5, -.18, EAST, 4)
    add("", "cabinet", -15.4, 1.12, EAST)
    var post := add("", "desk", -11., -.9, WEST)
    top("", "sorter", post, -.61, 0.)
    top("", "plotter", post, .58, 0.)
    add("", "office_plant", -12.65, 1.36)
    # Informal review area below the boardroom. Two seats look out over
    # the research board and can be turned to face the rolling whiteboard.
    add("", "board", 15.25, -.8, WEST, 1, {"project":"paper"})
    add("", "office_plant", 15.25, 1.21)
    add("", "office_whiteboard", 13.1, 1.39, NORTH + .11, 1)
    add("", "office_cabinet", 11.31, 1.49, NORTH, 1)
    add("", "rug", 11.98, -1.03, EAST, 1)
    var review := add("", "tea_table", 12.8, -1.03, EAST, 1)
    top("", "office_supplies", review, .37, -.07, -.1, 1)
    for z in [-1.73, -.33]:
        add("", "desk_chair", 11.32, z, EAST + (z + 1.03) * .25, 1)


func _private_office(key: String, label: String, number: int, x: float, style: int, project: String) -> void:
    for dx in [-2, 2]:
        add("", "office_divider", x + dx, -4., 0., style)
    _door(key, label, x, -4., 0., style)
    _workstation(number, label + L10n.text(" desk"), x, -8.5, NORTH, style, project)
    add("", "rug", x, -8.35, 0., style)
    # The solid pier is off-centre in Tide. Keep the path to the clock
    # clear of the bookcase in both rooms.
    var pier := -15. if key == "tide" else -7.
    add("", "wall_clock", pier, -11.949, 0., style, {"y":1.83})
    add("", "office_plant", pier - .21, -11.16, .1, style)
    add("", "book_divider", x if key == "tide" else x - 1.8, -11.52, 0., style)
    add("", "office_cabinet", x + 2., -11.4, 0., style)
    for dx in [-.88, .88]:
        add("", "chair", x + dx, -7.03, NORTH + dx * .17, style)
    add("", "book_divider", x + 2.43, -5.61, WEST, style)


func _boardroom() -> void:
    for z in [-11, -9, -7, -5]:
        add("", "office_divider", 6., z, EAST, 2)
    for x in [7, 11, 13, 15]:
        add("", "office_divider", x, -4., 0., 2)
    _door("boardroom", L10n.text("Boardroom"), 9., -4., 0., 2)
    var table := add(_prefix + "_conference", "office_conference", 11., -8., 0., 2)
    top("", "office_supplies", table, -1.48, .28, -.12, 2)
    top("", "office_supplies", table, 1.48, -.28, NORTH, 2)
    for x in [9.62, 11., 12.38]:
        add("", "office_chair", x, -9.54, 0., 2)
        add("", "office_chair", x, -6.46, NORTH, 2)
    add("", "office_chair", 8.36, -8., EAST, 2)
    add("", "office_chair", 13.64, -8., WEST, 2)
    _presentation(11., -11.39, 2)
    add("", "office_plant", 7., -11.)
    add("", "office_cooler", 15.38, -5.02, WEST)
    add("", "wall_clock", 15.949, -5., WEST, 2, {"y":1.68})


func _presentation(x: float, z: float, style: int) -> void:
    # Use the Meetings tools when available, retaining a media screen and
    # rolling board on profiles that have turned Meetings off.
    var meetings: bool = db.active_plugins.has("puffin.meetings")
    add(_prefix + "_display", "meeting_tv" if meetings else "tv", x, z, 0., style)
    add("", "whiteboard" if meetings else "office_whiteboard", x + 3.15, z + .46, -.27, style)


func _kitchen() -> void:
    _door("kitchen", L10n.text("Kitchen"), -8., 7., EAST, 0, true)
    var table := add("", "table", -11.68, 5.13, 0., 5)
    top("", "plant", table, 0., 0.)
    for yaw in [0., EAST, NORTH, WEST]:
        var at := Vector2(-11.68, 5.13) + Vector2(0., 1.38).rotated(-yaw)
        add("", "chair", at.x, at.y, yaw + PI, 5)
    add("", "sofa", -12.14, 11.15, NORTH, 5)
    add("", "rug", -12.14, 10.11, 0., 1)
    var stand := add("", "tea_table", -12.14, 9.56)
    top("", "tuner", stand, .36, 0., NORTH)
    add("", "office_plant", -9.09, 11., NORTH, 5)
    add("", "book_divider", -15.42, 10.37, EAST, 5)
    add("", "wall_clock", -15.949, 8.1, EAST, 5, {"y":1.62})


func _studio_floor() -> void:
    # Upstairs, a project gallery faces the lifts. The two teams can meet
    # around the shared table or take their work into the screening room.
    display(_prefix + "_gallery", 0., 5.87, 0., 2)
    for side in [-1, 1]:
        add("", "office_plant", side * 1.95, 5.87, 0., 2)
    _workstation(3, L10n.text("Studio 1"), -5.22, 4.8, NORTH, 2)
    _workstation(4, L10n.text("Studio 2"), 5.22, 4.8, NORTH, 3, "paper")
    add("", "office_cabinet", -7.18, 4.8, NORTH, 2)
    add("", "office_cabinet", 7.18, 4.8, NORTH, 3)
    var table := add("", "office_conference", 0., .68, 0., 2)
    top("", "office_supplies", table, -1.37, -.14, .31, 5)
    top("", "toolbox", table, 1.32, .2, -.1, 2)
    for x in [-1.2, 1.2]:
        add("", "office_chair", x, -.89, 0., 3)
        add("", "office_chair", x, 2.25, NORTH, 2)
    add("", "office_whiteboard", -3.77, .13, EAST - .2, 2)
    add("", "board", 3.77, .13, WEST + .2, 3, {"project":"paper"})
    # Clear space for models and drawings along both sides of the studio.
    for x in [-8.6, 8.6]:
        var style := 5 if x < 0 else 3
        var bench := add("", "workbench", x, -.71, 0., style)
        top("", "office_supplies", bench, -.96, -.15, .04, style)
        top("", "toolbox" if x < 0 else "fan", bench, .86, -.13, -.09, style)
        add("", "office_chair", x, .54, NORTH, style)
        add("", "office_plant", x + 1.97 * signf(x), -.73, 0., style)
    add("", "office_cooler", 9.5, 5.9, WEST, 2)
    add("", "office_copier", 15.31, -.58, WEST, 2)
    for x in [12., 13.1, 14.2]:
        add("", "office_cabinet", x, 1.5, NORTH, 2)
    add("", "office_plant", 15.21, 1.25, NORTH, 3)
    add("", "office_plant", 15.21, -3.2, WEST, 3)
    add("", "sofa", -15.22, -.83, EAST, 3)
    add("", "rug", -14.41, -.83, EAST, 2)
    var side_table := add("", "tea_table", -13.63, -.83, EAST, 2)
    top("", "plant", side_table, .28, 0.)
    add("", "office_plant", -15.26, -2.92, EAST, 3)
    add("", "office_plant", -15.26, 1.2, EAST, 3)
    for x in [-6., 4.]:
        for z in [-11, -9, -7, -5]:
            add("", "wall", x, z, EAST, 2)
    for x in [-15, -13, -11, -7, 5, 9, 11, 13, 15]:
        add("", "office_divider", x, -4., 0., 2)


func _lab() -> void:
    _door("lab", L10n.text("Maker lab"), -9., -4., 0., 2, true)
    _workstation(1, L10n.text("Maker lab"), -13.66, -10.92, 0., 5)
    add("", "printer", -7.15, -10.93, 0., 2, {"printer":0})
    add("", "office_cabinet", -8.53, -11.39, 0., 5)
    var files := add("", "desk", -10.64, -10.97, 0., 2)
    var press := top(_prefix + "_press", "plotter", files, .59, 0., 0., 2)
    var bench := add("", "office_conference", -11.24, -7.22, 0., 5)
    var disk := top(_prefix + "_nas", "nas", bench, -1.42, -.17, 0., 5)
    top("", "sorter", files, -.61, 0., 0., 5, {
        "automatic":true, "routes":{"photo":press.id, "code":disk.id, "model":disk.id}
    })
    top("", "toolbox", bench, 1.41, -.06, -.13, 5)
    top("", "office_supplies", bench, -.26, -.44, -.08, 2)
    add("", "office_chair", -11.24, -5.66, NORTH, 5)
    add("", "board", -6.69, -7.25, WEST, 5, {"project":"studio"})
    add("", "book_divider", -15.44, -7.53, EAST, 5)
    add("", "cabinet", -15.4, -5.71, EAST, 2)
    add("", "office_plant", -7., -5., 0., 5)


func _screening() -> void:
    for x in [-5, -3, 1, 3]:
        add("", "wall", x, -4., 0., 2)
    _door("screen", L10n.text("Screening"), -1., -4., 0., 2)
    _presentation(-1., -11.39, 2)
    for x in [-2.96, .96]:
        for z in [-8.53, -6.26]:
            add("", "sofa", x, z, NORTH, 2)
    add("", "office_plant", -5.15, -11., 0., 2)
    add("", "office_cooler", 3.43, -5., WEST, 2)
    var projector := add("", "table", -3.91, -10.16, 0., 2)
    top("", "radio", projector, 0., -.22, .13, 2)


func _library() -> void:
    _door("library", L10n.text("Library"), 7., -4., 0., 2)
    for x in [9.22, 12.52]:
        for z in [-10.65, -8.63]:
            add("", "book_divider", x, z, EAST, 2)
    for z in [-10.82, -8.78, -6.74]:
        add("", "book_divider", 15.59, z, WEST, 2)
    _workstation(2, L10n.text("Reading desk"), 11., -5.07, NORTH, 2, "paper")
    add("", "rug", 6.39, -9.15, EAST, 2)
    add("", "sofa", 5.18, -9.15, EAST, 2)
    var table := add("", "tea_table", 6.76, -9.15, EAST, 2)
    top("", "lamp_desk", table, .38, -.13, -.35, 2)
    add("", "office_plant", 5.21, -11.11, 0., 3)
    add("", "office_plant", 14.82, -5.27, 0., 3)
    add("", "wall_clock", 7., -11.949, 0., 2, {"y":1.54})
    add("", "cabinet", 4.62, -5.61, EAST, 2)


func _lounge() -> void:
    _door("lounge", L10n.text("Lounge"), -8., 7., EAST, 2)
    var table := add("", "office_desk", -11.57, 4.41, 0., 2)
    top("", "radio", table, -.66, -.18, .23, 3)
    top("", "plant", table, .7, -.04)
    for x in [-12.2, -10.94]:
        add("", "chair", x, 5.63, NORTH, 3)
    add("", "sofa", -11.83, 8.05, 0., 2)
    add("", "rug", -11.83, 9.06, 0., 3)
    add("", "tea_table", -11.83, 9.63, 0., 3)
    add("", "wall_cinema", -11.83, 11.949, NORTH, 2, {"y":1.16})
    add("", "desk_chair", -14.17, 9.72, EAST - .35, 3)
    add("", "office_plant", -9.1, 11.07, NORTH, 3)
    add("", "office_plant", -15.01, 11.07, NORTH, 3)
