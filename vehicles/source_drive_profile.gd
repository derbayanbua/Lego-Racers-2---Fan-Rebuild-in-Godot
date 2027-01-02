# Original cLegoCar drive values and the wheel rules that the rebuild body can
# use (own notes, analysis 18.11.2026; values only,
# no decompiled code). Status per value: VERIFIED = constant read at a fixed
# address, ANALYZED = meaning inferred. Rebuild mappings are marked as such.
extends RefCounted

# Parameter block of the car (FUN_00443360 / FUN_00440830), VERIFIED.
const PARAMETERS: Dictionary = {
	"steer_scale_198": 0.5,   # block +0xF8, overwritten with 0.5
	"drive_gain_1a4": 1.0,    # block +0xF4
	"brake_scale_1a8": 2000.0, # block +0x100
	"surface_factor": 1.0,    # Racer+0xE8 default 1.0 (FUN_00445BB0)
	"profile_factor": 1.0,    # Racer+0x128, the catch-up help (0x40E640), set per step by the body
	"owner_scalar_194": 0.0,
	"car_scalar_218": 0.0,
}

# Wheel block (FUN_004409A0), numbers VERIFIED, meanings ANALYZED.
const WHEEL_RADIUS: float = 0.45
# Corrected 18.11.2026 (own notes rad_parameter, mapping
# from FUN_004CC820): drive share +0xF8 front 4 / rear 6, brake share +0xF4
# front 1 / rear 4. All four wheels drive.
const DRIVE_SHARE_FRONT: float = 4.0
const DRIVE_SHARE_REAR: float = 6.0
const BRAKE_SHARE_FRONT: float = 1.0
const BRAKE_SHARE_REAR: float = 4.0
const DRIVE_SHARE_MEAN: float = (DRIVE_SHARE_FRONT + DRIVE_SHARE_REAR) * 0.5
const WHEEL_BASE_DRAG: float = 100.0 # DAT_0052F4A0
const MIN_WHEEL_SPEED: float = 12.0  # DAT_00530928, denominator floor
const STEER_SMOOTHING: float = 0.125 # DAT_0052FA60, per original update
const MU_MAX: float = 1.2            # DAT_00530C5C
const SHOCK_THRESHOLD: float = 20.0  # DAT_005315A0 (damage / shield)
const SHOCK_THRESHOLD_CAR: float = 30.0 # DAT_0053156C, car against car
const SHIELD_HIT_SECONDS: float = 5.0
const SHAKE_SECONDS: float = 0.2
const RIGHTING_STEP: float = 0.08    # DAT_005303A0
const SLEEP_SPEED_SQUARED: float = 0.15 # DAT_0052FA14

# The original moves everything in fixed steps of 1/30 s until its clock is
# caught up (main loop 0x4A3AA0, rate 30 from 0x49A690), VERIFIED. All values
# "per update" count these.
const SOURCE_RATE: float = 30.0


# Rigid body and wheel suspension (sections 4 and 8, FUN_004A67B0, FUN_004CCC40).
# Axes of the inertia are body x (pitch), y (yaw), z (roll).
const MASS: float = 1000.0
# Second value of the touched surface (Racer+0xE8): preset to 1.0 every update,
# replaced on contact by the world's cSurfaceManager entry, which is 0.0 for
# all 64 surfaces of all five worlds. So full torque on the ground.
const GROUND_TORQUE_LOSS: float = 0.0
const AIR_TORQUE_LOSS: float = 1.0
const INERTIA: Vector3 = Vector3(1000.0 / 0.440360, 1000.0 / 0.352941, 1000.0 / 1.066667)
const MAX_SPEED: float = 331.0       # 0x53537C, also in the damping gravity / 331
# Front pair first. The chassis tables only move the visible wheels
# (FUN_0044BE40 adds table - default), the physics uses these for every car.
const HARDPOINTS: Array[Vector3] = [Vector3(-0.8, 0.0, -1.5), Vector3(0.8, 0.0, -1.5), Vector3(-0.8, 0.0, 1.5), Vector3(0.8, 0.0, 1.5)]
const SPRING_REST: float = 0.6
const SPRING: float = 30000.0
# Spring length of the resting car: a quarter of the weight at 19 per wheel.
const RIDE_HEIGHT: float = SPRING_REST - MASS * 19.0 * 0.25 / SPRING
const DAMPER: float = 4000.0
const MAX_LOAD: float = 25000.0
const TYRE_GRIP: float = 2.4
const WHEEL_INERTIA_INV: float = 0.02
const AIR_DAMPING: float = 0.8       # DAT_0052F3F8, per original update
const WALL_PRIORITY: int = 100       # cSurfaceManager entry "magnatrack"
const WALL_SECONDS: float = 1.0


