# Explicit REBUILD movement adapter, not reconstructed original vehicle physics.
# The pure DriveStage preserves limited source-control algebra. Everything below
# maps those outputs into Godot CharacterBody3D with caller-supplied synthetic or
# remake tuning. No original profiles, source metres/seconds, wheel suspension,
# tyre/contact forces, float parity, damage feedback or network authority claimed.
# Convention: forward=-Z, up=+Y. Lateral velocity is intentionally constrained to
# the heading; yaw reverses with reverse travel. Collision uses Godot slide/snap.
extends CharacterBody3D

const SourceGravity = preload("res://worlds/sandy_world_gravity.gd")
var source_gravity_enabled: bool = false
var _source_gravity_g: float = 0.0
var _gravity_rebuild_baseline: float = 22.0
const HitMotion = preload("res://vehicles/source_hit_motion.gd")
var _consumed_hit_events: Dictionary = {}
const DriveStage = preload("res://vehicles/drive_control_kernel.gd")
const DriveProfile = preload("res://vehicles/source_drive_profile.gd")
# Front wheel angle of the original four-wheel model (tuning four_wheels).
var wheel_angle: float = 0.0

var configured: bool = false
var simulation_enabled: bool = true
var control_state: Dictionary = {"drive_18c": 0.0, "transient_1f4": 0.0}
var _stage: Dictionary = {} # last control step, {} = the next tick makes one
var _stage_age: float = 0.0
var last_step: Dictionary = {}
var source_parameters: Dictionary = {}
var rebuild_tuning: Dictionary = {}
var _stock_tuning: Dictionary = {} # as configured; parts and weight change rebuild_tuning later
var _raw_input: int = 0
var _car_flags: int = 0
var _owner_flags: int = 0
var _motion_collision: CollisionShape3D
# Rebuild race gate, separate from source car/owner flags.
var input_generation: int = 0
var _race_frozen: bool = false

# Reconfiguration is atomic on validation failure and does not reset motion.
# A speed_norm parameter is generated from current Godot velocity each tick.
# source_speed_factor and source_delta_factor are EXPLICIT provisional mappings:
# source units/time basis are unknown, including whether they match Godot seconds.
func configure(parameters: Dictionary, tuning: Dictionary) -> Dictionary:
	for key: String in ["drive_to_acceleration", "brake_to_deceleration", "coast_deceleration", "max_forward_speed", "max_reverse_speed", "steer_to_yaw_rate", "steer_reference_speed", "gravity", "floor_snap_length", "source_speed_factor", "source_delta_factor"]:
		if not _number(tuning.get(key)) or float(tuning[key]) < 0.0:
			return _invalid("missing, negative or nonfinite rebuild tuning: " + key)
	if float(tuning.steer_reference_speed) <= 0.0:
		return _invalid("steer_reference_speed must be positive")
	if typeof(tuning.get("body_size")) != TYPE_VECTOR3:
		return _invalid("body_size requires a Vector3")
	var size: Vector3 = tuning.body_size
	if not size.is_finite() or size.x <= 0.0 or size.y <= 0.0 or size.z <= 0.0:
		return _invalid("body_size components must be finite and positive")
	var candidate: Dictionary = parameters.duplicate(true)
	candidate.speed_norm = 0.0
	var check: Dictionary = DriveStage.step({"drive_18c": 0.0, "transient_1f4": 0.0}, 0, 0, 0, candidate, 0.0)
	if not check.valid:
		return _invalid("invalid source fragment parameters: " + str(check.error))
	# Validation is complete before touching shape, parameters or configuration.
	source_parameters = candidate
	rebuild_tuning = tuning.duplicate(true)
	_stock_tuning = tuning.duplicate(true)
	floor_snap_length = tuning.floor_snap_length
	up_direction = Vector3.UP
	# Original tracks: four wheels carry the car, the box only meets obstacles.
	var four_wheels: bool = bool(tuning.get("four_wheels", false))
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING if four_wheels else CharacterBody3D.MOTION_MODE_GROUNDED
	wall_min_slide_angle = 0.0
	if four_wheels:
		add_to_group(VEHICLE_GROUP)
	floor_stop_on_slope = true
	if not is_instance_valid(_motion_collision):
		_motion_collision = CollisionShape3D.new()
		_motion_collision.name = "RebuildCollision"
		add_child(_motion_collision)
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	_car_shape = shape
	_car_at = Vector3.UP * (size.y * 0.5 + CHASSIS_BOTTOM if four_wheels else 0.0)
	_motion_collision.shape = shape
	_motion_collision.position = _car_at
	configured = true
	return {"valid": true, "error": ""}


func set_raw_input(packed_input: Variant, car_flags: Variant = 0, owner_flags: Variant = 0) -> Dictionary:
	if not _uint32(packed_input) or not _uint32(car_flags) or not _uint32(owner_flags):
		return _invalid("raw input and flags require uint32 integers")
	if _race_frozen:
		return {"valid": true, "accepted": false, "reason": "race_frozen", "input_generation": input_generation, "error": ""}
	_raw_input = int(packed_input)
	_car_flags = int(car_flags)
	_owner_flags = int(owner_flags)
	return {"valid": true, "accepted": true, "reason": "applied", "input_generation": input_generation, "error": ""}


# Local immediate input above is intentionally backward compatible. Any queued
# or remote delivery must carry the generation captured when it was produced.
# This guards stale delivery across reset/freeze transitions, not authentication.
func submit_generation_input(packed_input: Variant, generation: Variant, car_flags: Variant = 0, owner_flags: Variant = 0) -> Dictionary:
	if typeof(generation) != TYPE_INT or generation < 0:
		return _invalid("input generation requires a nonnegative integer")
	if generation != input_generation:
		return {"valid": true, "accepted": false, "reason": "stale_input_generation", "input_generation": input_generation, "error": ""}
	return set_raw_input(packed_input, car_flags, owner_flags)


# Freeze is a hard Rebuild race/countdown gate: no gravity, movement or retained
# input. BOTH transitions clear motion so a pre-countdown input cannot launch
# the vehicle upon resume. Repeated calls with the same state are idempotent.
func set_race_frozen(frozen: bool) -> Dictionary:
	if frozen != _race_frozen:
		_race_frozen = frozen
		input_generation += 1
		_clear_motion_inputs()
		last_step = {"valid": true, "frozen": frozen, "state": control_state.duplicate(), "error": ""}
	return {"valid": true, "frozen": _race_frozen, "input_generation": input_generation, "error": ""}


# Explicit Rebuild input handoff for focus/menu transitions. Keep physical motion
# and race state; invalidate queued input and clear retained control accumulation.
# The caller must stop polling held controls until it intends to resume input.
func release_controls() -> Dictionary:
	input_generation += 1
	_raw_input = 0
	_car_flags = 0
	_owner_flags = 0
	control_state = {"drive_18c": 0.0, "transient_1f4": 0.0}
	_stage = {}
	last_step = {}
	return {"valid": true, "input_generation": input_generation, "frozen": _race_frozen, "error": ""}

