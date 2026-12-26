# Checks the original wheel rules (vehicles/source_drive_profile.gd) against
# the formulas in own notes and drives a body on a flat
# floor with the original-world tuning.
extends SceneTree

const P = preload("res://vehicles/source_drive_profile.gd")
const Body = preload("res://vehicles/reference_vehicle_body.gd")
const Race = preload("res://gameplay/original_track_race.gd")

var checks: int = 0
var failures: Array = []


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _initialize() -> void:
	# Mean drive share 5 (front 4, rear 6, corrected 18.11.): w^2 + 100 w =
	# 5000 * 5 -> w = -50 + sqrt(27500) = 115.83, v = 0.45 w = 52.12.
	var v_eq: float = 0.45 * (-50.0 + sqrt(27500.0))
	_check(is_equal_approx(P.equilibrium_speed(5000.0), v_eq), "equilibrium for drive 5000")
	# One wheel (FUN_0044C750): 5000 / 100 x 4 = 200 against |w| + 100 = 200.
	_check(is_equal_approx(P.wheel_step(100.0, 5000.0, 0.0, 0.0, true, 0.01), 100.0), "front wheel balance at w = 100")
	_check(is_equal_approx(P.wheel_step(100.0, 5000.0, 0.0, 0.0, false, 0.01), 100.0 + 100.0 * 0.02 * 0.01), "rear wheel share 6")
	_check(is_equal_approx(P.wheel_step(0.0, 1200.0, 0.0, 0.0, true, 0.01), 400.0 * 0.02 * 0.01), "floor 12 at rest")
	_check(P.wheel_step(0.0, 0.0, 0.0, 0.0, true, 0.01) == 0.0, "resting wheel without drive")
	_check(P.wheel_step(1.0, 0.0, 2000.0, 0.0, false, 0.02) == 0.0, "brake stops the wheel, never turns it back")
	_check(P.tyre_force(Vector3(1, 5, 0), Vector3.UP, 1000.0).is_equal_approx(Vector3(1200, 0, 0)), "tyre force below slip 2")
	_check(P.tyre_force(Vector3(0, 0, 9), Vector3.UP, 1000.0).is_equal_approx(Vector3(0, 0, 2400)), "tyre force saturates")
	_check(is_equal_approx(P.mu(10.0, 0.0, 1.0), 1.2), "mu capped 1.2")
	_check(is_equal_approx(P.mu(0.4, 0.0, 1.0), 1.2), "mu 0.2 + 1.0")
	_check(is_equal_approx(P.mu(0.0, 0.5, 1.0), 0.5), "mu grip loss")
	_check(is_equal_approx(P.smooth_steer(0.0, 1.0, 1.0 / 30.0), 0.125), "steer step 0.125")
	_check(P.shake_strength(19.9) == 0.0 and is_equal_approx(P.shake_strength(40.0), 2.0), "shake 20")
	_check(P.shake_strength(25.0, true) == 0.0 and P.shake_strength(30.0, true) == 1.5, "threshold 30 for car against car")
	_check(P.tyre_force(Vector3(9, 0, 0), Vector3.UP, 1000.0, 0.5, 0.4).is_equal_approx(Vector3(1680, 0, 0)), "own grip 0.4 adds 0.2 to the friction")
	_check(is_equal_approx(P.righting_weight(Vector3.UP, Vector3.RIGHT), 0.08), "righting 0.08")
	_check(P.PARAMETERS.steer_scale_198 == 0.5 and P.PARAMETERS.brake_scale_1a8 == 2000.0, "parameter block")
	await _drive_check()
	await _rotation_check()
	print("SOURCE_DRIVE_PROFILE_CHECKS=%d FAILURES=%d %s" % [checks, failures.size(), str(failures)])
	quit(0 if failures.is_empty() else 1)


