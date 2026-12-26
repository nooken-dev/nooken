extends RefCounted
## Gideon Bay as the original Atrium drew it: plots, landmarks, districts and road routes.
## Everything here is in the original app's metres ("raw"). The Atrium place is the same
## town moved so (10, 27) sits at its centre and scaled by 0.8 (see to_place).

const PLACE := "gideon.atrium-island:island"
const COAST := Vector2(10., 27.)
const SCALE := .8
const AVENUES: Array[float] = [-93., -61., -29., 3., 35., 67., 99.]
const STREETS: Array[float] = [76., 108., 140., 172., 204., 236.]
const BRIDGE_X := 35.
const BRIDGE_HALF := 3.3
const BRIDGE_START := 20.5
const BRIDGE_END := 72.
const HELIPAD := Vector2(23., -11.5)
const BLOCKS := [
	[["homes", "Coral Cottages"], ["garden", "Palm Gardens"], ["fuel", "Bay Fuel"],
		["playground", "Pirate Park"], ["market", "Fish Market"], ["fair", "Sunset Pier"]],
	[["hotel", "Seashell Hotel"], ["arcade", "Harbour Shops"], ["market", "Market Street"],
		["square", "Clock Square"], ["arcade", "The Boardwalk"], ["garden", "Seafront Gardens"]],
	[["empty", "West Quay"], ["homes", "Marlin Row"], ["hotel", "The Grand"],
		["arcade", "Central Plaza"], ["court", "Sports Club"], ["playground", "Turtle Park"]],
	[["hangar", "Airfield"], ["army", "Fort Beacon"], ["court", "Parade Ground"],
		["homes", "Cedar Lane"], ["garden", "Orchard"], ["homes", "Beach Villas"]],
	[["fuel", "Outpost Oil"], ["garden", "Pine Grove"], ["empty", "North Lot"],
		["market", "Farmers Market"], ["homes", "Hillview"], ["empty", "Sea View"]],
]
const OFFICE := {"id": "office", "name": "Gideon Atrium", "x": 3., "z": 8.08}
const CAR_PARK := {"id": "parking", "name": "Office car park", "x": 24., "z": 11.2}
const BEACON := {"id": "light", "name": "Lighthouse", "x": 3., "z": 47.}
## Line glyphs from ink.gd for each kind of stop.
const GLYPHS := {"market": "bag", "arcade": "sign", "hotel": "moon", "fuel": "battery",
	"playground": "heart", "army": "flag", "hangar": "launch", "court": "group", "homes": "home",
	"garden": "island", "square": "clock", "fair": "sun", "empty": "pin",
	"office": "work", "parking": "sign", "light": "location"}
const KIND_NAMES := {"market": "Market", "arcade": "Shops", "hotel": "Hotel", "fuel": "Fuel",
	"playground": "Playground", "army": "Army base", "hangar": "Airfield", "court": "Sports",
	"homes": "Homes", "garden": "Garden", "square": "Square", "fair": "Fair", "empty": "Open lot"}


static func to_place(raw: Vector2) -> Vector2:
	return (raw - COAST) * SCALE


static func to_raw(place: Vector2) -> Vector2:
	return place / SCALE + COAST


static func lots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for j in BLOCKS.size():
		var row: Array = BLOCKS[j]
		for i in row.size():
			out.append({"id": "ABCDEF"[i] + str(j + 1), "x": AVENUES[i] + 16., "z": STREETS[j] + 16.,
				"kind": row[i][0], "name": row[i][1]})
	return out


## Every stop the map knows, landmarks first.
static func places() -> Array[Dictionary]:
	var out: Array[Dictionary] = [OFFICE, CAR_PARK, BEACON]
	out.append_array(lots())
	return out


static func find(id: String) -> Dictionary:
	for p in places():
		if p.id == id: return p
	return {}


static func at(p: Dictionary) -> Vector2:
	return Vector2(p.x, p.z)


static func glyph(p: Dictionary) -> String:
	return GLYPHS.get(p.get("kind", p.id), "location")


static func colour(p: Dictionary) -> Color:
	var kind: String = p.get("kind", "")
	if not kind: return Color("#214e67")
	if kind == "fuel": return Color("#c94e30")
	if kind in ["army", "hangar"]: return Color("#526640")
	if kind in ["playground", "fair", "court", "garden"]: return Color("#188474")
	if kind == "empty": return Color("#a0bb83")
	return Color("#436b84")