func is_race_frozen() -> bool:
	return _race_frozen


func _clear_motion_inputs() -> void:
	hit_guard = 0.0
	grip_loss = 0.0
	run_blend = 0.0
	_boss_runs = false
	run_rate = runner.get("low", 1.25)
	wheel_angle = 0.0
	nose_left = 0.0
	_consumed_hit_events.clear()
	velocity = Vector3.ZERO
	control_state = {"drive_18c": 0.0, "transient_1f4": 0.0}
	_stage = {}
	_raw_input = 0
	_car_flags = 0
	_owner_flags = 0
	_clear_wheels()


func reset_motion(at_position: Vector3, heading_radians: float) -> Dictionary:
	if not is_inside_tree() or not at_position.is_finite() or not is_finite(heading_radians):
		return _invalid("reset requires body in tree and finite position/heading")
	global_transform = Transform3D(Basis(Vector3.UP, heading_radians), at_position)
	input_generation += 1
	_clear_motion_inputs()
	last_step = {}
	return {"valid": true, "error": ""}


# Source gravity component only. Axes/time/speed/mass remain explicit Rebuild
# mappings; this does not substitute the complete native integrator or damping.
func configure_source_gravity(g: float) -> Dictionary:
	if not configured or not is_finite(g) or g > 0.0 or not is_finite(float(rebuild_tuning.source_speed_factor)) or float(rebuild_tuning.source_speed_factor) <= 0.0 or not is_finite(float(rebuild_tuning.source_delta_factor)) or float(rebuild_tuning.source_delta_factor) < 0.0:
		return _invalid("configured body, finite nonpositive g, positive speed and nonnegative delta mapping required")
	if not source_gravity_enabled:
		_gravity_rebuild_baseline = float(rebuild_tuning.gravity)
	_source_gravity_g = g
	source_gravity_enabled = true
	rebuild_tuning.gravity = -g
	return {"valid":true,"accepted":true,"source_gravity":g,"mapping":"explicit_rebuild_axes_speed_delta_mass1"}

func clear_source_gravity() -> Dictionary:
	if source_gravity_enabled:
		rebuild_tuning.gravity = _gravity_rebuild_baseline
	source_gravity_enabled = false
	return {"valid":true,"accepted":true,"gravity":rebuild_tuning.get("gravity",_gravity_rebuild_baseline)}

func _physics_process(delta: float) -> void:
	if configured and simulation_enabled and not _race_frozen:
		last_step = _advance_motion(delta)


func _advance_motion(delta: float) -> Dictionary:
	if not is_finite(delta) or delta <= 0.0 or not velocity.is_finite():
		return _invalid("invalid Godot motion delta or velocity")
	var parameters: Dictionary = source_parameters.duplicate()
	parameters.speed_norm = velocity.length() * float(rebuild_tuning.source_speed_factor)
	parameters.owner_scalar_194 = _turbo_step(delta)
	parameters.profile_factor = catch_up
	if bool(rebuild_tuning.get("four_wheels", false)):
		parameters.surface_factor = DriveProfile.GROUND_TORQUE_LOSS if wheel_contacts > 0 else DriveProfile.AIR_TORQUE_LOSS
	var stage: Dictionary = _stage
	_stage_age += delta
	# The torque builds up per original step, not per tick.
	if not bool(rebuild_tuning.get("four_wheels", false)) or _stage.is_empty() or _stage_age > 0.999 / DriveProfile.SOURCE_RATE:
		stage = DriveStage.step(control_state, _raw_input, _car_flags, _owner_flags, parameters, maxf(_stage_age, delta) * float(rebuild_tuning.source_delta_factor))
		_stage_age = 0.0
	if not stage.valid:
		return stage
	_stage = stage
	if bool(rebuild_tuning.get("four_wheels", false)):
		hit_guard = maxf(hit_guard - delta, 0.0)
		repair_gate = maxf(repair_gate - delta, 0.0)
		grip_loss = maxf(grip_loss - GRIP_RECOVERY * delta, 0.0)
		return _walk(stage, delta) if on_foot or not runner.is_empty() else _advance_four_wheels(stage, delta)
	var forward: Vector3 = -global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var signed_speed: float = Vector3(velocity.x, 0.0, velocity.z).dot(forward)
	var drive: float = stage.state.drive_18c
	var brake: float = absf(float(stage.state.brake_194))
	var yaw: float = 0.0
	signed_speed += drive * float(rebuild_tuning.drive_to_acceleration) * delta
	yaw = float(stage.state.steer_190) * float(rebuild_tuning.steer_to_yaw_rate) * minf(absf(signed_speed) / float(rebuild_tuning.steer_reference_speed), 1.0) * signf(signed_speed) * delta
	if brake > 0.0:
		signed_speed = move_toward(signed_speed, 0.0, brake * float(rebuild_tuning.brake_to_deceleration) * delta)
	# Rebuild drag applies to neutral/cancelled raw drive input even while the
	# source accumulator retains a small coasting residual.
	elif drive == 0.0 or (((_raw_input >> 8) & 1) == ((_raw_input >> 10) & 1)):
		signed_speed = move_toward(signed_speed, 0.0, float(rebuild_tuning.coast_deceleration) * delta)
	signed_speed = clampf(signed_speed, -float(rebuild_tuning.max_reverse_speed), float(rebuild_tuning.max_forward_speed))
	var vertical_speed: float = velocity.y
	if is_on_floor() and vertical_speed < 0.0:
		vertical_speed = 0.0
	var gravity_projection: Dictionary = {}
	if source_gravity_enabled:
		var speed_factor: float = float(rebuild_tuning.source_speed_factor)
		var delta_factor: float = float(rebuild_tuning.source_delta_factor)
		if not is_finite(speed_factor) or speed_factor <= 0.0 or not is_finite(delta_factor) or delta_factor < 0.0 or not is_finite(float(rebuild_tuning.gravity)) or float(rebuild_tuning.gravity) < 0.0:
			return _invalid("invalid explicit source gravity host mapping")
		# Editable gravity remains the existing debug override: zero disables it.
		gravity_projection = SourceGravity.momentum_gravity_step(vertical_speed*speed_factor,-float(rebuild_tuning.gravity),delta*delta_factor,1.0)
		if not gravity_projection.get("ok",false):
			return _invalid(str(gravity_projection.get("error","source gravity projection failed")))
		vertical_speed = float(gravity_projection.velocity_y)/speed_factor
	else:
		vertical_speed -= float(rebuild_tuning.gravity) * delta
	if not is_finite(signed_speed) or not is_finite(yaw) or not is_finite(vertical_speed):
		return _invalid("rebuild motion overflow")
	rotate_y(yaw)
	forward = -global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	velocity = forward * signed_speed + Vector3.UP * vertical_speed
	var before: Vector3 = global_position
	# Measured Rebuild diagnostic inputs to the native slide, not wheel forces.
	var requested_velocity: Vector3 = velocity
	var floor_before: bool = is_on_floor()
	var wall_before: bool = is_on_wall()
	move_and_slide()
	_collision_response(requested_velocity, delta)
	control_state = stage.state.duplicate()
	return {"valid": true, "state": control_state.duplicate(), "requested_velocity": requested_velocity, "source_gravity_projection": gravity_projection.duplicate(true), "requested_displacement": requested_velocity * delta, "floor_before": floor_before, "wall_before": wall_before, "position": global_position, "displacement": global_position - before, "velocity": velocity, "on_floor": is_on_floor(), "slide_collisions": get_slide_collision_count(), "error": ""}


