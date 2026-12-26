# cSpinner (FUN_004d7680, analysis 213b88c): turns its parent object
# about fields.axis with fields.speed (degrees/s); in addition a linear
# back-and-forth along move_dir over move_range at move_speed from
# move_start, reversing at 0 and move_range, active only above a threshold.
# [assumption] axis and move_dir in the parent's local frame; threshold 1e-3
# (the original threshold value is not given).
extends Node

const THRESHOLD := 0.001

var axis := Vector3.UP
var speed_deg: float = 0.0
var move_dir := Vector3.ZERO
var move_range: float = 0.0
var move_speed: float = 0.0
var offset: float = 0.0
var _dir: float = 1.0
var _base: Transform3D
var _angle: float = 0.0


static func from_fields(fields: Dictionary):
	var s = new()
	# Raw left-handed record -> Godot axes (shared/lh_to_godot.gd): vectors
	# z -> -z; a rotation about a mirrored axis turns the other way
	# (S*R(a, t)*S = R(S*a, -t)), so the speed sign flips.
	var a: Array = fields.get("axis", {}).get("value", [0, 1, 0])
	s.axis = Vector3(a[0], a[1], -float(a[2]))
	if s.axis.length() < THRESHOLD:
		s.axis = Vector3.UP
	s.axis = s.axis.normalized()
	s.speed_deg = -float(fields.get("speed", {}).get("value", 0.0))
	var m: Array = fields.get("move_dir", {}).get("value", [0, 0, 0])
	s.move_dir = Vector3(m[0], m[1], -float(m[2]))
	s.move_range = float(fields.get("move_range", {}).get("value", 0.0))
	s.move_speed = float(fields.get("move_speed", {}).get("value", 0.0))
	s.offset = clampf(float(fields.get("move_start", {}).get("value", 0.0)), 0.0, maxf(s.move_range, 0.0))
	return s


func moves() -> bool:
	return move_range > THRESHOLD and move_speed > THRESHOLD and move_dir.length() > THRESHOLD


func _ready() -> void:
	_base = (get_parent() as Node3D).transform


func _process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	var parent := get_parent() as Node3D
	_angle += deg_to_rad(speed_deg) * delta
	var shift := Vector3.ZERO
	if moves():
		offset += _dir * move_speed * delta
		if offset >= move_range:
			offset = move_range
			_dir = -1.0
		elif offset <= 0.0:
			offset = 0.0
			_dir = 1.0
		shift = move_dir.normalized() * offset
	parent.transform = Transform3D(_base.basis * Basis(axis, _angle), _base.origin + _base.basis * shift)
