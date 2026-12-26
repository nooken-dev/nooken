extends RefCounted
## One movement state per resident. Yield before the player gets close and
## preserve the requested line of travel, including click-to-walk routes.
const Config := preload("res://config/game_config.gd")
const RADIUS := .315
const SPACE := 1.024
const FRIEND := .90
const SHOULDER := .16

# The stage moves visitors in order. Share their footprints across the pass,
# updating each one before the next visitor checks it. Hidden actors don't
# occupy a footprint, even when another visitor made them fade this frame.
class Crowd:
	var positions := PackedVector2Array()
	var current := 0

	func begin(guests: Array) -> void:
		positions.resize(guests.size())
		for i in guests.size():
			positions[i] = _visible_position(guests[i].actor)

	func moved(actor: Node3D) -> void:
		positions[current] = _visible_position(actor)

	func clear_at(point: Vector2, distance := FRIEND) -> bool:
		for i in positions.size():
			if i != current and point.distance_to(positions[i]) < distance:
				return false
		return true

	static func _visible_position(actor: Node3D) -> Vector2:
		if not actor.visible:
			return Vector2.INF
		var at := actor.position
		return Vector2(at.x, at.z)


var speed := .0
var _side := .0
var _axis := Vector2.ZERO
var _choose_in := .0
var _jam := .0
var _fade := .0
var _away := .0
var _checked := Vector2.INF
var _resident := Vector2.INF
var _revision := -1
var _area := ""
var _connected := false


static func _position(actor: Node3D) -> Vector2:
	var at := actor.position
	return Vector2(at.x, at.z)


# Clip only inward motion. The result stays on the original movement segment.
static func _shorten(start: Vector2, end: Vector2, centre: Vector2, gap: float) -> Vector2:
	if end.distance_squared_to(centre) >= minf(start.distance_squared_to(centre), gap * gap):
		return end
	var delta := centre - start
	var dir := start.direction_to(end)
	if delta.dot(dir) <= .0:
		return end
	var across := delta.cross(dir)
	var stop := delta.dot(dir) - sqrt(maxf(.0, gap * gap - across * across))
	return start + dir * maxf(.0, stop - .0002)


static func _clip_crowd(start: Vector2, end: Vector2, crowd: Crowd) -> Vector2:
	var positions := crowd.positions
	for i in positions.size():
		if i == crowd.current:
			continue
		var centre := positions[i]
		# _shorten returns immediately when the endpoint is this far away.
		if end.distance_squared_to(centre) < FRIEND * FRIEND:
			end = _shorten(start, end, centre, FRIEND)
	return end


# A shoulder can be occupied by another resident. If a sidestep would
# cross the player, bend the path around them instead of stalling.
static func _round_player(world, at: Vector2, point: Vector2, centre: Vector2, gap: float) -> Vector2:
	var limit := minf(gap, at.distance_to(centre))
	if point.distance_to(centre) >= limit:
		return point
	var outer := centre + centre.direction_to(point) * (limit + .002)
	var step := (outer - at).limit_length(at.distance_to(point))
	return world._try_move(at, step, RADIUS)


static func _other_clear(world, guest: Dictionary, p: Vector2, distance := FRIEND) -> bool:
	for other: Dictionary in world.visitors.values():
		if other.actor != guest.actor and other.actor.visible:
			if p.distance_to(_position(other.actor)) < distance:
				return false
	return true


# A wall can shift the visual rig independently of its footprint. Give the
# player and any carried parcel room for that shift without altering physics.
static func _shift(actor) -> Vector2:
	if actor._walls and actor._walls._last.distance_to(_position(actor)) < .10:
		return actor._walls._offset
	return Vector2.ZERO


static func _space(world, actor: Node3D, relative: Vector2) -> float:
	var padding := .0
	if world.hands and not world.player_action:
		padding = clampf(world.player.held_size.z, .08, .42)
	var drift := _shift(world.player) - _shift(actor)
	return SPACE + padding + maxf(.0, drift.dot(relative.normalized()))


# Allow a grazing line around a corner, but never ask a visitor on the
# other side of a solid wall to move out of the way.
func _same_side(world, start: Vector2, at: Vector2) -> bool:
	# Reuse a sightline while both characters stand still. Native walk
	# checks every substep and costs more than an ordinary idle pose.
	if _revision == world.db.revision and _area == world.db.area and start == _checked and at == _resident:
		return _connected
	_area = world.db.area
	_revision = world.db.revision if world.sliding.is_empty() else -1
	_checked = start
	_resident = at
	var line := at - start
	var side := line.normalized().orthogonal() * .19
	for shift: Vector2 in [Vector2.ZERO, side, -side]:
		var reach: Vector2 = world._try_move(start + shift, line, .12)
		if reach.distance_squared_to(at + shift) < .0001:
			_connected = true
			return true
	_connected = false
	return false


