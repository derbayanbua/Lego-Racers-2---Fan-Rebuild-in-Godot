# Action replay of a race (result menu, original text 98). The original records
# the inputs and drives the race again (0x4B9190); a rebuilt physics engine does
# not repeat itself exactly, so the movement of the cars is kept instead, 30
# times a second, and shown by the cameras beside the track (film_cameras.gd).
# Weapons with their sounds, loose objects and rides are kept beside them.
extends RefCounted

const RATE: float = 30.0
const ROW: int = 26 # position 3, turn 4, velocity 3, steering, health, turbo, on foot, 4 wheels, worth, 4 sliding speeds, 3 of the run

var cars: int = 0
var time: float = -1.0 # -1 = not running
var _rows := PackedFloat32Array()
var _due: float = 0.0
var _others: Array = [] # by picture [weapons, sounds, objects]
var _known: Array = [] # places of the loose objects in the last picture
var _shown: int = -1
var _weapons = null
var _mobiles = null
var _followed: bool = false


func clear() -> void:
	_rows.clear()
	_others.clear()
	_known.clear()
	_let_go()


func _let_go() -> void:
	time = -1.0
	if is_instance_valid(_mobiles):
		_mobiles.follows = _followed


func length() -> float:
	return maxf(_rows.size() / float(ROW * maxi(cars, 1)) - 1.0, 0.0) / RATE


func record(vehicles: Array, worth: PackedInt32Array, delta: float, weapons = null, mobiles = null) -> void:
	_due -= delta
	if _due > 0.0:
		return
	_due = maxf(_due + 1.0 / RATE, 0.0)
	cars = vehicles.size()
	_weapons = weapons
	_mobiles = mobiles
	_others.append([weapons.to_row().duplicate(true) if weapons != null else {}, weapons.heard if weapons != null else [], mobiles.picture(_known) if mobiles != null else []])
	if weapons != null:
		weapons.heard = []
	if mobiles != null:
		_followed = mobiles.follows
	for i: int in range(cars):
		var v = vehicles[i]
		var p: Vector3 = v.global_position
		var q: Quaternion = v.global_basis.get_rotation_quaternion()
		var s: Vector3 = v.velocity
		_rows.append_array([p.x, p.y, p.z, q.x, q.y, q.z, q.w, s.x, s.y, s.z, v.wheel_angle, v.health, v.turbo_strength,
			(2.0 if is_inf(v.landing) else 1.0) if v.on_foot else 0.0, v.wheel_lengths[0], v.wheel_lengths[1], v.wheel_lengths[2], v.wheel_lengths[3], worth[i],
			v.wheel_slip[0], v.wheel_slip[1], v.wheel_slip[2], v.wheel_slip[3], v.run_blend, v.run_rate, v.run_turn])


func start() -> void:
	time = 0.0
	_shown = -1
	if is_instance_valid(_mobiles):
		_mobiles.reset()
		_mobiles.follows = true


# Leaves everything as it was when the race was over.
func stop() -> void:
	_let_go()
	if is_instance_valid(_mobiles):
		_show_objects(_others.size() - 1)
	if is_instance_valid(_weapons) and not _others.is_empty():
		_weapons.follow(_others.back()[0], 0.0)


func _show_objects(row: int) -> void:
	while _shown < row:
		_shown += 1
		_mobiles.show_picture(_others[_shown][2])


# Puts the cars where they were; false at the end.
func step(vehicles: Array, delta: float) -> bool:
	time += delta
	if time >= length():
		time = -1.0
		return false
	var row: int = int(time * RATE)
	var part: float = time * RATE - row
	for i: int in range(cars):
		var a: int = (row * cars + i) * ROW
		var b: int = a + cars * ROW
		var v = vehicles[i]
		var from := Vector3(_rows[a], _rows[a + 1], _rows[a + 2])
		var to := Vector3(_rows[b], _rows[b + 1], _rows[b + 2])
		if from.distance_squared_to(to) > 100.0:
			to = from # put back on the track
		var turn := Quaternion(_rows[a + 3], _rows[a + 4], _rows[a + 5], _rows[a + 6]).normalized().slerp(
			Quaternion(_rows[b + 3], _rows[b + 4], _rows[b + 5], _rows[b + 6]).normalized(), part)
		v.global_transform = Transform3D(Basis(turn), from.lerp(to, part))
		v.velocity = Vector3(_rows[a + 7], _rows[a + 8], _rows[a + 9])
		v.wheel_angle = _rows[a + 10]
		v.health = _rows[a + 11]
		v.turbo_strength = _rows[a + 12]
		v.on_foot = _rows[a + 13] > 0.5
		v.landing = INF if _rows[a + 13] > 1.5 else 0.0
		v.run_blend = _rows[a + 23]
		v.run_rate = _rows[a + 24]
		v.run_turn = _rows[a + 25]
		for w: int in range(4):
			v.wheel_lengths[w] = _rows[a + 14 + w]
			v.wheel_speeds[w] = v.velocity.dot(-v.global_basis.z)
			v.wheel_slip[w] = _rows[a + 19 + w]
		v.feel_ground()
	if _weapons != null:
		for r: int in range(maxi(_shown + 1, row - 3), row + 1):
			_weapons.hear(_others[r][1])
		_weapons.follow(_others[row][0], delta)
	if _mobiles != null:
		_show_objects(row)
	_shown = row
	return true


func worth() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i: int in range(cars):
		out.append(int(_rows[(int(time * RATE) * cars + i) * ROW + 18]))
	return out