# Collision response (FUN_00444A00, own notes §10.1):
# car against car: the whole relative speed times the other's share of the mass
# (equal masses -> 0.5), counted from 30 on for both cars (0x444C5D); against
# anything else the own speed toward the surface, from 20 on (0x444C1D). The car
# shakes for 0.2 s with strength impact / 20; a car with a shield (meta
# lr2_shield) starts its MSHIELD for 2.5 s when another moving body hits it with
# more than 20 (FUN_0044AFB0, only when none runs).
var shake_left: float = 0.0
var shake_strength: float = 0.0
var shake_normal: Vector3 = Vector3.ZERO
var shield_left: float = 0.0
var last_impact: float = 0.0
const MSHIELD_SECONDS: float = 2.5


# Active turbo (own notes turbo, VERIFIED): the tank (0..1) gains
# 0.2 from every registered hit (the same event that shakes the car and drops
# bricks). Holding
# the turbo key (byte 1 bit 4) uses it: strength 0.5 when started with a full
# tank, else 0.25; the tank drains 0.2 per second (5 s when full); strength
# goes into the drive scale as + 2 * strength (x2 / x1.5).
const TURBO_STEP: float = 0.2
const TURBO_DRAIN: float = 0.2
var turbo_tank: float = 0.0
var turbo_strength: float = 0.0
# Hits count in races and battles, not in foyers (0x444B46), bonus games and
# time attack (0x444CCC). Set by the race.
var register_hits: bool = true
# Own engine value 0..1 lies in source_parameters.car_scalar_218 (twice the
# value), own grip value here: half of it is added to the friction (0x444D70).
var grip_bonus: float = 0.0
# Share of the world's gravity (Arctic's balloons, gameplay/bonus_game.gd).
var gravity_factor: float = 1.0
# Adventure (modes 6/7): impact strength x (1 - shield award x 0.9), set by the race.
var impact_factor: float = 1.0
# Engine, brake and tyre friction together (Racer+0x128), set by the race:
# whoever lies behind gets more of it, see original_track_race.gd.
var catch_up: float = 1.0


func _turbo_step(delta: float) -> float:
	var pressed: bool = ((_raw_input >> 8) & 0x10) != 0
	if not pressed:
		turbo_strength = 0.0
		return 0.0
	if turbo_tank > 0.0 and turbo_strength == 0.0:
		turbo_strength = 0.5 if turbo_tank >= 1.0 else 0.25
	if turbo_tank > 0.0:
		turbo_tank -= delta * TURBO_DRAIN
		if turbo_tank <= 0.0:
			turbo_tank = 0.0
			turbo_strength = 0.0
	return turbo_strength


# Well timed start (0x447BB0): more drive, which fades by 0.1 per second, a push
# forward, and the nose up for 5 s x value (0x447C80, shown by the race).
const START_PUSH: float = 25.0 # 0x531584
const NOSE_SECONDS: float = 5.0 # 0x531804
var nose_left: float = 0.0
var nose_up: float = 0.0


func start_push(value: float) -> void:
	control_state.transient_1f4 = minf(float(control_state.transient_1f4) + value, 1.0)
	velocity -= global_basis.z * START_PUSH * value
	nose_left = NOSE_SECONDS * value


func _register_hit(strength: float, normal: Vector3) -> void:
	strength *= impact_factor
	if not register_hits or on_foot or strength <= 0.0 or shake_left > 0.0:
		return
	shake_left = DriveProfile.SHAKE_SECONDS
	turbo_tank = minf(turbo_tank + TURBO_STEP, 1.0)
	take_damage(strength)
	shake_strength = strength
	shake_normal = normal


# One stock of bricks for impacts and weapons (0x444530, 0x4447F0): 15 at most,
# the last 3 are the chassis. Nothing is lost while a pit fills it up.
const HEALTH_MAX: float = 15.0
const HEALTH_RESERVE: float = 3.0
const REPAIR_STEP: float = 0.3   # per REPAIR_GATE in a pit
const REPAIR_GATE: float = 0.1
const HIT_GUARD: float = 2.0
const GRIP_RECOVERY: float = 0.4
var health_max: float = HEALTH_MAX # INF: nothing to lose (running bosses)
var health: float = HEALTH_MAX
var repair_gate: float = 0.0
var hit_guard: float = 0.0
var grip_loss: float = 0.0
# Cars met in the last step (Stealth steals by touch).
var touched: Array = []


func take_damage(amount: float) -> bool:
	if health <= 0.0 or repair_gate > 0.0 or amount <= 0.0 or not bool(rebuild_tuning.get("four_wheels", false)):
		return false
	health = maxf(health - amount, 0.0)
	if health <= 0.0:
		_leave_car()
	return true


# Inside a pit. True when it repaired something in this step.
func repair() -> bool:
	if repair_gate > 0.0 or health >= health_max:
		return false
	repair_gate = REPAIR_GATE
	health = minf(health + REPAIR_STEP + (1.0 if on_foot else 0.0), HEALTH_MAX)
	if on_foot:
		_enter_car()
	return true


func make_whole() -> void:
	health = health_max
	repair_gate = 0.0
	if on_foot:
		_enter_car()


# Weapon hit (0x447E50). type: 1 own weapon held too long, 2 Shockwave, 3
# Bloodhound, 4 Corkscrew, 5 Slizer, 6 Thunderball, 9 boss weapon; strength 0..255.
# Returns the bricks it cost, -1 when it did not count. [UNKNOWN] what the flag
# of type 1 (racer +0xD8 bit 1) shows. factor: rebuild upgrades and car weight.
func weapon_hit(type: int, strength: float, factor: float = 1.0) -> float:
	if on_foot or hit_guard > 0.0 or _race_frozen:
		return -1.0
	if type == 2:
		take_damage(factor)
		return factor
	hit_guard = HIT_GUARD
	if type == 1:
		velocity = velocity * 0.5 + Vector3.UP * 20.0
		return 0.0
	var amount: float = 8.0 if type == 5 else strength * 0.0292972 * (0.1 if type == 9 else 1.0)
	velocity.x *= 0.5
	velocity.z *= 0.5
	velocity.y += 20.0 if type == 5 else strength * 0.0292972 * 2.0
	take_damage(amount * factor)
	return amount * factor


