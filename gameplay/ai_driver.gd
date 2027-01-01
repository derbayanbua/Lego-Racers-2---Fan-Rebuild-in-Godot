# Computer opponent for the REBUILD race modes.
#
# Explicitly NOT the original AI. Its behaviour is invented for the rebuild:
# it follows the generated circuit's centreline with a speed-dependent
# look-ahead, eases off before bends, keeps its own lane so several opponents
# do not drive in single file, and recovers itself when it gets stuck.
#
# It produces the same packed control word a keyboard or pad produces
# (raw byte at bits 8..15: bit0 reverse, bit1 brake, bit2 throttle; signed
# steer at 16..23), so an opponent drives through exactly the same vehicle
# code path as a child does. It never moves the car directly, except for the
# explicit recovery reset, which goes through the vehicle's own reset_motion.
extends RefCounted

const STUCK_SPEED: float = 1.0
const STUCK_SECONDS: float = 2.5
const STEER_GAIN: float = 2.4
const LOOKAHEAD_BASE: float = 8.0
const LOOKAHEAD_PER_SPEED: float = 0.9
const BEND_PROBE_DISTANCE: float = 26.0
const BEND_SLOWDOWN: float = 0.32

var track
var skill: float = 0.8
var top_speed: float = 12.0
var lane: float = 0.0
var resets: int = 0

var _index: int = -1
var _stuck_time: float = 0.0

# Original cCarAIObject rules (own notes, values only), switched on
# by the original-world races. SOURCE_G: difficulty factor per world (FUN_00409950).
const SOURCE_G: Array = [0.35, 0.70, 0.50, 0.70, 0.70]
const SOURCE_BAND_TOP: float = 60.0         # 0x5320a0
const SOURCE_STUCK_SECONDS: float = 4.0     # 0x53207c
const SOURCE_REVERSE_SECONDS: float = 1.0   # state 5
const SOURCE_REVERSE2_SECONDS: float = 0.6  # state 6, 0x532080
const SOURCE_RESET_LIFT: float = 2.0        # FUN_00458540
var source_rules: bool = false
var world_number: int = 0
var _reverse_left: float = 0.0
var _stuck_tries: int = 0
# Current original line point, and state 7 (driving back to the line).
var _point: int = -1
var _returning: bool = false
var _off_time: float = 0.0
# Respawn pose +0x1fc: the line point, saved every 2 s with all wheels down.
const SAFE_SECONDS: float = 2.0
var safe_index: int = -1
var _safe_left: float = 0.0
const MAX_SKIP: int = 40 # line points of 3 units
# Positions and velocities of the other cars, set by the race each tick.
var other_cars: Array = []
var other_sizes: Array = [] # their model_radius
var other_velocities: Array = []
# Reactions (FUN_004577b0, own notes section 5, VERIFIED): once in 25 thinks,
# pickups first, then the gate, the cars, flying weapons and loose objects.
# Cars (FUN_00457dd0): one off the own course sends the lane back to the middle.
# One on it, only when random >= character a: closing faster than 26 within 20
# or faster than 10 within 5 -> steer away for 0.21 s; closing slower than 10
# within 6 -> change side, lane target +-0.3 (keeps its sign, coin flip in the
# middle). The lane follows its target by 5 % per think, not into a car beside
# it (FUN_00457260).
# [A] the rebuild lane is a fraction of the half width (same scale).
const REACT_SECONDS: float = 25.0 / 30.0
const AVOID_SECONDS: float = 0.21
const BESIDE_RANGE: float = 36.0
var obstacles: Array = [] # {position, weapon}, set by the race; not the own weapons
var _react_left: float = 0.0
var _avoid_left: float = 0.0
var _avoid_now: Dictionary = {}
# Seconds on a straight (+0x2E0). Long enough and with a filled tank the driver
# uses his turbo (FUN_00458be0).
var quiet: float = 0.0
var boosting: bool = false
var character_a: float = 0.5
var lane_target: float = 0.0
# Pickups an unarmed driver goes for (FUN_00458340): within the scan radius and
# 20 degrees off its nose; its lane becomes theirs, and until one has left the
# scan again nothing else is reacted to (+0x26C, FUN_00458D70).
# [A] a brick somebody else took lets go at once.
const SCAN_RADIUS: float = 45.8
var pickups: Array = [] # positions, set by the race; empty with a weapon in hand
var wanted: Vector3 = Vector3.INF
# Next gate {position, normal, radius}, set by the race (FUN_00458160): nearer
# than half the squared scan radius, within 45 degrees of the nose and facing
# along the drive. A driver whose way misses its middle by 0.8 of both half
# sizes goes back to the middle of the road and does not overtake.
const GATE_SQUARED: float = 1050.0
var gate: Dictionary = {}
var nemesis_free: bool = false # +0x308: gate missed or a car right ahead
# Driver character (FUN_00455d80, table 0x5320bc + index x 0x14, own notes
# §3, VERIFIED): five values a..e per driver index 1..8; a and d are scaled by
# the difficulty g. c is never read in the original.
const CHARACTER := [
	[0.9, 0.9, 0.9, 0.9, 0.9], [0.3, 0.8, 0.6, 0.9, 0.9], [0.4, 0.8, 0.6, 0.8, 0.6],
	[0.9, 0.5, 0.2, 0.4, 0.5], [0.8, 0.4, 0.6, 0.8, 0.8], [0.9, 0.3, 0.6, 0.6, 0.6],
	[0.8, 0.8, 0.8, 0.8, 0.8], [0.6, 0.9, 0.8, 0.8, 0.8],
]
# What a guard of the bonus games chases, null = nothing.
var chase_target = null
var character_b: float = 0.5
var character_d: float = 0.5
var character_e: float = 0.5


