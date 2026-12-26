# Action replay of a race (result menu, original text 98). The original records
# the inputs and drives the race again (0x4B9190); a rebuilt physics engine does
# not repeat itself exactly, so the movement of the cars is kept instead, 30
# times a second, and shown by the cameras beside the track (film_cameras.gd).
# shortcut: shots and explosions are not kept, record the events of
# gameplay/weapons/weapon_manager.gd if they are missed.
extends RefCounted

const RATE: float = 30.0
const ROW: int = 23 # position 3, turn 4, velocity 3, steering, health, turbo, on foot, 4 wheels, worth, 4 sliding speeds

var cars: int = 0
var time: float = -1.0 # -1 = not running
var _rows := PackedFloat32Array()
var _due: float = 0.0


func clear() -> void:
	_rows.clear()
	time = -1.0


func length() -> float:
	return maxf(_rows.size() / float(ROW * maxi(cars, 1)) - 1.0, 0.0) / RATE


func record(vehicles: Array, worth: PackedInt32Array, delta: float) -> void:
	_due -= delta
	if _due > 0.0:
		return
	_due = maxf(_due + 1.0 / RATE, 0.0)
	cars = vehicles.size()
	for i: int in range(cars):
		var v = vehicles[i]
		var p: Vector3 = v.global_position
		var q: Quaternion = v.global_basis.get_rotation_quaternion()
		var s: Vector3 = v.velocity
		_rows.append_array([p.x, p.y, p.z, q.x, q.y, q.z, q.w, s.x, s.y, s.z, v.wheel_angle, v.health, v.turbo_strength,
			1.0 if v.on_foot else 0.0, v.wheel_lengths[0], v.wheel_lengths[1], v.wheel_lengths[2], v.wheel_lengths[3], worth[i],
			v.wheel_slip[0], v.wheel_slip[1], v.wheel_slip[2], v.wheel_slip[3]])


func start() -> void:
	time = 0.0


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
		for w: int in range(4):
			v.wheel_lengths[w] = _rows[a + 14 + w]
			v.wheel_speeds[w] = v.velocity.dot(-v.global_basis.z)
			v.wheel_slip[w] = _rows[a + 19 + w]
		v.feel_ground()
	return true


func worth() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i: int in range(cars):
		out.append(int(_rows[(int(time * RATE) * cars + i) * ROW + 18]))
	return out
