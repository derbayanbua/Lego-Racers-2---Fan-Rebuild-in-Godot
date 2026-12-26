extends RefCounted
# Scalar-only source projection. Evidence: own notes;
# 00447e50 case6 at0044800e, car receiver ECX at0044802c/00448071.
# Caller supplies explicit fixture state; this does not identify a native weapon.
const Restoration = preload("res://vehicles/source_part_restoration.gd")
const Repair = preload("res://vehicles/source_repair_contact.gd")
const Damage = preload("res://vehicles/damage_repair_kernel.gd")
const SCALE: float = 0.02929716184735298 # [O] 00531890 bits3cf0009a

static func validate(state: Dictionary) -> bool:
 for key: String in ["player_type","gate_19c","active_car_id","hit_car_id","durability","threshold","repair_gate"]:
  if not state.has(key):
   return false
 if typeof(state.player_type) != TYPE_INT or state.player_type < 1 or state.player_type > 6:
  return false
 for key: String in ["gate_19c","durability","threshold","repair_gate"]:
  if (typeof(state[key]) != TYPE_FLOAT and typeof(state[key]) != TYPE_INT) or not is_finite(float(state[key])):
   return false
 for key: String in ["active_car_id","hit_car_id"]:
  if typeof(state[key]) != TYPE_STRING or state[key].strip_edges().is_empty():
   return false
 if state.has("part_flags") or state.has("part_count") or state.has("part_step"):
  if not Damage.validate_part_profile(state.get("part_flags"),state.get("part_count"),state.get("part_step")):
   return false
 if state.has("part_restore_timers"):
  if not Restoration.validate(state.get("part_flags"),state.part_restore_timers):
   return false
 if state.has("repair_maximum") or state.has("pit_timer_2ac"):
  if not Repair.validate(state):
   return false
 return state.durability >= 0.0 and state.threshold >= 0.0

static func project(state: Dictionary, callback_type: int, value: float, payload: Variant = null) -> Dictionary:
 if not validate(state) or not is_finite(value):
  return {"valid":false,"accepted":false,"error":"invalid explicit player/car state or callback scalar"}
 var next: Dictionary = state.duplicate(true)
 var result: Dictionary = {"valid":true,"accepted":false,"damage_applied":false,"state":next,"scaled_amount":0.0,"unresolved_effects":[],"scalar_only":true,"float32_parity_verified":false}
 if callback_type not in [1,2,6]:
  result.reason = "unsupported_callback_type"
  return result
 if state.player_type not in [1,3,5,6]:
  result.reason = "different_player_handler"
  result.unresolved_effects = ["type2_feedback"] if state.player_type == 2 else []
  return result
 if state.gate_19c > 0.0:
  result.reason = "player_gate"
  return result
 # Optional feedback call precedes the active-car equality test in0044800e.
 result.unresolved_effects = ["optional_player_feedback"] if callback_type == 6 else []
 if state.active_car_id != state.hit_car_id:
  result.reason = "inactive_car"
  return result
 if callback_type == 1:
  if not payload is Dictionary or typeof(payload.get("tag")) != TYPE_INT or payload.tag not in [0,1]:
   result.reason = "unsupported_type1_payload"
   return result
  if payload.tag == 0:
   if (typeof(payload.get("source_value")) != TYPE_INT and typeof(payload.get("source_value")) != TYPE_FLOAT) or not is_finite(float(payload.source_value)) or not payload.get("direction") is Vector3 or not payload.direction.is_finite():
    return {"valid":false,"accepted":false,"error":"finite directional source payload required"}
   var strength: float = PackedFloat32Array([float(payload.source_value)])[0]
   if not is_finite(strength):
    return {"valid":false,"accepted":false,"error":"directional source payload overflow"}
   result.accepted = true
   result.motion_allowed = true
   result.motion_kind = "source_type1_directional"
   result.source_strength = strength
   result.source_direction = payload.direction
   result.reason = "source_type1_tag0_directional_motion"
   result.unresolved_effects = ["angular_momentum_transform","source_player110_status_and_wheel_effect"]
   return result #00447f50: no damage, gate increment or Player flag2 here.
  var bounce_gate: float = PackedFloat32Array([float(state.gate_19c) + 2.0])[0]
  if not is_finite(bounce_gate):
   return {"valid":false,"accepted":false,"error":"source float32 gate overflow"}
  next.gate_19c = bounce_gate
  result.accepted = true
  result.motion_allowed = true
  result.motion_kind = "source_type1"
  result.bounce_velocity_531894 = 20.0
  result.source_set_bit2 = true
  result.reason = "source_type1_tag1_motion"
  result.unresolved_effects = ["angular_momentum_transform","source_player_flag_consumers"]
  return result
 # Source00448056 stores scaled amount to f32 before calling Damage.hit.
 var scaled: float = 1.0 if callback_type == 2 else PackedFloat32Array([value * SCALE])[0]
 var next_gate: float = PackedFloat32Array([float(state.gate_19c) + 2.0])[0] if callback_type == 6 else float(state.gate_19c)
 if not is_finite(scaled) or not is_finite(next_gate):
  return {"valid":false,"accepted":false,"error":"source float32 scalar overflow"}
 var damage: Dictionary
 if state.has("part_flags"):
  damage = Damage.source_hit(state.durability,scaled,state.threshold,state.repair_gate,state.part_flags,state.part_count,state.part_step)
 else:
  damage = Damage.source_hit(state.durability,scaled,state.threshold,state.repair_gate)
 if not damage.valid:
  return damage
 if damage.get("parts_state_projected",false):
  next.part_flags = damage.part_flags.duplicate()
  next.part_count = damage.part_count
 next.durability = damage.current
 if callback_type == 6:
  next.gate_19c = next_gate # [O]004480c4..d0; defaultcallback2 does NOT add gate.
 result.accepted = true
 result.motion_allowed = callback_type == 6
 result.damage_applied = damage.accepted and damage.current != state.durability
 result.scaled_amount = scaled
 result.damage_projection = damage
 result.reason = "source_default_callback2_damage" if callback_type == 2 else "scalar_projection"
 result.unresolved_effects = ["optional_player_feedback","car_feedback","impulse_and_physics","part_visuals_and_dynamics" if damage.get("parts_state_projected",false) else "part_dispatch","gate_decay_timebase"]
 if callback_type == 2:
  result.unresolved_effects = ["part_visuals_and_dynamics" if damage.get("parts_state_projected",false) else "part_dispatch"]
 return result

