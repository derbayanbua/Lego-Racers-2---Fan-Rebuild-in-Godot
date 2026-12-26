extends RefCounted

# [O] 0048f710: inclusive radius, owner exclusion, one callback per manager slot,
# callback type 6 and doubled value below state 3.
# Raw evidence: work/binary/hit-consumer.c:21-37; executable JS counterpart:
# tools/reference/radius_dispatch.mjs. SQRT(dx*dx+dy*dy+dz*dz) <= radius;
# Vector3.distance_to implements that Euclidean comparison (not squared radius).
# [D] This entire acquisition/fire bridge is a REBUILD FIXTURE. Numeric pool type
# 6 is NOT identified as this native weapon. Radius/value, initial
# actor state and synchronous release are explicit fixture choices, not original
# ranges, damage scaling, weapon timing, pickup geometry or Sandy placement.
const RaceStandings = preload("res://gameplay/race/source_race_standings.gd")
const SourceOwnerControls = preload("res://gameplay/items/source_owner_controls.gd")
const SourceItemRng = preload("res://gameplay/items/source_item_rng.gd")
const WeightPolicy = preload("res://gameplay/items/item_weight_policy.gd")
var _rng: Dictionary = {"configured":false}
const CarDamageProfile = preload("res://vehicles/source_car_damage_profile.gd")
const OwnerMotion = preload("res://gameplay/items/native_owner_motion_item.gd")
const Broadcast = preload("res://gameplay/items/native_broadcast_item.gd")
const Native = preload("res://gameplay/items/native_radial_item.gd")
var _natives: Dictionary = {} # Source hand lookup excludes state4.
var _instances: Dictionary = {} # Token -> actual persistent kernel/owner/claim.
const Receiver = preload("res://gameplay/items/player_hit_receiver.gd")
const Pool = preload("res://gameplay/items/shared_item_pool.gd")
var _fixture_configured: bool = false
var _pool: RefCounted = Pool.new([{"type":1,"state":0},{"type":1,"state":0},{"type":2,"state":0},{"type":2,"state":0},{"type":6,"state":0},{"type":6,"state":0},{"type":6,"state":0},{"type":6,"state":0}])
var _actors: Dictionary = {}
var _order: Array = []
var _events: Array = []
var _media_events: Array = []
var _car_feedback_events: Array = []
var _car_feedback_sequence: int = 0
# Original audio instances belong to pooled objects, not a transient owner claim.
var _source_audio_rates: Dictionary = {}
var _source_audio_gains: Dictionary = {}
var _radius: float = 0.0
var _value: float = 0.0
var _source_state: int = 3
var _closed: bool = false

func configure_fixture(radius: float, callback_value: float, source_state: int = 3) -> Dictionary:
 if _closed or not is_finite(radius) or radius < 0.0 or not is_finite(callback_value) or callback_value < 0.0 or source_state < 0:
  return _reject("invalid_fixture_parameters", false)
 if _pool.snapshot().claim_count != 0:
  return _reject("active_claim", false)
 _fixture_configured = true
 _radius = radius
 _value = callback_value
 _source_state = source_state
 return {"valid":true,"accepted":true}

func register_actor(owner: String, position: Vector3) -> Dictionary:
 if _closed or owner.strip_edges().is_empty() or _actors.has(owner) or not position.is_finite():
  return _reject("invalid_or_duplicate_actor", false)
 _actors[owner] = {"position":position,"callback_count":0,"last_callback":{}}
 _order.append(owner)
 return {"valid":true,"accepted":true}

func configure_actor_receiver(owner: String, state: Dictionary) -> Dictionary:
 if _closed or not _actors.has(owner) or not Receiver.validate(state) or _pool.snapshot().claim_count != 0:
  return _reject("invalid_or_busy_receiver", false)
 _actors[owner].receiver_state = state.duplicate(true)
 _actors[owner].initial_receiver_state = state.duplicate(true)
 return {"valid":true,"accepted":true}

