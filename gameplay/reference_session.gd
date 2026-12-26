# Coordinator for executable source-contract fragments. No position/force integration,
# original item side effects, automatic part thresholds, animation or source time units.
extends RefCounted
const DriveStage = preload("res://vehicles/drive_control_kernel.gd")
const Damage = preload("res://vehicles/damage_repair_kernel.gd")
const Items = preload("res://gameplay/items/item_weight_policy.gd")

var control: Dictionary = {"drive_18c":0.0,"transient_1f4":0.0}
var durability: float
var lower_threshold: float
var repair_gate: float
var part_flags: Array
var part_count: int
var item_selection: Variant = null
var events: Array = []
var _shared_pool: RefCounted = null
var _shared_owner: Variant = null

func _init(initial_durability: float, threshold: float, initial_gate: float, flags: Array, count: int) -> void:
 durability = initial_durability
 lower_threshold = threshold
 repair_gate = initial_gate
 part_flags = flags.duplicate()
 part_count = count

func request_item(mode: Variant, count: Variant, rank: Variant, input_type: Variant, draw: Variant, pool: Array) -> Dictionary:
 if item_selection != null:
  return {"valid":true,"accepted":false,"reason":"selection_already_reserved"}
 var weights: Dictionary = Items.weights(mode,count,rank,input_type)
 if not weights.valid:
  return weights
 var selection: Dictionary = Items.choose(weights.weights,draw,pool)
 if not selection.valid:
  return selection
 if selection.selected_index == null:
  return {"valid":true,"accepted":false,"reason":"no_free_source_pool_candidate","checks":selection.checks}
 # A session reservation records selection only: no claim about numeric original
 # lifecycle state set by weapon vcall58 or about executing weapon effects.
 item_selection = {"pool_index":selection.selected_index,"numeric_type":pool[selection.selected_index]["type"]}
 events.append({"kind":"item_selection_reserved","data":item_selection.duplicate()})
 return {"valid":true,"accepted":true,"selection":item_selection.duplicate(),"checks":selection.checks}

func step_control(packed: Variant, car_flags: Variant, owner_flags: Variant, parameters: Dictionary, delta: Variant) -> Dictionary:
 var result: Dictionary = DriveStage.step(control,packed,car_flags,owner_flags,parameters,delta)
 if result.valid:
  control = result.state.duplicate()
  events.append({"kind":"control_fragment","state":control.duplicate()})
 return result

func apply_damage(amount: Variant) -> Dictionary:
 var result: Dictionary = Damage.hit(durability,amount,lower_threshold,repair_gate)
 if result.valid and result.get("accepted",false):
  durability = result.current
  events.append({"kind":"scalar_damage_fragment","terminal":result.terminal,"upper_parts_unresolved":result.upper_parts_unresolved})
 return result

func detach_selected_part() -> Dictionary:
 var result: Dictionary = Damage.detach_one(part_flags,part_count)
 if result.valid:
  part_flags = result.flags.duplicate()
  part_count = result.count
  events.append({"kind":"caller_requested_part_detach","selected":result.selected})
 return result

func restore_selected_part(argument: Variant) -> Dictionary:
 var result: Dictionary = Damage.restore_one(part_flags,part_count,argument)
 if result.valid:
  part_flags = result.flags.duplicate()
  part_count = result.count
  events.append({"kind":"caller_requested_part_restore","selected":result.selected})
 return result

func add_scalar_repair(amount: Variant) -> Dictionary:
 var result: Dictionary = Damage.add_repair_scalar(durability,amount)
 if result.valid:
  durability = result.current
  events.append({"kind":"scalar_repair_addition_fragment"})
 return result

# Shared authoritative Rebuild reservations. Native weapon lifecycle remains separate.
func request_shared_item(pool: RefCounted, owner: Variant, mode: Variant, count: Variant, rank: Variant, input_type: Variant, draw: Variant) -> Dictionary:
 if item_selection != null:
  return {"valid":true,"accepted":false,"reason":"selection_already_reserved"}
 if pool == null or not pool.has_method("claim") or not pool.has_method("release"):
  return {"valid":false,"accepted":false,"error":"shared pool required"}
 var result: Dictionary = pool.claim(owner,mode,count,rank,input_type,draw)
 if result.get("valid",false) and result.get("accepted",false):
  item_selection = result.claim.duplicate(true)
  _shared_pool = pool
  _shared_owner = owner
  events.append({"kind":"shared_rebuild_item_claim","data":item_selection.duplicate(true)})
 return result

func release_shared_item(pool: RefCounted, owner: Variant, token: Variant) -> Dictionary:
 if pool == null or _shared_pool == null or pool != _shared_pool or owner != _shared_owner or item_selection == null or token != item_selection.get("token"):
  return {"valid":true,"released":false,"reason":"session_claim_mismatch"}
 var result: Dictionary = pool.release(owner,token)
 if result.get("valid",false) and result.get("released",false):
  item_selection = null
  _shared_pool = null
  _shared_owner = null
  events.append({"kind":"shared_rebuild_item_release","owner":owner})
 return result

# Explicit local teardown. Never clears another owner's or a replacement claim.
func close_shared_reservation() -> Dictionary:
 var result: Dictionary = {"valid":true,"released":false,"reason":"no_shared_reservation"}
 if _shared_pool != null and item_selection != null:
  result = _shared_pool.release(_shared_owner,item_selection.get("token"))
  if not result.get("valid",false):
   return result
 item_selection = null
 _shared_pool = null
 _shared_owner = null
 events.append({"kind":"session_reservation_closed","released":result.get("released",false)})
 result["closed"] = true
 return result
