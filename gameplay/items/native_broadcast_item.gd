extends "res://gameplay/items/native_radial_item.gd"
# [O] Numeric native class2: ctor00489ae0/vtable00533b08, update0048a2f0,
# arm0048a260, broadcast0048a730, release0048a2b0. own notes.
# Inherits only common acquired readiness/managerfire/copy transaction mechanics.
# Geometry and audio modulation are omitted; exact Play events use shared media queue.
const CHARGE_TIME: float = 3.0 #00533aac
const ACTIVE_TIME: float = 4.0 #00533ab0
const PULSE_INTERVAL: float = 0.25 #00489ac0:4*00530b9c(.0625) ->00575cec
const MAX_PULSES: int = 8

const BROADCAST_AUDIO: Dictionary = {
 "6b0":"Game Data/sounds/weapons/swcharge.vag",
 "6b4":"Game Data/sounds/weapons/swfire.vag",
 "6b8":"Game Data/sounds/weapons/swrumble.vag"}
static func _broadcast_audio(handle: String) -> Dictionary:
 return {"action":"play","handle":handle,"path":BROADCAST_AUDIO[handle],"source_flags":0x140,"native_type":2,"loop_verified":true,"loop":false}

func acquire(owner: String, position: Vector3) -> Dictionary:
 if owner.strip_edges().is_empty() or not position.is_finite() or not _state.is_empty():
  return _error("invalid_or_busy_acquire")
 _state = {"owner":owner,"origin":position,"native_type":2,"pool_state_184":2,"readiness_18c":5.0,"phase_188":0,"time_6a4":0.0,"pulse_timer_6a8":0.0,"pulse_count_6ac":0,"released":false}
 return {"valid":true,"accepted":true,"flag_changes":{"clear":4},"state":snapshot()}

func arm(position: Vector3) -> Dictionary:
 if _state.is_empty() or _state.released or _state.pool_state_184 != 3 or not position.is_finite():
  return _error("cannot_arm")
 _state.pool_state_184 = 5
 _state.phase_188 = 1
 _state.time_6a4 = 0.0
 _state.pulse_timer_6a8 = 0.0
 _state.pulse_count_6ac = 0
 return {"valid":true,"accepted":true,"flag_changes":{"clear":8},"state":snapshot(),"media_events":[_broadcast_audio("6b0")]}

func step(source_delta: float, inputs: Dictionary) -> Dictionary:
 if _state.is_empty() or _state.released or not is_finite(source_delta) or source_delta < 0.0:
  return _error("inactive_or_invalid_source_update")
 if _state.pool_state_184 < 5:
  return _step_acquired(source_delta)
 if not inputs.get("candidates") is Array:
  return _error("explicit_manager_candidates_required")
 var ids: Dictionary = {}
 for target: Variant in inputs.candidates:
  if not target is Dictionary or typeof(target.get("id")) != TYPE_STRING or target.id.strip_edges().is_empty() or ids.has(target.id):
   return _error("valid_unique_manager_candidates_required")
  ids[target.id] = true
 var next: Dictionary = _state.duplicate(true)
 var events: Array = []
 var media_events: Array = []
 if next.phase_188 == 1:
  next.phase_188 = 2 # One setup tick, no charge time increment in this branch.
 elif next.phase_188 == 2:
  var elapsed: float = next.time_6a4 + source_delta
  next.time_6a4 = _f32(elapsed)
  if not is_finite(next.time_6a4):
   return _error("source_type2_time_overflow")
  # [O]48a43c FSTP time6a4, then48a4e7 reload before threshold compare.
  # Active/pulse branches instead compare retained sums and stay unchanged.
  if next.time_6a4 >= CHARGE_TIME:
   next.phase_188 = 3
   next.time_6a4 = 0.0
   media_events.append(_broadcast_audio("6b4"))
  # Source returns after transition; first broadcast starts next update.
 elif next.phase_188 == 3:
  if next.pulse_count_6ac < MAX_PULSES:
   # 0048a3ae tests count before accumulating/incrementing this tick.
   if next.pulse_count_6ac == 2:
    media_events.append(_broadcast_audio("6b8"))
   var accumulated: float = next.pulse_timer_6a8 + source_delta
   next.pulse_timer_6a8 = _f32(accumulated)
   if not is_finite(next.pulse_timer_6a8):
    return _error("source_type2_pulse_overflow")
   if accumulated >= PULSE_INTERVAL:
    for target: Dictionary in inputs.candidates:
     if target.id != next.owner:
      events.append({"target":target.id,"type":2,"value":0.0,"extra":0,"owner_callback":false,"pulse_index":next.pulse_count_6ac})
    next.pulse_count_6ac += 1 # Helper increments even when registry has only owner.
    next.pulse_timer_6a8 = _f32(next.pulse_timer_6a8 - PULSE_INTERVAL)
  var elapsed: float = next.time_6a4 + source_delta
  next.time_6a4 = _f32(elapsed)
  if not is_finite(next.time_6a4):
   return _error("source_type2_time_overflow")
  if elapsed >= ACTIVE_TIME:
   next.pool_state_184 = 0
   next.released = true
 _state = next
 return {"valid":true,"accepted":true,"events":events,"media_events":media_events,"released":next.released,"state":snapshot(),"time_basis":"source_update_argument_units_unknown","constraints":["geometry_and_source_audio_modulation_not_projected","source_manager_identity_supplied","not_float80_parity_verified"]}

func release() -> Dictionary:
 if _state.is_empty() or _state.released:
  return {"valid":true,"released":false}
 _state.pool_state_184 = 0
 _state.released = true
 return {"valid":true,"released":true,"flag_changes":[{"set":8},{"set":4}]}

func snapshot() -> Dictionary:
 return _state.duplicate(true)
