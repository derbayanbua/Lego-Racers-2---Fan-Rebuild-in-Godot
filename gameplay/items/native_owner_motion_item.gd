extends "res://gameplay/items/native_radial_item.gd"
# [O] Numeric class1 ctor486b90/vtable533898, arm487730/update4878b0.
# Sourceproof own notes. Geometry/RNG/FX are omitted.
const PhysicsField = preload("res://gameplay/items/native_type1_field.gd")
const RAMP_TIME: float = 2.0 #533834
const HOLD_TIME: float = 6.0 #533838
const FADE_TIME: float = 3.0 #53383c
const MAX_RADIUS: float = 1.2999999523162842 #533840
const INITIAL_RADIUS: float = 0.4000000059604645 #533844

# [O] Loader486c60 handles; exact VAG paths PC-loader maps to AIF separately.
const AUDIO: Dictionary = {
 "4598":{"path":"Game Data/sounds/weapons/ncharge.vag","source_flags":0x1c0},
 "459c":{"path":"Game Data/sounds/common/looped/cavewind.vag","source_flags":0x5c0},
 "45a0":{"path":"Game Data/sounds/weapons/ndissap.vag","source_flags":0x1c0},
 "45a4":{"path":"Game Data/sounds/weapons/ndrop.vag","source_flags":0x1c0}}

# [O]4af8d0 extracts flags bit400 -> backend+24=4f0ed0 ->
# IDirectSoundBuffer::Play(flags=1): whole-buffer looping, not file loop metadata.
static func _audio(action: String, handle: String) -> Dictionary:
 return {"action":action,"handle":handle,"path":AUDIO[handle].path,"source_flags":AUDIO[handle].source_flags,"native_type":1,"loop_verified":true,"loop":(int(AUDIO[handle].source_flags) & 0x400) != 0}

func acquire(owner: String, position: Vector3) -> Dictionary:
 if owner.strip_edges().is_empty() or not position.is_finite() or not _state.is_empty():
  return _error("invalid_or_busy_acquire")
 _state = {"owner":owner,"origin":position,"native_type":1,"pool_state_184":2,"readiness_18c":5.0,"phase_188":0,"time_194":0.0,"radius_1a4":0.0,"rate_1a8":0.0,"follow_owner_4594":false,"released":false}
 return {"valid":true,"accepted":true,"state":snapshot(),"media_events":[]}

func arm(position: Vector3) -> Dictionary:
 if _state.is_empty() or _state.released or _state.pool_state_184 != 3 or not position.is_finite():
  return _error("cannot_arm")
 _state.pool_state_184 = 5
 _state.phase_188 = 1
 _state.follow_owner_4594 = true
 _state.origin = position+Vector3(0,2,0) #487795..7d3 initial center.
 _state.time_194 = 0.0
 _state.radius_1a4 = 0.0
 _state.rate_1a8 = _f32(INITIAL_RADIUS / RAMP_TIME)
 return {"valid":true,"accepted":true,"state":snapshot(),"flag_changes":{"clear":10},"media_events":[_audio("play","4598"),_audio("play","459c")]}