# [A] which index an opponent gets is not traced; the race passes its grid
# number 1..8.
func set_character(index: int, g: float) -> void:
	var row: Array = CHARACTER[clampi(index, 1, 8) - 1]
	character_a = float(row[0]) * g
	character_b = float(row[1])
	character_d = float(row[3]) * g
	character_e = float(row[4])
var _rng := RandomNumberGenerator.new()


# Adventure difficulty g (FUN_00411110), clamped 0.03..1.0.
static func adventure_g(progress: int, first_race_flag: bool, bonus: float, easy_world_case: bool) -> float:
	# easy_world_case: Dino Island boss race (world 2, track 5) -0.2 (corrected 18.11.).
	var g: float = progress * 0.14 + 0.30
	if progress == 0 and first_race_flag:
		g = 0.15
	g += bonus
	if easy_world_case:
		g -= 0.2
	return clampf(g, 0.03, 1.0)


# Boss drivers (own notes §7, cBergAIObject / cMechAIObject): same line
# library, no weapons, no avoidance turn, own tempo band and a shorter stuck
# time. Values per class (VERIFIED): tempo mark scale 0.00125; Berg gas-off
# 15 -> 42, brake 30 -> 42; Mech gas-off 15 -> 45, brake 30 -> 45; stuck 1.5 s.
const BOSS_RULES := {
	"berg": {"gas_low": 15.0, "brake_low": 30.0, "top": 42.0},
	"mech": {"gas_low": 15.0, "brake_low": 30.0, "top": 45.0},
}
const BOSS_STUCK_SECONDS: float = 1.5
const BOSS_MARK_SCALE: float = 0.00125
var boss: String = ""
# Fixed difficulty factor for a single driver (e.g. the Xalax boss); -1 = off.
var g_override: float = -1.0


# Race started again: forget the place on the line, keep driver and rules.
func restart() -> void:
	_index = -1
	_stuck_time = 0.0
	_reverse_left = 0.0
	_stuck_tries = 0
	_point = -1
	_returning = false
	_off_time = 0.0
	safe_index = -1
	_safe_left = 0.0
	chase_target = null
	_hunt_left = 0.0
	_hunt_rest = 0.0
	_react_left = 0.0
	_avoid_left = 0.0
	quiet = 0.0
	boosting = false
	nemesis_free = false
	wanted = Vector3.INF


