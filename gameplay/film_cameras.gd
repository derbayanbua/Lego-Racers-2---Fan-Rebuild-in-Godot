# Cameras beside the track that film the race: after the finish, in the action
# replay and in the demo run of the menu.
#
# Original (cCinematicManager 0x45BCF0 ff., cCinematicCamera 0x45B2B0), values only:
#  - a camera can film what is in front of it, 6.3 to 109.5 away (squares 40 and
#    12000, 0x45B4C0), also 1.5 s ahead of a moving car; the nearest one is taken,
#    never the same twice running (0x45BDA0, 0x45BDD0)
#  - the car with the most important event is filmed (0x44A870): hit 10, weapon
#    used 9, fires 6, bumped 5, leader 7, others 4, on foot 3, hidden 0; the car
#    of the view counts at least 8. A shot lasts 1.5 to 7.5 s; from 1.5 + 0..3 s
#    on (1.5 s for a weapon) something more important may interrupt it, and it
#    ends once the car has been out of sight with 1.5 s gone
#  - the picture follows the car with 16 / s; view angle = 6 x the angle of the
#    car's size, 20 to 100 degrees, 1 % of the way per step (0x45CB70, 0x45CD60)
#  - a camera with "cine_spline<n>" runs along it as far as the car has come on
#    the line "cine_track<n>" (0x45D280), view angle 100
#  - without a camera the view sits on the nose of the car (0x45D920)
# [A] size of a car 2, "bumped" is any impact that shakes it.
extends RefCounted

const LH = preload("res://shared/lh_to_godot.gd")
const FilmSpline = preload("res://gameplay/story/film_spline.gd")
const NEAR_SQUARED: float = 40.0
const FAR_SQUARED: float = 12000.0
const CAR_SIZE: float = 2.0
const HIT_SECONDS: float = 2.0
const BUMP_SECONDS: float = 3.0
const WEAPON_SECONDS := {2: 5.0, 5: 1.0, 6: 7.0, 7: 0.0} # by weapon, others 3 (0x448330)

var cameras: Array[Dictionary] = [] # {at, front, path?, from?, along?}
var _shots: Dictionary = {}         # view -> shot
var _news: Dictionary = {}          # car -> {hits, fired, hit, weapon, bump, shake}


func setup(records: Array, splines: Array, layers) -> void:
	var by_name := {}
	for s: Dictionary in splines:
		by_name[str(s.name)] = s
	for r: Dictionary in records:
		if str(r["class"]) != "cCinematicCamera" or layers != null and not layers.active(r):
			continue
		var entry := {"at": LH.vec(r.transform.position), "front": LH.vec(r.transform.forward)}
		var words: PackedStringArray = str(r.name).split(" ", false, 1)
		var number: int = int(words[1]) if words.size() > 1 else 0
		var path = by_name.get("cine_spline%d" % number)
		var line = by_name.get("cine_track%d" % number)
		if path != null and line != null and line.points.size() > 1:
			entry.path = FilmSpline.new(path)
			entry.from = _spot(line.points[0])
			entry.along = _spot(line.points[1]) - entry.from
		cameras.append(entry)


static func _spot(point: Dictionary) -> Vector3:
	return Vector3(point.position[0], point.position[1], point.position[2])


func clear() -> void:
	_shots.clear()
	_news.clear()