# Probe both shoulders with exactly the same swept walk used for a real step.
# Commit to one side for a short time, even when the heading varies a little.
func _choose(world, guest: Dictionary, at: Vector2, forward: Vector2, lateral: float, lane: float, crowd: Crowd) -> void:
	_axis = forward
	_choose_in = .17
	var best := .0
	_side = .0
	for sign_dir in [1., -1.]:
		var delta: Vector2 = forward.orthogonal() * (lane * sign_dir - lateral)
		var point: Vector2 = world._try_move(at, delta, RADIUS)
		var space: float = (lateral + (point - at).dot(forward.orthogonal())) * sign_dir
		if space < lane - .09 or not crowd.clear_at(point):
			continue
		var score := 3. - delta.length()
		# If both exits are equally clear, the pair split across the lane.
		if (sign_dir > .0) == (guest.actor.kind == "otter"):
			score += .14
		if score > best:
			best = score
			_side = sign_dir
	# A sudden lane change across the player's path is slower than going
	# around the furniture in front of us. Keep the same shoulder if possible.
	if _side * lateral < -.57:
		var escape: Vector2 = world._try_move(at, forward * .55, RADIUS)
		if (escape - at).dot(forward) > .24 and crowd.clear_at(escape):
			_side = .0


# The planner sees permanent obstacles. Steer around a moving visitor on
# the last metre of a route, even if both are running for the same player.
# A head-on pair both turn to their own right. Probe the other side if a
# wall blocks that turn. The normal swept step still enforces clearance.
func _pass_resident(world, at: Vector2, direction: Vector2, crowd: Crowd) -> Vector2:
	var obstacle := Vector2.ZERO
	var best := 1.48 * 1.48
	for i in crowd.positions.size():
		if i == crowd.current: continue
		var delta := crowd.positions[i]-at
		if delta.length_squared() >= best or delta.dot(direction) <= .0: continue
		if absf(delta.cross(direction)) >= FRIEND + .12: continue
		best = delta.length_squared()
		obstacle = delta
	if obstacle == Vector2.ZERO: return direction
	var inward := obstacle.normalized()
	var tangent := inward.orthogonal()
	if direction.dot(tangent) < -.025: tangent = -tangent
	var forward := clampf((obstacle.length()-FRIEND-.11)*1.45,-.14,.75)
	for sign_dir in [1.,-1.]:
		var bend: Vector2 = (tangent*sign_dir+inward*forward).normalized()
		var reach: Vector2 = world._try_move(at,bend*.49,RADIUS)
		if (reach-at).dot(bend)>.34 and crowd.clear_at(reach,FRIEND-.04):
			return bend
	return direction


func _steer(world, guest: Dictionary, at: Vector2, start: Vector2, goal: Vector2, gap: float, dt: float, crowd: Crowd) -> Vector2:
	_choose_in -= dt
	var step := goal - start
	var relative := at - start
	var ahead := step.normalized()
	var offset := relative.dot(ahead.orthogonal())
	var along := relative.dot(ahead)
	var pace := step.length() / maxf(dt, .0001)
	var lane := gap + SHOULDER
	var closing := gap > .0 and along > .0 and along < 1.82 + pace * .36 and absf(offset) < lane
	var dest: Vector2 = guest.target - at
	var wish := Vector2.ZERO
	var acceleration := 4.3
	if closing:
		if _choose_in <= .0 or ahead.dot(_axis) < .82:
			_choose(world, guest, at, ahead, offset, lane, crowd)
		acceleration = 24.
		if _side:
			var shift := lane * _side - offset
			var rate := minf(clampf(pace * .85, 2.48, 4.08), sqrt(30. * absf(shift)))
			wish = ahead.orthogonal() * signf(shift) * rate
		else:
			# In a one-person lane, give way toward the next opening.
			wish = ahead * minf(5.55, pace + .41)
		guest.timer = maxf(guest.timer, .82)
	elif gap > .0 and relative.length() < gap + .07:
		wish = relative.normalized() * 1.35
		acceleration = 14.
	elif _choose_in > .0:
		acceleration = 18.
	elif guest.has("work"):
		# A worker approaches the task's next waypoint. Normal shoulder,
		# collision and jam handling still take precedence over that route.
		acceleration = 14.
		if dest.length() > .035:
			var pace_limit: float = minf(guest.work.pace, sqrt(22. * dest.length()))
			var direction := dest.normalized()
			if gap > .0 and relative.length() < gap + .39 and direction.dot(relative.normalized()) < -.35:
				var lateral := relative.normalized().orthogonal()
				var side := signf(direction.dot(lateral))
				if not side: side = 1.
				direction = (lateral * side + direction * .26).normalized()
			wish = _pass_resident(world,at,direction,crowd) * pace_limit
	elif guest.vel.length() > .95:
		acceleration = 18.
	elif relative.length() > 1.73 and dest.length() > .14:
		wish = dest.normalized() * .86
	return guest.vel.move_toward(wish, acceleration * dt)