# Guards of the bonus games (cBonusAIObject, 0x4557A0 / 0x455610): a car closer
# than 40 and less than 45 degrees off the nose is chased until it leaves that
# cone or has been getting away for 20 s; then the guard rests for 10 s.
const GUARD_RANGE: float = 40.0
const GUARD_SECONDS: float = 20.0
const GUARD_REST_SECONDS: float = 10.0
var guard: bool = false
var _hunt_left: float = 0.0
var _hunt_distance: float = 0.0
var _hunt_rest: float = 0.0


func watch(vehicle: Node3D, prey: Vector3, delta: float) -> void:
	var way: Vector3 = prey - vehicle.global_position
	var ahead: bool = way.normalized().dot(-vehicle.global_basis.z) > cos(PI / 4.0)
	_hunt_rest -= delta
	if _hunt_left > 0.0:
		if way.length() > _hunt_distance:
			_hunt_left -= delta
		if _hunt_left <= 0.0 or not ahead:
			_hunt_left = 0.0
			_hunt_rest = GUARD_REST_SECONDS
			_returning = true
	elif _hunt_rest <= 0.0 and ahead and way.length() < GUARD_RANGE:
		_hunt_left = GUARD_SECONDS
	_hunt_distance = way.length()
	chase_target = prey if _hunt_left > 0.0 else null


func use_boss_rules(kind: String) -> void:
	boss = kind if BOSS_RULES.has(kind) else "berg"


func use_source_rules(world: int) -> void:
	source_rules = true
	world_number = clampi(world, 0, SOURCE_G.size() - 1)
	lane_target = 0.0


# Hard top speed per AI car: 60 * 0.5 * g + 60 * 0.5 = 30 * (1 + g) (FUN_00455d80).
func source_top_speed() -> float:
	if not boss.is_empty():
		return float(BOSS_RULES[boss].top)
	return 30.0 * (1.0 + (g_override if g_override >= 0.0 else float(SOURCE_G[world_number])))


# Tempo band of FUN_00456a00: [gas-off speed, brake speed] for marker t.
func source_band(t: float) -> Vector2:
	if not boss.is_empty():
		var r: Dictionary = BOSS_RULES[boss]
		return Vector2(lerpf(r.gas_low, r.top, t), lerpf(r.brake_low, r.top, t))
	var low: Vector2 = Vector2(15.0, 25.0) if world_number == 1 else Vector2(20.0, 35.0)
	return Vector2(lerpf(low.x, SOURCE_BAND_TOP, t), lerpf(low.y, SOURCE_BAND_TOP, t))


func _init(p_track, p_skill: float, p_top_speed: float, p_lane: float) -> void:
	track = p_track
	skill = clampf(p_skill, 0.3, 0.99)
	top_speed = maxf(p_top_speed, 1.0)
	lane = clampf(p_lane, -0.45, 0.45)
	lane_target = lane
	_rng.randomize()


