# Partial contract: original function 00442730, accumulator at object + 0x18c.
# Evidence: docs/DRIVE_ACCUMULATOR_CONTRACT.json and tools/reference/drive_accumulator.mjs.
# Pure algebra only. Callers supply raw byte/flags, gain and limit; no defaults
# for original profiles, units or timestep are inferred. GDScript double math
# does not claim original x87/float32 parity. Later surface/brake/profile stages,
# action mapping, force integration, collision and damage are excluded.
extends RefCounted

const NEGATIVE_WEIGHT: float = -0.10000000149011612
const POSITIVE_WEIGHT: float = 0.10000000149011612
const COAST_MULTIPLIER: float = 0.75

# A failed call returns no accumulator. A caller must preserve its previous
# simulation state when valid is false; an invalid value is never coerced to 0.
static func step(current: Variant, input_byte: Variant, flags: Variant, gain: Variant, limit: Variant) -> Dictionary:
	if not _finite_number(current) or not _finite_number(gain) or not _finite_number(limit):
		return _invalid("current, gain and limit must be finite numbers")
	if float(limit) < 0.0:
		return _invalid("limit must be nonnegative")
	if typeof(input_byte) != TYPE_INT or input_byte < 0 or input_byte > 255:
		return _invalid("input_byte must be an integer in 0..255")
	if typeof(flags) != TYPE_INT or flags < 0 or flags > 0xffffffff:
		return _invalid("flags must be an integer in 0..0xffffffff")
	if (int(flags) & 2) != 0:
		return _valid(0.0)

	var direction: float = float(int(input_byte) & 1) * NEGATIVE_WEIGHT
	direction += float((int(input_byte) >> 2) & 1) * POSITIVE_WEIGHT
	var increment: float = float(gain) * direction
	var accumulator: float = float(current)
	if (accumulator > 0.0 and increment < 0.0) or (accumulator < 0.0 and increment > 0.0):
		accumulator = 0.0
	accumulator += increment
	if direction == 0.0:
		accumulator *= COAST_MULTIPLIER
	return _valid(clampf(accumulator, -float(limit), float(limit)))


static func _finite_number(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))


static func _valid(value: float) -> Dictionary:
	return {"valid": true, "accumulator": value, "error": ""}


static func _invalid(reason: String) -> Dictionary:
	return {"valid": false, "accumulator": null, "error": reason}
