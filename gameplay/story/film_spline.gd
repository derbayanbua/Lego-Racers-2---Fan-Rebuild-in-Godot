# Original cSpline path of a story film (points already in Godot axes).
# Curve: cubic with tension s = 1 / parameter; a point with bit 0 set starts a
# straight piece; open ends repeat the last point, closed splines wrap. The
# length comes from 16 steps per piece like in the original.
extends RefCounted

const STEPS: int = 16

var closed: bool = false
var length: float = 0.0
var _points: Array = []
var _ups: Array = []
var _samples: PackedVector3Array = []
var _at: PackedFloat32Array = []


func _init(data: Dictionary) -> void:
	closed = int(data.get("flag_u32_34", 0)) != 0
	var tension: float = 1.0 / float(data.param_f32_40)
	for p: Dictionary in data.points:
		_points.append(Vector3(p.position[0], p.position[1], p.position[2]))
		_ups.append(Vector3(p.up[0], p.up[1], p.up[2]))
	var pieces: int = _points.size() if closed else _points.size() - 1
	for i: int in range(pieces):
		var straight: bool = int(data.points[i].word_u32) & 1 == 1
		for k: int in range(STEPS):
			_add(_curve(i, float(k) / STEPS, tension, straight))
	_add(_points[0] if closed else _points.back())


func _add(p: Vector3) -> void:
	if not _samples.is_empty():
		length += p.distance_to(_samples[-1])
	_samples.append(p)
	_at.append(length)


func _point(i: int) -> Vector3:
	return _points[posmod(i, _points.size())] if closed else _points[clampi(i, 0, _points.size() - 1)]


func _curve(i: int, t: float, s: float, straight: bool) -> Vector3:
	if straight:
		return _point(i).lerp(_point(i + 1), t)
	var t2: float = t * t
	var t3: float = t2 * t
	return _point(i - 1) * (-s * t + 2.0 * s * t2 - s * t3) + _point(i) * (1.0 + (s - 3.0) * t2 + (2.0 - s) * t3) \
		+ _point(i + 1) * (s * t + (3.0 - 2.0 * s) * t2 + (s - 2.0) * t3) + _point(i + 2) * (-s * t2 + s * t3)


# Index of the sample before the distance; open paths stop at their end.
func _index(distance: float) -> int:
	return clampi(_at.bsearch(distance, false) - 1, 0, _samples.size() - 2)


func position_at(distance: float) -> Vector3:
	distance = fposmod(distance, length) if closed and length > 0.0 else clampf(distance, 0.0, length)
	var i: int = _index(distance)
	var span: float = _at[i + 1] - _at[i]
	return _samples[i].lerp(_samples[i + 1], (distance - _at[i]) / span if span > 0.0 else 0.0)


# Position with the front along the path; path_up banks with the spline.
func pose(distance: float, path_up: bool = false) -> Transform3D:
	var d: float = fposmod(distance, length) if closed and length > 0.0 else clampf(distance, 0.0, length)
	var i: int = _index(d)
	var ahead: Vector3 = _samples[i + 1] - _samples[i]
	var up: Vector3 = Vector3.UP
	if path_up:
		var a: int = mini(i / STEPS, _points.size() - 1)
		up = _ups[a].lerp(_ups[(a + 1) % _points.size() if closed else mini(a + 1, _points.size() - 1)], float(i % STEPS) / STEPS)
	if ahead.length() < 0.0001 or ahead.normalized().cross(up).length() < 0.001:
		return Transform3D(Basis.IDENTITY, position_at(distance))
	return Transform3D(Basis.looking_at(ahead, up), position_at(distance))