# The driver without his car: thrown up from where it stood (0x450500: 1 higher,
# force 20000 for one step on his mass of 100), 1/3 s to get to his feet, then
# he runs until a pit gives him a new one (0x450720).
const THROW_SPEED: float = 20000.0 / WALKER_MASS / DriveProfile.SOURCE_RATE
const LANDING_SECONDS: float = 1.0 / 3.0
const WALKER_GRIP: float = 0.4 # share of the missing speed per original step, on the ground only (0x4527CF)
const WALKER_SLOPE: float = 70.0 # 0x44EDF4
const RUN_ROOT_SPEED: float = 3.6 # root motion of RUN_LOOP
const WALKER_MASS: float = 100.0 # 0x44E5C9
const WALKER_SHIELD_SECONDS: float = 5.0 # a knock of more than 10 lights him up (0x451765)
const WALKER_SHIELD_KNOCK: float = 10.0
const WALKER_RADIUS: float = 1.0 # ball in the COLD block of MINIFIG BODY.MD2
var on_foot: bool = false
var run_blend: float = 0.0
var run_rate: float = 1.25
var run_turn: float = 0.0
var landing: float = 0.0 # INF in the air, then the time to get up
# The bosses that run (0x43E370, 0x4461E0): root = speed of their run animation
# times their size, rate from low to high. Bodies from the COLD blocks of their
# models: a ball, the Mech has a box over it (its centre from the ball's, half size).
const RUNNERS := {"theberg": {"root": 11.644 * 3.5, "low": 0.3, "high": 1.1, "radius": 2.0, "size": 4.984, "mass": 1000.0, "bounce": 0.1, "turn": 0.005}, "bluemech": {"root": 42.857, "low": 0.6, "high": 1.3, "radius": 7.0, "size": 21.144, "mass": 2000.0, "bounce": 0.2, "turn": 0.005,
	"box": [Vector3(-0.025, 3.397, 0.056), Vector3(6.618, 7.94, 6.643)]}}
var runner: Dictionary = {}
var _upper_body: CollisionShape3D = null
var _car_shape: BoxShape3D = null
var _car_at: Vector3 = Vector3.ZERO
var impact_share: float = 1.0
var model_radius: float = 2.0 # size for the drivers (ai_driver.gd _miss)
var _met: Dictionary = {} # car -> physics frame of the last contact it dealt with


func become_runner(kind: String) -> void:
	runner = RUNNERS[kind]
	run_rate = runner.low
	model_radius = runner.size
	health_max = INF # [A] no bricks to lose
	health = INF
	_stand(runner.radius)
	if runner.has("box"):
		var box := BoxShape3D.new()
		box.size = runner.box[1] * 2.0
		_upper_body = CollisionShape3D.new()
		_upper_body.shape = box
		_upper_body.position = _motion_collision.position + runner.box[0]
		add_child(_upper_body)


func _stand(radius: float) -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	floor_max_angle = deg_to_rad(WALKER_SLOPE)
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING # a tumbling object would throw him
	var ball := SphereShape3D.new()
	ball.radius = radius
	_motion_collision.shape = ball
	_motion_collision.position = Vector3.UP * (radius - DriveProfile.RIDE_HEIGHT)


# Things to collect are taken by contact in the original: the box of the car (or
# of the walker) against the box of the thing, half its size.
func touches(at: Vector3, half: Vector3) -> bool:
	return _way_to(_motion_collision, at, half) <= 0.0


# From a point to the nearest body, 0 inside.
func distance_to_body(at: Vector3) -> float:
	var way: float = _way_to(_motion_collision, at, Vector3.ZERO)
	return way if _upper_body == null else minf(way, _way_to(_upper_body, at, Vector3.ZERO))


static func _way_to(body: CollisionShape3D, at: Vector3, half: Vector3) -> float:
	var ball := body.shape as SphereShape3D
	var size: Vector3 = half if ball != null else half + (body.shape as BoxShape3D).size * 0.5
	return maxf((body.to_local(at).abs() - size).max(Vector3.ZERO).length() - (ball.radius if ball != null else 0.0), 0.0)


func _leave_car() -> void:
	on_foot = true
	shield_left = 0.0
	run_blend = 0.0
	run_rate = 1.25
	landing = INF
	velocity = Vector3.UP * THROW_SPEED
	var ahead: Vector3 = -global_basis.z * Vector3(1, 0, 1)
	global_basis = Basis.looking_at(ahead.normalized() if ahead.length() > 0.01 else Vector3.FORWARD)
	_clear_wheels()
	_stand(WALKER_RADIUS)
	move_and_collide(Vector3.UP)


func _enter_car() -> void:
	on_foot = false
	shield_left = 0.0
	landing = 0.0
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	floor_max_angle = PI / 4.0
	_motion_collision.shape = _car_shape
	_motion_collision.position = _car_at
	_clear_wheels()


func _walk(stage: Dictionary, delta: float) -> Dictionary:
	var frames: float = delta * DriveProfile.SOURCE_RATE
	var standing: bool = is_on_floor() and velocity.y <= 0.0
	if landing > 0.0:
		landing = minf(landing, LANDING_SECONDS) - delta if standing else INF
	var pace: float = 0.0
	run_turn = 0.0
	if landing <= 0.0:
		var steer: int = (_raw_input >> 16) & 255
		run_turn = clampf((steer - 256 if steer >= 128 else steer) / 127.0, -1.0, 1.0)
		if absf(run_turn) > 0.1:
			rotate_y(deg_to_rad(100.0) * signf(run_turn) * delta)
		pace = _boss_pace(frames) if not runner.is_empty() else _driver_pace(frames)
	var share: float = 1.0 - pow(1.0 - WALKER_GRIP, frames) if standing else 0.0
	var ahead: Vector3 = velocity.lerp(-global_basis.z * pace, share)
	velocity = Vector3(ahead.x, velocity.y - float(rebuild_tuning.gravity) * delta, ahead.z)
	var before: Vector3 = global_position
	var requested: Vector3 = velocity
	move_and_slide()
	_push_loose(requested)
	if not runner.is_empty():
		_collision_response(requested, delta)
	else:
		shield_left = maxf(shield_left - delta, 0.0)
	if is_on_floor():
		velocity.y = minf(velocity.y, 0.0)
	if not runner.is_empty():
		wheel_contacts = 4 if is_on_floor() else 0
	control_state = stage.state.duplicate()
	return {"valid": true, "state": control_state.duplicate(), "position": global_position, "displacement": global_position - before, "velocity": velocity, "on_floor": is_on_floor(), "error": ""}


