# Weight of a custom car and its effect (rebuild extension,
# 17.11.2026: more bricks than the original allows, and bricks matter).
#  - every brick weighs 1.0, light parts (windows, trim such as flags, pipes,
#    levers) weigh 0.5; the chassis itself is not counted;
#  - more weight: slower and less agile, but the car takes less damage.
# All numbers are rebuild balancing, the original has no such rule.
extends RefCounted

const CustomModel = preload("res://worlds/custom_car_model.gd")

const LIGHT_CATEGORIES := ["window", "trim"]
const LIGHT_WEIGHT := 0.5
const NORMAL_WEIGHT := 1.0
# [balancing] typical prebuilt Sandy car (10 bricks) plus the three mandatory
# parts at level 1 (3 bricks, ): no effect.
const REFERENCE_WEIGHT := 13.0
# Each multiplayer part weighs as many bricks as its level (
# 18.11.2026: level 1 = 1 brick, level 2 = 2 bricks, ...).
const PART_WEIGHT_PER_LEVEL := 1.0

# [balancing] per weight unit above (or below) the reference
const ACCEL_PER_UNIT := 0.012
const SPEED_PER_UNIT := 0.004
const STEER_PER_UNIT := 0.006
const BRAKE_PER_UNIT := 0.006
const TOUGHNESS_PER_UNIT := 0.03
const UpgradeRules = preload("res://progression/upgrade_rules.gd")


static func brick_weight(id: int) -> float:
	var entry: Dictionary = CustomModel.brick(id)
	return LIGHT_WEIGHT if LIGHT_CATEGORIES.has(str(entry.get("category", ""))) else NORMAL_WEIGHT


static func weight(car: Dictionary) -> float:
	var w := 0.0
	for b in car.get("bricks", []):
		w += brick_weight(int(b.id))
	return w


# Weight of the engine, tyre and shield parts (level = bricks).
static func part_weight(car: Dictionary) -> float:
	var u: Dictionary = UpgradeRules.of(car)
	# + the drivetrain's extra weight (AWD +2) when realistic drivetrains are on
	return (int(u.engine) + int(u.tyres) + int(u.shield)) * PART_WEIGHT_PER_LEVEL \
		+ preload("res://progression/drivetrain.gd").extra_weight(int(car.get("chassis_id", -1)))


static func total_weight(car: Dictionary) -> float:
	return weight(car) + part_weight(car)


# Multipliers relative to the reference weight (bricks + parts).
static func factors(car: Dictionary) -> Dictionary:
	var d: float = total_weight(car) - REFERENCE_WEIGHT
	return {
		"accel": clampf(1.0 - ACCEL_PER_UNIT * d, 0.5, 1.15),
		"speed": clampf(1.0 - SPEED_PER_UNIT * d, 0.8, 1.05),
		"steer": clampf(1.0 - STEER_PER_UNIT * d, 0.6, 1.1),
		"brake": clampf(1.0 - BRAKE_PER_UNIT * d, 0.6, 1.1),
		"damage": clampf(1.0 / (1.0 + TOUGHNESS_PER_UNIT * d), 0.4, 1.5),
	}


static func apply(tuning: Dictionary, car: Dictionary) -> Dictionary:
	var f := factors(car)
	var t: Dictionary = tuning.duplicate(true)
	t.drive_to_acceleration = float(t.drive_to_acceleration) * f.accel
	t.max_forward_speed = float(t.max_forward_speed) * f.speed
	t.steer_to_yaw_rate = float(t.steer_to_yaw_rate) * f.steer
	t.brake_to_deceleration = float(t.brake_to_deceleration) * f.brake
	return t
