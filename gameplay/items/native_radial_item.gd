extends RefCounted
# [O] Native numeric pool type6: ctor0048e4f0/vtable00533ed8/update0048f1d0.
# Evidence own notes and vehicle-parameters.c:926+.
# This is the reached state2/3/4 radial lifecycle. Motion/FX/audio/input polling
# remain supplied/omitted. Source update units and00579140 producer are unknown.
const GROWTH_STEP: float = 0.004999999888241291
const FADE_FACTOR: float = 0.9800000190734863
const FALLOFF: float = 0.019999999552965164
var _state: Dictionary = {}
var _latches: Dictionary = {}
var _slots: Array = []

const RADIAL_AUDIO: Dictionary = {
 "24c":{"path":"Game Data/sounds/weapons/tbfire.vag","source_flags":0x1c0},
 "250":{"path":"Game Data/sounds/weapons/tbdrop.vag","source_flags":0x1c0},
 "254":{"path":"Game Data/sounds/weapons/loops/tbcharge.vag","source_flags":0x5c0}}
# [O]4af8d0 bit400 -> backend+24=4f0ed0 -> DirectSound Play flag1.
# This loops the complete PCM buffer; no source-file loop points are inferred.
static func _radial_audio(action: String, handle: String) -> Dictionary:
 return {"action":action,"handle":handle,"path":RADIAL_AUDIO[handle].path,"source_flags":RADIAL_AUDIO[handle].source_flags,"native_type":6,"loop_verified":true,"loop":(int(RADIAL_AUDIO[handle].source_flags) & 0x400) != 0}

func acquire(owner: String, position: Vector3) -> Dictionary:
 if owner.strip_edges().is_empty() or not position.is_finite() or not _state.is_empty():
  return _error("invalid_or_busy_acquire")
 _state = {"owner":owner,"origin":position,"native_type":6,"pool_state_184":2,"readiness_18c":5.0,"phase_1b0":0,"input_1b4":0,"time_19c":0.0,"radius_1a0":2.0,"growth_1a8":0.0,"scalar_1ac":0.0,"released":false}
 return {"valid":true,"accepted":true,"flag_changes":{"clear":4},"state":snapshot()}

func arm(position: Vector3) -> Dictionary:
 if _state.is_empty() or _state.released or _state.phase_1b0 != 0 or _state.pool_state_184 != 3 or not position.is_finite():
  return _error("cannot_arm")
 _state.origin = position
 _state.phase_1b0 = 2
 _state.input_1b4 = 2
 _state.time_19c = 0.0
 _state.growth_1a8 = _f32(1.2)
 _state.scalar_1ac = 0.0
 _state.pool_state_184 = 5 # [O]0048f0d3
 _latches.clear()
 _slots.clear()
 return {"valid":true,"accepted":true,"flag_changes":{"clear":8},"state":snapshot(),"media_events":[_radial_audio("play","254")]}