# A runner takes the same impulses as a car; what stands fast still stops him.
func _push_loose(requested: Vector3) -> void:
	var slid: Vector3 = velocity
	var walls: Array[Vector3] = []
	var met: Array[Object] = []
	velocity = requested
	for i: int in range(get_slide_collision_count()):
		var c: KinematicCollision3D = get_slide_collision(i)
		var n: Vector3 = c.get_normal()
		if n.y > 0.7:
			continue
		if not _movable(c.get_collider()):
			walls.append(n)
		elif not met.has(c.get_collider()):
			met.append(c.get_collider())
			_meet(c.get_collider(), c.get_position(), n)
	if met.is_empty():
		velocity = slid
		return
	for n: Vector3 in walls:
		velocity -= n * minf(velocity.dot(n), 0.0)
	velocity.y = slid.y


# Contact of the original (0x4E6AD0, 0x4FC050, 0x4FC1F0): one impulse that turns
# back the closing speed by 1 + both restitutions multiplied, at the point of
# contact and with both bodies turning. Two passes a step there, one per tick here.
func _meet(other: Object, at: Vector3, n: Vector3) -> void:
	var closing: float = (velocity_of(self, at) - velocity_of(other, at)).dot(n)
	if closing >= 0.0:
		return
	if closing < -WALKER_SHIELD_KNOCK:
		for body: Object in [self, other]:
			if body.get(&"on_foot") == true and body.shield_left <= 0.0:
				body.shield_left = WALKER_SHIELD_SECONDS
	var resting: bool = closing >= -RESTING_SPEED
	var give: float = yields(at, n)
	var bounce: float = 0.0
	if other is RigidBody3D:
		var turn: Vector3 = other.global_basis.transposed() * (at - other.global_position).cross(n)
		give += 1.0 / other.mass + (turn.dot(turn / other.inertia) if other.inertia.x > 0.0 else 0.0)
		bounce = other.physics_material_override.bounce if other.physics_material_override != null else 0.0
	elif _movable(other):
		give += other.yields(at, n)
		bounce = other.restitution()
	var impulse: Vector3 = n * -closing * (1.0 if resting else 1.0 + restitution() * bounce) / give
	take_impulse(impulse, at, resting)
	if other is RigidBody3D:
		other.freeze = false # asleep until hit
		other.apply_impulse(-impulse, at - other.global_position)
	elif _movable(other):
		other.take_impulse(-impulse, at, resting)


static func _movable(other: Object) -> bool:
	return other is RigidBody3D or (other is CharacterBody3D and other.is_in_group(VEHICLE_GROUP) and not other.is_race_frozen())


# A car's own is 0 (0x56D518).
func restitution() -> float:
	return 0.0 if not on_foot and runner.is_empty() else float(runner.get("bounce", 0.2))


# Speed the point gets along n per unit of impulse.
func yields(at: Vector3, n: Vector3) -> float:
	var arm: Vector3 = (at - global_position).cross(n)
	if not on_foot and runner.is_empty():
		var local: Vector3 = global_basis.transposed() * arm
		return 1.0 / DriveProfile.MASS + local.dot(local / DriveProfile.INERTIA)
	return (1.0 + arm.length_squared() * float(runner.get("turn", 0.01))) / body_mass()


# A car takes only a share, the smaller the further its box reaches (0x444A00):
# it meets a wall softly, within a few steps.
func take_impulse(impulse: Vector3, at: Vector3, whole: bool = false) -> void:
	if not on_foot and runner.is_empty():
		if not whole:
			impulse *= impact_share
		angular_momentum += (at - global_position).cross(impulse)
	velocity += impulse / body_mass()


# The box of a car is the hull of its chassis and the bricks it still has, cut
# off at BOX_LOW and BOX_HIGH (0x4452F0, 0x506E60). Wheels do not count.
func fit_box(bricks: Array[AABB]) -> void:
	if bricks.is_empty():
		return
	var low: Vector3 = Vector3.INF
	var high: Vector3 = -Vector3.INF
	for brick: AABB in bricks:
		low = low.min(brick.position)
		high = high.max(brick.end)
	low = low.max(BOX_LOW)
	high = high.min(BOX_HIGH).max(low + Vector3.ONE * 0.1)
	impact_share = clampf(1.0 / low.abs().max(high.abs()).length(), 0.2, 1.0) # 0x445560
	_car_shape.size = high - low
	_car_at = (high + low) * 0.5
	if _motion_collision.shape == _car_shape:
		_motion_collision.position = _car_at


func _driver_pace(frames: float) -> float:
	run_blend = clampf(run_blend + (0.05 if ((_raw_input >> 8) & 4) != 0 else -0.03) * frames, 0.0, 1.0)
	if turbo_strength > 0.0:
		run_rate = minf(run_rate + frames / 15.0, 3.0 if turbo_strength <= 0.25 else 4.0)
	else:
		run_rate = maxf(run_rate - frames / 6.0, 1.25)
	return 5.0 * (1.75 + run_rate) / 3.0 * RUN_ROOT_SPEED * run_blend if run_blend > 0.05 else 0.0


# Standing until the gas comes; the brake or letting go for long stops him.
var _boss_runs: bool = false


func _boss_pace(frames: float) -> float:
	var keys: int = (_raw_input >> 8) & 255
	if not _boss_runs:
		_boss_runs = keys & 4 != 0
	else:
		run_rate = minf(run_rate + (-0.15 if keys & 2 else 0.05 if keys & 4 else -0.01) * frames, runner.high)
		if run_rate < runner.low:
			run_rate = runner.low
			_boss_runs = false
	run_blend = move_toward(run_blend, 1.0 if _boss_runs else 0.0, 0.04 * frames)
	return run_blend * run_rate * runner.root


func _raise_shield(impact: float) -> void:
	if impact > DriveProfile.SHOCK_THRESHOLD and has_meta(&"lr2_shield") and shield_left <= 0.0:
		shield_left = MSHIELD_SECONDS


func body_mass() -> float:
	return DriveProfile.MASS if not on_foot and runner.is_empty() else float(runner.get("mass", WALKER_MASS))


