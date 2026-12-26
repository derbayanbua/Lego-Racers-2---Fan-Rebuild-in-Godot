# Realistic drivetrains (progression/drivetrain.gd): off = neutral, on =
# chassis drivetrain with trade-offs, AWD weight, glowing driven wheels.
extends SceneTree

const D = preload("res://progression/drivetrain.gd")
const Rating = preload("res://progression/car_rating.gd")
const Weight = preload("res://progression/car_weight.gd")
const Car = preload("res://worlds/original_car_model.gd")
var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	D.override_enabled(false)
	_check(D.factors(0) == {"accel": 1.0, "speed": 1.0, "steer": 1.0, "brake": 1.0} and D.extra_weight(0) == 0.0, "off: neutral")
	D.override_enabled(true)
	_check(D.of_chassis(0) == D.AWD, "police chassis is AWD (TOWNHALL4)")
	_check(D.of_chassis(1) == D.RWD and D.of_chassis(6) == D.FWD, "beach buggy RWD, post van FWD")
	_check(D.driven_wheels(6) == [0, 1] and D.driven_wheels(1) == [2, 3] and D.driven_wheels(0).size() == 4, "driven wheels")
	var f: Dictionary = D.FACTORS
	_check(f[D.RWD].speed > f[D.FWD].speed and f[D.RWD].steer > f[D.FWD].steer and f[D.FWD].brake > f[D.RWD].brake, "RWD fast and agile, FWD stable under braking")
	_check(f[D.AWD].accel > f[D.RWD].accel and f[D.AWD].speed < f[D.RWD].speed and D.extra_weight(2) == 2.0, "AWD best pull, heavier, less top speed")
	var car := {"chassis_id": 2, "bricks": [], "upgrades": {"engine": 1, "tyres": 1, "shield": 1}}
	_check(is_equal_approx(Weight.part_weight(car), 5.0), "AWD adds 2 bricks of weight")
	var t: Dictionary = D.apply({"drive_to_acceleration": 1.0, "max_forward_speed": 60.0, "steer_to_yaw_rate": 1.0, "brake_to_deceleration": 6.0}, 1)
	_check(is_equal_approx(t.max_forward_speed, 61.8), "tuning applied")
	var built: Node3D = Car.build_from_list("T", 6, [])
	if built != null:
		var glow: int = 0
		for i: int in range(4):
			var w: Node = built.find_child("Wheel%d" % i, true, false)
			for mi: Node in w.find_children("*", "MeshInstance3D", true, false) + ([w] if w is MeshInstance3D else []):
				if (mi as MeshInstance3D).material_overlay != null:
					glow |= 1 << i
		_check(glow == 0b0011, "FWD: only the front wheels glow")
		built.free()
	D.override_enabled(false)
	print("DRIVETRAIN_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)