func step(source_delta: float, inputs: Dictionary) -> Dictionary:
 if _state.is_empty() or _state.released:
  return _error("inactive_native_item")
 if _state.phase_1b0 == 0:
  return _step_acquired(source_delta)
 if not is_finite(source_delta) or source_delta < 0.0 or not _inputs_valid(inputs):
  return _error("explicit_source_inputs_and_nearest_even_mode_required")
 var ids: Array = []
 for candidate: Variant in inputs.candidates:
  ids.append(null if candidate == null else candidate.id)
 if not _slots.is_empty() and ids != _slots:
  return _error("manager_slot_order_changed")
 var next: Dictionary = _state.duplicate(true)
 var latches: Dictionary = _latches.duplicate(true)
 var events: Array = []
 var media_events: Array = []
 var flags: Array = []
 # Caller supplies owner position. Source copies it only in the phase2
 # follow branch; dropped/background centers retain their previous position.
 if next.input_1b4 == 2 and not inputs.fire_held:
  if next.time_19c >= 1.0:
   media_events.append(_radial_audio("play","250"))
  next.input_1b4 = 0 if next.time_19c < 1.0 else 1
 # [O]48f41a tests input1b4==1 before owner-position copy48f427..4aa.
 # Release is evaluated first, so the first drop tick already keeps last center.
 if next.phase_1b0 == 2 and next.input_1b4 != 1:
  next.origin = inputs.origin
 next.time_19c = _f32(next.time_19c + source_delta)
 if not is_finite(next.time_19c):
  return _error("source_time_overflow")
 if next.phase_1b0 == 2:
  if next.input_1b4 == 1:
   var dispatched: Dictionary = _dispatch(next,inputs.candidates,latches,inputs.rounding_mode)
   if not dispatched.valid:
    return dispatched
   events.append_array(dispatched.events)
  # [O]48f5aa..5f0: Slot18 two equal arguments on charge handle.
  var gain_event: Dictionary = _radial_audio("set_gain","254")
  gain_event.first_gain = _f32(next.time_19c * 0.25 + 0.5) if next.time_19c < 2.0 else 1.0
  gain_event.second_gain = gain_event.first_gain
  media_events.append(gain_event)
  # [O]48f5f3..656: charge thenfire handle1c, prior to state2 return.
  var pitch: float = _f32(next.time_19c * 0.125 + 0.5) if next.time_19c < 4.0 else 1.0
  for handle: String in ["254","24c"]:
   var pitch_event: Dictionary = _radial_audio("set_pitch",handle)
   pitch_event.rate_multiplier = pitch
   media_events.append(pitch_event)
  if next.scalar_1ac < 1.0:
   next.scalar_1ac = _f32(1.0 / (inputs.frame_scale_579140 + inputs.frame_scale_579140) + next.scalar_1ac)
  if next.scalar_1ac > 1.0:
   next.scalar_1ac = 1.0
  next.radius_1a0 = _f32(next.radius_1a0 + GROWTH_STEP)
  if next.time_19c >= 4.5 or not events.is_empty():
   next.phase_1b0 = 3
   next.time_19c = 4.5
  # Source returns immediately from the state2 branch even after setting state3.
 else:
  if next.phase_1b0 == 3:
   media_events.append(_radial_audio("play","24c"))
   media_events.append(_radial_audio("stop","254"))
   if next.input_1b4 == 2:
    events.append({"target":next.owner,"type":6,"value":255.0,"extra":0,"owner_callback":true})
   next.pool_state_184 = 4
   next.phase_1b0 = 4
  next.radius_1a0 = _f32(next.radius_1a0 + next.growth_1a8)
  next.growth_1a8 = _f32(next.growth_1a8 * FADE_FACTOR)
  if next.radius_1a0 > 50.0:
   # Source calls+60 but still dispatches this update using phase0 afterward.
   next.phase_1b0 = 0
   next.pool_state_184 = 0
   next.released = true
   flags.append({"set":8})
   flags.append({"set":4})
  # FST keeps x87 falloff until multiply; use unrounded expression for callback,
  # but store scalar1ac as f32, matching0048f3e7 then0048f3ed.
  var falloff: float = 1.0 - next.radius_1a0 * FALLOFF
  next.scalar_1ac = _f32(falloff)
  var dispatched: Dictionary = _dispatch(next,inputs.candidates,latches,inputs.rounding_mode,falloff)
  if not dispatched.valid:
   return dispatched
  events.append_array(dispatched.events)
 _state = next
 _latches = latches
 _slots = ids
 return {"valid":true,"accepted":true,"events":events,"media_events":media_events,"released":next.released,"flag_changes":flags,"state":snapshot(),"time_basis":"source_update_argument_units_unknown","constraints":["supplied_motion_origin","supplied_frame_scale_579140","supplied_x87_rounding_mode","FX_source_audio_modulation_owner_update_omitted","not_float80_parity_verified"]}

func release() -> Dictionary:
 if _state.is_empty() or _state.released:
  return {"valid":true,"released":false}
 _state.phase_1b0 = 0
 _state.pool_state_184 = 0
 _state.released = true
 return {"valid":true,"released":true,"flag_changes":[{"set":8},{"set":4}]}

func reset() -> void:
 _state.clear()
 _latches.clear()
 _slots.clear()

func snapshot() -> Dictionary:
 var result: Dictionary = _state.duplicate(true)
 result.latches = _latches.duplicate(true)
 result.manager_slots = _slots.duplicate(true)
 return result