func _collision_response(requested: Vector3, delta: float) -> void:
	shake_left = maxf(shake_left - delta, 0.0)
	shield_left = maxf(shield_left - delta, 0.0)
	last_impact = 0.0
	touched.clear()
	# Floor contacts can use up all reported slide collisions; a wall that
	# stopped the car is still known through is_on_wall(.
	# What carries the car is no impact: the world's up, or the car's own on a wall.
	var carry: Vector3 = global_basis.y if wall_driving else Vector3.UP
	var against_body: bool = range(get_slide_collision_count()).any(func(i: int) -> bool:
		return get_slide_collision(i).get_collider() is PhysicsBody3D and not get_slide_collision(i).get_collider() is StaticBody3D)
	if is_on_wall() and not against_body and get_wall_normal().dot(carry) <= 0.7:
		var wn: Vector3 = get_wall_normal()
		var wall_impact: float = maxf(-requested.dot(wn), 0.0)
		last_impact = wall_impact
		_register_hit(DriveProfile.shake_strength(wall_impact), wn)
	for i: int in range(get_slide_collision_count()):
		var c: KinematicCollision3D = get_slide_collision(i)
		var normal: Vector3 = c.get_normal()
		if normal.dot(carry) > 0.7:
			continue # ground contact carries the car, it is no impact
		var other: Object = c.get_collider()
		var car: bool = other != null and other.has_method(&"_register_hit")
		var movable: bool = _movable(other)
		# Against what moves the whole speed counts, by the share of its mass (0x444A9B).
		var weight: float = 0.0 if not movable else other.mass if other is RigidBody3D else other.body_mass()
		var impact: float = (requested - velocity_of(other, c.get_position())).length() * weight / (weight + body_mass()) if movable else maxf(-requested.dot(normal), 0.0)
		last_impact = maxf(last_impact, impact)
		var strength: float = DriveProfile.shake_strength(impact, movable)
		_register_hit(strength, normal)
		if car or other is RigidBody3D:
			_raise_shield(impact)
		if car:
			touched.append(other)
			var theirs: float = impact * body_mass() / weight if movable else 0.0
			other._register_hit(DriveProfile.shake_strength(theirs, true), -normal)
			other._raise_shield(theirs)


func _number(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))


func _uint32(value: Variant) -> bool:
	return typeof(value) == TYPE_INT and value >= 0 and value <= 0xffffffff


func _invalid(reason: String) -> Dictionary:
	return {"valid": false, "error": reason}

# [O] Source linear type6 hit projection. [D] source_speed_factor is the existing
# explicit provisional source-velocity/Godot-velocity mapping, NOT metres/seconds.
# Identity XYZ axes here are an explicit REBUILD projection, not original axis proof.
# Caller uses receiver_result.accepted, supplies its scaled_amount and an explicit
# fixture/source mass. Repair/depleted scalar gates do not cancel native impulse.
func apply_source_hit_motion(scaled_amount: float, source_mass: float, generation: int, event_id: String) -> Dictionary:
	if not configured or not simulation_enabled or _race_frozen:
		return {"valid":true,"accepted":false,"reason":"body_not_active"}
	if generation != input_generation:
		return {"valid":true,"accepted":false,"reason":"stale_input_generation"}
	if event_id.strip_edges().is_empty() or not is_finite(scaled_amount):
		return _invalid("explicit hit event id and finite signed scaled amount required")
	if _consumed_hit_events.has(event_id):
		return {"valid":true,"accepted":false,"reason":"duplicate_hit_event"}
	var factor: float = float(rebuild_tuning.source_speed_factor)
	if not is_finite(factor) or factor <= 0.0:
		return _invalid("positive explicit source_speed_factor required for hit mapping")
	var projected: Dictionary = HitMotion.project(velocity * factor,scaled_amount,source_mass)
	if not projected.valid:
		return projected
	var next_velocity: Vector3 = projected.source_velocity / factor
	if not next_velocity.is_finite():
		return _invalid("hit motion mapping overflow")
	velocity = next_velocity
	_consumed_hit_events[event_id] = true
	return {"valid":true,"accepted":true,"reason":"source_hit_applied","velocity":velocity,"source_projection":projected,"mapping":"explicit_rebuild_source_speed_factor","generation":generation,"event_id":event_id}

# [O]00447e50 case1/tag1; same explicit Rebuild mapping and event guards.
func apply_source_type1_motion(source_mass: float, generation: int, event_id: String) -> Dictionary:
	if not configured or not simulation_enabled or _race_frozen:
		return {"valid":true,"accepted":false,"reason":"body_not_active"}
	if generation != input_generation:
		return {"valid":true,"accepted":false,"reason":"stale_input_generation"}
	if event_id.strip_edges().is_empty():
		return _invalid("explicit type1 hit event id required")
	if _consumed_hit_events.has(event_id):
		return {"valid":true,"accepted":false,"reason":"duplicate_hit_event"}
	var factor: float = float(rebuild_tuning.source_speed_factor)
	if not is_finite(factor) or factor <= 0.0:
		return _invalid("positive explicit source_speed_factor required for hit mapping")
	var projected: Dictionary = HitMotion.project_type1(velocity * factor,source_mass)
	if not projected.valid:
		return projected
	var next_velocity: Vector3 = projected.source_velocity / factor
	if not next_velocity.is_finite():
		return _invalid("hit motion mapping overflow")
	velocity = next_velocity
	_consumed_hit_events[event_id] = true
	return {"valid":true,"accepted":true,"reason":"source_type1_motion_applied","velocity":velocity,"source_projection":projected,"mapping":"explicit_rebuild_source_speed_factor","generation":generation,"event_id":event_id}

# Source tag0 linear projection under the same explicit host axis/unit mapping.
func apply_source_type1_directional_motion(source_strength: float, source_direction: Vector3, source_mass: float, generation: int, event_id: String) -> Dictionary:
	if not configured or not simulation_enabled or _race_frozen:
		return {"valid":true,"accepted":false,"reason":"body_not_active"}
	if generation != input_generation:
		return {"valid":true,"accepted":false,"reason":"stale_input_generation"}
	if event_id.strip_edges().is_empty():
		return _invalid("explicit type1 hit event id required")
	if _consumed_hit_events.has(event_id):
		return {"valid":true,"accepted":false,"reason":"duplicate_hit_event"}
	var factor: float = float(rebuild_tuning.source_speed_factor)
	if not is_finite(factor) or factor <= 0.0:
		return _invalid("positive explicit source_speed_factor required for hit mapping")
	var projected: Dictionary = HitMotion.project_type1_directional(velocity * factor,source_strength,source_direction,source_mass)
	if not projected.valid:
		return projected
	var next_velocity: Vector3 = projected.source_velocity / factor
	if not next_velocity.is_finite():
		return _invalid("hit motion mapping overflow")
	velocity = next_velocity
	_consumed_hit_events[event_id] = true
	return {"valid":true,"accepted":true,"reason":"source_type1_directional_motion_applied","velocity":velocity,"source_projection":projected,"mapping":"explicit_rebuild_source_speed_factor","generation":generation,"event_id":event_id}