# [O] Reached gate block in base Player update00448fc0, raw0044924f..293.
# Reproducible raw evidence: own notes.
# Stack parameter [esp+30] is entryesp+4 after subesp1c and four pushes.
# Its caller time units remain UNKNOWN: source_delta is NOT claimed to be seconds.
# This scalar fragment assumes the update has reached this block; no preceding
# input/owner/network/update-dispatch policy is fabricated.
static func source_step(state: Dictionary, source_delta: float) -> Dictionary:
 if not validate(state) or not is_finite(source_delta) or source_delta < 0.0:
  return {"valid":false,"error":"finite nonnegative source update argument required"}
 var next: Dictionary = state.duplicate(true)
 var completion_events: Array = []
 if next.has("part_restore_timers"):
  var restored: Dictionary = Restoration.source_step(next.part_flags,next.part_restore_timers,source_delta)
  if not restored.valid:
   return restored
  next.part_flags = restored.part_flags
  next.part_restore_timers = restored.part_restore_timers
  completion_events = restored.part_completion_events
 var repair_feedback: Array = []
 if state.has("repair_maximum"):
  var repair_step: Dictionary = Repair.source_step(next,source_delta)
  if not repair_step.valid:
   return repair_step
  next = repair_step.state
  repair_feedback = repair_step.feedback
 var result: Dictionary = {"part_completion_events":completion_events,"repair_feedback":repair_feedback,"valid":true,"state":next,"source_clear_bit2":false,"time_basis":"source_update_argument_units_unknown","scalar_only":true}
 if float(state.gate_19c) <= 0.0:
  return result
 # Original x87 compares unrounded subtraction after FST to f32 storage.
 var difference: float = float(state.gate_19c) - source_delta
 var stored: float = PackedFloat32Array([difference])[0]
 if not is_finite(stored):
  return {"valid":false,"error":"source gate float32 overflow"}
 next.gate_19c = stored
 if difference < 0.0:
  next.gate_19c = 0.0
  result.source_clear_bit2 = true # Original also ANDs Player+d8 with~2.
 return result