# Optional source packet projection. Packet contents and numeric owner kind are
# explicit caller inputs; no original keyboard enum/AI producer is inferred.
func configure_actor_source_controls(owner: String, state: Dictionary) -> Dictionary:
 var resolved: Dictionary = SourceOwnerControls.resolve(state)
 if _closed or not _actors.has(owner) or not resolved.valid or _pool.snapshot().claim_count != 0:
  return _reject("invalid_or_busy_source_controls",false)
 _actors[owner].source_controls = state.duplicate(true)
 _actors[owner].initial_source_controls = state.duplicate(true)
 # [D] Explicit host profile baseline for source processed input banks.
 _actors[owner].source_processed_primary = 0
 _actors[owner].source_processed_alternate = 0
 resolved.accepted = true
 return resolved

# Explicit caller packet sampling; event dispatch remains with the host consumer.
# Held-only set_actor_source_controls stays compatible and does not consume edges.
func advance_actor_source_controls(owner: String, primary: Variant, alternate: Variant) -> Dictionary:
 if _closed or not _actors.has(owner) or not _actors[owner].has("source_controls"):
  return _reject("source_controls_required",false)
 var actor: Dictionary = _actors[owner]
 var result: Dictionary = SourceOwnerControls.packet_step(actor.source_controls,primary,alternate,actor.source_processed_primary,actor.source_processed_alternate)
 if not result.valid:
  return result
 actor.source_controls = result.state.duplicate(true)
 actor.source_processed_primary = result.processed_primary_b4
 actor.source_processed_alternate = result.processed_alternate_c8
 result.accepted = true
 return result

func set_actor_source_controls(owner: String, primary: Variant, alternate: Variant) -> Dictionary:
 if _closed or not _actors.has(owner) or not _actors[owner].has("source_controls"):
  return _reject("source_controls_not_configured",false)
 var next: Dictionary = _actors[owner].source_controls.duplicate(true)
 next.primary_b0 = primary
 next.alternate_c4 = alternate
 var resolved: Dictionary = SourceOwnerControls.resolve(next)
 if not resolved.valid:
  return resolved
 _actors[owner].source_controls = next
 resolved.accepted = true
 return resolved

# Explicit source pose projection opts Native1 into its body-physics field hook.
# Basis/XYZ units come from the host Rebuild mapping, not original axis parity.
func set_actor_source_pose(owner: String, position: Vector3, basis: Basis) -> Dictionary:
 if _closed or not _actors.has(owner) or not position.is_finite() or not basis.is_finite():
  return _reject("invalid_source_actor_pose",false)
 _actors[owner].position = position
 _actors[owner].source_basis = basis
 return {"valid":true,"accepted":true}

func set_actor_position(owner: String, position: Vector3) -> Dictionary:
 if _closed or not _actors.has(owner) or not position.is_finite():
  return _reject("invalid_actor_position", false)
 _actors[owner].position = position
 return {"valid":true,"accepted":true}

func pickup(owner: String) -> Dictionary:
 if _closed or not _fixture_configured or not _actors.has(owner):
  return _reject("unknown_or_closed_owner", false)
 # [D] Deterministic fixture draw; no RNG/distribution or original pickup claim.
 var result: Dictionary = _pool.claim(owner,3,null,null,null,75.0)
 if result.get("accepted",false):
  _events.append({"kind":"pickup","owner":owner,"token":result.claim.token,"fixture":true})
 return result

func fire(owner: String) -> Dictionary:
 if _natives.has(owner):
  return _reject("native_item_requires_source_tick")
 if _closed or not _fixture_configured or not _actors.has(owner):
  return _reject("unknown_or_closed_owner", false)
 var lookup: Dictionary = _pool.get_claim(owner)
 if lookup.claim == null:
  return _reject("no_item")
 var origin: Vector3 = _actors[owner].position
 var hits: Array = []
 # Slots are visited once per synchronous activation, implementing the source latch.
 # No await/callback permits owner/pool mutation during the commit.
 var value: float = _value * 2.0 if _source_state < 3 else _value
 if not is_finite(value):
  return _reject("callback_overflow", false)
 var updates: Dictionary = {}
 for index: int in range(_order.size()):
  var target: String = _order[index]
  if target == owner or origin.distance_to(_actors[target].position) > _radius:
   continue
  # Observable state is receipt of the source-backed type-6 callback only.
  # No original damage scaling, vehicle effect or native item identity is assigned.
  var callback: Dictionary = {"slot":index,"target":target,"type":6,"value":value,"extra":0}
  if _actors[target].has("receiver_state"):
   var projected: Dictionary = Receiver.project(_actors[target].receiver_state,6,value)
   if not projected.get("valid",false):
    return _reject("invalid_receiver_projection", false)
   callback.receiver_result = projected
  updates[target] = {"callback":callback}
  hits.append(callback.duplicate(true))
 var released: Dictionary = _pool.release(owner,lookup.claim.token)
 if not released.get("released",false):
  return _reject("claim_release_failed", false)
 for target: String in updates:
  if updates[target].callback.has("receiver_result"):
   _actors[target].receiver_state = updates[target].callback.receiver_result.state.duplicate(true)
   _queue_car_feedback(target,updates[target].callback.receiver_result)
  _actors[target].callback_count += 1
  _actors[target].last_callback = updates[target].callback.duplicate(true)
 var event: Dictionary = {"kind":"fire","owner":owner,"hits":hits,"released":true,"fixture":true}
 _events.append(event.duplicate(true))
 return {"valid":true,"accepted":true,"released":true,"hits":hits,"feedback":"Rebuild fixture: %d callback(s)" % hits.size()}

