# Mandatory multiplayer upgrades for the prebuilt (stock) cars.
# Rebuild design (: in multiplayer the stock cars get
# engine/tyres/shield levels that fit their character, under the same rules as
# custom cars (each 1..5, total 7). The original has no such profiles.
extends RefCounted

const UpgradeRules = preload("res://progression/upgrade_rules.gd")

# [design] engine / tyres / shield, total 7 each
const PROFILES := {
	"BEACH BUGGY": {"engine": 2, "tyres": 4, "shield": 1}, # light and nimble
	"CG4X4": {"engine": 2, "tyres": 3, "shield": 2}, # all-rounder off-roader
	"DIGGER": {"engine": 1, "tyres": 2, "shield": 4}, # slow but robust
	"DUMP TRUCK": {"engine": 2, "tyres": 1, "shield": 4}, # heavy hauler
	"FIRE TRUCK": {"engine": 3, "tyres": 1, "shield": 3}, # strong, clumsy
	"POLICE CAR": {"engine": 4, "tyres": 2, "shield": 1}, # fast pursuit
	"POST VAN": {"engine": 3, "tyres": 2, "shield": 2}, # balanced delivery
}
const FALLBACK := {"engine": 3, "tyres": 2, "shield": 2}


static func for_car(car_name: String) -> Dictionary:
	var p: Dictionary = PROFILES.get(car_name.to_upper().strip_edges(), FALLBACK)
	return p.duplicate() if UpgradeRules.is_valid(p) else UpgradeRules.defaults()