# Returns {"packed": int, "reset": bool, "transform": Transform3D}.
# When reset is true the caller applies the transform through
# vehicle.reset_motion(and ignores packed for that tick.
func compute(vehicle: CharacterBody3D, delta: float, racing: bool) -> Dictionary:
	var position: Vector3 = vehicle.global_position
	_index = track.nearest_index(position, _index)
	if not racing:
		_stuck_time = 0.0
		return {"packed": 0, "reset": false, "transform": Transform3D.IDENTITY}
	var velocity: Vector3 = vehicle.velocity
	var speed: float = Vector3(velocity.x, 0.0, velocity.z).length()

	if source_rules:
		speed = velocity.length()
		return _compute_source(vehicle, position, speed, delta)

	# Recovery: stuck against something, or somehow off the circuit.
	if speed < STUCK_SPEED:
		_stuck_time += delta
	else:
		_stuck_time = 0.0
	var off_track: bool = position.distance_to(track.centerline[_index]) > track.road_half_width + track.apron_width + 4.0 \
		or position.y < track.centerline[_index].y - 8.0
	if _stuck_time > STUCK_SECONDS or off_track:
		_stuck_time = 0.0
		resets += 1
		return {"packed": 0, "reset": true, "transform": recovery_transform(_index)}

	# Steering toward a look-ahead point on this opponent's own lane.
	var ahead: int = track.index_ahead(_index, LOOKAHEAD_BASE + speed * LOOKAHEAD_PER_SPEED)
	var target: Vector3 = track.centerline[ahead] + track.normals[ahead] * track.road_half_width * lane
	var to_target: Vector3 = target - position
	to_target.y = 0.0
	var forward: Vector3 = -vehicle.global_basis.z
	forward.y = 0.0
	var steer: float = 0.0
	if to_target.length() > 0.01 and forward.length() > 0.01:
		var f: Vector3 = forward.normalized()
		var t: Vector3 = to_target.normalized()
		var angle: float = atan2(f.cross(t).y, f.dot(t))
		steer = clampf(angle * STEER_GAIN, -1.0, 1.0)

	# Speed: skill sets the ceiling, a bend ahead lowers it.
	var probe: int = track.index_ahead(_index, BEND_PROBE_DISTANCE)
	var bend: float = absf(_flat(track.tangents[_index]).angle_to(_flat(track.tangents[probe])))
	var desired: float = top_speed * skill * (1.0 - BEND_SLOWDOWN * clampf(bend / 1.2, 0.0, 1.0))
	var raw: int = 0
	if speed < desired:
		raw |= 4
	var signed_steer: int = int(roundf(steer * 127.0))
	return {"packed": (raw << 8) | ((signed_steer & 255) << 16), "reset": false, "transform": Transform3D.IDENTITY}