# Original four-wheel car (own notes sections 4-9): a rigid
# body on four sprung wheels, driven only by tyre forces, with full rotation.
# Values and formulas are source-backed (DriveProfile). [assumption] a wheel
# finds the ground with a ray along the car's down axis.
const VEHICLE_GROUP: StringName = &"lr2_four_wheel_cars"
const CHASSIS_BOTTOM: float = 0.15 # of the box without a car model
const BOX_LOW := Vector3(-2.0, 0.0, -2.0) # 0x4452FE
const BOX_HIGH := Vector3(2.0, 3.0, 2.0)
const RESTING_SPEED: float = 0.15 # 0x4E6D0F
const PRIORITY_META: StringName = &"lr2_surface_priority" # set by worlds/world_scenery.gd
const FRICTION_META: StringName = &"lr2_friction" # number, or a Callable(position) for the terrain; missing = 1.0
const MOTION_META: StringName = &"lr2_motion" # movement of this tick, set by worlds/world_mobiles.gd
var angular_momentum: Vector3 = Vector3.ZERO
var wheel_speeds: PackedFloat32Array = [0.0, 0.0, 0.0, 0.0]
var wheel_slip: PackedFloat32Array = [0.0, 0.0, 0.0, 0.0] # sliding speed at the ground
var wheel_lengths: PackedFloat32Array = [0.6, 0.6, 0.6, 0.6]
var wheel_contacts: int = 0
var wheel_touch: Array[Dictionary] = [{}, {}, {}, {}] # contact of each wheel, for gameplay/wheel_effects.gd
# Driving on a "magnatrack" surface (priority 100): gravity follows its normal.
var wall_driving: bool = false
var wall_blend: float = 0.0
var wall_normal: Vector3 = Vector3.UP
var _wall_timer: float = 0.0
var _wall_frames: PackedInt32Array = [0, 0, 0, 0]
var _wheel_normals: PackedVector3Array = [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
var _air_state: int = -1 # 1 = all wheels, 0 = airborne, -1 = no contact since the reset
var _air_heading: Vector3 = Vector3.FORWARD


func _clear_wheels() -> void:
	angular_momentum = Vector3.ZERO
	wheel_speeds.fill(0.0)
	wheel_slip.fill(0.0)
	wheel_lengths.fill(DriveProfile.SPRING_REST)
	wheel_contacts = 0
	wheel_touch = [{}, {}, {}, {}]
	_wall_frames.fill(0)
	_air_state = -1
	_leave_wall()


func _leave_wall() -> void:
	wall_driving = false
	wall_blend = 0.0
	_wall_timer = 0.0
	wall_normal = Vector3.UP


# Carried by the ground, in either movement model.
func grounded() -> bool:
	return is_on_floor() or wheel_contacts > 0


# The driver's up: the world's, or blended toward the driven wall's normal.
func ride_up() -> Vector3:
	var mixed: Vector3 = Vector3.UP * (1.0 - wall_blend) + wall_normal * wall_blend
	return mixed.normalized() if mixed.length() > 0.01 else global_basis.y


func angular_velocity() -> Vector3:
	var local: Vector3 = global_basis.transposed() * angular_momentum
	return global_basis * (local / DriveProfile.INERTIA)


func _wheel_contact(space: PhysicsDirectSpaceState3D, hardpoint: Vector3, up: Vector3, ignore: Array[RID]) -> Dictionary:
	var reach: Vector3 = up * DriveProfile.SPRING_REST
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(hardpoint + reach, hardpoint - reach, collision_mask, ignore))
	if hit.is_empty() or (hit.normal as Vector3).is_zero_approx():
		return {}
	var n: Vector3 = hit.normal
	if n.dot(up) < 0.0:
		n = -n # one-sided collision triangle met from behind
	if n.dot(wall_normal) < 0.7 if wall_driving else n.y < 0.25:
		return {}
	var friction: Variant = hit.collider.get_meta(FRICTION_META, 1.0)
	return {"at": hit.position, "normal": n, "collider": hit.collider, "priority": int(hit.collider.get_meta(PRIORITY_META, 0)),
		"friction": float(friction.call(hit.position) if friction is Callable else friction), "velocity": velocity_of(hit.collider, hit.position)}


# What the wheels touch while the car is moved from outside (action replay).
func feel_ground() -> void:
	for i: int in range(4):
		wheel_touch[i] = _wheel_contact(get_world_3d().direct_space_state, global_position + global_basis * DriveProfile.HARDPOINTS[i], global_basis.y, [get_rid()])


# Speed of a touched object at a point, zero for the fixed world.
func velocity_of(other: Object, at: Vector3) -> Vector3:
	if other is CharacterBody3D:
		return other.velocity + (other.angular_velocity().cross(at - other.global_position) if other.has_method(&"angular_velocity") else Vector3.ZERO)
	if other is RigidBody3D:
		return other.linear_velocity + other.angular_velocity.cross(at - other.global_position)
	if other != null and other.has_meta(MOTION_META):
		return ((other.get_meta(MOTION_META) as Transform3D) * at - at) / get_physics_process_delta_time()
	return Vector3.ZERO


# Factor of an own car (weight, parts, drivetrain) on a value the original fixes.
func _against_stock(key: String) -> float:
	var stock: float = float(_stock_tuning[key])
	return maxf(float(rebuild_tuning[key]) / stock, 0.1) if stock > 0.0 else 1.0