func release(owner: String) -> Dictionary:
 if _preferred_instance(owner) >= 0:
  return _release_native(owner)
 if _closed or not _actors.has(owner):
  return _reject("unknown_or_closed_owner", false)
 var lookup: Dictionary = _pool.get_claim(owner)
 if lookup.claim == null:
  return {"valid":true,"released":false,"reason":"no_item"}
 var result: Dictionary = _pool.release(owner,lookup.claim.token)
 if result.get("released",false):
  _events.append({"kind":"release","owner":owner,"fixture":true})
 return result

func drain_events() -> Array:
 var result: Array = _events.duplicate(true)
 _events.clear()
 return result

# [O] Shared Car sound resources/init/play: own notes.
# Actor namespace is distinct from weapon pool handles; no source spatial parity.
func drain_car_feedback_events() -> Array:
 var result: Array = _car_feedback_events.duplicate(true)
 _car_feedback_events.clear()
 return result

func _queue_car_feedback(owner: String, projection: Dictionary) -> void:
 if projection.get("damage_projection",{}).get("terminal",false):
  _queue_car_feedback_play(owner,"car+28c","Game Data\\sounds\\front end\\delete.vag","00444572")
 for event: Dictionary in projection.get("part_completion_events",[]):
  if event.get("callback","") == "004447d0/car+284/vcall34":
   _queue_car_feedback_play(owner,"car+284","Game Data\\sounds\\front end\\newbrick.vag","004447d0")

func _queue_car_feedback_play(owner: String, handle: String, path: String, trigger: String) -> void:
 _car_feedback_sequence += 1
 var gain: float = PackedFloat32Array([0.9])[0]
 _car_feedback_events.append({"action":"play","owner":owner,"handle":handle,"path":path,"first_gain":gain,"second_gain":gain,"rate_multiplier":1.0,"flags":0x180,"loop_verified":true,"loop":false,"source_trigger":trigger,"sequence":_car_feedback_sequence})

func drain_media_events() -> Array:
 var result: Array = _media_events.duplicate(true)
 _media_events.clear()
 return result

func _queue_media(owner: String, result: Dictionary, instance_token: int = -1, pool_index: int = -1) -> void:
 var claim: Dictionary = _pool.get_claim(owner)
 var token: int = instance_token if instance_token >= 0 else (claim.claim.token if claim.claim != null else -1)
 var slot: int = pool_index if pool_index >= 0 else (claim.claim.pool_index if claim.claim != null else -1)
 for source_event: Dictionary in result.get("media_events",[]):
  var event: Dictionary = source_event.duplicate(true)
  var key: String = "%d:%s" % [slot,str(event.handle)]
  if event.action == "set_pitch":
   _source_audio_rates[key] = event.rate_multiplier
  if event.action == "set_gain":
   _source_audio_gains[key] = {"first_gain":event.first_gain,"second_gain":event.second_gain}
  var gains: Dictionary = _source_audio_gains.get(key,{"first_gain":1.0,"second_gain":1.0})
  event.first_gain = gains.first_gain
  event.second_gain = gains.second_gain
  event.rate_multiplier = _source_audio_rates.get(key,1.0) # Loader config Slot1c(1).
  event.owner = owner
  event.pool_index = slot
  event.instance_token = token
  _media_events.append(event)

