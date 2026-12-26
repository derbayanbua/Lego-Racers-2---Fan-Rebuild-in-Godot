# Effect of the mandatory multiplayer upgrades (engine = POWER, tyres = GRIP,
# shield = SHIELD) on the rebuild vehicle tuning.
#
# Original evidence (REA, 17.11.2026):
#  - award menu CHOOSEAWARD (state 0x30, FUN_00420d30) raises GRIP/SHIELD/POWER
#    by one stage, max 10 stages each (FUN_004114f0, cmp 0xa); one award per
#    won bonus game and bonus track (FUN_004978b0);
#  - value = stage * 0.08 (+0.2 with an extra flag) (FUN_00410f70);
#  - car+0x218 = 2 * POWER, drive compared with (1 + 2 * POWER) (0x442b79);
#  - friction = GRIP * 0.5 + surface part, capped at 1.2 (FUN_00444d70);
#  - SHIELD is copied to car+0x220, its use is NOT found.
#
# Rebuild mapping and balancing (trade-offs required, simple):
#  - builder level L (1..5) = original stage 2L, value v = 0.16 * L (0.16..0.80);
#  - everything is normalised so that 1/1/1 equals today's stock car;
#  - power and shield are heavy: each level above 1 costs handling and the
#    shield also costs top speed; grip is the only way to win handling back.
extends RefCounted

const UpgradeRules = preload("res://progression/upgrade_rules.gd")

const STAGE_VALUE := 0.08 # original FUN_00410f70
const STAGES_PER_LEVEL := 2

# [balancing] effect strengths (rebuild choices, see header)
const POWER_ACCEL := 1.0 # accel x (1 + v) ; original drive uses (1 + 2v), halved
const POWER_SPEED := 0.25 # top speed x (1 + 0.25 v)
const GRIP_STEER := 0.5 # steer x (1 + 0.5 v)    ; original friction GRIP * 0.5
const GRIP_BRAKE := 0.4 # brake x (1 + 0.4 v)
# Since 18.11.2026 the parts also weigh their level in bricks
# (progression/car_weight.gd), which already slows a heavy upgrade a little;
# the direct costs below were lowered so the trade-off is not counted twice.
const POWER_HANDLING_COST := 0.04 # steer -4 % per power level above 1
const SHIELD_HANDLING_COST := 0.05 # steer -5 % per shield level above 1
const SHIELD_ACCEL_COST := 0.02 # accel -2 % per shield level above 1
const SHIELD_SPEED_COST := 0.02 # top speed -2 % per shield level above 1
const SHIELD_DAMAGE := 0.6 # damage taken x (1 - 0.6 v), relative to level 1


static func value(level: int) -> float:
	return STAGE_VALUE * STAGES_PER_LEVEL * clampi(level, UpgradeRules.MIN_LEVEL, UpgradeRules.MAX_LEVEL)


# Multipliers relative to the stock car (1/1/1 -> all 1.0).
static func factors(upgrades: Dictionary) -> Dictionary:
	var u: Dictionary = upgrades if UpgradeRules.is_valid(upgrades) else UpgradeRules.defaults()
	var p := value(int(u.engine))
	var g := value(int(u.tyres))
	var s := value(int(u.shield))
	var p0 := value(1)
	var g0 := value(1)
	var s0 := value(1)
	var extra_p: int = int(u.engine) - 1
	var extra_s: int = int(u.shield) - 1
	var accel := (1.0 + POWER_ACCEL * p) / (1.0 + POWER_ACCEL * p0) * (1.0 - SHIELD_ACCEL_COST * extra_s)
	var speed := (1.0 + POWER_SPEED * p) / (1.0 + POWER_SPEED * p0) * (1.0 - SHIELD_SPEED_COST * extra_s)
	var steer := (1.0 + GRIP_STEER * g) / (1.0 + GRIP_STEER * g0) * maxf(0.4, 1.0 - POWER_HANDLING_COST * extra_p - SHIELD_HANDLING_COST * extra_s)
	var brake := (1.0 + GRIP_BRAKE * g) / (1.0 + GRIP_BRAKE * g0)
	var damage := (1.0 - SHIELD_DAMAGE * s) / (1.0 - SHIELD_DAMAGE * s0)
	return {"accel": accel, "speed": speed, "steer": steer, "brake": brake, "damage": damage}


# Single player has the original values instead (original_track_race.gd,
# _set_own_values). Won shield award = Racer[0x78] -> Auto[0x220]: in adventure modes 6/7 the
# registered impact strength is multiplied by (1 - value x 0.9)
# (FUN_00444A00 @ 0x444CEB, DAT_0052F3F4 = 0.9; own notes §8, VERIFIED).
const SOURCE_SHIELD_DAMAGE := 0.9


static func award_damage_factor(shield: float) -> float:
	return clampf(1.0 - SOURCE_SHIELD_DAMAGE * shield, 0.0, 1.0)


# Returns a copy of tuning with the upgrades applied.
static func apply(tuning: Dictionary, upgrades: Dictionary) -> Dictionary:
	var f := factors(upgrades)
	var t: Dictionary = tuning.duplicate(true)
	t.max_forward_speed = float(t.max_forward_speed) * f.speed
	t.drive_to_acceleration = float(t.drive_to_acceleration) * f.accel
	t.steer_to_yaw_rate = float(t.steer_to_yaw_rate) * f.steer
	t.brake_to_deceleration = float(t.brake_to_deceleration) * f.brake
	t.coast_deceleration = float(t.coast_deceleration) * f.brake
	return t


# Multiplier on damage taken (1.0 at level 1). The splitscreen race has no
# damage yet; the value is stored on the vehicle for when damage/items arrive.
static func damage_factor(upgrades: Dictionary) -> float:
	return float(factors(upgrades).damage)
