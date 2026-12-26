class_name SharedItemPool
extends RefCounted

# Rebuild-only ownership registry layered over the original type/state lookup policy.
# Atomic within one synchronous authoritative-thread call (no await or callbacks).
# Not a mutex, cross-thread API, identity authenticator, native state machine or fire effect.
const Policy = preload("res://gameplay/items/item_weight_policy.gd")
var _entries: Array = []
var _claims_by_owner: Dictionary = {}
var _claims_by_token: Dictionary = {}
var _owners_by_slot: Dictionary = {}
var _next_token: int = 1
var _configured: bool = false
var _configuration_error: String = "pool is not configured"

func _init(entries: Array = []) -> void:
 var result: Dictionary = configure(entries)
 if not result.valid:
  _configuration_error = result.error

func configure(entries: Variant) -> Dictionary:
 # Validate before changing any existing state; failures preserve even old claims.
 if not entries is Array:
  return {"valid":false,"error":"entries must be an Array"}
 for entry in entries:
  if not entry is Dictionary or not entry.has("type") or not entry.has("state"):
   return {"valid":false,"error":"pool entry must contain type and state"}
  if typeof(entry["type"]) != TYPE_INT or typeof(entry["state"]) != TYPE_INT:
   return {"valid":false,"error":"pool type and state must be integers"}
 if not _claims_by_token.is_empty():
  return {"valid":false,"error":"cannot configure a pool with active claims"}
 _entries = entries.duplicate(true)
 _configured = true
 _configuration_error = ""
 # Tokens intentionally survive reconfiguration to reject stale releases.
 return {"valid":true,"error":""}

func claim(owner: Variant, mode: Variant, count: Variant, rank: Variant, input_type: Variant, draw: Variant) -> Dictionary:
 if not _owner_valid(owner):
  return _claim_error("owner must be a nonempty String")
 if not _configured:
  return _claim_error(_configuration_error)
 if _claims_by_owner.has(owner):
  return {"valid":true,"accepted":false,"reason":"owner_already_claimed","claim":null,"checks":0,"error":""}
 var generated: Dictionary = Policy.weights(mode,count,rank,input_type)
 if not generated.valid:
  return _claim_error(generated.error)
 var projection: Array = _entries.duplicate(true)
 for slot in _owners_by_slot:
  # A nonzero sentinel exists ONLY in the temporary policy projection. It is not
  # assigned to the stored source state or identified as a native lifecycle code.
  projection[slot]["state"] = -1
 var chosen: Dictionary = Policy.choose(generated.weights,draw,projection)
 if not chosen.valid:
  return _claim_error(chosen.error)
 if chosen.selected_index == null:
  return {"valid":true,"accepted":false,"reason":"no_free_candidate","claim":null,"checks":chosen.checks,"error":""}
 var slot: int = chosen.selected_index
 # All validation is complete. Commit the two ownership indices synchronously.
 var reservation: Dictionary = {"owner":owner,"token":_next_token,"pool_index":slot,"numeric_type":_entries[slot]["type"]}
 _next_token += 1
 _claims_by_owner[owner] = reservation
 _claims_by_token[reservation.token] = reservation
 _owners_by_slot[slot] = owner
 return {"valid":true,"accepted":true,"reason":"claimed","claim":reservation.duplicate(true),"checks":chosen.checks,"error":""}

# Explicit Rebuild class choice over the same authoritative ownership indices.
# It intentionally does not claim the original RNG/distribution, and cannot
# silently fall back to another class when this class's supported pool is full.
func claim_specific_type(owner: Variant, numeric_type: Variant) -> Dictionary:
 if not _owner_valid(owner) or typeof(numeric_type) != TYPE_INT or numeric_type < 1 or numeric_type > 7:
  return _claim_error("valid owner and explicit numeric item class required")
 if not _configured:
  return _claim_error(_configuration_error)
 if _claims_by_owner.has(owner):
  return {"valid":true,"accepted":false,"reason":"owner_already_claimed","claim":null,"checks":0,"error":""}
 for slot: int in range(_entries.size()):
  if _entries[slot].type != numeric_type or _entries[slot].state != 0 or _owners_by_slot.has(slot):
   continue
  var reservation: Dictionary = {"owner":owner,"token":_next_token,"pool_index":slot,"numeric_type":numeric_type}
  _next_token += 1
  _claims_by_owner[owner] = reservation
  _claims_by_token[reservation.token] = reservation
  _owners_by_slot[slot] = owner
  return {"valid":true,"accepted":true,"reason":"claimed_explicit_class","claim":reservation.duplicate(true),"checks":slot+1,"error":""}
 return {"valid":true,"accepted":false,"reason":"requested_class_exhausted","claim":null,"checks":_entries.size(),"error":""}