# FUN_004560f0 / FUN_00456a00 / FUN_00457430: follows the original line points,
# tempo band from the point's mark, hard cap 30 (1 + g), stuck after 4 s on one
# point -> state 5 (reverse 1.0 s), state 6 (0.6 s, clock from 0); the second
# time after state 5 reset 2.0 above the current line point.
# [A] a car facing backwards turns round; the original may also drive the line
# backwards (FUN_00458a70).
func _compute_source(vehicle: CharacterBody3D, position: Vector3, speed: float, delta: float) -> Dictionary:
	var before: int = _point
	_point = track.nearest_source(position) if _point < 0 else track.advance_source(_point, position)
	# Below the section's floor: sort in again; another 100 below: put back.
	var fallen: bool = false
	if position.y < float(track.source[_point].floor):
		fallen = not _sort_in(position) or position.y < float(track.source[_point].floor) - 100.0
	if _off_time > 1.5:
		_off_time = 0.0
		_returning = true
		fallen = fallen or not _sort_in(position)
	if (_point != before or chase_target != null and speed > 2.0) and _reverse_left <= 0.0:
		_stuck_time = 0.0
	else:
		_stuck_time += delta
	_safe_left -= delta
	if safe_index < 0 or (_safe_left <= 0.0 and int(vehicle.get("wheel_contacts")) == 4):
		safe_index = int(track.source[_point].at)
		_safe_left = SAFE_SECONDS
	var p: Dictionary = track.source[_point]
	var up: Vector3 = vehicle.global_basis.y
	var heading: Vector3 = track.source_heading(_point)
	if _reverse_left > 0.0:
		var first: bool = _reverse_left > SOURCE_REVERSE2_SECONDS
		_reverse_left -= delta
		if first and _reverse_left <= SOURCE_REVERSE2_SECONDS:
			_stuck_time = 0.0
			_stuck_tries += 1
	if _reverse_left > 0.0 and _stuck_tries < 2 and not fallen:
		return {"packed": (1 << 8) | ((int(_turn(vehicle, heading) * 127.0) & 255) << 16), "reset": false, "transform": Transform3D.IDENTITY}
	if _stuck_tries >= 2 or fallen:
		_stuck_time = 0.0
		_stuck_tries = 0
		_reverse_left = 0.0
		_returning = false
		resets += 1
		var pose: Transform3D = recovery_transform(safe_index if fallen else int(track.source[_point].at))
		pose.origin += Vector3.UP * (SOURCE_RESET_LIFT - 1.0)
		_point = track.nearest_source(pose.origin)
		return {"packed": 0, "reset": true, "transform": pose}
	if _stuck_time > (BOSS_STUCK_SECONDS if not boss.is_empty() else SOURCE_STUCK_SECONDS):
		_stuck_time = 0.0
		_reverse_left = SOURCE_REVERSE_SECONDS + SOURCE_REVERSE2_SECONDS

	var to_point: Vector3 = p.position - position
	var width: float = minf(p.width_a, p.width_b)
	var raw: int = 4
	var turn: float = 0.0
	if _returning and to_point.length() < width:
		_returning = false
	_avoid_left -= delta
	_react_left -= delta
	if _react_left <= 0.0 and not guard:
		_react_left += REACT_SECONDS
		if boss.is_empty():
			_react(vehicle, position, speed, heading)
		else:
			_react_on_foot(vehicle, position, speed, heading)
	elif wanted != Vector3.INF:
		_aim_at_pickup(vehicle, position)
	if chase_target != null:
		turn = _turn(vehicle, chase_target - position)
	elif _avoid_left > 0.0: # state 2 (FUN_00457ab0)
		turn = _turn(vehicle, _avoid_now.heading)
		raw = _avoid_now.raw
	elif _returning: # state 7
		var mix: float = clampf((to_point.length() - width) / (3.0 * width), 0.0, 1.0)
		turn = _turn(vehicle, heading.lerp(to_point.normalized(), mix))
	else:
		# Sideways offset as a share of the half width on that side: the line
		# point lies to the car's right when positive.
		var side: float = p.direction.cross(up).normalized().dot(to_point)
		var offset: float = side / float(p.width_a if side >= 0.0 else p.width_b)
		if before < 0:
			lane = offset
		turn = _turn(vehicle, heading)
		quiet = quiet + delta if absf(turn) < 0.2 and int(p.mark) <= 50 else 0.0
		turn -= (offset - lane) * 0.6
		lane_target = clampf(lane_target, -0.9, 0.9)
		if absf(lane_target - lane) <= 0.05 or not _beside(vehicle, position, lane_target > lane):
			lane = lerpf(lane, lane_target, 0.05)
		if absf(offset) > 1.0 or (absf(offset) > 0.9 and absf(side) < 10.0 and speed > 20.0):
			raw = 2 if absf(offset) > 0.9 and absf(side) < 10.0 and speed > 20.0 else 0
			turn *= 1.0 + character_b
			_off_time += delta
		else:
			_off_time = 0.0
		if int(p.mark) > 0:
			var scale: float = BOSS_MARK_SCALE if not boss.is_empty() else 0.01
			var band: Vector2 = source_band(1.0 - int(p.mark) * scale)
			if speed > band.y:
				raw |= 2
			elif speed > band.x:
				raw &= ~4
		if speed > source_top_speed() and not boosting:
			raw &= ~4
	if boosting:
		raw |= 0x10
	return {"packed": (raw << 8) | ((int(clampf(turn, -1.0, 1.0) * 127.0) & 255) << 16), "reset": false, "transform": Transform3D.IDENTITY}


# Nearest point of the whole line. [A] false when that is another part of the
# track: the car would miss gates, so it is put back where it left the line.
func _sort_in(position: Vector3) -> bool:
	var nearest: int = track.nearest_source(position)
	var skipped: int = absi(int(track.source[nearest].at) - int(track.source[_point].at))
	if not guard and mini(skipped, track.segments - skipped) > MAX_SKIP:
		return false
	_point = nearest
	return true