# A completely trapped visitor cannot step aside or back up. Fade before
# releasing the last few centimetres of path. Return only on verified land.
func _opacity(world, guest: Dictionary, amount: float) -> void:
	if _fade == amount:
		return
	_fade = amount
	world.Props.alpha(guest.actor, smoothstep(.0, 1., amount))
	guest.actor.visible = amount < 1.


func selectable() -> bool:
	return _fade < .56


func place(world, guest: Dictionary, point: Vector2) -> void:
	# A build or an arrival can replace the ground under a visitor.
	guest.actor.position = Vector3(point.x, world.altitude(point), point.y)
	guest.target = point
	guest.timer = 1.
	guest.vel = Vector2.ZERO
	speed = .0
	_choose_in = .0
	_away = .0
	_jam = .0
	_opacity(world, guest, .999)


func _return(world, guest: Dictionary, player: Vector2, dt: float, crowd: Crowd) -> void:
	guest.actor.visible = false
	_away -= dt
	if _away > .0:
		return
	for i in 48:
		var p: Vector2 = guest.home + Vector2.RIGHT.rotated(i * 2.4) * (sqrt(float(i)) * .59 + float(i) * .08)
		if p.distance_to(player) < 1.68 or not crowd.clear_at(p):
			continue
		if (world.db.outdoors(world.db.area) and not world.bay.can_walk(p)) or not world.db.native.can_stand(world.db.area, p, .51):
			continue
		place(world, guest, p)
		return
	_away = .52


func advance(world, guest: Dictionary, start: Vector2, intended: Vector2, goal: Vector2, dt: float, crowd: Crowd) -> Vector2:
	speed = .0
	var actor = guest.actor
	if actor.assignment == "balloon_attention":
		guest.vel = Vector2.ZERO
		return goal
	if _away > .0:
		_return(world, guest, goal, dt, crowd)
		return goal
	if not actor.visible:
		return goal
	var at := crowd.positions[crowd.current]
	var work = guest.get("work")
	if actor._knockout > .0 or (work and work.live == "failed"):
		guest.vel = Vector2.ZERO
		guest.wave = .0
		actor.position.y = world.altitude(at)
		_opacity(world, guest, move_toward(_fade, .0, dt * 5.))
		return goal
	var gap := .0
	var relative := at - start
	var defer_probe := false
	if relative.length_squared() < 15.:
		gap = _space(world, actor, relative)
		var buffer := .43 if guest.has("work") else .1
		if relative.length() > gap + buffer:
			var step := intended - start
			if relative.dot(step) <= .0:
				gap = .0
			elif world.sliding.is_empty():
				# Outside the lane, steering is independent of the wall between us.
				defer_probe = absf(relative.dot(step.normalized().orthogonal())) >= gap + SHOULDER
		if gap > .0 and not defer_probe and not _same_side(world, start, at):
			gap = .0
	if (gap > .0 and start.distance_to(at) < .66) or not crowd.clear_at(at, .65):
		# Arriving at a destination already occupied by a resident.
		_opacity(world, guest, 1.)
		_away = .22
		return goal
	guest.timer -= dt
	guest.wave = maxf(guest.wave - dt, .0)
	if guest.timer < .0 and not guest.has("work"):
		guest.target = guest.home + Vector2.RIGHT.rotated(randf() * TAU) * randf_range(.7, 2.6)
		guest.timer = randf_range(3.84, 9.25) * Config.number("world.crew","resident_pause_scale",1.,.25,4.)
	guest.vel = _steer(world, guest, at, start, intended, gap, dt, crowd)
	var arrived: Vector2 = world._try_move(at, guest.vel * dt, RADIUS)
	if defer_probe:
		# The crowd can only shorten this step. Check the wall if the two
		# actual steps could bring the player and resident into contact.
		var reach := at.distance_to(arrived) + start.distance_to(goal)
		if relative.length() > gap + reach + .001 or not _same_side(world, start, at):
			gap = .0
	var point := _round_player(world, at, arrived, start, gap)
	point = _clip_crowd(at, point, crowd)
	point = _shorten(at, point, start, gap)
	if point != arrived and (not world.db.native.can_stand(world.db.area, point, RADIUS) or (world.db.outdoors(world.db.area) and not world.bay.can_walk(point))):
		point = at
	actor.position = Vector3(point.x, world.altitude(point), point.y)
	speed = at.distance_to(point) / maxf(dt, .0001)
	if speed < .06 and at.distance_to(guest.target) > .28 and at.distance_to(start) > 1.73:
		guest.timer = minf(guest.timer, .78)
	var end := _shorten(start, goal, point, gap)
	if end != goal and (not world.db.native.can_stand(world.db.area, end, world.RADIUS) or (world.db.outdoors(world.db.area) and not world.bay.can_walk(end))):
		end = start
	if end != goal and start.distance_to(end) < dt * .22:
		_jam += dt
	else:
		_jam = .0
	_opacity(world, guest, move_toward(_fade, 1. if _jam > .18 else .0, dt * 5.))
	if _fade >= 1.:
		_jam = .0
		_away = .88
		return goal
	return end