# Explicit supplied x87 RC=nearest/even only. Other/unknown modes fail closed.
static func round_callback(value: float, mode: String) -> Dictionary:
 if mode != "nearest_even" or not is_finite(value) or value < -2147483648.0 or value > 2147483647.0:
  return _error("unsupported_or_overflowing_fistp")
 var lower: float = floor(value)
 var fraction: float = value - lower
 var integer: int = int(lower)
 if fraction > 0.5 or (fraction == 0.5 and (integer & 1) != 0):
  integer += 1
 return {"valid":true,"value":integer}

static func _dispatch(state: Dictionary, candidates: Array, latches: Dictionary, mode: String, unrounded_scalar: Variant = null) -> Dictionary:
 var scalar: float = state.scalar_1ac if unrounded_scalar == null else float(unrounded_scalar)
 var rounded: Dictionary = round_callback(_f32(scalar * 255.0),mode)
 if not rounded.valid:
  return rounded
 var events: Array = []
 for slot: int in range(candidates.size()):
  var target: Variant = candidates[slot]
  if target == null or target.id == state.owner or latches.has(slot):
   continue
  if state.origin.distance_to(target.position) <= state.radius_1a0:
   latches[slot] = 1
   events.append({"slot":slot,"target":target.id,"type":6,"value":float(rounded.value * (2 if state.phase_1b0 < 3 else 1)),"extra":0,"owner_callback":false})
 return {"valid":true,"events":events}

static func _inputs_valid(inputs: Dictionary) -> bool:
 if typeof(inputs.get("fire_held")) != TYPE_BOOL or inputs.get("rounding_mode") != "nearest_even" or not inputs.get("origin") is Vector3 or not inputs.origin.is_finite() or not inputs.get("candidates") is Array:
  return false
 var scale: Variant = inputs.get("frame_scale_579140")
 if (typeof(scale) != TYPE_INT and typeof(scale) != TYPE_FLOAT) or not is_finite(float(scale)) or scale <= 0.0 or not is_finite(float(scale) + float(scale)):
  return false
 var ids: Dictionary = {}
 for target: Variant in inputs.candidates:
  if target == null:
   continue
  if not target is Dictionary or typeof(target.get("id")) != TYPE_STRING or target.id.strip_edges().is_empty() or ids.has(target.id) or not target.get("position") is Vector3 or not target.position.is_finite():
   return false
  ids[target.id] = true
 return true

static func _f32(value: float) -> float:
 return PackedFloat32Array([value])[0]

static func _error(reason: String) -> Dictionary:
 return {"valid":false,"accepted":false,"reason":reason}

# Transactional staging for the productive ownership wrapper; copy has no pool.
func copy_runtime() -> RefCounted:
 var clone: RefCounted = get_script().new()
 clone._state = _state.duplicate(true)
 clone._latches = _latches.duplicate(true)
 clone._slots = _slots.duplicate(true)
 return clone


# [O] Manager fire-command0048ffb0 branch00490059..88. A request while
# acquired2 only calls004814f0 to ready3; it does NOT fall through to arm.
# Queueupdate0048ff80 is not this fire-dispatch handler.
# Evidence: own notes.
func request_fire(position: Vector3) -> Dictionary:
 if _state.is_empty() or _state.released or not position.is_finite():
  return _error("no_owned_native_item")
 if _state.pool_state_184 == 2:
  _state.pool_state_184 = 3
  return {"valid":true,"accepted":true,"ready_only":true,"armed":false,"state":snapshot()}
 if _state.pool_state_184 == 3:
  var result: Dictionary = arm(position)
  result.armed = result.get("accepted",false)
  result.ready_only = false
  return result
 return {"valid":true,"accepted":false,"ready_only":false,"armed":false,"reason":"manager_state_not_fireable"}

func _step_acquired(source_delta: float) -> Dictionary:
 if not is_finite(source_delta) or source_delta < 0.0:
  return _error("invalid_source_readiness_delta")
 if _state.pool_state_184 == 2:
  # [O]00533498 initializes5.0; x87 FST retains unrounded subtraction for<=0
  # comparison. No clamp at zero; negative timer survives readiness transition.
  var remaining: float = _state.readiness_18c - source_delta
  var stored: float = _f32(remaining)
  if not is_finite(stored):
   return _error("source_readiness_overflow")
  _state.readiness_18c = stored
  if remaining <= 0.0:
   _state.pool_state_184 = 3
 return {"valid":true,"accepted":true,"events":[],"released":false,"state":snapshot(),"time_basis":"source_update_argument_units_unknown"}