func _drive_check() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4000, 1, 12000)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	root.add_child(floor_body)
	var race = Race.new()
	var tuning: Dictionary = race._vehicle_tuning()
	var params: Dictionary = race._source_parameters()
	race.free()
	var car = Body.new()
	root.add_child(car)
	_check(car.configure(params, tuning).valid, "configure original tuning")
	_check(car.configure_source_gravity(-19.0).valid, "world gravity 19")
	car.position = Vector3(0, 0.5, 0)
	for i: int in range(90):
		await physics_frame
	# 0.6 - 4750 / 30000: the spring carries a quarter of the weight per wheel.
	_check(absf(car.position.y - 0.4417) < 0.02 and car.wheel_contacts == 4, "rests on four springs (%.3f)" % car.position.y)
	# Gas: byte 1 bit 2.
	car.set_raw_input(4 << 8)
	var t3: float = 0.0
	for i: int in range(60 * 60):
		await physics_frame
		if i == 60 * 3:
			t3 = car.velocity.length()
	var top: float = car.velocity.length()
	print("DRIVE speed_3s=%.2f speed_60s=%.2f state=%s" % [t3, top, str(car.last_step.get("state", {}))])
	_check(t3 > 10.0, "accelerates within 3 s")
	# On the ground the torque stays at its limit, 10000 from v = 28 on. Per wheel
	# (mean share 5, w = v / 0.45): 5 * 10000 / w = w + 100 + body damping
	# 1000 * 19 / 331 * v * 0.45 / 4 (= 2.906 w), so w = 101.1 and v = 45.5.
	_check(absf(top - 45.5) < 1.0, "top speed from torque, wheel balance and damping (~45.5, %.2f)" % top)
	# Steering left full: byte 2 = +127.
	car.set_raw_input((4 << 8) | (127 << 16))
	var yaw0: float = car.global_rotation.y
	for i: int in range(30):
		await physics_frame
	_check(absf(car.global_rotation.y - yaw0) > 0.1, "turns with wheel angle")
	# Brake: byte 1 bit 1.
	car.set_raw_input(2 << 8)
	for i: int in range(60 * 3):
		await physics_frame
	_check(car.velocity.length() < 1.0, "brake stops within 3 s")
	# Impact: a wall 6 ahead, car at 25 -> impact 25 >= 20 -> shake 1.25 for 0.2 s.
	var wall := StaticBody3D.new()
	var ws := CollisionShape3D.new()
	var wb := BoxShape3D.new()
	wb.size = Vector3(30, 6, 1)
	ws.shape = wb
	wall.add_child(ws)
	root.add_child(wall)
	var fwd: Vector3 = -car.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	wall.global_position = car.global_position + fwd * 8.0 + Vector3.UP
	wall.look_at(car.global_position + Vector3.UP, Vector3.UP)
	car.set_raw_input(4 << 8)
	car.velocity = fwd * 25.0
	car.wheel_speeds.fill(25.0 / P.WHEEL_RADIUS)
	var shook: bool = false
	var peak: float = 0.0
	for i: int in range(60):
		await physics_frame
		peak = maxf(peak, car.last_impact)
		if car.shake_left > 0.0:
			shook = true
	_check(absf(car.velocity.dot(fwd)) < 5.0, "the wall stops the car (%.2f)" % car.velocity.dot(fwd))
	print("IMPACT peak=%.2f strength=%.2f dist=%.2f v=%s" % [peak, car.shake_strength, car.global_position.distance_to(wall.global_position), str(car.velocity)])
	_check(shook and car.shake_strength >= 1.0, "wall impact >= 20 shakes the car")
	_check(car.shield_left == 0.0, "static wall does not start the shield")
	# Turbo: the hit charged 0.2; holding the key gives strength 0.25 and drains.
	_check(is_equal_approx(car.turbo_tank, 0.2), "hit charges the turbo tank by 0.2 (%.2f)" % car.turbo_tank)
	car.turbo_tank = 1.0
	car.set_raw_input((4 | 0x10) << 8)
	await physics_frame
	_check(is_equal_approx(car.turbo_strength, 0.5), "full tank: strength 0.5 (drive scale x2)")
	for i: int in range(60):
		await physics_frame
	_check(car.turbo_tank < 0.81 and car.turbo_tank > 0.79, "tank drains 0.2 per second (%.2f)" % car.turbo_tank)
	car.set_raw_input(4 << 8)
	await physics_frame
	_check(car.turbo_strength == 0.0, "releasing the key stops the turbo")


# Full rotation: rights itself in the air, and drives upside down below a
# surface of priority 100 (Xalax "magnatrack").
func _rotation_check() -> void:
	var race = Race.new()
	var car = Body.new()
	root.add_child(car)
	car.configure(race._source_parameters(), race._vehicle_tuning())
	race.free()
	car.configure_source_gravity(-19.0)
	car.global_transform = Transform3D(Basis(), Vector3(500, 3, 0))
	for i: int in range(90):
		await physics_frame
	car.global_transform = Transform3D(Basis(Vector3.BACK, PI * 0.45), Vector3(500, 80, 0))
	for i: int in range(150):
		await physics_frame
	_check(car.wheel_contacts == 0 and car.global_basis.y.y > 0.9, "rights itself while falling (up %.2f)" % car.global_basis.y.y)
	var ceiling := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	shape.shape = box
	ceiling.add_child(shape)
	ceiling.position = Vector3(500, 100.5, 0)
	ceiling.set_meta(Body.PRIORITY_META, P.WALL_PRIORITY)
	root.add_child(ceiling)
	await physics_frame
	car.global_transform = Transform3D(Basis(Vector3.BACK, PI), Vector3(500, 99.55, 0))
	car.velocity = Vector3.ZERO
	car.angular_momentum = Vector3.ZERO
	car.wall_driving = true
	car.wall_normal = Vector3.DOWN
	car.set_raw_input(4 << 8)
	for i: int in range(240):
		await physics_frame
	_check(car.wall_driving and car.wheel_contacts == 4 and car.global_basis.y.y < -0.99 and car.velocity.length() > 10.0, "drives upside down on a magnatrack")
	ceiling.free()
	var falls: bool = false
	for i: int in range(120):
		await physics_frame
		falls = falls or car.wall_driving and car.wall_blend < 1.0
	_check(falls and not car.wall_driving and car.velocity.y < -5.0, "wall gravity fades out within a second off the surface")