# Steering share toward a direction: sqrt(1 - cos), + = left.
func _turn(vehicle: CharacterBody3D, heading: Vector3) -> float:
	var d: Vector3 = heading.normalized()
	var amount: float = sqrt(1.0 - clampf(d.dot(-vehicle.global_basis.z), -1.0, 1.0))
	return amount if d.dot(vehicle.global_basis.x) <= 0.0 else -amount


func _react(vehicle: CharacterBody3D, position: Vector3, speed: float, heading: Vector3) -> void:
	if wanted == Vector3.INF:
		boosting = quiet >= 1.0 if boosting else quiet > 0.5 + character_b and float(vehicle.get("turbo_tank")) > 0.5 * character_d
	_aim_at_pickup(vehicle, position)
	if wanted != Vector3.INF:
		return
	nemesis_free = _misses_gate(vehicle, position)
	if nemesis_free:
		lane_target = 0.0
		return
	var cars: Array = range(other_cars.size()).filter(func(i): return other_cars[i].distance_to(position) < SCAN_RADIUS)
	var forward: Vector3 = -vehicle.global_basis.z
	cars.sort_custom(func(a, b): return (other_cars[a] - position).normalized().dot(forward) > (other_cars[b] - position).normalized().dot(forward))
	for i: int in cars:
		if absf(lane_target - lane) > 0.05:
			break
		if _miss(vehicle, other_cars[i] - position, other_sizes[i]) >= 1.0:
			lane_target = 0.0
			continue
		if _rng.randf() < character_a:
			continue
		var distance: float = other_cars[i].distance_to(position)
		var closing: float = speed - vehicle.velocity.normalized().dot(other_velocities[i])
		if closing > 26.0 and distance < 20.0 or closing > 10.0 and distance < 5.0:
			if _avoid(vehicle, position, speed, heading, other_cars[i], other_sizes[i]):
				nemesis_free = true
				return
		elif closing > 0.0 and closing < 10.0 and distance < 6.0:
			lane_target = 0.3 * (signf(lane_target) if absf(lane_target) > 0.05 else 1.0 if _rng.randf() > 0.5 else -1.0)
	for weapon: bool in [true, false]:
		for thing: Dictionary in obstacles:
			if thing.weapon == weapon and thing.position.distance_to(position) < SCAN_RADIUS and (not weapon or _rng.randf() < character_e) \
					and _avoid(vehicle, position, speed, heading, thing.position, thing.size):
				return


# The walking bosses (0x454070, 0x45A740) only know the next gate, which they
# turn to by up to 45 degrees when they would miss it (0x4544A0), and loose things.
func _react_on_foot(vehicle: CharacterBody3D, position: Vector3, speed: float, heading: Vector3) -> void:
	var miss: float = minf(_gate_miss(vehicle, position), 1.0)
	if miss >= 0.8:
		var side: float = signf((gate.position - position).dot(vehicle.global_basis.x))
		_avoid_now = {"heading": (-vehicle.global_basis.z).rotated(vehicle.global_basis.y, -side * deg_to_rad(45.0 * miss)),
			"raw": 0 if speed > 20.0 and miss > 0.9 else 4}
		_avoid_left = AVOID_SECONDS
		return
	for thing: Dictionary in obstacles:
		if not thing.weapon and thing.position.distance_squared_to(position) < GATE_SQUARED \
				and _avoid(vehicle, position, speed, heading, thing.position, thing.size, 5.0, 30.0):
			return


# How far the way passes an object, as a share of half of both sizes (FUN_004b7250);
# from 1 on it misses, also when the object lies behind. The size of a model is
# the distance of its farthest point from its origin (0x4A30E0).
func _miss(vehicle: CharacterBody3D, way: Vector3, size: float) -> float:
	var velocity: Vector3 = vehicle.velocity
	if velocity.length() < 1.0 or way.dot(velocity) < 0.0:
		return INF
	return way.cross(velocity.normalized()).length() / (0.5 * (vehicle.model_radius + size))


