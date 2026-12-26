extends Node
## What the Atrium office shows, read from Nooken itself and nothing else:
## - agents: the same crew base Nooken shows working at computers (crew.gd);
## - windows: the open apps on this desk, by the same rules as a meeting TV's
##   "Share on the TV" (live, not minimized, with a picture);
## - photos: the island's photos, as a Gallery frame takes them;
## - the desk picture: what base Nooken's Computer screen shows for the open
##   project (the work window it mirrors, else the desktop wallpaper).
## Nothing here leaves the game.

const Apps := preload("res://desktop/linux_apps.gd")
const Activity := preload("res://runtime/worker_activity.gd")
const Props := preload("res://world/props.gd")
const Runner := preload("res://world/worker_walk.gd")
const MAX_AGENTS := 6

var app
## Tests stand in for live agents or open apps: func() -> Array of rows.
var agent_source := Callable()
var window_source := Callable()


func setup(game) -> void:
	app = game


## The crew working on the island, worst news first:
## [{"id", "name", "title", "state": "Needs you" / "Working" / "Ready"}].
func agents() -> Array:
	if agent_source.is_valid(): return (agent_source.call() as Array).slice(0, MAX_AGENTS)
	var crew = app.modules.get("crew") if app else null
	if not crew: return []
	return rows(crew.workers.values(), app.db.projects).slice(0, MAX_AGENTS)


static func rows(workers: Array, projects: Dictionary) -> Array:
	var out := []
	for worker in workers:
		if worker.dismissed or not worker.name: continue
		var state := "Needs you" if worker.live == "question" else ("Ready" if worker.live in Runner.IDLE else "Working")
		var where := str(projects.get(worker.project, {}).get("name", ""))
		out.append({"id": str(worker.identity if worker.identity else worker.name),
			"name": str(worker.source if worker.source else worker.name),
			"title": str(worker.chat_title if worker.chat_title else Activity.label(worker.status())),
			"where": where if where else "Island", "state": state})
	var order := ["Needs you", "Working", "Ready"]
	out.sort_custom(func(a, b): return order.find(a.state) < order.find(b.state))
	return out


## Open apps that can be shown: [{"id", "name", "texture", "slot", "app"}]. The id is the window's
## token hashed, as a meeting TV's; it lasts only while the app is open.
func windows() -> Array:
	if window_source.is_valid(): return window_source.call()
	var out := []
	var feeds = app.feeds if app else null
	if not feeds or not feeds.nested or not feeds.running: return out
	for slot: int in feeds.clients:
		if not app.monitors.assigned(slot): continue
		var info: Dictionary = feeds.info(slot)
		if info.get("state") != "live" or info.get("minimized", false) or not info.get("token"): continue
		var picture: Texture2D = feeds.texture(slot)
		if not picture: continue
		# "app" names the app itself, as its saved window place does, so a board can keep it.
		var space = app.monitors.workspace
		out.append({"id": str(info.token).sha256_text().left(24), "name": "%s · Screen %d" % [Apps.display_name(info.kind), slot + 1],
			"texture": picture, "slot": slot, "app": str(space.sessions.profile_id(info)) if space else str(info.get("kind", ""))})
	return out


## The open app in a compositor slot, as dragged from its window: its row, or {}.
func window_in(slot: int) -> Dictionary:
	for row: Dictionary in windows():
		if int(row.get("slot", -1)) == slot: return row
	return {}


func window(id: String) -> Dictionary:
	if not id: return {}
	# A private window never goes into Work Focus.
	if app and app.work_focus.active: return {}
	for row: Dictionary in windows():
		if row.id == id: return row
	return {}


## The island's photos, by title: [{"id", "name"}].
func photos() -> Array:
	var out := []
	if not app: return out
	for item: Dictionary in app.db.objects.values():
		if item.get("kind") == "photo" and item.get("asset"): out.append({"id": item.id, "name": app.db.title(item.id)})
	out.sort_custom(func(a, b): return a.name.naturalnocasecmp_to(b.name) < 0)
	return out


func photo(id: String) -> Texture2D:
	if not id or not app: return null
	var item: Dictionary = app.db.objects.get(id, {})
	if item.get("kind") != "photo": return null
	return Props.image(app.db.image_path(item, false))


## What a Computer shows for the open project: the work window it mirrors, else the desktop wallpaper.
func desk_picture() -> Texture2D:
	var screens = app.modules.get("screens") if app else null
	if not screens: return null
	if screens.mirroring() and screens.live == app.db.active and screens.local_image: return screens.local_image
	return screens.T3_SUNSET
