# Partial control stage of 00442730, after timer+1b0 early return.
# Source: work/binary/vehicle-updates.c, docs/RUN_18_RESULTS.json,
# docs/RUN_19_RESULTS.json and docs/DRIVE_ACCUMULATOR_CONTRACT.json.
# Pure double algebra, not original float/x87 parity or force/position physics.
# Caller provides measured source-space norm/profile values and source update delta.
# No keyboard mapping, metres/seconds convention, or original tuning defaults.
extends RefCounted

const Accumulator = preload("res://vehicles/drive_accumulator_kernel.gd")
const SPEED_THRESHOLD: float = 28.0 # 00531664; not a km/h top speed.
const INVERSE_SPEED_THRESHOLD: float = 0.0357142873108387 # 00531660 f32
const STEER_SPEED_GAIN: float = 0.30000001192092896 # 0052fa18 f32
const INVERSE_SIGNED_INPUT: float = 0.007874015718698502 # 005303d0 f32
const FORCE_SCALE: float = 10000.0 # 0053165c
const TRANSIENT_DECAY: float = 0.10000000149011612 # 00531580 f32

static func step(state: Dictionary, packed_input: Variant, car_flags: Variant, owner_flags: Variant, parameters: Dictionary, update_delta: Variant) -> Dictionary:
	for key: String in ["drive_18c", "transient_1f4"]:
		if not _number(state.get(key)):
			return _invalid("missing/nonfinite state: " + key)
	for key: String in ["speed_norm", "steer_scale_198", "drive_gain_1a4", "brake_scale_1a8", "surface_factor", "profile_factor", "owner_scalar_194", "car_scalar_218"]:
		if not _number(parameters.get(key)):
			return _invalid("missing/nonfinite parameter: " + key)
	if not _uint32(packed_input) or not _uint32(car_flags) or not _uint32(owner_flags):
		return _invalid("packed input and flags require unsigned 32-bit integers")
	if not _number(update_delta) or float(update_delta) < 0.0 or float(parameters.speed_norm) < 0.0:
		return _invalid("source update delta and speed norm must be finite and nonnegative")
	var speed: float = parameters.speed_norm
	var slow_factor: float = 0.0
	if speed < SPEED_THRESHOLD:
		slow_factor = (SPEED_THRESHOLD - speed) * INVERSE_SPEED_THRESHOLD
	var signed_steer: int = (int(packed_input) >> 16) & 255
	if signed_steer >= 128:
		signed_steer -= 256
	var steer: float = (slow_factor * STEER_SPEED_GAIN + 0.5) * float(parameters.steer_scale_198) * float(signed_steer) * INVERSE_SIGNED_INPUT
	if (int(owner_flags) & 1) != 0:
		steer = 0.0
	var raw_byte: int = (int(packed_input) >> 8) & 255
	var base_limit: float = slow_factor * FORCE_SCALE + FORCE_SCALE
	var bias: float = float(parameters.car_scalar_218) + 1.0
	if float(parameters.owner_scalar_194) != 0.0:
		bias += 2.0 * float(parameters.owner_scalar_194)
	var limit: float = bias * (float(state.transient_1f4) + 1.0) * base_limit
	var gain: float = bias * float(parameters.drive_gain_1a4) * limit
	# The reference accumulator has an explicit nonnegative limit contract.
	# Reject unsupported derived bounds instead of silently repairing source data.
	if not is_finite(limit) or not is_finite(gain) or limit < 0.0:
		return _invalid("unsupported derived drive limit/gain")
	var stage: Dictionary = Accumulator.step(state.drive_18c, raw_byte, car_flags, gain, limit)
	if not stage.valid:
		return _invalid(stage.error)
	var drive: float = stage.accumulator
	var surface_speed_factor: float = 1.0
	if speed < SPEED_THRESHOLD:
		surface_speed_factor = speed * INVERSE_SPEED_THRESHOLD
	drive = (2.0 - surface_speed_factor * float(parameters.surface_factor)) * drive * 0.5
	var brake: float = float((raw_byte >> 1) & 1) * float(parameters.brake_scale_1a8)
	if (int(car_flags) & 4) != 0:
		brake = parameters.brake_scale_1a8
	# Original tests brake before profile multiplication, including profile=0.
	if brake != 0.0:
		drive = 0.0
	drive *= float(parameters.profile_factor)
	brake *= float(parameters.profile_factor)
	var transient: float = maxf(float(state.transient_1f4) - TRANSIENT_DECAY * float(update_delta), 0.0)
	if not is_finite(drive) or not is_finite(steer) or not is_finite(brake) or not is_finite(transient):
		return _invalid("control result overflow")
	return {"valid": true, "state": {"drive_18c": drive, "steer_190": steer, "brake_194": brake, "transient_1f4": transient}, "trace": {"accumulator_before_surface": stage.accumulator, "derived_limit": limit, "slow_factor": slow_factor, "surface_speed_factor": surface_speed_factor}, "error": ""}


static func _number(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))


static func _uint32(value: Variant) -> bool:
	return typeof(value) == TYPE_INT and value >= 0 and value <= 0xffffffff


static func _invalid(reason: String) -> Dictionary:
	return {"valid": false, "state": null, "error": reason}