func cleanup(reason: String = "reset") -> Dictionary:
 # Host teardown, not a fabricated native Cancel/Stop call. Preserve queue ordering.
 for actor_owner: String in _actors:
  _car_feedback_events.append({"action":"stop_owner","owner":actor_owner,"host_teardown":true,"reason":reason})
 for token: int in _instances:
  var instance: Dictionary = _instances[token]
  _queue_media(instance.owner,instance.kernel.release(),token,instance.claim.pool_index)
  instance.kernel.reset()
 _instances.clear()
 _natives.clear()
 _source_audio_gains.clear()
 _source_audio_rates.clear() # Explicit Rebuild reset reloads baseline audio state.
 var released: Dictionary = _pool.clear_claims()
 for owner: String in _actors:
  if _actors[owner].has("initial_receiver_state"):
   _actors[owner].receiver_state = _actors[owner].initial_receiver_state.duplicate(true)
  if _actors[owner].has("initial_source_controls"):
   _actors[owner].source_controls = _actors[owner].initial_source_controls.duplicate(true) # Host reset baseline.
   _actors[owner].source_processed_primary = 0
   _actors[owner].source_processed_alternate = 0
  _actors[owner].callback_count = 0
  _actors[owner].last_callback = {}
 _events.clear()
 _closed = _closed or reason == "menu" or reason == "exit"
 return {"valid":true,"released_count":released.released_count,"reason":reason,"closed":_closed}

func snapshot() -> Dictionary:
 var native_states: Dictionary = {}
 var hands: Dictionary = {}
 var instances: Dictionary = {}
 for token: int in _instances:
  var instance: Dictionary = _instances[token]
  var state: Dictionary = instance.kernel.snapshot()
  state.owner = instance.owner
  state.instance_token = token
  state.pool_index = instance.claim.pool_index
  state.hand_eligible = state.pool_state_184 != 4
  instances[token] = state
  if not native_states.has(instance.owner):
   native_states[instance.owner] = state.duplicate(true)
  if state.hand_eligible:
   hands[instance.owner] = state.duplicate(true)
 for owner: String in hands:
  native_states[owner] = hands[owner].duplicate(true)
 return {"rng":_rng.duplicate(true),"native":native_states.get("local-preview",{}).duplicate(true),"natives":native_states,"hands":hands,"instances":instances,"actors":_actors.duplicate(true),"pool":_pool.snapshot(),"events":_events.duplicate(true),"closed":_closed,"fixture":true,"original_effect_mapping_verified":false}

static func _reject(reason: String, valid: bool = true) -> Dictionary:
 return {"valid":valid,"accepted":false,"reason":reason}

# Caller explicitly supplies the source update argument; no wall-clock conversion.
# All receiver changes commit together, preserving the shared fire ownership API.
func advance_source_tick(source_delta: float) -> Dictionary:
 if _closed or not is_finite(source_delta) or source_delta < 0.0:
  return _reject("invalid_source_tick", false)
 var updates: Dictionary = {}
 for owner: String in _actors:
  if not _actors[owner].has("receiver_state"):
   continue
  var step: Dictionary = Receiver.source_step(_actors[owner].receiver_state,source_delta)
  if not step.get("valid",false):
   return _reject("invalid_source_tick_projection", false)
  updates[owner] = step
 for owner: String in updates:
  _actors[owner].receiver_state = updates[owner].state.duplicate(true)
  _queue_car_feedback(owner,updates[owner])
 return {"valid":true,"accepted":true,"updates":updates,"time_basis":"source_update_argument_units_unknown"}

func pickup_native(owner: String, native_type: int = 6) -> Dictionary:
 if _closed or not _actors.has(owner) or _natives.has(owner) or native_type not in [1,2,6]:
  return _reject("invalid_or_busy_native_owner", false)
 var candidate: RefCounted = OwnerMotion.new() if native_type == 1 else (Broadcast.new() if native_type == 2 else Native.new())
 var acquired: Dictionary = candidate.acquire(owner,_actors[owner].position)
 if not acquired.valid:
  return acquired
 # Same numeric type6 shared pool. No second ownership registry.
 var claim: Dictionary = _pool.claim_specific_type(owner,native_type)
 if not claim.get("accepted",false):
  return claim
 _natives[owner] = candidate
 _instances[claim.claim.token] = {"owner":owner,"kernel":candidate,"claim":claim.claim.duplicate(true)}
 _queue_media(owner,acquired)
 _events.append({"kind":"native_pickup","owner":owner,"token":claim.claim.token})
 return claim

