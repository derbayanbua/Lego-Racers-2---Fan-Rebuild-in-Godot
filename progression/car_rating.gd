# Overall rating of a car for the builder bars (:
# every bar starts in the middle (5 of 10) for the reference car (10 bricks +
# parts 1/1/1). More bricks move acceleration/speed and handling to the left
# and robustness to the right; engine, tyres and shield move them back. Parts
# weigh their level in bricks (progression/car_weight.gd), so a big upgrade
# also costs a little through its weight.
# Combined factor = weight factor x upgrade factor (the race applies both).
# Bar = 5 + (factor - 1) x 10, rounded, clamped 0..10: one segment per 10 %.
extends RefCounted

const CarWeight = preload("res://progression/car_weight.gd")
const UpgradeEffects = preload("res://progression/upgrade_effects.gd")
const UpgradeRules = preload("res://progression/upgrade_rules.gd")
const SEGMENTS := 10
const MIDDLE := 5
const PER_SEGMENT := 0.10


static func factors(car: Dictionary) -> Dictionary:
	var w: Dictionary = CarWeight.factors(car)
	var u: Dictionary = UpgradeEffects.factors(UpgradeRules.of(car))
	var d: Dictionary = preload("res://progression/drivetrain.gd").factors(int(car.get("chassis_id", -1)))
	return {
		"accel": float(w.accel) * float(u.accel) * float(d.accel),
		"speed": float(w.speed) * float(u.speed) * float(d.speed),
		"steer": float(w.steer) * float(u.steer) * float(d.steer),
		"brake": float(w.brake) * float(u.brake) * float(d.brake),
		# robustness = 1 / damage taken
		"tough": 1.0 / (float(w.damage) * float(u.damage)),
	}


static func to_segments(factor: float) -> int:
	return clampi(MIDDLE + roundi((factor - 1.0) / PER_SEGMENT), 0, SEGMENTS)


# Bars in the builder layout: shield, engine (Beschleunigung & Tempo), tyres
# (Traktion & Handling).
static func bars(car: Dictionary) -> Dictionary:
	var f: Dictionary = factors(car)
	return {
		"shield": to_segments(f.tough),
		"engine": to_segments((f.accel + f.speed) * 0.5),
		"tyres": to_segments((f.steer + f.brake) * 0.5),
	}