# Pure preview against the complete source pool, including unimplemented classes.
# Supported physical slots are a verified prefix; reservations overlay them only.
func preview_weighted_source(owner: String, mode: Variant, count: Variant, rank: Variant, input_type: Variant, draw: Variant, source_entries: Array) -> Dictionary:
 if not _owner_valid(owner) or not _configured:
  return _claim_error("configured pool and valid owner required")
 if _claims_by_owner.has(owner):
  return {"valid":true,"accepted":false,"reason":"owner_already_claimed","selected_index":null,"selected_type":null,"checks":0,"weights":[]}
 if source_entries.size() < _entries.size():
  return _claim_error("source projection cannot omit physical entries")
 var projected: Array = source_entries.duplicate(true)
 for slot: int in range(_entries.size()):
  if not projected[slot] is Dictionary or projected[slot].get("type") != _entries[slot].type:
   return _claim_error("physical pool must match complete source prefix")
  projected[slot].state = -1 if _owners_by_slot.has(slot) else _entries[slot].state
 var generated: Dictionary = Policy.weights(mode,count,rank,input_type)
 if not generated.valid:
  return _claim_error(generated.error)
 var choice: Dictionary = Policy.choose(generated.weights,draw,projected)
 if not choice.valid:
  return _claim_error(choice.error)
 return {"valid":true,"accepted":choice.selected_index != null,"reason":"source_choice" if choice.selected_index != null else "no_free_candidate","selected_index":choice.selected_index,"selected_type":projected[choice.selected_index].type if choice.selected_index != null else null,"checks":choice.checks,"weights":generated.weights.duplicate()}

func release(owner: Variant, token: Variant) -> Dictionary:
 if not _owner_valid(owner):
  return _release_error("owner must be a nonempty String")
 if typeof(token) != TYPE_INT or token < 1:
  return _release_error("token must be a positive integer")
 var lookup: Dictionary = get_claim_by_token(owner,token)
 if lookup.claim == null:
  return {"valid":true,"released":false,"reason":"stale_or_wrong_token","error":""}
 var reservation: Dictionary = lookup.claim
 _owners_by_slot.erase(reservation.pool_index)
 _claims_by_token.erase(token)
 if _claims_by_owner.has(owner) and _claims_by_owner[owner].token == token:
  _claims_by_owner.erase(owner)
 return {"valid":true,"released":true,"reason":"released","error":""}

# [O]00490130 excludes source state4 from hand lookup while object stays registered.
# Runtime calls this ONLY after the native state4 transition; slot remains occupied.
func detach_hand(owner: String, token: int) -> Dictionary:
 if not _claims_by_owner.has(owner) or _claims_by_owner[owner].token != token:
  return {"valid":true,"accepted":false,"reason":"not_current_hand"}
 _claims_by_owner.erase(owner)
 return {"valid":true,"accepted":true}

func get_claim_by_token(owner: String, token: int) -> Dictionary:
 var claim: Variant = _claims_by_token.get(token)
 return {"valid":true,"claim":claim.duplicate(true) if claim != null and claim.owner == owner else null}

# Explicit authoritative race-wide teardown. Prefer release(owner,token) for a
# single session/disconnect so other active sessions remain untouched. Call this
# only after race participants have been closed; it is NOT an item fire effect.
# No await/callback: both indices are cleared within one authoritative-thread call.
# Entries/configuration and monotonically increasing claim tokens are preserved.
func clear_claims() -> Dictionary:
 var released_count: int = _claims_by_token.size()
 _claims_by_owner.clear()
 _claims_by_token.clear()
 _owners_by_slot.clear()
 return {"valid":true,"released_count":released_count,"reason":"race_claims_cleared","error":""}

func get_claim(owner: Variant) -> Dictionary:
 if not _owner_valid(owner):
  return {"valid":false,"claim":null,"error":"owner must be a nonempty String"}
 var reservation: Variant = _claims_by_owner.get(owner)
 return {"valid":true,"claim":null if reservation == null else reservation.duplicate(true),"error":""}

func snapshot() -> Dictionary:
 var claims: Array = []
 # Stable pool order, independent of dictionary insertion order.
 for slot in range(_entries.size()):
  if _owners_by_slot.has(slot):
   for claim: Dictionary in _claims_by_token.values():
    if claim.pool_index == slot:
     claims.append(claim.duplicate(true))
     break
 return {"configured":_configured,"entries":_entries.duplicate(true),"claims":claims,"claim_count":claims.size(),"configuration_error":_configuration_error,"lifecycle":"REBUILD_CLAIMS_ONLY","source_states_mutated":false}

static func _owner_valid(owner: Variant) -> bool:
 return typeof(owner) == TYPE_STRING and not owner.strip_edges().is_empty()

static func _claim_error(message: String) -> Dictionary:
 return {"valid":false,"accepted":false,"reason":"invalid_request","claim":null,"checks":0,"error":message}

static func _release_error(message: String) -> Dictionary:
 return {"valid":false,"released":false,"reason":"invalid_request","error":message}