# [O]00490290 allocation order/counts. Types8/9 exist in the physical source
# pool but004905a0 selects only1..7. Never remove unsupported free candidates.
static func _complete_source_pool() -> Array:
 var entries: Array = []
 for group: Array in [[1,2],[2,2],[6,4],[4,2],[5,8],[3,4],[7,4],[8,8],[9,8]]:
  for index: int in range(group[1]):
   entries.append({"type":group[0],"state":0})
 return entries

# Explicit original selector inputs, not original PRNG/placement integration.
# One synchronous preview+commit; unsupported selected classes fail without reroll.
# Host configuration of an isolated stream; cleanup deliberately preserves it.
func configure_source_item_rng(seed: Variant, enabled: bool = true) -> Dictionary:
 if _closed or not SourceItemRng.step(seed,enabled).valid:
  return _reject("invalid_rng_configuration",false)
 _rng = {"configured":true,"seed":seed,"state":seed,"draw_count":0,"enabled":enabled,"seed_provenance":"explicit_rebuild","isolated_stream":true,"original_global_order_verified":false}
 return {"valid":true,"accepted":true}

# Actual source rank/count consumer over a caller-explicit registered race roster.
# Fixture targets are not implicitly race participants; no AI roster is fabricated.
func pickup_native_ranked(owner: String, mode: Variant, participants: Variant) -> Dictionary:
 if _closed or not _actors.has(owner) or _natives.has(owner) or _pool.get_claim(owner).claim != null:
  return _reject("invalid_or_busy_native_owner",false)
 if not _actors[owner].has("source_controls") or not SourceOwnerControls.resolve(_actors[owner].source_controls).valid:
  return _reject("source_owner_kind_required",false)
 var ranked: Dictionary = RaceStandings.project(participants)
 if not ranked.valid or not ranked.ranks.has(owner):
  return _reject("invalid_source_race_roster",false)
 for participant: Dictionary in ranked.participants:
  if not _actors.has(participant.owner):
   return _reject("unknown_source_race_participant",false)
 var input_kind: int = _actors[owner].source_controls.player_kind_68
 var result: Dictionary = pickup_native_sampled(owner,mode,ranked.count,ranked.ranks[owner],input_kind)
 result.source_rank = ranked.ranks[owner]
 result.source_count = ranked.count
 result.source_input_kind_68 = input_kind
 result.source_roster = ranked.participants.duplicate(true)
 result.source_roster_binding = "explicit_registered_partial_roster"
 return result

func pickup_native_sampled(owner: String, mode: Variant, count: Variant, rank: Variant, input_type: Variant) -> Dictionary:
 # 004900d0: busy hand lookup returns before 004905a0 / any RNG read.
 # Shared pool hand is authoritative, including synchronous fixture claims.
 # Detached state4 background claims are intentionally absent from get_claim.
 if _closed or not _actors.has(owner) or _natives.has(owner) or _pool.get_claim(owner).claim != null:
  return _reject("invalid_or_busy_native_owner",false)
 if not _rng.configured:
  return _reject("rng_not_configured",false)
 # Out-of-domain table reads have no source-backed semantics; reject pre-draw.
 if not WeightPolicy.weights(mode,count,rank,input_type).valid:
  return _reject("invalid_source_selection_inputs",false)
 var sample: Dictionary = SourceItemRng.step(_rng.state,_rng.enabled)
 _rng.state = sample.state
 _rng.draw_count += 1 # One manager request, even disabled / unsupported / exhausted.
 var result: Dictionary = pickup_native_weighted(owner,mode,count,rank,input_type,sample.draw)
 result.draw = sample.draw
 result.rng_advanced = sample.advanced
 result.source_rng_algorithm_verified = true
 result.original_rng_verified = false # Original seed and shared consumer ordering unresolved.
 return result

