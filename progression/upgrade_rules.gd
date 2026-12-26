# Mandatory multiplayer upgrades for custom cars: engine, tyres, shield.
# DELIBERATE DEVIATION from the original (: the
# original single-player game grants each upgrade once (Berg/Arctic = tyres,
# Riegel/Mars = shield, Dino boss = engine; strings NPC_ARCWIN6, NPC_LOMWIN5,
# NPC_DINWIN1). The rebuild uses five levels per kind, at least level 1 each,
# at most 7 points in total, and applies them in multiplayer races only.
extends RefCounted

const KINDS := ["engine", "tyres", "shield"]
const LABELS := {"engine": "Motor", "tyres": "Reifen", "shield": "Schild"}
const MIN_LEVEL := 1
const MAX_LEVEL := 5
const MAX_TOTAL := 7


static func defaults() -> Dictionary:
	return {"engine": MIN_LEVEL, "tyres": MIN_LEVEL, "shield": MIN_LEVEL}


static func of(car: Dictionary) -> Dictionary:
	var u: Dictionary = defaults()
	var stored = car.get("upgrades", {})
	if stored is Dictionary:
		for k in KINDS:
			if stored.has(k):
				u[k] = int(stored[k])
	return u


static func total(u: Dictionary) -> int:
	var t := 0
	for k in KINDS:
		t += int(u.get(k, 0))
	return t


static func remaining(u: Dictionary) -> int:
	return MAX_TOTAL - total(u)


# "" when valid, otherwise a German reason.
static func problem(u: Dictionary) -> String:
	for k in KINDS:
		var v := int(u.get(k, 0))
		if v < MIN_LEVEL:
			return "%s fehlt (mindestens Stufe %d)" % [LABELS[k], MIN_LEVEL]
		if v > MAX_LEVEL:
			return "%s über Stufe %d" % [LABELS[k], MAX_LEVEL]
	if total(u) > MAX_TOTAL:
		return "Zusammen %d Punkte, erlaubt sind %d" % [total(u), MAX_TOTAL]
	return ""


static func is_valid(u: Dictionary) -> bool:
	return problem(u).is_empty()


# Changes one kind by step if the result stays valid; returns the new dict.
static func step(u: Dictionary, kind: String, delta: int) -> Dictionary:
	var next: Dictionary = u.duplicate()
	next[kind] = clampi(int(u.get(kind, MIN_LEVEL)) + delta, MIN_LEVEL, MAX_LEVEL)
	return next if is_valid(next) else u