# Tyre force from the slip velocity at the contact (FUN_0044B3D0), mu 1.0.
static func tyre_force(slip: Vector3, normal: Vector3, load: float, surface_friction: float = 1.0, grip_bonus: float = 0.0, grip_loss: float = 0.0) -> Vector3:
	slip -= normal * slip.dot(normal)
	var s: float = slip.length()
	if s <= 0.0001:
		return Vector3.ZERO
	return slip / s * TYRE_GRIP * load * mu(grip_bonus, grip_loss, surface_friction) * minf(s * 0.5, 1.0)


# New angular speed of one wheel (FUN_0044C750); drive is 0 in the air.
# Rebuild: "speed" scales the balance of drive and resistance, so the top speed (1 = original).
static func wheel_step(w: float, drive: float, brake: float, back_torque: float, front: bool, delta: float, speed: float = 1.0) -> float:
	var aw: float = absf(w) / speed
	var driven: float = drive / maxf(aw, MIN_WHEEL_SPEED) * (DRIVE_SHARE_FRONT if front else DRIVE_SHARE_REAR)
	var resistance: float = brake * (BRAKE_SHARE_FRONT if front else BRAKE_SHARE_REAR) + aw + WHEEL_BASE_DRAG
	var next: float = w + (driven + back_torque - signf(w) * resistance) * WHEEL_INERTIA_INV * delta
	return 0.0 if w * next < 0.0 else next


# Speed at which drive torque and resistance balance:
# w^2 + 100 w = T * share, v = w * r (fahrphysik section 6).
static func equilibrium_speed(drive: float) -> float:
	var t: float = absf(drive) * DRIVE_SHARE_MEAN
	var w: float = -WHEEL_BASE_DRAG * 0.5 + sqrt(WHEEL_BASE_DRAG * WHEEL_BASE_DRAG * 0.25 + t)
	return w * WHEEL_RADIUS


# Wheel steering angle follows the requested angle with 0.125 per update.
static func smooth_steer(current: float, target: float, delta: float) -> float:
	var steps: float = maxf(delta * SOURCE_RATE, 0.0)
	var keep: float = pow(1.0 - STEER_SMOOTHING, steps)
	return target + (current - target) * keep


# Friction coefficient (FUN_00444D70): grip bonus, grip loss channel, surface.
static func mu(grip_bonus: float, grip_loss: float, surface_friction: float) -> float:
	return minf(grip_bonus * 0.5 + (1.0 - grip_loss) * surface_friction, MU_MAX)


# Shake strength after a collision (FUN_00444A00); 0 below the threshold.
static func shake_strength(impact: float, against_car: bool = false) -> float:
	var limit: float = SHOCK_THRESHOLD_CAR if against_car else SHOCK_THRESHOLD
	return impact / SHOCK_THRESHOLD if impact >= limit else 0.0


# Air phase righting step (FUN_00443CD0): t = target_up . current_up.
static func righting_weight(target_up: Vector3, current_up: Vector3) -> float:
	return (1.0 - maxf(target_up.dot(current_up), 0.0)) * RIGHTING_STEP