func _advance_four_wheels(stage: Dictionary, delta: float) -> Dictionary:
	var P := DriveProfile
	var frames: float = delta * P.SOURCE_RATE
	var drive: float = float(stage.state.drive_18c) * float(rebuild_tuning.drive_to_acceleration)
	var brake: float = absf(float(stage.state.brake_194)) * _against_stock("brake_to_deceleration")
	var pull: float = _against_stock("drive_to_acceleration")
	var top_speed: float = _against_stock("max_forward_speed")
	if pull != 1.0 and absf(drive) > 1.0: # more pull alone would raise the top speed too
		top_speed *= P.equilibrium_speed(drive / pull) / P.equilibrium_speed(drive)
	wheel_angle = P.smooth_steer(wheel_angle, float(stage.state.steer_190) * float(rebuild_tuning.steer_to_yaw_rate), delta)
	var up: Vector3 = global_basis.y
	var forward: Vector3 = -global_basis.z
	var ignore: Array[RID] = []
	for car: Node in get_tree().get_nodes_in_group(VEHICLE_GROUP):
		ignore.append((car as CollisionObject3D).get_rid())
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var contacts: Array[Dictionary] = []
	wheel_contacts = 0
	var normals := Vector3.ZERO
	var on_wall: bool = false
	var ground := Vector3.ZERO
	for i: int in range(4):
		var contact: Dictionary = _wheel_contact(space, global_position + global_basis * P.HARDPOINTS[i], up, ignore)
		contacts.append(contact)
		wheel_touch[i] = contact
		_wall_frames[i] = maxi(_wall_frames[i] - 1, 0)
		if contact.is_empty():
			continue
		wheel_contacts += 1
		normals += contact.normal
		ground += contact.velocity * 0.25
		_wheel_normals[i] = contact.normal
		if contact.priority == P.WALL_PRIORITY:
			on_wall = true
			_wall_frames[i] = roundi(5.0 / frames) # 5 original steps
	_update_wall(on_wall, delta)

	var omega: Vector3 = angular_velocity()
	# Asleep: no velocity and no tyre force, only spring and weight still settle the car.
	var asleep: bool = absf(drive) < 1.0 and wheel_contacts == 4 and (velocity - ground).length_squared() < P.SLEEP_SPEED_SQUARED
	if asleep:
		velocity = ground
		angular_momentum = Vector3.ZERO
		omega = Vector3.ZERO
		wheel_speeds.fill(0.0)
	var gravity: float = -float(rebuild_tuning.gravity)
	var damping: float = gravity / P.MAX_SPEED
	var force: Vector3 = (velocity * damping + (wall_normal * wall_blend + Vector3.UP * (1.0 - wall_blend)) * gravity * gravity_factor) * P.MASS
	var torque: Vector3 = angular_momentum * damping
	for i: int in range(4):
		var contact: Dictionary = contacts[i]
		var front: bool = i < 2
		var back_torque: float = 0.0
		wheel_lengths[i] = P.SPRING_REST
		wheel_slip[i] = 0.0
		if not contact.is_empty():
			var arm: Vector3 = contact.at - global_position
			var length: float = clampf((global_basis * P.HARDPOINTS[i] - arm).dot(up), 0.0, 2.0 * P.SPRING_REST)
			wheel_lengths[i] = length
			var v: Vector3 = velocity + omega.cross(arm) - contact.velocity
			var load: float = clampf((P.SPRING_REST - length) * P.SPRING - v.dot(up) * P.DAMPER, 0.0, P.MAX_LOAD)
			var along: Vector3 = forward.rotated(up, wheel_angle) if front else forward
			var slip: Vector3 = along * wheel_speeds[i] * P.WHEEL_RADIUS - v
			wheel_slip[i] = 0.0 if asleep else slip.slide(contact.normal).length()
			var tyre: Vector3 = P.tyre_force(slip, contact.normal, load, contact.friction, grip_bonus, grip_loss) * catch_up if not asleep else Vector3.ZERO
			back_torque = -tyre.dot(along) * P.WHEEL_RADIUS
			var total: Vector3 = up * load + tyre
			force += total
			torque += arm.cross(total)
		wheel_speeds[i] = P.wheel_step(wheel_speeds[i], drive if not contact.is_empty() else 0.0, brake, back_torque, front, delta, top_speed)
	velocity += force / P.MASS * delta
	angular_momentum += torque * delta
	if not wall_driving and wheel_contacts < 4:
		angular_momentum *= pow(P.AIR_DAMPING, frames)
	omega = angular_velocity()
	if not velocity.is_finite() or not omega.is_finite():
		return _invalid("four-wheel motion overflow")
	if omega.length() > 0.00001:
		global_basis = (Basis(omega.normalized(), omega.length() * delta) * global_basis).orthonormalized()
	if not wall_driving:
		_align(normals, frames)
	var requested_velocity: Vector3 = velocity
	var before: Vector3 = global_position
	move_and_slide()
	_collision_response(requested_velocity, delta)
	_stop_at_contacts()
	control_state = stage.state.duplicate()
	return {"valid": true, "state": control_state.duplicate(), "requested_velocity": requested_velocity, "position": global_position, "displacement": global_position - before, "velocity": velocity, "on_floor": grounded(), "wheel_contacts": wheel_contacts, "slide_collisions": get_slide_collision_count(), "error": ""}


# Godot's floating slide keeps the velocity, so what runs into a contact is taken
# out here. Two cars that report each other in the same tick meet once.
# Impacts have no friction in the original either (0x4FC050).
# shortcut: a body at rest slides without its friction of 0.05 (0x56D514), add it if cars slide too far on their roofs.
func _stop_at_contacts() -> void:
	for i: int in range(get_slide_collision_count()):
		var c: KinematicCollision3D = get_slide_collision(i)
		var other: Object = c.get_collider()
		if other is CharacterBody3D and _movable(other):
			if _met.get(other) == Engine.get_physics_frames():
				continue
			other._met[self] = Engine.get_physics_frames()
		var at := Vector3.ZERO
		for k: int in range(c.get_collision_count()):
			at += c.get_position(k) / c.get_collision_count()
		_meet(other, at, c.get_normal())


# Wall driving (FUN_0044CBE0 / FUN_00442F20): full wall gravity on the surface
# and for half a second after it, faded out over the next half; any other
# ground under a wheel ends it at once.
func _update_wall(on_wall: bool, delta: float) -> void:
	if on_wall:
		wall_driving = true
		_wall_timer = DriveProfile.WALL_SECONDS
	elif wall_driving:
		_wall_timer -= delta
		if _wall_timer <= 0.0 or wheel_contacts > 0:
			_leave_wall()
	if not wall_driving:
		return
	wall_blend = minf(1.0, _wall_timer * 2.0 / DriveProfile.WALL_SECONDS)
	var sum := Vector3.UP
	var count: int = 0
	for i: int in range(4):
		if _wall_frames[i] > 0:
			sum += _wheel_normals[i]
			count += 1
	if count > 0:
		wall_normal = sum.normalized() if count > 1 else sum


# Righting with fewer than four wheels down (FUN_00443CD0).
func _align(normals: Vector3, frames: float) -> void:
	var forward: Vector3 = -global_basis.z
	if wheel_contacts == 4:
		_air_state = 1
	elif wheel_contacts >= 2:
		_air_state = 1
		if velocity.dot(forward) > 0.3 and normals.length() > 0.01:
			_turn_toward(forward, normals.normalized(), DriveProfile.RIGHTING_STEP * frames)
	elif _air_state >= 0:
		if _air_state == 1:
			_air_state = 0
			var heading := Vector3(velocity.x, 0.0, velocity.z)
			if heading.is_zero_approx():
				heading = Vector3(forward.x, 0.0, forward.z)
			_air_heading = -heading if velocity.dot(forward) < 0.0 else heading
		var target: Vector3 = Vector3.UP
		# shortcut: first ground of any kind below, the original asks only the terrain.
		var below: Dictionary = get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3.DOWN * 300.0, collision_mask, [get_rid()]))
		if not below.is_empty() and below.normal.y > 0.25:
			target = below.normal
		_turn_toward(_air_heading, target, DriveProfile.righting_weight(target, global_basis.y) * frames)


func _turn_toward(heading: Vector3, target_up: Vector3, weight: float) -> void:
	if heading.cross(target_up).length() < 0.0001:
		return
	# The up axis is exact, the heading is bent into its plane.
	var goal := Basis.looking_at(heading - target_up * heading.dot(target_up), target_up)
	global_basis = global_basis.orthonormalized().slerp(goal, clampf(weight, 0.0, 1.0)).orthonormalized()