static func district(x: float, z: float) -> String:
	if absf(x - BRIDGE_X) < BRIDGE_HALF and z >= BRIDGE_START and z < BRIDGE_END: return "East Bridge"
	if absf(x - HELIPAD.x) < 7. and absf(z - HELIPAD.y) < 7.: return "Office helipad"
	if x > 37. and x < 49. and z >= -10. and z < 56.: return "Gideon Airstrip"
	if x > 11.7 and x <= 37. and z >= -6. and z < 20.6: return "Office car park"
	if z < 12.: return "Gideon Atrium"
	if z < 49.: return "Lighthouse Island"
	if z < 69.: return "Bay Bridge"
	if z < 108.: return "Sunset Pier" if x > 34. else "Palm Beach"
	if z > 171. and x < 1.: return "Fort Beacon"
	if z > 171.: return "North Shore"
	if x > 34.: return "East Beach"
	if x < -31.: return "West Quay"
	return "Old Town"


## The stop on the road beside a place, never inside a building or a play area.
static func nearest_street(p: Dictionary) -> Vector2:
	var x: float = p.x
	var z: float = p.z
	if z < 60.: return Vector2(x, z)
	return Vector2(x + 16. if x < 3. else x - 16., z)


static func _nearest(value: float, list: Array[float]) -> float:
	var best := list[0]
	for n in list:
		if absf(n - value) < absf(best - value): best = n
	return best


## The road route from start to a place: along the streets, into town over the bridges,
## as in the original planner (with its test-flight East Bridge).
static func directions(start: Vector2, place: Dictionary) -> PackedVector2Array:
	var goal := nearest_street(place)
	var steps: Array[Vector2] = [start]
	var add := func(x: float, z: float) -> void:
		var last: Vector2 = steps.back()
		if last.x != x or last.y != z: steps.append(Vector2(x, z))
	var park: float = CAR_PARK.z
	var to_park: bool = place.id == CAR_PARK.id
	var from_park := start.x > 10.9 and start.y < 20.7
	var on_bridge := absf(start.x - BRIDGE_X) < BRIDGE_HALF and start.y >= BRIDGE_START and start.y < 76.
	if (from_park or on_bridge) and goal.y >= 76.:
		if from_park: add.call(start.x, park)
		add.call(BRIDGE_X, park if from_park else start.y)
		add.call(BRIDGE_X, 76.)
		add.call(goal.x, 76.)
		add.call(goal.x, goal.y)
		return PackedVector2Array(steps)
	if on_bridge or (to_park and start.y >= 76.):
		if not on_bridge:
			var street := _nearest(start.y, STREETS)
			add.call(start.x, street)
			add.call(BRIDGE_X, street)
		add.call(BRIDGE_X, park)
		if not to_park:
			add.call(13.8, park)
			add.call(10.9, 14.1)
			add.call(3., 14.1)
		add.call(goal.x, goal.y)
		return PackedVector2Array(steps)
	if from_park:
		add.call(start.x, 11.2)
		if to_park:
			add.call(goal.x, goal.y)
			return PackedVector2Array(steps)
		add.call(13.8, 11.2)
		add.call(10.9, 14.1)
	if start.y < 76.:
		add.call(3., 14.1 if from_park else start.y)
		if goal.y >= 76.: add.call(3., 76.)
	if start.y >= 76. or goal.y >= 76.:
		var from: Vector2 = steps.back()
		var x := _nearest(from.x, AVENUES)
		var z := _nearest(from.y, STREETS)
		if absf(x - from.x) <= absf(z - from.y):
			add.call(x, from.y)
			if x != goal.x: add.call(x, z)
		else: add.call(from.x, z)
		# The original cut across the blocks here; stay on the street to the bridge road instead.
		if goal.y < 76.:
			add.call(3., steps.back().y)
			add.call(3., 76.)
		else: add.call(goal.x, steps.back().y)
	if to_park:
		add.call(3., 14.1)
		add.call(10.9, 14.1)
		add.call(13.8, 11.2)
	add.call(goal.x, goal.y)
	return PackedVector2Array(steps)


## Route length in the original's metres.
static func length(route: PackedVector2Array) -> float:
	var total := 0.
	for i in range(1, route.size()): total += route[i - 1].distance_to(route[i])
	return total


static func matches(p: Dictionary, query: String) -> bool:
	var words := query.strip_edges().to_lower()
	if not words: return true
	var text := "%s %s %s %s %s" % [p.name, p.id, p.get("kind", ""), KIND_NAMES.get(p.get("kind", ""), ""), district(p.x, p.z)]
	return words in text.to_lower()


static func search(query: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in places():
		if matches(p, query): out.append(p)
	return out