func pickup_native_weighted(owner: String, mode: Variant, count: Variant, rank: Variant, input_type: Variant, draw: Variant) -> Dictionary:
 var result: Dictionary = {"valid":true,"accepted":false,"reason":"","selected_type":null,"source_pool_index":null,"selection_checks":0,"source_weights":[],"original_rng_verified":false,"claim":null}
 if _closed or not _actors.has(owner) or _natives.has(owner):
  result.valid = false
  result.reason = "invalid_or_busy_native_owner"
  return result
 var choice: Dictionary = _pool.preview_weighted_source(owner,mode,count,rank,input_type,draw,_complete_source_pool())
 if not choice.valid:
  result.valid = false
  result.reason = "invalid_source_selection_inputs"
  result.error = choice.get("error","")
  return result
 result.selected_type = choice.selected_type
 result.source_pool_index = choice.selected_index
 result.selection_checks = choice.checks
 result.source_weights = choice.weights.duplicate()
 if not choice.accepted:
  result.reason = choice.reason
  return result
 if choice.selected_type not in [1,2,6]:
  result.reason = "unsupported_native_class"
  return result
 var acquired: Dictionary = pickup_native(owner,choice.selected_type)
 result.valid = acquired.get("valid",false)
 result.accepted = acquired.get("accepted",false)
 result.reason = "source_weighted_native_acquire" if result.accepted else acquired.get("reason","native_acquire_failed")
 result.claim = acquired.get("claim")
 return result

func fire_native(owner: String) -> Dictionary:
 if _closed or not _natives.has(owner) or not _actors.has(owner):
  return _reject("no_owned_native_item")
 var result: Dictionary = _natives[owner].request_fire(_actors[owner].position)
 if result.get("accepted",false):
  _queue_media(owner,result)
  _events.append({"kind":"native_arm" if result.get("armed",false) else "native_ready","owner":owner})
 return result

# Compatibility advances one instance: held first, otherwise oldest background.
# New frame callers iterate snapshot.instances and tick each token exactly once.
func advance_native_tick(owner: String, source_delta: float, fire_held: bool, frame_scale: float, rounding_mode: String) -> Dictionary:
 var token: int = _preferred_instance(owner)
 if token < 0:
  return _reject("no_owned_native_item")
 return advance_native_instance_tick(token,source_delta,fire_held,frame_scale,rounding_mode)

func _preferred_instance(owner: String) -> int:
 for token: int in _instances:
  if _instances[token].owner == owner and _natives.get(owner) == _instances[token].kernel:
   return token
 for token: int in _instances:
  if _instances[token].owner == owner:
   return token
 return -1

