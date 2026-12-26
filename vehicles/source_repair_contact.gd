extends RefCounted
# [O]004445e0 contact ->00444650 scalar/part repair ->0043f520 reverse
# bit4 selection ->0043f710 reactivation. Raw/export proof own notes.
# Scalar and logical flags only. Nonzero restore arg sets bit2 (pending source
# animation), NOT bit1. No invented animation completion, visual mesh, units/rate.
const Restoration = preload("res://vehicles/source_part_restoration.gd")
const Damage = preload("res://vehicles/damage_repair_kernel.gd")
const CONTACT_GATE: float = 0.10000000149011612 #004445e0 literal3dcccccd
const PIT_FEEDBACK_TIME: float = 0.30000001192092896 #00531598
const RESTORE_ARGUMENT_START: float = 3.0 #00444650
const RESTORE_ARGUMENT_STEP: float = 0.10000000149011612 #0052f3c8

static func validate(state: Dictionary) -> bool:
 for key: String in ["durability","threshold","repair_gate","repair_maximum","pit_timer_2ac"]:
  if not _number(state.get(key)):
   return false
 if state.has("part_restore_timers"):
  if not Restoration.validate(state.get("part_flags"),state.part_restore_timers):
   return false
 elif state.get("part_flags") is Array:
  for flag: Variant in state.part_flags:
   if typeof(flag) == TYPE_INT and (int(flag) & 2) != 0:
    return false # Pending source duration cannot be inferred.
 return state.durability >= 0.0 and state.threshold >= 0.0 and state.repair_gate >= 0.0 and state.pit_timer_2ac >= 0.0 and state.repair_maximum >= state.threshold and Damage.validate_part_profile(state.get("part_flags"),state.get("part_count"),state.get("part_step"))

static func contact(state: Dictionary, amount: float) -> Dictionary:
 if not validate(state) or not is_finite(amount) or amount < 0.0:
  return {"valid":false,"error":"full explicit repair profile and nonnegative contact amount required"}
 amount = _f32(amount) # Source contact argument/Car2a4 is binary32.
 if not is_finite(amount):
  return {"valid":false,"error":"source repair amount float32 overflow"}
 var next: Dictionary = state.duplicate(true)
 if not next.has("part_restore_timers"):
  next.part_restore_timers = []
  next.part_restore_timers.resize(next.part_flags.size())
  next.part_restore_timers.fill(0.0)
 var feedback: Array = []
 if next.pit_timer_2ac == 0.0:
  feedback.append({"kind":"pit_feedback_start","source_slot":0x34})
 next.pit_timer_2ac = PIT_FEEDBACK_TIME # Contact refreshes this even while repair gated.
 var events: Array = []
 var accepted: bool = next.repair_gate == 0.0
 if accepted:
  next.repair_gate = CONTACT_GATE
  next.repair_input_2a4 = amount
  var repaired: Dictionary = _repair(next,amount)
  if not repaired.valid:
   return repaired
  next = repaired.state
  events = repaired.part_events
 return {"valid":true,"accepted":accepted,"state":next,"part_events":events,"feedback":feedback,"scalar_changed":next.durability != state.durability,"logical_parts_only":true,"source_float32_stores":true,"float32_rounding_policy":"rebuild_nearest_even","unresolved_effects":["pit_placement","repair_rate_sourcebinding","part_animation_completion","visual_and_audio_feedback","driving_feedback"]}

static func source_step(state: Dictionary, source_delta: float) -> Dictionary:
 if not validate(state) or not is_finite(source_delta) or source_delta < 0.0:
  return {"valid":false,"error":"finite nonnegative source update argument required"}
 var next: Dictionary = state.duplicate(true)
 var feedback: Array = []
 for key: String in ["repair_gate","pit_timer_2ac"]:
  if next[key] <= 0.0:
   continue
  var remaining: float = float(next[key]) - source_delta
  var stored: float = _f32(remaining)
  if not is_finite(stored):
   return {"valid":false,"error":"source repair timer overflow"}
  next[key] = stored
  if remaining < 0.0 or (key == "pit_timer_2ac" and remaining == 0.0):
   next[key] = 0.0
   if key == "pit_timer_2ac":
    feedback.append({"kind":"pit_feedback_stop","source_slot":0x38})
 return {"valid":true,"state":next,"feedback":feedback,"time_basis":"source_update_argument_units_unknown"}

static func _repair(state: Dictionary, amount: float) -> Dictionary:
 var next: Dictionary = state.duplicate(true)
 var events: Array = []
 if next.durability == next.repair_maximum:
  return {"valid":true,"state":next,"part_events":events}
 var remaining: float = amount
 if next.durability < next.threshold:
  # 444692 compares retained sum, then4446ab stores threshold deficit.
  var lower: float = _f32(next.threshold - next.durability) if next.durability + remaining > next.threshold else remaining
  next.durability = _f32(next.durability + lower) #444580..58a
  remaining = _f32(remaining - lower) #4446c3
 if remaining != 0.0:
  var desired_unrounded: float = next.durability + remaining
  var desired: float = _f32(desired_unrounded) #4446e8 FST retains ST for max comparison.
  if desired_unrounded > next.repair_maximum:
   desired = next.repair_maximum
  var before_upper: float = _f32(next.durability - next.threshold) #444717
  var after_upper: float = _f32(desired - next.threshold) #444725
  var boundary: float = _f32(next.part_count * next.part_step) #444732
  var argument: float = RESTORE_ARGUMENT_START
  var iterations: int = 0
  while before_upper != after_upper:
   if iterations >= 10000:
    return {"valid":false,"error":"repair projection exceeds bounded execution domain"}
   var increment: float = minf(after_upper - before_upper,next.part_step)
   var retained_upper: float = before_upper + increment
   var new_upper: float = _f32(retained_upper) #444766 FST; strict comparison retains ST.
   if not is_finite(new_upper) or new_upper == before_upper or increment == 0.0:
    return {"valid":false,"error":"repair upper progression cannot advance"}
   before_upper = new_upper
   if boundary < retained_upper: #44476a compares retained result, NOT rounded stored iteration.
    var restored: Dictionary = Damage.restore_one(next.part_flags,next.part_count,argument)
    if not restored.valid or restored.count > next.part_flags.size():
     return {"valid":false,"error":"repair part counter overflow"}
    next.part_flags = restored.flags
    next.part_count = restored.count
    if restored.selected >= 0:
     next.part_restore_timers[restored.selected] = argument
     events.append({"kind":"part_restore_pending","part_index":restored.selected,"argument":argument,"source":"0043f520/0043f710"})
    boundary = _f32(boundary + next.part_step) #44478f
    argument = _f32(argument + RESTORE_ARGUMENT_STEP)
   iterations += 1
  next.durability = desired
 if not is_finite(next.durability):
  return {"valid":false,"error":"repair scalar overflow"}
 return {"valid":true,"state":next,"part_events":events}

static func _f32(value: float) -> float:
 return PackedFloat32Array([value])[0]
static func _number(value: Variant) -> bool:
 return (typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT) and is_finite(float(value))