# Steering away (FUN_00457ab0): from own speed 10, nearness n = 1 - miss, line
# heading turned away by (0.5 + 0.5 n) * 50 deg; above 35: n > 0.5 gas off,
# n > 0.8 brake.
func _avoid(vehicle: CharacterBody3D, position: Vector3, speed: float, heading: Vector3, at: Vector3, size: float, slowest: float = 10.0, fast: float = 35.0) -> bool:
	var near: float = 1.0 - _miss(vehicle, at - position, size)
	if speed < slowest or near < 0.0:
		return false
	var side: float = 1.0 if heading.cross(vehicle.global_basis.y).dot(at - position) >= 0.0 else -1.0
	_avoid_now = {"heading": heading.rotated(vehicle.global_basis.y, side * deg_to_rad((0.5 + 0.5 * near) * 50.0)),
		"raw": 4 if speed <= fast or near <= 0.5 else 2 if near > 0.8 else 0}
	_avoid_left = AVOID_SECONDS
	return true


# A car in the quarter to the left (a growing lane) or right (FUN_004b73d0).
func _beside(vehicle: CharacterBody3D, position: Vector3, left: bool) -> bool:
	var out: Vector3 = vehicle.global_basis.x * (-1.0 if left else 1.0)
	return other_cars.any(func(at): return at.distance_to(position) < BESIDE_RANGE and (at - position).dot(out) > absf((at - position).dot(vehicle.global_basis.z)))


func _aim_at_pickup(vehicle: CharacterBody3D, position: Vector3) -> void:
	if wanted != Vector3.INF:
		if not pickups.has(wanted) or wanted.distance_to(position) > SCAN_RADIUS:
			wanted = Vector3.INF
		return
	var best: float = cos(deg_to_rad(20.0))
	for at: Vector3 in pickups:
		var ahead: float = (at - position).normalized().dot(-vehicle.global_basis.z)
		if ahead > best and at.distance_to(position) < SCAN_RADIUS:
			best = ahead
			wanted = at
	if wanted != Vector3.INF:
		var p: Dictionary = track.source[track.nearest_source(wanted)]
		var side: float = p.direction.cross(vehicle.global_basis.y).normalized().dot(p.position - wanted)
		lane_target = clampf(side / float(p.width_a if side >= 0.0 else p.width_b), -0.9, 0.9)


func _misses_gate(vehicle: CharacterBody3D, position: Vector3) -> bool:
	return _gate_miss(vehicle, position) >= 0.8


# -1 = no gate to care for.
func _gate_miss(vehicle: CharacterBody3D, position: Vector3) -> float:
	if gate.is_empty():
		return -1.0
	var way: Vector3 = gate.position - position
	var fwd: Vector3 = _flat(-vehicle.global_basis.z).normalized()
	var cone: float = cos(PI / 4.0)
	if way.length_squared() > GATE_SQUARED or _flat(way).normalized().dot(fwd) < cone \
			or absf(_flat(way).normalized().dot(_flat(gate.normal).normalized())) < cone:
		return -1.0
	return _miss(vehicle, way, float(gate.radius))


# Pose on the centreline at `index`, facing along the loop, slightly lifted so
# the car settles onto the road instead of starting inside it.
func recovery_transform(index: int) -> Transform3D:
	if track.has_method("drivable_index"):
		index = track.drivable_index(index)
	var tangent: Vector3 = _flat(track.tangents[index])
	if tangent.length() < 0.001:
		tangent = Vector3.FORWARD
	var origin: Vector3 = track.centerline[index] + track.normals[index] * track.road_half_width * (0.0 if source_rules else lane) + Vector3.UP * 1.0
	return Transform3D(Basis.looking_at(tangent.normalized(), Vector3.UP), origin)


func progress_index() -> int:
	return _index


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)