# How worth filming each car is; states = weapon states of the race or [].
func importance(players: Array, states: Array, first: int, delta: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i: int in range(players.size()):
		var vehicle = players[i].vehicle
		var state: Dictionary = states[i] if i < states.size() else {}
		var hits: int = int(state.get("hits_taken", 0))
		var fired: int = int(state.get("fired", 0))
		var n: Dictionary = _news.get_or_add(i, {"hits": hits, "fired": fired, "held": 0, "hit": 0.0, "weapon": 0.0, "bump": 0.0, "shake": 0.0})
		n.hit = maxf(n.hit - delta, 0.0) + HIT_SECONDS * maxi(hits - n.hits, 0)
		n.bump = maxf(n.bump - delta, 0.0)
		if vehicle.shake_left > n.shake and n.bump == 0.0:
			n.bump = BUMP_SECONDS
		n.weapon = maxf(n.weapon - delta, 0.0)
		if fired > n.fired:
			n.weapon = float(WEAPON_SECONDS.get(n.held, 3.0))
		n.merge({"hits": hits, "fired": fired, "shake": vehicle.shake_left, "held": int(state.get("held", 0))}, true)
		out.append(0 if float(state.get("stealth", 0.0)) > 0.0 else 10 if n.hit > 0.0 else 9 if n.weapon > 0.0
			else 6 if state.get("fire_down", false) else 5 if n.bump > 0.0 else 3 if vehicle.on_foot else 7 if i == first else 4)
	return out


# One picture for a view: moves the camera, returns the view angle across.
func film(view: int, own: int, worth: PackedInt32Array, vehicles: Array, camera: Camera3D, delta: float) -> float:
	var shot: Dictionary = _shots.get(view, {})
	var length: int = 2 if shot.is_empty() else _run_out(shot, vehicles)
	if length > 0:
		shot = _choose(shot, own, worth, vehicles, length == 1)
		_shots[view] = shot
	shot.time += delta
	var car: Node3D = vehicles[shot.car]
	var at: Vector3 = car.global_position
	if not shot.has("camera"):
		var front: Vector3 = -car.global_basis.z
		var eye: Vector3 = at + car.global_basis.y * 3.0 + front * CAR_SIZE * 1.25
		_look(camera, eye, eye + front * 10.0)
		return 100.0
	var place: Dictionary = shot.camera
	shot.look = shot.look.lerp(at, minf(16.0 * delta, 1.0)) if shot.has("look") else at
	var stand: Vector3 = place.at
	var across: float = 100.0
	if place.has("path"):
		var way: float = clampf((at - place.from).dot(place.along) / place.along.length_squared(), 0.0, 1.0) * place.path.length
		shot.way = lerpf(float(shot.get("way", way)), way, minf(2.0 * delta, 1.0))
		stand = place.path.position_at(shot.way)
	else:
		across = clampf(rad_to_deg(atan(CAR_SIZE / maxf(stand.distance_to(shot.look), 0.01))) * 6.0, 20.0, 100.0)
		across = lerpf(float(shot.get("across", across)), across, minf(0.01 * delta * 30.0, 1.0))
		shot.across = across
	_look(camera, stand, shot.look)
	return across


static func _look(camera: Camera3D, eye: Vector3, target: Vector3) -> void:
	if absf((target - eye).normalized().y) < 0.999:
		camera.look_at_from_position(eye, target)


# 0 = goes on, 1 = may be interrupted, 2 = over.
func _run_out(shot: Dictionary, vehicles: Array) -> int:
	if shot.has("camera") and shot.time > 1.5 and not _sees(shot.camera, vehicles[shot.car].global_position):
		return 2
	return 0 if shot.time < shot.least else 1 if shot.time < shot.most else 2


func _choose(old: Dictionary, own: int, worth: PackedInt32Array, vehicles: Array, only_better: bool) -> Dictionary:
	var order: Array = range(worth.size())
	var value: Callable = func(car: int) -> int: return maxi(worth[car], 8) if car == own else worth[car]
	order.sort_custom(func(a: int, b: int) -> bool: return value.call(a) > value.call(b))
	for car: int in order:
		if only_better and value.call(car) <= int(old.worth):
			break
		var found: Dictionary = _nearest(vehicles[car])
		if not found.is_empty() and not is_same(found, old.get("camera")):
			return {"car": car, "worth": value.call(car), "camera": found, "time": 0.0,
				"least": 1.5 if value.call(car) == 9 else 1.5 + randf() * 3.0, "most": 7.5}
		if value.call(car) in [8, 10]:
			break
	if only_better and value.call(order[0]) != 10 or not old.is_empty() and not old.has("camera"):
		return old
	return {"car": order[0], "worth": 0, "time": 0.0, "least": 1.5, "most": INF}


func _nearest(car: Node3D) -> Dictionary:
	var best: Dictionary = {}
	var distance: float = INF
	var at: Vector3 = car.global_position
	for camera: Dictionary in cameras:
		var d: float = at.distance_squared_to(camera.at)
		if d < distance and _sees(camera, at) and _sees(camera, at + car.velocity * 1.5):
			best = camera
			distance = d
	return best


static func _sees(camera: Dictionary, at: Vector3) -> bool:
	var way: Vector3 = at - camera.at
	var d: float = way.length_squared()
	return d >= NEAR_SQUARED and d <= FAR_SQUARED and Vector3(way.x, 0.0, way.z).dot(camera.front) >= 0.0