func step(source_delta: float, inputs: Dictionary) -> Dictionary:
 if _state.is_empty() or _state.released or not is_finite(source_delta) or source_delta < 0.0:
  return _error("inactive_or_invalid_source_update")
 if _state.pool_state_184 < 5:
  return _step_acquired(source_delta)
 # Explicit projection of0044a4f0(owner,0), byte+1 bit8; no input binding inferred.
 if typeof(inputs.get("fire_held")) != TYPE_BOOL:
  return _error("explicit_owner_control_bit_required")
 var physics_enabled: bool = inputs.has("owner_basis")
 if physics_enabled and (not inputs.owner_basis is Basis or not inputs.owner_basis.is_finite() or not inputs.get("origin") is Vector3 or not inputs.origin.is_finite() or not inputs.get("candidates") is Array):
  return _error("explicit_source_pose_and_candidates_required")
 var next: Dictionary = _state.duplicate(true)
 #48795c..7a08 owner follow runs BEFORE phase3 release clears4594 bit1.
 if physics_enabled and next.follow_owner_4594:
  next.origin = inputs.origin+inputs.owner_basis*Vector3(0,0,-3)
  if not next.origin.is_finite():
   return _error("source_field_center_overflow")
 var events: Array = []
 var media_events: Array = []
 var elapsed: float = next.time_194 + source_delta
 if not is_finite(_f32(elapsed)):
  return _error("source_type1_time_overflow")
 if next.phase_188 == 3:
  next.time_194 = _f32(elapsed)
  if elapsed > HOLD_TIME:
   events.append({"target":next.owner,"type":1,"value":0.0,"extra":{"tag":1,"source_value":15.0},"owner_callback":true})
   next.phase_188 = 5
   next.time_194 = 0.0
   next.rate_1a8 = _f32(next.radius_1a4 / FADE_TIME)
  # Source input check occurs after callback and may overwrite phase5 with4.
  if not inputs.fire_held:
   next.phase_188 = 4
   next.follow_owner_4594 = false #487b16
   media_events.append(_audio("play","45a4"))
 elif next.phase_188 == 4:
  next.time_194 = _f32(elapsed)
  if next.radius_1a4 < MAX_RADIUS:
   next.radius_1a4 = minf(_f32(next.radius_1a4 + source_delta * next.rate_1a8),MAX_RADIUS)
  if elapsed > HOLD_TIME:
   next.phase_188 = 5
   next.time_194 = 0.0
   next.rate_1a8 = _f32(next.radius_1a4 / FADE_TIME)
 elif next.phase_188 == 5:
  if next.time_194 == 0.0:
   media_events.append(_audio("play","45a0"))
  next.time_194 = _f32(elapsed)
  next.radius_1a4 = _f32(next.radius_1a4 - source_delta * next.rate_1a8)
  if elapsed > FADE_TIME:
   next.pool_state_184 = 0
   next.released = true
   media_events.append(_audio("stop","459c"))
 else:
  next.phase_188 = 2
  next.time_194 = _f32(elapsed)
  next.radius_1a4 = _f32(next.radius_1a4 + source_delta * next.rate_1a8)
  if elapsed > RAMP_TIME:
   next.phase_188 = 3
   next.time_194 = 0.0
 if not is_finite(next.radius_1a4) or not is_finite(next.rate_1a8):
  return _error("source_type1_radius_overflow")
 # [O] Common block487c53..89 runs even after release487c01 this tick.
 # Source Slot1c stores f32 and clamps0..4; slot18 volume remains unmapped.
 var pitch_event: Dictionary = _audio("set_pitch","459c")
 pitch_event.rate_multiplier = clampf(_f32(next.radius_1a4 / MAX_RADIUS * 1.5 + 0.5),0.0,4.0)
 media_events.append(pitch_event)
 var gain_event: Dictionary = _audio("set_gain","459c")
 gain_event.first_gain = clampf(_f32((next.radius_1a4 / MAX_RADIUS + 1.0) * 0.5),0.0,1.0)
 gain_event.second_gain = gain_event.first_gain
 media_events.append(gain_event)
 if physics_enabled and next.pool_state_184 >= 5 and not next.released:
  var field: Dictionary = PhysicsField.project(next.owner,next.origin,inputs.candidates)
  if not field.valid:
   return _error(field.error)
  events.append_array(field.events)
 _state = next
 return {"valid":true,"accepted":true,"events":events,"media_events":media_events,"released":next.released,"state":snapshot(),"time_basis":"source_update_argument_units_unknown","constraints":["explicit_rebuild_owner_control_bit","geometry_orientation_particles_RNG_omitted","source_audio_spatial_processing_unmapped","not_float80_parity_verified"]}

func release() -> Dictionary:
 if _state.is_empty() or _state.released:
  return {"valid":true,"released":false}
 _state.pool_state_184 = 0
 _state.released = true
 return {"valid":true,"released":true,"flag_changes":[{"set":8},{"set":2},{"set":4}],"media_events":[_audio("stop","459c")]}

func snapshot() -> Dictionary:
 return _state.duplicate(true)