func advance_native_instance_tick(token: int, source_delta: float, fire_held: bool, frame_scale: float, rounding_mode: String) -> Dictionary:
 if _closed or not _instances.has(token):
  return _reject("no_owned_native_instance")
 var instance: Dictionary = _instances[token]
 var owner: String = instance.owner
 if not _actors.has(owner):
  return _reject("unknown_native_owner",false)
 # Actual Native1/6 calls use accessor argument0, selected by Player+68.
 # Other callers retain the existing explicit boolean compatibility projection.
 if _actors[owner].has("source_controls"):
  var controls: Dictionary = SourceOwnerControls.resolve(_actors[owner].source_controls)
  if not controls.valid:
   return _reject("invalid_source_owner_controls",false)
  fire_held = controls.fire_held
 var original: RefCounted = instance.kernel
 var trial: RefCounted = original.copy_runtime()
 var candidates: Array = []
 for actor_id: String in _order:
  candidates.append({"id":actor_id,"position":_actors[actor_id].position})
 var inputs: Dictionary = {"fire_held":fire_held,"frame_scale_579140":frame_scale,"rounding_mode":rounding_mode,"origin":_actors[owner].position,"candidates":candidates}
 if _actors[owner].has("source_basis"):
  inputs.owner_basis = _actors[owner].source_basis
 var result: Dictionary = trial.step(source_delta,inputs)
 if not result.get("valid",false):
  return result
 var states: Dictionary = {}
 for actor_id: String in _order:
  if _actors[actor_id].has("receiver_state"):
   states[actor_id] = _actors[actor_id].receiver_state.duplicate(true)
 for callback: Dictionary in result.events:
  var actor_id: String = callback.target
  if states.has(actor_id):
   # Source004447f0 accepts signed callback scaling, without a maximum clamp.
   var projected: Dictionary = Receiver.project(states[actor_id],callback.type,callback.value,callback.get("extra",{}))
   if not projected.get("valid",false):
    return _reject("invalid_native_receiver_projection", false)
   states[actor_id] = projected.state.duplicate(true)
   callback.receiver_result = projected
 # Media is queued only after every receiver projection validates.
 var pending_media: Array = result.get("media_events",[])
 var media_claim: Dictionary = _pool.get_claim_by_token(owner,token)
 if result.released:
  if media_claim.claim == null or not _pool.release(owner,token).get("released",false):
   return _reject("native_claim_release_failed", false)
 elif trial.snapshot().pool_state_184 == 4 and _natives.get(owner) == original:
  if not _pool.detach_hand(owner,token).accepted:
   return _reject("native_hand_detach_failed",false)
 # All validation complete. Commit lifecycle, media and receiver effects together.
 _queue_media(owner,{"media_events":pending_media},media_claim.claim.token if media_claim.claim != null else -1,media_claim.claim.pool_index if media_claim.claim != null else -1)
 _instances[token].kernel = trial
 if _natives.get(owner) == original:
  if result.released or trial.snapshot().pool_state_184 == 4:
   _natives.erase(owner)
  else:
   _natives[owner] = trial
 for actor_id: String in states:
  _actors[actor_id].receiver_state = states[actor_id]
 for callback: Dictionary in result.events:
  _actors[callback.target].callback_count += 1
  callback.receiver_callback_sequence = _actors[callback.target].callback_count
  if callback.has("receiver_result"):
   _queue_car_feedback(callback.target,callback.receiver_result)
  _actors[callback.target].last_callback = callback.duplicate(true)
 _events.append({"kind":"native_tick","owner":owner,"instance_token":token,"events":result.events.duplicate(true),"released":result.released})
 if result.released:
  _instances.erase(token)
 result.instance_token = token
 result.owner = owner
 return result

func _release_native(owner: String) -> Dictionary:
 return release_native_instance(owner,_preferred_instance(owner))

func release_native_instance(owner: String, token: int) -> Dictionary:
 if not _instances.has(token) or _instances[token].owner != owner:
  return _reject("native_instance_owner_mismatch",false)
 var instance: Dictionary = _instances[token]
 var result: Dictionary = _pool.release(owner,token)
 if result.get("released",false):
  _queue_media(owner,instance.kernel.release(),token,instance.claim.pool_index)
  if _natives.get(owner) == instance.kernel:
   _natives.erase(owner)
  _instances.erase(token)
  _events.append({"kind":"native_cancel","owner":owner,"instance_token":token})
  result.instance_token = token
 return result


# Explicit repair contact; source world placement and contact amount binding are
# supplied by caller, never inferred from the diagnostic marker geometry.
func repair_contact(owner: String, amount: float) -> Dictionary:
 if _closed or not _actors.has(owner) or not _actors[owner].has("receiver_state"):
  return _reject("no_repair_receiver", false)
 var result: Dictionary = Receiver.Repair.contact(_actors[owner].receiver_state,amount)
 if not result.get("valid",false):
  return result
 _actors[owner].receiver_state = result.state.duplicate(true)
 _events.append({"kind":"repair_contact","owner":owner,"accepted":result.accepted,"part_events":result.part_events.duplicate(true)})
 return result


# Applies the original base-Car damage initialization formula to a supplied full
# registry, preserving typed Player/Car identity fields. Source model association
# and registry provenance remain caller-explicit; no original profile claim.
func configure_source_car_damage_profile(owner: String, flags: Array, remaining_count: int, restore_timers: Array = []) -> Dictionary:
 if _closed or not _actors.has(owner) or not _actors[owner].has("receiver_state"):
  return _reject("typed_receiver_required", false)
 var built: Dictionary = CarDamageProfile.build(flags,remaining_count,restore_timers)
 if not built.get("valid",false):
  return built
 var candidate: Dictionary = _actors[owner].receiver_state.duplicate(true)
 candidate.merge(built.profile,true)
 var configured: Dictionary = configure_actor_receiver(owner,candidate)
 if configured.get("accepted",false):
  configured.profile = built.profile.duplicate(true)
  configured.original_vehicle_identity_verified = false
 return configured
